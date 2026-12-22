# Minish Cap Launcher Plus

> [Version française](README.fr.md)

A native Apple silicon Mac launcher that builds and plays
[MinishCapRecomp](https://github.com/mstan/MinishCapRecomp), the native port of The Legend of Zelda:
The Minish Cap, from your own ROM, right on your Mac.

**[Download Minish Cap Launcher Plus](https://github.com/matguitarist/MinishCapLauncherPlus/releases/latest/download/MinishCapLauncherPlus.dmg)** (macOS 26 or later, Apple silicon)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/play-dark.webp">
  <img src="docs/screenshots/play-light.webp" alt="Minish Cap Launcher Plus Play page with upstream update banner">
</picture>

You need your own copy of The Legend of Zelda: The Minish Cap (USA). Minish Cap Launcher Plus never
downloads, copies or ships a ROM, a BIOS or any Nintendo art, and includes no game files: it fetches the
game's open source code from GitHub, generates the game from your ROM on your Mac, and compiles it there.
No BIOS file is needed.

Building needs Apple's free Command Line Tools; the launcher offers to install them. It fetches everything
else itself, pinned and checked: CMake and Ninja from their releases, and SDL2 and FreeType built from
source. No Homebrew needed. A first build takes a few minutes.

## What it does

- **Verifies your ROM in place** (`.gba`, `.zip`, or `.7z`) for *The Legend of Zelda: The Minish Cap* (USA).
- **Profiles & save backups:** separate profiles with automatic zipped save backups, emulator save import, and per-profile settings.
- **Metal display effects & controls:** Handheld LCD, Handheld colors, Arcade CRT, Living room TV, and Rounded pixels via [ShaderKit](https://github.com/matguitarist/ShaderKit), plus per-controller button mappings.
- **RetroAchievements & updates:** shows RetroAchievements progress and offers one-click rebuilds when `MinishCapRecomp` publishes a new release.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/profiles-dark.webp">
  <img src="docs/screenshots/profiles-light.webp" alt="Minish Cap Launcher Plus Profiles view">
</picture>

## Build the launcher

```zsh
./build.sh --open     # builds, signs and installs ~/Applications/MinishCapLauncherPlus.app
swift test            # unit tests
```

## Credits and license

Minish Cap Launcher Plus is MIT licensed (see `LICENSE`).

- [MinishCapRecomp](https://github.com/mstan/MinishCapRecomp) and [gbarecomp](https://github.com/mstan/gbarecomp)
  by mstan, under PolyForm Noncommercial 1.0.0. The launcher builds them on your Mac; it ships neither.
- The symbol names come from the [zeldaret/tmc](https://github.com/zeldaret/tmc) decompilation.
- Shared code: [GBALauncherKit](https://github.com/matguitarist/GBALauncherKit),
  [ShaderKit](https://github.com/matguitarist/ShaderKit) and
  [AchievementsKit](https://github.com/matguitarist/AchievementsKit).

The Legend of Zelda and The Minish Cap are trademarks of Nintendo. This project is not affiliated with Nintendo.
