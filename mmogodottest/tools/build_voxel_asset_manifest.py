#!/usr/bin/env python3
"""Create a stable, checksum-backed inventory of the Godot voxel village assets."""

from __future__ import annotations

import hashlib
import json
import posixpath
from datetime import date
from pathlib import Path
from urllib.parse import unquote


PROJECT_ROOT = Path(__file__).resolve().parents[1]
ASSET_ROOT = PROJECT_ROOT / "assets" / "3d" / "etheria-village-voxel"
OUTPUT = ASSET_ROOT / "ASSET_MANIFEST.json"
KAYKIT_ROOT = PROJECT_ROOT / "assets" / "3d" / "kaykit-medieval-hex"
KAYKIT_OUTPUT = KAYKIT_ROOT / "ASSET_MANIFEST.json"
KAYKIT_SOURCE = "https://github.com/KayKit-Game-Assets/KayKit-Medieval-Hexagon-Pack-1.0"
ADVENTURERS_ROOT = PROJECT_ROOT / "assets" / "3d" / "kaykit-adventurers"
ADVENTURERS_OUTPUT = ADVENTURERS_ROOT / "ASSET_MANIFEST.json"
ADVENTURERS_SOURCE = "https://kaylousberg.com/game-assets/characters-adventurers"
QUATERNIUS_PACK_ROOT = PROJECT_ROOT / "assets" / "3d"
QUATERNIUS_MANIFESTS = [
    {
        "runtime_root": QUATERNIUS_PACK_ROOT / "quaternius-medieval-modular",
        "source_prefix": "Medieval Village MegaKit[Standard]/glTF/",
        "manifest_name": "ASSET_MANIFEST.json",
        "pack_id": "quaternius-medieval-village-standard",
        "author": "Quaternius",
        "source": "https://quaternius.com/packs/medievalvillagemegakit.html",
        "kind": "copied unchanged as a curated runtime subset; GLTF geometry and referenced textures retained",
    },
    {
        "runtime_root": QUATERNIUS_PACK_ROOT / "quaternius-stylized-nature",
        "source_prefix": "Stylized Nature MegaKit[Standard]/glTF/",
        "manifest_name": "ASSET_MANIFEST.json",
        "pack_id": "quaternius-stylized-nature-standard",
        "author": "Quaternius",
        "source": "https://quaternius.com/packs/stylizednaturemegakit.html",
        "kind": "copied unchanged as a curated runtime subset; GLTF geometry and referenced textures retained",
    },
]

SOURCES = {
    "felix-medieval/": {
        "author": "Felix Strefter",
        "license": "CC0-1.0",
        "source": "https://felixstrefter.itch.io/medieval-voxel-assets",
        "kind": "copied unchanged; embedded GLB materials retained",
    },
    "felix-dungeon/": {
        "author": "Felix Strefter",
        "license": "CC0-1.0",
        "source": "https://felixstrefter.itch.io/dungeon-voxel-assets",
        "kind": "copied unchanged; embedded GLB materials retained",
    },
    "vox/dhil/": {
        "author": "Dhil (voxel models based on Quaternius CC0 assets)",
        "license": "CC0-1.0",
        "source": "https://itsdhil.itch.io/medieval-voxel-pack-cc0-based",
        "kind": "MagicaVoxel VOX converted to GLB with tools/vox_to_glb.py",
    },
    "vox/padadu/": {
        "author": "padadu",
        "license": "CC0-1.0",
        "source": "https://padadu.itch.io/voxel-pack-06-medieval-assets",
        "kind": "MagicaVoxel VOX converted to GLB with tools/vox_to_glb.py",
    },
    "dhil/": {
        "author": "Dhil (voxel models based on Quaternius CC0 assets)",
        "license": "CC0-1.0",
        "source": "https://itsdhil.itch.io/medieval-voxel-pack-cc0-based",
        "kind": "Earlier converted derivative retained; not used by the registry",
    },
}


def describe(relative_path: str) -> dict[str, str]:
    for prefix, details in SOURCES.items():
        if relative_path.startswith(prefix):
            return details
    return {
        "author": "Unknown",
        "license": "UNVERIFIED",
        "source": "",
        "kind": "Review before runtime use",
    }


