# Minish Cap Launcher Plus

> [English version](README.md)

Un lanceur natif pour Mac à puce Apple qui compile et lance
[MinishCapRecomp](https://github.com/mstan/MinishCapRecomp), le portage natif de The Legend of Zelda:
The Minish Cap, à partir de votre propre ROM, directement sur votre Mac.

**[Télécharger Minish Cap Launcher Plus](https://github.com/matguitarist/MinishCapLauncherPlus/releases/latest/download/MinishCapLauncherPlus.dmg)** (macOS 26 ou plus récent, puce Apple)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/play-dark.webp">
  <img src="docs/screenshots/play-light.webp" alt="Page Jouer de Minish Cap Launcher Plus">
</picture>

Il vous faut votre propre copie de The Legend of Zelda: The Minish Cap (USA). Minish Cap Launcher Plus ne
télécharge, ne copie et ne distribue jamais de ROM, de BIOS ni d’illustrations de Nintendo, et n’inclut aucun
fichier du jeu : il récupère le code source ouvert du jeu sur GitHub, génère le jeu à partir de votre ROM sur
votre Mac et le compile sur place. Aucun fichier BIOS n’est nécessaire.

La compilation demande les Command Line Tools gratuits d’Apple ; le lanceur propose de les installer. Il
récupère tout le reste lui-même, épinglé et vérifié : CMake et Ninja depuis leurs versions publiées, SDL2 et
FreeType compilés depuis leurs sources. Pas besoin de Homebrew. Une première compilation prend quelques minutes.

## Compiler le lanceur

```zsh
./build.sh --open     # compile, signe et installe ~/Applications/MinishCapLauncherPlus.app
swift test            # tests unitaires
```

## Crédits et licence

Minish Cap Launcher Plus est sous licence MIT (voir `LICENSE`).

- [MinishCapRecomp](https://github.com/mstan/MinishCapRecomp) et [gbarecomp](https://github.com/mstan/gbarecomp)
  par mstan, sous PolyForm Noncommercial 1.0.0. Le lanceur les compile sur votre Mac ; il ne distribue ni l’un ni l’autre.
- Les noms de symboles viennent de la décompilation [zeldaret/tmc](https://github.com/zeldaret/tmc).
- Code partagé : [GBALauncherKit](https://github.com/matguitarist/GBALauncherKit),
  [ShaderKit](https://github.com/matguitarist/ShaderKit) et
  [AchievementsKit](https://github.com/matguitarist/AchievementsKit).

The Legend of Zelda et The Minish Cap sont des marques de Nintendo. Ce projet n’est pas affilié à Nintendo.
