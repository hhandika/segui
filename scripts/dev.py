#!/usr/bin/env python3
"""Developer CLI for SEGUI setup, bridge codegen, checks, docs, and assets.

All commands run relative to the repository root using standard-library
Python so the workflow is identical across macOS, Linux, and Windows.
"""

from __future__ import annotations

import argparse
from collections.abc import Sequence
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys

REPO_ROOT: Path = Path(__file__).resolve().parent.parent
RUST_DIR_NAME: str = "rust"
WEBSITE_DIR_NAME: str = "website"
PUBSPEC_FILE_NAME: str = "pubspec.yaml"
FRB_PACKAGE_NAME: str = "flutter_rust_bridge_codegen"
DART_RUST_DIR_PARTS: tuple[str, ...] = ("lib", "src", "rust")
DART_FORMAT_TARGETS: tuple[str, ...] = (
    "lib",
    "test",
    "integration_test",
    "test_driver",
)
GENERATED_FRB_PATHS: tuple[tuple[str, ...], ...] = (
    ("lib", "src", "rust", "frb_generated.dart"),
    ("lib", "src", "rust", "frb_generated.io.dart"),
    ("rust", "src", "frb_generated.rs"),
    ("rust", "src", "frb_generated.io.rs"),
)
FRB_DEP_PATTERN: re.Pattern[str] = re.compile(
    r"^\s*flutter_rust_bridge\s*:\s*['\"]?\^?([0-9]+\.[0-9]+\.[0-9]+[^'\"\s#]*)['\"]?"
)
SEMVER_PATTERN: re.Pattern[str] = re.compile(
    r"([0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?)"
)


class ScriptError(RuntimeError):
    """Error raised when a developer task cannot complete."""

    def __init__(self, message: str, exit_code: int = 1) -> None:
        super().__init__(message)
        self.exit_code = exit_code


class PubspecConfig:
    """Reads pinned tool versions from the repository pubspec.yaml."""

    def __init__(self, repo_root: Path = REPO_ROOT) -> None:
        self.repo_root = repo_root

    def frb_version(self) -> str:
        """Return the pinned flutter_rust_bridge version from pubspec."""
        pubspec_path = self.repo_root / PUBSPEC_FILE_NAME
        if not pubspec_path.is_file():
            raise ScriptError(f"Missing {pubspec_path}.")
        content = pubspec_path.read_text(encoding="utf-8")
        for line in content.splitlines():
            match = FRB_DEP_PATTERN.match(line)
            if match:
                return match.group(1)
        raise ScriptError(
            f"Could not find flutter_rust_bridge version in {pubspec_path}."
        )

    def frb_install_spec(self) -> str:
        """Return the cargo install spec matching pubspec.yaml."""
        return f"{FRB_PACKAGE_NAME}@{self.frb_version()}"


class CommandRunner:
    """Runs external commands cross-platform with consistent error handling."""

    def __init__(
        self,
        repo_root: Path = REPO_ROOT,
        dry_run: bool = False,
    ) -> None:
        self.repo_root = repo_root
        self.dry_run = dry_run

    def run(
        self,
        command: Sequence[str],
        cwd: Path | None = None,
    ) -> None:
        """Run a command, printing it first and failing on non-zero exit."""
        target_cwd = cwd or self.repo_root
        print(self._format_command(command, target_cwd))
        if self.dry_run:
            return
        resolved = self._resolve_command(command)
        try:
            subprocess.run(resolved, cwd=target_cwd, check=True)
        except subprocess.CalledProcessError as exc:
            raise ScriptError(
                f"Command failed with exit code {exc.returncode}: "
                f"{self._join_args(command)}",
                exit_code=exc.returncode or 1,
            ) from exc

    def capture(
        self,
        command: Sequence[str],
        cwd: Path | None = None,
    ) -> str:
        """Run a command and return its stripped standard output."""
        target_cwd = cwd or self.repo_root
        if self.dry_run:
            print(self._format_command(command, target_cwd))
            return ""
        resolved = self._resolve_command(command)
        try:
            completed = subprocess.run(
                resolved,
                cwd=target_cwd,
                check=True,
                capture_output=True,
                text=True,
            )
        except subprocess.CalledProcessError as exc:
            raise ScriptError(
                f"Command failed with exit code {exc.returncode}: "
                f"{self._join_args(command)}",
                exit_code=exc.returncode or 1,
            ) from exc
        return completed.stdout.strip()

    def _resolve_command(self, command: Sequence[str]) -> list[str]:
        if not command:
            raise ScriptError("Cannot run an empty command.")
        executable = command[0]
        resolved_exe = self._resolve_executable(executable)
        return [resolved_exe, *command[1:]]

    def _resolve_executable(self, executable: str) -> str:
        candidate = Path(executable)
        if candidate.is_absolute() or candidate.parent != Path("."):
            if candidate.exists():
                return str(candidate)
            raise ScriptError(f"Executable not found: {executable}")
        found = shutil.which(executable)
        if found is None:
            raise ScriptError(
                f"Required tool '{executable}' was not found on PATH."
            )
        return found

    def _format_command(self, command: Sequence[str], cwd: Path) -> str:
        prefix = "[dry-run] " if self.dry_run else ""
        location = self._relative_cwd(cwd)
        joined = self._join_args(command)
        if location:
            return f"{prefix}({location}) $ {joined}"
        return f"{prefix}$ {joined}"

    def _relative_cwd(self, cwd: Path) -> str:
        try:
            relative = cwd.resolve().relative_to(self.repo_root.resolve())
        except ValueError:
            return str(cwd)
        return "" if relative == Path(".") else relative.as_posix()

    def _join_args(self, command: Sequence[str]) -> str:
        return shlex.join(command)


