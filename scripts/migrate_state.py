from __future__ import annotations

import argparse
import json
import os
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
    "entryFont": "IBM Plex Mono",
    "entryFontSize": 100,
    "language": "en",
    "destination": "~/Documents/",
    "filename": "ePortfolio-{date}.pdf",
}
LEGACY_DEFAULT_TAGS = (
    {
        "schemaVersion": 1,
        "primary": ["School", "Projects"],
        "secondary": ["Reflection", "Research"],
    },
    {
        "schemaVersion": 1,
        "_help": "Copy tags from _examples into primary or secondary to activate them.",
        "primary": [],
        "secondary": [],
        "_examples": {
            "primary": ["School", "Projects"],
            "secondary": ["Reflection", "Research"],
        },
    },
)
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


def _reject_symlink(path: Path) -> None:
    if path.is_symlink():
        raise OSError(f"Refusing symlinked portfolio path: {path}")


def _write_json(path: Path, data) -> None:
    _reject_symlink(path)
    flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(path, flags, 0o600)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            fd = -1
            handle.write(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    finally:
        if fd >= 0:
            try:
                os.close(fd)
            except OSError:
                pass


def _convert_tag_keys(data):
    if not isinstance(data, dict):
        return data
    converted = dict(data)
    if "primary" in converted:
        if converted.get("topics") is None:
            converted["topics"] = converted["primary"]
        converted.pop("primary")
    if "secondary" in converted:
        if converted.get("additionalDetails") is None:
            converted["additionalDetails"] = converted["secondary"]
        converted.pop("secondary")
    if isinstance(converted.get("_help"), str):
        converted["_help"] = converted["_help"].replace(
            "primary or secondary", "topics or additionalDetails"
        )
    examples = converted.get("_examples")
    if isinstance(examples, dict):
        converted["_examples"] = _convert_tag_keys(examples)
    if converted.get("schemaVersion") == 1:
        converted["schemaVersion"] = 2
    return converted


def _secure_tree(root: Path) -> None:
    if root.is_symlink():
        raise OSError(f"Refusing symlinked portfolio path: {root}")
    if not root.exists():
        return
    if not root.is_dir():
        raise OSError(f"Portfolio state path is not a directory: {root}")
    os.chmod(root, 0o700)
    for current, dirs, files in os.walk(root, followlinks=False):
        current_path = Path(current)
        for name in dirs:
            path = current_path / name
            if path.is_symlink():
                continue
            os.chmod(path, 0o700)
        for name in files:
            path = current_path / name
            if path.is_symlink():
                continue
            os.chmod(path, 0o600)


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
        _write_json(settings_path, settings)
    return changed or not existed


def _migrate_tags(tags_path: Path, default_tags_path: Path) -> bool:
    _reject_symlink(tags_path)
    _reject_symlink(default_tags_path)
    if not tags_path.is_file() or not default_tags_path.is_file():
        return False
    current = _read_json(tags_path)
    replacement = _read_json(default_tags_path)
    if isinstance(current, dict) and any(
        current == legacy for legacy in LEGACY_DEFAULT_TAGS
    ):
        if not isinstance(replacement, dict):
            return False
        _write_json(tags_path, _convert_tag_keys(replacement))
        return True
    converted = _convert_tag_keys(current)
    if isinstance(current, dict) and converted != current:
        _write_json(tags_path, converted)
        return True
    return False


def migrate(state_dir_value, default_tags_value="") -> dict:
    os.umask(0o077)
    state_dir = Path(state_dir_value).expanduser()
    entries_dir = state_dir / "entries"
    media_dir = state_dir / "media"
    settings_path = state_dir / "settings.json"
    for path in (state_dir, entries_dir, media_dir, settings_path):
        _reject_symlink(path)

    state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    entries_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    media_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    for path in (state_dir, entries_dir, media_dir):
        _reject_symlink(path)
        if not path.is_dir():
            raise OSError(f"Portfolio state path is not a directory: {path}")
        os.chmod(path, 0o700)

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
        archive_dir.mkdir(mode=0o700, parents=True, exist_ok=False)

    profile_merged = _merge_profile(state_dir, state_dir / "settings.json")
    tags_updated = False
    if default_tags_value:
        tags_updated = _migrate_tags(
            state_dir / "tags.json",
            Path(default_tags_value).expanduser(),
        )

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

    _secure_tree(state_dir)
    for archive in state_dir.parent.glob(f"{state_dir.name}-legacy-*"):
        if archive.is_dir() and not archive.is_symlink():
            _secure_tree(archive)

    return {
        "archive": str(archive_dir) if archive_dir is not None else "",
        "entries_moved": moved_entries,
        "entries_collided": archived_collisions,
        "legacy_archived": archived_legacy,
        "profile_merged": profile_merged,
        "tags_updated": tags_updated,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--state-dir", required=True)
    parser.add_argument("--default-tags", default="")
    args = parser.parse_args()
    try:
        result = migrate(args.state_dir, args.default_tags)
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
