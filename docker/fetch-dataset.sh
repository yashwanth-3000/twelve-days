#!/bin/sh
# Downloads the CrunchCo contest dataset at a pinned commit and verifies every file.
set -eu
KIT_REPO="${KIT_REPO:-isc-chlangle/sc-developer-contest-setup}"
KIT_SHA="${KIT_SHA:-90f15b90705043aab2cd79092db925acc3604a62}"
DEST="${1:-/opt/twelvedays/dataset}"
SUMS="$(cd "$(dirname "$0")" && pwd)/dataset.sha256"
mkdir -p "$DEST"
cd "$DEST"
for f in $(awk '{print $2}' "$SUMS"); do
  curl -fsSL --connect-timeout 15 --max-time 120 --retry 5 --retry-delay 2 --retry-all-errors -o "$f" "https://raw.githubusercontent.com/$KIT_REPO/$KIT_SHA/dataset/$f"
done
if command -v sha256sum >/dev/null 2>&1; then sha256sum -c "$SUMS"; else shasum -a 256 -c "$SUMS"; fi
echo "dataset: $(ls *.csv | wc -l) files verified at $KIT_SHA"
