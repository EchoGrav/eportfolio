#!/usr/bin/env python3
from __future__ import annotations

import argparse
import fcntl
import json
import os
import re
import sys
import tempfile
import time
from contextlib import contextmanager
from datetime import date
from pathlib import Path

DATE_KEY_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2}$")
DATE_HEADING_PATTERN = re.compile(r"^#\s+\d{1,2}\.\d{1,2}\.\d{4}\s*$")
TAG_HEADING_PATTERN = re.compile(r"^##\s+Tags\s*$", re.IGNORECASE)
SECTION_PATTERN = re.compile(r"^###\s+(Primary|Secondary)\s*$", re.IGNORECASE)
CHECKBOX_PATTERN = re.compile(r"^[-*]\s+\[([ xX])\]\s+(.+?)\s*$")
SEPARATOR_PATTERN = re.compile(r"^-{3,}\s*$")
FINAL_REVIEW_NAME = "final-review.md"
FINAL_REVIEW_TITLE = "# Final Review"


def _normalize_labels(values) -> list[str]:
    labels: list[str] = []
    seen: set[str] = set()
    if isinstance(values, str):
        values = [values]
    if not isinstance(values, list):
        return labels
    for value in values:
        for part in re.split(r"[\n,]+", str(value or "")):
            label = part.strip()
            if label == "":
                continue
            key = label.casefold()
            if key in seen:
                continue
            seen.add(key)
            labels.append(label)
    return labels


def _load_tags(path: Path) -> tuple[list[str], list[str]]:
    if not path.exists():
        return [], []
    if path.is_symlink():
        raise OSError(f"Refusing symlinked tags file: {path}")
    if not path.is_file():
        raise OSError(f"Tags path is not a file: {path}")
    try:
        raw = path.read_text(encoding="utf-8")
        data = json.loads(raw) if raw.strip() else {}
    except (OSError, ValueError) as exc:
        raise OSError(f"Tags file could not be read: {path} ({exc})") from exc
    if not isinstance(data, dict):
        raise OSError(f"Tags file must contain a JSON object: {path}")
    primary = _normalize_labels(data.get("primary"))
    secondary = _normalize_labels(data.get("secondary"))
    primary_keys = {label.casefold() for label in primary}
    secondary = [label for label in secondary if label.casefold() not in primary_keys]
    return primary, secondary


def _date_heading(value: str) -> str:
    parsed = date.fromisoformat(value)
    return f"# {parsed.day:02d}.{parsed.month:02d}.{parsed.year:04d}"


def _parse_existing_tag_block(
    lines: list[str], start: int
) -> tuple[dict[str, list[tuple[str, bool]]], int]:
    sections: dict[str, list[tuple[str, bool]]] = {"primary": [], "secondary": []}
    current = ""
    index = start + 1
    while index < len(lines):
        stripped = lines[index].strip()
        if stripped == "":
            next_index = index + 1
            while next_index < len(lines) and lines[next_index].strip() == "":
                next_index += 1
            if next_index < len(lines) and SECTION_PATTERN.match(lines[next_index].strip()):
                index = next_index
                continue
            break
        section_match = SECTION_PATTERN.match(stripped)
        if section_match:
            current = section_match.group(1).lower()
            index += 1
            continue
        if stripped.startswith("#"):
            break
        checkbox_match = CHECKBOX_PATTERN.match(stripped)
        if checkbox_match and current in sections:
            checked = checkbox_match.group(1).lower() == "x"
            label = checkbox_match.group(2).strip()
            sections[current].append((label, checked))
            index += 1
            continue
        break
    while index < len(lines) and lines[index].strip() == "":
        index += 1
    return sections, index


def _build_tag_block(
    existing: dict[str, list[tuple[str, bool]]],
    primary: list[str],
    secondary: list[str],
) -> list[str]:
    configured_keys = {label.casefold() for label in primary + secondary}
    lines = ["## Tags"]
    for section, labels in (("Primary", primary), ("Secondary", secondary)):
        key = section.lower()
        existing_items = [
            (label, checked)
            for label, checked in existing.get(key, [])
            if checked or label.casefold() in configured_keys
        ]
        existing_keys = {label.casefold() for label, _checked in existing_items}
        if not labels and not existing_items:
            continue
        lines.append("")
        lines.append(f"### {section}")
        for label, checked in existing_items:
            mark = "x" if checked else " "
            lines.append(f"- [{mark}] {label}")
        for label in labels:
            if label.casefold() in existing_keys:
                continue
            lines.append(f"- [ ] {label}")
    return lines if len(lines) > 1 else []


def _strip_body_prefix(lines: list[str]) -> list[str]:
    index = 0
    while index < len(lines) and lines[index].strip() == "":
        index += 1
    if index < len(lines) and SEPARATOR_PATTERN.match(lines[index].strip()):
        index += 1
        while index < len(lines) and lines[index].strip() == "":
            index += 1
    return lines[index:]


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


def _prepare_dated_entry(entries_dir: Path, date_key: str, tags_path: Path) -> Path:
    if not DATE_KEY_PATTERN.match(date_key):
        raise ValueError(f"Invalid date key: {date_key}")
    date.fromisoformat(date_key)
    target = entries_dir / f"{date_key}.md"
    if target.is_symlink():
        raise OSError(f"Refusing symlinked entry: {target}")
    if target.exists() and not target.is_file():
        raise OSError(f"Entry path is not a file: {target}")

    primary, secondary = _load_tags(tags_path)
    if target.exists():
        original = target.read_text(encoding="utf-8")
    else:
        original = ""

    normalized = original.replace("\r\n", "\n").replace("\r", "\n").lstrip("\ufeff")
    lines = normalized.split("\n") if normalized != "" else []
    first = 0
    while first < len(lines) and lines[first].strip() == "":
        first += 1

    if first >= len(lines) or not DATE_HEADING_PATTERN.match(lines[first].strip()):
        heading = _date_heading(date_key)
        lines = [heading, ""] + lines
        first = 0

    tag_index = first + 1
    while tag_index < len(lines) and lines[tag_index].strip() == "":
        tag_index += 1

    existing = {"primary": [], "secondary": []}
    body_start = first + 1
    if tag_index < len(lines) and TAG_HEADING_PATTERN.match(lines[tag_index].strip()):
        existing, body_start = _parse_existing_tag_block(lines, tag_index)

    block = _build_tag_block(existing, primary, secondary)
    body = _strip_body_prefix(lines[body_start:])
    metadata = [""] + block if block else []
    lines = lines[:first + 1] + metadata + ["", "---", ""] + body

    content = "\n".join(lines).rstrip() + "\n"
    if not target.exists() or target.read_text(encoding="utf-8") != content:
        _write_secure(target, content)
    else:
        os.chmod(target, 0o600)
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
    except (OSError, ValueError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print(path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
