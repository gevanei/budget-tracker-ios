"""Print the id of an available iPhone simulator on the newest iOS runtime."""
import json
import re
import sys

devices = json.load(sys.stdin)["devices"]
best = None
for runtime, entries in devices.items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = (int(match.group(1)), int(match.group(2)))
    for entry in entries:
        if not entry.get("isAvailable") or not entry["name"].startswith("iPhone"):
            continue
        plain = 0 if re.search(r"Pro|Max|Plus|Air|SE|e$", entry["name"]) else 1
        key = (version, plain, entry["name"])
        if best is None or key > best[0]:
            best = (key, entry["udid"])
if best is None:
    sys.exit("no iPhone simulator available")
print(best[1])
