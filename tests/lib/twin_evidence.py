import hashlib
import json
import os
import struct
import zlib
from pathlib import Path


def inspect_png(path: Path) -> dict:
    data = path.read_bytes()
    if len(data) < 33 or data[:8] != b"\x89PNG\r\n\x1a\n":
        raise AssertionError(f"{path.name}: not a valid PNG file ({len(data)} bytes)")

    width = None
    height = None
    idat_chunks = []
    pos = 8
    while pos + 12 <= len(data):
        length, chunk_type = struct.unpack(">I4s", data[pos : pos + 8])
        chunk_data = data[pos + 8 : pos + 8 + length]
        if chunk_type == b"IHDR" and length >= 8:
            width, height = struct.unpack(">II", chunk_data[:8])
        elif chunk_type == b"IDAT":
            idat_chunks.append(chunk_data)
        elif chunk_type == b"IEND":
            break
        pos += 12 + length

    if not width or not height:
        raise AssertionError(f"{path.name}: missing IHDR dimensions")
    if not idat_chunks:
        raise AssertionError(f"{path.name}: missing IDAT pixel data")

    raw = zlib.decompress(b"".join(idat_chunks))
    step = max(1, len(raw) // 200000)
    sample = raw[::step]
    unique_bytes = len(set(sample))
    nonzero_bytes = sum(1 for b in sample if b != 0)
    if unique_bytes < 12 or nonzero_bytes < 100:
        raise AssertionError(
            f"{path.name}: screenshot appears blank/solid "
            f"(unique_bytes={unique_bytes}, nonzero_bytes={nonzero_bytes}, bytes={len(data)})"
        )

    return {
        "file": path.name,
        "width": width,
        "height": height,
        "bytes": len(data),
        "unique_sample_bytes": unique_bytes,
        "sha256": hashlib.sha256(data).hexdigest(),
    }


def capture_and_verify_screenshot(machine, name: str, min_width: int = 640, min_height: int = 480) -> dict:
    machine.screenshot(name)
    out_dir = Path(os.environ["out"])
    png_path = out_dir / f"{name}.png"
    if not png_path.is_file():
        raise AssertionError(f"Expected screenshot {png_path} was not created")
    info = inspect_png(png_path)
    if info["width"] < min_width or info["height"] < min_height:
        raise AssertionError(
            f"{png_path.name}: dimensions {info['width']}x{info['height']} below {min_width}x{min_height}"
        )
    info["name"] = name
    return info


def assert_distinct_screenshots(screenshots: list) -> None:
    seen = {}
    for entry in screenshots:
        digest = entry["sha256"]
        name = entry["name"]
        if digest in seen:
            raise AssertionError(
                f"Screenshots '{seen[digest]}' and '{name}' are byte-identical "
                f"(sha256={digest}); UI state did not visually change"
            )
        seen[digest] = name


def write_evidence_manifest(environment: str, screenshots: list, checks: dict) -> None:
    assert_distinct_screenshots(screenshots)
    out_dir = Path(os.environ["out"])
    manifest = {
        "schema_version": "keystone-desktop-digital-twin-v1",
        "environment": environment,
        "screenshots": screenshots,
        "checks": checks,
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
