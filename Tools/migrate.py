#!/usr/bin/env python3
"""Preview or apply the Trips Markdown migration and expense-tool consolidation."""
import argparse
import ctypes
from dataclasses import dataclass
import hashlib
import os
from pathlib import Path
import re
import sys
import tempfile

from org_markdown import convert

RECOVERY = ".trips-originals"
LEGACY_CALCULATOR = "73eccd2c2534ddf8955e87b16a4074d469e7f832ac5be8eadc09dc187e9cf87d"
TOOL = Path(__file__).with_name("expenses")
TRIP = re.compile(r"^\d{4}-\d\d-\d\d(?:,(?:\d{1,2}|\d{4}-\d\d-\d\d))? -- .+")


def check_path(path, root):
    while path != root:
        if path.is_symlink():
            raise ValueError(f"Symbolic link in migration path: {path}")
        path = path.parent


def existing(path):
    if path.is_symlink() or (path.exists() and not path.is_file()):
        raise ValueError(f"Expected a regular file: {path}")
    return path.read_bytes() if path.exists() else None


@dataclass
class Entry:
    source: Path
    original: bytes
    destination: Path
    output: bytes


def fail_walk(error):
    raise error


def inventory(root):
    if not root.is_dir():
        raise ValueError(f"Missing trips root: {root}")
    calculator = TOOL.read_bytes()
    entries = []
    for directory, folders, files in os.walk(root, onerror=fail_walk):
        parent = Path(directory)
        folders[:] = sorted(f for f in folders if not f.startswith(".") and not (parent / f).is_symlink())
        for name in sorted(files):
            src = parent / name
            if name.startswith("."):
                continue
            if src.suffix.lower() == ".org":
                original = existing(src)
                output = convert(original, template=src == root / "template-travel-journal.org")
                entries.append(Entry(src, original, src.with_suffix(".md"), output))
            elif name == "expenses" and parent.parent == root and TRIP.fullmatch(parent.name):
                original = existing(src)
                if hashlib.sha256(original).hexdigest() != LEGACY_CALCULATOR:
                    raise ValueError(f"Unrecognized local calculator, review before moving: {src}")
                entries.append(Entry(src, original, root / "expenses", calculator))
    targets = {root / "expenses": calculator}
    for entry in entries:
        previous = targets.setdefault(entry.destination, entry.output)
        if previous != entry.output:
            raise ValueError(f"Two source files map to {entry.destination}")
        backup = root / RECOVERY / entry.source.relative_to(root)
        check_path(backup, root)
        if backup.exists():
            raise ValueError(f"An original already exists in recovery: {backup}")
    missing = {}
    for dest, output in targets.items():
        current = existing(dest)
        if current is None:
            missing[dest] = output
        elif current != output:
            raise ValueError(f"Destination already has different contents: {dest}")
    return entries, missing


def move_new(src, dst):
    # Atomic no-replace rename on macOS, including File Provider volumes.
    lib = ctypes.CDLL(None, use_errno=True)
    if lib.renamex_np(os.fsencode(src), os.fsencode(dst), 4) != 0:
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code), str(dst))


def publish(dest, data, mode):
    with tempfile.NamedTemporaryFile(dir=dest.parent, prefix=".trips-stage-", delete=False) as file:
        stage = Path(file.name)
        try:
            file.write(data)
            file.flush()
            os.fchmod(file.fileno(), mode)
            os.fsync(file.fileno())
            file.close()
            move_new(stage, dest)
        finally:
            stage.unlink(missing_ok=True)
    if existing(dest) != data:
        raise ValueError(f"Verification failed: {dest}")


def migrate(root, apply=False):
    entries, missing = inventory(root)
    for entry in entries:
        print(f"{entry.source.relative_to(root)} -> {entry.destination.relative_to(root)}")
    print(f"{len(entries)} originals to archive; {len(missing)} new files.")
    if not apply:
        return
    # Publish and read back all outputs before relocating any active original.
    for dest, data in missing.items():
        publish(dest, data, 0o755 if dest == root / "expenses" else 0o600)
    for entry in entries:
        dest, src = entry.destination, entry.source
        backup = root / RECOVERY / src.relative_to(root)
        check_path(backup, root)
        if existing(src) != entry.original or existing(dest) != entry.output:
            raise ValueError(f"File changed during migration: {src}")
        backup.parent.mkdir(parents=True, exist_ok=True)
        move_new(src, backup)
        if existing(backup) != entry.original:
            move_new(backup, src)
            raise ValueError(f"Source changed while it was being archived: {src}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=["preview", "apply"])
    parser.add_argument("root", type=Path)
    args = parser.parse_args()
    try:
        migrate(args.root.expanduser().resolve(), apply=args.operation == "apply")
    except (OSError, ValueError) as error:
        sys.exit(f"Migration stopped: {error}")
