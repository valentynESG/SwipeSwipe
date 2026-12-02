"""Portable planning-kit contract checks. Run from scripts/check kit."""
import json
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
def read(path):
    return (root / path).read_text()

def require(condition, message):
    if not condition:
        sys.exit(message)

for path in [".claude/settings.json", ".claude/settings.local.example.json", ".swift-format"]:
    json.loads(read(path))
coverage = read("docs/quality/COVERAGE.md")
for n in range(7):
    stage = f"S{n:02}"
    ids = re.findall(r"^\| (" + stage + r"-A\d+) \|", read(f"docs/specs/{stage}.md"), re.M)
    require(ids and len(ids) == len(set(ids)), stage + ": missing or duplicate acceptance IDs")
    for item in ids:
        require(coverage.count("| " + item + " |") == 1, "Missing or duplicate coverage: " + item)
for n in range(1, 23):
    require(f"P{n:02}" in coverage, f"Missing product coverage P{n:02}")
for path in sorted((root / ".claude").rglob("*.md")):
    require(path.read_text().startswith("---\n") and "\n---\n" in path.read_text()[4:], str(path))
for path in re.findall(r"^- `(.+?)`$", read("FILE_MANIFEST.md"), re.M):
    require((root/path).is_file(), "Missing kit file: " + path)
print("Kit structure, JSON, stage IDs and product coverage passed. Native evidence is separate.")
