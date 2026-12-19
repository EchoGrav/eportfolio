#!/usr/bin/env python3
"""Build the ePortfolio PDF from the bundled template and markdown entries."""

from __future__ import annotations

import argparse
import atexit
import datetime as dt
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from entry_format import (
    EntryFormatError,
    load_tags as load_tag_config,
    split_entry_metadata_labels,
)

try:
    from reportlab.lib.colors import HexColor
    from reportlab.lib.utils import ImageReader
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont
    from reportlab.pdfgen import canvas
except ImportError as exc:
    HexColor = None  # type: ignore[assignment]
    ImageReader = None  # type: ignore[assignment]
    pdfmetrics = None  # type: ignore[assignment]
    TTFont = None  # type: ignore[assignment]
    canvas = None  # type: ignore[assignment]
    _REPORTLAB_ERROR = exc
else:
    _REPORTLAB_ERROR = None

try:
    from pypdf import PdfReader, PdfWriter, Transformation
    from pypdf.annotations import Link
    from pypdf.generic import ContentStream, FloatObject
except ImportError:
    try:
        from PyPDF2 import PdfReader, PdfWriter, Transformation  # type: ignore[no-redef]
        from PyPDF2.generic import ContentStream, FloatObject  # type: ignore[no-redef]
    except ImportError as exc:
        PdfReader = None  # type: ignore[assignment]
        PdfWriter = None  # type: ignore[assignment]
        Transformation = None  # type: ignore[assignment]
        ContentStream = None  # type: ignore[assignment]
        FloatObject = None  # type: ignore[assignment]
        Link = None  # type: ignore[assignment]
        _PDF_ERROR = exc
    else:
        _PDF_ERROR = None
        Link = None  # type: ignore[assignment]
else:
    _PDF_ERROR = None


DEFAULT_ENTRY_FONT = "IBM Plex Mono"
DEFAULT_ENTRY_FONT_SIZE = 100
ENTRY_FONT_SIZE_OPTIONS = (90, 100, 110)
ENTRY_FONT_ALIASES = {
    "ibm plex mono": DEFAULT_ENTRY_FONT,
    "ibmplexmono": DEFAULT_ENTRY_FONT,
    "ibm plex": DEFAULT_ENTRY_FONT,
    "plex mono": DEFAULT_ENTRY_FONT,
    "outfit": "Outfit",
    "barlow condensed": "Barlow Condensed",
    "barlowcondensed": "Barlow Condensed",
    "barlow": "Barlow Condensed",
}


def normalize_entry_font(value: Any) -> str:
    token = str(value or "").strip().lower()
    token = re.sub(r"[\s_-]+", " ", token)
    return ENTRY_FONT_ALIASES.get(token, DEFAULT_ENTRY_FONT)


def normalize_entry_font_size(value: Any) -> int:
    token = str(value if value is not None else "").strip().rstrip("%")
    try:
        percent = int(round(float(token)))
    except (TypeError, ValueError):
        return DEFAULT_ENTRY_FONT_SIZE
    return percent if percent in ENTRY_FONT_SIZE_OPTIONS else DEFAULT_ENTRY_FONT_SIZE


PDF_CONFIG: dict[str, Any] = {
    "page": {
        "width": 595.5,
        "height": 842.25,
    },
    "colors": {
        "text": "#a2792a",
        "accent": "#a2792a",
        "leader": "#cdbb97",
    },
    "fonts": {
        "cover": {
            "family": "Barlow Condensed",
            "regular": "cover_regular",
            "bold": "cover_bold",
        },
        "entry": {
            "family": DEFAULT_ENTRY_FONT,
            "regular": "entry_regular",
            "bold": "entry_bold",
            "boldItalic": "entry_bold_italic",
        },
    },
    "cover": {
        "title": {
            "text": "ePortfolio",
            "x": 60,
            "y": 650,
            "size": 76,
            "weight": "cover_bold",
            "centered": False,
            "maxWidth": 500,
        },
        "subject": {
            "x": 155.0,
            "y": 430,
            "size": 30,
            "weight": "cover_regular",
            "centered": False,
            "maxWidth": 398,
        },
        "info": {
            "x": 82,
            "nameY": 120,
            "yearY": 94,
            "classY": 68,
            "schoolY": 42,
            "nameSize": 18,
            "valueSize": 16,
            "nameWeight": "cover_bold",
            "valueWeight": "cover_regular",
            "titleCaseName": True,
            "maxWidth": 410,
        },
    },
    "topic": {
        "label": {
            "text": "Topic",
            "x": 60,
            "y": 650,
            "size": 14,
            "weight": "cover_bold",
            "maxWidth": 475,
        },
        "title": {
            "x": 60,
            "y": 560,
            "size": 64,
            "weight": "cover_bold",
            "maxWidth": 475,
        },
    },
    "entry": {
        "date": {
            "x": 60,
            "y": 785,
            "size": 17,
            "weight": "entry_regular",
            "syntheticItalicSkew": 0.22,
        },
        "topicProgress": {
            "y": 762,
            "size": 12,
            "weight": "entry_regular",
            "maxWidth": 475,
        },
        "headerRule": {
            "y": 738,
            "widthRatio": 0.4,
            "thickness": 1.2,
        },
        "text": {
            "x": 78,
            "y": 50,
            "width": 439.5,
            "height": 667,
            "padding": 12,
            "size": 12,
            "fontSizeScale": {
                "IBM Plex Mono": 0.85,
                "Outfit": 1.0,
                "Barlow Condensed": 1.0,
            },
            "lineSpacing": 1.4,
            "weight": "entry_regular",
            "justify": True,
            "bulletIndent": 14,
        },
        "media": {
            "x": 57.25,
            "y": 54,
            "width": 481,
            "height": 681,
        },
    },
    "toc": {
        "title": "Contents",
        "titleY": 770,
        "titleSize": 24,
        "x": 60,
        "width": 475,
        "top": 730,
        "bottom": 54,
        "sectionSize": 15,
        "sectionHeight": 32,
        "topicsLabel": "Topics:",
        "additionalDetailsLabel": "Additional Details:",
        "groupSize": 11,
        "entrySize": 10,
        "groupHeight": 26,
        "entryHeight": 17,
        "groupGap": 12,
        "sectionGap": 48,
        "indent": 16,
        "emptyText": "No entries yet.",
    },
    "pageNumber": {
        "y": 22,
        "size": 9,
    },
    "finalReview": {
        "filename": "final-review.md",
        "title": "Final Review",
    },
    "output": {
        "prefix": "ePortfolio",
        "filename": "ePortfolio-{date}.pdf",
    },
}

IMAGE_SUFFIXES = {
    ".png",
    ".jpg",
    ".jpeg",
    ".jpe",
    ".webp",
    ".gif",
    ".bmp",
    ".tif",
    ".tiff",
}

DEFAULT_LANGUAGE = "en"
PDF_LABELS: dict[str, dict[str, str]] = {
    "en": {
        "contents": "Contents",
        "topics": "Topics:",
        "additionalDetails": "Additional Details:",
        "otherEntries": "Other entries",
        "entries": "Entries",
        "emptyContents": "No entries yet.",
        "topicLabel": "Topic",
        "topicProgress": "Lesson {position}/{total} of the topic {topic}",
        "continued": "{label} (continued)",
        "finalReview": "Final Review",
        "media": "Media",
    },
    "de": {
        "contents": "Inhaltsverzeichnis",
        "topics": "Themen:",
        "additionalDetails": "Zusätzliche Details:",
        "otherEntries": "Weitere Einträge",
        "entries": "Einträge",
        "emptyContents": "Noch keine Einträge.",
        "topicLabel": "Thema",
        "topicProgress": "Stunde {position}/{total} des Themas {topic}",
        "continued": "{label} (Fortsetzung)",
        "finalReview": "Abschlussreflexion",
        "media": "Medien",
    },
}


def normalize_language(value: Any) -> str:
    token = str(value or "").strip().lower()
    if token in ("de", "deutsch", "german"):
        return "de"
    return DEFAULT_LANGUAGE


def _labels(language: str) -> dict[str, str]:
    return PDF_LABELS[normalize_language(language)]


FINAL_REVIEW_HEADING_PATTERN = re.compile(
    r"^#\s+(?:"
    + "|".join(
        re.escape(labels["finalReview"]) for labels in PDF_LABELS.values()
    )
    + r")\s*$",
    re.IGNORECASE,
)

FONT_FILE_CANDIDATES = {
    "cover_regular": (
        "BarlowCondensed-Regular.ttf",
        "BarlowCondensed-Medium.ttf",
        "BarlowCondensed.ttf",
        "BarlowCondensed-VariableFont_wght.ttf",
        "BarlowCondensed[wght].ttf",
    ),
    "cover_bold": (
        "BarlowCondensed-Bold.ttf",
        "BarlowCondensed-SemiBold.ttf",
        "BarlowCondensed-ExtraBold.ttf",
        "BarlowCondensed-VariableFont_wght.ttf",
        "BarlowCondensed[wght].ttf",
    ),
}

