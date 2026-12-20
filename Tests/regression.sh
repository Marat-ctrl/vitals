#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-Vitals.app}"
exec "$app/Contents/MacOS/Vitals" --check-regressions
