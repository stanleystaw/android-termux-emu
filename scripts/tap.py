#!/usr/bin/env python3
"""Tap the first on-screen element whose text, content-desc or resource-id matches a pattern.

Usage: [SCROLL=n] [NOTAP=1] tap.py TIMEOUT_SECONDS PATTERN [PATTERN ...]
Exit 0 if something was tapped (or, with NOTAP=1, if something matched and is on screen), 1 if nothing matched before the timeout.
Only elements fully inside the screen (1080x1920) are considered.
Patterns are regular expressions, case-insensitive; earlier patterns have priority.
SCROLL=n swipes the page up to n times while nothing matches (for content below the fold).
"""
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET


def dump():
    for _ in range(3):
        subprocess.run(["adb", "shell", "uiautomator", "dump", "/sdcard/ui.xml"], capture_output=True)
        out = subprocess.run(["adb", "exec-out", "cat", "/sdcard/ui.xml"], capture_output=True).stdout
        try:
            return ET.fromstring(out)
        except ET.ParseError:
            time.sleep(1)
    return None


def center(bounds):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", bounds))
    return (x1 + x2) // 2, (y1 + y2) // 2, (x2 - x1) > 0 and (y2 - y1) > 0


def main():
    timeout = float(sys.argv[1])
    pats = [re.compile(p, re.I) for p in sys.argv[2:]]
    scrolls = int(os.environ.get("SCROLL", "0"))
    end = time.time() + timeout
    while True:
        root = dump()
        if root is not None:
            nodes = [n for n in root.iter("node") if n.get("bounds")]
            for p in pats:
                for node in nodes:
                    fields = [node.get("text", ""), node.get("content-desc", ""), node.get("resource-id", "")]
                    if not any(f and p.search(f) for f in fields):
                        continue
                    x, y, ok = center(node.get("bounds"))
                    x1, y1, x2, y2 = map(int, re.findall(r"\\d+", node.get("bounds")))
                    if not ok or y1 < 0 or y2 > 1920:
                        continue
                    label = next((f for f in fields if f), "")
                    if os.environ.get("NOTAP"):
                        print(f"visible '{p.pattern}' at {x},{y}: {label[:60]}")
                        return 0
                    subprocess.run(["adb", "shell", "input", "tap", str(x), str(y)])
                    print(f"tapped '{p.pattern}' at {x},{y}: {label[:60]}")
                    return 0
        if time.time() > end:
            print(f"no match for {sys.argv[2:]}")
            return 1
        if scrolls > 0:
            scrolls -= 1
            subprocess.run(["adb", "shell", "input", "swipe", "540", "1500", "540", "700", "400"])
            time.sleep(1)
            continue
        time.sleep(1.5)


if __name__ == "__main__":
    sys.exit(main())
