#!/usr/bin/env python3
"""Count portfolio words, rendered lines, PDF pages and media attachments."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
from pathlib import Path
from typing import Any

from export_pdf import (
    IMAGE_SUFFIXES,
    PDF_CONFIG,
    _BULLET_LINE_PATTERN,
    _build_content_plan,
    _build_toc_groups,
    _entry_text_size,
    _load_entries,
    _load_final_review,
    _load_media,
    _load_settings,
    _load_tags,
    _paginate,
    _paginate_toc,
    _parse_inline_markdown,
    _topic_by_date,
    load_fonts,
    wrap_markdown_lines,
)

MEDIA_SUFFIXES = {".pdf"} | IMAGE_SUFFIXES


def _plain_lines(text: str) -> list[str]:
    lines: list[str] = []
    normalized = str(text or "").replace("\r\n", "\n").replace("\r", "\n")
    for raw_line in normalized.split("\n"):
        bullet = _BULLET_LINE_PATTERN.match(raw_line)
        content = bullet.group(2) if bullet else raw_line
        runs = _parse_inline_markdown(content)
        value = "".join(run.text for run in runs).strip()
        if value:
            lines.append(value)
    return lines


def _scan_media_files(media_dir: Path) -> dict[str, list[str]]:
    if not media_dir.is_dir():
        return {}
    files: dict[str, list[str]] = {}
    for date_dir in sorted(media_dir.iterdir(), key=lambda item: item.name):
        if not date_dir.is_dir() or date_dir.name.startswith("."):
            continue
        try:
            dt.date.fromisoformat(date_dir.name)
        except ValueError:
            continue
        names: list[str] = []
        for path in sorted(date_dir.iterdir(), key=lambda item: item.name):
            if (
                path.is_file()
                and not path.name.startswith(".")
                and path.suffix.lower() in MEDIA_SUFFIXES
            ):
                names.append(path.name)
        if names:
            files[date_dir.name] = names
    return files


def _text_layout(entry_font: str, entry_font_size: int) -> tuple[float, float, int]:
    text_config = PDF_CONFIG["entry"]["text"]
    size = _entry_text_size(entry_font, entry_font_size)
    leading = size * float(text_config["lineSpacing"])
    width = float(text_config["width"]) - 2 * float(text_config["padding"])
    capacity = max(
        1,
        int(
            (float(text_config["height"]) - 2 * float(text_config["padding"]))
            // leading
        ),
    )
    return size, width, capacity


def _rendered_lines(lines: list[Any]) -> int:
    return sum(1 for line in lines if getattr(line, "words", ()))


def collect_stats(
    settings_path: Path,
    entries_dir: Path,
    media_dir: Path,
    tags_path: Path,
) -> dict[str, Any]:
    _, _, _, entry_font, entry_font_size, _ = _load_settings(settings_path)
    topics, details, renames = _load_tags(tags_path)
    entries = _load_entries(entries_dir, renames)
    entries_by_date = {entry["date"]: entry for entry in entries}
    final_review = _load_final_review(entries_dir)

    text_sources = [entry["text"] for entry in entries]
    if final_review is not None:
        text_sources.append(final_review["text"])
    plain_lines = [line for text in text_sources for line in _plain_lines(text)]

    media_files = _scan_media_files(media_dir)
    dates = sorted(set(entries_by_date) | set(media_files))
    entry_list = [
        {
            "date": date_key,
            "hasEntry": date_key in entries_by_date,
            "attachmentCount": len(media_files.get(date_key, [])),
            "attachments": media_files.get(date_key, []),
        }
        for date_key in dates
    ]
    stats: dict[str, Any] = {
        "words": sum(len(line.split()) for line in plain_lines),
        "lines": len(plain_lines),
        "pages": None,
        "media": sum(len(names) for names in media_files.values()),
        "pagesAvailable": False,
        "entries": entry_list,
    }

    try:
        fonts = load_fonts(entry_font)
        size, width, capacity = _text_layout(entry_font, entry_font_size)
        rendered_lines = 0
        for entry in entries:
            lines = wrap_markdown_lines(
                entry["text"],
                fonts,
                size,
                width,
                float(PDF_CONFIG["entry"]["text"].get("bulletIndent", 14)),
                bool(PDF_CONFIG["entry"]["text"].get("justify", False)),
            )
            rendered_lines += _rendered_lines(lines)

        final_review_lines: list[Any] = []
        if final_review is not None:
            final_review_lines = wrap_markdown_lines(
                final_review["text"],
                fonts,
                size,
                width,
                float(PDF_CONFIG["entry"]["text"].get("bulletIndent", 14)),
                bool(PDF_CONFIG["entry"]["text"].get("justify", False)),
            )
            rendered_lines += _rendered_lines(final_review_lines)

        media_by_date = _load_media(media_dir)
        dates = sorted(set(entries_by_date) | set(media_by_date))
        topic_by_date = _topic_by_date(entries_by_date, topics)
        content_plan = _build_content_plan(
            dates,
            entries_by_date,
            media_by_date,
            fonts,
            entry_font,
            entry_font_size,
            topic_by_date=topic_by_date,
        )
        toc_groups = _build_toc_groups(
            dates,
            entries_by_date,
            topics,
            details,
        )
        toc_pages = _paginate_toc(toc_groups, final_review is not None)
        final_review_pages = _paginate(final_review_lines, capacity) if final_review is not None else []
        stats["lines"] = rendered_lines
        stats["pages"] = (
            1
            + len(toc_pages)
            + sum(
                1 if unit.get("topic") else 0
                for unit in content_plan
            )
            + sum(len(unit["text_pages"]) + int(unit["media_count"]) for unit in content_plan)
            + len(final_review_pages)
        )
        stats["pagesAvailable"] = True
    except Exception:
        pass

    return stats


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Count ePortfolio statistics.")
    parser.add_argument("--settings", required=True, help="Path to the state settings.json")
    parser.add_argument("--entries-dir", required=True, help="Directory containing entries/YYYY-MM-DD.md files")
    parser.add_argument("--media-dir", default="", help="Directory containing media/YYYY-MM-DD folders")
    parser.add_argument("--tags", default="", help="Path to the state tags.json")
    args = parser.parse_args(argv)

    entries_dir = Path(args.entries_dir).expanduser()
    media_dir = Path(args.media_dir).expanduser() if args.media_dir else entries_dir / "media"
    tags_path = Path(args.tags).expanduser() if args.tags else entries_dir.parent / "tags.json"

    try:
        stats = collect_stats(
            Path(args.settings).expanduser(),
            entries_dir,
            media_dir,
            tags_path,
        )
    except Exception as exc:
        print(str(exc), file=sys.stderr)
        return 1

    print(json.dumps(stats, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