def build_kaykit_manifest() -> int:
    assets = []
    for file_path in sorted([*KAYKIT_ROOT.rglob("*.gltf"), *KAYKIT_ROOT.rglob("*.glb")]):
        relative_path = file_path.relative_to(KAYKIT_ROOT).as_posix()
        dependencies = []
        if file_path.suffix.lower() == ".gltf":
            document = json.loads(file_path.read_text(encoding="utf-8"))
            uris = [item.get("uri", "") for item in [*document.get("buffers", []), *document.get("images", [])]]
            for uri in uris:
                if not uri or uri.startswith("data:"):
                    continue
                if uri.startswith(("http:", "https:", "//")):
                    raise ValueError(f"Remote GLTF dependency in {relative_path}: {uri}")
                dependency_relative = posixpath.normpath(posixpath.join(posixpath.dirname(relative_path), unquote(uri).replace("\\", "/")))
                if dependency_relative == ".." or dependency_relative.startswith("../") or dependency_relative.startswith("/"):
                    raise ValueError(f"GLTF dependency escapes the pack: {relative_path} -> {uri}")
                dependency_path = KAYKIT_ROOT.joinpath(*dependency_relative.split("/"))
                if not dependency_path.is_file():
                    raise FileNotFoundError(f"Missing GLTF dependency: {relative_path} -> {dependency_relative}")
                dependencies.append({
                    "path": dependency_relative,
                    "sha256": hashlib.sha256(dependency_path.read_bytes()).hexdigest(),
                })
        variant = {}
        path_parts = relative_path.split("/")
        if len(path_parts) >= 4 and path_parts[:2] == ["gltf", "buildings"] and path_parts[2] in {"blue", "green", "red", "yellow"}:
            variant["palette"] = path_parts[2]
        assets.append({
            "id": f"kaykit-medieval-hex:{relative_path}",
            "path": relative_path,
            "format": "GLTF" if file_path.suffix.lower() == ".gltf" else "GLB",
            "sha256": hashlib.sha256(file_path.read_bytes()).hexdigest(),
            "dependencies": dependencies,
            "author": "Kay Lousberg (KayKit)",
            "license": "CC0-1.0",
            "source": KAYKIT_SOURCE,
            "kind": "copied unchanged; original geometry and materials retained",
            **({"variants": variant} if variant else {}),
        })
    document = {
        "schemaVersion": 1,
        "generatedAt": date.today().isoformat(),
        "licenseRecord": "ATTRIBUTION.md",
        "assets": assets,
    }
    KAYKIT_OUTPUT.write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return len(assets)


def build_adventurers_manifest() -> int:
    assets = []
    for file_path in sorted([*ADVENTURERS_ROOT.rglob("*.gltf"), *ADVENTURERS_ROOT.rglob("*.glb")]):
        relative_path = file_path.relative_to(ADVENTURERS_ROOT).as_posix()
        model_bytes = file_path.read_bytes()
        document = None
        if file_path.suffix.lower() == ".gltf":
            document = json.loads(model_bytes.decode("utf-8"))
        elif model_bytes[:4] == b"glTF":
            chunk_offset = 12
            while chunk_offset + 8 <= len(model_bytes):
                chunk_length = int.from_bytes(model_bytes[chunk_offset:chunk_offset + 4], "little")
                chunk_type = int.from_bytes(model_bytes[chunk_offset + 4:chunk_offset + 8], "little")
                chunk = model_bytes[chunk_offset + 8:chunk_offset + 8 + chunk_length]
                if chunk_type == 0x4E4F534A:
                    document = json.loads(chunk.decode("utf-8").rstrip(" \t\r\n\x00"))
                    break
                chunk_offset += 8 + chunk_length
        dependencies = []
        if document is not None:
            uris = [item.get("uri", "") for item in [*document.get("buffers", []), *document.get("images", [])]]
            for uri in uris:
                if not uri or uri.startswith("data:"):
                    continue
                if uri.startswith(("http:", "https:", "//")):
                    raise ValueError(f"Remote GLTF dependency in {relative_path}: {uri}")
                dependency_relative = posixpath.normpath(posixpath.join(posixpath.dirname(relative_path), unquote(uri).replace("\\", "/")))
                if dependency_relative == ".." or dependency_relative.startswith("../") or dependency_relative.startswith("/"):
                    raise ValueError(f"GLTF dependency escapes the pack: {relative_path} -> {uri}")
                dependency_path = ADVENTURERS_ROOT.joinpath(*dependency_relative.split("/"))
                if not dependency_path.is_file():
                    raise FileNotFoundError(f"Missing GLTF dependency: {relative_path} -> {dependency_relative}")
                dependencies.append({
                    "path": dependency_relative,
                    "sha256": hashlib.sha256(dependency_path.read_bytes()).hexdigest(),
                })
        assets.append({
            "id": f"kaykit-adventurers:{relative_path}",
            "path": relative_path,
            "format": "GLTF" if file_path.suffix.lower() == ".gltf" else "GLB",
            "sha256": hashlib.sha256(model_bytes).hexdigest(),
            "dependencies": dependencies,
            "author": "Kay Lousberg (KayKit)",
            "license": "CC0-1.0",
            "source": ADVENTURERS_SOURCE,
            "kind": "copied unchanged; embedded rig, animations, geometry and textures retained",
        })
    document = {
        "schemaVersion": 1,
        "generatedAt": date.today().isoformat(),
        "licenseRecord": "ATTRIBUTION.md",
        "assets": assets,
    }
    ADVENTURERS_OUTPUT.write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return len(assets)


