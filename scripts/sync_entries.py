#!/usr/bin/env python3
from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import sys
import tempfile
import time
from contextlib import contextmanager
from datetime import date
from pathlib import Path

from entry_format import EntryFormatError, load_tags, render_entry

DATE_KEY_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2}$")
DATE_HEADING_PARTS_PATTERN = re.compile(r"^#\s+(\d{1,2})\.(\d{1,2})\.(\d{4})\s*$")
ISO_DATE_HEADING_PARTS_PATTERN = re.compile(r"^#\s+(\d{4}-\d{2}-\d{2})\s*$")
ENTRY_START_PATTERN = re.compile(
    r"^\s*<!--\s*eportfolio:entry\s+(\d{4}-\d{2}-\d{2})\s*-->\s*$"
)
ENTRY_END_PATTERN = re.compile(r"^\s*<!--\s*/eportfolio:entry\s*-->\s*$")
ENTRY_SEPARATOR_PATTERN = re.compile(r"^(?:\*{3}|-{3,})\s*$")
ENTRY_SEPARATOR = "---"
DEFAULT_PREAMBLE = "# ePortfolio - All entries"
LEGACY_DEFAULT_PREAMBLE = """# ePortfolio - All entries

This file combines all dated entries. Each block starts with
`<!-- eportfolio:entry YYYY-MM-DD -->` and ends with
`<!-- /eportfolio:entry -->`. Edit the contents of a block, or add a new
block with a new date. Changes sync with the individual files in this folder.
Removing a block does not delete its entry."""


class SyncError(Exception):
    pass


def _normalize_text(value: str) -> str:
    return value.replace("\r\n", "\n").replace("\r", "\n").lstrip("\ufeff")


def _canonical_content(value: str) -> str:
    normalized = _normalize_text(value)
    lines = normalized.split("\n")
    while lines and lines[0].strip() == "":
        lines.pop(0)
    while lines and lines[-1].strip() == "":
        lines.pop()
    return "\n".join(lines) + "\n" if lines else ""


def _entry_content(
    date_key: str,
    value: str,
    primary: list[str],
    secondary: list[str],
) -> str:
    return render_entry(date_key, value, primary, secondary)


