#!/usr/bin/env python3
"""Build the ePortfolio PDF from the bundled template and markdown entries."""

from __future__ import annotations

import argparse
import atexit
import datetime as dt
import io
import json
import os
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
except ImportError:
    try:
        from PyPDF2 import PdfReader, PdfWriter, Transformation  # type: ignore[no-redef]
    except ImportError as exc:
        PdfReader = None  # type: ignore[assignment]
        PdfWriter = None  # type: ignore[assignment]
        Transformation = None  # type: ignore[assignment]
        _PDF_ERROR = exc
    else:
        _PDF_ERROR = None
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


def _load_entries(entries_dir: Path) -> list[dict[str, str]]:
    if not entries_dir.exists():
        raise ExportError(f"Entries directory does not exist: {entries_dir}")
    if not entries_dir.is_dir():
        raise ExportError(f"Entries path is not a directory: {entries_dir}")

    entries: list[dict[str, str]] = []
    seen_dates: set[str] = set()
    for path in sorted(entries_dir.glob("*.md"), key=lambda item: item.name):
        try:
            dt.date.fromisoformat(path.stem)
        except ValueError:
            continue
        if path.stem in seen_dates:
            continue
        seen_dates.add(path.stem)
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError as exc:
            raise ExportError(f"Entry is not UTF-8: {path}") from exc
        except OSError as exc:
            raise ExportError(f"Entry could not be read: {path} ({exc})") from exc
        entries.append({"date": path.stem, "text": text})
    return entries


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


def _build_overlay(
    cover: dict[str, str],
    entries_by_date: dict[str, dict[str, str]],
    media_by_date: dict[str, list[dict[str, Any]]],
    fonts: dict[str, str],
    draw_title: bool,
) -> tuple[bytes, list[dict[str, Any] | None]]:
    page_config = PDF_CONFIG["page"]
    text_config = PDF_CONFIG["entry"]["text"]
    size = float(text_config["size"])
    leading = size * float(text_config["lineSpacing"])
    capacity = max(1, int((float(text_config["height"]) - 2 * float(text_config["padding"])) // leading))

    buffer = io.BytesIO()
    pdf = canvas.Canvas(
        buffer,
        pagesize=(float(page_config["width"]), float(page_config["height"])),
    )
    pdf.setTitle("ePortfolio")

    _draw_cover(pdf, cover, fonts, draw_title)
    pdf.showPage()

    media_pages: list[dict[str, Any] | None] = [None]
    dates = sorted(set(entries_by_date) | set(media_by_date))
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
            text_total = len(text_pages)
            for page_index, page_lines in enumerate(text_pages):
                header = _format_date(date_key)
                if text_total > 1:
                    header += f" ({page_index + 1}/{text_total})"
                _draw_entry_page(pdf, page_lines, header, fonts)
                media_pages.append(None)
                pdf.showPage()

        items = media_by_date.get(date_key, [])
        media_total = sum(int(item["pages"]) for item in items)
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
                pdf.showPage()

    pdf.save()
    return buffer.getvalue(), media_pages


def _merge_template(
    template_path: Path,
    overlay_bytes: bytes,
    output_path: Path,
    media_pages: list[dict[str, Any] | None] | None = None,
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
) -> Path:
    _require_dependencies()

    settings_path = Path(settings_path).expanduser()
    entries_dir = Path(entries_dir).expanduser()
    template_path = Path(template_path).expanduser()
    if media_dir is None:
        media_dir = entries_dir / "media"
    else:
        media_dir = Path(media_dir).expanduser()

    if not template_path.is_file():
        raise ExportError(f"PDF template is missing: {template_path}")

    cover, destination, filename_setting = _load_settings(settings_path)
    entries = _load_entries(entries_dir)
    entries_by_date = {entry["date"]: entry for entry in entries}
    media_by_date = _load_media(media_dir)
    fonts = load_fonts()

    try:
        reader = PdfReader(str(template_path))
    except Exception as exc:
        raise ExportError(f"PDF template could not be read: {exc}") from exc

    if len(reader.pages) < 2:
        raise ExportError("The PDF template needs at least two pages.")

    overlay, media_pages = _build_overlay(
        cover,
        entries_by_date,
        media_by_date,
        fonts,
        draw_title=not _template_has_cover_title(reader),
    )

    if output_path is None:
        target_dir = _resolve_destination(destination)
        output_path = target_dir / _resolve_output_filename(filename_setting)
    else:
        output_path = Path(output_path).expanduser()
        output_path.parent.mkdir(parents=True, exist_ok=True)

    _merge_template(template_path, overlay, output_path, media_pages)
    return output_path


def _default_template_path() -> Path:
    return _plugin_dir() / "ePortfolioTemplate.pdf"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Export the ePortfolio as PDF.")
    parser.add_argument("--settings", required=True, help="Path to the state settings.json")
    parser.add_argument("--entries-dir", required=True, help="Directory containing entries/YYYY-MM-DD.md files")
    parser.add_argument("--media-dir", default="", help="Directory containing media/YYYY-MM-DD folders")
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
