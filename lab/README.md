# Camera+ development lab

**Survey 53 is experimental.** For normal play use [Camera+ v6.19.0](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/tag/v6.19.0). For stable fixes start in [aurora](../aurora). See [Contributing](../CONTRIBUTING.md) to pick an issue or port a change.

Survey numbers identify experiments. This line started on Camera+ 6.18 with Censor Remover 0.3.3. Some improvements went into the stable releases separately. This snapshot preserves the tested development files, including original “private” or test-only labels in the code and diagnostics. Treat it as a separate branch of work.

## Run offline in a fresh checkout

From the repository root in PowerShell, use Python 3.12 with Lua 5.4 via Lupa. The simulations need no client, account, server, repak, UE4SS or game files.

```powershell
python -m pip install lupa==2.8
python -B lab/check.py
python -B lab/check.py --match "53 F6 lens"
python -B lab/check.py --full
```

The quick run covers synthetic wheel input, changes of direction, stalls and different update rates. The full run also covers navigation, visibility, camera transitions, controls and saved preferences. Run without Python optimization so assertions stay active.

[The assembler](source.py) joins the modules listed in [Navigation.lua](src/Navigation.lua) inside their shared Lua scope. [The test engine](tests/engine.py) supplies simulated game services. [Survey 53 cases](tests/survey53.py) extend earlier scenarios. [Wheel checks](tests/wheel_cases.py) use synthetic timings. A passing test tells you what the code requested. It cannot confirm what Unreal rendered, how a transition felt or whether a particular object faded.

## Build and verify the experimental package

1. Install the extra dependency with `python -m pip install blake3==1.0.12`.
2. Place the Windows repak 0.2.3 executable at the repository root or adjust the command paths. [package.py](package.py) pins the tool and input hashes.
3. Save the original [Camera+ v6.19.0 ZIP](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/releases/download/v6.19.0/SilverPalace-CameraPlus-Aurora-v6.19.0.zip) unchanged in `build/`. Create that folder if needed. The ZIP supplies the compatible navigation dependency, camera containers, marker and license notices. The lab assembles its own Lua and applies [the F6 preset edits](photo_range.py).

```powershell
python -B lab/package.py --repak .\repak.exe --reference --check
python -B lab/check.py --release .\repak.exe
```

The first command compares the three reopened game files with the original Survey 53 SHA-256 values. The second runs the **stable** Lua tests with the released navigation driver and the working copy of [CameraPlus.lua](../aurora/CameraPlus.lua). The [stable builder](../aurora/README.md) has its own inputs.

For your own changes run `python -B lab/check.py --full` and `python -B lab/package.py --repak .\repak.exe --check`. Omit `--check` to keep `build/CameraPlus-Survey53-dev.zip`. Move an older ZIP aside first if the contents differ. The tool does not install or launch anything. See the [development guide](GUIDE.md) for manual use and rollback.

## Optional local comparison

On a development build, start the reader with the absolute path to your game's Saved directory. Enable **Home → Tests → Detailed trace**, try a few scrolls or move the F6 lens, then turn the trace off. The reader waits up to 15 minutes and stops after 15 seconds of inactivity once recording starts. Ctrl+C also stops the reader. Switch off Detailed trace in the game as well.

```powershell
python -B lab/collect.py (Read-Host "Full path to SilverPalace Saved")
```

Use the CSV filename printed by the reader with `python -B lab/check.py --trace` followed by the path under `build/`. The reader only checks new Survey 53 trace blocks and writes selected measurements locally. The review separates gaps and tries up to 12 settled outdoor wheel sequences. Partial coverage is useful. Compare any mismatch with the zoom profile and possible obstructions.

Keep local captures, settings, game files and build outputs out of commits and issue reports. Share a small synthetic example or a summary of the observed behavior instead.
