"""Check the compiler selected for this project's Moon toolchain."""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

MINIMUM_VERSION = (1, 0, 0, 2, 1)  # 1.0.0-rc1; alpha < beta < rc < stable
_VERSION = re.compile(
    r"\bv(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)"
    r"(?:-(alpha|beta|rc)(0|[1-9][0-9]*))?"
    r"(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?=\s|$)"
)


def validate_version(text):
    match = _VERSION.match(text)
    if match:
        major, minor, patch, stage, serial = match.groups()
        version = (int(major), int(minor), int(patch),
                   {"alpha": 0, "beta": 1, "rc": 2, None: 3}[stage],
                   int(serial or 0))
        if version >= MINIMUM_VERSION:
            return
    raise ValueError("MoonBit moonc >= 1.0.0-rc1 is required")


def selected_compiler():
    """Ask the build driver: MOON_HOME can be just a dependency cache."""
    raw = subprocess.check_output(["moon", "version", "--all", "--json"], encoding="utf-8")
    data = json.loads(raw)
    items = data.get("items") if isinstance(data, dict) else None
    if not isinstance(items, list):
        raise ValueError("missing toolchain version list")
    matches = [i for i in items if isinstance(i, dict) and i.get("name") == "moonc"]
    if len(matches) != 1:
        raise ValueError("expected one moonc entry")
    path, version = matches[0].get("path"), matches[0].get("version")
    if not isinstance(path, str) or not path or not isinstance(version, str):
        raise ValueError("missing moonc path or version")
    compiler = Path(os.path.expanduser(path))
    if not compiler.is_file():
        raise FileNotFoundError("reported moonc not found")
    root = os.environ.get("MOON_TOOLCHAIN_ROOT")
    if root:
        expected = Path(root) / "bin" / ("moonc.exe" if os.name == "nt" else "moonc")
        if not expected.is_file() or not compiler.samefile(expected):
            raise ValueError("moon did not select MOON_TOOLCHAIN_ROOT/bin/moonc")
    return compiler, version


def main():
    try:
        compiler, text = selected_compiler()
        validate_version(text)
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        print(f"Toolchain check failed: {error}", file=sys.stderr)
        return 1
    print(f"Compiler: {compiler}")
    print(text.strip())
    return 0


if __name__ == "__main__":
    sys.exit(main())