ENTRY_FONT_FILE_CANDIDATES = {
    "IBM Plex Mono": {
        "entry_regular": (
            "IBMPlexMono-Regular.ttf",
            "IBMPlexMono-Light.ttf",
        ),
        "entry_italic": ("IBMPlexMono-Italic.ttf",),
        "entry_bold": (
            "IBMPlexMono-Bold.ttf",
            "IBMPlexMono-SemiBold.ttf",
        ),
        "entry_bold_italic": (
            "IBMPlexMono-BoldItalic.ttf",
            "IBMPlexMono-SemiBoldItalic.ttf",
        ),
    },
    "Outfit": {
        "entry_regular": (
            "Outfit-Regular.ttf",
            "Outfit-VariableFont_wght.ttf",
            "Outfit[wght].ttf",
        ),
        "entry_italic": (
            "Outfit-Italic.ttf",
            "Outfit-Italic[wght].ttf",
        ),
        "entry_bold": (
            "Outfit-Bold.ttf",
            "Outfit-SemiBold.ttf",
            "Outfit-Black.ttf",
            "Outfit-VariableFont_wght.ttf",
            "Outfit[wght].ttf",
        ),
        "entry_bold_italic": (
            "Outfit-BoldItalic.ttf",
            "Outfit-BoldOblique.ttf",
            "Outfit-SemiBoldItalic.ttf",
            "Outfit-Italic.ttf",
        ),
    },
    "Barlow Condensed": {
        "entry_regular": (
            "BarlowCondensed-Regular.ttf",
            "BarlowCondensed-Medium.ttf",
            "BarlowCondensed.ttf",
            "BarlowCondensed-VariableFont_wght.ttf",
            "BarlowCondensed[wght].ttf",
        ),
        "entry_italic": (
            "BarlowCondensed-Italic.ttf",
            "BarlowCondensed-MediumItalic.ttf",
            "BarlowCondensed-LightItalic.ttf",
        ),
        "entry_bold": (
            "BarlowCondensed-Bold.ttf",
            "BarlowCondensed-SemiBold.ttf",
            "BarlowCondensed-ExtraBold.ttf",
            "BarlowCondensed-VariableFont_wght.ttf",
            "BarlowCondensed[wght].ttf",
        ),
        "entry_bold_italic": (
            "BarlowCondensed-BoldItalic.ttf",
            "BarlowCondensed-SemiBoldItalic.ttf",
            "BarlowCondensed-ExtraBoldItalic.ttf",
        ),
    },
}

FONT_FALLBACKS = {
    "cover_regular": "Helvetica",
    "cover_bold": "Helvetica-Bold",
    "entry_regular": "Helvetica",
    "entry_italic": "Helvetica-Oblique",
    "entry_bold": "Helvetica-Bold",
    "entry_bold_italic": "Helvetica-BoldOblique",
}

FONT_ALIASES = {
    "cover_regular": "EportfolioCoverRegular",
    "cover_bold": "EportfolioCoverBold",
    "entry_regular": "EportfolioEntryRegular",
    "entry_italic": "EportfolioEntryItalic",
    "entry_bold": "EportfolioEntryBold",
    "entry_bold_italic": "EportfolioEntryBoldItalic",
}

_ZIP_FONT_CACHE: dict[str, Path] | None = None
_SYNTHETIC_ITALIC_FONTS: set[str] = set()


class ExportError(RuntimeError):
    """A user-facing export problem."""


def _require_dependencies() -> None:
    if _REPORTLAB_ERROR is not None:
        raise ExportError(
            "ReportLab is missing. Install it with: "
            "python3 -m pip install --user -r scripts/requirements.txt"
        )
    if _PDF_ERROR is not None:
        raise ExportError(
            "pypdf is missing. Install it with: "
            "python3 -m pip install --user -r scripts/requirements.txt"
        )


def _plugin_dir() -> Path:
    return Path(__file__).resolve().parent.parent


def _bundled_font_dir() -> Path:
    return _plugin_dir() / "fonts"


def _font_directories() -> list[Path]:
    return [
        Path.home() / ".local/share/fonts",
        Path.home() / ".fonts",
        Path("/usr/local/share/fonts"),
        Path("/usr/share/fonts"),
    ]


def _find_font_in_directory(directory: Path, candidates: tuple[str, ...]) -> Path | None:
    if not directory.is_dir():
        return None
    for name in candidates:
        direct = directory / name
        if direct.is_file():
            return direct
    for name in candidates:
        for match in directory.rglob(name):
            if match.is_file():
                return match
    return None


def _zip_directories() -> list[Path]:
    plugin_dir = _plugin_dir()
    return [
        plugin_dir,
        plugin_dir / "fonts",
        Path.home() / "Downloads",
        Path.home() / "Downloads" / "Fonts",
    ]


def _collect_zip_fonts() -> dict[str, Path]:
    global _ZIP_FONT_CACHE
    if _ZIP_FONT_CACHE is not None:
        return _ZIP_FONT_CACHE

    cache: dict[str, Path] = {}
    temp_dir = Path(tempfile.mkdtemp(prefix="eportfolio-fonts-"))
    atexit.register(shutil.rmtree, str(temp_dir), ignore_errors=True)

    for directory in _zip_directories():
        if not directory.is_dir():
            continue
        for zip_path in sorted(directory.glob("*.zip")):
            try:
                with zipfile.ZipFile(zip_path) as archive:
                    for info in archive.infolist():
                        if info.is_dir():
                            continue
                        name = Path(info.filename).name
                        lower = name.lower()
                        if not lower.endswith((".ttf", ".otf")):
                            continue
                        if (
                            "barlow" not in lower
                            and "outfit" not in lower
                            and "plex" not in lower
                        ):
                            continue
                        if lower in cache:
                            continue
                        target = temp_dir / name
                        try:
                            with archive.open(info) as source, target.open("wb") as output:
                                shutil.copyfileobj(source, output)
                        except OSError:
                            continue
                        cache[lower] = target
            except (OSError, zipfile.BadZipFile):
                continue

    _ZIP_FONT_CACHE = cache
    return cache


def _font_family_and_style(weight: str, entry_font: str) -> tuple[str, str]:
    if weight.startswith("cover_"):
        family = str(PDF_CONFIG["fonts"]["cover"]["family"])
    else:
        family = entry_font

    styles = {
        "cover_regular": "Regular",
        "cover_bold": "Bold",
        "entry_regular": "Regular",
        "entry_italic": "Italic",
        "entry_bold": "Bold",
        "entry_bold_italic": "Bold Italic",
    }
    return family, styles.get(weight, "Regular")


def _system_font(family: str, style: str) -> Path | None:
    executable = shutil.which("fc-match")
    if executable is None:
        return None

    try:
        result = subprocess.run(
            [executable, "-f", "%{file}", f"{family}:style={style}"],
            capture_output=True,
            check=False,
            text=True,
            timeout=5,
        )
    except (OSError, subprocess.SubprocessError):
        return None

    candidate = Path(result.stdout.strip())
    if not candidate.is_file():
        return None

    family_token = family.lower().replace(" ", "")
    if family_token not in candidate.name.lower().replace(" ", ""):
        return None
    return candidate


def _find_font(weight: str, entry_font: str) -> Path | None:
    if weight.startswith("entry_"):
        family_candidates = ENTRY_FONT_FILE_CANDIDATES.get(
            entry_font, ENTRY_FONT_FILE_CANDIDATES[DEFAULT_ENTRY_FONT]
        )
        candidates = family_candidates[weight]
    else:
        candidates = FONT_FILE_CANDIDATES[weight]

    bundled = _find_font_in_directory(_bundled_font_dir(), candidates)
    if bundled is not None:
        return bundled

    zip_fonts = _collect_zip_fonts()
    for name in candidates:
        match = zip_fonts.get(name.lower())
        if match is not None:
            return match

    for directory in _font_directories():
        match = _find_font_in_directory(directory, candidates)
        if match is not None:
            return match

    family, style = _font_family_and_style(weight, entry_font)
    return _system_font(family, style)


def load_fonts(entry_font: str = DEFAULT_ENTRY_FONT) -> dict[str, str]:
    _require_dependencies()
    _SYNTHETIC_ITALIC_FONTS.clear()
    entry_font = normalize_entry_font(entry_font)
    fonts: dict[str, str] = {}
    for weight in FONT_ALIASES:
        path = _find_font(weight, entry_font)
        if path is not None:
            alias = FONT_ALIASES[weight]
            try:
                pdfmetrics.registerFont(TTFont(alias, str(path)))
                fonts[weight] = alias
                continue
            except Exception:
                pass

        synthetic_fallback = {
            "entry_italic": "entry_regular",
            "entry_bold_italic": "entry_bold",
        }.get(weight)
        if synthetic_fallback is not None:
            fallback_path = _find_font(synthetic_fallback, entry_font)
            if fallback_path is not None:
                alias = FONT_ALIASES[weight]
                try:
                    pdfmetrics.registerFont(TTFont(alias, str(fallback_path)))
                    fonts[weight] = alias
                    _SYNTHETIC_ITALIC_FONTS.add(alias)
                    continue
                except Exception:
                    pass

        fonts[weight] = FONT_FALLBACKS[weight]
    return fonts


def _string_width(text: str, font_name: str, size: float) -> float:
    return float(pdfmetrics.stringWidth(text, font_name, size))


def _fit_text_size(
    text: str,
    font_name: str,
    size: float,
    max_width: float,
    min_size: float = 6.0,
) -> float:
    if max_width <= 0 or text == "":
        return float(size)
    width = _string_width(text, font_name, float(size))
    if width <= max_width:
        return float(size)
    return max(float(min_size), float(size) * max_width / width)


