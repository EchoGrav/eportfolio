#!/usr/bin/env python3
from __future__ import annotations

import argparse
import fcntl
import os
import re
import sys
import tempfile
import time
from contextlib import contextmanager
from datetime import date
from pathlib import Path

from entry_format import (
    EntryFormatError,
    load_tags,
    render_entry,
    save_tag_state,
)
import sync_entries as sync

DATE_KEY_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2}$")
FINAL_REVIEW_NAME = "final-review.md"
FINAL_REVIEW_TITLE = "# Final Review"


def _ensure_directory(path: Path, label: str) -> None:
    if path.is_symlink():
        raise OSError(f"Refusing symlinked {label}: {path}")
    if path.exists():
        if not path.is_dir():
            raise OSError(f"{label} is not a directory: {path}")
    else:
        try:
            path.mkdir(mode=0o700, parents=True, exist_ok=True)
        except OSError as exc:
            raise OSError(f"{label} could not be created: {path} ({exc})") from exc
        if path.is_symlink() or not path.is_dir():
            raise OSError(f"{label} is not a directory: {path}")
    try:
        os.chmod(path, 0o700)
    except OSError as exc:
        raise OSError(f"{label} permissions could not be secured: {path} ({exc})") from exc


@contextmanager
def _entry_lock(entries_dir: Path):
    lock_path = entries_dir.parent / "all-entries-sync.json.lock"
    if lock_path.is_symlink():
        raise OSError(f"Refusing symlinked sync lock: {lock_path}")
    fd = os.open(lock_path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        os.fchmod(fd, 0o600)
        deadline = time.monotonic() + 5
        while True:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise OSError("Another entry sync is already running")
                time.sleep(0.05)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def _rewrite_renamed_entries(
    entries_dir: Path,
    topics: list[str],
    details: list[str],
    renames: dict[str, str],
) -> None:
    entries = sync._load_entries(entries_dir, topics, details, renames)
    for date_key, content in entries.items():
        target = entries_dir / f"{date_key}.md"
        if target.read_text(encoding="utf-8") != content:
            _write_secure(target, content)


def _prepare_dated_entry(entries_dir: Path, date_key: str, tags_path: Path) -> Path:
    if not DATE_KEY_PATTERN.match(date_key):
        raise ValueError(f"Invalid date key: {date_key}")
    date.fromisoformat(date_key)
    target = entries_dir / f"{date_key}.md"
    if target.is_symlink():
        raise OSError(f"Refusing symlinked entry: {target}")
    if target.exists() and not target.is_file():
        raise OSError(f"Entry path is not a file: {target}")

    topics, details, renames = load_tags(tags_path)
    if renames:
        _rewrite_renamed_entries(entries_dir, topics, details, renames)
    if target.exists():
        original = target.read_text(encoding="utf-8")
    else:
        original = ""

    content = render_entry(date_key, original, topics, details, renames)
    if not target.exists() or target.read_text(encoding="utf-8") != content:
        _write_secure(target, content)
    else:
        os.chmod(target, 0o600)
    save_tag_state(tags_path, topics, details)
    return target


def _prepare_final_review(entries_dir: Path) -> Path:
    target = entries_dir / FINAL_REVIEW_NAME
    if target.is_symlink():
        raise OSError(f"Refusing symlinked final review: {target}")
    if target.exists():
        if not target.is_file():
            raise OSError(f"Final review path is not a file: {target}")
        os.chmod(target, 0o600)
        return target
    _write_secure(target, FINAL_REVIEW_TITLE + "\n\n")
    return target


def _write_secure(path: Path, text: str) -> None:
    fd, temporary_name = tempfile.mkstemp(prefix=".eportfolio-entry-", dir=path.parent)
    temporary = Path(temporary_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            fd = -1
            os.fchmod(handle.fileno(), 0o600)
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, path)
        os.chmod(path, 0o600)
    finally:
        if fd >= 0:
            try:
                os.close(fd)
            except OSError:
                pass
        if temporary.exists():
            try:
                temporary.unlink()
            except OSError:
                pass


def _prepare(entries_dir_value: str, tags_value: str, date_key: str, final_review: bool) -> Path:
    entries_dir = Path(entries_dir_value).expanduser()
    _ensure_directory(entries_dir.parent, "portfolio state directory")
    _ensure_directory(entries_dir, "entries directory")
    if final_review:
        return _prepare_final_review(entries_dir)
    if not date_key:
        raise ValueError("Either --date or --final-review is required")
    tags_path = Path(tags_value).expanduser() if tags_value else entries_dir.parent / "tags.json"
    with _entry_lock(entries_dir):
        return _prepare_dated_entry(entries_dir, date_key, tags_path)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--entries-dir", required=True)
    parser.add_argument("--tags", default="")
    parser.add_argument("--date", default="")
    parser.add_argument("--final-review", action="store_true")
    args = parser.parse_args()

    try:
        path = _prepare(args.entries_dir, args.tags, args.date, args.final_review)
    except (OSError, ValueError, EntryFormatError, sync.SyncError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print(path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
