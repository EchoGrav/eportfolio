#!/usr/bin/env python3
"""Delete one portfolio entry or media attachment after confirmation."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
from pathlib import Path

from entry_format import EntryFormatError
from export_pdf import IMAGE_SUFFIXES
import sync_entries as sync

MEDIA_SUFFIXES = {".pdf"} | IMAGE_SUFFIXES


class DeleteError(Exception):
    pass


def _require_directory(path: Path, label: str) -> None:
    if path.is_symlink():
        raise DeleteError(f"Refusing symlinked {label}: {path}")
    if not path.exists():
        raise DeleteError(f"{label} does not exist: {path}")
    if not path.is_dir():
        raise DeleteError(f"{label} is not a directory: {path}")


def _date_key(value: str) -> str:
    text = str(value or "")
    if not sync.DATE_KEY_PATTERN.match(text):
        raise DeleteError(f"Invalid date: {text}")
    try:
        parsed = dt.date.fromisoformat(text)
    except ValueError as exc:
        raise DeleteError(f"Invalid date: {text}") from exc
    if parsed.isoformat() != text:
        raise DeleteError(f"Invalid date: {text}")
    return text


def _media_name(value: str) -> str:
    name = str(value or "")
    if name == "" or name in (".", "..") or name.startswith("."):
        raise DeleteError("Invalid attachment name")
    if "/" in name or Path(name).name != name:
        raise DeleteError("Invalid attachment name")
    if Path(name).suffix.lower() not in MEDIA_SUFFIXES:
        raise DeleteError("Unsupported attachment type")
    return name


def delete_entry(state_dir: Path, tags_path: Path, date_key: str) -> None:
    _require_directory(state_dir, "State directory")
    entries_dir = state_dir / "entries"
    _require_directory(entries_dir, "Entries directory")
    combined_path = entries_dir / "all-entries.md"
    state_path = state_dir / "all-entries-sync.json"

    topics, details, renames = sync.load_tags(tags_path)
    lock_path = state_path.with_name(state_path.name + ".lock")
    with sync._sync_lock(lock_path):
        previous = sync._load_state(state_path)
        entries = sync._load_entries(entries_dir, topics, details, renames)
        preamble, combined_blocks, _combined_exists = sync._load_combined(
            combined_path,
            topics,
            details,
            renames,
        )
        if date_key not in entries and date_key not in combined_blocks:
            raise DeleteError(f"Entry not found: {date_key}")

        entry_path = entries_dir / f"{date_key}.md"
        if entry_path.exists() and (entry_path.is_symlink() or not entry_path.is_file()):
            raise DeleteError(f"Entry path is not a regular file: {entry_path}")

        if date_key in combined_blocks:
            remaining = {
                key: value
                for key, value in combined_blocks.items()
                if key != date_key
            }
            sync._write_if_changed(
                combined_path,
                sync._render_combined(preamble, remaining),
            )

        if date_key in previous:
            next_state = dict(previous)
            next_state.pop(date_key, None)
            sync._write_state(state_path, next_state)

        if entry_path.exists():
            try:
                entry_path.unlink()
            except OSError as exc:
                raise DeleteError(
                    f"Entry could not be deleted: {entry_path} ({exc})"
                ) from exc


def delete_media(state_dir: Path, date_key: str, name: str) -> None:
    _require_directory(state_dir, "State directory")
    media_dir = state_dir / "media"
    _require_directory(media_dir, "Media directory")
    date_dir = media_dir / date_key
    if date_dir.is_symlink():
        raise DeleteError(f"Refusing symlinked media folder: {date_dir}")
    if not date_dir.is_dir():
        raise DeleteError(f"Attachment folder not found: {date_key}")

    target = date_dir / name
    if target.is_symlink():
        raise DeleteError(f"Refusing symlinked attachment: {target}")
    if not target.exists():
        raise DeleteError(f"Attachment not found: {name}")
    if not target.is_file():
        raise DeleteError(f"Attachment is not a regular file: {name}")

    try:
        target.unlink()
    except OSError as exc:
        raise DeleteError(f"Attachment could not be deleted: {name} ({exc})") from exc
    try:
        date_dir.rmdir()
    except OSError:
        pass


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Delete a portfolio entry or attachment.")
    parser.add_argument("--state-dir", required=True)
    parser.add_argument("--tags", default="")
    parser.add_argument("--kind", choices=("entry", "media"), required=True)
    parser.add_argument("--date", required=True)
    parser.add_argument("--name", default="")
    args = parser.parse_args(argv)

    state_dir = Path(args.state_dir).expanduser()
    tags_path = (
        Path(args.tags).expanduser()
        if args.tags
        else state_dir / "tags.json"
    )

    try:
        date_key = _date_key(args.date)
        name = ""
        if args.kind == "entry":
            delete_entry(state_dir, tags_path, date_key)
        else:
            name = _media_name(args.name)
            delete_media(state_dir, date_key, name)
    except (DeleteError, OSError, EntryFormatError, sync.SyncError) as exc:
        print(str(exc), file=sys.stderr)
        return 1

    print(
        json.dumps(
            {"deleted": args.kind, "date": date_key, "name": name},
            separators=(",", ":"),
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