def _ellipsize_text(text: str, font_name: str, size: float, max_width: float) -> str:
    if max_width <= 0 or _string_width(text, font_name, size) <= max_width + 0.01:
        return text
    suffix = "..."
    if _string_width(suffix, font_name, size) > max_width:
        return ""
    value = text
    while value and _string_width(value + suffix, font_name, size) > max_width:
        value = value[:-1]
    return value + suffix


def _draw_bounded_text(
    pdf: Any,
    text: str,
    x: float,
    y: float,
    max_width: float,
    font_name: str,
    size: float,
    color: Any,
    centered: bool = False,
) -> None:
    value = str(text or "")
    if value == "":
        return
    fitted_size = _fit_text_size(value, font_name, size, max_width)
    value = _ellipsize_text(value, font_name, fitted_size, max_width)
    if value == "":
        return
    pdf.setFillColor(color)
    pdf.setFont(font_name, fitted_size)
    if centered:
        pdf.drawCentredString(float(x) + float(max_width) / 2, float(y), value)
    else:
        pdf.drawString(float(x), float(y), value)


def _split_word(word: str, font_name: str, size: float, max_width: float) -> list[str]:
    if max_width <= 0:
        return [word]
    chunks: list[str] = []
    current = ""
    for character in word:
        candidate = current + character
        if current and _string_width(candidate, font_name, size) > max_width:
            chunks.append(current)
            current = character
        else:
            current = candidate
    if current:
        chunks.append(current)
    return chunks


def _wrap_paragraph(
    paragraph: str,
    font_name: str,
    size: float,
    max_width: float,
) -> list[str]:
    lines: list[str] = []
    current = ""
    for word in paragraph.split():
        candidate = word if current == "" else current + " " + word
        if _string_width(candidate, font_name, size) <= max_width:
            current = candidate
            continue

        if current != "":
            lines.append(current)
            current = ""

        if _string_width(word, font_name, size) <= max_width:
            current = word
            continue

        chunks = _split_word(word, font_name, size, max_width)
        if len(chunks) > 1:
            lines.extend(chunks[:-1])
        current = chunks[-1] if chunks else ""

    if current != "":
        lines.append(current)
    return lines


def wrap_justified_lines(
    text: str,
    font_name: str,
    size: float,
    max_width: float,
) -> list[tuple[str, bool]]:
    lines: list[tuple[str, bool]] = []
    normalized = str(text or "").replace("\r\n", "\n").replace("\r", "\n")
    for paragraph in normalized.split("\n"):
        if paragraph.strip() == "":
            lines.append(("", False))
            continue

        wrapped = _wrap_paragraph(paragraph, font_name, size, max_width)
        for index, line in enumerate(wrapped):
            lines.append((line, index < len(wrapped) - 1))

    while lines and lines[-1][0] == "":
        lines.pop()
    return lines


def wrap_text(text: str, font_name: str, size: float, max_width: float) -> list[str]:
    return [
        line
        for line, _justify in wrap_justified_lines(text, font_name, size, max_width)
    ]


@dataclass(frozen=True)
class RichRun:
    text: str
    bold: bool = False
    italic: bool = False


@dataclass(frozen=True)
class RichWord:
    runs: tuple[RichRun, ...]
    space: RichRun | None = None


@dataclass(frozen=True)
class MarkdownLine:
    words: tuple[RichWord, ...] = ()
    justify: bool = False
    bullet: bool = False
    indent: float = 0.0
    can_break_after: bool = False


@dataclass
class _InlineToken:
    kind: str
    text: str
    start: int
    end: int
    char: str = ""
    length: int = 0
    remaining: int = 0
    can_open: bool = False
    can_close: bool = False


_INLINE_WHITESPACE_PATTERN = re.compile(r"\s+|\S+")
_BULLET_LINE_PATTERN = re.compile(r"^([ \t]*)[-*+][ \t]+(.*)$")
_SENTENCE_END_PATTERN = re.compile(r"[.!?…][\"'”’»“«)\]]*$")


def _inline_tokens(text: str) -> list[_InlineToken]:
    tokens: list[_InlineToken] = []
    index = 0
    length = len(text)
    while index < length:
        char = text[index]
        if char == "\\" and index + 1 < length and text[index + 1] in "*_\\":
            tokens.append(_InlineToken("text", text[index + 1], index, index + 2))
            index += 2
            continue
        if char in "*_":
            end = index
            while end < length and text[end] == char:
                end += 1
            run_length = end - index
            prev_char = text[index - 1] if index > 0 else ""
            next_char = text[end] if end < length else ""
            prev_is_space = prev_char == "" or prev_char.isspace()
            next_is_space = next_char == "" or next_char.isspace()
            if char == "_":
                can_open = not next_is_space and not prev_char.isalnum()
                can_close = not prev_is_space and not next_char.isalnum()
            else:
                can_open = not next_is_space
                can_close = not prev_is_space
            tokens.append(
                _InlineToken(
                    "delim",
                    text[index:end],
                    index,
                    end,
                    char=char,
                    length=run_length,
                    remaining=run_length,
                    can_open=can_open,
                    can_close=can_close,
                )
            )
            index = end
            continue
        tokens.append(_InlineToken("text", char, index, index + 1))
        index += 1
    return tokens


def _match_inline_tokens(tokens: list[_InlineToken]) -> list[tuple[int, int, bool, bool]]:
    stack: list[_InlineToken] = []
    intervals: list[tuple[int, int, bool, bool]] = []
    for token in tokens:
        if token.kind != "delim":
            continue
        if token.can_close:
            while token.remaining > 0:
                opener_index = None
                for stack_index in range(len(stack) - 1, -1, -1):
                    opener = stack[stack_index]
                    if opener.char == token.char and opener.remaining > 0:
                        opener_index = stack_index
                        break
                if opener_index is None:
                    break
                opener = stack[opener_index]
                used = min(opener.remaining, token.remaining)
                bold = used >= 2
                italic = used % 2 == 1
                if opener.end < token.start and (bold or italic):
                    intervals.append((opener.end, token.start, bold, italic))
                opener.remaining -= used
                token.remaining -= used
                if opener.remaining <= 0:
                    del stack[opener_index]
        if token.remaining > 0 and token.can_open:
            stack.append(token)
    return intervals


def _parse_inline_markdown(text: str) -> tuple[RichRun, ...]:
    tokens = _inline_tokens(text)
    intervals = _match_inline_tokens(tokens)
    text_length = len(text)
    bold_delta = [0] * (text_length + 1)
    italic_delta = [0] * (text_length + 1)
    for start, end, bold, italic in intervals:
        if bold:
            bold_delta[start] += 1
            bold_delta[end] -= 1
        if italic:
            italic_delta[start] += 1
            italic_delta[end] -= 1

    bold_active = [False] * text_length
    italic_active = [False] * text_length
    bold_count = 0
    italic_count = 0
    for index in range(text_length):
        bold_count += bold_delta[index]
        italic_count += italic_delta[index]
        bold_active[index] = bold_count > 0
        italic_active[index] = italic_count > 0

    runs: list[RichRun] = []

    def append_run(piece: str, bold: bool, italic: bool) -> None:
        if piece == "":
            return
        if runs and runs[-1].bold == bold and runs[-1].italic == italic:
            previous = runs[-1]
            runs[-1] = RichRun(previous.text + piece, bold, italic)
        else:
            runs.append(RichRun(piece, bold, italic))

    for token in tokens:
        if token.kind == "text":
            position = token.start if token.start < text_length else 0
            append_run(
                token.text,
                bold_active[position] if text_length else False,
                italic_active[position] if text_length else False,
            )
        elif token.remaining > 0:
            position = token.start if token.start < text_length else 0
            append_run(
                token.char * token.remaining,
                bold_active[position] if text_length else False,
                italic_active[position] if text_length else False,
            )
    return tuple(runs)


def _merge_rich_runs(runs: tuple[RichRun, ...]) -> tuple[RichRun, ...]:
    merged: list[RichRun] = []
    for run in runs:
        if run.text == "":
            continue
        if merged and merged[-1].bold == run.bold and merged[-1].italic == run.italic:
            previous = merged[-1]
            merged[-1] = RichRun(previous.text + run.text, run.bold, run.italic)
        else:
            merged.append(run)
    return tuple(merged)


def _rich_words(runs: tuple[RichRun, ...]) -> list[RichWord]:
    words: list[RichWord] = []
    current_parts: list[RichRun] = []
    pending_space: RichRun | None = None
    for run in runs:
        for piece in _INLINE_WHITESPACE_PATTERN.findall(run.text):
            if piece.isspace():
                if current_parts:
                    words.append(RichWord(_merge_rich_runs(tuple(current_parts)), pending_space))
                    current_parts = []
                    pending_space = None
                if words:
                    pending_space = RichRun(" ", run.bold, run.italic)
            else:
                current_parts.append(RichRun(piece, run.bold, run.italic))
    if current_parts:
        words.append(RichWord(_merge_rich_runs(tuple(current_parts)), pending_space))
    return words


def _run_font_name(run: RichRun, fonts: dict[str, str]) -> str:
    if run.bold and run.italic:
        return fonts["entry_bold_italic"]
    if run.bold:
        return fonts["entry_bold"]
    if run.italic:
        return fonts.get("entry_italic", fonts["entry_regular"])
    return fonts["entry_regular"]


def _run_width(run: RichRun, fonts: dict[str, str], size: float) -> float:
    return _string_width(run.text, _run_font_name(run, fonts), size)


