# CenteredCamera for Silver Palace

Keep your character centered and your chosen zoom when you walk, sprint or stop. Press **Home** to set up separate views for **On foot**, **Mount** and **Combat**.

**[Download V6.14 for Windows x64](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v6.14.0/CenteredCamera-V6.14-Install.zip)** · [Release notes](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/tag/v6.14.0) · [Report a problem](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/issues/new?template=camera.md)

Tested on **Silver Palace Global 1.0.1.8** with Aurora. This unofficial, unsigned mod uses UE4SS to change the camera in memory. Crashes and account bans are possible.

## Install or update from V5

1. Close the game. Disable the separate CameraUnlock mod if you use it.
2. Extract **CenteredCamera-V6.14-Install.zip** outside the game folder. Keep **Setup.exe** and **Files** together.
3. Run **Setup.exe**, check the game folder and click **Install / update**. Launch the game as usual.

UE4SS is included. Setup recognizes the original V5 files. If it finds a modified camera script or a conflicting loader, stop and check the file before continuing.

## Play

- **Scroll up** to zoom in and **down** to zoom out. The maximum is 800. Walls can push the camera closer.
- **Home** opens and closes settings. Hold **Alt** to click or drag the title. You can also use the arrow keys and **Page Up / Page Down**. Preferences save automatically.
- **First person** is optional. Under **On foot**, set **First-person view** to **Hidden** or **Body**, scroll in to 40, pause and scroll in once more. Scroll out to exit. For riding, enable **First-person zoom** under **Mount** and scroll past 200 on the ground.
- **To switch off**, return to third person and choose **Home → On foot → Camera mod → Off**. This also works while mounted. Home stays available. If you see **Restart pending**, restart the game to apply the change.

## Known issues

**Fast flight** can hold the old zoom during a boost. Pick your zoom before boosting or briefly release boost until the camera catches up. You can do this with stamina left.

First person and combat are experimental. A collar may appear when sprinting in Body view. Try Hidden if clothing gets in the way. Combat detection can miss a fight. Ultimates and cutscenes can take over the camera.

## After a game update

Run **Check** before playing. If the game build has changed, **Check** leaves the existing mod in place. Close the game, choose **Remove V6.14** and wait for a compatible release. Removal keeps your preferences and the shared UE4SS loader.

[Controls and full removal](PackageReadme.txt) · [Verify or build from source](BUILD.md) · [MIT license](LICENSE)

Created by DragoHorse, with thanks to [Rlcc7000](https://gamebanana.com/mods/757479) for the original CameraUnlock research and the [UE4SS team](https://github.com/UE4SS-RE/RE-UE4SS) for the runtime.
