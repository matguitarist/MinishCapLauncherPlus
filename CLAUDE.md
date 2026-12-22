# Minish Cap Launcher Plus

A native Apple silicon Mac launcher in SwiftUI that builds MinishCapRecomp, the native port of The Legend
of Zelda: The Minish Cap, on the player's own Mac from their own ROM, then plays it, keeping saves across
profiles. A sibling of Metroid Advance Launcher Plus, copied from it on 2026-12-03; both build on
GBALauncherKit.

Shared rules for my Mac apps (build and check, design rules, skills, git):
@~/.claude/mac-app-conventions.md

Shared rules for how every project is laid out and named:
@~/.claude/project-layout.md

## Layout

- `Sources/MinishCapLauncherPlus/` the app. `App.swift` has the window, menus, and the database location.
- `Sources/MinishCapLauncherPlusKit/` what's the game's: `Model.swift` (the game), its recipe and patches
  (`BuildRecipe.swift`), the credits. Tests in `Tests/MinishCapLauncherPlusKitTests/`.
- GBALauncherKit (matguitarist/GBALauncherKit, ~/Developer/GBALauncherKit) everything a GBA launcher shares:
  ROM check, building with gbarecomp, profiles and saves, the game's settings files, the shared patches.
  Change shared code there, run its `swift test`, then this app's and Metroid Advance Launcher Plus's checks.
- `Package.swift` a Swift package. There is no Xcode project.
- `build.sh` builds, signs, and installs `~/Applications/MinishCapLauncherPlus.app`.
- Release: `tools/release.sh <version>` (settings in `release.conf`, version in `Info.plist.in`). Use the
  mac-release skill. The Sparkle key is this app's own, under the Keychain account `minishcaplauncherplus`.
- `Icon/AppIcon.icon` the app icon: a leaf in front of a low sun, on Minish green.
- `docs/research/minish-cap.md` what the build needs and why.

## What differs from Metroid Advance Launcher Plus

- **One game.** `Game.minishCap`; the sidebar has its Play page, Profiles and Log.
- **The original game only.** The title also links a Definitive Edition program made from the fan
  patch's IPS, which players don't have; the recipe's `no-definitive-edition` patch drops it.
- **Its own recomp-ui** (4cf1325), with our controller table written over upstream's.
- **No BIOS patch.** The title runs with gbarecomp's BIOS HLE as it is.
- **8 KiB EEPROM saves** (`Game.saveSize`), so only 8 KiB emulator saves are offered for import.
- **Fully static.** The self-test expects FULLY_STATIC.
- **RetroAchievements** through AchievementsKit, softcore only, as in the Metroid launcher (game 559).

## Checks specific to this app

- `APP_SNAPSHOT_EFFECT=handheld-colors APP_SNAPSHOT_PAGES=settings tools/snap.sh` shows Settings › Effects with that effect.
- `APP_SNAPSHOT_MIN=1 tools/snap.sh` shoots the window at its smallest size.
- `APP_SNAPSHOT_CONTROLLER="Pro Controller;Stadia Controller" tools/snap.sh` shows Settings › Controls as with those
  controllers connected, the first in use (ControllerKit guesses the family from the name); empty for none. `APP_SNAPSHOT_PRESSED=right,l1` holds
  buttons down.
- `MINISH_CAP_ROM_PATH=<rom> APP_SELFTEST_BUILD=1 tools/selftest.sh` builds the game for real (about four
  minutes with the rebuild, needs the network), plays 300 frames headless, rebuilds it and checks effects.
- Never test against the real database, `~/Library/Application Support/MinishCapLauncherPlus/MinishCapLauncherPlus.store`.
- Never copy, ship, upload or download the ROM, a BIOS, any Nintendo art, or code generated from the
  ROM. The player's ROM is read where it is. A ROM in a .zip or .7z is unpacked into a private temp
  folder (mode 700) for the build or the run and deleted after; a plain .gba is passed in place.
- Building needs only the Command Line Tools; the game must load only macOS's libraries and the SDL2
  beside it (`GameBuilder.checkLinks`). Never point a build at Homebrew.
