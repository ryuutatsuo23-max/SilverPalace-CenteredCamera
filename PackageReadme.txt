CenteredCamera V5   /   Silver Palace Global   /   Windows x64

The mouse wheel selects a distance from 40 to 800. Each launch starts
at 800. Scroll up to move closer, down to move away. Exploration stays
centered when walking, sprinting and stopping. A nearby wall can still
push the camera closer. Story scenes and combat can use other cameras.

Before using this mod
---------------------
This is an unofficial native mod. UE4SS changes camera settings in game
memory. It can cause crashes or an anti-cheat account ban. There is no
guarantee that the game permits mods. The installer and V5 DLL are
unsigned. Review the included source and only use a copy you trust.
Setup works offline and never launches the game or changes Aurora.

Install or repair
-----------------
1. Close Silver Palace. Extract the entire ZIP to a normal folder
   outside the game. Keep Setup.exe and the Files folder together.
2. Double-click Setup.exe. Confirm the game folder, or browse to
   Silver Palace or SilverPalace\Binaries\Win64. Click Check.
3. Click Install / repair V5 and review the destination. After setup
   verifies the files, launch the game normally. Aurora users can keep
   using their usual launcher. This ZIP does not go into AuroraMods.

The package includes the UE4SS runtime. No earlier version or separate
CameraUnlock installation is required. Do not run CameraUnlock and V5
together. Setup leaves other mods and existing mod lists in place.
If a file conflicts, stop and check its origin. Setup does not replace
unknown DLLs, settings or scripts.

After game updates
------------------
Tested on Silver Palace Global 1.0.1.8 with UE4SS 4.0.0.
Game executable SHA-256
A100D60C3FD46452060778BCB6931C290382A3A83080717EE4E717EEBCDA0B45

Before launching an updated game, run Check. Reinstall missing files
with Install / repair V5 only if the build matches. A changed executable
requires a compatibility review and a new package. Checking does not
disable a previous installation. Use Remove V5 if the build changed.
A matching executable alone cannot guarantee compatibility with new data.

Verify or remove
----------------
On clear ground scroll fully out, walk, sprint and stop. Try the same at
a closer zoom. The UE4SS.log in Binaries\Win64\ue4ss should report
"[CenteredCamera] started v5". The selected arm and measured distance
can differ because of camera height, angle or collision.

Close the game, then click Remove V5. This removes only the three known
CenteredCamera V5 files. The shared UE4SS loader remains active. If this
package was your only loader installation and you had no previous mods,
move dwmapi.dll and the ue4ss folder from SilverPalace\Binaries\Win64
to a backup folder outside the game to remove the loader as well.
Do not move another mod's loader or unrelated game files.

Credits
-------
CenteredCamera V5 is a community camera mod for the Global client.
Original camera mod reference and configuration research
https://gamebanana.com/mods/757479
The original CameraUnlock DLL, settings app and scripts are not included.
UE4SS 4.0.0 runtime, distributed with its MIT notice in Files\ue4ss\LICENSE
https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0
Installer source and camera C++ source are under Source. The Lua source
is Files\ue4ss\Mods\CenteredCamera\Scripts\main.lua.