def _rich_word_width(word: RichWord, fonts: dict[str, str], size: float) -> float:
    return sum(_run_width(run, fonts, size) for run in word.runs)


def _split_rich_word(
    word: RichWord,
    fonts: dict[str, str],
    size: float,
    max_width: float,
) -> list[RichWord]:
    if max_width <= 0:
        return [word]
    chunks: list[RichWord] = []
    current: list[RichRun] = []
    current_width = 0.0

    def flush_current() -> None:
        nonlocal current, current_width
        if current:
            chunks.append(RichWord(_merge_rich_runs(tuple(current)), None))
            current = []
            current_width = 0.0

    for run in word.runs:
        font_name = _run_font_name(run, fonts)
        for char in run.text:
            char_width = _string_width(char, font_name, size)
            if current and current_width + char_width > max_width + 0.01:
                flush_current()
            current.append(RichRun(char, run.bold, run.italic))
            current_width += char_width
    flush_current()
    return chunks


def _wrap_rich_words(
    words: list[RichWord],
    fonts: dict[str, str],
    size: float,
    max_width: float,
    indent: float,
) -> list[list[RichWord]]:
    available = max(1.0, max_width - indent)
    lines: list[list[RichWord]] = []
    current: list[RichWord] = []
    current_width = 0.0
    default_space = _string_width(" ", fonts["entry_regular"], size)

    for word in words:
        if not word.runs:
            continue
        word_width = _rich_word_width(word, fonts, size)
        if current:
            space_width = (
                _run_width(word.space, fonts, size)
                if word.space is not None
                else default_space
            )
            if current_width + space_width + word_width <= available + 0.01:
                current.append(RichWord(word.runs, word.space))
                current_width += space_width + word_width
                continue
            lines.append(current)
            current = []
            current_width = 0.0
        if word_width <= available + 0.01:
            current = [RichWord(word.runs, None)]
            current_width = word_width
            continue
        chunks = _split_rich_word(word, fonts, size, available)
        if not chunks:
            continue
        for chunk in chunks[:-1]:
            lines.append([chunk])
        current = [chunks[-1]]
        current_width = _rich_word_width(chunks[-1], fonts, size)

    if current:
        lines.append(current)
    return lines


def _rich_words_end_sentence(words: list[RichWord]) -> bool:
    if not words:
        return False
    text = "".join(run.text for run in words[-1].runs)
    return bool(_SENTENCE_END_PATTERN.search(text))


def wrap_markdown_lines(
    text: str,
    fonts: dict[str, str],
    size: float,
    max_width: float,
    bullet_indent: float = 14.0,
    justify: bool = True,
) -> list[MarkdownLine]:
    lines: list[MarkdownLine] = []
    normalized = str(text or "").replace("\r\n", "\n").replace("\r", "\n")
    for raw_line in normalized.split("\n"):
        if raw_line.strip() == "":
            lines.append(MarkdownLine(can_break_after=True))
            continue
        bullet_match = _BULLET_LINE_PATTERN.match(raw_line)
        if bullet_match:
            leading = bullet_match.group(1).expandtabs(4)
            level = 1 + len(leading) // 2
            content = bullet_match.group(2)
            indent = bullet_indent * level
            bullet = True
        else:
            content = raw_line
            indent = 0.0
            bullet = False
        runs = _parse_inline_markdown(content)
        words = _rich_words(runs)
        wrapped = _wrap_rich_words(words, fonts, size, max_width, indent)
        if not wrapped:
            lines.append(MarkdownLine(can_break_after=True))
            continue
        for index, word_line in enumerate(wrapped):
            lines.append(
                MarkdownLine(
                    words=tuple(word_line),
                    justify=bool(justify) and index < len(wrapped) - 1,
                    bullet=bullet and index == 0,
                    indent=indent,
                    can_break_after=(
                        index == len(wrapped) - 1
                        or _rich_words_end_sentence(word_line)
                    ),
                )
            )
    while lines and not lines[-1].words:
        lines.pop()
    return lines


def _format_date(key: str) -> str:
    parsed = dt.date.fromisoformat(str(key))
    return f"{parsed.day:02d}.{parsed.month:02d}.{parsed.year:04d}"


def _load_settings(
    path: Path,
) -> tuple[dict[str, str], str, str, str, int, str]:
    try:
        raw = path.read_text(encoding="utf-8")
    except OSError as exc:
        raise ExportError(f"Settings file could not be read: {path} ({exc})") from exc

    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ExportError(f"Settings file is not valid JSON: {path}") from exc

    if not isinstance(data, dict):
        raise ExportError(f"Settings file must contain a JSON object: {path}")

    cover_data = data.get("cover")
    if not isinstance(cover_data, dict):
        cover_data = {}

    cover: dict[str, str] = {}
    for key in ("name", "school", "year", "class", "subject"):
        value = cover_data.get(key, data.get(key, ""))
        cover[key] = "" if value is None else str(value).strip()

    destination = str(data.get("destination", "") or "").strip()
    filename = str(data.get("filename", PDF_CONFIG["output"]["filename"]) or "").strip()
    entry_font = normalize_entry_font(
        data.get("entryFont", data.get("font", DEFAULT_ENTRY_FONT))
    )
    entry_font_size = normalize_entry_font_size(data.get("entryFontSize"))
    language = normalize_language(data.get("language"))
    return cover, destination, filename, entry_font, entry_font_size, language


def _load_tags(path: Path) -> tuple[list[str], list[str], dict[str, str]]:
    try:
        return load_tag_config(path)
    except EntryFormatError as exc:
        raise ExportError(str(exc)) from exc


def _split_entry_metadata(text: str) -> tuple[str, list[str], list[str]]:
    return split_entry_metadata_labels(text)


def _ensure_directory(path: Path, label: str) -> None:
    if path.is_symlink():
        raise ExportError(f"Refusing symlinked {label}: {path}")
    if path.exists():
        if not path.is_dir():
            raise ExportError(f"{label} is not a directory: {path}")
    else:
        try:
            path.mkdir(mode=0o700, parents=True, exist_ok=True)
        except OSError as exc:
            raise ExportError(f"{label} could not be created: {path} ({exc})") from exc
        if path.is_symlink() or not path.is_dir():
            raise ExportError(f"{label} is not a directory: {path}")
    try:
        os.chmod(path, 0o700)
    except OSError as exc:
        raise ExportError(f"{label} permissions could not be secured: {path} ({exc})") from exc


def _load_entries(
    entries_dir: Path,
    renames: dict[str, str] | None = None,
) -> list[dict[str, Any]]:
    if not entries_dir.exists():
        raise ExportError(f"Entries directory does not exist: {entries_dir}")
    if entries_dir.is_symlink():
        raise ExportError(f"Entries directory is a symlink: {entries_dir}")
    if not entries_dir.is_dir():
        raise ExportError(f"Entries path is not a directory: {entries_dir}")

    entries: list[dict[str, Any]] = []
    seen_dates: set[str] = set()
    for path in sorted(entries_dir.glob("*.md"), key=lambda item: item.name):
        try:
            dt.date.fromisoformat(path.stem)
        except ValueError:
            continue
        if path.stem in seen_dates:
            continue
        seen_dates.add(path.stem)
        if path.is_symlink():
            raise ExportError(f"Entry is a symlink: {path}")
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError as exc:
            raise ExportError(f"Entry is not UTF-8: {path}") from exc
        except OSError as exc:
            raise ExportError(f"Entry could not be read: {path} ({exc})") from exc
        body, topic_labels, detail_labels = _split_entry_metadata(text)
        if renames:
            topic_labels = [
                renames.get(label.casefold(), label) for label in topic_labels
            ]
            detail_labels = [
                renames.get(label.casefold(), label) for label in detail_labels
            ]
        topics = {label.casefold() for label in topic_labels}
        details = {label.casefold() for label in detail_labels}
        entries.append(
            {
                "date": path.stem,
                "text": body,
                "topics": topics,
                "topic_labels": {label.casefold(): label for label in topic_labels},
                "tags": topics | details,
            }
        )
    return entries


def _load_final_review(entries_dir: Path) -> dict[str, str] | None:
    path = entries_dir / str(PDF_CONFIG["finalReview"]["filename"])
    if not path.exists():
        return None
    if path.is_symlink():
        raise ExportError(f"Final review is a symlink: {path}")
    if not path.is_file():
        raise ExportError(f"Final review path is not a file: {path}")
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError as exc:
        raise ExportError(f"Final review is not UTF-8: {path}") from exc
    except OSError as exc:
        raise ExportError(f"Final review could not be read: {path} ({exc})") from exc

    lines = text.lstrip("\ufeff").replace("\r\n", "\n").replace("\r", "\n").split("\n")
    index = 0
    while index < len(lines) and lines[index].strip() == "":
        index += 1
    if index < len(lines) and FINAL_REVIEW_HEADING_PATTERN.match(lines[index].strip()):
        index += 1
    body = "\n".join(lines[index:]).strip("\n")
    if body.strip() == "":
        return None
    return {"text": body}


def _media_page_count(path: Path) -> int:
    try:
        reader = PdfReader(str(path))
        return len(reader.pages)
    except Exception as exc:
        raise ExportError(f"Media PDF could not be read: {path} ({exc})") from exc