def external_dependencies(root: Path, relative_path: str, document: dict) -> list[dict[str, str]]:
    dependencies = []
    uris = [item.get("uri", "") for item in [*document.get("buffers", []), *document.get("images", [])]]
    for uri in uris:
        if not uri or uri.startswith("data:"):
            continue
        if uri.startswith(("http:", "https:", "//")):
            raise ValueError(f"Remote GLTF dependency in {relative_path}: {uri}")
        dependency_relative = posixpath.normpath(posixpath.join(posixpath.dirname(relative_path), unquote(uri).replace("\\", "/")))
        if dependency_relative == ".." or dependency_relative.startswith("../") or dependency_relative.startswith("/"):
            raise ValueError(f"GLTF dependency escapes its runtime pack: {relative_path} -> {uri}")
        dependency_path = root.joinpath(*dependency_relative.split("/"))
        if not dependency_path.is_file():
            raise FileNotFoundError(f"Missing GLTF dependency: {relative_path} -> {dependency_relative}")
        dependencies.append({
            "path": dependency_relative,
            "sha256": hashlib.sha256(dependency_path.read_bytes()).hexdigest(),
        })
    return dependencies


def build_quaternius_manifests() -> list[tuple[str, int]]:
    results = []
    for pack in QUATERNIUS_MANIFESTS:
        runtime_root = pack["runtime_root"]
        assets = []
        model_files = sorted([*runtime_root.rglob("*.gltf"), *runtime_root.rglob("*.glb")])
        for file_path in model_files:
            relative_path = file_path.relative_to(runtime_root).as_posix()
            model_bytes = file_path.read_bytes()
            if file_path.suffix.lower() == ".gltf":
                document = json.loads(model_bytes.decode("utf-8"))
                dependencies = external_dependencies(runtime_root, relative_path, document)
            else:
                dependencies = []
            assets.append({
                "id": f"{pack['pack_id']}:{relative_path}",
                "path": relative_path,
                "sourcePath": str(pack["source_prefix"]) + relative_path,
                "format": "GLTF" if file_path.suffix.lower() == ".gltf" else "GLB",
                "sha256": hashlib.sha256(model_bytes).hexdigest(),
                "dependencies": dependencies,
                "author": pack["author"],
                "license": "CC0-1.0",
                "source": pack["source"],
                "kind": pack["kind"],
            })
        document = {
            "schemaVersion": 1,
            "generatedAt": date.today().isoformat(),
            "licenseRecord": "ATTRIBUTION.md",
            "sourcePack": "Quaternius FreeModels mirror, Standard CC0 release",
            "assets": assets,
        }
        output = runtime_root / str(pack["manifest_name"])
        output.write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        results.append((str(output), len(assets)))
    return results


def main() -> None:
    assets = []
    for file_path in sorted(ASSET_ROOT.rglob("*.glb")):
        relative_path = file_path.relative_to(ASSET_ROOT).as_posix()
        details = describe(relative_path)
        assets.append(
            {
                "id": f"etheria-village-voxel:{relative_path}",
                "path": relative_path,
                "format": "GLB",
                "sha256": hashlib.sha256(file_path.read_bytes()).hexdigest(),
                "dependencies": [],
                **details,
            }
        )

    document = {
        "schemaVersion": 1,
        "generatedAt": date.today().isoformat(),
        "licenseRecord": "ATTRIBUTION.md",
        "assets": assets,
    }
    OUTPUT.write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {len(assets)} GLB records to {OUTPUT}")
    kaykit_count = build_kaykit_manifest()
    print(f"Wrote {kaykit_count} KayKit GLTF/GLB records with dependency checksums to {KAYKIT_OUTPUT}")
    adventurers_count = build_adventurers_manifest()
    print(f"Wrote {adventurers_count} KayKit Adventurers records with dependency checksums to {ADVENTURERS_OUTPUT}")
    for output_path, count in build_quaternius_manifests():
        print(f"Wrote {count} Quaternius records with dependency checksums to {output_path}")


if __name__ == "__main__":
    main()
