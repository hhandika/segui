"""Capture the SEGUL terminal viewers for the CLI guide.

Runs `segul view` in a pseudo-terminal, reads the screen it draws, and saves
it as a page that looks like a terminal window. A Chromium browser turns the
page into a PNG:

    python3 scripts/docs/terminal_shots.py --segul <path> --dir <folder> \\
        --keys "ctrl+b" --out view-align-chunks.png \\
        -- view align -i Concat/Concat.fas

`--example-maf <file>` writes a made-up MAF file to capture instead, as whole
genome alignments are too large to keep. Encode the PNG as WebP, 1800 px wide,
before adding it to the website. Linux and macOS only.
"""

from __future__ import annotations

import argparse
import codecs
import html
import os
from pathlib import Path
import random
import re
import select
import shlex
import shutil
import subprocess
import sys
import tempfile
import time

COLUMNS: int = 120
ROWS: int = 34
# Size in CSS pixels of a character, and of the window around them.
CELL_WIDTH: float = 7.325
CELL_HEIGHT: float = 14.25
PADDING: float = 10.5
TITLE_HEIGHT: float = 25
WIDTH: int = 900

FOREGROUND: str = "#d8dade"
BACKGROUND: str = "#17181c"
BROWSERS: tuple[str, ...] = ("google-chrome", "chromium", "chromium-browser")

BASE_COLORS: tuple[str, ...] = (
    "#2b2d33", "#e06c75", "#98c379", "#e5c07b",
    "#61afef", "#c678dd", "#56b6c2", "#d8dade",
    "#6b7079", "#ff7b86", "#b5e890", "#ffd68a",
    "#7cc4ff", "#dd90f2", "#6fd3df", "#ffffff",
)  # fmt: skip

KEYS: dict[str, str] = {
    "enter": "\r",
    "esc": "\x1b",
    "tab": "\t",
    "space": " ",
    "up": "\x1b[A",
    "down": "\x1b[B",
    "right": "\x1b[C",
    "left": "\x1b[D",
    "f2": "\x1bOQ",
    "f4": "\x1bOS",
    "f5": "\x1b[15~",
}

ESCAPE: re.Pattern[str] = re.compile(
    r"\x1b\[(?P<args>[<=>?0-9;:]*)(?P<final>[@-~])"
    r"|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)"
    r"|\x1b[()][0-9A-Z]|\x1b[=>78]"
)

Cell = tuple[str, str, str, bool, bool]