def _load_media(media_dir: Path) -> dict[str, list[dict[str, Any]]]:
    media: dict[str, list[dict[str, Any]]] = {}
    if not media_dir.exists():
        return media
    if not media_dir.is_dir():
        raise ExportError(f"Media path is not a directory: {media_dir}")

    for date_dir in sorted(media_dir.iterdir(), key=lambda item: item.name):
        if not date_dir.is_dir():
            continue
        try:
            dt.date.fromisoformat(date_dir.name)
        except ValueError:
            continue

        items: list[dict[str, Any]] = []
        for path in sorted(date_dir.iterdir(), key=lambda item: item.name):
            if not path.is_file() or path.name.startswith("."):
                continue
            suffix = path.suffix.lower()
            if suffix == ".pdf":
                page_count = _media_page_count(path)
                if page_count > 0:
                    items.append({"kind": "pdf", "path": path, "pages": page_count})
                continue
            if suffix in IMAGE_SUFFIXES:
                items.append({"kind": "image", "path": path, "pages": 1})
                continue
            raise ExportError(f"Unsupported media file: {path}")

        if items:
            media[date_dir.name] = items
    return media


def _media_box() -> tuple[float, float, float, float]:
    config = PDF_CONFIG["entry"]["media"]
    return (
        float(config["x"]),
        float(config["y"]),
        float(config["width"]),
        float(config["height"]),
    )


def _draw_media_image(pdf: Any, path: Path) -> None:
    x, y, width, height = _media_box()
    try:
        image = ImageReader(str(path))
        pdf.drawImage(
            image,
            x,
            y,
            width,
            height,
            preserveAspectRatio=True,
            anchor="c",
            mask="auto",
        )
    except Exception as exc:
        raise ExportError(f"Media image could not be read: {path} ({exc})") from exc


def _template_has_cover_title(reader: Any) -> bool:
    try:
        text = reader.pages[0].extract_text() or ""
    except Exception:
        return False
    return "eportfolio" in str(text).lower()


def _draw_cover(
    pdf: Any,
    cover: dict[str, str],
    fonts: dict[str, str],
    draw_title: bool,
) -> None:
    config = PDF_CONFIG["cover"]
    page_config = PDF_CONFIG["page"]
    text_color = HexColor(PDF_CONFIG["colors"]["text"])
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    page_center = float(page_config["width"]) / 2

    title = config["title"]
    title_max_width = float(title.get("maxWidth", 500))
    title_x = float(title["x"])
    if title.get("centered", False):
        title_x = page_center - title_max_width / 2
    if draw_title:
        _draw_bounded_text(
            pdf,
            str(title["text"]),
            title_x,
            float(title["y"]),
            title_max_width,
            fonts[title["weight"]],
            float(title["size"]),
            accent,
            centered=bool(title.get("centered", False)),
        )

    subject = config["subject"]
    if cover.get("subject", "") != "":
        max_width = float(subject.get("maxWidth", 460))
        subject_x = title_x if draw_title else float(subject.get("x", title_x))
        if subject.get("centered", False):
            subject_x = page_center - max_width / 2
        _draw_bounded_text(
            pdf,
            cover["subject"],
            subject_x,
            float(subject["y"]),
            max_width,
            fonts[subject["weight"]],
            float(subject["size"]),
            text_color,
            centered=bool(subject.get("centered", False)),
        )

    info = config["info"]
    max_width = float(info.get("maxWidth", 410))
    name_text = cover.get("name", "")
    if info.get("titleCaseName", False):
        name_text = name_text.title()
    elif info.get("uppercaseName", False):
        name_text = name_text.upper()
    _draw_bounded_text(
        pdf,
        name_text,
        float(info["x"]),
        float(info["nameY"]),
        max_width,
        fonts[info["nameWeight"]],
        float(info["nameSize"]),
        text_color,
    )

    for field, y_key in (
        ("year", "yearY"),
        ("class", "classY"),
        ("school", "schoolY"),
    ):
        value = cover.get(field, "")
        if value == "":
            continue
        _draw_bounded_text(
            pdf,
            value,
            float(info["x"]),
            float(info[y_key]),
            max_width,
            fonts[info["valueWeight"]],
            float(info["valueSize"]),
            text_color,
        )


def _draw_topic_page(
    pdf: Any,
    topic: str,
    fonts: dict[str, str],
    label_text: str = "Topic",
) -> None:
    config = PDF_CONFIG["topic"]
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    text_color = HexColor(PDF_CONFIG["colors"]["text"])
    label = config["label"]
    title = config["title"]
    _draw_bounded_text(
        pdf,
        str(label_text),
        float(label["x"]),
        float(label["y"]),
        float(label["maxWidth"]),
        fonts[str(label["weight"])],
        float(label["size"]),
        accent,
    )
    _draw_bounded_text(
        pdf,
        str(topic or ""),
        float(title["x"]),
        float(title["y"]),
        float(title["maxWidth"]),
        fonts[str(title["weight"])],
        float(title["size"]),
        text_color,
    )


def _topic_by_date(
    entries_by_date: dict[str, dict[str, Any]],
    topic_labels: list[str],
) -> dict[str, str]:
    configured = [(label, label.casefold()) for label in topic_labels]
    topics: dict[str, str] = {}
    for date_key in sorted(entries_by_date):
        checked = set(entries_by_date[date_key].get("topics", set()))
        topic = next((label for label, key in configured if key in checked), None)
        if topic is None and checked:
            key = sorted(checked)[0]
            labels = entries_by_date[date_key].get("topic_labels", {})
            topic = str(labels.get(key, key)) if isinstance(labels, dict) else key
        if topic is not None:
            topics[date_key] = topic
    return topics


def _build_tag_progress(
    topic_by_date: dict[str, str],
    labels: dict[str, str] | None = None,
) -> dict[str, str]:
    labels = labels or _labels(DEFAULT_LANGUAGE)
    template = str(labels["topicProgress"])
    totals: dict[str, int] = {}
    for topic in topic_by_date.values():
        totals[topic] = totals.get(topic, 0) + 1

    positions: dict[str, int] = {}
    progress: dict[str, str] = {}
    for date_key in sorted(topic_by_date):
        topic = topic_by_date[date_key]
        positions[topic] = positions.get(topic, 0) + 1
        progress[date_key] = template.format(
            position=positions[topic],
            total=totals[topic],
            topic=topic,
        )
    return progress


def _draw_date_header(pdf: Any, text: str, fonts: dict[str, str]) -> None:
    date_config = PDF_CONFIG["entry"]["date"]
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    date_y = float(date_config["y"])
    pdf.setFillColor(accent)
    date_font = fonts[date_config["weight"]]
    pdf.setFont(date_font, float(date_config["size"]))
    if date_font in _SYNTHETIC_ITALIC_FONTS:
        skew = float(date_config.get("syntheticItalicSkew", 0.22))
        pdf.saveState()
        pdf.transform(1, 0, skew, 1, -skew * date_y, 0)
        pdf.drawString(float(date_config["x"]), date_y, text)
        pdf.restoreState()
    else:
        pdf.drawString(float(date_config["x"]), date_y, text)


def _draw_topic_progress(pdf: Any, text: str, fonts: dict[str, str]) -> None:
    config = PDF_CONFIG["entry"]["topicProgress"]
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    _draw_bounded_text(
        pdf,
        text,
        float(PDF_CONFIG["entry"]["date"]["x"]),
        float(config["y"]),
        float(config["maxWidth"]),
        fonts[str(config["weight"])],
        float(config["size"]),
        accent,
    )


def _draw_entry_rule(pdf: Any) -> None:
    config = PDF_CONFIG["entry"]["headerRule"]
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    x = float(PDF_CONFIG["entry"]["date"]["x"])
    width = float(PDF_CONFIG["page"]["width"]) * float(config["widthRatio"])
    y = float(config["y"])
    pdf.saveState()
    pdf.setStrokeColor(accent)
    pdf.setLineWidth(float(config["thickness"]))
    pdf.line(x, y, x + width, y)
    pdf.restoreState()


def _draw_text_line(
    pdf: Any,
    text: str,
    x: float,
    baseline: float,
    max_width: float,
    font_name: str,
    size: float,
    justify: bool,
) -> None:
    if text == "":
        return
    words = text.split()
    if not justify or len(words) < 2:
        pdf.drawString(x, baseline, text)
        return

    widths = [_string_width(word, font_name, size) for word in words]
    space_width = _string_width(" ", font_name, size)
    natural_width = sum(widths) + space_width * (len(words) - 1)
    extra = max_width - natural_width
    if extra <= 0.01:
        pdf.drawString(x, baseline, text)
        return

    gap = space_width + extra / (len(words) - 1)
    cursor = x
    for word, word_width in zip(words, widths):
        pdf.drawString(cursor, baseline, word)
        cursor += word_width + gap


def _synthetic_italic_skew() -> float:
    return float(PDF_CONFIG["entry"]["date"].get("syntheticItalicSkew", 0.22))


