# v0.6.0-beta.6 release notes

Providence v0.6.0-beta.6 updates the native Godot/Rust scenario editor.
The final web release remains available as v0.5.9 and on `legacy/tauri`.

Scenarios exported as schema v9 packages need Realmz Rebuilt 0.2.13 or later.
Most imported Classic scenarios now export as v9, because they have monsters on
more than one hostile team.

Changes since beta.5:

- Work in redesigned tool screens: each tool family has one row of route tabs
  and resizable sidebars that remember their width. Providence opens on a
  welcome screen with View Scenario, New, Open and Open Recent.
- Write Safe Scenario Actions in a project that targets Rebuilt Enhanced,
  visually or as code, with references to your scenario's records checked as
  you write. Enhanced Timelines add these steps to Action Points, XAPs and
  Simple and Complex Encounters, and Status Effects and record Script Hooks
  extend spells, items and monsters. Packages that use them publish as schema
  v8. Classic Compatible projects are unchanged.
- Undo and Redo name the step they will undo, and ask before reverting a step
  made by another editor or an earlier session.
- When another editor changes a record you have open, an unedited record
  refreshes in place; an edited one warns you and must be reopened before it
  can apply.
- Imported monsters keep their Classic hostile team, so two enemy teams that
  fight each other in Classic still do in Rebuilt. Packages that need this
  publish as schema v9.
- Imported scenarios keep monster rows that have no difficulty counterpart,
  such as those in Araman's Ring and Dark Portal, so Rebuilt can install them.
- Converter fixes from the public converter line: an imported Player Map
  reference that cannot be shown is deferred instead of blocking readiness,
  every imported Extra Action Point can be allocated, and random-region writes
  to empty slots work in Rebuilt.
- Change Action Point State (Code 13) targets are described and checked the way
  Rebuilt runs them, and dungeon ranges are chosen by record number.
- New monsters start hostile and one cell wide, as most shipped monsters are.
- Set Rebuilt preview paths in **Edit > Preferences**.
- Preview scenario-owned monster artwork and portraits in Assets.
- A new project is no longer blocked by a stock door item it never uses.
- rusqlite, rmcp and rustix are updated for published security advisories.

Included native workflows:

- Native Land and Dungeon editing, smart terrain, directional Magic Brush,
  special stamps, map overlays and JPEG export.
- Action Points, XAPs, quests, encounters, battles, monsters and difficulty
  variants; library drag and drop and bulk variant generation.
- Items, shops, treasure, spells, races, castes, strings, startup and media tools.
- Actionable validation, retained-source preservation and reviewed repairs.
- Safe Scenario Actions, Enhanced Timelines, Status Effects and Script Hooks
  for Rebuilt Enhanced projects.
- Classic folder/StuffIt export and compiled Rebuilt scenario packages.
- Formatted Divinity Manual with the Red Dragon shortcut, and offline Help.

Downloads include the native tools, licensed stock reference resources, music
preview, exact build identities and notices. Windows and Linux builds are x64;
the macOS app is universal for Intel and Apple Silicon and is not notarized.
Extract the complete archive before launching Providence. On macOS 15 and later,
open Providence once, then approve it in **System Settings > Privacy & Security**
with **Open Anyway**; Control-click **Open** no longer bypasses Gatekeeper.

Native source is GPL-3.0-or-later. Realmz/Divinity resources retain their separate
CC BY-NC-SA 4.0 and original notices. `SOURCE-LICENSE.md` in each download
explains how to share it.

This is a beta. Import/export checks do not certify campaign completion or
remove inherited scenario authoring errors. Rebuilt playtest uses a separate
compatible Rebuilt installation.

All 40 scenarios in the reference corpus passed the release gate: fresh import,
save and reopen, byte-exact no-edit Classic export, and a validated Rebuilt
archive. The results and exact build identities are in
`docs/public/compatibility-audit.json`. Rebuilt checks use an explicit
application-rules audit profile; they do not establish the intended custom-rule
selection or campaign completion for each scenario.
