"""Resolve reviewed S00 CI pins on the hosted macOS runner."""
import json
import os
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
config = root / ".github/ios-ci.json"
if os.getenv("GITHUB_ACTIONS") != "true" or not config.is_file():
    sys.exit("S00 prerequisite: GitHub CI with reviewed .github/ios-ci.json")
pins = json.loads(config.read_text())
developer = Path(pins["developer_dir"]).resolve()
if developer.parent.name != "Contents" or developer.parent.parent.parent != Path("/Applications") or developer.name != "Developer" or not developer.is_dir():
    sys.exit("Select an installed Xcode under /Applications")
env = dict(os.environ, DEVELOPER_DIR=str(developer))
actual = subprocess.check_output(["xcodebuild", "-version"], env=env, text=True).strip()
if actual != pins["xcode_version"]:
    sys.exit("Runner Xcode version differs from S00 pins: " + actual)
raw = subprocess.check_output(["xcrun","simctl","list","devices","available","-j"], env=env)
matches = [d["udid"] for d in json.loads(raw)["devices"].get(pins["runtime"], []) if d["name"] == pins["device"]]
if len(matches) != 1:
    sys.exit("Expected one available simulator matching S00 runtime and device pins")
with open(os.environ["GITHUB_ENV"], "a") as output:
    print("DEVELOPER_DIR=" + str(developer), "SIMULATOR_UDID=" + matches[0], sep="\n", file=output)
