#!/usr/bin/env python3
"""Package Ada's ZergRush export for a static host with no custom HTTP headers."""

import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
from urllib.parse import unquote
import wave

WEB = Path(__file__).resolve().parent
PROJECT = WEB.parent
MUSIC = {0: "Choir", 23: "Furnace"}
WINDOWS = "https://github.com/AdaEngine/AdaExamples/releases/download/zerg-rush-windows-cd82216/ZergRush-Windows-x64.zip"


def write_notices(export, out):
    engine = Path(os.environ["ADAENGINE_PACKAGE_PATH"])
    checkouts = export.parent / "cache/wasm/checkouts"
    files = [PROJECT / "Design/Credits.md", PROJECT / "LICENSE"]
    files.extend(sorted((PROJECT / "Tools/Notices").glob("*.txt")))
    for path in sorted(checkouts.glob("*/*")):
        if path.is_file() and path.stem.upper() in {"LICENSE", "NOTICE", "COPYING"}:
            files.append(path)
    for relative in (
        "LICENSE", "AUTHORS.md", "Sources/box2d/LICENSE", "Sources/box3d/LICENSE",
        "Sources/gravity-lang/LICENSE", "Sources/harfbuzz/COPYING", "Sources/miniaudio/LICENSE",
        "Sources/msdf-atlas-gen/LICENSE.txt", "Sources/msdf-atlas-gen/msdfgen/LICENSE.txt",
        "Sources/msdf-atlas-gen/freetype/docs/FTL.TXT", "Sources/RecastNavigation/License.txt",
    ):
        files.append(engine / relative)
    notices = {}
    for path in files:
        body = path.read_text(encoding="utf-8", errors="replace").strip()
        notices.setdefault(body, []).append(path.parent.name + "/" + path.name)
    for relative, lines in (
        ("msdf-atlas-gen/tinyxml/tinyxml2.h", slice(22)),
        ("libpng/libpng/include/png.h", slice(159)),
        ("CImageDecoder/Vendor/stb_image.h", slice(-41, None)),
    ):
        path = engine / "Sources" / relative
        notices["\n".join(path.read_text(errors="replace").splitlines()[lines])] = [relative]
    with (out / "Notices.txt").open("w", encoding="utf-8") as file:
        for body, names in notices.items():
            file.write(", ".join(names) + "\n\n" + body + "\n\n")


def digest(data):
    return hashlib.sha256(data).hexdigest()[:14]


def packed(out, name, data):
    blob = gzip.compress(data, compresslevel=6, mtime=0)
    path = out / (name + "." + digest(blob) + ".gz")
    path.write_bytes(blob)
    print(f"{path.name}  {len(data):,} -> {len(blob):,} bytes")
    return {"url": "./" + path.name, "size": len(data)}


def resources(export):
    entries = json.loads((export / "ada-resource-manifest.json").read_text())
    for path in sorted((PROJECT / "Assets").rglob("*")):
        if not path.is_file() or path.name in {name + ".wav" for name in MUSIC.values()}:
            continue
        key = path.relative_to(PROJECT).as_posix()
        entries.append({"path": "/" + key, "url": "./" + key})
    payload = bytearray()
    for entry in entries:
        base = PROJECT if entry["url"].startswith("./Assets/") else export
        path = (base / unquote(entry["url"])).resolve()
        if not path.is_relative_to(base):
            raise ValueError(f"Outside the export: {path}")
        data = path.read_bytes()
        entry.update(offset=len(payload), size=len(data))
        payload.extend(data)
    header = json.dumps(entries, separators=(",", ":")).encode()
    return struct.pack("<I", len(header)) + header + payload


def tracks(out):
    for index, name in MUSIC.items():
        data = (WEB / "Audio" / (name + ".mp3")).read_bytes()
        path = out / (name + "." + digest(data) + ".mp3")
        path.write_bytes(data)
        with wave.open(str(PROJECT / "Assets" / (name + ".wav"))) as source:
            if source.getframerate() != 48000 or source.getnchannels() != 2 or source.getnframes() % 19200:
                raise ValueError("Expected complete beats at 150 BPM")
            yield {"id": index, "url": "./" + path.name, "frames": source.getnframes()}