def indexed_color(index: int) -> str:
    """Color `index` of the 256-color palette."""
    if index < 16:
        return BASE_COLORS[index]
    if index >= 232:
        level = 8 + (index - 232) * 10
        return f"#{level:02x}{level:02x}{level:02x}"
    index -= 16
    steps = [0, 95, 135, 175, 215, 255]
    r, g, b = steps[index // 36], steps[index // 6 % 6], steps[index % 6]
    return f"#{r:02x}{g:02x}{b:02x}"


class Screen:
    """The characters and styles a program has drawn."""

    def __init__(self, columns: int = COLUMNS, rows: int = ROWS) -> None:
        self.columns = columns
        self.rows = rows
        self.x = 0
        self.y = 0
        self._reset_style()
        self.cells: list[list[Cell]] = []
        self._clear()

    def _clear(self) -> None:
        blank: Cell = (" ", FOREGROUND, BACKGROUND, False, False)
        self.cells = [[blank] * self.columns for _ in range(self.rows)]

    def _reset_style(self) -> None:
        self.fg = FOREGROUND
        self.bg = BACKGROUND
        self.bold = self.italic = self.dim = self.reverse = False

    def feed(self, text: str) -> str:
        """Draw `text`. Returns an unfinished escape sequence at its end."""
        i = 0
        while i < len(text):
            char = text[i]
            if char == "\x1b":
                match = ESCAPE.match(text, i)
                if match is None:
                    if len(text) - i < 64:
                        return text[i:]
                    i += 1
                    continue
                if match["final"]:
                    self._control(match["args"], match["final"])
                i = match.end()
                continue
            if char == "\r":
                self.x = 0
            elif char == "\n":
                self.y = min(self.y + 1, self.rows - 1)
            elif char == "\b":
                self.x = max(self.x - 1, 0)
            elif char >= " ":
                self._put(char)
            i += 1
        return ""

    def _put(self, char: str) -> None:
        if self.x < self.columns and self.y < self.rows:
            fg, bg = (self.bg, self.fg) if self.reverse else (self.fg, self.bg)
            if self.dim:
                fg = mix(fg, bg)
            self.cells[self.y][self.x] = (char, fg, bg, self.bold, self.italic)
        self.x += 1

    def _control(self, args: str, final: str) -> None:
        if args[:1] in ("?", ">", "<", "="):
            return
        numbers = [int(n) if n else 0 for n in re.split("[;:]", args)]
        first = max(numbers[0], 1)
        if final in "Hf":
            self.y = first - 1
            self.x = max(numbers[1] if len(numbers) > 1 else 1, 1) - 1
        elif final == "A":
            self.y = max(self.y - first, 0)
        elif final == "B":
            self.y = min(self.y + first, self.rows - 1)
        elif final == "C":
            self.x += first
        elif final == "D":
            self.x = max(self.x - first, 0)
        elif final == "G":
            self.x = first - 1
        elif final == "J" and numbers[0] == 2:
            self._clear()
        elif final == "K" and self.y < self.rows:
            blank: Cell = (" ", self.fg, self.bg, False, False)
            row = self.cells[self.y]
            row[self.x :] = [blank] * (self.columns - self.x)
        elif final == "m":
            self._style(numbers)

    def _style(self, numbers: list[int]) -> None:
        i = 0
        while i < len(numbers):
            n = numbers[i]
            if n == 0:
                self._reset_style()
            elif n in (1, 2, 3, 7):
                name = {1: "bold", 2: "dim", 3: "italic", 7: "reverse"}[n]
                setattr(self, name, True)
            elif n == 22:
                self.bold = self.dim = False
            elif n == 23:
                self.italic = False
            elif n == 27:
                self.reverse = False
            elif n in (38, 48):
                rest = numbers[i + 1 :]
                if rest[:1] == [2] and len(rest) >= 4:
                    color = "#{:02x}{:02x}{:02x}".format(*rest[1:4])
                    i += 4
                elif rest[:1] == [5] and len(rest) >= 2:
                    color = indexed_color(rest[1])
                    i += 2
                else:
                    return
                if n == 38:
                    self.fg = color
                else:
                    self.bg = color
            elif n == 39:
                self.fg = FOREGROUND
            elif n == 49:
                self.bg = BACKGROUND
            elif 30 <= n <= 37:
                self.fg = BASE_COLORS[n - 30]
            elif 40 <= n <= 47:
                self.bg = BASE_COLORS[n - 40]
            elif 90 <= n <= 97:
                self.fg = BASE_COLORS[n - 82]
            elif 100 <= n <= 107:
                self.bg = BASE_COLORS[n - 92]
            i += 1

    def text(self) -> str:
        """The characters on screen, one line per row."""
        return "\n".join("".join(c[0] for c in row).rstrip() for row in self.cells)


def mix(color: str, other: str) -> str:
    """The color halfway between `color` and `other`."""
    pairs = zip(
        bytes.fromhex(color[1:]), bytes.fromhex(other[1:]), strict=True
    )
    return "#" + "".join(f"{(a + b) // 2:02x}" for a, b in pairs)


def key_codes(keys: str) -> list[str]:
    """Codes a terminal sends for `keys`, such as `ctrl+k d right`."""
    codes = []
    for key in keys.split():
        if key.startswith("ctrl+") and len(key) == 6:
            codes.append(chr(ord(key[5].upper()) - 64))
        else:
            codes.append(KEYS.get(key, key))
    return codes


def run(command: list[str], folder: Path, keys: str, wait: float) -> Screen:
    """The screen of `command` after it opens and takes `keys`."""
    # Only on Unix, so the rest of this file imports anywhere.
    import fcntl
    import pty
    import struct
    import termios

    pid, terminal = pty.fork()
    if pid == 0:
        os.chdir(folder)
        env = {**os.environ, "TERM": "xterm-256color", "COLORTERM": "truecolor"}
        env.pop("NO_COLOR", None)
        os.execvpe(command[0], command, env)
    size = struct.pack("HHHH", ROWS, COLUMNS, 0, 0)
    fcntl.ioctl(terminal, termios.TIOCSWINSZ, size)
    screen = Screen()
    decoder = codecs.getincrementaldecoder("utf-8")("replace")
    pending = ""

    def read(seconds: float) -> None:
        nonlocal pending
        end = time.monotonic() + seconds
        while (left := end - time.monotonic()) > 0:
            if not select.select([terminal], [], [], left)[0]:
                return
            try:
                data = os.read(terminal, 65536)
            except OSError:
                return
            pending = screen.feed(pending + decoder.decode(data))

    try:
        read(wait)
        for code in key_codes(keys):
            os.write(terminal, code.encode())
            read(0.4)
    finally:
        # Ends only the viewer started above.
        os.close(terminal)
        os.kill(pid, 9)
        os.waitpid(pid, 0)
    return screen


def to_page(screen: Screen, title: str) -> str:
    """A page that shows `screen` in a terminal window."""
    shapes: list[str] = []
    for y, row in enumerate(screen.cells):
        top = PADDING + y * CELL_HEIGHT
        x = 0
        while x < len(row):
            _, _, bg, _, _ = row[x]
            end = x
            while end < len(row) and row[end][2] == bg:
                end += 1
            if bg != BACKGROUND:
                shapes.append(
                    f'<rect x="{PADDING + x * CELL_WIDTH:.2f}" y="{top:.2f}" '
                    f'width="{(end - x) * CELL_WIDTH:.2f}" '
                    f'height="{CELL_HEIGHT}" fill="{bg}"/>'
                )
            x = end
        for x, (char, fg, _, bold, italic) in enumerate(row):
            left = PADDING + x * CELL_WIDTH
            if char == " ":
                continue
            if block := block_shape(char, left, top, fg):
                shapes.append(block)
                continue
            style = ' font-weight="bold"' if bold else ""
            style += ' font-style="italic"' if italic else ""
            shapes.append(
                f'<text x="{left:.2f}" y="{top + 10.9:.2f}" fill="{fg}"{style}>'
                f"{html.escape(char)}</text>"
            )
    height = 2 * PADDING + ROWS * CELL_HEIGHT
    lights = "".join(
        f'<circle cx="{15 + i * 16}" cy="12.5" r="4.8" fill="{color}"/>'
        for i, color in enumerate(("#ff5f56", "#ffbd2e", "#27c93f"))
    )
    total = TITLE_HEIGHT + height
    return f"""<!doctype html><meta charset="utf-8">
<style>body{{margin:0;overflow:hidden}}svg{{display:block}}
rect{{shape-rendering:crispEdges}}#w rect{{shape-rendering:auto}}
text{{font:12.17px "DejaVu Sans Mono",Menlo,monospace;white-space:pre}}
.title{{font:9.5px "Noto Sans","Helvetica Neue",sans-serif}}</style>
<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{total}">
<clipPath id="w"><rect width="{WIDTH}" height="{total}" rx="9"/></clipPath>
<g clip-path="url(#w)">
<rect width="{WIDTH}" height="{total}" fill="{BACKGROUND}"/>
<rect width="{WIDTH}" height="{TITLE_HEIGHT}" fill="#23262d"/></g>
<g>{lights}</g><text class="title" x="{WIDTH / 2}" y="16" fill="#9aa0aa"
text-anchor="middle">{html.escape(title)}</text>
<g transform="translate(0 {TITLE_HEIGHT})">{"".join(shapes)}</g></svg>"""


def block_shape(char: str, left: float, top: float, color: str) -> str | None:
    """Block characters as shapes, which join without the gaps fonts leave."""
    code = ord(char)
    w, h = CELL_WIDTH, CELL_HEIGHT
    if 0x2581 <= code <= 0x2588:
        share = (code - 0x2580) / 8
        box = (left, top + h * (1 - share), w, h * share)
    elif 0x2589 <= code <= 0x258F:
        box = (left, top, w * (0x2590 - code) / 8, h)
    elif char == "▀":
        box = (left, top, w, h / 2)
    elif char == "▐":
        box = (left + w / 2, top, w / 2, h)
    else:
        return None
    x, y, width, height = box
    return (
        f'<rect x="{x:.2f}" y="{y:.2f}" width="{width:.2f}" '
        f'height="{height:.2f}" fill="{color}"/>'
    )


def save_png(page: str, out: Path) -> None:
    """Render `page` at twice its size into `out`."""
    browser = next(filter(None, map(shutil.which, BROWSERS)), None)
    if browser is None:
        sys.exit("No Chromium browser found.")
    height = round(TITLE_HEIGHT + 2 * PADDING + ROWS * CELL_HEIGHT)
    with tempfile.TemporaryDirectory(prefix="segui-terminal-") as folder:
        source = Path(folder) / "page.html"
        source.write_text(page, encoding="utf-8")
        subprocess.run(
            [
                browser,
                "--headless=new",
                f"--user-data-dir={Path(folder) / 'profile'}",
                "--force-device-scale-factor=2",
                "--default-background-color=00000000",
                f"--window-size={WIDTH},{height}",
                f"--screenshot={out.resolve()}",
                source.as_uri(),
            ],
            check=True,
            capture_output=True,
        )


def example_maf(blocks: int = 60, seed: int = 7) -> str:
    """A made-up MAF file: rodents aligned to a mouse chromosome."""
    rng = random.Random(seed)
    species = [
        ("mm39.chr19", 61_420_004, 0.0),
        ("rn7.chr1", 260_522_016, 0.06),
        ("mastomys.chr1", 180_000_000, 0.07),
        ("apodemus.chr1", 190_000_000, 0.09),
        ("peromyscus.chr1", 200_000_000, 0.14),
        ("cricetulus.chr3", 170_000_000, 0.15),
        ("jaculus.chr2", 210_000_000, 0.22),
    ]
    lines = ["##maf version=1 scoring=example", ""]
    start = 3_050_000
    for _ in range(blocks):
        size = rng.randint(90, 420)
        base = "".join(rng.choices("ACGT", (30, 20, 20, 30), k=size))
        kept = [species[0]] + [s for s in species[1:] if rng.random() < 0.8]
        rows = []
        score = 0
        for index, (name, length, change) in enumerate(kept):
            bases = list(base)
            if index:
                for i, original in enumerate(bases):
                    if rng.random() < change:
                        bases[i] = rng.choice("ACGT".replace(original, ""))
                for _ in range(rng.randint(0, 3)):
                    gap = rng.randint(1, 9)
                    at = rng.randrange(size - gap)
                    bases[at : at + gap] = "-" * gap
                score += sum(a == b for a, b in zip(bases, base, strict=True))
            text = "".join(bases)
            count = size - text.count("-")
            strand = "-" if index and rng.random() < 0.2 else "+"
            at = start if index == 0 else rng.randrange(length - count)
            rows.append(f"s {name:<16} {at:>10} {count:>4} {strand} {length:>10} {text}")
        lines += [f"a score={score * 90}.0", *rows, ""]
        start += size + rng.randint(40, 2600)
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--segul", default="segul", help="SEGUL to run")
    parser.add_argument("--dir", type=Path, default=Path("."), help="Folder to run in")
    parser.add_argument("--keys", default="", help="Keys to press, such as 'ctrl+k d'")
    parser.add_argument("--wait", type=float, default=3, help="Seconds to open")
    parser.add_argument("--title", help="Window title; the command by default")
    parser.add_argument("--out", type=Path, help="PNG to write")
    parser.add_argument("--example-maf", type=Path, help="Write an example MAF file")
    parser.add_argument("command", nargs="*", help="Arguments of segul, after --")
    args = parser.parse_args()
    if args.example_maf:
        args.example_maf.write_text(example_maf(), encoding="utf-8")
    if not args.command:
        return
    screen = run([args.segul, *args.command], args.dir, args.keys, args.wait)
    print(screen.text())
    if args.out:
        save_png(to_page(screen, args.title or f"segul {shlex.join(args.command)}"), args.out)


if __name__ == "__main__":
    main()
