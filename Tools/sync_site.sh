#!/bin/sh
# Copies the app's drill data into the website so both show the same drills.
# Run after editing anything in Golfie/Resources/*.json (a unit test fails if you forget).
set -e
cd "$(dirname "$0")/.."
for f in drills faults plans programs; do
  cp "Golfie/Resources/$f.json" "docs/data/$f.json"
done
echo "Synced drill data to docs/data/"
