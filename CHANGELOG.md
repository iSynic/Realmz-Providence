# Changelog

Notable changes to Providence. Each release on the
[Releases](https://github.com/iSynic/Realmz-Providence/releases) page has the
full notes and downloads.

## 0.6.0-beta.6

- Redesigned tool screens. Each tool family has one row of route tabs and
  resizable sidebars that remember their width, and Providence opens on a
  welcome screen with View Scenario, New, Open and Open Recent.
- Safe Scenario Actions: in a project that targets Rebuilt Enhanced, write
  scenario scripts visually or as code, with references to your scenario's
  records checked as you write. Enhanced Timelines add these steps to Action
  Points, XAPs and Simple and Complex Encounters, and Status Effects and record
  Script Hooks extend spells, items and monsters. Packages that use them
  publish as schema v8. Classic Compatible projects are unchanged.
- Undo and Redo name the step they will undo, and ask before reverting a step
  made by another editor or an earlier session.
- When another editor changes a record you have open, an unedited record
  refreshes in place; an edited one warns you and must be reopened before it
  can apply.
- Imported monsters keep their Classic hostile team, so two enemy teams that
  fight each other in Classic still do in Rebuilt. Packages that need this
  publish as schema v9, which requires Realmz Rebuilt 0.2.13 or later.
- Imported scenarios keep monster rows that have no difficulty counterpart,
  such as those in Araman's Ring and Dark Portal, so Rebuilt can install them.
- Converter fixes from the public converter line: an imported Player Map
  reference that cannot be shown is deferred instead of blocking readiness,
  every imported Extra Action Point can be allocated, and random-region writes
  to empty slots work in Rebuilt.
- Change Action Point State (Code 13) targets are described and checked the way
  Rebuilt runs them, and dungeon ranges are chosen by record number.
- New monsters start hostile and one cell wide, as most shipped monsters are.
- Set Rebuilt preview paths in Edit > Preferences.
- Scenario-owned monster artwork and portraits preview in Assets.
- A new project is no longer blocked by a stock door item it never uses.
- Updated rusqlite, rmcp and rustix for published security advisories.

## 0.6.0-beta.5

- Closing Providence while a file or folder dialog is still open, even one
  hidden behind the editor window, no longer leaves Providence hanging.
- Downloads unzip as about 75 files instead of nearly 3,500. The stock media
  library now ships as one archive and the Rust dependency licenses as one
  file.
- In an imported scenario you can now add the first record of a kind the
  original scenario had no file for, such as its first player map or XAP.
  Classic and Rebuilt export build that file the same way Classic export
  always has, and the export result says which files were built.
- Workbench pages are built the first time you open them, so the packaged
  editor starts in about 1.9 seconds instead of 4.6.
- Interface scaling follows your display automatically, or a size you choose
  and keep.
- Offline Help ships with the editor.
- MCP clients can author in your open project through a shared native session,
  attach to a project folder you grant them, and generate terrain.
- Special Land fills in missing collision data from the reviewed Data Solids,
  and paint collection actions no longer fail while another operation runs.
- Imported scenarios publish as schema v7 packages that keep complete native
  records; newly authored scenarios stay on schema v6.
- Readiness reports item slots in shops and treasures that no program opens or
  awards as one summary per file, instead of thousands of separate warnings.
  Shops and treasures a program does use still list every broken slot.
- A rejected command is rolled back, and a change the native host never
  confirmed is reported as outcome-unknown instead of being assumed saved. If
  the host fails mid-request it stops without saving, and you reopen from your
  last save.
- Saving after an edit now keeps everything that edit changed. Before, a few
  edits (creating a monster, editing its description, generating variants,
  repairing battle monster references, updating a map cell and adding a quest
  label) could leave related changes out of the save until the next different
  kind of edit was saved.
- Fixed a stray library folder created by empty launch arguments, and text that
  had been garbled as Windows-1252.
- Downloads include `SOURCE-LICENSE.md`, which explains how to share them.

## 0.6.0-beta.4 (2026-10-14)

- Imported scenario packages keep exact Classic tile words, including Action
  Point markers and secret encodings.
- Edit tile entry markers in the Action Point editor, in the same Apply/Undo
  step as chance and step edits.
- Filter Action Point catalogs and map markers by chance, marker presence,
  precedence and program checks.
- See applied activation context in map sidebars and View Flow.
- Open Action Points, Player Maps, Random Rectangles and View Flow in their own
  windows, keeping drafts and map context.
- Smoother Smart Terrain previews and widening.

## 0.6.0-beta.3 (2026-10-11)

- Open projects and import scenarios faster, with progress and safe
  cancellation; the current project stays open until its replacement is ready.
- Less work on unchanged saves, and artwork loads progressively.
- A centered, scaling Battle placement canvas and a resizable Scenario Monsters
  palette.
- Export Scenario, My Library and Stock assets one at a time or in bulk, as PNG,
  WAV, UTF-8 text or original MOD.
- Filter Action Points by the current map.

## 0.6.0-beta.2 (2026-10-09)

- Browse complete catalogs in Battles, Spells, Items, Action Points and XAPs.
- Fixed missed clicks when switching action steps.
- Economy tabs and the Inspector stay in step with the selected section.
- Explore script links in View Flow, with step summaries and navigation.
- Classic Quests terminology throughout.

## 0.6.0-beta.1 (2026-10-07)

The first native Godot/Rust beta, replacing the React/Tauri editor. The last web
release remains available as v0.5.9 and on the `legacy/tauri` branch.

- Land and Dungeon editing, smart terrain, the directional Magic Brush, special
  stamps, map overlays and JPEG export.
- Action Points, XAPs, quests, encounters, battles, monsters and difficulty
  variants, with library drag and drop and bulk variant generation.
- Items, shops, treasure, spells, races, castes, strings, startup and media.
- Actionable validation, preserved source data and reviewed repairs.
- Classic folder and StuffIt export, and compiled Rebuilt scenario packages.
- The formatted Divinity Manual.
