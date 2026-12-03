"""Browse rows and Reference Libraries kinds follow what the core and stock catalog hold.

Every asset kind the Rust core can assign must have a Browse row, so the leaf counts
add up to All, and STOCK_ABSENT must name exactly the Browse kinds the shipped stock
catalog lacks. A new kind in either source fails here instead of hiding in All.
"""

from pathlib import Path
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / "crates/providence-core/src"
RUST_SOURCES = ["codecs/classic_media_catalog.rs", "codecs/classic_special_land_tiles.rs",
                "codecs/classic_scenario_music.rs", "rebuilt/assets.rs"]
STOCK_CATALOG = ROOT / "support/rebuilt/media.json"
BROWSE = ROOT / "godot/src/unified_assets_editor.gd"
COUNTS = ROOT / "godot/src/asset_kind_counts.gd"
GROUPS = {"all", "all-text"}


def rust_kinds() -> set[str]:
    kinds = set()
    for relative in RUST_SOURCES:
        text = (CORE / relative).read_text(encoding="utf-8")
        kinds |= set(re.findall(r'kind(?::|\s*=)\s*"([a-z][a-z-]*)"\.into\(\)', text))
        for block in re.findall(r"let kind = match[^;]*?\};", text, re.S):
            kinds |= set(re.findall(r'=>\s*"([a-z][a-z-]*)"', block))
    return kinds


def browse_kinds() -> set[str]:
    body = BROWSE.read_text(encoding="utf-8").split("func _browse_rows()", 1)[1].split("\nfunc ", 1)[0]
    return set(re.findall(r'\[%\w+, "([a-z-]+)"\]', body))


def main() -> int:
    failures = []
    core, rows = rust_kinds(), browse_kinds()
    if len(core) < 8:
        failures.append(f"only found {sorted(core)} in the core; the kind patterns in this check need updating")
    for kind in sorted(core - rows):
        failures.append(f"the core assigns {kind!r} but Browse has no row for it")
    catalog = json.loads(STOCK_CATALOG.read_text(encoding="utf-8"))
    stock = {(asset.get("descriptor") or asset).get("kind") for asset in catalog["assets"]}
    absent = set(re.findall(r'"([a-z-]+)"', re.search(r"const STOCK_ABSENT := \[([^\]]*)\]", COUNTS.read_text(encoding="utf-8")).group(1)))
    expected = {kind for kind in rows - GROUPS if kind not in stock} | ({"all-text"} if not stock & {"text-resource", "text-style-resource"} else set())
    if absent != expected:
        failures.append(f"STOCK_ABSENT is {sorted(absent)}; the shipped stock catalog lacks {sorted(expected)}")
    for failure in failures:
        print(failure, file=sys.stderr)
    if not failures:
        print(f"PROVIDENCE_ASSET_KINDS_OK core={len(core)} rows={len(rows)} stock-absent={len(absent)}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
