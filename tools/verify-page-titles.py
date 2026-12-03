"""Every Assets and Validate & Publish page title is the shared PageTitle scene.

The scene owns the title font and its 18 px size, so pages cannot drift apart by
copying overrides; this check fails when a page builds its own title label.
"""

from pathlib import Path
import re
import sys

GODOT = Path(__file__).resolve().parents[1] / "godot"
TITLE_SCENE = "res://src/page_title.tscn"
TITLE_FONT = "res://src/page_title_font.tres"
PAGE_TITLES = {
    "src/unified_assets_editor.tscn": ["Title"],
    "src/scenario_picture_content.tscn": ["Title"],
    "src/scenario_sound_content.tscn": ["Title"],
    "src/issues_workbench.tscn": ["Title", "CleanHeading"],
    "src/publish_workbench.tscn": ["Title"],
    "src/decoded_records_workbench.tscn": ["PageTitle"],
    "src/source_evidence_workbench.tscn": ["PageTitle"],
}

# Scenes that inherit a page above and only rename its title.
INHERITED_TITLES = {
    "src/special_land_content.tscn": "src/scenario_picture_content.tscn",
    "src/scenario_icon_content.tscn": "src/scenario_picture_content.tscn",
}


def instanced_titles(text: str) -> set[str]:
    ids = {match.group(1) for match in re.finditer(r'\[ext_resource[^\]]*path="' + re.escape(TITLE_SCENE) + r'"[^\]]*id="([^"]+)"', text)}
    names = set()
    for match in re.finditer(r'\[node name="([^"]+)"[^\]]*instance=ExtResource\("([^"]+)"\)\]', text):
        if match.group(2) in ids:
            names.add(match.group(1))
    return names


def main() -> int:
    failures = []
    title = (GODOT / "src/page_title.tscn").read_text(encoding="utf-8")
    if TITLE_FONT not in title or "theme_override_font_sizes/font_size = 18\n" not in title:
        failures.append("page_title.tscn must use page_title_font.tres at 18 px")
    for scene in sorted((GODOT / "src").glob("*.tscn")):
        if scene.name != "page_title.tscn" and TITLE_FONT in scene.read_text(encoding="utf-8"):
            failures.append(f"{scene.name} sets the title font itself; instance page_title.tscn instead")
    for relative, nodes in PAGE_TITLES.items():
        found = instanced_titles((GODOT / relative).read_text(encoding="utf-8"))
        for node in nodes:
            if node not in found:
                failures.append(f"{relative}: {node} is not a PageTitle instance")
    for relative, base in INHERITED_TITLES.items():
        text = (GODOT / relative).read_text(encoding="utf-8")
        if f'path="res://{base}"' not in text or not re.search(r'\[node name="Title" parent="AssetsHeader"\]', text):
            failures.append(f"{relative}: its title must be the inherited PageTitle of {base}")
        if "theme_override_font" in text.split('[node name="Title" parent="AssetsHeader"]')[-1].split("[node")[0]:
            failures.append(f"{relative}: Title overrides the inherited title font")
    for failure in failures:
        print(failure, file=sys.stderr)
    if not failures:
        print(f"PROVIDENCE_PAGE_TITLES_OK {sum(len(nodes) for nodes in PAGE_TITLES.values()) + len(INHERITED_TITLES)} titles")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
