#!/usr/bin/env python3
from importlib.util import find_spec

CHECKS = (
    ("reportlab", "python-reportlab"),
    ("pypdf", "python-pypdf"),
    ("PIL", "python-pillow"),
    ("charset_normalizer", "python-charset-normalizer"),
)


def main() -> int:
    missing: list[str] = []
    for module, package in CHECKS:
        try:
            available = find_spec(module) is not None
        except Exception:
            available = False
        if not available:
            missing.append(package)
    print("\n".join(missing))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
