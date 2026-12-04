from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
from datetime import date, datetime
from pathlib import Path

LEGACY_FILES = (
    "profile.json",
    "schedule.json",
    "config.json",
    "subjects.json",
    "export.html",
)
LEGACY_DIRS = ("days", "journal", "attachments")
PROFILE_FIELDS = {
    "student": "name",
    "school": "school",
    "className": "class",
}
DEFAULT_SETTINGS = {
    "schemaVersion": 1,
    "cover": {
        "name": "",
        "school": "",
        "year": "",
        "class": "",
        "subject": "",
    },
    "destination": "~/Documents/",
    "filename": "ePortfolio-{date}.pdf",
}
DATE_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def _is_date_key(value: str) -> bool:
    if not DATE_PATTERN.match(value):
        return False
    try:
        date.fromisoformat(value)
    except ValueError:
        return False
    return True


def _archive_path(state_dir: Path) -> Path:
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    base = state_dir.parent / f"{state_dir.name}-legacy-{stamp}"
    candidate = base
    suffix = 1
    while candidate.exists():
        candidate = Path(f"{base}-{suffix}")
        suffix += 1
    return candidate


def _read_json(path: Path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def _write_json(path: Path, data) -> None:
    path.write_text(
        json.dumps(data, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )


def _settings_payload(settings: dict) -> dict:
    cover = settings.get("cover")
    payload = {"schemaVersion": settings.get("schemaVersion", 1)}
    if isinstance(cover, dict):
        cleaned = {}
        for key in ("name", "school", "year", "class", "subject"):
            value = str(cover.get(key, "") or "").strip()
            if value:
                cleaned[key] = value
        if cleaned:
            payload["cover"] = cleaned
    payload["destination"] = settings.get(
        "destination",
        DEFAULT_SETTINGS["destination"],
    )
    payload["filename"] = settings.get("filename", DEFAULT_SETTINGS["filename"])
    for key, value in settings.items():
        if key not in payload and key != "cover":
            payload[key] = value
    return payload


def _clean_settings_file(settings_path: Path) -> bool:
    if not settings_path.is_file():
        return False
    settings = _read_json(settings_path)
    if not isinstance(settings, dict):
        return False
    payload = _settings_payload(settings)
    if payload == settings:
        return False
    _write_json(settings_path, payload)
    return True


def _merge_profile(state_dir: Path, settings_path: Path) -> bool:
    profile_path = state_dir / "profile.json"
    if not profile_path.is_file():
        return False
    profile = _read_json(profile_path)
    if not isinstance(profile, dict):
        return False

    existed = settings_path.is_file()
    settings = _read_json(settings_path) if existed else None
    if not isinstance(settings, dict):
        settings = json.loads(json.dumps(DEFAULT_SETTINGS))
        changed = True
    else:
        changed = False

    cover = settings.get("cover")
    if not isinstance(cover, dict):
        cover = {}
        settings["cover"] = cover
        changed = True

    for legacy_key, cover_key in PROFILE_FIELDS.items():
        value = str(profile.get(legacy_key, "") or "").strip()
        current = str(cover.get(cover_key, "") or "").strip()
        if value and not current:
            cover[cover_key] = value
            changed = True

    for key, value in DEFAULT_SETTINGS["cover"].items():
        if key not in cover:
            cover[key] = value
            changed = True
    for key, value in DEFAULT_SETTINGS.items():
        if key == "cover":
            continue
        if key not in settings:
            settings[key] = value
            changed = True

    if changed or not existed:
        _write_json(settings_path, _settings_payload(settings))
    return changed or not existed


def migrate(state_dir_value) -> dict:
    state_dir = Path(state_dir_value).expanduser()
    entries_dir = state_dir / "entries"
    media_dir = state_dir / "media"
    state_dir.mkdir(parents=True, exist_ok=True)
    entries_dir.mkdir(parents=True, exist_ok=True)
    media_dir.mkdir(parents=True, exist_ok=True)

    legacy_items = [
        state_dir / name
        for name in LEGACY_FILES + LEGACY_DIRS
        if (state_dir / name).exists()
    ]
    root_entries = [
        path
        for path in sorted(state_dir.glob("*.md"))
        if path.is_file() and _is_date_key(path.stem)
    ]
    collisions = [
        path for path in root_entries if (entries_dir / path.name).exists()
    ]

    archive_dir = None
    if legacy_items or collisions:
        archive_dir = _archive_path(state_dir)
        archive_dir.mkdir(parents=True, exist_ok=False)

    profile_merged = _merge_profile(state_dir, state_dir / "settings.json")
    settings_cleaned = _clean_settings_file(state_dir / "settings.json")

    moved_entries = []
    archived_collisions = []
    for source in root_entries:
        target = entries_dir / source.name
        if target.exists():
            destination = archive_dir / "entries" / source.name
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(source), str(destination))
            archived_collisions.append(source.name)
        else:
            shutil.move(str(source), str(target))
            moved_entries.append(source.name)

    archived_legacy = []
    for item in legacy_items:
        shutil.move(str(item), str(archive_dir / item.name))
        archived_legacy.append(item.name)

    return {
        "archive": str(archive_dir) if archive_dir is not None else "",
        "entries_moved": moved_entries,
        "entries_collided": archived_collisions,
        "legacy_archived": archived_legacy,
        "profile_merged": profile_merged,
        "settings_cleaned": settings_cleaned,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--state-dir", required=True)
    args = parser.parse_args()
    try:
        result = migrate(args.state_dir)
    except OSError as error:
        print(f"State migration failed: {error}", file=sys.stderr)
        return 1
    if result["archive"]:
        print(f"Legacy state archived to {result['archive']}")
    else:
        print("State is up to date")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
