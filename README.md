# Camera+ v6.19.0 for Silver Palace

**Community development is welcome.** [Start contributing](CONTRIBUTING.md) or [run the Survey 53 lab offline](lab/README.md). Survey 53 is experimental. The stable download below remains v6.19.0.

Choose your camera height, frame your character on either side and keep separate indoor and outdoor zoom distances. Press **Home** during exploration to get started.

For Aurora on Windows. Includes Censor Remover v0.3.4 and unlocked camera angles. No UE4SS or external scripts required.

[**Download Camera+ v6.19.0**](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v6.19.0/SilverPalace-CameraPlus-Aurora-v6.19.0.zip) · [Release notes and checksum](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/tag/v6.19.0) · [Standalone editions](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/tag/v0.3.4) · [Report a problem](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/issues/new?template=camera.md)

**Use one edition at a time.** If you prefer the familiar off-center framing and the game's own zoom, try [Original Framing + Unlocked Angles](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/tag/v0.3.4). It has no Camera+ menu.

## Install or update

1. Close Silver Palace. Disable your previous Camera+ or CenteredCamera build, standalone Censor Remover, Censor Toggle, Solid Characters and other mods replacing the same camera or navigation files.
2. In Aurora, choose **Add Mods → Install from Archive**, select the Camera+ ZIP and enable **Camera+**. Keep the PAK, UTOC and UCAS together.
3. Launch through Aurora. On foot in open space, press **Home** or your saved menu key. Hold **Home** for two seconds during exploration to restore the default menu key.

To undo the update, close Silver Palace, disable Camera+ and re-enable your previous edition.

## What's new in v6.19.0

- **Frame a seated shot.** Open the menu on a bench, sofa or chair. Lower the camera to show more of the outfit, move it sideways or pull back. Camera+ remembers the shot for your next seat.
- **Keep your framing.** The camera blends back as you stand up, holds the street view through Esc and returns from right-click zoom in one movement. Quick mounts, sprint dismounts, character swaps and doorways have smoother transitions.
- **Keep your height.** Exiting first person restores your chosen third-person height, including after repeated exits with Show body. First person also holds more reliably through doorways.
- **Stay visible.** Censor Remover v0.3.4 improves seated visibility at steep angles, including when switching windows. Scenery can still fade.

## Seated controls

While seated, press **Home → Camera**. Wait for the seat to settle, then switch **Seat framing** on with **Right**. Adjust **Seat distance** (30–1000), **Seat height** (−80 to +80) and **Seat side** (−96 to +96) with **Left** and **Right**. For a lower portrait, try distance 110, height −20 and side −8.

Your seated shot is separate from your standing settings. It stays in place through Alt+Tab while the same seat is active. Press **Right** on Seat framing again to stop automatic recall. **Left** on that row clears the saved shot. On some interactions the menu says **Interact**. First person is for use on foot.

## Controls on foot and mounted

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

**Indoor zoom** lets you go beyond 300 indoors up to 1000 with Extended zoom on. Press Right to toggle it or Left to bind a shortcut. Walls can still shorten the view.

Height and offset are shared across characters. When you reset a number, release Alt to see the new framing. Your on-foot zoom stays saved while you ride. If you mounted at an extended distance and scrolled closer, scroll out one more notch at the usual wide limit to return to that distance. Speed and boost still change the field of view.

## First person is experimental

Enter on foot. Eye height adapts to supported characters. Turn on **Show body** to see your outfit. Some poses, hair and accessories may still clip. Turn Show body off if the view is blocked. With **Scroll out to exit** on, scroll outward once to return to third person. You can also switch First person off in the panel. Press Left on the first row to fold or expand the options.

## Limits and feedback

Automatic Observe is disabled during on-foot exploration indoors and outdoors. Mounted Observe and F6 keep their own controls. Walls can shorten the view. Aiming, combat, dialogue and scripted scenes can interrupt the camera. Scenery and characters can still fade in some situations. If a nearby NPC fades in F6, exit, zoom in slightly and reopen F6 while standing still.

If a game update causes problems, disable Camera+ and relaunch. For [feedback](https://gamebanana.com/mods/758321), include your game version, active mods, camera settings and steps to reproduce the issue. Hide your UID and local paths in screenshots and reports.

## Testing and support

The camera changes were playtested on Silver Palace Global for Windows x64 with Aurora. Five raised first-person exits recovered +25 on the next reading. The café chair, sofa and outdoor bench returned smoothly in the latest normal-load tests. Frame stalls can still affect transitions. The packaged public build was verified offline.

Keep the local settings and reports under `SilverPalace/Saved` private. If startup or quest tracking breaks, disable the mod and relaunch. Crashes or account penalties are possible.

Thanks to FransizSef for the raised-camera examples and to the community for the rotation lag tip.

By DragoHorse. Thanks to [Murasaki](https://github.com/MurasakiYou/silver-palace-bureau/releases/tag/v1.0.0) for Solid Characters v2 and Free Camera Pitch. Both MIT notices are included. Unofficial mod. Use at your own risk.

[Build the Aurora edition](aurora/README.md) · [Packaged player guide](aurora/GUIDE.md) · [Legacy UE4SS edition](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/tree/v6.16.4)