def _draw_rich_line(
    pdf: Any,
    line: MarkdownLine,
    x: float,
    baseline: float,
    max_width: float,
    fonts: dict[str, str],
    size: float,
    justify: bool,
) -> None:
    words = line.words
    if not words:
        return

    word_widths = [_rich_word_width(word, fonts, size) for word in words]
    default_space = _string_width(" ", fonts["entry_regular"], size)
    space_widths = [0.0]
    for word in words[1:]:
        space_widths.append(
            _run_width(word.space, fonts, size) if word.space is not None else default_space
        )

    extra = 0.0
    if justify and len(words) > 1:
        natural_width = sum(word_widths) + sum(space_widths)
        if max_width - natural_width > 0.01:
            extra = (max_width - natural_width) / (len(words) - 1)

    cursor = x
    for index, word in enumerate(words):
        if index > 0:
            cursor += space_widths[index] + extra
        for run in word.runs:
            font_name = _run_font_name(run, fonts)
            width = _string_width(run.text, font_name, size)
            if run.text:
                pdf.setFont(font_name, size)
                if font_name in _SYNTHETIC_ITALIC_FONTS:
                    skew = _synthetic_italic_skew()
                    pdf.saveState()
                    pdf.transform(1, 0, skew, 1, -skew * baseline, 0)
                    pdf.drawString(cursor, baseline, run.text)
                    pdf.restoreState()
                else:
                    pdf.drawString(cursor, baseline, run.text)
            cursor += width


def _draw_bullet(
    pdf: Any,
    x: float,
    baseline: float,
    fonts: dict[str, str],
    size: float,
    slot_width: float,
) -> None:
    glyph = "•"
    font_name = fonts["entry_regular"]
    pdf.setFont(font_name, size)
    glyph_width = _string_width(glyph, font_name, size)
    offset = max(0.0, (slot_width - glyph_width) / 2)
    pdf.drawString(x + offset, baseline, glyph)


def _entry_text_size(
    entry_font: str,
    entry_font_size: int = DEFAULT_ENTRY_FONT_SIZE,
) -> float:
    text_config = PDF_CONFIG["entry"]["text"]
    scales = text_config.get("fontSizeScale", {})
    font_scale = float(scales.get(normalize_entry_font(entry_font), 1.0))
    selected_scale = normalize_entry_font_size(entry_font_size) / 100.0
    return float(text_config["size"]) * font_scale * selected_scale


def _draw_entry_page(
    pdf: Any,
    lines: list[MarkdownLine | str | tuple[str, bool]],
    header_text: str,
    fonts: dict[str, str],
    entry_font: str = DEFAULT_ENTRY_FONT,
    entry_font_size: int = DEFAULT_ENTRY_FONT_SIZE,
    subtitle_text: str = "",
) -> None:
    config = PDF_CONFIG["entry"]
    text_color = HexColor(PDF_CONFIG["colors"]["text"])

    _draw_date_header(pdf, header_text, fonts)
    if subtitle_text:
        _draw_topic_progress(pdf, subtitle_text, fonts)
    _draw_entry_rule(pdf)

    text_config = config["text"]
    padding = float(text_config["padding"])
    size = _entry_text_size(entry_font, entry_font_size)
    leading = size * float(text_config["lineSpacing"])
    top = float(text_config["y"]) + float(text_config["height"]) - padding
    line_width = float(text_config["width"]) - 2 * padding
    font_name = fonts[text_config["weight"]]
    justify = bool(text_config.get("justify", False))
    bullet_indent = float(text_config.get("bulletIndent", 14))
    text_x = float(text_config["x"]) + padding

    pdf.setFillColor(text_color)
    pdf.setFont(font_name, size)
    for index, item in enumerate(lines):
        baseline = top - size - index * leading
        if baseline < float(text_config["y"]) + padding:
            break
        if isinstance(item, MarkdownLine):
            if item.bullet:
                _draw_bullet(
                    pdf,
                    text_x + item.indent - bullet_indent,
                    baseline,
                    fonts,
                    size,
                    bullet_indent,
                )
            _draw_rich_line(
                pdf,
                item,
                text_x + item.indent,
                baseline,
                max(1.0, line_width - item.indent),
                fonts,
                size,
                justify and item.justify,
            )
            continue
        if isinstance(item, tuple):
            line, line_justify = item
        else:
            line, line_justify = item, False
        _draw_text_line(
            pdf,
            str(line),
            text_x,
            baseline,
            line_width,
            font_name,
            size,
            justify and bool(line_justify),
        )


def _can_break_page_after(item: Any) -> bool:
    if not isinstance(item, MarkdownLine):
        return True
    return not item.words or item.can_break_after


def _paginate(lines: list[Any], capacity: int) -> list[list[Any]]:
    if not lines:
        return [[]]
    pages: list[list[Any]] = []
    start = 0
    total = len(lines)
    while start < total:
        end = min(start + capacity, total)
        if end < total:
            candidate = end
            while candidate > start and not _can_break_page_after(
                lines[candidate - 1]
            ):
                candidate -= 1
            if candidate > start:
                end = candidate
        pages.append(lines[start:end])
        start = end
    return pages


def _draw_page_number(pdf: Any, page_number: int, fonts: dict[str, str]) -> None:
    config = PDF_CONFIG["pageNumber"]
    page_config = PDF_CONFIG["page"]
    pdf.setFillColor(HexColor(PDF_CONFIG["colors"]["text"]))
    pdf.setFont(fonts["entry_regular"], float(config["size"]))
    pdf.drawCentredString(
        float(page_config["width"]) / 2,
        float(config["y"]),
        str(page_number),
    )


def _finish_page(pdf: Any, page_number: int, fonts: dict[str, str]) -> None:
    _draw_page_number(pdf, page_number, fonts)
    pdf.showPage()


def _build_content_plan(
    dates: list[str],
    entries_by_date: dict[str, dict[str, Any]],
    media_by_date: dict[str, list[dict[str, Any]]],
    fonts: dict[str, str],
    entry_font: str = DEFAULT_ENTRY_FONT,
    entry_font_size: int = DEFAULT_ENTRY_FONT_SIZE,
    topic_by_date: dict[str, str] | None = None,
) -> list[dict[str, Any]]:
    text_config = PDF_CONFIG["entry"]["text"]
    size = _entry_text_size(entry_font, entry_font_size)
    leading = size * float(text_config["lineSpacing"])
    capacity = max(
        1,
        int(
            (float(text_config["height"]) - 2 * float(text_config["padding"]))
            // leading
        ),
    )

    plan: list[dict[str, Any]] = []
    previous_topic = ""
    for date_key in dates:
        entry = entries_by_date.get(date_key)
        if entry is not None:
            lines = wrap_markdown_lines(
                entry["text"],
                fonts,
                size,
                float(text_config["width"]) - 2 * float(text_config["padding"]),
                float(text_config.get("bulletIndent", 14)),
                bool(text_config.get("justify", False)),
            )
            text_pages = _paginate(lines, capacity)
        else:
            text_pages = []
        items = media_by_date.get(date_key, [])
        media_count = sum(int(item["pages"]) for item in items)
        unit: dict[str, Any] = {
            "date": date_key,
            "text_pages": text_pages,
            "media": items,
            "media_count": media_count,
        }
        if topic_by_date is not None:
            topic = topic_by_date.get(date_key)
            if topic and topic.casefold() != previous_topic.casefold():
                unit["topic"] = topic
                previous_topic = topic
        plan.append(unit)
    return plan


def _build_toc_groups(
    dates: list[str],
    entries_by_date: dict[str, dict[str, Any]],
    topics: list[str],
    details: list[str],
    labels: dict[str, str] | None = None,
) -> list[dict[str, Any]]:
    labels = labels or _labels(DEFAULT_LANGUAGE)
    configured_keys = {label.casefold() for label in topics + details}
    groups: list[dict[str, Any]] = []

    def tagged_groups(labels: list[str]) -> list[dict[str, Any]]:
        built: list[dict[str, Any]] = []
        for label in labels:
            key = label.casefold()
            members = [
                date_key
                for date_key in dates
                if date_key in entries_by_date
                and key in entries_by_date[date_key]["tags"]
            ]
            if members:
                built.append({"kind": "group", "label": label, "dates": members})
        return built

    topic_groups = tagged_groups(topics)
    detail_groups = tagged_groups(details)
    if topic_groups:
        groups.append(
            {
                "kind": "section",
                "label": str(labels["topics"]),
            }
        )
        groups.extend(topic_groups)
    if detail_groups:
        groups.append(
            {
                "kind": "section",
                "label": str(labels["additionalDetails"]),
            }
        )
        groups.extend(detail_groups)

    untagged = [
        date_key
        for date_key in dates
        if date_key not in entries_by_date
        or not (entries_by_date[date_key]["tags"] & configured_keys)
    ]
    if untagged:
        label = (
            str(labels["otherEntries"])
            if topic_groups or detail_groups
            else str(labels["entries"])
        )
        groups.append({"kind": "group", "label": label, "dates": untagged})
    return groups


