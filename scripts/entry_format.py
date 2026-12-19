from __future__ import annotations

import difflib
import json
import os
import re
import tempfile
from datetime import date
from pathlib import Path

DATE_HEADING_PATTERN = re.compile(
    r"^#\s+(?:\d{1,2}\.\d{1,2}\.\d{4}|\d{4}-\d{2}-\d{2})\s*$"
)
TAG_OLD_HEADING_PATTERN = re.compile(r"^##\s+Tags\s*$", re.IGNORECASE)
TAG_TOPICS_HEADING_PATTERN = re.compile(r"^##\s+Topics\s*$", re.IGNORECASE)
TAG_DETAILS_HEADING_PATTERN = re.compile(r"^##\s+Additional Details\s*$", re.IGNORECASE)
TAG_LEGACY_TOPICS_HEADING_PATTERN = re.compile(r"^##\s+Primary Tags\s*$", re.IGNORECASE)
TAG_LEGACY_DETAILS_HEADING_PATTERN = re.compile(r"^##\s+Secondary Tags\s*$", re.IGNORECASE)
TAG_OLD_SECTION_PATTERN = re.compile(
    r"^###\s+(Topics|Additional Details|Primary|Secondary)\s*$", re.IGNORECASE
)
TAG_CHECKBOX_PATTERN = re.compile(r"^[-*]\s+\[([ xX])\]\s+(.+?)\s*$")
BODY_SEPARATOR_PATTERN = re.compile(r"^-{3,}\s*$")
TAG_STATE_FILENAME = "tags-state.json"
TAG_STATE_SCHEMA_VERSION = 1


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


def _tag_state_path(path: Path) -> Path:
    return path.with_name(TAG_STATE_FILENAME)


def _load_tag_state(path: Path) -> tuple[list[str], list[str]] | None:
    state_path = _tag_state_path(path)
    if not state_path.exists():
        return None
    if state_path.is_symlink():
        raise EntryFormatError(f"Refusing symlinked tag state file: {state_path}")
    if not state_path.is_file():
        raise EntryFormatError(f"Tag state path is not a file: {state_path}")
    try:
        raw = state_path.read_text(encoding="utf-8")
        data = json.loads(raw) if raw.strip() else {}
    except (OSError, ValueError) as exc:
        raise EntryFormatError(f"Tag state could not be read: {state_path} ({exc})") from exc
    if not isinstance(data, dict):
        raise EntryFormatError(f"Tag state must contain a JSON object: {state_path}")
    topics = normalize_labels(data.get("topics"))
    details = normalize_labels(data.get("additionalDetails"))
    topic_keys = {label.casefold() for label in topics}
    details = [label for label in details if label.casefold() not in topic_keys]
    return topics, details


def _write_tag_state(path: Path, topics: list[str], details: list[str]) -> None:
    state_path = _tag_state_path(path)
    if state_path.is_symlink():
        raise EntryFormatError(f"Refusing symlinked tag state file: {state_path}")
    payload = {
        "schemaVersion": TAG_STATE_SCHEMA_VERSION,
        "topics": list(topics),
        "additionalDetails": list(details),
    }
    text = json.dumps(payload, indent=2, ensure_ascii=False) + "\n"
    fd = -1
    temporary = None
    try:
        fd, temporary_name = tempfile.mkstemp(
            prefix=".eportfolio-tags-", dir=str(state_path.parent)
        )
        temporary = Path(temporary_name)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            fd = -1
            os.fchmod(handle.fileno(), 0o600)
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, state_path)
        os.chmod(state_path, 0o600)
    except OSError as exc:
        raise EntryFormatError(f"Tag state could not be written: {state_path} ({exc})") from exc
    finally:
        if fd >= 0:
            try:
                os.close(fd)
            except OSError:
                pass
        if temporary is not None and temporary.exists():
            try:
                temporary.unlink()
            except OSError:
                pass


def _detect_renames(
    previous_labels: list[str],
    current_labels: list[str],
) -> dict[str, str]:
    previous_keys = [label.casefold() for label in previous_labels]
    current_keys = [label.casefold() for label in current_labels]
    renames: dict[str, str] = {}
    matcher = difflib.SequenceMatcher(
        a=previous_keys,
        b=current_keys,
        autojunk=False,
    )
    for tag, old_start, old_end, new_start, new_end in matcher.get_opcodes():
        if tag != "replace":
            continue
        for old_label, new_label in zip(
            previous_labels[old_start:old_end],
            current_labels[new_start:new_end],
        ):
            old_key = old_label.casefold()
            if old_key != new_label.casefold():
                renames[old_key] = new_label
    return renames


