# Checking and building CenteredCamera V5

## Verify the download

Download the ZIP and its matching `.sha256` file from the same release. In PowerShell, run the following from the download folder.

```powershell
$zip = 'CenteredCamera-V5-Install.zip'
$expected = ((Get-Content -LiteralPath "$zip.sha256" -Raw) -split '\s+')[0]
if ((Get-FileHash -LiteralPath $zip).Hash -ne $expected) { throw 'Checksum mismatch' }
'ZIP checksum matches'
```

Checksums help detect changes. They cannot establish that a program is safe. The installer ZIP includes the Lua script it runs. The C++ and C# source and tests are here on GitHub.

## How it works

- [main.lua](main.lua) reads the mouse wheel on the game thread, remembers the selected zoom and samples the actual camera. It records camera measurements in UE4SS.log.
- [camera.cpp](camera.cpp) adjusts recognized exploration and speed presets through UE4SS. It aligns spring lengths, zeroes lateral offsets, removes distance and shoulder curve bindings, suppresses horizontal lag and expands supported pitch limits. It leaves FOV curves and collision settings in place.
- [Setup.cs](Setup.cs) contains the install list, expected hashes, folder checks, copy logic and removal rules. Setup never downloads files, starts the game or changes Aurora.

On the tested build, 78 camera samples showed zero lateral displacement at log precision and matching requested and reported arm lengths. The resulting world distance also depends on the pivot, pitch and collision. This test covered ordinary exploration, including sprinting at close and far zoom. It does not cover every game state.

## Build from source

The reference build uses Windows x64, PowerShell 7, Visual Studio Build Tools with MSVC 14.44.35207 and the Windows SDK, .NET SDK 10.0.300, .NET Framework 4.8, and Python 3.12 with `lupa==2.8`.

1. Get the [UE4SS 4.0.0 Windows runtime](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0). Copy the unmodified `dwmapi.dll`, `UE4SS.dll` and `LICENSE` together into a local `runtime` folder next to `build.ps1`. The same three files are in the release ZIP under `Files` and `Files/ue4ss`.
2. Install the test dependency with `python -m pip install lupa==2.8`. From the checkout run `pwsh -NoProfile -File .\build.ps1`.
3. Compare the hashes of `build/centered-v5.dll` and `build/Setup.exe` with the files extracted from the installer ZIP. Compiler and runtime versions can affect output. A modified build needs its own reviewed file hashes in Setup.cs.

The build runs Lua and C++ simulations, compiles the installer and tests it in a temporary game folder. It needs no game installation. Tests include 40 through 800 zoom steps, movement blends, file conflicts, repair, rollback and selective removal. They cannot prove compatibility with future clients.