class SetupManager:
    """Installs pinned Rust, FRB, Flutter, and optional website tools."""

    def __init__(
        self,
        runner: CommandRunner,
        pubspec: PubspecConfig,
        repo_root: Path = REPO_ROOT,
    ) -> None:
        self.runner = runner
        self.pubspec = pubspec
        self.repo_root = repo_root

    def run(
        self,
        include_website: bool = False,
        force_frb: bool = False,
    ) -> None:
        """Install toolchains and workspace dependencies."""
        rust_dir = self.repo_root / RUST_DIR_NAME
        self.runner.run(["rustup", "toolchain", "install"], cwd=rust_dir)
        install_cmd = ["cargo", "install", "--locked"]
        if force_frb:
            install_cmd.append("--force")
        install_cmd.append(self.pubspec.frb_install_spec())
        self.runner.run(install_cmd)
        self.runner.run(["flutter", "pub", "get"])
        if include_website:
            website_dir = self.repo_root / WEBSITE_DIR_NAME
            self.runner.run(["bun", "install"], cwd=website_dir)


class FrbManager:
    """Manages Flutter Rust Bridge generation and Rust crate checks."""

    def __init__(
        self,
        runner: CommandRunner,
        pubspec: PubspecConfig,
        repo_root: Path = REPO_ROOT,
    ) -> None:
        self.runner = runner
        self.pubspec = pubspec
        self.repo_root = repo_root

    def generate(
        self,
        clean: bool = False,
        skip_version_check: bool = False,
    ) -> None:
        """Regenerate FRB bindings, Freezed models, fixes, and format."""
        if not skip_version_check and not self.runner.dry_run:
            self._verify_codegen_version()
        if clean:
            self.clean_generated()
        self.runner.run([FRB_PACKAGE_NAME, "generate"])
        self.runner.run(
            [
                "dart",
                "run",
                "build_runner",
                "build",
                "--delete-conflicting-outputs",
            ]
        )
        generated_dart = str(Path(*DART_RUST_DIR_PARTS))
        self.runner.run(
            [
                "dart",
                "fix",
                "--apply",
                "--code=prefer_const_constructors",
                "--code=prefer_is_empty",
                generated_dart,
            ]
        )
        self.runner.run(["dart", "format", generated_dart])

    def install(self, force: bool = False) -> None:
        """Install the FRB codegen version pinned in pubspec.yaml."""
        command = ["cargo", "install", "--locked"]
        if force:
            command.append("--force")
        command.append(self.pubspec.frb_install_spec())
        self.runner.run(command)

    def check(self, run_tests: bool = False) -> None:
        """Run cargo check, clippy, and optional tests in rust/."""
        rust_dir = self.repo_root / RUST_DIR_NAME
        self.runner.run(["cargo", "check"], cwd=rust_dir)
        self.runner.run(["cargo", "clippy", "--all-targets"], cwd=rust_dir)
        if run_tests:
            self.runner.run(["cargo", "test"], cwd=rust_dir)

    def update(self) -> None:
        """Update Cargo.lock dependencies in rust/."""
        rust_dir = self.repo_root / RUST_DIR_NAME
        self.runner.run(["cargo", "update"], cwd=rust_dir)

    def clean_generated(self) -> list[Path]:
        """Remove only generated FRB bridge files, leaving config intact."""
        removed: list[Path] = []
        for parts in GENERATED_FRB_PATHS:
            path = self.repo_root.joinpath(*parts)
            if not path.exists():
                continue
            rel = path.relative_to(self.repo_root).as_posix()
            if self.runner.dry_run:
                print(f"[dry-run] rm {rel}")
            else:
                path.unlink()
                print(f"Removed {rel}")
            removed.append(path)
        return removed

    def _verify_codegen_version(self) -> None:
        expected = self.pubspec.frb_version()
        output = self.runner.capture([FRB_PACKAGE_NAME, "--version"])
        match = SEMVER_PATTERN.search(output)
        installed = match.group(1) if match else output
        if installed != expected:
            raise ScriptError(
                f"Installed {FRB_PACKAGE_NAME} is '{installed}', expected "
                f"'{expected}' from pubspec.yaml. Run: "
                "python3 scripts/dev.py frb install --force"
            )


