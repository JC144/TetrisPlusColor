# Tetris Plus - GBC Homebrew

## Latest release
Download the `.bps` patch from **Assets** on the [v1.6 release page](https://github.com/JC144/TetrisPlusColor/releases/tag/Release).

## Why?
I loved this game on PSX. I recently bought a Game Boy Color and discovered a Game Boy version of it... but in grey.

It's 2026, we have AI, can it be used to fix this?

I found the ROM, decompiled it using RGBDS, and innocently asked my friend Claude to add some color to it (fun fact: I'm colorblind).

It didn't work. All the memory references were hardcoded.

Well, maybe it could fix that. We started a refactor and after a few nights, the code was commented and labelled, references were now relative. We could modify the code.

We built tools, exported screen, Claude learned to play Tetris, two steps forward, one step back. We could get colors but the palette was the same on every screen. Then the colors got fixed, only for the moving pieces to change color at every step...
I read the Game Boy documentation, learned how it worked, talked it over with Claude, we tried new things. 

However, it was getting too time consuming and I set the project aside.

Then came Fable. The legendary Fable.
"Can you color this game?"
"Yes of course... Oh wait, some stuff is broken, let me fix it, oh I can improve that, hmm, let me build a new tool, ..." tippeting, fidgeting, higitus, figitus, I had a colored Tetris game.

We then built a better editor to fix a few last tiles.

The big part was done, the game still needed some little fixes to be nice to play:
* Adding a mecanism to skip the first license screen (I lost days watching it!)
* Fixing that "LICENSED TO N*TENDO" taking up a third of the start screen
* Switching Continue to New Game to avoid misclicks for player in an hurry
* Fixing the end game where the background elements were falling appart
* Adding a way to go back in the menus with the B button (and B no longer erases the save on the NEW GAME confirmation)
* Hardfall with top button!

I'm proud of the result and I enjoyed it a lot!

## How to patch your ROM

Releases include only the patch. You'll need your own unmodified copy of `Tetris Plus (USA, Europe) (SGB Enhanced).gb`.

1. Open [Rom Patcher JS](https://www.marcrobledo.com/RomPatcher.js/).
2. Under **ROM file**, select your original `.gb` file.
3. Under **Patch file**, select the `.bps` file you downloaded.
4. Click **Apply patch** to download the patched ROM.
5. Open the downloaded ROM in a Game Boy Color emulator or write it on a flashcard.

If the checksum doesn't match, check the region (*CRC32* should be *DAFC3BFF*) and make sure the ROM hasn't already been patched. Keep the original `.gb` file and use it for every update.

## Contribution
If you want to contribute and modify some levels, there are already some tools available in the ./tools folder — see [tools/README.md](tools/README.md) for the build, the colorization studio and the graphics export/import scripts.

Feel free to open a PR. Sadly, I've always struggled to draw things and I'm not good with colors.
