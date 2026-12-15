"""Unit tests for scripts/dev.py."""

from __future__ import annotations

from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

SCRIPTS_DIR: Path = Path(__file__).resolve().parent.parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import dev  # noqa: E402


class RecordingRunner(dev.CommandRunner):
    """Test double that records commands without executing them."""

    def __init__(
        self,
        repo_root: Path,
        dry_run: bool = False,
        capture_outputs: dict[tuple[str, ...], str] | None = None,
    ) -> None:
        super().__init__(repo_root=repo_root, dry_run=dry_run)
        self.recorded: list[tuple[list[str], Path]] = []
        self.capture_outputs: dict[tuple[str, ...], str] = capture_outputs or {}

    def run(
        self,
        command: list[str] | tuple[str, ...],
        cwd: Path | None = None,
    ) -> None:
        target_cwd = cwd or self.repo_root
        self.recorded.append((list(command), target_cwd))

    def capture(
        self,
        command: list[str] | tuple[str, ...],
        cwd: Path | None = None,
    ) -> str:
        target_cwd = cwd or self.repo_root
        self.recorded.append((list(command), target_cwd))
        return self.capture_outputs.get(tuple(command), "")


class PubspecConfigTest(unittest.TestCase):
    """Tests for parsing pinned versions from pubspec.yaml."""

    def test_parses_pinned_version(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_pubspec(root, "  flutter_rust_bridge: 2.13.0\n")
            config = dev.PubspecConfig(repo_root=root)
            self.assertEqual(config.frb_version(), "2.13.0")
            self.assertEqual(
                config.frb_install_spec(),
                "flutter_rust_bridge_codegen@2.13.0",
            )

    def test_parses_caret_and_quoted_version(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_pubspec(
                root,
                '  flutter_rust_bridge: "^2.14.1" # pinned\n',
            )
            config = dev.PubspecConfig(repo_root=root)
            self.assertEqual(config.frb_version(), "2.14.1")

    def test_raises_when_dependency_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_pubspec(root, "dependencies:\n  flutter:\n")
            config = dev.PubspecConfig(repo_root=root)
            with self.assertRaises(dev.ScriptError):
                config.frb_version()

    def test_reads_real_repository_pubspec(self) -> None:
        config = dev.PubspecConfig(repo_root=dev.REPO_ROOT)
        version = config.frb_version()
        self.assertRegex(version, r"^\d+\.\d+\.\d+")

    def _write_pubspec(self, root: Path, body: str) -> None:
        (root / "pubspec.yaml").write_text(body, encoding="utf-8")


class CommandRunnerTest(unittest.TestCase):
    """Tests for cross-platform command execution and error handling."""

    def test_dry_run_skips_subprocess(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            runner = dev.CommandRunner(repo_root=Path(tmp), dry_run=True)
            with mock.patch("subprocess.run") as run_mock:
                runner.run(["nonexistent_tool_xyz", "--flag"])
            run_mock.assert_not_called()

    def test_missing_executable_raises_script_error(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            runner = dev.CommandRunner(repo_root=Path(tmp), dry_run=False)
            with mock.patch("shutil.which", return_value=None):
                with self.assertRaises(dev.ScriptError) as ctx:
                    runner.run(["missing_binary"])
            self.assertEqual(ctx.exception.exit_code, 1)
            self.assertIn("missing_binary", str(ctx.exception))

    def test_nonzero_exit_propagates_returncode(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            runner = dev.CommandRunner(repo_root=Path(tmp), dry_run=False)
            err = subprocess.CalledProcessError(returncode=7, cmd=["dart"])
            with (
                mock.patch("shutil.which", return_value="/usr/bin/dart"),
                mock.patch("subprocess.run", side_effect=err),
            ):
                with self.assertRaises(dev.ScriptError) as ctx:
                    runner.run(["dart", "analyze"])
            self.assertEqual(ctx.exception.exit_code, 7)


class FrbManagerTest(unittest.TestCase):
    """Tests for FRB generation, version checks, and safe cleanup."""

    def test_generate_runs_expected_sequence(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_pubspec(root, "  flutter_rust_bridge: 2.13.0\n")
            runner = RecordingRunner(
                repo_root=root,
                capture_outputs={
                    (
                        "flutter_rust_bridge_codegen",
                        "--version",
                    ): "flutter_rust_bridge_codegen 2.13.0",
                },
            )
            manager = dev.FrbManager(
                runner=runner,
                pubspec=dev.PubspecConfig(repo_root=root),
                repo_root=root,
            )
            manager.generate(clean=False, skip_version_check=False)

            expected_dart_dir = str(Path("lib", "src", "rust"))
            self.assertEqual(
                [cmd for cmd, _ in runner.recorded],
                [
                    ["flutter_rust_bridge_codegen", "--version"],
                    ["flutter_rust_bridge_codegen", "generate"],
                    [
                        "dart",
                        "run",
                        "build_runner",
                        "build",
                        "--delete-conflicting-outputs",
                    ],
                    [
                        "dart",
                        "fix",
                        "--apply",
                        "--code=prefer_const_constructors",
                        "--code=prefer_is_empty",
                        expected_dart_dir,
                    ],
                    ["dart", "format", expected_dart_dir],
                ],
            )

    def test_generate_rejects_mismatched_codegen_version(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_pubspec(root, "  flutter_rust_bridge: 2.13.0\n")
            runner = RecordingRunner(
                repo_root=root,
                capture_outputs={
                    (
                        "flutter_rust_bridge_codegen",
                        "--version",
                    ): "flutter_rust_bridge_codegen 2.0.0",
                },
            )
            manager = dev.FrbManager(
                runner=runner,
                pubspec=dev.PubspecConfig(repo_root=root),
                repo_root=root,
            )
            with self.assertRaises(dev.ScriptError) as ctx:
                manager.generate()
            self.assertIn("2.0.0", str(ctx.exception))
            self.assertIn("2.13.0", str(ctx.exception))

    def test_clean_generated_preserves_config_and_integration_tests(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            generated = [
                root.joinpath(*parts) for parts in dev.GENERATED_FRB_PATHS
            ]
            for file_path in generated:
                file_path.parent.mkdir(parents=True, exist_ok=True)
                file_path.write_text("// generated\n", encoding="utf-8")

            frb_yaml = root / "flutter_rust_bridge.yaml"
            frb_yaml.write_text("rust_root: rust/\n", encoding="utf-8")
            integration_test = root / "integration_test" / "simple_test.dart"
            integration_test.parent.mkdir(parents=True, exist_ok=True)
            integration_test.write_text("void main() {}\n", encoding="utf-8")

            runner = RecordingRunner(repo_root=root)
            manager = dev.FrbManager(
                runner=runner,
                pubspec=dev.PubspecConfig(repo_root=root),
                repo_root=root,
            )
            removed = manager.clean_generated()

            self.assertEqual(len(removed), len(generated))
            for file_path in generated:
                self.assertFalse(file_path.exists())
            self.assertTrue(frb_yaml.exists())
            self.assertTrue(integration_test.exists())

    def _write_pubspec(self, root: Path, body: str) -> None:
        (root / "pubspec.yaml").write_text(body, encoding="utf-8")


class ManagersAndCliTest(unittest.TestCase):
    """Tests for setup, check, flutter, docs, assets, and CLI parsing."""

    def test_setup_runs_expected_commands(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "pubspec.yaml").write_text(
                "  flutter_rust_bridge: 2.13.0\n",
                encoding="utf-8",
            )
            runner = RecordingRunner(repo_root=root)
            manager = dev.SetupManager(
                runner=runner,
                pubspec=dev.PubspecConfig(repo_root=root),
                repo_root=root,
            )
            manager.run(include_website=True, force_frb=True)

            self.assertEqual(
                runner.recorded,
                [
                    (["rustup", "toolchain", "install"], root / "rust"),
                    (
                        [
                            "cargo",
                            "install",
                            "--locked",
                            "--force",
                            "flutter_rust_bridge_codegen@2.13.0",
                        ],
                        root,
                    ),
                    (["flutter", "pub", "get"], root),
                    (["bun", "install"], root / "website"),
                ],
            )

    def test_check_manager_runs_all_targets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            runner = RecordingRunner(repo_root=root)
            manager = dev.CheckManager(runner=runner, repo_root=root)
            manager.run(include_docs=True, check_format=True)

            self.assertEqual(
                runner.recorded,
                [
                    (
                        [
                            "dart",
                            "format",
                            "--output=none",
                            "--set-exit-if-changed",
                            "lib",
                            "test",
                            "integration_test",
                            "test_driver",
                        ],
                        root,
                    ),
                    (["flutter", "analyze"], root),
                    (["flutter", "test"], root),
                    (["cargo", "check"], root / "rust"),
                    (["cargo", "clippy", "--all-targets"], root / "rust"),
                    (["cargo", "test"], root / "rust"),
                    (["bun", "run", "check"], root / "website"),
                ],
            )

    def test_assets_diagrams_builds_docs_when_requested(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            runner = RecordingRunner(repo_root=root)
            docs = dev.DocsManager(runner=runner, repo_root=root)
            assets = dev.AssetsManager(
                runner=runner,
                docs=docs,
                repo_root=root,
            )
            assets.diagrams(build_docs=True)

            expected_script = str(
                root / "scripts" / "illustrations" / "export_feature_diagrams.py"
            )
            self.assertEqual(
                runner.recorded,
                [
                    (["bun", "run", "build"], root / "website"),
                    ([sys.executable, expected_script], root),
                ],
            )

    def test_docs_releases_runs_sync_script(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            runner = RecordingRunner(repo_root=root)
            docs = dev.DocsManager(runner=runner, repo_root=root)
            docs.releases(
                segul_path=root / "segul",
                pysegul_path=root / "pysegul",
            )

            expected_script = str(
                root / "scripts" / "docs" / "sync_changelogs.py"
            )
            self.assertEqual(
                runner.recorded,
                [
                    (
                        [
                            sys.executable,
                            expected_script,
                            "--segul",
                            str(root / "segul"),
                            "--pysegul",
                            str(root / "pysegul"),
                        ],
                        root,
                    )
                ],
            )

    def test_cli_accepts_dry_run_before_or_after_subcommand(self) -> None:
        cli = dev.SeguiCli(repo_root=dev.REPO_ROOT)
        self.assertEqual(cli.run(["--dry-run", "frb", "check", "--test"]), 0)
        self.assertEqual(cli.run(["frb", "check", "--test", "--dry-run"]), 0)
        self.assertEqual(cli.run(["--dry-run", "setup", "--website"]), 0)
        self.assertEqual(cli.run(["--dry-run", "check", "--docs"]), 0)
        self.assertEqual(cli.run(["--dry-run", "flutter", "codegen"]), 0)
        self.assertEqual(cli.run(["--dry-run", "docs", "build"]), 0)
        self.assertEqual(cli.run(["--dry-run", "docs", "releases"]), 0)
        self.assertEqual(cli.run(["--dry-run", "assets", "launcher"]), 0)


if __name__ == "__main__":
    unittest.main()
