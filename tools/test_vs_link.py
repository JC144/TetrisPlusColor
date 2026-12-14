"""Play two ROMs in PyBoy with controllable serial completions and packet loss.

Run with python tools/test_vs_link.py. PyBoy 2.7 models a disconnected cable.
In the temporary test build, only the link driver's SB/SC operands point at
unused HRAM. The harness exchanges those bytes and raises the real serial IRQ.
"""
import io
import subprocess
import tempfile
from pathlib import Path

from pyboy import PyBoy

from build import RGBDS, SRC

SB, SC, IF = 0xff9a, 0xff9b, 0xff0f


def test_image(folder):
    link = Path("core/bank00/vs_link.asm")
    override = folder / link
    override.parent.mkdir(parents=True)
    override.write_text(
        f"REDEF rSB EQU ${SB:04x}\nREDEF rSC EQU ${SC:04x}\n"
        + (SRC / link).read_text(encoding="utf-8")
        + "\nREDEF rSB EQU $ff01\nREDEF rSC EQU $ff02\n", encoding="utf-8")
    obj, rom, symbols = folder / "test.o", folder / "test.gb", folder / "test.sym"
    subprocess.run([RGBDS / "rgbasm", "-I", folder, "-I", SRC, "-o", obj,
                    SRC / "game.asm"], check=True, cwd=folder)
    subprocess.run([RGBDS / "rgblink", "-n", symbols, "-o", rom, obj], check=True)
    subprocess.run([RGBDS / "rgbfix", "-v", "-p", "0", rom], check=True)
    return rom.read_bytes(), str(symbols)


class Pair:
    def __init__(self, rom, symbols):
        self.players = [PyBoy(io.BytesIO(rom), window="null", cgb=True,
                              symbols=symbols, sound_emulated=False) for _ in range(2)]
        for player in self.players:
            player.set_emulation_speed(0)
        self.frame = 0

    def tick(self, cable=True, lost_reply=False):
        for player in self.players:
            player.tick(1, False)
        self.frame += 1
        left, right = (p.memory for p in self.players)
        clocks = (left[SC], right[SC])
        if cable and sorted(clocks) == [0x80, 0x81]:
            left[SB], right[SB] = (0xff if lost_reply else right[SB]), left[SB]
            for memory in (left, right):
                memory[SC] &= 1
                memory[IF] |= 8
            return True
        return False

    def states(self):
        return [tuple(p.memory[0xc5a1:0xc5a3]) for p in self.players]

    def start_match(self, lose_probe=False, stale_ready=False):
        injected = False
        for _ in range(2400):
            states = self.states()
            if states == [(7, 23)] * 2:
                assert not stale_ready or injected
                assert all(p.memory[0xc7ad] in (0, 1) for p in self.players)
                return
            for i, (player, state) in enumerate(zip(self.players, states)):
                if self.frame % 20:
                    continue
                if state in ((0, 2), (0, 6), (0, 7)):
                    player.button("a")
                if i == 0 and state == (1, 2):
                    player.button("start")
                if i == 0 and state == (2, 2):
                    player.button("a" if player.memory[0xc5a8] == 2 else "right")
                if state in ((7, 6), (7, 15)):
                    player.button("a")
            exchanged = self.tick(lost_reply=lose_probe)
            if exchanged:
                lose_probe = False
                guest = self.players[1].memory
                if stale_ready and not injected and tuple(guest[0xc5a1:0xc5a3]) == (7, 18):
                    guest[SB] = 4           # late Ready during piece-table selection
                    injected = True
            assert self.players[1].memory[0xc7ad] in (0, 1)
        raise AssertionError(f"VS setup stalled at {self.states()}")

    def wait_for_piece(self, player):
        for _ in range(240):
            if player.memory[0xc0c5] == 0x42:
                return
            self.tick()
        raise AssertionError(f"No falling piece at {self.states()}")

    def check_rotation(self, player, ccw="a", cw="b"):
        self.wait_for_piece(player)
        start = player.memory[0xc0c4]
        for _ in range(8):
            self.tick()
            assert player.memory[0xc0c4] == start
        player.button(ccw, delay=6)
        orientations = []
        for _ in range(8):
            self.tick()
            orientations.append(player.memory[0xc0c4])
        assert orientations[-1] == (start - 1) % 4
        assert sum(a != b for a, b in zip([start] + orientations, orientations)) == 1
        assert player.memory[0xc0c5] == 0x42
        player.button(cw, delay=2)
        for _ in range(4):
            self.tick()
        assert player.memory[0xc0c4] == start


def main():
    with tempfile.TemporaryDirectory() as folder:
        pair = Pair(*test_image(Path(folder)))
        try:
            pair.start_match(lose_probe=True, stale_ready=True)
            # One unstable A contact on every first sample should produce
            # neither a press nor a release, even on a moving piece.
            player = pair.players[0]
            pair.wait_for_piece(player)
            bank, addr = player.symbol_lookup("GBC_PollControls.firstSample")
            def noisy_contact(_):
                player.register_file.A ^= 1
            player.hook_register(bank, addr, noisy_contact, None)
            orientation = player.memory[0xc0c4]
            for _ in range(12):
                pair.tick()
                assert player.memory[0xc0c4] == orientation
                assert player.memory[0xff8d] & 1 == 0
            player.hook_deregister(bank, addr)
            for player in pair.players:
                pair.check_rotation(player)

            # Keep SC busy through a burst of missed clocks. A subsequent
            # open-bus completion must also leave both matches running.
            for _ in range(50):
                pair.tick(cable=False)
            for _ in range(90):
                if pair.tick(lost_reply=True):
                    break
            else:
                raise AssertionError("Neither side retried the transfer")
            for _ in range(90):
                pair.tick()
            assert pair.states() == [(7, 23)] * 2
            assert all(p.memory[0xd607] < 8 for p in pair.players)

            # One saved Options layout uses Up and A. The other has invalid
            # indices as can happen with a damaged save. Re-enter through
            # the real timeout/title path; keep unrelated save bytes intact.
            host, guest = (p.memory for p in pair.players)
            host[0xa0ee:0xa0f0] = [2, 0]
            guest[0xa0ee:0xa0f0] = [255, 255]
            saves = [p.memory[0xa000:0xc000] for p in pair.players]
            for _ in range(300):
                pair.tick(cable=False)
                for p in pair.players:
                    m = p.memory
                    if m[SC] == 0x81:
                        m[SB], m[SC] = 0xff, 1
                        m[IF] |= 8
            assert pair.states() == [(1, 2)] * 2
            assert host[0xc690:0xc692] == [0x40, 1]
            assert guest[0xc690:0xc692] == [1, 2]
            assert saves == [p.memory[0xa000:0xc000] for p in pair.players]
            pair.start_match()
            pair.check_rotation(pair.players[0], ccw="up", cw="a")
            pair.check_rotation(pair.players[1])
        finally:
            for player in pair.players:
                player.stop(save=False)
    print("VS link: discovery retry, rotation, packet loss, timeout and rematch passed")


if __name__ == "__main__":
    main()
