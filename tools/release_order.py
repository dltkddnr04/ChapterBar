#!/usr/bin/env python3
"""Require stable semantic versions to advance monotonically."""
import re
import sys
from pathlib import Path

def version_tuple(version):
    if not re.fullmatch(r"(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})", version):
        raise ValueError("invalid version")
    return tuple(map(int, version.split(".")))

def can_publish(version, tags):
    current = version_tuple(version)
    published = []
    for tag in tags:
        if tag.startswith("v"):
            try:
                published.append(version_tuple(tag[1:]))
            except ValueError:
                continue
    return all(current > v for v in published)

if __name__ == "__main__":
    sys.exit(0 if can_publish(sys.argv[1], Path(sys.argv[2]).read_text().splitlines()) else 1)
