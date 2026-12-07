#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${ROOT}/pages-dist"

# Cloudflare Pages should publish only the explicitly approved public entry pages.
# The app is currently the legacy static UI; the React app remains a separate,
# non-production foundation until its migration and authorization gates pass.
rm -rf -- "${OUT}"
mkdir -p -- "${OUT}"
cp -- "${ROOT}/index.html" "${OUT}/index.html"
cp -- "${ROOT}/payments.html" "${OUT}/payments.html"

# Fail closed if the public artifact ever grows beyond this explicit allowlist.
python3 - "${OUT}" <<'PY'
from pathlib import Path
import sys

out = Path(sys.argv[1])
expected = {"index.html", "payments.html"}
actual = {p.name for p in out.iterdir() if p.is_file()}
unexpected_dirs = [p.name for p in out.iterdir() if p.is_dir()]
if actual != expected or unexpected_dirs:
    raise SystemExit(
        f"Unexpected Pages artifact contents: files={sorted(actual)}, dirs={unexpected_dirs}"
    )
for name in expected:
    if (out / name).stat().st_size == 0:
        raise SystemExit(f"Empty Pages artifact: {name}")
print("Pages artifact allowlist passed: index.html, payments.html")
PY
