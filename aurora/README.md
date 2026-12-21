# Camera+ for Aurora

The Aurora build uses the files in this directory. The [packaged guide](GUIDE.md) is pinned separately from the repository overview. The C++ project, installer, UE4SS files and root build scripts are for the [older edition](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/tree/v6.16.4) only.

Use a Git checkout, Python 3.12 with Lupa (Lua 5.4) and `blake3==1.0.12`, and repak 0.2.3 for Windows. Put these two unmodified public inputs in the ignored `build` directory at the repository root, keeping the original filenames.

- [Unlocked Angles v0.3.0](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/download/v0.3.0/SilverPalace-CensorToggle-Unlocked-Angles-Aurora-v0.3.0.zip)
- [Censor Remover v0.3.3 Centered + Unlocked Angles](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/releases/download/v0.3.3/SilverPalace-CensorRemover-Centered-Unlocked-Angles-Aurora-v0.3.3.zip)

From the repository root with repak in the current folder, run

```powershell
python -B aurora/build.py --repak .\repak.exe
```

Add `--check` to validate without saving. The builder checks tool and input hashes, reconstructs the camera presets, verifies the exact UTOC and UCAS digests and appends CameraPlus.lua before the final return of the [shared driver](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/tree/v0.3.3/aurora). It checks every packaged file, reopens the PAK and compiles the final Lua entry. The ZIP and checksum go to `build`. The builder never installs anything.

The v6.18.0 build reproduces the v6.17.0 camera data first. It disables automatic Observe in 46 on-foot presets and enables the exploration camera adjustment in both horse packages. The shared visibility check allows the extra lens distance only during extended exploration zoom. The build reopens the PAK, checks that the public controls are present and excludes the private testing controls.

Expected v6.18.0 ZIP SHA-256 is `daccfe7f35b362d408f23df699a892ac83926f4f390456f63da72a89acffa6ab`.

The shared driver retains ownership of navigation, fade protection and cleanup. The added camera code reads the active exploration state and supplies the menu, zoom, shoulder framing and opt-in first person. The in-game label marks first person as experimental. A successful build verifies the package independently of in-game behavior.
