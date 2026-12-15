#!/usr/bin/env python3
"""Sync SEGUI, SEGUL, and PySEGUL changelogs into the website docs.

Generates `website/src/content/docs/docs/releases.mdoc` from each project's
`CHANGELOG.md` and updates the `## What's new` section of
`website/src/content/docs/docs/intro.mdoc` with links to `/docs/releases/`.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass, field
from pathlib import Path
import re
import sys

REPO_ROOT: Path = Path(__file__).resolve().parents[2]
DEFAULT_RELEASES_OUT: Path = (
    REPO_ROOT / "website" / "src" / "content" / "docs" / "docs" / "releases.mdoc"
)
DEFAULT_INTRO_PATH: Path = (
    REPO_ROOT / "website" / "src" / "content" / "docs" / "docs" / "intro.mdoc"
)

VERSION_HEADING_RE: re.Pattern[str] = re.compile(
    r"^#{2,3}\s+(Unreleased|v?\d+\.\d+\.\d+.*)$"
)
PAREN_DATE_RE: re.Pattern[str] = re.compile(
    r"^(.*?)\s*\((\d{4}-\d{2}-\d{2})\)\s*$"
)
DASH_DATE_RE: re.Pattern[str] = re.compile(
    r"^(.*?)\s+-\s+(\d{4}-\d{2}-\d{2})\s*$"
)
SECTION_HEADING_RE: re.Pattern[str] = re.compile(r"^#{3,4}\s+(.+)$")
COLON_SECTION_RE: re.Pattern[str] = re.compile(r"^([A-Za-z][A-Za-z ]+):\s*$")
BULLET_RE: re.Pattern[str] = re.compile(r"^(\s*)[-*]\s+(.*)$")

SECTION_TITLE_ALIASES: dict[str, str] = {
    "new features": "New Features",
    "improvements": "Improvements",
    "bug fixes": "Bug Fixes",
    "breaking changes": "Breaking Changes",
    "api breaking changes": "Breaking Changes",
    "performance": "Performance",
    "other changes": "Other Changes",
}


@dataclass
class ChangelogSection:
    """A subsection within a release (e.g., New Features or Bug Fixes)."""

    title: str
    items: list[str] = field(default_factory=list)


@dataclass
class ReleaseEntry:
    """A single parsed release from a CHANGELOG.md file."""

    version: str
    date: str | None
    sections: list[ChangelogSection] = field(default_factory=list)

    @property
    def heading(self) -> str:
        """Return the normalized heading text for this release."""
        if self.date:
            return f"{self.version} - {self.date}"
        return self.version

    def section(self, title: str) -> ChangelogSection | None:
        """Return the first section matching `title` case-insensitively."""
        target = title.casefold()
        for sec in self.sections:
            if sec.title.casefold() == target:
                return sec
        return None


def normalize_version(raw_version: str) -> str:
    """Normalize numeric versions to include a leading `v`."""
    cleaned = raw_version.strip()
    if cleaned and cleaned[0].isdigit():
        return f"v{cleaned}"
    return cleaned


def split_version_and_date(raw_heading: str) -> tuple[str, str | None]:
    """Extract normalized version and optional YYYY-MM-DD date."""
    for pattern in (DASH_DATE_RE, PAREN_DATE_RE):
        match = pattern.match(raw_heading.strip())
        if match:
            return normalize_version(match.group(1)), match.group(2)
    return normalize_version(raw_heading), None


def normalize_section_title(raw_title: str) -> str:
    """Normalize common changelog section titles."""
    cleaned = raw_title.strip().rstrip(":")
    return SECTION_TITLE_ALIASES.get(cleaned.casefold(), cleaned)


def parse_changelog(content: str) -> list[ReleaseEntry]:
    """Parse a CHANGELOG.md string into structured release entries."""
    releases: list[ReleaseEntry] = []
    current_release: ReleaseEntry | None = None
    current_section: ChangelogSection | None = None

    for line in content.splitlines():
        version_match = VERSION_HEADING_RE.match(line.strip())
        if version_match:
            version, date = split_version_and_date(version_match.group(1))
            current_release = ReleaseEntry(version=version, date=date)
            releases.append(current_release)
            current_section = None
            continue

        if current_release is None:
            continue

        section_match = SECTION_HEADING_RE.match(line.strip())
        if section_match:
            title = normalize_section_title(section_match.group(1))
            current_section = ChangelogSection(title=title)
            current_release.sections.append(current_section)
            continue

        colon_match = COLON_SECTION_RE.match(line.strip())
        if colon_match:
            title = normalize_section_title(colon_match.group(1))
            current_section = ChangelogSection(title=title)
            current_release.sections.append(current_section)
            continue

        bullet_match = BULLET_RE.match(line)
        if bullet_match:
            indent = bullet_match.group(1)
            text = bullet_match.group(2).strip()
            if current_section is None:
                current_section = ChangelogSection(title="")
                current_release.sections.append(current_section)
            current_section.items.append(f"{indent}- {text}")
            continue

        if line.strip() and current_section is not None and current_section.items:
            current_section.items[-1] = (
                f"{current_section.items[-1]} {line.strip()}"
            )

    return [
        rel
        for rel in releases
        if any(section.items for section in rel.sections)
    ]


def resolve_changelog_path(
    explicit: Path | None,
    candidates: tuple[Path, ...],
    project_name: str,
) -> Path:
    """Resolve a CHANGELOG.md file from an explicit path or sibling repos."""
    if explicit is not None:
        resolved = explicit / "CHANGELOG.md" if explicit.is_dir() else explicit
        if not resolved.is_file():
            raise FileNotFoundError(
                f"Could not find {project_name} changelog at {resolved}."
            )
        return resolved

    for candidate in candidates:
        if candidate.is_file():
            return candidate

    searched = ", ".join(str(path) for path in candidates)
    raise FileNotFoundError(
        f"Could not locate {project_name} CHANGELOG.md. Checked: {searched}"
    )


def render_release_block(release: ReleaseEntry) -> list[str]:
    """Render a single release entry into Markdown lines."""
    lines = [f"## {release.heading}", ""]
    for section in release.sections:
        if not section.items:
            continue
        if section.title:
            lines.append(f"### {section.title}")
            lines.append("")
        lines.extend(section.items)
        lines.append("")
    return lines


def render_releases_page(
    segui_releases: list[ReleaseEntry],
    segul_releases: list[ReleaseEntry],
    pysegul_releases: list[ReleaseEntry],
) -> str:
    """Render the combined `releases.mdoc` documentation page."""
    lines: list[str] = [
        "---",
        "title: Releases",
        "description: Release notes and changelogs for SEGUI, SEGUL, and PySEGUL.",
        "tableOfContents: false",
        "---",
        "",
        "Release notes for **SEGUI** (GUI), **SEGUL** (CLI and Rust), and **PySEGUL** (Python).",
        "",
        "{% tabs %}",
    ]

    projects = (
        ("SEGUI", segui_releases),
        ("SEGUL", segul_releases),
        ("PySEGUL", pysegul_releases),
    )
    for label, releases in projects:
        lines.append(f'{{% tabitem label="{label}" %}}')
        lines.append("")
        for release in releases:
            lines.extend(render_release_block(release))
        lines.append("{% /tabitem %}")

    lines.append("{% /tabs %}")
    lines.append("")
    return "\n".join(lines)


def _highlight_bullets(release: ReleaseEntry) -> list[str]:
    """Pick top-level user-facing highlight bullets for What's new."""
    preferred = release.section("New Features")
    if preferred and preferred.items:
        return list(preferred.items)

    bullets: list[str] = []
    for section in release.sections:
        if section.title.casefold() == "breaking changes":
            continue
        bullets.extend(section.items)
    return bullets