def _paginate_toc(
    groups: list[dict[str, Any]],
    has_final_review: bool,
    labels: dict[str, str] | None = None,
) -> list[list[dict[str, Any]]]:
    labels = labels or _labels(DEFAULT_LANGUAGE)
    config = PDF_CONFIG["toc"]
    top = float(config["top"])
    bottom = float(config["bottom"])
    section_size = float(config["sectionSize"])
    section_height = float(config["sectionHeight"])
    group_size = float(config["groupSize"])
    entry_size = float(config["entrySize"])
    group_height = float(config["groupHeight"])
    entry_height = float(config["entryHeight"])
    group_gap = float(config["groupGap"])
    section_gap = float(config["sectionGap"])

    pages: list[list[dict[str, Any]]] = [[]]
    cursor = top

    for group in groups:
        if group.get("kind") == "section":
            gap = section_gap if pages[-1] else 0.0
            if (
                pages[-1]
                and cursor
                - gap
                - section_height
                - group_height
                - entry_height
                < bottom
            ):
                pages.append([])
                cursor = top
                gap = 0.0
            cursor -= gap
            pages[-1].append(
                {
                    "kind": "section",
                    "label": group["label"],
                    "baseline": cursor - section_size,
                }
            )
            cursor -= section_height
            continue

        group_dates = group["dates"]
        if not group_dates:
            continue
        previous_kind = pages[-1][-1].get("kind") if pages[-1] else ""
        gap = 0.0 if not pages[-1] or previous_kind == "section" else group_gap
        if pages[-1] and cursor - gap - group_height - entry_height < bottom:
            pages.append([])
            cursor = top
            gap = 0.0
        cursor -= gap
        pages[-1].append(
            {
                "kind": "group",
                "label": group["label"],
                "baseline": cursor - group_size,
            }
        )
        cursor -= group_height

        for date_key in group_dates:
            if cursor - entry_height < bottom:
                pages.append([])
                cursor = top
                pages[-1].append(
                    {
                        "kind": "group",
                        "label": str(labels["continued"]).format(
                            label=group["label"]
                        ),
                        "baseline": cursor - group_size,
                    }
                )
                cursor -= group_height
            pages[-1].append(
                {
                    "kind": "entry",
                    "label": _format_date(date_key),
                    "target": date_key,
                    "baseline": cursor - entry_size,
                }
            )
            cursor -= entry_height

    if has_final_review:
        gap = group_gap if pages[-1] else 0.0
        if pages[-1] and cursor - gap - entry_height < bottom:
            pages.append([])
            cursor = top
            gap = 0.0
        cursor -= gap
        pages[-1].append(
            {
                "kind": "final",
                "label": str(labels["finalReview"]),
                "target": "__final_review__",
                "baseline": cursor - entry_size,
            }
        )
        cursor -= entry_height

    return pages


def _draw_toc_page(
    pdf: Any,
    items: list[dict[str, Any]],
    page_index: int,
    page_total: int,
    page_map: dict[str, int],
    fonts: dict[str, str],
    links: list[dict[str, Any]],
    overlay_page_index: int,
    labels: dict[str, str] | None = None,
) -> None:
    labels = labels or _labels(DEFAULT_LANGUAGE)
    config = PDF_CONFIG["toc"]
    text_color = HexColor(PDF_CONFIG["colors"]["text"])
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    leader_color = HexColor(PDF_CONFIG["colors"]["leader"])
    title = str(labels["contents"])
    if page_total > 1:
        title += f" ({page_index}/{page_total})"

    pdf.setFillColor(accent)
    pdf.setFont(fonts["entry_bold"], float(config["titleSize"]))
    pdf.drawString(
        float(config["x"]),
        float(config["titleY"]),
        title,
    )

    if not items:
        pdf.setFillColor(text_color)
        pdf.setFont(fonts["entry_regular"], float(config["entrySize"]))
        pdf.drawString(
            float(config["x"]),
            float(config["top"]) - float(config["entrySize"]),
            str(labels["emptyContents"]),
        )
        return

    for item in items:
        baseline = float(item["baseline"])
        if item["kind"] == "section":
            pdf.setFillColor(accent)
            pdf.setFont(fonts["entry_bold"], float(config["sectionSize"]))
            pdf.drawString(float(config["x"]), baseline, str(item["label"]))
            continue
        if item["kind"] == "group":
            pdf.setFillColor(accent)
            pdf.setFont(fonts["entry_bold"], float(config["groupSize"]))
            pdf.drawString(float(config["x"]), baseline, str(item["label"]))
            continue

        target = str(item["target"])
        page_number = page_map.get(target)
        if page_number is None:
            continue

        label_x = float(config["x"]) + float(config["indent"])
        page_x = float(config["x"]) + float(config["width"])
        label = str(item["label"])
        final_item = item["kind"] == "final"
        font_name = fonts["entry_bold"] if final_item else fonts["entry_regular"]
        size = float(config["entrySize"])

        pdf.setFillColor(text_color)
        pdf.setFont(font_name, size)
        pdf.drawString(label_x, baseline, label)

        page_text = str(page_number)
        label_width = _string_width(label, font_name, size)
        page_width = _string_width(page_text, font_name, size)
        leader_start = label_x + label_width + 6
        leader_end = page_x - page_width - 6
        if leader_end > leader_start:
            pdf.setStrokeColor(leader_color)
            pdf.setLineWidth(0.45)
            pdf.setDash(1, 2)
            pdf.line(
                leader_start,
                baseline + size * 0.28,
                leader_end,
                baseline + size * 0.28,
            )
            pdf.setDash()

        pdf.setFillColor(text_color)
        pdf.setFont(font_name, size)
        pdf.drawRightString(page_x, baseline, page_text)
        links.append(
            {
                "page_index": overlay_page_index,
                "target_page_index": page_number - 1,
                "rect": (
                    label_x - 2,
                    baseline - 4,
                    page_x + 2,
                    baseline + size + 4,
                ),
            }
        )


def _build_overlay(
    cover: dict[str, str],
    entries_by_date: dict[str, dict[str, Any]],
    media_by_date: dict[str, list[dict[str, Any]]],
    final_review: dict[str, str] | None,
    topics: list[str],
    details: list[str],
    fonts: dict[str, str],
    draw_title: bool,
    entry_font: str = DEFAULT_ENTRY_FONT,
    entry_font_size: int = DEFAULT_ENTRY_FONT_SIZE,
    language: str = DEFAULT_LANGUAGE,
) -> tuple[bytes, list[dict[str, Any] | None], list[dict[str, Any]]]:
    labels = _labels(language)
    page_config = PDF_CONFIG["page"]
    text_config = PDF_CONFIG["entry"]["text"]
    size = _entry_text_size(entry_font, entry_font_size)
    leading = size * float(text_config["lineSpacing"])
    capacity = max(
        1,
        int(
            (float(text_config["height"]) - 2 * float(text_config["padding"]))
            // leading
        ),
    )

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
        labels,
    )
    toc_pages = _paginate_toc(toc_groups, final_review is not None, labels)
    tag_progress = _build_tag_progress(topic_by_date, labels)

    final_review_pages: list[list[MarkdownLine]] = []
    if final_review is not None:
        final_lines = wrap_markdown_lines(
            final_review["text"],
            fonts,
            size,
            float(text_config["width"]) - 2 * float(text_config["padding"]),
            float(text_config.get("bulletIndent", 14)),
            bool(text_config.get("justify", False)),
        )
        final_review_pages = _paginate(final_lines, capacity)

    toc_page_count = len(toc_pages)
    next_page = 1 + toc_page_count + 1
    page_map: dict[str, int] = {}
    for unit in content_plan:
        if unit.get("topic"):
            next_page += 1
        if unit["text_pages"] or unit["media_count"]:
            page_map[unit["date"]] = next_page
        next_page += len(unit["text_pages"]) + int(unit["media_count"])
    if final_review_pages:
        page_map["__final_review__"] = next_page
        next_page += len(final_review_pages)
    total_pages = next_page - 1

    buffer = io.BytesIO()
    pdf = canvas.Canvas(
        buffer,
        pagesize=(float(page_config["width"]), float(page_config["height"])),
    )
    pdf.setTitle("ePortfolio")

    links: list[dict[str, Any]] = []
    media_pages: list[dict[str, Any] | None] = []
    page_number = 1

    _draw_cover(pdf, cover, fonts, draw_title)
    _finish_page(pdf, page_number, fonts)
    media_pages.append(None)
    page_number += 1

    for toc_index, toc_items in enumerate(toc_pages, start=1):
        _draw_toc_page(
            pdf,
            toc_items,
            toc_index,
            toc_page_count,
            page_map,
            fonts,
            links,
            page_number - 1,
            labels,
        )
        _finish_page(pdf, page_number, fonts)
        media_pages.append(None)
        page_number += 1

    for unit in content_plan:
        date_key = unit["date"]
        if unit.get("topic"):
            _draw_topic_page(
                pdf,
                str(unit["topic"]),
                fonts,
                labels["topicLabel"],
            )
            _finish_page(pdf, page_number, fonts)
            media_pages.append(None)
            page_number += 1
        text_pages = unit["text_pages"]
        text_total = len(text_pages)
        for page_index, page_lines in enumerate(text_pages):
            header = _format_date(date_key)
            if text_total > 1:
                header += f" ({page_index + 1}/{text_total})"
            _draw_entry_page(
                pdf,
                page_lines,
                header,
                fonts,
                entry_font,
                entry_font_size,
                tag_progress.get(date_key, ""),
            )
            _finish_page(pdf, page_number, fonts)
            media_pages.append(None)
            page_number += 1

        items = unit["media"]
        media_total = int(unit["media_count"])
        media_index = 0
        for item in items:
            stream_count = int(item["pages"])
            for source_page in range(stream_count):
                media_index += 1
                header = labels["media"] + " " + _format_date(date_key)
                if media_total > 1:
                    header += f" ({media_index}/{media_total})"
                _draw_date_header(pdf, header, fonts)
                if item["kind"] == "image":
                    _draw_media_image(pdf, Path(item["path"]))
                    media_pages.append(None)
                else:
                    media_pages.append(
                        {
                            "kind": "pdf",
                            "path": Path(item["path"]),
                            "page_index": source_page,
                        }
                    )
                _finish_page(pdf, page_number, fonts)
                page_number += 1

    final_total = len(final_review_pages)
    for page_index, page_lines in enumerate(final_review_pages):
        header = str(labels["finalReview"])
        if final_total > 1:
            header += f" ({page_index + 1}/{final_total})"
        _draw_entry_page(
            pdf,
            page_lines,
            header,
            fonts,
            entry_font,
            entry_font_size,
        )
        _finish_page(pdf, page_number, fonts)
        media_pages.append(None)
        page_number += 1

    pdf.save()
    if page_number - 1 != total_pages:
        raise ExportError("The generated PDF page count is inconsistent.")
    return buffer.getvalue(), media_pages, links


