; The cable protocol uses $fe/$dd for discovery. Once connected, each
; completed byte hands the clock to the other console. Zero is a heartbeat.
; A Wi-Fi bridge can delay completion or return open-bus $ff.
ASSERT @ == $2105
; These two original addresses also occur as literal data in frozen banks.
DEF Jump_000_2121 EQU $2121
DEF Jump_000_2222 EQU $2222

VS_LinkVBlank:
    di                          ; original VBlank tail can run with IME set
    ld a, [wLinkActive]
    and a
    ret z
    ld hl, wLinkSilentFrames
    ld a, [hl]
    cp LINK_TIMEOUT_FRAMES
    ret nc
    inc [hl]
    ld a, [hl]
    and LINK_RETRY_FRAMES - 1
    jr z, .recover
    ldh a, [rTAC]
    bit 2, a
    ret nz                      ; the short turnaround timer owns this turn
    jr VS_ClockIfDue
.recover:
    ; A lost completion can leave both consoles listening. Return to the
    ; discovery roles periodically. Only the original initiator clocks.
    ldh a, [rIF]
    bit IEB_SERIAL, a
    ret nz
    xor a
    ldh [rSC], a
    ldh [rTAC], a
    ld a, [wLinkSending]
    ldh [rSB], a
    ld a, [wLinkHost]
    ld [wLinkClockTurn], a
    or $80
    ldh [rSC], a
    ret

VS_ClockIfDue:
    ld a, [wLinkClockTurn]
    and a
    ret z
    ldh a, [rIF]
    bit IEB_SERIAL, a
    ret nz
    ldh a, [rSC]
    and $81
    cp $81
    ret z                       ; leave an in-flight internal transfer alone
    ld a, $81
    ldh [rSC], a
    ret

VS_LinkTimer:
    push af
    xor a
    ldh [rTAC], a
    call VS_ClockIfDue
    pop af
    reti

VS_LinkSerial:
    push af
    push bc
    push hl
    ldh a, [rSB]
    ld b, a
    ld a, [wLinkActive]
    and a
    jr nz, .connected
    ld a, b
    cp $fe
    jr z, .guest
    cp $dd
    jr nz, .listen
    ld a, [wLinkProbeFrames]
    and a
    jr z, .listen               ; a late reply alone cannot start a match
    ld a, 1
    jr .join
.listen:
    ld a, $dd
    jp .arm
.guest:
    ; A late discovery byte must not pull a solo game (or a reset in
    ; progress) into VS. The peer can wait on title, mode select or VS.
    ld a, [GAME_STATE]
    cp 1
    jr z, .acceptGuest
    cp 2
    jr z, .acceptGuest
    cp 7
    jr nz, .listen
.acceptGuest:
    xor a
.join:
    ld [wLinkHost], a
    ld [wLinkClockTurn], a
    ld a, 1
    ld [wLinkActive], a
    xor a
    ld [wLinkProbeFrames], a
    ld [wLinkSilentFrames], a
    jr .arm
.connected:
    ld a, b
    cp $fe
    jr nz, .checkIdle
    ; The guest may have seen the probe while the host lost its reply.
    ; Offer the handshake acknowledgement again on its next probe.
    ld a, [wLinkHost]
    and a
    jr z, .listen
    jr .lost
.checkIdle:
    cp $dd                      ; a peer back on the title is only listening
    jr z, .lost
    cp $ff
    jr nz, .received
.lost:
    ; No peer byte. Retain the byte offered on SB for recovery. Neither
    ; advance a queue nor count this as evidence that the peer is alive.
    xor a
    ld [wLinkClockTurn], a
    ldh [rTAC], a
    ld a, [wLinkSending]
    jr .arm
.received:
    xor a
    ld [wLinkSilentFrames], a
    ld a, b
    and a
    jr z, .next
    ld a, [wLinkRxWrite]
    ld l, a
    inc a
    ld c, a
    ld a, [wLinkRxRead]
    cp c
    jr z, .next                 ; full: discard the incoming byte
    ld h, HIGH(wLinkRxQueue)
    ld [hl], b
    ld a, c
    ld [wLinkRxWrite], a
