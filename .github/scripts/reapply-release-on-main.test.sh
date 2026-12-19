#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/reapply-release-on-main.sh"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
ID=(-c user.name=test -c user.email=test@example.invalid)
failures=0
roots=()
trap 'for root in "${roots[@]}"; do rm -rf "$root"; done' EXIT

git_commit() {
  git -C "$1" "${ID[@]}" add -A
  git -C "$1" "${ID[@]}" commit -q -m "$2"
}

setup_case() {
  local root="$1"
  git init -q --bare "$root/origin.git"
  git init -q -b main "$root/source"
  mkdir -p "$root/source/src"
  printf '# Changelog\n\n## 1.0.0\nInitial release\n' > "$root/source/CHANGELOG.md"
  cat > "$root/source/package.json" <<'EOF'
{
  "name": "fixture",
  "version": "1.0.0",
  "dependencies": {"base-dependency": "1.0.0"},
  "description": "base package"
}
EOF
  cat > "$root/source/package-lock.json" <<'EOF'
{
  "name": "fixture",
  "version": "1.0.0",
  "lockfileVersion": 3,
  "packages": {"": {"name": "fixture", "version": "1.0.0", "dependencies": {"base-dependency": "1.0.0"}}}
}
EOF
  printf 'export const base = true\n' > "$root/source/src/base.ts"
  git_commit "$root/source" init
  git -C "$root/source" remote add origin "$root/origin.git"
  git -C "$root/source" push -q -u origin main
  git clone -q -b main "$root/origin.git" "$root/work"
  BASE_SHA=$(git -C "$root/work" rev-parse HEAD)
}

make_release() {
  local root="$1" extra="${2:-false}"
  git clone -q -b main "$root/origin.git" "$root/release"
  git -C "$root/release" checkout -q -b release
  cat > "$root/release/CHANGELOG.md" <<'EOF'
## 2.0.0
Release notes

# Changelog

## 1.0.0
Initial release
EOF
  node - "$root/release/package.json" <<'NODE'
const fs = require('fs'); const file = process.argv[2]; const value = JSON.parse(fs.readFileSync(file)); value.version = '2.0.0'; fs.writeFileSync(file, JSON.stringify(value, null, 2) + '\n');
NODE
  node - "$root/release/package-lock.json" <<'NODE'
const fs = require('fs'); const file = process.argv[2]; const value = JSON.parse(fs.readFileSync(file)); value.version = '2.0.0'; value.packages[''].version = '2.0.0'; fs.writeFileSync(file, JSON.stringify(value, null, 2) + '\n');
NODE
  if [ "$extra" = true ]; then printf 'export const extra = true\n' > "$root/release/src/extra.ts"; fi
  git_commit "$root/release" release
  RELEASE_SHA=$(git -C "$root/release" rev-parse HEAD)
  git -C "$root/work" fetch -q "$root/release" "$RELEASE_SHA"
}

assert_eq() {
  local case_name="$1" label="$2" expected="$3" actual="$4"
  if [ "$expected" != "$actual" ]; then
    echo "FAIL $case_name: $label expected=$expected actual=$actual"
    failures=$((failures + 1))
  fi
}

run_script() {
  local root="$1"; shift
  local out rc
  set +e; out=$(cd "$root/work" && GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid bash "$SCRIPT" "$@" 2>&1); rc=$?; set -e
  SCRIPT_RC=$rc SCRIPT_OUT=$out
}

git_show_or_missing() {
  git -C "$1" show "$2" 2>/dev/null || printf '<missing>'
}

