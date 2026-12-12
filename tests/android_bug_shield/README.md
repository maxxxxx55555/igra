# Android bug shield

Use Godot 4.7 stable and a dedicated QA profile. From the project root:

    timeout 90 python3 scripts/ci/headless_gate.py
    timeout 90 python3 tests/android_bug_shield/test_scanner.py
    timeout 90 python3 scripts/ci/android_bug_shield.py --repo . --report tests/android_bug_shield/BUG_SHIELD_REPORT.md
    timeout 90 godot --headless --path . res://tests/android_bug_shield/check.tscn

For a live draw sample drop --headless and use --windowed --resolution 1600x720 --rendering-method gl_compatibility. The budget uses the game's budgeted_world_lights cohort. The dummy renderer never reports a draw pass. Neither a desktop renderer nor software GLES3 certifies Android hardware.

The scanner reads a frozen multiset of issue fingerprints taken from the complete 7644f697 tree. A new site or extra copy is a BLOCKER. The audit ledger is independent of the generated Markdown; rewriting the report cannot accept a regression. These are source review sites, not an assertion that every site crashes.

The runtime gate does not baseline defects. It runs three cycles of every core modal and each Shop tab, checks RU/EN after layout, scrolls offscreen controls into view, and visits all lazy Codex subpages in both languages on the last cycle. The 55-second wall-clock guard runs on frames even when paused; keep the outer timeout for a stalled engine thread. Only a clean run under 45 seconds exits 0.

## Reproduced on 7644f697 at 1600×720

**Not certified.** 36 controls fall below 48 pixels in each locale. All 72 localized checks fail deliberately until the UI is corrected. No tolerance or baseline exemption is applied.

| Owner | Targets per language | Measured height |
| --- | ---: | ---: |
| scripts/ui/settings_screen.gd:64 | 6 Settings tabs | 47 |
| scripts/ui/stats_ui.gd:86 | 4 Stats tabs | 47 |
| scripts/ui/quest_journal.gd:81,156 | 3 category and 20 quest buttons | 44 |
| scripts/ui/photo_album_ui.gd:44 | 3 album tabs | 44 |

The 16 textures loaded. The headless scene instantiated suburbs and power_station, measured 3 active budgeted lights in each, and reported zero runtime errors and zero orphan delta. The production UI and its theme are outside this QA change.
