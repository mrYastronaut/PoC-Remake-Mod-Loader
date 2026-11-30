<p align="center">
  <img src="game/assets/icons/launcher.svg" width="112" height="112" alt="PoC Remake icon">
</p>

# Yu-Gi-Oh! Power of Chaos Remake: Mod Loader

**English** | [Español](README.es.md)

An unofficial fork of the **[Yu-Gi-Oh! Power of Chaos Remake](https://github.com/Johanfer12/Yu-Gi-Oh-Power-of-Chaos-Remake)** by Johanfer12. It adds a **mod loader**: mods can add cards with their art, change what the CPU decks contain, and ship scripted card effects, without touching your converted game data.

> **Credit where it is due.** The remake itself (the Godot engine port, the launcher, the importer, Android support and everything else not listed under [What this fork adds](#what-this-fork-adds)) is the work of **Johanfer12** and the project's contributors. Please support the original project: **https://github.com/Johanfer12/Yu-Gi-Oh-Power-of-Chaos-Remake**

## Contents

- [What this fork adds](#what-this-fork-adds)
- [Using mods](#using-mods)
- [Making mods](#making-mods)
- [Get this build](#get-this-build)
- [Updates and staying in sync with the original](#updates-and-staying-in-sync-with-the-original)
- [Getting started with the games](#getting-started-with-the-games)
- [Current limits](#current-limits)
- [Credits](#credits)
- [Project status and notices](#project-status-and-notices)

## What this fork adds

- **A Mods screen in the launcher.** Install a mod from a `.zip`, enable or disable it, change the load order, or remove it. Changes apply immediately.
- **Custom cards.** Mods add monsters, spells and traps with names, descriptions, stats and card art in `cards.json`. Each card keeps a stable internal id, so decks, saves and replays survive reinstalling.
- **CPU deck patches.** Mods can change what the computer opponents' decks contain (`deck_patches.json`).
- **Scripted card effects.** A mod can include GDScript files that react to duel events, change stats, forbid attacks, position changes or Tribute use, pay or gain Life Points and more. Scripts are on whenever their mod is enabled.
- **Copy limits and reward drops.** Per-card `limit` and `reward_weight` values, and a `revive_by` setting so revival cards can list a mod monster.
- **No changes to your game.** Mods live in `PoC Data/mods/` and only add or override files in the launcher's resource index at start-up. Disabling or removing a mod restores the game exactly.
- **Tests and tooling.** Mod validation (`python -m pocx.mods validate`), headless Godot test suites for the loader, and an example mod in [`docs/examples/dummy-card-mod`](docs/examples/dummy-card-mod).

The loader contains **no mod content**. Individual mods, such as card packs, are distributed separately by their authors.

## Using mods

1. In the launcher, open **Mods** (the package button at the bottom left, next to the gear and the speaker). A gold dot on it means at least one mod is active.
2. Click **Install .zip…** and choose the mod. Installing does not enable it.
3. Tick the mod to enable it. If it needs other mods, those are enabled before it.
4. Use the arrows to set the load order. Later mods override earlier ones.
5. A mod card shows in the deck editor once it is in your collection, for example as a duel reward. [docs/MODDING.md](docs/MODDING.md) explains how mod cards are owned and dropped.

**Only install mods from authors you trust.** A mod can include scripts, and scripts run code together with the game.

## Making mods

The full reference is [docs/MODDING.md](docs/MODDING.md): the `mod.json` manifest, the card schema, deck patches, script hooks, events, rules and actions. Start from the example in `docs/examples/dummy-card-mod`, and check your work with:

```powershell
$env:PYTHONPATH = "tools"
python -m pocx.mods validate path\to\my-mod
```

> **Preview API.** The mod format is `api: 1` and may still change.

## Get this build

This fork does not publish a ready-made EXE. Run it from source:

**Requirements:** Godot 4.7.2 and Python 3.12 or newer.

```powershell
git clone https://github.com/mrYastronaut/PoC-Remake-Mod-Loader.git
cd PoC-Remake-Mod-Loader
python -m pip install ./tools
godot --editor --path game
```

Run `game/project.godot` from the editor. If Python is in a virtual environment, launch Godot from a shell with that environment activated. Source-based imports need 7-Zip available through `PATH` or its usual Windows installation location.

Do **not** download the EXE from the original project's releases if you want mods: that build is the original project's code and has no mod loader.

Run the loader's tests (they do not need original game data):

```powershell
godot --headless --path game --import
godot --headless --path game --script res://tests/mod_registry_test.gd -- --storage=<empty folder> --data=<empty folder>
$env:PYTHONPATH = "tools"
python -m unittest tools/tests/test_mods.py
```

The other suites are listed in [docs/MODDING.md](docs/MODDING.md#tooling).

## Updates and staying in sync with the original

- **Do not use the launcher's update button to update this build.** The in-game updater checks the *original* project's releases and would replace the EXE with the original build, removing the mod loader.
- This fork follows the original's `main`, so bug fixes and new features arrive by merging it:

```
git remote add upstream https://github.com/Johanfer12/Yu-Gi-Oh-Power-of-Chaos-Remake.git
git fetch upstream
git merge upstream/main
```

Conflicts can only occur in the files the loader modifies (see [Credits](#credits)). Resolve them, regenerate `PUBLICATION_MANIFEST.json` with `tools/prepare_public.py`, and run the tests above.

## Getting started with the games

The launcher, importer and play options are unchanged from the original project. In short:

1. Put the game you want to add (an ISO or an installed game folder) through **ADD YOUR RESOURCES**, then click **Build**.
2. Click the prepared game's logo to play. **One game is enough to start**; the others can be added later.

Your ISO images and converted resources stay on your computer. No original game data is included in this repository. Resources, saves and settings are stored in the `PoC Data` folder.

For everything else (supported editions, launcher settings, Joey LAN, voice packs, deck and replay import, Android and the private `.pck` resource pack), read the **[original project's README](https://github.com/Johanfer12/Yu-Gi-Oh-Power-of-Chaos-Remake#readme)** and its [release notes](https://github.com/Johanfer12/Yu-Gi-Oh-Power-of-Chaos-Remake/releases).

## Current limits

- **Early preview.** The loader has been tested with automated headless suites on top of upstream alpha.51. It has not been played through extensively in the real game, and Android and the native file picker are untested with mods.
- **Mod cards are not in exported `system.dat` files.** They are kept in `system.json` and dropped when a `system.dat` is imported.
- **No divine attribute icon yet.** Use `dark` or `light` as a stand-in.
- **Not implemented yet:** rules for "cannot be attacked" and "cannot be Special Summoned", attack and battle-damage events, draw and Special Summon actions, a LAN mod-version check, and installing a mod from a folder or URL.

See [docs/MODDING.md](docs/MODDING.md) for the full list.

## Credits

- **[Johanfer12](https://github.com/Johanfer12)** and the contributors of the [original Power of Chaos Remake](https://github.com/Johanfer12/Yu-Gi-Oh-Power-of-Chaos-Remake): the engine port, the launcher, the importer, the Android build and the artwork and tools that make this project possible. This fork is built on their work and is not their release.
- **[masxrenpy](https://github.com/masxrenpy)**: the Android touch-menu and ARMv7 contributions in the original project.
- **Godot Engine** and the other third-party components listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Konami**: Yu-Gi-Oh! and the original Power of Chaos games, their art, voices and music, are the property of their respective owners.

Files this fork changes in the original project: `autoload/assets.gd`, `card_db.gd`, `save_data.gd`, `core/native_card_limits.gd`, `duel/core/card_tables.gd`, `duel.gd`, `duel_base.gd`, `duel_port_b.gd`, `duel_port_l.gd`, `duel/joey/joey_base.gd`, the deck editor, the duel dialog, list and result windows, `duel_scenario.gd`, `normal_duel.gd`, the launcher controls and tooltips, the READMEs and `tools/prepare_public.py`. The mod loader files are new.

## Project status and notices

This is an independent, unofficial fork of an independent, unofficial project. It is not affiliated with or endorsed by the original games' publishers or rights holders, nor by the original remake's author. Game names identify compatible titles; their assets and trademarks remain with their respective owners.

The loader's changes follow the original project's notices. The project-authored build and publication tools listed in [NOTICE](NOTICE) are available under the [Apache License 2.0](LICENSES/Apache-2.0.txt); keep the license and applicable attribution notices when redistributing them. The scope is limited to those files. The game implementation includes work derived through reverse engineering, and its provenance and licensing remain under review, as stated by the original project. Rights in the original games, their assets and trademarks remain with their respective holders.

Third-party components retain their own licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Please do not distribute original card art, voices or music through this repository or in mods you publish unless you hold the rights to them.