class CheckManager:
    """Runs repository-wide static analysis, formatting, and test suites."""

    def __init__(
        self,
        runner: CommandRunner,
        repo_root: Path = REPO_ROOT,
    ) -> None:
        self.runner = runner
        self.repo_root = repo_root

    def run(
        self,
        dart_only: bool = False,
        rust_only: bool = False,
        include_docs: bool = False,
        check_format: bool = False,
    ) -> None:
        """Run Dart, Rust, and optional documentation verification checks."""
        if dart_only and rust_only:
            raise ScriptError("Cannot combine --dart-only and --rust-only.")
        if not rust_only:
            if check_format:
                self.runner.run(
                    [
                        "dart",
                        "format",
                        "--output=none",
                        "--set-exit-if-changed",
                        *DART_FORMAT_TARGETS,
                    ]
                )
            self.runner.run(["flutter", "analyze"])
            self.runner.run(["flutter", "test"])
        if not dart_only:
            rust_dir = self.repo_root / RUST_DIR_NAME
            self.runner.run(["cargo", "check"], cwd=rust_dir)
            self.runner.run(
                ["cargo", "clippy", "--all-targets"],
                cwd=rust_dir,
            )
            self.runner.run(["cargo", "test"], cwd=rust_dir)
        if include_docs:
            website_dir = self.repo_root / WEBSITE_DIR_NAME
            self.runner.run(["bun", "run", "check"], cwd=website_dir)


class FlutterManager:
    """Runs common Flutter and Dart maintenance tasks."""

    def __init__(
        self,
        runner: CommandRunner,
        repo_root: Path = REPO_ROOT,
    ) -> None:
        self.runner = runner
        self.repo_root = repo_root

    def codegen(self) -> None:
        """Regenerate Freezed models via build_runner."""
        self.runner.run(
            [
                "dart",
                "run",
                "build_runner",
                "build",
                "--delete-conflicting-outputs",
            ]
        )

    def format_code(self, check_only: bool = False) -> None:
        """Format or verify formatting for Dart source directories."""
        command = ["dart", "format"]
        if check_only:
            command.extend(["--output=none", "--set-exit-if-changed"])
        command.extend(DART_FORMAT_TARGETS)
        self.runner.run(command)

    def fix(self) -> None:
        """Apply automated Dart lint fixes."""
        self.runner.run(["dart", "fix", "--apply"])

    def clean(self) -> None:
        """Clean Flutter build outputs."""
        self.runner.run(["flutter", "clean"])

    def upgrade(self) -> None:
        """Upgrade pub dependencies."""
        self.runner.run(["flutter", "pub", "upgrade"])


