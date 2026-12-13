from __future__ import annotations

import json
import re
from datetime import date
from pathlib import Path

DATE_HEADING_PATTERN = re.compile(
    r"^#\s+(?:\d{1,2}\.\d{1,2}\.\d{4}|\d{4}-\d{2}-\d{2})\s*$"
)
TAG_OLD_HEADING_PATTERN = re.compile(r"^##\s+Tags\s*$", re.IGNORECASE)
TAG_PRIMARY_HEADING_PATTERN = re.compile(r"^##\s+Primary Tags\s*$", re.IGNORECASE)
TAG_SECONDARY_HEADING_PATTERN = re.compile(r"^##\s+Secondary Tags\s*$", re.IGNORECASE)
TAG_OLD_SECTION_PATTERN = re.compile(r"^###\s+(Primary|Secondary)\s*$", re.IGNORECASE)
TAG_CHECKBOX_PATTERN = re.compile(r"^[-*]\s+\[([ xX])\]\s+(.+?)\s*$")
BODY_SEPARATOR_PATTERN = re.compile(r"^-{3,}\s*$")


class EntryFormatError(Exception):
    pass


def normalize_labels(values) -> list[str]:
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


def load_tags(path: Path) -> tuple[list[str], list[str]]:
    if not path.exists():
        return [], []
    if path.is_symlink():
        raise EntryFormatError(f"Refusing symlinked tags file: {path}")
    if not path.is_file():
        raise EntryFormatError(f"Tags path is not a file: {path}")
    try:
        raw = path.read_text(encoding="utf-8")
        data = json.loads(raw) if raw.strip() else {}
    except (OSError, ValueError) as exc:
        raise EntryFormatError(f"Tags file could not be read: {path} ({exc})") from exc
    if not isinstance(data, dict):
        raise EntryFormatError(f"Tags file must contain a JSON object: {path}")
    primary = normalize_labels(data.get("primary"))
    secondary = normalize_labels(data.get("secondary"))
    primary_keys = {label.casefold() for label in primary}
    secondary = [label for label in secondary if label.casefold() not in primary_keys]
    return primary, secondary


def date_heading(date_key: str) -> str:
    parsed = date.fromisoformat(date_key)
    return f"# {parsed.day:02d}.{parsed.month:02d}.{parsed.year:04d}"


def _tag_section(value: str) -> str | None:
    stripped = value.strip()
    if TAG_OLD_HEADING_PATTERN.match(stripped):
        return ""
    if TAG_PRIMARY_HEADING_PATTERN.match(stripped):
        return "primary"
    if TAG_SECONDARY_HEADING_PATTERN.match(stripped):
        return "secondary"
    match = TAG_OLD_SECTION_PATTERN.match(stripped)
    if match:
        return match.group(1).lower()
    return None


def parse_entry(value: str) -> tuple[str, list[tuple[str, bool]], list[tuple[str, bool]]]:
    normalized = value.replace("\r\n", "\n").replace("\r", "\n").lstrip("\ufeff")
    lines = normalized.split("\n")
    index = 0
    while index < len(lines) and lines[index].strip() == "":
        index += 1
    if index < len(lines) and DATE_HEADING_PATTERN.match(lines[index].strip()):
        index += 1
        while index < len(lines) and lines[index].strip() == "":
            index += 1

    primary: list[tuple[str, bool]] = []
    secondary: list[tuple[str, bool]] = []
    section = ""
    while index < len(lines):
        stripped = lines[index].strip()
        if stripped == "":
            next_index = index + 1
            while next_index < len(lines) and lines[next_index].strip() == "":
                next_index += 1
            if next_index < len(lines) and _tag_section(lines[next_index]) is not None:
                index = next_index
                continue
            break
        detected = _tag_section(stripped)
        if detected is not None:
            if detected != "":
                section = detected
            index += 1
            continue
        checkbox = TAG_CHECKBOX_PATTERN.match(stripped)
        if checkbox and section in ("primary", "secondary"):
            label = checkbox.group(2).strip()
            if label:
                target = primary if section == "primary" else secondary
                target.append((label, checkbox.group(1).lower() == "x"))
            index += 1
            continue
        break

    while index < len(lines) and lines[index].strip() == "":
        index += 1
    if index < len(lines) and BODY_SEPARATOR_PATTERN.match(lines[index].strip()):
        index += 1
        while index < len(lines) and lines[index].strip() == "":
            index += 1
    body = "\n".join(lines[index:]).rstrip()
    return body, primary, secondary


def _existing_tags(
    primary: list[tuple[str, bool]],
    secondary: list[tuple[str, bool]],
) -> tuple[dict[str, dict[str, object]], list[str]]:
    existing: dict[str, dict[str, object]] = {}
    order: list[str] = []
    for section, items in (("primary", primary), ("secondary", secondary)):
        for label, checked in items:
            key = label.casefold()
            if key not in existing:
                existing[key] = {
                    "label": label,
                    "checked": checked,
                    "section": section,
                }
                order.append(key)
            elif checked:
                existing[key]["checked"] = True
    return existing, order


def build_tag_block(
    primary: list[str],
    secondary: list[str],
    existing_primary: list[tuple[str, bool]],
    existing_secondary: list[tuple[str, bool]],
) -> list[str]:
    existing, existing_order = _existing_tags(existing_primary, existing_secondary)
    seen: set[str] = set()
    lines: list[str] = []
    sections = (
        ("Primary Tags", "primary", primary),
        ("Secondary Tags", "secondary", secondary),
    )
    for heading, section, labels in sections:
        items: list[tuple[str, bool]] = []
        for label in labels:
            key = label.casefold()
            if key in seen:
                continue
            source = existing.get(key)
            checked = bool(source and source["checked"])
            items.append((label, checked))
            seen.add(key)
        for key in existing_order:
            source = existing[key]
            if key in seen or not source["checked"] or source["section"] != section:
                continue
            items.append((str(source["label"]), True))
            seen.add(key)
        if not items:
            continue
        if lines:
            lines.append("")
        lines.append(f"## {heading}")
        for label, checked in items:
            mark = "x" if checked else " "
            lines.append(f"- [{mark}] {label}")
    return lines


def render_entry(
    date_key: str,
    value: str,
    primary: list[str],
    secondary: list[str],
) -> str:
    body, existing_primary, existing_secondary = parse_entry(value)
    tags = build_tag_block(primary, secondary, existing_primary, existing_secondary)
    parts = [date_heading(date_key)]
    parts.extend(tags)
    content = "\n".join(parts).rstrip()
    if not body:
        return content + "\n\n\n"
    return content + "\n\n" + body + "\n"


def split_entry_metadata(value: str) -> tuple[str, set[str], set[str]]:
    body, primary, secondary = parse_entry(value)
    primary_tags = {label.casefold() for label, checked in primary if checked}
    secondary_tags = {label.casefold() for label, checked in secondary if checked}
    return body, primary_tags, secondary_tags