def load_tags(path: Path) -> tuple[list[str], list[str], dict[str, str]]:
    if not path.exists():
        return [], [], {}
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
    topics_value = data.get("topics")
    if topics_value is None:
        topics_value = data.get("primary")
    details_value = data.get("additionalDetails")
    if details_value is None:
        details_value = data.get("secondary")
    topics = normalize_labels(topics_value)
    details = normalize_labels(details_value)
    topic_keys = {label.casefold() for label in topics}
    details = [label for label in details if label.casefold() not in topic_keys]

    previous = _load_tag_state(path)
    if previous is None:
        _write_tag_state(path, topics, details)
        return topics, details, {}
    renames = _detect_renames(previous[0], topics)
    renames.update(_detect_renames(previous[1], details))
    return topics, details, renames


def save_tag_state(path: Path, topics: list[str], details: list[str]) -> None:
    if path.is_file():
        _write_tag_state(path, topics, details)


def date_heading(date_key: str) -> str:
    parsed = date.fromisoformat(date_key)
    return f"# {parsed.day:02d}.{parsed.month:02d}.{parsed.year:04d}"


def _tag_section(value: str) -> str | None:
    stripped = value.strip()
    if TAG_OLD_HEADING_PATTERN.match(stripped):
        return ""
    if TAG_TOPICS_HEADING_PATTERN.match(stripped) or TAG_LEGACY_TOPICS_HEADING_PATTERN.match(
        stripped
    ):
        return "topics"
    if TAG_DETAILS_HEADING_PATTERN.match(
        stripped
    ) or TAG_LEGACY_DETAILS_HEADING_PATTERN.match(stripped):
        return "details"
    match = TAG_OLD_SECTION_PATTERN.match(stripped)
    if match:
        name = match.group(1).casefold()
        if name in ("topics", "primary"):
            return "topics"
        if name in ("additional details", "secondary"):
            return "details"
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

    topics: list[tuple[str, bool]] = []
    details: list[tuple[str, bool]] = []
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
        if checkbox and section in ("topics", "details"):
            label = checkbox.group(2).strip()
            if label:
                target = topics if section == "topics" else details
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
    return body, topics, details


def _existing_tags(
    topics: list[tuple[str, bool]],
    details: list[tuple[str, bool]],
) -> tuple[dict[str, dict[str, object]], list[str]]:
    existing: dict[str, dict[str, object]] = {}
    order: list[str] = []
    for section, items in (("topics", topics), ("details", details)):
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


def _apply_renames(
    items: list[tuple[str, bool]],
    renames: dict[str, str] | None,
) -> list[tuple[str, bool]]:
    if not renames:
        return items
    renamed: list[tuple[str, bool]] = []
    for label, checked in items:
        replacement = renames.get(label.casefold())
        renamed.append((replacement if replacement is not None else label, checked))
    return renamed


def build_tag_block(
    topics: list[str],
    details: list[str],
    existing_topics: list[tuple[str, bool]],
    existing_details: list[tuple[str, bool]],
    renames: dict[str, str] | None = None,
) -> list[str]:
    existing, existing_order = _existing_tags(
        _apply_renames(existing_topics, renames),
        _apply_renames(existing_details, renames),
    )
    seen: set[str] = set()
    lines: list[str] = []
    sections = (
        ("Topics", "topics", topics),
        ("Additional Details", "details", details),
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
    topics: list[str],
    details: list[str],
    renames: dict[str, str] | None = None,
) -> str:
    body, existing_topics, existing_details = parse_entry(value)
    tags = build_tag_block(
        topics,
        details,
        existing_topics,
        existing_details,
        renames,
    )
    parts = [date_heading(date_key)]
    parts.extend(tags)
    content = "\n".join(parts).rstrip()
    if not body:
        return content + "\n\n\n"
    return content + "\n\n" + body + "\n"


def split_entry_metadata_labels(value: str) -> tuple[str, list[str], list[str]]:
    body, topics, details = parse_entry(value)
    topic_labels = [label for label, checked in topics if checked]
    detail_labels = [label for label, checked in details if checked]
    return body, topic_labels, detail_labels


def split_entry_metadata(value: str) -> tuple[str, set[str], set[str]]:
    body, topic_labels, detail_labels = split_entry_metadata_labels(value)
    return (
        body,
        {label.casefold() for label in topic_labels},
        {label.casefold() for label in detail_labels},
    )
