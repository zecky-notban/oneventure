"""Export the app's hand-entered destinations to a DB seed CSV.

The Flutter app ships 16 hand-entered destinations/restaurants in
``frontend/lib/data/seed_data.dart``. This script reads that file (the source
of truth for the demo content) and writes ``data/seed/destinations_seed.csv``
for the ``destinations`` table. The Admin maintains destinations in the app;
this seed is only the starting set.

Run from ``backend/``::

    python etl/export_destinations_seed.py
"""

from __future__ import annotations

import csv
import re
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent.parent
DEFAULT_DART = BACKEND_DIR.parent / "frontend" / "lib" / "data" / "seed_data.dart"
OUT_PATH = BACKEND_DIR / "data" / "seed" / "destinations_seed.csv"

HEADER = [
    "name",
    "category",
    "town",
    "address",
    "description",
    "latitude",
    "longitude",
    "rating",
    "rating_count",
    "opening_hours",
    "closed_days",
]

# Keys appear in this order inside each Destination(...) block.
KEYS = [
    "id",
    "name",
    "category",
    "town",
    "address",
    "description",
    "latitude",
    "longitude",
    "rating",
    "ratingCount",
    "openingHours",
    "closedDays",
    "imageUrl",
]

QUOTED = re.compile(r"'((?:[^'\\]|\\.)*)'")


def parse_dart(path: Path) -> list[dict[str, str]]:
    text = path.read_text(encoding="utf-8")
    blocks = re.findall(r"Destination\((.*?)\n    \),", text, re.S)
    destinations: list[dict[str, str]] = []
    key_pattern = re.compile(
        r"\b(" + "|".join(KEYS) + r")\s*:", re.S
    )

    for block in blocks:
        matches = list(key_pattern.finditer(block))
        record: dict[str, str] = {}
        for index, match in enumerate(matches):
            key = match.group(1)
            end = matches[index + 1].start() if index + 1 < len(matches) else len(block)
            segment = block[match.end():end]
            strings = QUOTED.findall(segment)
            if strings:
                record[key] = " ".join(s.replace("\\'", "'") for s in strings).strip()
            else:
                record[key] = segment.strip().rstrip(",")
        destinations.append(record)
    return destinations


def to_row(record: dict[str, str]) -> dict[str, str]:
    return {
        "name": record.get("name", ""),
        "category": record.get("category", ""),
        "town": record.get("town", ""),
        "address": record.get("address", ""),
        "description": record.get("description", ""),
        "latitude": record.get("latitude", ""),
        "longitude": record.get("longitude", ""),
        "rating": record.get("rating", ""),
        "rating_count": record.get("ratingCount", "0"),
        "opening_hours": record.get("openingHours", ""),
        "closed_days": record.get("closedDays", ""),
    }


def main() -> int:
    destinations = [to_row(r) for r in parse_dart(DEFAULT_DART)]
    if not destinations:
        raise SystemExit(f"no Destination(...) blocks found in {DEFAULT_DART}")
    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    with OUT_PATH.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=HEADER)
        writer.writeheader()
        writer.writerows(destinations)
    print(f"wrote {OUT_PATH} ({len(destinations)} rows)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