def render_whats_new(
    segui_latest: ReleaseEntry,
    segul_latest: ReleaseEntry,
    pysegul_latest: ReleaseEntry,
) -> str:
    """Render the `## What's new` section for `intro.mdoc`."""
    lines: list[str] = [
        "## What's new",
        "",
        "Highlights from the latest releases. See the [Releases](/docs/releases/) page for full changelogs across SEGUI, SEGUL, and PySEGUL.",
        "",
        f"### SEGUI {segui_latest.version}",
        "",
    ]
    lines.extend(_highlight_bullets(segui_latest))
    lines.extend(
        [
            "",
            "See the [Releases](/docs/releases/) page for all SEGUI changes.",
            "",
            f"### SEGUL {segul_latest.version}",
            "",
        ]
    )
    lines.extend(_highlight_bullets(segul_latest))
    lines.append("")
    if segul_latest.section("Breaking Changes"):
        lines.extend(
            [
                '{% aside type="caution" %}',
                "This release includes breaking changes. See the [Releases](/docs/releases/) page for all SEGUL changes.",
                "{% /aside %}",
            ]
        )
    else:
        lines.append("See the [Releases](/docs/releases/) page for all SEGUL changes.")

    lines.extend(["", f"### PySEGUL {pysegul_latest.version}", ""])
    lines.extend(_highlight_bullets(pysegul_latest))
    lines.append("")
    py_breaking = pysegul_latest.section("Breaking Changes")
    if py_breaking and py_breaking.items:
        lines.append('{% aside type="caution" %}')
        lines.append(f"Breaking changes in PySEGUL {pysegul_latest.version}:")
        lines.append("")
        lines.extend(py_breaking.items)
        lines.append("")
        lines.append("See the [Releases](/docs/releases/) page for all PySEGUL changes.")
        lines.append("{% /aside %}")
    else:
        lines.append("See the [Releases](/docs/releases/) page for all PySEGUL changes.")

    return "\n".join(lines)


