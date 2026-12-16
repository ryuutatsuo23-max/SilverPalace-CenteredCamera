# Silver Palace Camera+

Keep your character centered, zoom while riding or flying, and switch to first person on foot. Press **Home** for **On foot**, **Mount** and **Combat** settings.

**Formerly CenteredCamera.** The installer, mod folder and preferences still use the CenteredCamera name. Existing installs and download links continue to work.

**[Download V6.16.4 for Windows x64](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v6.16.4/CenteredCamera-V6.16.4-Install.zip)** · [Release notes](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/tag/v6.16.4) · [Report a problem](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/issues/new?template=camera.md)

Tested on **Silver Palace Global 1.0.1.11** with Aurora. This unofficial, unsigned mod uses UE4SS to change camera and visibility settings in memory. Crashes and account bans are possible.

## New in V6.16.4

**Keep visible up close** is now the **Censor** switch next to **Mod on**. Open **Home**, hold **Alt** and click it from any tab. This controls camera fading only. It leaves outfits and game assets alone.

| Setting | What to expect |
| --- | --- |
| **Censor on** | The game handles fading. This is the default for new installs. |
| **Censor off** | Your character, nearby pedestrians and your mount stay visible up close. Pedestrians can walk through you without turning transparent. Trees and other scenery can still fade so you can see your character. |

If you enabled **Keep visible up close** in V6.15.7, your saved choice now appears as **Censor off**. You can use it with third person or first-person **Body**. **Hidden** still hides your own character. Avoid combining it with a separate visibility mod.

This release also removes a repeated NPC search that caused periodic stalls in testing. It keeps boost zoom, combat transitions and the three menu styles.

## Install or update

1. Close the game. Disable the separate CameraUnlock mod if you use it.
2. Extract **CenteredCamera-V6.16.4-Install.zip** outside the game folder. Keep **Setup.exe** and **Files** together.
3. Run **Setup.exe**, check the game folder and click **Install / update**. Launch the game as usual.

UE4SS is included. Setup upgrades standard V5, V6.14, V6.14.1 and V6.15.7 installs and keeps your preferences. If Setup flags a conflict, check the file before continuing.

**Using other mods?** Setup enables the shared UE4SS viewport tick for flight and combat. It backs up recognized settings before changing them and stops on unknown settings. [How to restore the previous setting](PackageReadme.txt)

## Choose your menu

![Compact camera menu with direct choices](docs/compact.png)

**Compact** opens by default. Hold **Alt** and click **Style** to try [Nocturne](docs/nocturne.png) or [Ivory](docs/ivory.png). The menu remembers your choice. The highlighted tab is the one you’re editing. A small diamond marks the camera currently in use.

## Play

- **Scroll up** to zoom in and **down** to zoom out. The maximum is 800. Walls can push the camera closer.
- **Flight** uses your Mount settings. Scroll from 200 to 800 while boosting. In combat, the camera eases back to center after switches and returns to your on-foot zoom when the fight ends. The game controls aiming and Ultimate animations.
- **Home** opens and closes settings. Hold **Alt** to click a choice or drag the title. You can also use the arrow keys and **Page Up / Page Down**. Preferences save automatically.
- **First person** is optional. Under **On foot**, set **First person** to **Hidden** or **Body**, scroll in to 40, pause and scroll in once more. Scroll out to exit. For riding, enable **First person** under **Mount** and scroll past 200 on the ground.
- **To switch off**, return to third person and open **Home**. Hold **Alt** and click **Mod on** in the top right of any tab. This also works while mounted. Home stays available. If you see **Restart needed**, restart the game to apply the change.

## Known issues

The visibility switch pauses during recognized combat, aiming and cinematic cameras. At very close range the camera can still pass inside a model. Walls and tight spaces can move the camera closer. Combat detection and first person are experimental. A skill or cutscene can take over, and the mod may miss a fight. In **Body** view you might see your collar when starting or stopping a sprint. Try **Hidden** if it gets in the way.

## After a game update

Run **Check** before playing. If the game build has changed, **Check** leaves the existing mod in place. Close the game, choose **Remove V6.16.4** and wait for a compatible release. Removal keeps your preferences, the shared UE4SS loader and its settings.

[Controls and full removal](PackageReadme.txt) · [Verify or build from source](BUILD.md) · [MIT license](LICENSE)

Created by DragoHorse, with thanks to [Rlcc7000](https://gamebanana.com/mods/757479) for the original CameraUnlock research and the [UE4SS team](https://github.com/UE4SS-RE/RE-UE4SS) for the runtime.
