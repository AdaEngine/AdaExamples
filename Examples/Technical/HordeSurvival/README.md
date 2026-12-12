# Horde Survival

Defend the beacon on the salt flats. Cyan shards seek the nearest mite, the rotating spiral clears a path, and crowned mites flash before firing amber rings.

| Key | Action |
| --- | --- |
| WASD or arrow keys | Move |
| Tab | Switch between the keeper and the full arena |
| P | Pause or resume |
| R | Restart with the same seed |

## Run the native benchmark

From the AdaExamples root, use a Swift toolchain compatible with its pinned AdaEngine revision. On Windows, use a Vulkan-capable GPU. The native game starts with 100,000 live enemies.

```sh
swift run --package-path Examples/Technical/HordeSurvival -c release HordeSurvival
swift run --package-path Examples/Technical/HordeSurvival -c release HordeSurvival --profile --seed 42 --enemies 100000 --camera overview
```

The scripted profile prints JSON after 3,900 frames and exits. Use the same options and add `--reference` to compare ordered sprite runs with the original preparation path. Check combat checksums before comparing performance. Use `--enemies 200000` for the larger native preset. `--no-shake` and `--no-effects` turn off camera shake and blood effects.

## Export the browser demo

Use Swift 6.3.2 and `swift-6.3.2-RELEASE_wasm`. The browser starts with 12,000 enemies and uses WebGPU. Click the canvas before using the keyboard controls.

```sh
cd Examples/Technical/HordeSurvival
ADAENGINE_WEB_EXPORT=1 swift package --allow-writing-to-package-directory \
  --allow-network-connections all export-web --product HordeSurvival \
  --output dist/horde-survival --swift-sdk swift-6.3.2-RELEASE_wasm --release
```

Serve the exported directory over HTTP on localhost, or over HTTPS for a deployed site.
