"""Inspect the two weapon meshes and the four animated GLB files shipped with the game."""
import json
from pathlib import Path
import struct

import numpy as np


ASSETS = Path(__file__).resolve().parents[1] / "Assets"


def weapon(name, controls):
    raw = (ASSETS / f"{name}.mesh").read_bytes()
    count, size = struct.unpack_from("<II", raw)
    assert len(raw) == 8 + 48 * count + 4 * size and size % 3 == 0
    vertices = np.frombuffer(raw, "<f4", count=12 * count, offset=8).reshape(count, 12)
    indices = np.frombuffer(raw, "<u4", offset=8 + 48 * count).reshape(-1, 3)
    assert np.isfinite(vertices).all() and indices.max() < count
    assert np.abs(np.linalg.norm(vertices[:, 4:7], axis=1) - 1).max() < .01
    groups = vertices[:, 7]
    assert np.all(groups[indices] == groups[indices[:, 0], None])
    points = vertices[indices, :3]
    area = np.cross(points[:, 1] - points[:, 0], points[:, 2] - points[:, 0])
    assert np.linalg.norm(area, axis=1).min() > 1e-12
    assert controls.issubset(set(groups))
    print(name, count, "vertices", size // 3, "triangles")


def character(name, bone_count, clips):
    raw = (ASSETS / f"{name}.glb").read_bytes()
    magic, version, total, length, kind = struct.unpack_from("<4sIII4s", raw)
    assert (magic, version, total, kind) == (b"glTF", 2, len(raw), b"JSON")
    data = json.loads(raw[20:20 + length])
    node = next(n for n in data["nodes"] if "skin" in n and "mesh" in n)
    skin = data["skins"][node["skin"]]
    accessors = data["accessors"]
    assert len(skin["joints"]) == accessors[skin["inverseBindMatrices"]]["count"] == bone_count
    primitive, = data["meshes"][node["mesh"]]["primitives"]
    assert primitive.get("mode", 4) == 4 and accessors[primitive["indices"]]["count"] % 3 == 0
    attributes = primitive["attributes"]
    count = accessors[attributes["POSITION"]]["count"]
    for attr in ("NORMAL", "TEXCOORD_0", "TANGENT", "JOINTS_0", "WEIGHTS_0"):
        assert accessors[attributes[attr]]["count"] == count > 0, (name, attr)
    material = data["materials"][primitive["material"]]
    pbr = material["pbrMetallicRoughness"]
    for texture in (pbr["baseColorTexture"], pbr["metallicRoughnessTexture"], material["normalTexture"]):
        source = data["textures"][texture["index"]]["source"]
        assert "bufferView" in data["images"][source], (name, "missing embedded image")
    assert {clip["name"] for clip in data["animations"]} == clips
    for clip in data["animations"]:
        assert clip["channels"] and clip["samplers"], (name, clip["name"])
        for sampler in clip["samplers"]:
            frames = accessors[sampler["input"]]
            assert frames["count"] > 1 and frames["max"][0] > frames["min"][0]
    print(name, count, "vertices", bone_count, "joints", ", ".join(sorted(clips)))


weapon("Mill", {7, 13, 14, 15, 18})
weapon("Breaker", {15, 16, 17})
character("HornedStalker", 27, {"Idle", "Walk", "Run", "Attack"})
character("HoodedReaper", 26, {"Hover", "Glide", "Cast"})
character("RamJuggernaut", 23, {"Idle", "Walk", "Attack", "Charge"})
character("FurnaceKnight", 25, {"Idle", "Walk", "Attack", "Cast"})
