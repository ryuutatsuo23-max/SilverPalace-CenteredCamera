# Silver Palace Camera+ v6.17.0 for Aurora

Zoom from a close-up to a wide view, ride or fly with the camera centered, or switch to an over-the-shoulder view on foot. Camera+ includes Censor Remover v0.3.3 and the F6 fixes. **Install Camera+ on its own. No UE4SS required.**

[Download Camera+ for Aurora](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v6.17.0/SilverPalace-CameraPlus-Aurora-v6.17.0.zip) · [Release notes](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/tag/v6.17.0) · [Report a problem](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/issues/new?template=camera.md)

**First person is experimental and a work in progress.** It starts off. Some characters, outfits and animations may clip or have limited body support.

## Install or switch editions

1. Close Silver Palace. Disable any earlier Camera+ or CenteredCamera install, including test builds and the legacy UE4SS version. Disable Censor Toggle, Censor Remover, Solid Characters and other mods replacing the same navigation or camera files.
2. In Aurora, choose **Add Mods → Install from Archive** and select the Camera+ ZIP. Keep the PAK, UTOC and UCAS together. The GitHub source archives are for developers.
3. Enable Camera+ and launch through Aurora. To uninstall, close the game, disable Camera+ in Aurora and relaunch.

Prefer the original camera or a simple centered view? Choose one [standalone Censor Remover edition](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/tag/v0.3.3) instead. Use only one edition at a time.

## Controls

Press **Home** during exploration to open or close settings. Hold **Alt** to click a switch, drag the panel by its title or click **X**. Release Alt for mouse look. On the keyboard, **Up/Down** select a row and **Right** applies it.

| Setting | How it works |
| --- | --- |
| First person | Try the eye-level view on foot indoors or outside. Use **+ / −** or **Left** to show or hide its two options. Closing the menu leaves your view active. |
| ↳ Scroll out to exit | One outward notch returns to the previous zoom. Turn this off to exit with the First person switch. |
| ↳ Show body | Optional in first person. Look down to see the body while the head stays hidden. This resets when you leave first person. Turn it off if the view clips. |
| Shoulder view | Frames your character on the left in third person on foot. Switch it off for a centered view. |
| Scroll sensitivity | Use **< / >** or **Left/Right** to cycle through Game, Fine, Normal and Fast on foot. Fine makes the smallest adjustments. |
| Menu key | Select the row, release Alt and press a free key within 12 seconds. Esc cancels. Hold **Home** for two seconds in gameplay to restore the default. |

The mouse wheel works with the panel open or closed. The menu key and sensitivity are saved. Outdoor zoom ranges from 100 to 800 on foot and 200 to 800 mounted, including flight boost. Indoor zoom is 120 to 180. Walls and the game's own transitions can limit your view.

## Camera Mode and limits

- Mounting, switching characters, combat and F6 can end first person. The game controls special scenes and combat framing.
- In F6 Camera Mode, nearby NPCs already protected while walking can stay solid when the scene freezes with the lens close, even before you move it. If another NPC fades, move the lens slightly or leave with Esc and reopen F6 while standing still.
- Scenery can still fade. Brief character fading is possible during or after combat, especially when looking straight up between attacks. Dialogue and menus can pause visibility changes. Outfits are unchanged.

The Aurora test build was playtested on Silver Palace Global for Windows x64, including indoor and outdoor frozen F6 openings. The public package was verified offline. This unofficial mod carries a risk of crashes or account penalties. If startup or quest tracking breaks after an update, disable it and relaunch.

For support, include the game version, mod version, other active mods and steps to reproduce the issue. Local settings are in `DragoHorse_CameraPlusControls.txt` under `SilverPalace/Saved`. The CameraPlusStatus, CensorStatus and AnglesStatus reports there record requests and readings. Hide your UID and local paths before sharing.

## Credits and source

By **DragoHorse**. Thanks to **Murasaki** for [Solid Characters v2 and Free Camera Pitch](https://github.com/MurasakiYou/silver-palace-bureau/releases/tag/v1.0.0). Both MIT notices are included. Silver Palace and its assets belong to their owners.

[Build the Aurora edition](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/tree/v6.17.0/aurora) · [Previous UE4SS edition and its separate instructions](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/tree/v6.16.4)
