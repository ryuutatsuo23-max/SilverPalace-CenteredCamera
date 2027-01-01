# Help maintain Camera+

Forks, fixes and test cases are welcome. Maintenance is currently limited, so reviews may take time. You can continue development in your own fork under the [MIT license](LICENSE). Keep the copyright and license notices, credit upstream work and clearly label builds from your fork.

## Pick a starting point

| What you want to do | Where to start |
| --- | --- |
| Fix the version players download | [Stable Aurora source and build instructions](aurora/README.md) · [v6.19.0 snapshot](https://github.com/ryuutatsuo23-max/SilverPalace-CenteredCamera/tree/v6.19.0/aurora) |
| Experiment with the camera or test without the game | [Survey 53 lab](lab/README.md) · [Lua modules](lab/src) · [regression cases](lab/tests) |
| Change shared character, mount or NPC visibility | [Censor Remover and its three Aurora editions](https://github.com/ryuutatsuo23-max/SilverPalace-CensorToggle/blob/main/CONTRIBUTING.md) |

The lab and stable build have separate entry points. A lab change does not update the player build automatically. Port only the relevant changes, then check the target build. The older root C++ and UE4SS project is historical. Current Aurora packages work without it.

## Open questions

- **Scrolling and doorways** — Compare [wheel input](lab/src/CameraZoom.lua) and [camera transitions](lab/src/CameraMode.lua) during fast reversals, slow frames and sprints across an indoor boundary. Watch for height or shoulder resets.
- **Photo mode** — [F6 presets](lab/photo_range.py) extend camera travel. Check near-ground access, high angles, clipping and whether the original view returns on exit.
- **Scenery** — [CameraProps.lua](lab/src/CameraProps.lua) contains experimental fading controls. Compare plants and small props with the switch off and on, including after leaving F6. Confirm cleanup. The rendered result is unverified.
- **First person** — Check body visibility, shadows and height recovery across different character sizes. Compare the selected third-person height with the actual return after repeated exits.

## Send a change

1. Branch from `main` in your fork. State which edition you changed and how to reproduce the issue. Synthetic examples are welcome.
2. Add a focused regression case. Run the [offline checks](lab/README.md) for your target and the appropriate builder with `--check` when packaging changes. For shared visibility fixes, identify the Censor Remover revision tested.
3. Open a pull request with the expected and observed behavior, test results and any remaining in-game questions. Offline-only reports are welcome. If you publish a fork, use a distinct name and version so players know which build they have.

Keep personal details, saves, raw logs, captures, credentials, game assets and third-party binaries out of submissions. The builders obtain their pinned inputs from existing public releases you supply locally. Respect the separate notices for Murasaki's Solid Characters and Free Camera Pitch. Game content belongs to its owners.