def update_intro_whats_new(
    intro_content: str,
    segui_latest: ReleaseEntry,
    segul_latest: ReleaseEntry,
    pysegul_latest: ReleaseEntry,
) -> str:
    """Replace the `## What's new` section in `intro.mdoc`."""
    whats_new = render_whats_new(segui_latest, segul_latest, pysegul_latest)
    pattern = re.compile(
        r"^## What's new\r?\n.*?(?=^## )",
        flags=re.MULTILINE | re.DOTALL,
    )
    match = pattern.search(intro_content)
    if not match:
        raise ValueError("Could not find '## What's new' section in intro.mdoc.")
    return (
        intro_content[: match.start()]
        + whats_new
        + "\n\n"
        + intro_content[match.end() :]
    )


def sync_changelogs(
    segui_path: Path | None = None,
    segul_path: Path | None = None,
    pysegul_path: Path | None = None,
    releases_out: Path = DEFAULT_RELEASES_OUT,
    intro_path: Path = DEFAULT_INTRO_PATH,
    repo_root: Path = REPO_ROOT,
) -> tuple[Path, Path]:
    """Parse all three changelogs, write `releases.mdoc`, and sync `intro.mdoc`."""
    segui_changelog = resolve_changelog_path(
        segui_path,
        (repo_root / "CHANGELOG.md",),
        "SEGUI",
    )
    segul_changelog = resolve_changelog_path(
        segul_path,
        (
            repo_root.parent / "segul" / "CHANGELOG.md",
            repo_root.parents[1] / "Rust" / "segul" / "CHANGELOG.md",
        ),
        "SEGUL",
    )
    pysegul_changelog = resolve_changelog_path(
        pysegul_path,
        (
            repo_root.parent / "pysegul" / "CHANGELOG.md",
            repo_root.parents[1] / "Python" / "pysegul" / "CHANGELOG.md",
        ),
        "PySEGUL",
    )

    segui_releases = parse_changelog(segui_changelog.read_text(encoding="utf-8"))
    segul_releases = parse_changelog(segul_changelog.read_text(encoding="utf-8"))
    pysegul_releases = parse_changelog(
        pysegul_changelog.read_text(encoding="utf-8")
    )

    if not segui_releases or not segul_releases or not pysegul_releases:
        raise ValueError("All changelogs must contain at least one release.")

    releases_content = render_releases_page(
        segui_releases, segul_releases, pysegul_releases
    )
    releases_out.parent.mkdir(parents=True, exist_ok=True)
    releases_out.write_text(releases_content, encoding="utf-8", newline="\n")

    intro_content = intro_path.read_text(encoding="utf-8")
    updated_intro = update_intro_whats_new(
        intro_content,
        segui_releases[0],
        segul_releases[0],
        pysegul_releases[0],
    )
    intro_path.write_text(updated_intro, encoding="utf-8", newline="\n")
    return releases_out, intro_path


def build_parser() -> argparse.ArgumentParser:
    """Build CLI argument parser."""
    parser = argparse.ArgumentParser(
        description="Sync SEGUI, SEGUL, and PySEGUL changelogs into website docs."
    )
    parser.add_argument("--segui", type=Path, default=None, help="Path to SEGUI repo or CHANGELOG.md")
    parser.add_argument("--segul", type=Path, default=None, help="Path to SEGUL repo or CHANGELOG.md")
    parser.add_argument("--pysegul", type=Path, default=None, help="Path to PySEGUL repo or CHANGELOG.md")
    parser.add_argument("--releases-out", type=Path, default=DEFAULT_RELEASES_OUT)
    parser.add_argument("--intro-path", type=Path, default=DEFAULT_INTRO_PATH)
    return parser


def main(argv: list[str] | None = None) -> int:
    """Entry point for changelog synchronization."""
    args = build_parser().parse_args(argv)
    releases_out, intro_path = sync_changelogs(
        segui_path=args.segui,
        segul_path=args.segul,
        pysegul_path=args.pysegul,
        releases_out=args.releases_out,
        intro_path=args.intro_path,
    )
    print(f"Synced {releases_out} and {intro_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
