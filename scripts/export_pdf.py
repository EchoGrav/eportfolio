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
from pathlib import Path
from typing import Any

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
except ImportError:
    try:
        from PyPDF2 import PdfReader, PdfWriter, Transformation  # type: ignore[no-redef]
    except ImportError as exc:
        PdfReader = None  # type: ignore[assignment]
        PdfWriter = None  # type: ignore[assignment]
        Transformation = None  # type: ignore[assignment]
        Link = None  # type: ignore[assignment]
        _PDF_ERROR = exc
    else:
        _PDF_ERROR = None
        Link = None  # type: ignore[assignment]
else:
    _PDF_ERROR = None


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
            "family": "Outfit",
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
            "y": 430,
            "size": 30,
            "weight": "cover_regular",
            "centered": True,
            "maxWidth": 460,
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
            "uppercaseName": True,
            "maxWidth": 410,
        },
    },
    "entry": {
        "date": {
            "x": 60,
            "y": 785,
            "size": 17,
            "weight": "entry_bold_italic",
            "syntheticItalicSkew": 0.22,
        },
        "text": {
            "x": 78,
            "y": 50,
            "width": 481,
            "height": 697,
            "padding": 12,
            "size": 12,
            "lineSpacing": 1.4,
            "weight": "entry_regular",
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
        "groupSize": 11,
        "entrySize": 10,
        "groupHeight": 26,
        "entryHeight": 17,
        "groupGap": 12,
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

DATE_HEADING_PATTERN = re.compile(
    r"^#\s+(?:\d{1,2}\.\d{1,2}\.\d{4}|\d{4}-\d{2}-\d{2})\s*$"
)
TAG_HEADING_PATTERN = re.compile(r"^##\s+Tags\s*$", re.IGNORECASE)
TAG_SECTION_PATTERN = re.compile(r"^###\s+(Primary|Secondary)\s*$", re.IGNORECASE)
TAG_CHECKBOX_PATTERN = re.compile(r"^[-*]\s+\[([ xX])\]\s+(.+?)\s*$")
SEPARATOR_PATTERN = re.compile(r"^-{3,}\s*$")
FINAL_REVIEW_HEADING_PATTERN = re.compile(
    rf"^#\s+{re.escape(str(PDF_CONFIG['finalReview']['title']))}\s*$",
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
    "entry_regular": (
        "Outfit-Regular.ttf",
        "Outfit-VariableFont_wght.ttf",
        "Outfit[wght].ttf",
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
}

FONT_FALLBACKS = {
    "cover_regular": "Helvetica",
    "cover_bold": "Helvetica-Bold",
    "entry_regular": "Helvetica",
    "entry_bold": "Helvetica-Bold",
    "entry_bold_italic": "Helvetica-BoldOblique",
}

FONT_ALIASES = {
    "cover_regular": "EportfolioCoverRegular",
    "cover_bold": "EportfolioCoverBold",
    "entry_regular": "EportfolioEntryRegular",
    "entry_bold": "EportfolioEntryBold",
    "entry_bold_italic": "EportfolioEntryBoldItalic",
}

_ZIP_FONT_CACHE: dict[str, Path] | None = None
_SYNTHETIC_DATE_ITALIC = False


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
                        if "barlow" not in lower and "outfit" not in lower:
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


def _font_family_and_style(weight: str) -> tuple[str, str]:
    if weight.startswith("cover_"):
        family = str(PDF_CONFIG["fonts"]["cover"]["family"])
    else:
        family = str(PDF_CONFIG["fonts"]["entry"]["family"])

    styles = {
        "cover_regular": "Regular",
        "cover_bold": "Bold",
        "entry_regular": "Regular",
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


def _find_font(weight: str) -> Path | None:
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

    family, style = _font_family_and_style(weight)
    return _system_font(family, style)


def load_fonts() -> dict[str, str]:
    global _SYNTHETIC_DATE_ITALIC
    _require_dependencies()
    _SYNTHETIC_DATE_ITALIC = False
    fonts: dict[str, str] = {}
    for weight in FONT_ALIASES:
        path = _find_font(weight)
        if path is not None:
            alias = FONT_ALIASES[weight]
            try:
                pdfmetrics.registerFont(TTFont(alias, str(path)))
                fonts[weight] = alias
                continue
            except Exception:
                pass

        if weight == "entry_bold_italic":
            bold_path = _find_font("entry_bold")
            if bold_path is not None:
                alias = FONT_ALIASES[weight]
                try:
                    pdfmetrics.registerFont(TTFont(alias, str(bold_path)))
                    fonts[weight] = alias
                    _SYNTHETIC_DATE_ITALIC = True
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


def wrap_text(text: str, font_name: str, size: float, max_width: float) -> list[str]:
    lines: list[str] = []
    normalized = str(text or "").replace("\r\n", "\n").replace("\r", "\n")
    for paragraph in normalized.split("\n"):
        if paragraph.strip() == "":
            lines.append("")
            continue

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

    while lines and lines[-1] == "":
        lines.pop()
    return lines


def _format_date(key: str) -> str:
    parsed = dt.date.fromisoformat(str(key))
    return f"{parsed.day:02d}.{parsed.month:02d}.{parsed.year:04d}"


def _load_settings(path: Path) -> tuple[dict[str, str], str, str]:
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
    return cover, destination, filename


def _normalize_tag_labels(values: Any) -> list[str]:
    if isinstance(values, str):
        values = [values]
    if not isinstance(values, list):
        return []
    labels: list[str] = []
    seen: set[str] = set()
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
        raise ExportError(f"Tags file is a symlink: {path}")
    if not path.is_file():
        raise ExportError(f"Tags path is not a file: {path}")
    try:
        raw = path.read_text(encoding="utf-8")
        if raw.strip() == "":
            return [], []
        data = json.loads(raw)
    except (OSError, ValueError) as exc:
        raise ExportError(f"Tags file could not be read: {path} ({exc})") from exc
    if not isinstance(data, dict):
        raise ExportError(f"Tags file must contain a JSON object: {path}")

    primary = _normalize_tag_labels(data.get("primary"))
    secondary = _normalize_tag_labels(data.get("secondary"))
    primary_keys = {label.casefold() for label in primary}
    secondary = [label for label in secondary if label.casefold() not in primary_keys]
    return primary, secondary


def _split_entry_metadata(text: str) -> tuple[str, set[str], set[str]]:
    normalized = text.lstrip("\ufeff").replace("\r\n", "\n").replace("\r", "\n")
    lines = normalized.split("\n")
    index = 0
    while index < len(lines) and lines[index].strip() == "":
        index += 1

    saw_date = False
    if index < len(lines) and DATE_HEADING_PATTERN.match(lines[index].strip()):
        saw_date = True
        index += 1
        while index < len(lines) and lines[index].strip() == "":
            index += 1

    primary: set[str] = set()
    secondary: set[str] = set()
    saw_tags = False
    if index < len(lines) and TAG_HEADING_PATTERN.match(lines[index].strip()):
        saw_tags = True
        index += 1
        section = ""
        while index < len(lines):
            stripped = lines[index].strip()
            if stripped == "":
                next_index = index + 1
                while next_index < len(lines) and lines[next_index].strip() == "":
                    next_index += 1
                if next_index < len(lines) and TAG_SECTION_PATTERN.match(lines[next_index].strip()):
                    index = next_index
                    continue
                break
            section_match = TAG_SECTION_PATTERN.match(stripped)
            if section_match:
                section = section_match.group(1).lower()
                index += 1
                continue
            if stripped.startswith("#"):
                break
            checkbox_match = TAG_CHECKBOX_PATTERN.match(stripped)
            if checkbox_match:
                if checkbox_match.group(1).lower() == "x":
                    label = checkbox_match.group(2).strip().casefold()
                    if section == "primary":
                        primary.add(label)
                    elif section == "secondary":
                        secondary.add(label)
                index += 1
                continue
            break
        while index < len(lines) and lines[index].strip() == "":
            index += 1

    if (saw_date or saw_tags) and index < len(lines) and SEPARATOR_PATTERN.match(lines[index].strip()):
        index += 1
        while index < len(lines) and lines[index].strip() == "":
            index += 1

    body = "\n".join(lines[index:]).strip("\n")
    return body, primary, secondary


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


def _load_entries(entries_dir: Path) -> list[dict[str, Any]]:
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
        body, primary_tags, secondary_tags = _split_entry_metadata(text)
        entries.append(
            {
                "date": path.stem,
                "text": body,
                "tags": primary_tags | secondary_tags,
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
    if draw_title:
        max_width = float(title.get("maxWidth", 500))
        title_x = float(title["x"])
        if title.get("centered", False):
            title_x = page_center - max_width / 2
        _draw_bounded_text(
            pdf,
            str(title["text"]),
            title_x,
            float(title["y"]),
            max_width,
            fonts[title["weight"]],
            float(title["size"]),
            accent,
            centered=bool(title.get("centered", False)),
        )

    subject = config["subject"]
    if cover.get("subject", "") != "":
        max_width = float(subject.get("maxWidth", 460))
        subject_x = float(subject.get("x", 0))
        if subject.get("centered", True):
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
            centered=bool(subject.get("centered", True)),
        )

    info = config["info"]
    max_width = float(info.get("maxWidth", 410))
    name_text = cover.get("name", "")
    if info.get("uppercaseName", False):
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


def _draw_date_header(pdf: Any, text: str, fonts: dict[str, str]) -> None:
    date_config = PDF_CONFIG["entry"]["date"]
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    date_y = float(date_config["y"])
    pdf.setFillColor(accent)
    pdf.setFont(fonts[date_config["weight"]], float(date_config["size"]))
    if _SYNTHETIC_DATE_ITALIC:
        skew = float(date_config.get("syntheticItalicSkew", 0.22))
        pdf.saveState()
        pdf.transform(1, 0, skew, 1, -skew * date_y, 0)
        pdf.drawString(float(date_config["x"]), date_y, text)
        pdf.restoreState()
    else:
        pdf.drawString(float(date_config["x"]), date_y, text)


def _draw_entry_page(
    pdf: Any,
    lines: list[str],
    header_text: str,
    fonts: dict[str, str],
) -> None:
    config = PDF_CONFIG["entry"]
    text_color = HexColor(PDF_CONFIG["colors"]["text"])

    _draw_date_header(pdf, header_text, fonts)

    text_config = config["text"]
    padding = float(text_config["padding"])
    size = float(text_config["size"])
    leading = size * float(text_config["lineSpacing"])
    top = float(text_config["y"]) + float(text_config["height"]) - padding

    pdf.setFillColor(text_color)
    pdf.setFont(fonts[text_config["weight"]], size)
    for index, line in enumerate(lines):
        baseline = top - size - index * leading
        if baseline < float(text_config["y"]) + padding:
            break
        pdf.drawString(float(text_config["x"]) + padding, baseline, line)


def _paginate(lines: list[str], capacity: int) -> list[list[str]]:
    if not lines:
        return [[]]
    return [lines[index:index + capacity] for index in range(0, len(lines), capacity)]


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
) -> list[dict[str, Any]]:
    text_config = PDF_CONFIG["entry"]["text"]
    size = float(text_config["size"])
    leading = size * float(text_config["lineSpacing"])
    capacity = max(
        1,
        int(
            (float(text_config["height"]) - 2 * float(text_config["padding"]))
            // leading
        ),
    )

    plan: list[dict[str, Any]] = []
    for date_key in dates:
        entry = entries_by_date.get(date_key)
        if entry is not None:
            lines = wrap_text(
                entry["text"],
                fonts[text_config["weight"]],
                size,
                float(text_config["width"]) - 2 * float(text_config["padding"]),
            )
            text_pages = _paginate(lines, capacity)
        else:
            text_pages = []
        items = media_by_date.get(date_key, [])
        media_count = sum(int(item["pages"]) for item in items)
        plan.append(
            {
                "date": date_key,
                "text_pages": text_pages,
                "media": items,
                "media_count": media_count,
            }
        )
    return plan


def _build_toc_groups(
    dates: list[str],
    entries_by_date: dict[str, dict[str, Any]],
    primary_tags: list[str],
    secondary_tags: list[str],
) -> list[dict[str, Any]]:
    groups: list[dict[str, Any]] = []
    configured_keys: set[str] = set()
    for label in primary_tags + secondary_tags:
        key = label.casefold()
        configured_keys.add(key)
        members = [
            date_key
            for date_key in dates
            if date_key in entries_by_date
            and key in entries_by_date[date_key]["tags"]
        ]
        if members:
            groups.append({"label": label, "dates": members})

    untagged = [
        date_key
        for date_key in dates
        if date_key not in entries_by_date
        or not (entries_by_date[date_key]["tags"] & configured_keys)
    ]
    if untagged:
        label = "Other entries" if groups else "Entries"
        groups.append({"label": label, "dates": untagged})
    return groups


def _paginate_toc(
    groups: list[dict[str, Any]],
    has_final_review: bool,
) -> list[list[dict[str, Any]]]:
    config = PDF_CONFIG["toc"]
    top = float(config["top"])
    bottom = float(config["bottom"])
    group_size = float(config["groupSize"])
    entry_size = float(config["entrySize"])
    group_height = float(config["groupHeight"])
    entry_height = float(config["entryHeight"])
    group_gap = float(config["groupGap"])

    pages: list[list[dict[str, Any]]] = [[]]
    cursor = top

    for group in groups:
        group_dates = group["dates"]
        if not group_dates:
            continue
        gap = group_gap if pages[-1] else 0.0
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
                        "label": str(group["label"]) + " (continued)",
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
                "label": str(PDF_CONFIG["finalReview"]["title"]),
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
) -> None:
    config = PDF_CONFIG["toc"]
    text_color = HexColor(PDF_CONFIG["colors"]["text"])
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    leader_color = HexColor(PDF_CONFIG["colors"]["leader"])
    title = str(config["title"])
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
            str(config["emptyText"]),
        )
        return

    for item in items:
        baseline = float(item["baseline"])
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
    primary_tags: list[str],
    secondary_tags: list[str],
    fonts: dict[str, str],
    draw_title: bool,
) -> tuple[bytes, list[dict[str, Any] | None], list[dict[str, Any]]]:
    page_config = PDF_CONFIG["page"]
    text_config = PDF_CONFIG["entry"]["text"]
    size = float(text_config["size"])
    leading = size * float(text_config["lineSpacing"])
    capacity = max(
        1,
        int(
            (float(text_config["height"]) - 2 * float(text_config["padding"]))
            // leading
        ),
    )

    dates = sorted(set(entries_by_date) | set(media_by_date))
    content_plan = _build_content_plan(
        dates,
        entries_by_date,
        media_by_date,
        fonts,
    )
    toc_groups = _build_toc_groups(
        dates,
        entries_by_date,
        primary_tags,
        secondary_tags,
    )
    toc_pages = _paginate_toc(toc_groups, final_review is not None)

    final_review_pages: list[list[str]] = []
    if final_review is not None:
        final_lines = wrap_text(
            final_review["text"],
            fonts[text_config["weight"]],
            size,
            float(text_config["width"]) - 2 * float(text_config["padding"]),
        )
        final_review_pages = _paginate(final_lines, capacity)

    toc_page_count = len(toc_pages)
    next_page = 1 + toc_page_count + 1
    page_map: dict[str, int] = {}
    for unit in content_plan:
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
        )
        _finish_page(pdf, page_number, fonts)
        media_pages.append(None)
        page_number += 1

    for unit in content_plan:
        date_key = unit["date"]
        text_pages = unit["text_pages"]
        text_total = len(text_pages)
        for page_index, page_lines in enumerate(text_pages):
            header = _format_date(date_key)
            if text_total > 1:
                header += f" ({page_index + 1}/{text_total})"
            _draw_entry_page(pdf, page_lines, header, fonts)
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
                header = "Media " + _format_date(date_key)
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
        header = str(PDF_CONFIG["finalReview"]["title"])
        if final_total > 1:
            header += f" ({page_index + 1}/{final_total})"
        _draw_entry_page(pdf, page_lines, header, fonts)
        _finish_page(pdf, page_number, fonts)
        media_pages.append(None)
        page_number += 1

    pdf.save()
    if page_number - 1 != total_pages:
        raise ExportError("The generated PDF page count is inconsistent.")
    return buffer.getvalue(), media_pages, links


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
        target_x = x + (width - source_width * scale) / 2 - float(box.left) * scale
        target_y = y + (height - source_height * scale) / 2 - float(box.bottom) * scale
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

    cover, destination, filename_setting = _load_settings(settings_path)
    primary_tags, secondary_tags = _load_tags(tags_path)
    entries = _load_entries(entries_dir)
    entries_by_date = {entry["date"]: entry for entry in entries}
    media_by_date = _load_media(media_dir)
    final_review = _load_final_review(entries_dir)
    fonts = load_fonts()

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
        primary_tags,
        secondary_tags,
        fonts,
        draw_title=not _template_has_cover_title(reader),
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
