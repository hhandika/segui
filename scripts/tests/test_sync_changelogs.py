"""Unit tests for scripts/docs/sync_changelogs.py."""

from __future__ import annotations

from pathlib import Path
import sys
import tempfile
import unittest

DOCS_SCRIPTS_DIR: Path = Path(__file__).resolve().parent.parent / "docs"
if str(DOCS_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(DOCS_SCRIPTS_DIR))

import sync_changelogs  # noqa: E402


class ParseChangelogTest(unittest.TestCase):
    """Tests for parsing SEGUI, SEGUL, and PySEGUL changelog formats."""

    def test_parses_mixed_heading_and_section_formats(self) -> None:
        raw = """# Release Notes

## v1.0.0

New Features:

- First feature.
- Second feature:
  - Nested item.

Breaking Changes:

- Breaking item.

### v0.21.0

- Old release note.

## 0.5.0 (2026-11-16)

- PySEGUL note.

### Breaking Changes

- Require Python 3.9.
"""
        releases = sync_changelogs.parse_changelog(raw)
        self.assertEqual(
            [rel.heading for rel in releases],
            ["v1.0.0", "v0.21.0", "v0.5.0 - 2026-11-16"],
        )
        self.assertEqual(
            releases[0].section("New Features").items,
            ["- First feature.", "- Second feature:", "  - Nested item."],
        )
        self.assertEqual(
            releases[0].section("Breaking Changes").items,
            ["- Breaking item."],
        )
        self.assertEqual(releases[1].sections[0].title, "")
        self.assertEqual(releases[2].sections[0].items, ["- PySEGUL note."])


class SyncChangelogsTest(unittest.TestCase):
    """Tests for generating releases.mdoc and syncing intro.mdoc."""

    def test_syncs_releases_page_and_whats_new_preserving_surrounding_text(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            segui_log = root / "segui.md"
            segul_log = root / "segul.md"
            pysegul_log = root / "pysegul.md"
            releases_out = root / "docs" / "releases.mdoc"
            intro_path = root / "docs" / "intro.mdoc"
            intro_path.parent.mkdir(parents=True, exist_ok=True)

            segui_log.write_text(
                "## v2.0.0\n\n### New Features\n\n- GUI feature.\n",
                encoding="utf-8",
            )
            segul_log.write_text(
                "## v1.0.0\n\nNew Features:\n\n- CLI feature.\n\nBreaking Changes:\n\n- CLI breaking.\n",
                encoding="utf-8",
            )
            pysegul_log.write_text(
                "## v1.0.0\n\n- Python feature.\n\n### Breaking Changes\n\n- Require Python 3.10 or later.\n",
                encoding="utf-8",
            )
            intro_path.write_text(
                """---
title: Introduction
---

Intro text.

## What's new

Old content.

## Platform support

Keep me.
""",
                encoding="utf-8",
            )

            sync_changelogs.sync_changelogs(
                segui_path=segui_log,
                segul_path=segul_log,
                pysegul_path=pysegul_log,
                releases_out=releases_out,
                intro_path=intro_path,
            )

            releases_text = releases_out.read_text(encoding="utf-8")
            self.assertIn('{% tabitem label="SEGUI" %}', releases_text)
            self.assertIn('{% tabitem label="SEGUL" %}', releases_text)
            self.assertIn('{% tabitem label="PySEGUL" %}', releases_text)
            self.assertIn("## v2.0.0", releases_text)
            self.assertIn("- CLI feature.", releases_text)
            self.assertIn("- Python feature.", releases_text)

            intro_text = intro_path.read_text(encoding="utf-8")
            self.assertNotIn("Old content.", intro_text)
            self.assertIn("Intro text.", intro_text)
            self.assertIn("## Platform support\n\nKeep me.", intro_text)
            self.assertIn("### SEGUI v2.0.0", intro_text)
            self.assertIn("### SEGUL v1.0.0", intro_text)
            self.assertIn("### PySEGUL v1.0.0", intro_text)
            self.assertIn("[Releases](/docs/releases/)", intro_text)
            self.assertIn("- Require Python 3.10 or later.", intro_text)


if __name__ == "__main__":
    unittest.main()