def _hash(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _mtime_ns(path: Path) -> int:
    try:
        return path.stat().st_mtime_ns
    except OSError:
        return 0


def _ensure_directory(path: Path, label: str) -> None:
    if path.is_symlink():
        raise SyncError(f"Refusing symlinked {label}: {path}")
    if path.exists():
        if not path.is_dir():
            raise SyncError(f"{label} is not a directory: {path}")
    else:
        try:
            path.mkdir(mode=0o700, parents=True, exist_ok=True)
        except OSError as exc:
            raise SyncError(f"{label} could not be created: {path} ({exc})") from exc
        if path.is_symlink() or not path.is_dir():
            raise SyncError(f"{label} is not a directory: {path}")
    try:
        os.chmod(path, 0o700)
    except OSError as exc:
        raise SyncError(f"{label} permissions could not be secured: {path} ({exc})") from exc


def _read_text(path: Path, label: str) -> str:
    if path.is_symlink():
        raise SyncError(f"Refusing symlinked {label}: {path}")
    if not path.is_file():
        raise SyncError(f"{label} is not a file: {path}")
    try:
        return path.read_text(encoding="utf-8")
    except UnicodeDecodeError as exc:
        raise SyncError(f"{label} is not UTF-8: {path}") from exc
    except OSError as exc:
        raise SyncError(f"{label} could not be read: {path} ({exc})") from exc


def _write_secure(path: Path, text: str) -> None:
    fd, temporary_name = tempfile.mkstemp(prefix=".eportfolio-sync-", dir=path.parent)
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


def _write_if_changed(path: Path, text: str) -> bool:
    if path.is_symlink():
        raise SyncError(f"Refusing symlinked file: {path}")
    if path.exists():
        if not path.is_file():
            raise SyncError(f"Path is not a file: {path}")
        if _read_text(path, "file") == text:
            os.chmod(path, 0o600)
            return False
    _write_secure(path, text)
    return True


def _clean_preamble(lines: list[str]) -> str:
    cleaned = list(lines)
    while cleaned and (
        cleaned[-1].strip() == "" or ENTRY_SEPARATOR_PATTERN.match(cleaned[-1])
    ):
        cleaned.pop()
    return _canonical_content("\n".join(cleaned))


def _parse_legacy_combined(
    value: str,
    primary: list[str],
    secondary: list[str],
) -> tuple[str, dict[str, str], int]:
    normalized = _normalize_text(value)
    lines = normalized.split("\n")
    starts: list[tuple[int, str]] = []
    for index, line in enumerate(lines):
        match = ENTRY_START_PATTERN.match(line)
        if match:
            starts.append((index, match.group(1)))

    if not starts:
        return _clean_preamble(lines), {}, 0

    preamble = _clean_preamble(lines[: starts[0][0]])
    blocks: dict[str, str] = {}
    for position, (start, date_key) in enumerate(starts):
        try:
            parsed = date.fromisoformat(date_key)
        except ValueError as exc:
            raise SyncError(f"Invalid entry date in combined file: {date_key}") from exc
        if parsed.isoformat() != date_key:
            raise SyncError(f"Invalid entry date in combined file: {date_key}")
        if date_key in blocks:
            raise SyncError(f"Duplicate entry block in combined file: {date_key}")

        limit = starts[position + 1][0] if position + 1 < len(starts) else len(lines)
        end = None
        for index in range(start + 1, limit):
            if ENTRY_END_PATTERN.match(lines[index]):
                end = index
                break
        if end is None:
            raise SyncError(f"Entry block has no closing marker: {date_key}")
        if any(line.strip() for line in lines[end + 1 : limit]):
            raise SyncError(f"Unexpected text after entry block: {date_key}")

        block = "\n".join(lines[start + 1 : end])
        blocks[date_key] = _entry_content(date_key, block, primary, secondary)
    return preamble, blocks, len(starts)


def _date_key_from_heading(value: str) -> str | None:
    stripped = value.strip()
    match = DATE_HEADING_PARTS_PATTERN.match(stripped)
    if match:
        day_value, month_value, year_value = match.groups()
        try:
            return date(int(year_value), int(month_value), int(day_value)).isoformat()
        except ValueError as exc:
            raise SyncError(f"Invalid entry date heading: {stripped}") from exc
    match = ISO_DATE_HEADING_PARTS_PATTERN.match(stripped)
    if match:
        try:
            return date.fromisoformat(match.group(1)).isoformat()
        except ValueError as exc:
            raise SyncError(f"Invalid entry date heading: {stripped}") from exc
    return None


def _parse_heading_combined(
    value: str,
    primary: list[str],
    secondary: list[str],
) -> tuple[str, dict[str, str], int]:
    normalized = _normalize_text(value)
    lines = normalized.split("\n")
    starts: list[tuple[int, str]] = []
    for index, line in enumerate(lines):
        date_key = _date_key_from_heading(line)
        if date_key is not None:
            starts.append((index, date_key))

    if not starts:
        return _clean_preamble(lines), {}, 0

    preamble = _clean_preamble(lines[: starts[0][0]])

    blocks: dict[str, str] = {}
    for position, (start, date_key) in enumerate(starts):
        if date_key in blocks:
            raise SyncError(f"Duplicate entry block in combined file: {date_key}")
        limit = starts[position + 1][0] if position + 1 < len(starts) else len(lines)
        block_lines = lines[start + 1 : limit]
        while block_lines and (
            block_lines[-1].strip() == ""
            or ENTRY_SEPARATOR_PATTERN.match(block_lines[-1])
        ):
            block_lines.pop()
        blocks[date_key] = _entry_content(
            date_key,
            "\n".join(block_lines),
            primary,
            secondary,
        )
    return preamble, blocks, len(starts)


def _parse_combined(
    value: str,
    primary: list[str],
    secondary: list[str],
) -> tuple[str, dict[str, str], int]:
    normalized = _normalize_text(value)
    lines = normalized.split("\n")
    if any(ENTRY_START_PATTERN.match(line) for line in lines):
        preamble, blocks, count = _parse_legacy_combined(normalized, primary, secondary)
    else:
        preamble, blocks, count = _parse_heading_combined(
            normalized, primary, secondary
        )
    if preamble == _canonical_content(LEGACY_DEFAULT_PREAMBLE):
        preamble = DEFAULT_PREAMBLE
    return preamble, blocks, count


def _load_combined(
    path: Path,
    primary: list[str],
    secondary: list[str],
) -> tuple[str, dict[str, str], bool, bool]:
    if path.is_symlink():
        raise SyncError(f"Refusing symlinked combined entries file: {path}")
    if not path.exists():
        return DEFAULT_PREAMBLE, {}, False, False
    if not path.is_file():
        raise SyncError(f"Combined entries path is not a file: {path}")
    raw = _read_text(path, "combined entries file")
    preamble, blocks, _count = _parse_combined(raw, primary, secondary)
    return preamble, blocks, True, bool(_normalize_text(raw).strip())


def _load_entries(
    entries_dir: Path,
    primary: list[str],
    secondary: list[str],
) -> dict[str, str]:
    if entries_dir.is_symlink():
        raise SyncError(f"Refusing symlinked entries directory: {entries_dir}")
    if not entries_dir.exists():
        raise SyncError(f"Entries directory does not exist: {entries_dir}")
    if not entries_dir.is_dir():
        raise SyncError(f"Entries path is not a directory: {entries_dir}")

    entries: dict[str, str] = {}
    for path in sorted(entries_dir.glob("*.md"), key=lambda item: item.name):
        date_key = path.stem
        if not DATE_KEY_PATTERN.match(date_key):
            continue
        try:
            date.fromisoformat(date_key)
        except ValueError:
            continue
        if path.is_symlink():
            raise SyncError(f"Refusing symlinked entry: {path}")
        if not path.is_file():
            raise SyncError(f"Entry path is not a file: {path}")
        entries[date_key] = _entry_content(
            date_key,
            _read_text(path, f"entry {date_key}"),
            primary,
            secondary,
        )
    return entries


def _load_state(path: Path) -> dict[str, dict[str, str]]:
    if path.is_symlink():
        raise SyncError(f"Refusing symlinked sync state: {path}")
    if not path.exists():
        return {}
    if not path.is_file():
        raise SyncError(f"Sync state path is not a file: {path}")
    try:
        raw = path.read_text(encoding="utf-8")
        data = json.loads(raw) if raw.strip() else {}
    except (OSError, ValueError) as exc:
        raise SyncError(f"Sync state could not be read: {path} ({exc})") from exc
    if not isinstance(data, dict):
        raise SyncError(f"Sync state must contain a JSON object: {path}")
    entries = data.get("entries", {})
    if not isinstance(entries, dict):
        raise SyncError(f"Sync state entries must be a JSON object: {path}")

    cleaned: dict[str, dict[str, str]] = {}
    for key, value in entries.items():
        date_key = str(key)
        if not DATE_KEY_PATTERN.match(date_key):
            continue
        if not isinstance(value, dict):
            continue
        cleaned[date_key] = {
            "entryHash": str(value.get("entryHash") or ""),
            "combinedHash": str(value.get("combinedHash") or ""),
        }
    return cleaned


def _write_state(path: Path, entries: dict[str, dict[str, str]]) -> None:
    payload = {
        "schemaVersion": 1,
        "entries": {key: entries[key] for key in sorted(entries)},
    }
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    _write_if_changed(path, text)


def _render_combined(preamble: str, entries: dict[str, str]) -> str:
    head = _canonical_content(preamble).rstrip("\n")
    if head == "":
        head = DEFAULT_PREAMBLE
    blocks = [entries[date_key].rstrip() for date_key in sorted(entries)]
    if not blocks:
        return f"{head}\n{ENTRY_SEPARATOR}\n"
    separator = f"\n\n{ENTRY_SEPARATOR}\n"
    return f"{head}\n{ENTRY_SEPARATOR}\n\n" + separator.join(blocks) + "\n"


@contextmanager
def _sync_lock(path: Path, wait_seconds: float = 5.0):
    if path.is_symlink():
        raise SyncError(f"Refusing symlinked lock file: {path}")
    try:
        fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    except OSError as exc:
        raise SyncError(f"Sync lock could not be opened: {path} ({exc})") from exc

    try:
        deadline = time.monotonic() + wait_seconds
        while True:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise SyncError("Another entry sync is already running")
                time.sleep(0.05)
        os.fchmod(fd, 0o600)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        except OSError:
            pass
        os.close(fd)


def _entry_path(entries_dir: Path, date_key: str) -> Path:
    return entries_dir / f"{date_key}.md"


def _delete_entry(path: Path) -> None:
    if path.is_symlink():
        raise SyncError(f"Refusing symlinked entry: {path}")
    try:
        path.unlink()
    except FileNotFoundError:
        return
    except OSError as exc:
        raise SyncError(f"Entry could not be deleted: {path} ({exc})") from exc


def _deleted_entries(
    previous: dict[str, dict[str, str]],
    combined_blocks: dict[str, str],
    combined_has_content: bool,
) -> set[str]:
    if not combined_has_content:
        return set()
    return set(previous) - set(combined_blocks)


def _sync_open(
    entries_dir: Path,
    combined_path: Path,
    state_path: Path,
    primary: list[str],
    secondary: list[str],
) -> None:
    previous = _load_state(state_path)
    entries = _load_entries(entries_dir, primary, secondary)
    preamble, combined_blocks, combined_exists, combined_has_content = _load_combined(
        combined_path,
        primary,
        secondary,
    )
    combined_mtime = _mtime_ns(combined_path) if combined_exists else 0
    deleted = _deleted_entries(previous, combined_blocks, combined_has_content)
    for date_key in sorted(deleted):
        _delete_entry(_entry_path(entries_dir, date_key))

    result: dict[str, str] = {}
    for date_key in sorted((set(entries) | set(combined_blocks)) - deleted):
        entry = entries.get(date_key)
        combined = combined_blocks.get(date_key)
        state = previous.get(date_key, {})
        if entry is None:
            chosen = combined
        elif combined is None:
            chosen = entry
        elif entry == combined:
            chosen = entry
        else:
            entry_changed = _hash(entry) != state.get("entryHash")
            combined_changed = _hash(combined) != state.get("combinedHash")
            if combined_changed and not entry_changed:
                chosen = combined
            elif entry_changed and not combined_changed:
                chosen = entry
            elif not entry_changed and not combined_changed:
                chosen = entry
            else:
                entry_mtime = _mtime_ns(_entry_path(entries_dir, date_key))
                chosen = combined if combined_mtime >= entry_mtime else entry
        if chosen is not None:
            result[date_key] = chosen

    for date_key, content in result.items():
        _write_if_changed(_entry_path(entries_dir, date_key), content)

    _write_if_changed(combined_path, _render_combined(preamble, result))

    next_state = {
        date_key: {
            "entryHash": _hash(content),
            "combinedHash": _hash(content),
        }
        for date_key, content in result.items()
    }
    _write_state(state_path, next_state)


def _sync_import(
    entries_dir: Path,
    combined_path: Path,
    state_path: Path,
    primary: list[str],
    secondary: list[str],
) -> None:
    if combined_path.is_symlink():
        raise SyncError(f"Refusing symlinked combined entries file: {combined_path}")
    if not combined_path.exists():
        return

    entries = _load_entries(entries_dir, primary, secondary)
    previous = _load_state(state_path)
    _preamble, combined_blocks, _combined_exists, combined_has_content = _load_combined(
        combined_path,
        primary,
        secondary,
    )
    if not combined_has_content:
        return
    combined_mtime = _mtime_ns(combined_path)
    deleted = _deleted_entries(previous, combined_blocks, combined_has_content)
    for date_key in sorted(deleted):
        _delete_entry(_entry_path(entries_dir, date_key))

    next_state: dict[str, dict[str, str]] = {}
    for date_key in sorted(combined_blocks):
        combined = combined_blocks[date_key]
        entry = entries.get(date_key)
        state = previous.get(date_key, {})
        combined_changed = _hash(combined) != state.get("combinedHash")
        entry_changed = entry is not None and _hash(entry) != state.get("entryHash")

        if entry is None:
            _write_if_changed(_entry_path(entries_dir, date_key), combined)
            entry = combined
        elif entry != combined and combined_changed:
            if not entry_changed or combined_mtime >= _mtime_ns(
                _entry_path(entries_dir, date_key)
            ):
                _write_if_changed(_entry_path(entries_dir, date_key), combined)
                entry = combined

        next_state[date_key] = {
            "entryHash": _hash(entry),
            "combinedHash": _hash(combined),
        }

    _write_state(state_path, next_state)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=("open", "import"), required=True)
    parser.add_argument("--entries-dir", required=True)
    parser.add_argument("--combined", required=True)
    parser.add_argument("--state", required=True)
    parser.add_argument("--tags", default="")
    args = parser.parse_args()

    entries_dir = Path(args.entries_dir).expanduser()
    combined_path = Path(args.combined).expanduser()
    state_path = Path(args.state).expanduser()
    tags_path = (
        Path(args.tags).expanduser()
        if args.tags
        else state_path.parent / "tags.json"
    )

    try:
        _ensure_directory(entries_dir.parent, "portfolio state directory")
        _ensure_directory(entries_dir, "entries directory")
        _ensure_directory(state_path.parent, "sync state directory")
        if combined_path.parent.resolve() != entries_dir.resolve():
            raise SyncError("Combined entries file must be inside the entries directory")
        primary, secondary = load_tags(tags_path)
        lock_path = state_path.with_name(state_path.name + ".lock")
        with _sync_lock(lock_path):
            if args.mode == "open":
                _sync_open(
                    entries_dir,
                    combined_path,
                    state_path,
                    primary,
                    secondary,
                )
            else:
                _sync_import(
                    entries_dir,
                    combined_path,
                    state_path,
                    primary,
                    secondary,
                )
    except (OSError, ValueError, SyncError, EntryFormatError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
