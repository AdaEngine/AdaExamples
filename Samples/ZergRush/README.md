# Zerg Rush · The Foundry

[Play in a browser](https://adaengine.org/demos/zerg-rush/) · [Download Zerg Rush for Windows x64](https://github.com/AdaEngine/AdaExamples/releases/download/zerg-rush-windows-cd82216/ZergRush-Windows-x64.zip)

Zerg Rush is a single-player rhythm shooter. Time your shots to two original 150 BPM tracks, dodge charging demons and ride the launch pads above the foundry floor. Defeat 49 enemies across four waves to take down the Conductor, or chase a high score in endless Survival after dark. Each mode keeps its own record.

![The Conductor standing beside the furnace on the title screen](Design/FurnaceKnight.png)

## First fight

1. In a desktop browser with WebGPU, select **Play in browser**. You need a mouse and keyboard. For offline play on Windows x64, extract the ZIP and open `Zerg Rush.exe`. Keep the `Play` folder beside it. The Windows build requires Vulkan.
2. The game menus are in Russian. The main menu lists **Fight**, **Survival**, **How to Play**, **Settings** and **Track**, in that order. Windows also has **Exit**. Press **Enter** on the first row to start. New players start on Easy.
3. Aim at a demon. Click when the yellow brackets meet at the reticle. Hold to keep firing, then release and press again on the next drumbeat to earn another timing bonus.
4. Sidestep when a demon raises its arms. Blue pads launch you over the crowd. Green crosses restore health and yellow ammo packs refill your weapons.

The Hound strikes at close range. The Seer fires from the air. Dodge sideways when the Guardian lowers its head to charge. In the final wave, the Conductor alternates melee strikes and volleys.

## Controls

| Action | Input |
| --- | --- |
| Move | W, A, S, D |
| Aim | Mouse or arrow keys |
| Fire a shot or hold for a burst | Left mouse button or E |
| Switch weapons | Right mouse button, mouse wheel or Q |
| Equip the Mill machine gun | 1 |
| Equip the Breaker shotgun | 2 |
| Reload | R |
| Jump or double jump | Space, then Space again in midair |
| Dash in the direction of movement | Shift |
| Pause or go back | Esc |
| Toggle fullscreen | F |
| Select a menu row | Tab, Shift + Tab, W/S or Up/Down |
| Change a setting | A/D, Left/Right or click an arrow |
| Confirm | Enter, Space or left mouse button |

## Scoring and survival

- An **On Beat** hit deals double damage. A **Perfect** hit deals quadruple damage. The bonus applies at the start of a burst. You can still fire between beats.
- Finish an enemy on the beat to regain health. Every four successful hits in a streak increase your score multiplier, up to 5×. Taking damage breaks the streak.
- The results screen shows the percentage of trigger presses that landed on time. Rank S requires at least eight on-beat presses and 90% rhythm accuracy.
- The Breaker can hit several enemies at close range. Dash out of their attack path when the thin blue bar below your health refills. In Survival, watch both flanks as squads arrive more often.

## Sound and graphics

Use **Track** on the main menu to hear an eight-second preview of *Casting* or *Surge*. Both tracks work in either mode.

Open **Settings** on the fourth row of the main menu. The rows below follow the order shown in the game.

| Rows | Settings |
| --- | --- |
| 1–4 | Mouse sensitivity, field of view, music volume and effects volume |
| 5–6 | Beat offset in 5 ms steps and automatic calibration |
| 7–9 | Camera shake, difficulty and frame counter |
| 10–11 | Graphics quality and motion blur |

If the brackets and music feel out of sync, turn effects volume above zero, select calibration and tap Space eight times with the clicks. Recheck the offset when you change headphones or speakers.

**Detail** renders at full resolution. **Fast** renders the scene at 75% of each dimension and reconstructs the full image over several frames. The HUD stays at full resolution. The browser starts in Fast and Windows starts in Detail. The frame counter measures frames submitted to the engine each second. Your display may show fewer.

**Motion blur** has three levels, Off, Light and Strong. Light is the default unless Windows animations are off or an older profile has camera shake disabled. You can adjust blur and shake independently. Blur affects quick turns in combat and leaves the reticle, beat markers and numbers sharp.

The game features bright muzzle flashes, fast turns and fantasy demons. You can disable camera shake before your first fight. The game pauses automatically when its window loses focus.

## Troubleshooting

- In a browser, click the canvas to recapture the mouse. Losing focus pauses a fight. Press Enter to resume. Escape may also leave fullscreen. If GPU acceleration is unavailable, use the Windows download.
- Browser settings and high scores live in local storage on the site. Blocking storage limits them to the current session.
- If no audio device is available, the beat markers follow an internal clock. Connect an audio device and restart the game to hear the music.
- If you see graphics artifacts, close the game and run `& '.\Zerg Rush.exe' --serial` in PowerShell from the extracted folder. This disables parallel Vulkan command processing for that session and may reduce frame rate.
- The latest log is in `%LOCALAPPDATA%\ZergRush\latest.log`. Settings and records are in `%LOCALAPPDATA%\ZergRush\settings.json`. A damaged settings file restores defaults. Press Esc before leaving a fight to save your record.

## Build from source

Both builds use the same Swift simulation and AdaEngine Core3D scene. The [Blender scene](Tools/IronChoir.blend) contains both weapons and the four enemy rigs. AdaEngine loads [15 skeletal animations](Design/Credits.md) directly from GLB files. The Swift app builds the arena at runtime.

### Browser

Use Linux or WSL with Git, rsync, Python 3.10+, Swift 6.3.2 and the matching Swift WebAssembly SDK. From the sample directory run

```sh
bash Web/build.sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory .local/web/play
```

Open [the local game](http://127.0.0.1:8080/embed.html). WebGPU requires localhost or HTTPS. The [web build notes](Design/Validation.md#browser-build) explain where the assets and runtime come from.

### Windows

Windows uses SAGA Vulkan and XAudio2.

Install Git, Swift 6.3.1 with the Windows SDK and Visual Studio 2022 C++ tools. Open PowerShell 7 in this sample directory. The first build needs internet access to fetch the pinned dependencies.

```powershell
pwsh -NoProfile -File Tools/Package.ps1 -Boost -Build
& '.\Zerg Rush.exe'
```

The script caches the AdaEngine revision pinned in `Package.swift` so SwiftPM can load its nested packages. To use a local checkout, set `ADAENGINE_PACKAGE_PATH` to its absolute path.

`-Boost` applies [a Vulkan queue patch](Tools/SAGA-Vulkan.patch) to an isolated copy of SAGA. Omit it for stock SAGA. Add `-Zip` to create a portable archive.

See the [design notes](Design/DESIGN.md), [build and validation guide](Design/Validation.md) and [credits](Design/Credits.md). The portable build includes credits in `Play\Notices\Credits.md`.
