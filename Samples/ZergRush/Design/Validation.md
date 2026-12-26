# Building and validating Zerg Rush

## Browser build

Use Swift 6.3.2 and its WebAssembly SDK on Linux or WSL. The default SDK identifier is `swift-6.3.2-RELEASE_wasm`. Install Git, rsync and Python 3.10 or later. Run these commands in the sample directory.

```sh
export ZERG_WEB_SCRATCH="$HOME/.cache/ada-zerg-rush"
bash Web/build.sh "$ZERG_WEB_SCRATCH/play"
python3 -m http.server 8080 --bind 127.0.0.1 --directory "$ZERG_WEB_SCRATCH/play"
```

Open [embed.html](http://127.0.0.1:8080/embed.html) in a desktop browser with WebGPU. Click **Play in browser** to load the game and enable audio. Select the first row to start, fire a burst, switch weapons with Q, and check that Esc pauses the music and releases the pointer. The second row starts Survival. The first launch compiles the shaders before enabling menu input.

`Web/build.sh` uses the pinned Ada revision. You can point `ADAENGINE_PACKAGE_PATH` at a local checkout. The script stages the Swift sources separately so web dependencies leave the Windows lockfile intact. Keep the scratch directory on the Linux filesystem in WSL. Set `SWIFT_WASM_SDK` to override the SDK identifier.

The engine's `export-web` plugin produces a WASI reactor and the Core3D shader stages. `Web/package.py` adds the game's Web Audio and pointer-lock bindings, packs the resources into a read-only filesystem, and compresses both the game and the data for static hosting. The MP3s replace the two music WAVs for delivery. The browser decodes them before combat. All other assets come from the same directory used by the desktop build.

Publish the contents of the output directory together over HTTPS. The page needs no custom server. The optional argument `--poster ../conductor.png` after the output directory reuses the site's existing copy of the title image. Keep the iframe on the same origin, allow fullscreen and autoplay, and allow pointer lock if you apply sandbox restrictions.

For browser diagnostics append `?trace` to the embed URL. The console reports the scene and HUD resolution, menu state, shots and audio position. `__adaSAGAHost.metrics().presentedFrames` counts completed canvas copies. Each frame can require many GPU submissions. Neither counter measures physical monitor refreshes.

## Build for Windows x64

Install PowerShell 7, Git, Swift 6.3.1 with the Windows SDK and the Visual Studio 2022 C++ tools. Running the game with sound requires a Vulkan-capable graphics driver and an audio device compatible with XAudio2. The first build needs internet access. Open PowerShell in the game directory.

```powershell
.\Build.cmd
pwsh -NoProfile -File Tools/Package.ps1 -Boost -Build -Zip
& '.\Zerg Rush.exe'
```

`Tools/Engine.ps1` locates the SDK and downloads the pinned AdaEngine revision into `.local/sdk`. To work against a local engine checkout, set `ADAENGINE_PACKAGE_PATH` to its absolute path before building.

The first command builds the game with stock SAGA. The second builds the accelerated version, creates the launcher and packages a portable ZIP. You can skip the first command if you only need the accelerated build. The extracted ZIP runs without development tools.

The project pins SAGA to `fce0d53d500106a8ab7f58b37d43cc33bba3fa31`. For the accelerated build, the script creates a separate copy under `.local`, applies `Tools/SAGA-Vulkan.patch`, verifies the Git tree and checks the sources again before compiling. It leaves the original package, shared SwiftPM cache and neighboring projects untouched.

If rendering fails, launch the game with `--serial` to disable parallel Vulkan command processing for that session.

To package a build while the game is running, replace `-Zip` with `-ArchiveOnly`. The packager updates the portable archive without touching the current session or the `Play` folder.

## Reproduce the checks

Use Python 3 and run the following commands from the game directory. The first command installs the dependencies listed in `Checks/requirements.txt`. Audio and frame capture require an interactive Windows desktop session. The display check briefly switches the game to fullscreen.

```powershell
python -m pip install -r Checks/requirements.txt
pwsh -NoProfile -File Checks/Camera.ps1
pwsh -NoProfile -File Checks/Verify.ps1 -Package -Boost -Full
$env:ZG_EXE = "$PWD\Play\ZergRush.exe"
python Checks/display.py detail
python Checks/display.py fast --fast
python Checks/display.py night --survival --easy --second
python Checks/display.py shutterOff --no-blur
python Checks/display.py queueOff --serial
python Checks/film.py replay
```

`Camera.ps1` checks the stock build. `Verify.ps1 -Package -Boost` checks the installed accelerated build. Each run stores its logs, images and measurements under `.local`. Use the depth debug view to inspect alignment. Assess final color quality from the color output.

## What the checks cover

- `Rules.cmd` runs combat simulations without graphics. It covers 224 routes, six update rates, cover, direct hits over a crate, shot spread, double jumps, dashes, launch pads, ammunition, pausing, both difficulty levels and Survival. Separate cases check eight-tap calibration across the half-beat boundary.
- `Clock.cmd` checks the XAudio2 clock, pause and resume, the metronome and the order in which Vulkan settings take precedence. `rhythm.py` sends input to the game window and compares the result with the actual audio playback position.
- `music.py` checks the duration, beat alignment and levels of both tracks. *Casting* has 240 beats and *Surge* has 192. The interval is 0.4 seconds. The game sources include 48 kHz stereo PCM files.
- `input.py`, `profile.py` and `results.py` control separate test instances. They exercise keyboard and mouse input, saved preferences, loading older settings and leaving the victory and defeat screens.
- `capture.py` reads the client area of the game window. With `--effects`, it freezes the scene at different stages as demons appear and fade. `meshes.py` checks weapon geometry and moving parts. It also checks the skeletons, vertex attributes, embedded textures and animation lists in all four GLB files.
- `film.py` captures one image from the game window per simulation step. It mixes the music and events from that run while preserving pitch and sound source positions. The recording uses a fixed 60 fps playback rate. Rendering speed is measured separately.
