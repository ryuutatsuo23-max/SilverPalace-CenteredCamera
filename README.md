# CenteredCamera V5

A centered exploration camera for **Silver Palace Global on Windows x64**. Use the mouse wheel to choose a distance from 40 to 800. The mod starts at 800 on each launch and keeps your selection as you walk, sprint and stop. Camera collision can bring the view closer near obstacles.

**Unofficial mod.** UE4SS changes camera settings in game memory. This can cause crashes or an anti-cheat account ban. The native DLL and setup program are unsigned. Review the code and decide whether to use it.

## Install or repair

1. Close Silver Palace. Download the **Windows x64 ZIP** from [Releases](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases). GitHub's automatic source archives contain no installer.
2. Extract the entire ZIP outside the game. Open `Setup.exe` and check the selected folder.
3. Choose **Install / repair V5**. Launch the game normally. Aurora can remain your launcher.

Setup works offline. It verifies the executable, checks package files and adds missing files. It leaves unknown files alone and stops on conflicts. Disable the separate CameraUnlock mod first. See the [player guide](PackageReadme.txt) for troubleshooting and full removal.

**After updates**, use **Check** before launching. The tested client reported Global 1.0.1.8. A different executable requires a compatibility review. Setup refuses to install on that build, but an existing installation can still load. **Remove V5** removes the three verified mod files and leaves shared UE4SS files in place. Game data changes can affect compatibility even when the executable matches.

## Verify the download

Download the ZIP and its matching `.sha256` file from the same release. In PowerShell, run the following from the download folder.

```powershell
$zip = 'CenteredCamera-V5-Windows-x64.zip'
$expected = ((Get-Content -LiteralPath "$zip.sha256" -Raw) -split '\s+')[0]
if ((Get-FileHash -LiteralPath $zip).Hash -ne $expected) { throw 'Checksum mismatch' }
'ZIP checksum matches'
```

Checksums help detect changes. They cannot establish that a program is safe. The ZIP also includes a per-file manifest and a copy of the source.

## How it works

- [main.lua](main.lua) reads the mouse wheel on the game thread, remembers the selected zoom and samples the actual camera. It records camera measurements in UE4SS.log.
- [camera.cpp](camera.cpp) adjusts recognized exploration and speed presets through UE4SS. It aligns spring lengths, zeroes lateral offsets, removes distance and shoulder curve bindings, suppresses horizontal lag and expands supported pitch limits. It leaves FOV curves and collision settings in place.
- [Setup.cs](Setup.cs) contains the install list, expected hashes, folder checks, copy logic and removal rules. Setup never downloads files, starts the game or changes Aurora.

On the tested build, 78 camera samples showed zero lateral displacement at log precision and matching requested and reported arm lengths. The resulting world distance also depends on the pivot, pitch and collision. This test covered ordinary exploration, including sprinting at close and far zoom. It does not cover every game state.

## Build from source

The reference build uses Windows x64, PowerShell 7, Visual Studio Build Tools with MSVC 14.44.35207 and the Windows SDK, .NET SDK 10.0.300, .NET Framework 4.8, and Python 3.12 with `lupa==2.8`.

1. Get the [UE4SS 4.0.0 Windows runtime](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0). Copy the unmodified `dwmapi.dll`, `UE4SS.dll` and `LICENSE` together into a local `runtime` folder next to `build.ps1`. The same three files are in the release ZIP under `Files` and `Files/ue4ss`.
2. Install the test dependency with `python -m pip install lupa==2.8`. From the checkout run `pwsh -NoProfile -File .\build.ps1`.
3. Compare the hashes of `build/centered-v5.dll` and `build/Setup.exe` with the release manifest. Compiler and runtime versions can affect output. A modified build needs its own reviewed file hashes in Setup.cs.

The build runs Lua and C++ simulations, compiles the installer and tests it in a temporary game folder. It needs no game installation. Tests include 40 through 800 zoom steps, movement blends, file conflicts, repair, rollback and selective removal. They cannot prove compatibility with future clients.

## Credits and licensing

CenteredCamera code is available under the [MIT license](LICENSE). Thanks to the [original CameraUnlock project](https://gamebanana.com/mods/757479) for the camera configuration research. This package runs independently of that mod. It includes the [UE4SS runtime](https://github.com/UE4SS-RE/RE-UE4SS/tree/v4.0.0) with [its own MIT notice](https://github.com/UE4SS-RE/RE-UE4SS/blob/v4.0.0/LICENSE). No game files are included.
