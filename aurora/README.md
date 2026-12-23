# Camera+ for Aurora

The Aurora build uses the files in this directory. The [packaged guide](GUIDE.md) is pinned separately from the repository overview. The C++ project, installer, UE4SS files and root build scripts are for the [older edition](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/tree/v6.16.4) only.

Use a Git checkout, Python 3.12 with Lupa (Lua 5.4) and `blake3==1.0.12`, and repak 0.2.3 for Windows. Put these two unmodified public inputs in the ignored `build` directory at the repository root, keeping the original filenames.

- [Unlocked Angles v0.3.0](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/download/v0.3.0/SilverPalace-CensorToggle-Unlocked-Angles-Aurora-v0.3.0.zip)
- [Censor Remover v0.3.4 Centered + Unlocked Angles](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/download/v0.3.4/SilverPalace-CensorRemover-Centered-Unlocked-Angles-Aurora-v0.3.4.zip)

From the repository root with repak in the current folder, run

```powershell
python -B aurora/build.py --repak .\repak.exe
```

Add `--check` to validate without saving. The builder checks tool and input hashes, reconstructs the camera presets, verifies the exact UTOC and UCAS digests and appends CameraPlus.lua before the final return of the [shared driver](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/tree/v0.3.4/aurora). It checks every packaged file, reopens the PAK and compiles the final Lua entry. The ZIP and checksum go to `build`. The builder never installs anything.

The v6.19.0 build keeps the v6.18.0 camera presets and replaces the standalone seat check with the integrated seated controls. It disables automatic Observe in 46 on-foot presets and enables the exploration camera adjustment in both horse packages. The shared visibility check allows the extra lens distance only during extended exploration zoom. The build reopens the PAK, checks that the public controls are present and excludes the private testing controls.

Compare the resulting ZIP with the SHA-256 file on the [v6.19.0 release](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/tag/v6.19.0).

The shared driver retains ownership of navigation, fade protection and cleanup. The added camera code reads the active exploration state and supplies the menu, zoom, shoulder framing and opt-in first person. The in-game label marks first person as experimental. A successful build verifies the package independently of in-game behavior.