case_unrelated_main() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; make_release "$root"
  printf 'export const other = true\n' > "$root/source/src/other.ts"
  git_commit "$root/source" 'main: add unrelated file'; git -C "$root/source" push -q origin main; git -C "$root/work" fetch -q origin main
  local before rc subject parent other changelog version
  before=$(git -C "$root/work" rev-parse HEAD); run_script "$root" "$RELEASE_SHA" "$BASE_SHA"; rc=$SCRIPT_RC
  subject=$(git -C "$root/work" log -1 --format=%s); parent=$(git -C "$root/work" rev-parse HEAD^ 2>/dev/null || printf '<missing>')
  other=$(git_show_or_missing "$root/work" HEAD:src/other.ts); changelog=$(git_show_or_missing "$root/work" HEAD:CHANGELOG.md); version=$(node -p "require('$root/work/package.json').version")
  failures_before=$failures; assert_eq unrelated-main rc 0 "$rc"; assert_eq unrelated-main head-changed true "$([ "$before" != "$(git -C "$root/work" rev-parse HEAD)" ] && echo true || echo false)"
  assert_eq unrelated-main subject 'autogen: release' "$subject"; assert_eq unrelated-main parent "$(git -C "$root/work" rev-parse origin/main)" "$parent"; assert_eq unrelated-main other 'export const other = true' "$other"
  assert_eq unrelated-main changelog "$(printf '## 2.0.0\nRelease notes\n\n%s' "$(git -C "$root/work" show origin/main:CHANGELOG.md)")" "$changelog"; assert_eq unrelated-main version 2.0.0 "$version"
  [ "$failures" -eq "$failures_before" ] && echo PASS unrelated-main || echo "FAIL unrelated-main"
}

case_conflicting_main() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; make_release "$root"
  node - "$root/source/package.json" "$root/source/package-lock.json" <<'NODE'
const fs = require('fs'); let p = JSON.parse(fs.readFileSync(process.argv[2])); p.version = '1.5.0'; p.dependencies = {'main-dependency': '9.0.0'}; fs.writeFileSync(process.argv[2], JSON.stringify(p, null, 2) + '\n'); let l = JSON.parse(fs.readFileSync(process.argv[3])); l.version = '1.5.0'; l.packages[''].version = '1.5.0'; l.packages[''].dependencies = {'main-dependency': '9.0.0'}; fs.writeFileSync(process.argv[3], JSON.stringify(l, null, 2) + '\n');
NODE
  cat > "$root/source/CHANGELOG.md" <<'EOF'
# Changelog

## 1.5.0
Main notes

## 1.0.0
Initial release
EOF
  git_commit "$root/source" 'main: update release metadata'; git -C "$root/source" push -q origin main; git -C "$root/work" fetch -q origin main
  local rc changelog version deps lock lockroot
  run_script "$root" "$RELEASE_SHA" "$BASE_SHA"; rc=$SCRIPT_RC
  changelog=$(git_show_or_missing "$root/work" HEAD:CHANGELOG.md); version=$(node -p "require('$root/work/package.json').version"); deps=$(node -p "JSON.stringify(require('$root/work/package.json').dependencies)"); lock=$(node -p "require('$root/work/package-lock.json').version"); lockroot=$(node -p "require('$root/work/package-lock.json').packages[''].version")
  failures_before=$failures; assert_eq conflicting-main rc 0 "$rc"; assert_eq conflicting-main changelog "$(printf '## 2.0.0\nRelease notes\n\n%s' "$(git -C "$root/work" show origin/main:CHANGELOG.md)")" "$changelog"; assert_eq conflicting-main version 2.0.0 "$version"; assert_eq conflicting-main dependencies '{"main-dependency":"9.0.0"}' "$deps"; assert_eq conflicting-main lock-version 2.0.0 "$lock"; assert_eq conflicting-main lock-root-version 2.0.0 "$lockroot"
  [ "$failures" -eq "$failures_before" ] && echo PASS conflicting-main || echo "FAIL conflicting-main"
}

case_extra_file() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; make_release "$root" true
  local before after rc; before=$(git -C "$root/work" rev-parse HEAD); run_script "$root" "$RELEASE_SHA" "$BASE_SHA"; rc=$SCRIPT_RC; after=$(git -C "$root/work" rev-parse HEAD)
  failures_before=$failures; assert_eq extra-file rc-nonzero true "$([ "$rc" -ne 0 ] && echo true || echo false)"; assert_eq extra-file head-unchanged "$before" "$after"; [ "$failures" -eq "$failures_before" ] && echo PASS extra-file || echo "FAIL extra-file"
}