def _draw_pdf_backdrop(page: Any, x: float, y: float, width: float, height: float) -> None:
    if ContentStream is None or FloatObject is None:
        raise ExportError("pypdf content streams do not support media backdrops.")
    content = page.get_contents()
    if content is None:
        content = ContentStream(None, page.pdf)
    content.operations.extend(
        [
            ([], b"q"),
            ([FloatObject(1), FloatObject(1), FloatObject(1)], b"rg"),
            (
                [
                    FloatObject(x),
                    FloatObject(y),
                    FloatObject(width),
                    FloatObject(height),
                ],
                b"re",
            ),
            ([], b"f"),
            ([], b"Q"),
        ]
    )
    page.replace_contents(content)


def _merge_template(
    template_path: Path,
    overlay_bytes: bytes,
    output_path: Path,
    media_pages: list[dict[str, Any] | None] | None = None,
    links: list[dict[str, Any]] | None = None,
) -> None:
    try:
        template_bytes = template_path.read_bytes()
    except OSError as exc:
        raise ExportError(f"PDF template could not be read: {exc}") from exc

    reader = PdfReader(io.BytesIO(template_bytes))
    if len(reader.pages) < 2:
        raise ExportError("The PDF template needs at least two pages.")

    overlay = PdfReader(io.BytesIO(overlay_bytes))
    if len(overlay.pages) < 1:
        raise ExportError("The PDF overlay could not be created.")

    writer = PdfWriter()
    writer.add_page(reader.pages[0])
    for _ in range(1, len(overlay.pages)):
        page_reader = PdfReader(io.BytesIO(template_bytes))
        writer.add_page(page_reader.pages[1])

    for index, overlay_page in enumerate(overlay.pages):
        writer.pages[index].merge_page(overlay_page)

    if media_pages is not None and len(media_pages) != len(overlay.pages):
        raise ExportError("The PDF media map does not match the overlay page count.")

    for index, media in enumerate(media_pages or []):
        if media is None:
            continue
        if Transformation is None:
            raise ExportError("pypdf does not support PDF media pages.")
        try:
            source_reader = PdfReader(str(media["path"]))
            source_page = source_reader.pages[int(media["page_index"])]
            if int(source_page.get("/Rotate", 0) or 0) % 360 != 0 and hasattr(
                source_page, "transfer_rotation_to_content"
            ):
                rotation_writer = PdfWriter()
                rotation_writer.add_page(source_page)
                source_page = rotation_writer.pages[0]
                source_page.transfer_rotation_to_content()
        except Exception as exc:
            raise ExportError(f"Media PDF could not be read: {media['path']} ({exc})") from exc

        box = source_page.mediabox
        source_width = float(box.width)
        source_height = float(box.height)
        if source_width <= 0 or source_height <= 0:
            continue

        x, y, width, height = _media_box()
        scale = min(width / source_width, height / source_height)
        scaled_width = source_width * scale
        scaled_height = source_height * scale
        backdrop_x = x + (width - scaled_width) / 2
        backdrop_y = y + (height - scaled_height) / 2
        target_x = backdrop_x - float(box.left) * scale
        target_y = backdrop_y - float(box.bottom) * scale
        _draw_pdf_backdrop(
            writer.pages[index],
            backdrop_x,
            backdrop_y,
            scaled_width,
            scaled_height,
        )
        transform = Transformation().scale(scale).translate(target_x, target_y)
        writer.pages[index].merge_transformed_page(source_page, transform, over=True)

    if len(writer.pages) != len(overlay.pages):
        raise ExportError("The PDF merge produced an unexpected page count.")

    if links:
        if Link is None:
            raise ExportError("pypdf link annotation support is missing.")
        for link in links:
            page_index = int(link["page_index"])
            target_page_index = int(link["target_page_index"])
            if not 0 <= page_index < len(writer.pages):
                raise ExportError("A table of contents link points to an invalid page.")
            if not 0 <= target_page_index < len(writer.pages):
                raise ExportError("A table of contents link target is invalid.")
            writer.add_annotation(
                page_index,
                Link(
                    rect=tuple(link["rect"]),
                    border=(0, 0, 0),
                    target_page_index=target_page_index,
                ),
            )

    output_path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary_name = tempfile.mkstemp(
        prefix=".eportfolio-",
        suffix=".pdf.tmp",
        dir=output_path.parent,
    )
    temporary = Path(temporary_name)
    try:
        with os.fdopen(fd, "wb") as handle:
            fd = -1
            os.fchmod(handle.fileno(), 0o600)
            writer.write(handle)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, output_path)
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


def _resolve_output_filename(raw: str, today: dt.date | None = None) -> str:
    day = today or dt.date.today()
    value = str(raw or "").strip() or str(PDF_CONFIG["output"]["filename"])
    value = value.replace("{date}", day.isoformat())
    name = Path(value).name.strip()
    if name in ("", ".", ".."):
        name = f"{PDF_CONFIG['output']['prefix']}-{day.isoformat()}.pdf"
    if not name.lower().endswith(".pdf"):
        name += ".pdf"
    return name


def _resolve_destination(raw: str) -> Path:
    candidates = [raw, "~/Documents"]
    for candidate in candidates:
        value = str(candidate or "").strip()
        if value == "":
            continue
        path = Path(os.path.expanduser(value))
        try:
            path.mkdir(parents=True, exist_ok=True)
        except OSError:
            continue
        if path.is_dir() and os.access(path, os.W_OK):
            return path
    raise ExportError("No writable export directory was found.")


def export_portfolio(
    settings_path: Path,
    entries_dir: Path,
    template_path: Path,
    output_path: Path | None = None,
    media_dir: Path | None = None,
    tags_path: Path | None = None,
) -> Path:
    _require_dependencies()

    settings_path = Path(settings_path).expanduser()
    entries_dir = Path(entries_dir).expanduser()
    template_path = Path(template_path).expanduser()
    if media_dir is None:
        media_dir = entries_dir / "media"
    else:
        media_dir = Path(media_dir).expanduser()
    if tags_path is None:
        tags_path = entries_dir.parent / "tags.json"
    else:
        tags_path = Path(tags_path).expanduser()

    if not template_path.is_file():
        raise ExportError(f"PDF template is missing: {template_path}")

    _ensure_directory(entries_dir.parent, "portfolio state directory")
    _ensure_directory(entries_dir, "entries directory")
    _ensure_directory(media_dir, "media directory")

    (
        cover,
        destination,
        filename_setting,
        entry_font,
        entry_font_size,
        language,
    ) = _load_settings(settings_path)
    topics, details, renames = _load_tags(tags_path)
    entries = _load_entries(entries_dir, renames)
    entries_by_date = {entry["date"]: entry for entry in entries}
    media_by_date = _load_media(media_dir)
    final_review = _load_final_review(entries_dir)
    fonts = load_fonts(entry_font)

    try:
        reader = PdfReader(str(template_path))
    except Exception as exc:
        raise ExportError(f"PDF template could not be read: {exc}") from exc

    if len(reader.pages) < 2:
        raise ExportError("The PDF template needs at least two pages.")

    overlay, media_pages, links = _build_overlay(
        cover,
        entries_by_date,
        media_by_date,
        final_review,
        topics,
        details,
        fonts,
        draw_title=not _template_has_cover_title(reader),
        entry_font=entry_font,
        entry_font_size=entry_font_size,
        language=language,
    )

    if output_path is None:
        target_dir = _resolve_destination(destination)
        output_path = target_dir / _resolve_output_filename(filename_setting)
    else:
        output_path = Path(output_path).expanduser()
        output_path.parent.mkdir(parents=True, exist_ok=True)

    _merge_template(template_path, overlay, output_path, media_pages, links)
    return output_path


def _default_template_path() -> Path:
    return _plugin_dir() / "ePortfolioTemplate.pdf"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Export the ePortfolio as PDF.")
    parser.add_argument("--settings", required=True, help="Path to the state settings.json")
    parser.add_argument("--entries-dir", required=True, help="Directory containing entries/YYYY-MM-DD.md files")
    parser.add_argument("--media-dir", default="", help="Directory containing media/YYYY-MM-DD folders")
    parser.add_argument("--tags", default="", help="Path to the state tags.json")
    parser.add_argument("--template", default=str(_default_template_path()), help="Path to the PDF template")
    parser.add_argument("--output", default="", help="Optional explicit output PDF path")
    args = parser.parse_args(argv)

    try:
        output = export_portfolio(
            settings_path=Path(args.settings),
            entries_dir=Path(args.entries_dir),
            template_path=Path(args.template),
            output_path=Path(args.output) if args.output else None,
            media_dir=Path(args.media_dir) if args.media_dir else None,
            tags_path=Path(args.tags) if args.tags else None,
        )
    except ExportError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    except Exception as exc:
        print(f"PDF export failed: {exc}", file=sys.stderr)
        return 1

    print(output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
