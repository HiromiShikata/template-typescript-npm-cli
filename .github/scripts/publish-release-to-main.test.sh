#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/publish-release-to-main.sh"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
ID=(-c user.name=test -c user.email=test@example.invalid)
failures=0
roots=()
trap 'for root in "${roots[@]}"; do rm -rf "$root"; done' EXIT

git_commit() {
  git -C "$1" add -A
  git -C "$1" "${ID[@]}" commit -q -m "$2"
}

setup_case() {
  local root="$1"
  git init -q --bare "$root/origin.git"
  git init -q -b main "$root/source"
  printf '# Changelog\n\n## 1.0.0\nInitial release\n' > "$root/source/CHANGELOG.md"
  cat > "$root/source/package.json" <<'EOF'
{
  "name": "fixture",
  "version": "1.0.0"
}
EOF
  cat > "$root/source/package-lock.json" <<'EOF'
{
  "name": "fixture",
  "version": "1.0.0",
  "lockfileVersion": 3,
  "packages": {"": {"name": "fixture", "version": "1.0.0"}}
}
EOF
  git_commit "$root/source" init
  git -C "$root/source" remote add origin "$root/origin.git"
  git -C "$root/source" push -q -u origin main
  git clone -q -b main "$root/origin.git" "$root/work"
  BASE_SHA=$(git -C "$root/work" rev-parse HEAD)
}

make_release() {
  local root="$1"
  git clone -q -b main "$root/origin.git" "$root/release"
  git -C "$root/release" checkout -q -b release
  cat > "$root/release/CHANGELOG.md" <<'EOF'
## 2.0.0
Release notes

# Changelog

## 1.0.0
Initial release
EOF
  node - "$root/release/package.json" "$root/release/package-lock.json" <<'NODE'
const fs = require('fs');
const packageFile = process.argv[2];
const lockFile = process.argv[3];
const pkg = JSON.parse(fs.readFileSync(packageFile));
pkg.version = '2.0.0';
fs.writeFileSync(packageFile, JSON.stringify(pkg, null, 2) + '\n');
const lock = JSON.parse(fs.readFileSync(lockFile));
lock.version = '2.0.0';
lock.packages[''].version = '2.0.0';
fs.writeFileSync(lockFile, JSON.stringify(lock, null, 2) + '\n');
NODE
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

assert_contains() {
  local case_name="$1" label="$2" needle="$3" actual="$4"
  if [[ "$actual" != *"$needle"* ]]; then
    echo "FAIL $case_name: $label missing=$needle actual=$actual"
    failures=$((failures + 1))
  fi
}

run_publish() {
  local root="$1"; shift
  local out rc
  set +e
  out=$(cd "$root/work" && GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid RELEASE_PUSH_TOKEN=test-token timeout 60 bash "$SCRIPT" "$@" 2>&1)
  rc=$?
  set -e
  SCRIPT_RC=$rc SCRIPT_OUT=$out
}

install_reject_first_hook() {
  local root="$1"
  cat > "$root/origin.git/hooks/pre-receive" <<EOF
#!/usr/bin/env bash
count_file="$root/push-count"
count=0
[ -f "\$count_file" ] && count=\$(cat "\$count_file")
count=\$((count + 1))
printf '%s\n' "\$count" > "\$count_file"
[ "\$count" -ne 1 ]
EOF
  chmod +x "$root/origin.git/hooks/pre-receive"
}

install_reject_always_hook() {
  local root="$1"
  cat > "$root/origin.git/hooks/pre-receive" <<EOF
#!/usr/bin/env bash
count_file="$root/push-count"
count=0
[ -f "\$count_file" ] && count=\$(cat "\$count_file")
printf '%s\n' \$((count + 1)) > "\$count_file"
exit 1
EOF
  chmod +x "$root/origin.git/hooks/pre-receive"
}

case_first_push_succeeds() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; make_release "$root"
  run_publish "$root" "$RELEASE_SHA" "$BASE_SHA"
  local before after
  before=$(git -C "$root/work" rev-parse origin/main)
  after=$(git --git-dir "$root/origin.git" rev-parse refs/heads/main)
  local failures_before=$failures
  assert_eq first-push-succeeds rc 0 "$SCRIPT_RC"
  assert_eq first-push-succeeds origin-main "$RELEASE_SHA" "$after"
  assert_eq first-push-succeeds fetched-origin-main "$RELEASE_SHA" "$before"
  [ "$failures" -eq "$failures_before" ] && echo PASS first-push-succeeds || echo FAIL first-push-succeeds
}

