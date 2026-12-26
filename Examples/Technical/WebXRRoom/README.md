# WebXR Room

[Open the room](https://adaengine.org/demos/webxr-room) · [Open the player directly](https://adaengine.org/demos/webxr-room/embed.html)

![The sunlit throwing room, captured from the right eye with simulated tracking](preview.png)

Open the player in a headset browser that supports immersive WebXR and WebGPU projection layers. Choose **Enter VR**. On a desktop, a hardware WebGPU adapter gives you a flat preview. The example targets Quest 3, with hardware verification still pending.

- Reach into a cube and hold the controller grip. Release as you throw towards the coral target.
- Point at **Reset cubes** and press and release the trigger, or pinch and release with tracked fingers. Dragging off the button cancels the press.
- Exit from the headset menu to return to the flat preview.

## Source and build

[OpenXRRoom.swift](OpenXRRoom.swift) defines the lighting, materials, game loop and Spatial AdaUI panel. [RoomHands.swift](RoomHands.swift) renders tracked hands and handles gestures. The same two files run on the native OpenXR host and in the browser.

This is a source example for the experimental Ada XR checkout. Stock Ada releases do not include the WebXR host. The engine provides the WebXRRoom SwiftPM target, browser runtime and export plugin. Use a disposable checkout of Ada with that target and [SAGA with XR presentation](https://github.com/AdaEngine/SAGA/pull/17) next to this repository. Install Swift 6.3.2 and the matching WASM SDK on Linux or WSL.

Run from the root of AdaExamples with the three repositories named AdaExamples, Ada and SAGA. The copy step replaces the sample files in the disposable engine checkout.

```sh
test -f ../Ada/Sources/OpenXRRoom/OpenXRRoom.swift || exit 1
cp Examples/Technical/WebXRRoom/*.swift ../Ada/Sources/OpenXRRoom/
cd ../Ada
export ADAENGINE_WEB_EXPORT=1 BUILD_WASM=1
export ADAENGINE_SAGA_PACKAGE_PATH="$(cd ../SAGA && pwd)"
swift package --disable-sandbox --scratch-path .build-tools/room-host \
  --allow-writing-to-package-directory --allow-network-connections all export-web \
  --product WebXRRoom --output "$PWD/.build-tools/room-site" \
  --scratch-path .build-tools/room-wasm --swift-sdk swift-6.3.2-RELEASE_wasm --debug
python3 Tools/Windows/serve_web.py --directory .build-tools/room-site --port 8475
```

Open [the local preview](http://127.0.0.1:8475/) on the build machine. Use a trusted HTTPS origin for access from a headset. The headset's loopback address points to the headset itself.
