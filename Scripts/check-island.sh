#!/bin/zsh
# Plays every scene of the crab's island, and some of its day, and looks at every
# picture for clipping: things that come from nowhere or are gone at once, things
# in front of what is nearer, and a crab that isn't there. Takes about a minute.
#
#   Scripts/check-island.sh [folder] [scenes...]
#
# The folder gets a page, index.html, with pictures of everything found. Run this
# after any change to make-sample.py or to how the engine draws. What is meant to
# be so is listed in Engine/Tests/CastawayEngineTests/ClippingTests.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "${1:=$(mktemp -d)/island}"
export ISLAND_CHECK=$(cd "$1" && pwd) ISLAND_SCENES="${*:2}"
rm -f "$ISLAND_CHECK"/index.html "$ISLAND_CHECK"/<->-[0-2].bmp(N)
swift test --package-path Engine -c release -Xswiftc -enable-testing --filter ClippingTests 2>&1 |
    grep -E "^FAULT|error:|Executed 1 test" | sort -u || true
# A page is written even if there's nothing on it. Without one, it never ran.
[[ -f "$ISLAND_CHECK/index.html" ]] || { echo "The check didn't run."; exit 1; }
if grep -q "<img" "$ISLAND_CHECK/index.html"; then
    echo "Pictures: $ISLAND_CHECK/index.html"
    exit 1
fi
echo "Nothing clips."