case_invalid_tail() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; git clone -q -b main "$root/origin.git" "$root/release"; git -C "$root/release" checkout -q -b release
  cat > "$root/release/CHANGELOG.md" <<'EOF'
## 2.0.0
Release notes

## rewritten-middle
This is not the base tail.

## 1.0.0
Initial release
EOF
  git -C "$root/release" add CHANGELOG.md; git -C "$root/release" "${ID[@]}" commit -q -m release; RELEASE_SHA=$(git -C "$root/release" rev-parse HEAD); git -C "$root/work" fetch -q "$root/release" "$RELEASE_SHA"
  local before after rc; before=$(git -C "$root/work" rev-parse HEAD); run_script "$root" "$RELEASE_SHA" "$BASE_SHA"; rc=$SCRIPT_RC; after=$(git -C "$root/work" rev-parse HEAD)
  failures_before=$failures; assert_eq invalid-tail rc-nonzero true "$([ "$rc" -ne 0 ] && echo true || echo false)"; assert_eq invalid-tail head-unchanged "$before" "$after"; [ "$failures" -eq "$failures_before" ] && echo PASS invalid-tail || echo "FAIL invalid-tail"
}

case_idempotent() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; make_release "$root"
  printf 'export const first = true\n' > "$root/source/src/first.ts"; git_commit "$root/source" 'main: first move'; git -C "$root/source" push -q origin main; git -C "$root/work" fetch -q origin main
  local rc1 rc2 subject parent main_file; run_script "$root" "$RELEASE_SHA" "$BASE_SHA"; rc1=$SCRIPT_RC
  printf 'export const second = true\n' > "$root/source/src/second.ts"; git_commit "$root/source" 'main: second move'; git -C "$root/source" push -q origin main; git -C "$root/work" fetch -q origin main
  run_script "$root" "$RELEASE_SHA" "$BASE_SHA"; rc2=$SCRIPT_RC; subject=$(git -C "$root/work" log -1 --format=%s); parent=$(git -C "$root/work" rev-parse HEAD^ 2>/dev/null || printf '<missing>'); main_file=$(git_show_or_missing "$root/work" HEAD:src/second.ts)
  failures_before=$failures; assert_eq idempotent first-rc 0 "$rc1"; assert_eq idempotent second-rc 0 "$rc2"; assert_eq idempotent subject 'autogen: release' "$subject"; assert_eq idempotent parent "$(git -C "$root/work" rev-parse origin/main)" "$parent"; assert_eq idempotent newest-main-file 'export const second = true' "$main_file"; [ "$failures" -eq "$failures_before" ] && echo PASS idempotent || echo "FAIL idempotent"
}

case_large_unexpected_diff() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; git clone -q -b main "$root/origin.git" "$root/release"; git -C "$root/release" checkout -q -b release
  local i name
  for i in $(seq 1 3000); do
    name=$(printf 'unexpected-%04d-%078d.txt' "$i" 0)
    printf 'unexpected\n' > "$root/release/$name"
  done
  git_commit "$root/release" release
  RELEASE_SHA=$(git -C "$root/release" rev-parse HEAD); git -C "$root/work" fetch -q "$root/release" "$RELEASE_SHA"
  local before after rc out; before=$(git -C "$root/work" rev-parse HEAD)
  set +e; out=$(cd "$root/work" && timeout 60 bash "$SCRIPT" "$RELEASE_SHA" "$BASE_SHA" 2>&1); rc=$?; set -e
  after=$(git -C "$root/work" rev-parse HEAD)
  failures_before=$failures; assert_eq large-unexpected-diff rc 2 "$rc"; assert_eq large-unexpected-diff head-unchanged "$before" "$after"
  [ "$failures" -eq "$failures_before" ] && echo PASS large-unexpected-diff || { echo "FAIL large-unexpected-diff"; echo "$out"; }
}

case_unrelated_main
case_conflicting_main
case_extra_file
case_invalid_tail
case_idempotent
case_large_unexpected_diff

if [ "$failures" -ne 0 ]; then
  echo "$failures case(s) failed"
  exit 1
fi
echo 'All cases passed'
