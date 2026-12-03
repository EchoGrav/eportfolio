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
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont
    from reportlab.pdfgen import canvas
except ImportError as exc:
    HexColor = None  # type: ignore[assignment]
    pdfmetrics = None  # type: ignore[assignment]
    TTFont = None  # type: ignore[assignment]
    canvas = None  # type: ignore[assignment]
    _REPORTLAB_ERROR = exc
else:
    _REPORTLAB_ERROR = None

try:
    from pypdf import PdfReader, PdfWriter
except ImportError:
    try:
        from PyPDF2 import PdfReader, PdfWriter  # type: ignore[no-redef]
    except ImportError as exc:
        PdfReader = None  # type: ignore[assignment]
        PdfWriter = None  # type: ignore[assignment]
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
        },
        "subject": {
            "y": 430,
            "size": 30,
            "weight": "cover_regular",
            "centered": True,
        },
        "info": {
            "x": 82,
            "nameY": 120,
            "yearY": 94,
            "classY": 68,
            "nameSize": 18,
            "valueSize": 16,
            "nameWeight": "cover_bold",
            "valueWeight": "cover_regular",
            "uppercaseName": True,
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
            "y": 74,
            "width": 481,
            "height": 673,
            "padding": 12,
            "size": 12,
            "lineSpacing": 1.4,
            "weight": "entry_regular",
        },
    },
    "output": {
        "prefix": "ePortfolio",
    },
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


def _load_settings(path: Path) -> tuple[dict[str, str], str]:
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
    return cover, destination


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
        pdf.setFillColor(accent)
        pdf.setFont(fonts[title["weight"]], title["size"])
        if title.get("centered", False):
            pdf.drawCentredString(page_center, title["y"], title["text"])
        else:
            pdf.drawString(title["x"], title["y"], title["text"])

    subject = config["subject"]
    if cover.get("subject", "") != "":
        pdf.setFillColor(text_color)
        pdf.setFont(fonts[subject["weight"]], subject["size"])
        if subject.get("centered", True):
            pdf.drawCentredString(page_center, subject["y"], cover["subject"])
        else:
            pdf.drawString(subject["x"], subject["y"], cover["subject"])

    info = config["info"]
    name_text = cover.get("name", "")
    if info.get("uppercaseName", False):
        name_text = name_text.upper()
    if name_text != "":
        pdf.setFillColor(text_color)
        pdf.setFont(fonts[info["nameWeight"]], info["nameSize"])
        pdf.drawString(info["x"], info["nameY"], name_text)

    if cover.get("year", "") != "":
        pdf.setFillColor(text_color)
        pdf.setFont(fonts[info["valueWeight"]], info["valueSize"])
        pdf.drawString(info["x"], info["yearY"], cover["year"])

    if cover.get("class", "") != "":
        pdf.setFillColor(text_color)
        pdf.setFont(fonts[info["valueWeight"]], info["valueSize"])
        pdf.drawString(info["x"], info["classY"], cover["class"])


def _draw_entry_page(
    pdf: Any,
    entry: dict[str, str],
    lines: list[str],
    fonts: dict[str, str],
    show_date: bool,
) -> None:
    config = PDF_CONFIG["entry"]
    accent = HexColor(PDF_CONFIG["colors"]["accent"])
    text_color = HexColor(PDF_CONFIG["colors"]["text"])

    if show_date:
        date_config = config["date"]
        date_y = float(date_config["y"])
        pdf.setFillColor(accent)
        pdf.setFont(fonts[date_config["weight"]], date_config["size"])
        if _SYNTHETIC_DATE_ITALIC:
            skew = float(date_config.get("syntheticItalicSkew", 0.22))
            pdf.saveState()
            pdf.transform(1, 0, skew, 1, -skew * date_y, 0)
            pdf.drawString(date_config["x"], date_y, _format_date(entry["date"]))
            pdf.restoreState()
        else:
            pdf.drawString(date_config["x"], date_y, _format_date(entry["date"]))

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
    entries: list[dict[str, str]],
    fonts: dict[str, str],
    draw_title: bool,
) -> bytes:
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

    seen_entries: set[str] = set()
    for entry in entries:
        if entry["date"] in seen_entries:
            continue
        seen_entries.add(entry["date"])
        lines = wrap_text(
            entry["text"],
            fonts[text_config["weight"]],
            size,
            float(text_config["width"]) - 2 * float(text_config["padding"]),
        )
        for page_index, page_lines in enumerate(_paginate(lines, capacity)):
            _draw_entry_page(pdf, entry, page_lines, fonts, page_index == 0)
            pdf.showPage()

    pdf.save()
    return buffer.getvalue()


def _merge_template(template_path: Path, overlay_bytes: bytes, output_path: Path) -> None:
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

    if len(writer.pages) != len(overlay.pages):
        raise ExportError("The PDF merge produced an unexpected page count.")

    output_path.parent.mkdir(parents=True, exist_ok=True)
    temporary = output_path.with_name(output_path.name + ".tmp")
    try:
        with temporary.open("wb") as handle:
            writer.write(handle)
        os.replace(temporary, output_path)
    finally:
        if temporary.exists():
            try:
                temporary.unlink()
            except OSError:
                pass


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
) -> Path:
    _require_dependencies()

    settings_path = Path(settings_path).expanduser()
    entries_dir = Path(entries_dir).expanduser()
    template_path = Path(template_path).expanduser()

    if not template_path.is_file():
        raise ExportError(f"PDF template is missing: {template_path}")

    cover, destination = _load_settings(settings_path)
    entries = _load_entries(entries_dir)
    fonts = load_fonts()

    try:
        reader = PdfReader(str(template_path))
    except Exception as exc:
        raise ExportError(f"PDF template could not be read: {exc}") from exc

    if len(reader.pages) < 2:
        raise ExportError("The PDF template needs at least two pages.")

    overlay = _build_overlay(
        cover,
        entries,
        fonts,
        draw_title=not _template_has_cover_title(reader),
    )

    if output_path is None:
        target_dir = _resolve_destination(destination)
        filename = f"{PDF_CONFIG['output']['prefix']}-{dt.date.today().isoformat()}.pdf"
        output_path = target_dir / filename
    else:
        output_path = Path(output_path).expanduser()
        output_path.parent.mkdir(parents=True, exist_ok=True)

    _merge_template(template_path, overlay, output_path)
    return output_path


def _default_template_path() -> Path:
    return _plugin_dir() / "ePortfolioTemplate.pdf"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Export the ePortfolio as PDF.")
    parser.add_argument("--settings", required=True, help="Path to conf/settings.json")
    parser.add_argument("--entries-dir", required=True, help="Directory containing YYYY-MM-DD.md files")
    parser.add_argument("--template", default=str(_default_template_path()), help="Path to the PDF template")
    parser.add_argument("--output", default="", help="Optional explicit output PDF path")
    args = parser.parse_args(argv)

    try:
        output = export_portfolio(
            settings_path=Path(args.settings),
            entries_dir=Path(args.entries_dir),
            template_path=Path(args.template),
            output_path=Path(args.output) if args.output else None,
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
