#!/usr/bin/env bash
set -euo pipefail

RELEASE_SHA="$1"
BASE_SHA="$2"
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

changed_files=$(git diff --name-only "$BASE_SHA" "$RELEASE_SHA")
extra_files=$(printf '%s\n' "$changed_files" | grep -Fxv -e CHANGELOG.md -e package.json -e package-lock.json || true)
if [ -n "$extra_files" ]; then
  echo "::error::Release contains changes outside release files" >&2
  exit 2
fi

if git cat-file -e "$BASE_SHA:CHANGELOG.md"; then
  git show "$BASE_SHA:CHANGELOG.md" > "$TEMP_DIR/base-changelog"
else
  : > "$TEMP_DIR/base-changelog"
fi
if git cat-file -e "$RELEASE_SHA:CHANGELOG.md"; then
  git show "$RELEASE_SHA:CHANGELOG.md" > "$TEMP_DIR/release-changelog"
else
  : > "$TEMP_DIR/release-changelog"
fi

base_lines=$(wc -l < "$TEMP_DIR/base-changelog")
release_lines=$(wc -l < "$TEMP_DIR/release-changelog")
if [ "$release_lines" -lt "$base_lines" ] || ! tail -n "$base_lines" "$TEMP_DIR/release-changelog" | cmp -s - "$TEMP_DIR/base-changelog"; then
  echo "::error::Release changelog does not retain the base changelog tail" >&2
  exit 3
fi
new_lines=$((release_lines - base_lines))

git show "$RELEASE_SHA:package.json" > "$TEMP_DIR/release-package.json"
git show "$RELEASE_SHA:package-lock.json" > "$TEMP_DIR/release-package-lock.json"
git reset --hard origin/main

if git cat-file -e "$RELEASE_SHA:CHANGELOG.md"; then
  if git cat-file -e origin/main:CHANGELOG.md; then
    git show origin/main:CHANGELOG.md > "$TEMP_DIR/main-changelog"
  else
    : > "$TEMP_DIR/main-changelog"
  fi
  head -n "$new_lines" "$TEMP_DIR/release-changelog" > CHANGELOG.md
  cat "$TEMP_DIR/main-changelog" >> CHANGELOG.md
fi

node - "$TEMP_DIR/release-package.json" package.json "$TEMP_DIR/release-package-lock.json" package-lock.json <<'NODE'
const fs = require('fs');
const packageSource = JSON.parse(fs.readFileSync(process.argv[2]));
const packageFile = process.argv[3];
const packageValue = JSON.parse(fs.readFileSync(packageFile));
packageValue.version = packageSource.version;
fs.writeFileSync(packageFile, JSON.stringify(packageValue, null, 2) + '\n');
const lockSource = JSON.parse(fs.readFileSync(process.argv[4]));
const lockFile = process.argv[5];
const lockValue = JSON.parse(fs.readFileSync(lockFile));
lockValue.version = lockSource.version;
lockValue.packages[''].version = lockSource.packages[''].version;
fs.writeFileSync(lockFile, JSON.stringify(lockValue, null, 2) + '\n');
NODE

git add CHANGELOG.md package.json package-lock.json
git diff --cached --quiet || git commit -q -m "autogen: release"
