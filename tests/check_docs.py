"""Fail if the README's "New in X" line is not about the version in the .toc (it is written by hand and gets stale)."""
import glob, re, sys

toc = open(glob.glob("*.toc")[0], encoding="utf-8").read()
version = re.search(r"^## Version:\s*(\S+)", toc, re.M).group(1)
readme = open("README.md", encoding="utf-8").read()
m = re.search(r"\*\*New in ([\d.]+):\*\*", readme)
if not m or m.group(1) != version:
    print("README.md says 'New in %s' but the .toc version is %s: update the README's 'New in' line" % (m.group(1) if m else "(missing)", version))
    sys.exit(1)
print("README 'New in' matches version", version)