case_first_push_rejected_then_reapplied() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; make_release "$root"
  printf 'main change\n' > "$root/source/main.txt"
  git_commit "$root/source" 'main: latest change'; git -C "$root/source" push -q origin main
  local previous; previous=$(git --git-dir "$root/origin.git" rev-parse refs/heads/main)
  install_reject_first_hook "$root"
  run_publish "$root" "$RELEASE_SHA" "$BASE_SHA"
  local current new_commits subject parent count
  current=$(git --git-dir "$root/origin.git" rev-parse refs/heads/main)
  new_commits=$(git --git-dir "$root/origin.git" log --format='%H' "$previous..$current" | wc -l | tr -d ' ')
  subject=$(git --git-dir "$root/origin.git" log -1 --format=%s refs/heads/main)
  parent=$(git --git-dir "$root/origin.git" rev-parse refs/heads/main^)
  count=$(cat "$root/push-count" 2>/dev/null || printf '0')
  local failures_before=$failures
  assert_eq first-push-rejected rc 0 "$SCRIPT_RC"
  assert_eq first-push-rejected new-commits 1 "$new_commits"
  assert_eq first-push-rejected subject 'autogen: release' "$subject"
  assert_eq first-push-rejected parent "$previous" "$parent"
  assert_eq first-push-rejected push-count 2 "$count"
  [ "$failures" -eq "$failures_before" ] && echo PASS first-push-rejected || echo FAIL first-push-rejected
}

case_every_push_rejected() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; make_release "$root"; install_reject_always_hook "$root"
  run_publish "$root" "$RELEASE_SHA" "$BASE_SHA"
  local count; count=$(cat "$root/push-count" 2>/dev/null || printf '0')
  local failures_before=$failures
  assert_eq every-push-rejected rc-nonzero true "$([ "$SCRIPT_RC" -ne 0 ] && echo true || echo false)"
  assert_eq every-push-rejected push-count 3 "$count"
  assert_contains every-push-rejected error 'Could not push the release commit to main' "$SCRIPT_OUT"
  [ "$failures" -eq "$failures_before" ] && echo PASS every-push-rejected || echo FAIL every-push-rejected
}

case_missing_push_token() {
  local root; root=$(mktemp -d); roots+=("$root")
  setup_case "$root"; make_release "$root"; install_reject_always_hook "$root"
  local rc_empty out_empty rc_unset out_unset
  set +e
  out_empty=$(cd "$root/work" && RELEASE_PUSH_TOKEN= timeout 60 bash "$SCRIPT" "$RELEASE_SHA" "$BASE_SHA" 2>&1); rc_empty=$?
  out_unset=$(cd "$root/work" && env -u RELEASE_PUSH_TOKEN timeout 60 bash "$SCRIPT" "$RELEASE_SHA" "$BASE_SHA" 2>&1); rc_unset=$?
  set -e
  local count; count=$(cat "$root/push-count" 2>/dev/null || printf '0')
  local failures_before=$failures
  assert_eq missing-token empty-rc-nonzero true "$([ "$rc_empty" -ne 0 ] && echo true || echo false)"
  assert_eq missing-token unset-rc-nonzero true "$([ "$rc_unset" -ne 0 ] && echo true || echo false)"
  assert_eq missing-token push-count 0 "$count"
  [ "$failures" -eq "$failures_before" ] && echo PASS missing-token || { echo "FAIL missing-token"; printf '%s\n%s\n' "$out_empty" "$out_unset"; }
}

case_first_push_succeeds
case_first_push_rejected_then_reapplied
case_every_push_rejected
case_missing_push_token

if [ "$failures" -ne 0 ]; then
  echo "$failures case(s) failed"
  exit 1
fi
echo 'All cases passed'