class DocsManager:
    """Runs documentation website commands in website/ via Bun."""

    def __init__(
        self,
        runner: CommandRunner,
        repo_root: Path = REPO_ROOT,
    ) -> None:
        self.runner = runner
        self.repo_root = repo_root

    def install(self) -> None:
        """Install website dependencies."""
        self.runner.run(["bun", "install"], cwd=self._website_dir())

    def dev(self) -> None:
        """Start the Astro development server."""
        self.runner.run(["bun", "run", "dev"], cwd=self._website_dir())

    def check(self) -> None:
        """Run Astro type and content checks."""
        self.runner.run(["bun", "run", "check"], cwd=self._website_dir())

    def build(self) -> None:
        """Build the documentation website."""
        self.runner.run(["bun", "run", "build"], cwd=self._website_dir())

    def upgrade(self) -> None:
        """Update website dependencies."""
        self.runner.run(["bun", "update"], cwd=self._website_dir())

    def benchmark(self, segul_bench_path: Path) -> None:
        """Export benchmark CSV rows from a segul-bench checkout."""
        script = (
            self.repo_root / "scripts" / "docs" / "export_benchmark.py"
        )
        self.runner.run(
            [sys.executable, str(script), str(segul_bench_path)]
        )

    def releases(
        self,
        segul_path: Path | None = None,
        pysegul_path: Path | None = None,
    ) -> None:
        """Sync SEGUI, SEGUL, and PySEGUL changelogs into docs."""
        script = (
            self.repo_root / "scripts" / "docs" / "sync_changelogs.py"
        )
        cmd = [sys.executable, str(script)]
        if segul_path is not None:
            cmd.extend(["--segul", str(segul_path)])
        if pysegul_path is not None:
            cmd.extend(["--pysegul", str(pysegul_path)])
        self.runner.run(cmd)

    def _website_dir(self) -> Path:
        return self.repo_root / WEBSITE_DIR_NAME


class AssetsManager:
    """Regenerates launcher icons and SVG illustrations."""

    def __init__(
        self,
        runner: CommandRunner,
        docs: DocsManager,
        repo_root: Path = REPO_ROOT,
    ) -> None:
        self.runner = runner
        self.docs = docs
        self.repo_root = repo_root

    def launcher(self) -> None:
        """Regenerate platform launcher icons from pubspec.yaml config."""
        self.runner.run(["dart", "run", "flutter_launcher_icons"])

    def scenes(self) -> None:
        """Regenerate tool-page gull SVG scenes."""
        script = (
            self.repo_root / "scripts" / "illustrations" / "tool_scenes.py"
        )
        self.runner.run([sys.executable, str(script)])

    def diagrams(self, build_docs: bool = False) -> None:
        """Export feature diagrams from the built website into assets."""
        if build_docs:
            self.docs.build()
        script = (
            self.repo_root
            / "scripts"
            / "illustrations"
            / "export_feature_diagrams.py"
        )
        self.runner.run([sys.executable, str(script)])


