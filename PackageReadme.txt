CenteredCamera V6.16.4   /   Silver Palace Global   /   Windows x64

Press Home to open or close camera settings. Hold Alt to click the
choices or arrows or drag the title. Alt + double-click the title to reset its
position. Arrow keys select and adjust settings. Page Up and Page Down
change tabs. If the panel is missing, try borderless mode.

Click Style to cycle through Compact, Nocturne and Ivory. Your choice
saves automatically. A diamond marks the camera currently in use.

Release Alt to zoom with the wheel. Scroll up to move closer, down to
move away. Each tab has its own maximum and sensitivity. Menu choices
save in CenteredCamera-v6.ini. Wheel zoom is temporary.

On foot     40 to 800, starts at 800. Choose Hidden or Body for an
            optional first-person view. Scroll to 40, pause and scroll
            in again. Scroll out to return. Body can show clothing
            during sprint transitions.
Mount       200 to 800, starts at 480. Enable First person and
            scroll past 200 on the ground. Try High if the mount blocks
            the view. Flight uses third person. Scroll while boosting
            to adjust zoom. Walls and obstacles can limit the view.
Combat      180 to 800, starts at 420. Combat detection is experimental.
            Select Game under Combat camera to use the game’s own view.
            The game controls aiming, Ultimates and cutscenes. Custom
            zoom eases back after a switch and returns to your on-foot
            distance when combat ends.

Censor on/off
-------------
Hold Alt and click Censor beside Mod on in any tab. This controls the
close-up fade for characters, pedestrians and your mount. It changes
neither character outfits nor game assets.

Censor on   The game handles fading. This is the default.
Censor off  Keeps characters visible up close and when walking through
            pedestrians. Scenery can still fade to keep you in view.

Previously enabled Keep visible up close? Your saved choice now shows
as Censor off and also applies to nearby NPCs and your mount. No separate
visibility mod is needed. Avoid combining visibility mods. The switch
pauses for recognized combat, aiming and cinematic cameras. First-person
Hidden and Body still control which parts of your character are shown.
The camera can still clip inside a model at very close range.

To turn the camera changes off while playing, use third person on foot
or on your mount. Click Mod on at the top right of any tab. Home
stays available. Restart the game if the menu says Restart needed.
Off leaves UE4SS loaded.

Before using this mod
---------------------
This is an unofficial native mod. UE4SS changes camera and visibility settings
in memory. It can cause crashes or an anti-cheat account ban. There is no
guarantee that the game permits mods. The installer and mod DLLs are
unsigned. Review the source on GitHub and only use a copy you trust.
Setup works offline and never launches the game or changes Aurora.

Install or repair
-----------------
1. Close Silver Palace. Extract the entire ZIP to a normal folder
   outside the game. Keep Setup.exe and the Files folder together.
2. Double-click Setup.exe. Confirm the game folder, or browse to
   Silver Palace or SilverPalace\Binaries\Win64. Click Check.
3. Click Install / update and review the destination. After setup
   verifies the files, launch the game normally. Aurora users can keep
   using their usual launcher. This ZIP does not go into AuroraMods.

Setup can upgrade standard V5, V6.14, V6.14.1 and V6.15.7 installs. It preserves saved
preferences. The package includes the UE4SS runtime. No earlier version or separate
CameraUnlock installation is required. Do not run CameraUnlock and V6.16.4
together. Setup leaves other mods and existing mod lists in place.
If a file conflicts, stop and check its origin. Setup does not replace
unknown DLLs, settings or scripts.

Shared UE4SS setting
--------------------
For flight and combat, Setup enables HookGameViewportClientTick in
SilverPalace\Binaries\Win64\ue4ss\UE4SS-settings.ini. This affects the
shared loader. Setup backs up recognized settings in the same folder as
UE4SS-settings.ini.<unique ID>.bak before changing just that line.
A fresh installation or an already enabled setting needs no backup.

To undo this change, close the game and remove V6.16.4 first. If no
other mod needs the viewport tick, set HookGameViewportClientTick back
to 0 in that file. Keep any later edits made for other mods. The backup
shows the previous values. Turning the camera off or removing it leaves
the loader and its settings in place.

After game updates
------------------
Tested on Silver Palace Global on 16 December 2026 with UE4SS 4.0.0.
Game executable SHA-256
A100D60C3FD46452060778BCB6931C290382A3A83080717EE4E717EEBCDA0B45

Before launching an updated game, run Check. Reinstall missing files
with Install / update only if the build matches. A changed executable
requires a compatibility review and a new package. Checking does not
disable a previous installation. Use Remove V6.16.4 if the build changed.
A matching executable alone cannot guarantee compatibility with new data.

Verify or remove
----------------
On clear ground scroll fully out, walk, sprint and stop. Try the same at
a closer zoom. The UE4SS.log in Binaries\Win64\ue4ss should report
"[CenteredCamera] started v6.16.4 preview". The selected arm and measured distance
can differ because of camera height, angle or collision.

Close the game, then click Remove V6.16.4. This removes only the four known
CenteredCamera V6.16.4 files and keeps saved preferences. The shared UE4SS loader remains active. If this
package was your only loader installation and you had no previous mods,
move dwmapi.dll and the ue4ss folder from SilverPalace\Binaries\Win64
to a backup folder outside the game to remove the loader as well.
Do not move another mod's loader or unrelated game files.

Credits
-------
DragoHorse created CenteredCamera for the Global client.
Original CameraUnlock research by Rlcc7000
https://gamebanana.com/mods/757479
The original CameraUnlock DLL, settings app and scripts are not included.
UE4SS 4.0.0 runtime, distributed with its MIT notice in Files\ue4ss\LICENSE
https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0
Source and build instructions
https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera
