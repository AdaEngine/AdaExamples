# Zerg Rush · The Foundry

A wheel turns on the furnace at the center of the arena. Yellow brackets close around the reticle in time with the machinery. Start a burst on the drumbeat, sidestep a charging demon and jump to a catwalk for ammo. Miss a beat and you can keep firing. Start a fresh burst on the next beat to earn the timing bonus again.

## Two ways through the foundry

In the four-wave fight, the player hunts the Conductor. The Hound closes in with its claws, the Seer attacks from above and the Guardian charges from the flank. Stairs and side catwalks offer alternate routes. Four blue launch pads let the player escape a crowd.

Each of the four enemies has its own skeleton. AdaEngine reads 15 animations from the GLB files at load time. Claws make contact, charges begin and projectiles leave the caster's hands on the beat. If an enemy dies midway through a swing, it sinks with its arm still raised, preserving the pose from its last frame.

Survival takes place at night. Keeping time and managing supplies become more important as squads arrive more often and enemies gain health after the first few waves. Blue lighting keeps orange attack cues visible in the dark. Each mode tracks its own high score.

## Visual rhythm

The angle of the foundry emblem repeats in the cut edge of the selected menu row and the divisions on the health bar. The title screen leaves a dark area to the Conductor's left for large menu labels. In combat, health and ammo move to the bottom corners to keep the target clear. A dot, two beat brackets and a brief timing verdict stay near the center.

Scanned materials, physically based shading and the foundry's lighting map give the metal its color. A rim of hot metal traces each enemy as it appears. Defeated enemies sink and crumble into ash without blood. The material mask, local light, dust and sparks all follow the same effect timer.

## Timing and sound

XAudio2 reports playback position as a count of samples played. Both tracks run at 150 BPM, or 19,200 samples per beat at 48 kHz. The music clock drives shot timing and visual cues. The mix keeps the force of a hit, the direction of a threat and the sound of a pickup distinct. An internal clock takes over when no audio device is available. Eight taps measure the timing offset for a particular headset.

In the browser the Play button unlocks Web Audio. An offline audio context decodes the two gapless tracks at 48 kHz and checks the length of each loop against the WAV source. The mixer keeps elapsed time across loops and saves the playhead when the tab loses focus. The Swift combat code receives that clock through the same BeatClock interface as the Windows build.

## From simulation to display

1. `Player` handles input and audio. `Arena` and `Combat` calculate movement, attacks and scoring.
2. `FoundryWorld` updates AdaEngine's built-in camera, model, material and lighting components. Before extracting the scene, the engine refreshes the camera matrix using the final pose of its parent.
3. `RenderWorld` receives a consistent snapshot of the scene. `Plumes` adds particles to the engine's shared particle list. Core3D renders shadows and geometry, then processes reflections, fog, bloom and object motion.
4. **Detail** renders the scene at full resolution. **Fast** renders at 75% of each dimension and reconstructs the output over several frames. It also lowers shadow resolution and disables screen-space reflections, volumetric lighting and screen-space ambient occlusion.
5. Motion blur runs only in combat. Players choose the shutter setting. After color grading and blur, `Visor` draws the reticle, beat brackets, numbers and menus at the window's full resolution.

The browser uses AdaEngine's SAGA WebGPU backend and Mado for input. Its render world runs serially. The engine allows two pending canvas presentations and suspends the next drawable acquisition until one completes. This keeps input and visible motion close while the browser compiles pipelines. The WebGPU backend uses fewer geometry attachments than Vulkan, so lighting and reflections can differ.

See the [build and validation guide](Validation.md) for reproducible checks and the [credits](Credits.md) for materials, music and tools.
