"""Independent version and executable-selection tests for the release gate."""
import contextlib
import io
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from check_toolchain import main, selected_compiler, validate_version


class ToolchainTests(unittest.TestCase):
    def make_compiler(self, root):
        compiler = Path(root) / "bin" / ("moonc.exe" if os.name == "nt" else "moonc")
        compiler.parent.mkdir(parents=True)
        compiler.write_bytes(b"test executable placeholder")
        return str(compiler)

    def test_supported_versions(self):
        for version in ["v1.0.0-rc1+3c0520448 (2026-11-26)", "v1.0.0-rc2", "v1.0.0", "v1.0.1-beta1", "v2.0.0-alpha1"]:
            with self.subTest(version=version):
                validate_version(version)

    def test_unsupported_and_malformed_versions(self):
        for version in ["v0.10.22+124d61d05", "v0.99.99", "v1.0.0-alpha9", "v1.0.0-beta99", "v1.0.0-rc0", "v1.0.0-rc", "v1.0.0-rc01", "v1.0.0-preview1", "v1.0.0bad", "v01.0.0", "", "unknown", "invalid v1.0.0", "v1.0.0+", "v1\u0661.0.0"]:
            with self.subTest(version=version), self.assertRaises(ValueError):
                validate_version(version)

    def reported(self, path, version="v1.0.0-rc2+ca74ebe6d"):
        item = {"name": "moonc", "version": version, "path": path}
        return json.dumps({"items": [{"name": "moon"}, item]})

    def test_use_moon_selection_not_home_or_path(self):
        with tempfile.TemporaryDirectory() as selected, tempfile.TemporaryDirectory() as home:
            expected = self.make_compiler(selected)
            self.make_compiler(home)
            for env in [{"MOON_HOME": home}, {"MOON_TOOLCHAIN_ROOT": selected}, {}]:
                with self.subTest(env=env), patch.dict(os.environ, env, clear=True), \
                        patch("subprocess.check_output", return_value=self.reported(expected)) as run:
                    self.assertEqual(selected_compiler()[0], Path(expected))
                    run.assert_called_once_with(["moon", "version", "--all", "--json"], encoding="utf-8")

    def test_explicit_root_must_exist_and_match(self):
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as other:
            path = self.make_compiler(other)
            with patch.dict(os.environ, {"MOON_TOOLCHAIN_ROOT": root}), \
                    patch("subprocess.check_output", return_value=self.reported(path)):
                with self.assertRaises(ValueError):
                    selected_compiler()
                self.make_compiler(root)
                with self.assertRaises(ValueError):
                    selected_compiler()

    def test_missing_ambiguous_or_invalid_response(self):
        item = {"name": "moonc", "path": __file__, "version": "v1.0.0"}
        for raw in ["invalid", "[]", "{}", '{"items": []}', self.reported(None),
                    self.reported("no-such-compiler"), self.reported(__file__, None),
                    json.dumps({"items": [item, item]})]:
            with self.subTest(raw=raw), patch("subprocess.check_output", return_value=raw), \
                    contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(main(), 1)

    def test_rejected_cli_returns_failure(self):
        with patch("check_toolchain.selected_compiler", return_value=("moonc", "v0.10.18")), \
                contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(main(), 1)

    def test_missing_or_failed_driver_returns_failure(self):
        for error in [FileNotFoundError("moon"), subprocess.CalledProcessError(1, ["moon"])]:
            with self.subTest(error=error), patch("subprocess.check_output", side_effect=error), \
                    contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(main(), 1)

    def test_current_cli_returns_success(self):
        with patch("check_toolchain.selected_compiler", return_value=("moonc", "v1.0.0-rc2+ca74ebe6d")), \
                contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(main(), 0)


if __name__ == "__main__":
    unittest.main()