def customize(main, build):
    """Keep the pinned engine's WASI, SAGA, Mado and Swift bridge setup intact."""
    def edit(old, new):
        nonlocal main
        if main.count(old) != 1:
            raise ValueError("Unexpected Ada web exporter near " + old[:65])
        main = main.replace(old, new)

    def replace_section(start, end, new):
        offset = main.index(start)
        edit(main[offset:main.index(end, offset)], new)

    main = ('import { inflate, launch, stageLabel } from "./launcher.mjs";\n'
            'const build = ' + json.dumps(build, separators=(",", ":")) + ';\n'
            'let wasmInstance;\n' + main)
    edit("  let wasmInstance;\n", "")
    edit("compileEngine, fetchResources", "compileEngine")
    edit("loaderStatus.textContent = status;", "loaderStatus.textContent = stageLabel(nextProgress);")
    replace_section("function failLoader(", "async function run()", "")
    edit("async function run()", "async function run({ audio, input, files, fail, adapter: hardware })")
    edit('navigator.gpu.requestAdapter({ powerPreference: "high-performance" })', 'hardware')
    edit('new URL("./ZergRush.wasm", import.meta.url)', 'new URL(build.wasm.url, import.meta.url)')
    edit("fetch(wasmURL)", 'inflate(wasmURL, build.wasm.size, "application/wasm")')
    # One compressed archive for hundreds of files. Install the same virtual
    # paths as SwiftPM, including the offline-compiled Core3D shader variants.
    replace_section('    const response = await fetch(new URL("./ada-resource-manifest.json"',
                    '    for (const [index, entry] of manifest.entries())', """    const [{ manifest, resources }] = await files;
    installResourceFetchResolver(manifest);
    const root = new Map();
""")
    edit("directory.set(parts[parts.length - 1], new File(bytes, { readonly: true }));",
         "entry.file = new File(bytes, { readonly: true });\n      directory.set(parts[parts.length - 1], entry.file);")
    edit("const resourceURL = new URL(entry.url, import.meta.url).href;", "const resourceURL = entry;")
    edit("return originalFetch(resourceURL, init);", "return Promise.resolve(new Response(resourceURL.file.data));")
    edit("const importObject = {", "const importObject = {\n    zergAudio: audio.imports,\n    zergInput: input.imports,")
    edit('["ZergRush.wasm"], [], [', '["ZergRush.wasm", ...(new URLSearchParams(location.search).has("trace") ? ["--trace"] : [])], [], [')
    edit("ConsoleStdout.lineBuffered((line) => console.log(line)),", """ConsoleStdout.lineBuffered(line => {
      console.log(line);
      if (line.startsWith("Zerg Rush: ")) fail(new Error(line));
    }),""")
    edit("  swift.main();\n  hideLoader();", "  swift.main();")
    edit("run().catch(failLoader);", "launch({ run, build, hideLoader, getMemory: () => wasmInstance.exports.memory });")
    return main


def package(export, out, poster):
    if out == export or export.is_relative_to(out) or out.is_relative_to(export):
        raise ValueError("Use separate directories for the raw export and the static site")
    out.mkdir(parents=True, exist_ok=True)
    for name in ["runtime.mjs", "bridge-js.js", "mado-runtime.js", "engine-audio.js",
                 "saga-webgpu.mjs", "saga-golden.mjs", "startup.mjs"]:
        shutil.copyfile(export / name, out / name)
    shutil.copytree(export / "browser-wasi-shim", out / "browser-wasi-shim",
                    dirs_exist_ok=True, copy_function=shutil.copyfile)
    for name in ["launcher.mjs", "zerg-audio.mjs", "zerg-input.mjs"]:
        shutil.copyfile(WEB / name, out / name)
    shutil.copyfile(PROJECT / "Tools/Oswald.ttf", out / "Oswald.ttf")
    shutil.copyfile(PROJECT / "Assets/Oswald-OFL.txt", out / "Oswald-OFL.txt")
    write_notices(export, out)
    if poster is None:
        poster = "./FurnaceKnight.png"
        shutil.copyfile(PROJECT / "Design/FurnaceKnight.png", out / "FurnaceKnight.png")

    build = {
        "wasm": packed(out, "ZergRush.wasm", (export / "ZergRush.wasm").read_bytes()),
        "pack": packed(out, "Foundry.bin", resources(export)),
        "tracks": list(tracks(out))
    }
    sizes = sum((out / item["url"]).stat().st_size for item in [build["wasm"], build["pack"], *build["tracks"]])
    main = customize((export / "main.js").read_text(), build)
    (out / "main.js").write_text(main)
    html = (WEB / "embed.html").read_text()
    html = html.replace("WINDOWS_URL", WINDOWS).replace("POSTER_URL", poster)
    html = html.replace("PAYLOAD_MB", str(round(sizes / 1e6))).replace("BUILD_ID", digest(main.encode()))
    (out / "embed.html").write_text(html)
    print(f"Play at /embed.html  {sizes:,} bytes on launch")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--poster", help="URL of an existing copy of Design/FurnaceKnight.png")
    options = parser.parse_args()
    package(options.export.resolve(), options.out.resolve(), options.poster)
