#!/usr/bin/env bash
# Reproduces a chunk-hashing bug in @expo/metro-config: the entry chunk's
# filename hash excludes the resolved child chunk filenames
# (getStableChunkSource passes computedAsyncModulePaths=null), so changing
# a lazy-loaded component's source leaves entry-*.js with the same
# filename but different bytes — breaking CDN cache invariants.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=/tmp/expo-chunk-hash-repro
rm -rf "$OUT" && mkdir -p "$OUT/build1" "$OUT/build2"

CMP=components/HeavyComponent.tsx
BACKUP=$(mktemp)
cp "$CMP" "$BACKUP"
trap 'cp "$BACKUP" "$CMP"; rm -f "$BACKUP"' EXIT

echo "==> Build #1"
rm -rf dist && yarn build > /dev/null 2>&1
cp -r dist/client/_expo/static/js/web "$OUT/build1/"

# Trivial source mutation. Anything that flips the leaf chunk's hash works.
sed -i.bak 's/Lazy-loaded component v1\./Lazy-loaded component v2./' "$CMP"
rm "$CMP.bak"

echo "==> Build #2 (HeavyComponent source mutated)"
rm -rf dist && yarn build > /dev/null 2>&1
cp -r dist/client/_expo/static/js/web "$OUT/build2/"

b1_entry=$(ls "$OUT/build1/web" | grep -E '^entry-[a-f0-9]+\.js$')
b2_entry=$(ls "$OUT/build2/web" | grep -E '^entry-[a-f0-9]+\.js$')
b1_heavy=$(ls "$OUT/build1/web" | grep -E '^HeavyComponent-[a-f0-9]+\.js$')
b2_heavy=$(ls "$OUT/build2/web" | grep -E '^HeavyComponent-[a-f0-9]+\.js$')

echo
echo "build 1 entry: $b1_entry"
echo "build 2 entry: $b2_entry"
echo "build 1 heavy: $b1_heavy"
echo "build 2 heavy: $b2_heavy"

if [ "$b1_entry" = "$b2_entry" ] && [ "$b1_heavy" != "$b2_heavy" ]; then
  b1_sha=$(shasum "$OUT/build1/web/$b1_entry" | awk '{print $1}')
  b2_sha=$(shasum "$OUT/build2/web/$b2_entry" | awk '{print $1}')
  echo
  echo "==> BUG REPRODUCED: same entry URL, different leaf chunk."
  echo "  entry bytes sha1, build 1: $b1_sha"
  echo "  entry bytes sha1, build 2: $b2_sha"
fi