.next:
    ldh a, [rSC]                ; recover the actual clock role on this byte
    cpl
    and 1
    ld [wLinkClockTurn], a
    ld a, [wLinkTxRead]
    ld l, a
    ld a, [wLinkTxWrite]
    cp l
    ld a, 0
    jr z, .sending
    ld h, HIGH(wLinkTxQueue)
    ld a, [hl+]
    ld c, a
    ld a, l
    ld [wLinkTxRead], a
    ld a, c
.sending:
    ld [wLinkSending], a
    ld c, a
    or b
    jr z, .idle                 ; VBlank clocks idle heartbeats
    ld a, [wLinkClockTurn]
    and a
    jr z, .idle
    ld a, $40                   ; Shiny Relay turnaround (~3 ms)
    ldh [rTIMA], a
    ld a, $06
    ldh [rTAC], a
.idle:
    ld a, c
.arm:
    ldh [rSB], a
    ld a, $80
    ldh [rSC], a
    pop hl
    pop bc
    pop af
    reti

VS_LinkInit:
    di
    xor a
    ldh [rTAC], a
    ldh [rSC], a
    ld hl, $d600
    ld b, $3e
.clear:
    ld [hl+], a
    dec b
    jr nz, .clear
    ld [$c7d8], a
    ldh a, [rIF]
    and ~(IEF_TIMER | IEF_SERIAL) & $ff
    ldh [rIF], a
    ld a, $dd
    ldh [rSB], a
    ld a, $80
    ldh [rSC], a
    ei
    ret

VS_StartDiscovery:
    di
    ld a, 1
    ld [wLinkProbeFrames], a
.send:
    xor a
    ldh [rSC], a
    ld a, $fe
    ldh [rSB], a
    ld a, $81
    ldh [rSC], a
    ei
    ret

VS_UpdateDiscovery:
    di
    ld hl, wLinkProbeFrames
    ld a, [hl]
    and a
    jr z, .done
    inc [hl]
    ld a, [hl]
    cp 96
    jr z, .expired
    and LINK_RETRY_FRAMES - 1
    jr nz, .done
    ldh a, [rIF]
    bit IEB_SERIAL, a
    jr z, VS_StartDiscovery.send
    jr .done
.expired:
    xor a
    ld [hl], a
    ldh [rSC], a
    ld a, $dd
    ldh [rSB], a
    ld a, $80
    ldh [rSC], a
.done:
    ei
    ret

VS_WaitForPeer:
    ld a, [wLinkProbeFrames]
    and a
    ret nz
    jp AdvanceScreenState       ; no answer: normal return to mode select

; Both FIFOs have one producer and one consumer. A slot is visible only
; after its write index advances. Read == write is empty, including wrap.
VS_QueueOutgoing:
    ld a, [wLinkTxByte]
    and a
    ret z
    ld b, a
    xor a
    ld [wLinkTxByte], a
    ld a, [wLinkActive]
    and a
    ret z
    ld a, [wLinkTxWrite]
    ld l, a
    inc a
    ld c, a
    ld a, [wLinkTxRead]
    cp c
    ret z
    ld h, HIGH(wLinkTxQueue)
    ld [hl], b
    ld a, c
    ld [wLinkTxWrite], a
    ret

VS_ReadIncoming:
    ld a, [wLinkRxRead]
    ld l, a
    ld a, [wLinkRxWrite]
    cp l
    ld a, 0
    jr z, .store
    ld h, HIGH(wLinkRxQueue)
    ld a, [hl+]
    ld b, a
    ld a, l
    ld [wLinkRxRead], a
    ld a, b
.store:
    ld [wLinkRxByte], a
    ret

; Called from the bank 5 soft reset and Options handlers with bank 5 mapped.
VS_BeginReset:
    di
    xor a
    ldh [rSC], a
    ldh [rTAC], a
    jp Call_000_0174

VS_FinishReset:
    call Call_005_61eb          ; restore both rotation masks after WRAM clear
    jp Call_000_01f8            ; rearm discovery and enable interrupts last

VS_LoadRotationMasks:
    ld hl, RotationButtonMasks
    ld d, 0
    ld e, a
    add hl, de
    ld a, [hl]
    ld [$c690], a
    ld hl, RotationButtonMasks
    ld e, c
    add hl, de
    ld a, [hl]
    ld [$c691], a
    ret

    ds $2321 - @, 0
