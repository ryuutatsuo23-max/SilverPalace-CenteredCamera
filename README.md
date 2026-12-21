# Camera+ v6.18.0 for Silver Palace

Choose your camera height, frame your character on either side and keep separate indoor and outdoor zoom distances. Press **Home** during exploration to get started.

For Aurora on Windows. Includes Censor Remover v0.3.3 and unlocked camera angles. No UE4SS or external scripts required.

[**Download Camera+ v6.18.0**](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v6.18.0/SilverPalace-CameraPlus-Aurora-v6.18.0.zip) · [Release notes and checksum](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/tag/v6.18.0) · [Standalone editions](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/tag/v0.3.3) · [Report a problem](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/issues/new?template=camera.md)

**Use one edition at a time.** If you prefer the familiar off-center framing and the game's own zoom, try [Original Framing + Unlocked Angles](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/tag/v0.3.3). It has no Camera+ menu.

![Camera+ menu with Camera and First person tabs shown side by side](docs/menu-v6.18.0.png)

*The game shows one tab at a time. Insert is an example of a custom shoulder shortcut.*

## Install or update

1. Close Silver Palace. Disable your previous Camera+ or CenteredCamera build, standalone Censor Remover, Censor Toggle, Solid Characters and other mods replacing the same camera or navigation files.
2. In Aurora, choose **Add Mods → Install from Archive**, select the Camera+ ZIP and enable **Camera+**. Keep the PAK, UTOC and UCAS together.
3. Launch through Aurora. On foot in open space, press **Home** or your saved menu key. Hold **Home** for two seconds during exploration to restore the default menu key.

To undo the update, close Silver Palace, disable Camera+ and re-enable your previous edition.

## What changed since v6.17.0

- The menu opens on **Camera**. Switch tabs with **Page Up** or **Page Down**. Both tabs remember your selected row during the session.
- Adjust height and shoulder position on foot and on horseback. Bind a shortcut to switch between centered and shoulder framing.
- Scrolling is smoother. The camera remembers outdoor and indoor distances separately and handles doorways, character switches and moving dismounts more smoothly.
- **Extended zoom** adds closer and wider views. Nearby NPCs should stay solid when you enter F6 from maximum extended zoom.
- First person follows character changes on foot. **Show body** improves outfit visibility and head shadows during movement and idle animations.

## Controls

For a slightly higher view, try **Home → Camera → Camera height → +10**. To get a centered close-up, bind a **Shoulder key** and tap it once while Shoulder view is on. Tap it again to return to the same side.

Use **Up** and **Down** to select a row. Press **Right** to toggle or apply. Hold **Alt** to click a tab, change a setting or drag the title. Release Alt to return to mouse look. Press your menu key again to close.

| Camera setting | How to use it |
| --- | --- |
| Shoulder view | Switch on for off-center framing on foot and during ground rides. Switch off to center. |
| Scroll sensitivity | Choose Game, Fine, Normal or Fast for on-foot zoom. The game controls ordinary mounted stops. |
| Menu key and Shoulder key | Press Right, then press an unused key. Shoulder key is optional. Press Left on that row to clear it. |
| Extended zoom | Expands the outdoor range from 100–800 to 80–1000 and the indoor range from 120–180 to 90–300. Switching it off brings both saved distances back within the usual limits. |
| Camera height | Use Left and Right to adjust third-person height from −40 to +60 in steps of five. Alt-click the number to reset to 0. |
| Shoulder offset | With Shoulder view on, choose 8 to 64 units on either side. Positive puts your character on the left. Negative puts them on the right. Alt-click the number to restore +32. |

Height and offset are shared across characters. When you reset a number, release Alt to see the new framing. Your on-foot zoom stays saved while you ride. If you mounted at an extended distance and scrolled closer, scroll out one more notch at the usual wide limit to return to that distance. Speed and boost still change the field of view.

## First person is experimental

Enter on foot. Eye height adapts to supported characters. Turn on **Show body** to see your outfit. Some poses, hair and accessories may still clip. Turn Show body off if the view is blocked. With **Scroll out to exit** on, scroll outward once to return to third person. You can also switch First person off in the panel. Press Left on the first row to fold or expand the options.

## Limits and feedback

Automatic Observe is disabled during on-foot exploration indoors and outdoors. Mounted Observe and F6 keep their own controls. Walls can shorten the view. Closing the map may cause a brief adjustment. Aiming, combat, dialogue and scripted scenes can interrupt the camera. Scenery and characters can still fade in some situations. If a nearby NPC fades in F6, exit, zoom in slightly and reopen F6 while standing still.

If a game update causes problems, disable Camera+ and relaunch. For [feedback](https://gamebanana.com/mods/758321), include your game version, active mods, camera settings and steps to reproduce the issue. Hide your UID and local paths in screenshots and reports.

## Testing and support

The public ZIP passed 978 camera scenarios and 14 F6 visibility checks offline. Release candidates were tested in Silver Palace Global on Windows x64. At the fountain, both nearby NPCs stayed solid in F6 at maximum extended zoom, even with a downward tilt. The final package uses the RC3 game logic with updated version labels, metadata and instructions.

Keep the local settings and reports under `SilverPalace/Saved` private. If startup or quest tracking breaks, disable the mod and relaunch. Crashes or account penalties are possible.

By DragoHorse. Thanks to [Murasaki](https://github.com/MurasakiYou/silver-palace-bureau/releases/tag/v1.0.0) for Solid Characters v2 and Free Camera Pitch. Both MIT notices are included. Unofficial mod. Use at your own risk.

[Build the Aurora edition](aurora/README.md) · [Packaged player guide](aurora/GUIDE.md) · [Legacy UE4SS edition](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/tree/v6.16.4)
