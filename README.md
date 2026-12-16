# CenteredCamera for Silver Palace

Keep your character centered and your chosen zoom when you walk, sprint or stop. Press **Home** to set up separate views for **On foot**, **Mount** and **Combat**.

**[Download V6.15.7 for Windows x64](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v6.15.7/CenteredCamera-V6.15.7-Install.zip)** · [Release notes](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/tag/v6.15.7) · [Report a problem](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/issues/new?template=camera.md)

Tested on **Silver Palace Global 1.0.1.8** with Aurora. This unofficial, unsigned mod uses UE4SS to change the camera in memory. Crashes and account bans are possible.

## New in V6.15.7

- Zoom from **200 to 800** while boosting in flight. You can keep turning as you scroll.
- After switching characters, the camera eases back to center. When combat ends, it returns smoothly to your on-foot zoom. The game still handles aiming and Ultimate animations.
- Want to see your character at close range? Turn on **On foot → Keep visible up close**. It starts off and applies to third person.

## Install or update

1. Close the game. Disable the separate CameraUnlock mod if you use it.
2. Extract **CenteredCamera-V6.15.7-Install.zip** outside the game folder. Keep **Setup.exe** and **Files** together.
3. Run **Setup.exe**, check the game folder and click **Install / update**. Launch the game as usual.

UE4SS is included. Setup upgrades standard V5, V6.14 and V6.14.1 installs and keeps your preferences. If Setup flags a conflict, check the file before continuing.

**Using other mods?** Setup enables the shared UE4SS viewport tick for flight and combat. It backs up recognized settings before changing them and stops on unknown settings. [How to restore the previous setting](PackageReadme.txt)

## Choose your menu

![Compact camera menu with direct choices](docs/compact.png)

**Compact** opens by default. Hold **Alt** and click **Style** to try [Nocturne](docs/nocturne.png) or [Ivory](docs/ivory.png). The menu remembers your choice. The highlighted tab is the one you’re editing. A small diamond marks the camera currently in use.

## Play

- **Scroll up** to zoom in and **down** to zoom out. The maximum is 800. Walls can push the camera closer.
- **Home** opens and closes settings. Hold **Alt** to click a choice or drag the title. You can also use the arrow keys and **Page Up / Page Down**. Preferences save automatically.
- **First person** is optional. Under **On foot**, set **First person** to **Hidden** or **Body**, scroll in to 40, pause and scroll in once more. Scroll out to exit. For riding, enable **First person** under **Mount** and scroll past 200 on the ground.
- **To switch off**, return to third person and press **Home** and click **Mod on** in the top right of any tab. This also works while mounted. Home stays available. If you see **Restart needed**, restart the game to apply the change.

## Known issues

Walls and tight spaces can move the camera closer. Combat detection and first person are experimental. A skill or cutscene can take over, and the mod may miss a fight. In **Body** view you might see your collar when starting or stopping a sprint. Try **Hidden** if it gets in the way.

## After a game update

Run **Check** before playing. If the game build has changed, **Check** leaves the existing mod in place. Close the game, choose **Remove V6.15.7** and wait for a compatible release. Removal keeps your preferences, the shared UE4SS loader and its settings.

[Controls and full removal](PackageReadme.txt) · [Verify or build from source](BUILD.md) · [MIT license](LICENSE)

Created by DragoHorse, with thanks to [Rlcc7000](https://gamebanana.com/mods/757479) for the original CameraUnlock research and the [UE4SS team](https://github.com/UE4SS-RE/RE-UE4SS) for the runtime.
