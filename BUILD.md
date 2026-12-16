# Checking and building CenteredCamera V6.14.1

## Verify the download

Download the ZIP and its matching `.sha256` file from the same release. In PowerShell, run the following from the download folder.

```powershell
$zip = 'CenteredCamera-V6.14.1-Install.zip'
$expected = ((Get-Content -LiteralPath "$zip.sha256" -Raw) -split '\s+')[0]
if ((Get-FileHash -LiteralPath $zip).Hash -ne $expected) { throw 'Checksum mismatch' }
'ZIP checksum matches'
```

Checksums help detect changes. They cannot establish that a program is safe. The installer ZIP includes the Lua script it runs. The C++ and C# source and tests are here on GitHub.

## How it works

- [main.lua](main.lua) handles wheel input and profile selection on the game thread. It records local camera diagnostics in UE4SS.log. Check logs for private details before sharing excerpts.
- [camera.cpp](camera.cpp) adjusts recognized camera presets through UE4SS. Live Off checks ownership before restoring saved settings. When a restore cannot be verified, the menu can defer the change until restart. Collision, scripted cameras and field of view can affect the actual view.
- [menu.cpp](menu.cpp) uses [menu_view.h](menu_view.h) to draw the three layouts and saves preferences in CenteredCamera-v6.ini.
- [Setup.cs](Setup.cs) lists the expected hashes and files. Setup checks the client, stages recognized V5 or V6.14 files during an upgrade and verifies installed files before discarding those backups. It works offline and leaves Aurora alone.

## Build from source

The reference build uses Windows x64, PowerShell 7, Visual Studio Build Tools with MSVC 14.44.35207 and the Windows SDK, .NET SDK 10.0.300, .NET Framework 4.8, and Python 3.12 with `lupa==2.8`.

1. Get the [UE4SS 4.0.0 Windows runtime](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0). Copy the unmodified `dwmapi.dll`, `UE4SS.dll` and `LICENSE` together into a local `runtime` folder next to `build.ps1`. The same three files are in the release ZIP under `Files` and `Files/ue4ss`.
2. Install the test dependency with `python -m pip install lupa==2.8`. From the checkout run `pwsh -NoProfile -File .\build.ps1`.
3. Compare the hashes of `build/centered-v614.dll`, `build/menu-v6141.dll` and `build/Setup.exe` with the files extracted from the installer ZIP. Compiler and runtime versions can affect output. A modified build needs its own reviewed file hashes in Setup.cs.

The build runs Lua and C++ simulations, menu checks and installer tests in a temporary game folder. It produces `build/CenteredCamera-V6.14.1-Install.zip` and a matching checksum. The Lua startup message includes the word "preview" because this release preserves the exact driver tested in game.

To also test migration and rollback with the [V6.14 installer ZIP](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v6.14.0/CenteredCamera-V6.14-Install.zip) and the original [V5 installer ZIP](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v5.0.1/CenteredCamera-V5-Install.zip), save both in the build folder and run `python -B pack.py build/CenteredCamera-V5-Install.zip build/CenteredCamera-V6.14-Install.zip`. The test verifies both ZIP hashes first. The resulting V6.14.1 archive contains no V5 files.

The simulations test requested zoom and restoration logic. They cannot establish that the game uses a requested distance during boost. See the [known issues](README.md#known-issues) before testing.