class SeguiCli:
    """Command-line interface for SEGUI developer workflows."""

    def __init__(self, repo_root: Path = REPO_ROOT) -> None:
        self.repo_root = repo_root

    def run(self, argv: Sequence[str] | None = None) -> int:
        """Parse CLI arguments, execute the selected action, return code."""
        parser = self.build_parser()
        args = parser.parse_args(argv)
        try:
            self._dispatch(args)
        except ScriptError as exc:
            print(f"Error: {exc}", file=sys.stderr)
            return exc.exit_code
        return 0

    def build_parser(self) -> argparse.ArgumentParser:
        """Build the argument parser with all subcommands."""
        common = self._build_common_parser()
        parser = argparse.ArgumentParser(
            prog="scripts/dev.py",
            description="Developer CLI for SEGUI setup, FRB, checks, docs, and assets.",
        )
        parser.add_argument(
            "--dry-run",
            action="store_true",
            default=False,
            help="Print commands without executing them.",
        )
        subparsers = parser.add_subparsers(
            dest="group",
            required=True,
            metavar="<command>",
        )
        self._add_setup_parser(subparsers, common)
        self._add_frb_parser(subparsers, common)
        self._add_check_parser(subparsers, common)
        self._add_flutter_parser(subparsers, common)
        self._add_docs_parser(subparsers, common)
        self._add_assets_parser(subparsers, common)
        return parser

    def _build_common_parser(self) -> argparse.ArgumentParser:
        common = argparse.ArgumentParser(add_help=False)
        common.add_argument(
            "--dry-run",
            action="store_true",
            default=argparse.SUPPRESS,
            help="Print commands without executing them.",
        )
        return common

    def _add_setup_parser(
        self,
        subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
        common: argparse.ArgumentParser,
    ) -> None:
        parser = subparsers.add_parser(
            "setup",
            parents=[common],
            help="Install Rust toolchain, pinned FRB codegen, and Dart deps.",
        )
        parser.add_argument(
            "--website",
            action="store_true",
            help="Also install documentation website dependencies with Bun.",
        )
        parser.add_argument(
            "--force-frb",
            action="store_true",
            help="Force reinstall flutter_rust_bridge_codegen.",
        )

    def _add_frb_parser(
        self,
        subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
        common: argparse.ArgumentParser,
    ) -> None:
        parser = subparsers.add_parser(
            "frb",
            help="Flutter Rust Bridge and Rust crate tasks.",
        )
        actions = parser.add_subparsers(
            dest="action",
            required=True,
            metavar="<action>",
        )
        gen = actions.add_parser(
            "generate",
            parents=[common],
            help="Regenerate FRB bindings, Freezed models, and formatting.",
        )
        gen.add_argument(
            "--clean",
            action="store_true",
            help="Remove generated FRB files before regenerating.",
        )
        gen.add_argument(
            "--skip-version-check",
            action="store_true",
            help="Skip checking flutter_rust_bridge_codegen version.",
        )
        install = actions.add_parser(
            "install",
            parents=[common],
            help="Install flutter_rust_bridge_codegen matching pubspec.yaml.",
        )
        install.add_argument(
            "--force",
            action="store_true",
            help="Pass --force to cargo install.",
        )
        check = actions.add_parser(
            "check",
            parents=[common],
            help="Run cargo check and cargo clippy in rust/.",
        )
        check.add_argument(
            "--test",
            action="store_true",
            help="Also run cargo test in rust/.",
        )
        actions.add_parser(
            "update",
            parents=[common],
            help="Run cargo update in rust/.",
        )

    def _add_check_parser(
        self,
        subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
        common: argparse.ArgumentParser,
    ) -> None:
        parser = subparsers.add_parser(
            "check",
            parents=[common],
            help="Run Flutter and Rust analysis and test checks.",
        )
        scope = parser.add_mutually_exclusive_group()
        scope.add_argument(
            "--dart-only",
            action="store_true",
            help="Run only Flutter/Dart checks.",
        )
        scope.add_argument(
            "--rust-only",
            action="store_true",
            help="Run only Rust crate checks.",
        )
        parser.add_argument(
            "--docs",
            action="store_true",
            help="Also run Astro checks in website/.",
        )
        parser.add_argument(
            "--format",
            action="store_true",
            help="Verify Dart formatting with dart format.",
        )

    def _add_flutter_parser(
        self,
        subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
        common: argparse.ArgumentParser,
    ) -> None:
        parser = subparsers.add_parser(
            "flutter",
            help="Flutter and Dart maintenance commands.",
        )
        actions = parser.add_subparsers(
            dest="action",
            required=True,
            metavar="<action>",
        )
        actions.add_parser(
            "codegen",
            parents=[common],
            help="Run build_runner for Freezed models.",
        )
        fmt = actions.add_parser(
            "format",
            parents=[common],
            help="Format Dart sources.",
        )
        fmt.add_argument(
            "--check",
            action="store_true",
            help="Fail if any Dart files need formatting.",
        )
        actions.add_parser(
            "fix",
            parents=[common],
            help="Run dart fix --apply.",
        )
        actions.add_parser(
            "clean",
            parents=[common],
            help="Run flutter clean.",
        )
        actions.add_parser(
            "upgrade",
            parents=[common],
            help="Run flutter pub upgrade.",
        )

    def _add_docs_parser(
        self,
        subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
        common: argparse.ArgumentParser,
    ) -> None:
        parser = subparsers.add_parser(
            "docs",
            help="Documentation website tasks in website/.",
        )
        actions = parser.add_subparsers(
            dest="action",
            required=True,
            metavar="<action>",
        )
        actions.add_parser(
            "install",
            parents=[common],
            help="Install website dependencies with Bun.",
        )
        actions.add_parser(
            "dev",
            parents=[common],
            help="Run the Astro dev server.",
        )
        actions.add_parser(
            "check",
            parents=[common],
            help="Run Astro checks.",
        )
        actions.add_parser(
            "build",
            parents=[common],
            help="Build the documentation website.",
        )
        actions.add_parser(
            "upgrade",
            parents=[common],
            help="Upgrade website dependencies with Bun.",
        )
        bench = actions.add_parser(
            "benchmark",
            parents=[common],
            help="Export benchmark CSV data from a segul-bench checkout.",
        )
        bench.add_argument(
            "segul_bench_path",
            type=Path,
            help="Path to a local segul-bench checkout.",
        )
        releases = actions.add_parser(
            "releases",
            parents=[common],
            help="Sync SEGUI, SEGUL, and PySEGUL changelogs into docs.",
        )
        releases.add_argument(
            "--segul",
            type=Path,
            default=None,
            help="Optional path to SEGUL repo or CHANGELOG.md.",
        )
        releases.add_argument(
            "--pysegul",
            type=Path,
            default=None,
            help="Optional path to PySEGUL repo or CHANGELOG.md.",
        )

    def _add_assets_parser(
        self,
        subparsers: argparse._SubParsersAction[argparse.ArgumentParser],
        common: argparse.ArgumentParser,
    ) -> None:
        parser = subparsers.add_parser(
            "assets",
            help="Launcher icons and SVG illustration generators.",
        )
        actions = parser.add_subparsers(
            dest="action",
            required=True,
            metavar="<action>",
        )
        actions.add_parser(
            "launcher",
            parents=[common],
            help="Regenerate launcher icons with flutter_launcher_icons.",
        )
        actions.add_parser(
            "scenes",
            parents=[common],
            help="Regenerate tool-page gull SVG scenes.",
        )
        diagrams = actions.add_parser(
            "diagrams",
            parents=[common],
            help="Export website feature diagrams as standalone SVGs.",
        )
        diagrams.add_argument(
            "--build-docs",
            action="store_true",
            help="Build website/ before exporting feature diagrams.",
        )

    def _dispatch(self, args: argparse.Namespace) -> None:
        runner = CommandRunner(
            repo_root=self.repo_root,
            dry_run=bool(getattr(args, "dry_run", False)),
        )
        pubspec = PubspecConfig(repo_root=self.repo_root)
        docs = DocsManager(runner=runner, repo_root=self.repo_root)

        if args.group == "setup":
            SetupManager(runner, pubspec, self.repo_root).run(
                include_website=args.website,
                force_frb=args.force_frb,
            )
        elif args.group == "frb":
            self._dispatch_frb(args, FrbManager(runner, pubspec, self.repo_root))
        elif args.group == "check":
            CheckManager(runner, self.repo_root).run(
                dart_only=args.dart_only,
                rust_only=args.rust_only,
                include_docs=args.docs,
                check_format=args.format,
            )
        elif args.group == "flutter":
            self._dispatch_flutter(args, FlutterManager(runner, self.repo_root))
        elif args.group == "docs":
            self._dispatch_docs(args, docs)
        elif args.group == "assets":
            self._dispatch_assets(
                args,
                AssetsManager(runner, docs, self.repo_root),
            )
        else:
            raise ScriptError(f"Unknown command group: {args.group}")

    def _dispatch_frb(
        self,
        args: argparse.Namespace,
        manager: FrbManager,
    ) -> None:
        if args.action == "generate":
            manager.generate(
                clean=args.clean,
                skip_version_check=args.skip_version_check,
            )
        elif args.action == "install":
            manager.install(force=args.force)
        elif args.action == "check":
            manager.check(run_tests=args.test)
        elif args.action == "update":
            manager.update()
        else:
            raise ScriptError(f"Unknown frb action: {args.action}")

    def _dispatch_flutter(
        self,
        args: argparse.Namespace,
        manager: FlutterManager,
    ) -> None:
        if args.action == "codegen":
            manager.codegen()
        elif args.action == "format":
            manager.format_code(check_only=args.check)
        elif args.action == "fix":
            manager.fix()
        elif args.action == "clean":
            manager.clean()
        elif args.action == "upgrade":
            manager.upgrade()
        else:
            raise ScriptError(f"Unknown flutter action: {args.action}")

    def _dispatch_docs(
        self,
        args: argparse.Namespace,
        manager: DocsManager,
    ) -> None:
        if args.action == "install":
            manager.install()
        elif args.action == "dev":
            manager.dev()
        elif args.action == "check":
            manager.check()
        elif args.action == "build":
            manager.build()
        elif args.action == "upgrade":
            manager.upgrade()
        elif args.action == "benchmark":
            manager.benchmark(args.segul_bench_path)
        elif args.action == "releases":
            manager.releases(
                segul_path=args.segul,
                pysegul_path=args.pysegul,
            )
        else:
            raise ScriptError(f"Unknown docs action: {args.action}")

    def _dispatch_assets(
        self,
        args: argparse.Namespace,
        manager: AssetsManager,
    ) -> None:
        if args.action == "launcher":
            manager.launcher()
        elif args.action == "scenes":
            manager.scenes()
        elif args.action == "diagrams":
            manager.diagrams(build_docs=args.build_docs)
        else:
            raise ScriptError(f"Unknown assets action: {args.action}")


def main() -> None:
    """Entry point for the SEGUI developer CLI."""
    raise SystemExit(SeguiCli().run())


if __name__ == "__main__":
    main()
