# Assets and tools

The foundry geometry comes from Swift code. Both weapons were modeled in Blender. The `Tools/sculpt.py` script builds the `Tools/IronChoir.blend` scene, exports the two weapons and imports four animated enemies.

The game's creator supplied the character models and their original textures. The skeletons and 15 animations were prepared in Blender. AdaEngine loads them directly from the GLB files.

| Character | File | Bones | Animations |
| --- | --- | ---: | --- |
| Hound | HornedStalker.glb | 27 | Idle, Walk, Run, Attack |
| Seer | HoodedReaper.glb | 26 | Hover, Glide, Cast |
| Guardian | RamJuggernaut.glb | 23 | Idle, Walk, Attack, Charge |
| Conductor | FurnaceKnight.glb | 25 | Idle, Walk, Attack, Cast |

## Music and effects

Sound was used to create two original instrumental tracks for the game. The full versions of *Casting* and *Surge* run for 96 and 76.8 seconds respectively. Machinery and combat effects combine custom synthesis with an original noise track from Sound. All audio is 48 kHz stereo.

## Images and fonts

The material scans and sky panorama come from [Poly Haven's CC0 library](https://polyhaven.com/license). The game's shaders adjust their scale, color and lighting. The sky panorama is 3,072 pixels wide.

- [Concrete floor](https://polyhaven.com/a/concrete_floor_damaged_01)
- [Concrete walls](https://polyhaven.com/a/concrete_wall_004)
- [Tread plate](https://polyhaven.com/a/metal_plate)
- [Rust](https://polyhaven.com/a/rusty_metal_04)
- [Rock](https://polyhaven.com/a/dark_rock_02)
- [Sky](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky)

[Oswald](https://github.com/google/fonts/tree/main/ofl/oswald) supplies the Cyrillic and Latin lettering. The SIL Open Font License is included in `Assets/Oswald-OFL.txt`.

## Runtime and libraries

The Windows build uses [Swift](https://www.swift.org/about/) 6.3.1 with Foundation and Dispatch. The packaging script copies the libraries from the installed Swift runtime. The build script downloads [AdaEngine](https://github.com/AdaEngine/Ada) into a project-local cache.

Dependency notices are in `Play/Notices`. Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved. TinyXML-2 by Lee Thomason. Windows, Visual C++ and XAudio2 are Microsoft technologies. SAGA Vulkan handles rendering.

The accelerated build uses AdaEngine's SAGA dependency at revision `fce0d53d500106a8ab7f58b37d43cc33bba3fa31` with changes to Vulkan command queue processing. The source project includes the patch in `Tools/SAGA-Vulkan.patch` and the build script in `Tools/Accelerate.ps1`.

The browser version uses Swift 6.3.2, SAGA WebGPU, Mado, JavaScriptKit, browser_wasi_shim and Web Audio. The web distribution includes dependency notices in `Notices.txt`, the Oswald license and the WASI shim licenses. The two MP3s in `Web/Audio` are gapless encodes of the original tracks in `Assets`.
