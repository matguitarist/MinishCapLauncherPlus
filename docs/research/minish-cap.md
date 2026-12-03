# Minish Cap on the Mac: feasibility (2026-12-03)

**Verdict: works.** MinishCapRecomp builds on Apple silicon with Apple clang and runs fully static with
gbarecomp's BIOS HLE. Checked on the owner's Mac with their ROM; the ROM, the generated code and the
captured frames were deleted after.

## Sources

| Source | Commit | Note |
| --- | --- | --- |
| mstan/MinishCapRecomp | 47e8dd5 (2026-11-27) | PolyForm Noncommercial 1.0.0 |
| mstan/gbarecomp | 63af0ae | the Metroids' pin, 37 commits past the title's own (e5d49be) |
| mstan/recomp-ui | 4cf1325 | the title's pin, 321 commits past the Metroids' |
| zeldaret/tmc | not needed | the symbols are committed in `symbols/` |

ROM: The Legend of Zelda: The Minish Cap (USA), 16 MiB, SHA-1 b4bd50e4131b027c334547b4524e2dbbd4227130,
game code BZME, MD5 a104896da0047abe8bee2a6e3f4c7290 (retroachievements.org game 559). Save: 8 KiB EEPROM.

## Build

1. `gba_recompile --rom <rom> --config symbols/minishcap.toml --config symbols/minishcap_reviewed.toml --out generated`
   (16 shards, 7 mod hooks matched, about 300 MB of C++).
2. CMake with `-DGBARECOMP_BIOS_IMPLEMENTATION=HLE -DBUILD_TESTING=OFF`; about a minute to link a 70 MB binary.

What we change (`Kit/BuildRecipe.swift`):

- **no-definitive-edition.** The title links a second program for the Definitive Edition 1.4 fan patch,
  generated from the author's IPS, and refuses to configure without it. Players don't have the IPS, so
  the check, the generated DE sources and its patch file go, and the mod's two entry points become stubs.
- **controller-mapping.** The newer recomp-ui ships its own GBA pad table with other key names
  ("up_alt"); ours replaces it so Settings › Controls writes keys the game reads. `RUI_GBA_PAD_ACTIONS`
  stays for recomp-ui's launcher screen (launcher_binds.c). Same `RuiPadSpec` fields at both pins.
- **metal-effects.** Unchanged from the Metroids (same gbarecomp).

No BIOS patch is needed: the title accepts the HLE build as is (`bios=HLE (no firmware image)`).

## Run

`--rom <rom> --bios-hle --save <file> --no-launcher --no-window --exit-at-frame 10000`:
`self_heal_coverage=FULLY_STATIC dispatch_misses=0 interpreted_insns=0`, no hitches, 8.3 ms a frame
(present 79 %), wrote the 8 KiB save. Frames 1200 to 6000 show the title screen and the attract loop.

## Not yet

- Adaptive Widescreen (the title's mod) and the Definitive Edition: both need the in-game mod menu or
  their own switches.
- Gameplay past the title screen in a window: the owner's check.
