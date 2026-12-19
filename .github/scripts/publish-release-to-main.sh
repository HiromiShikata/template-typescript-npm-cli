#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

if [ -z "${RELEASE_PUSH_TOKEN:-}" ]; then
  echo "::error::RELEASE_PUSH_TOKEN is required" >&2
  exit 1
fi

RELEASE_SHA="$1"
BASE_SHA="$2"
git reset --hard "$RELEASE_SHA"
if ! git config user.name >/dev/null; then git config user.name "github-actions[bot]"; fi
if ! git config user.email >/dev/null; then git config user.email "41898282+github-actions[bot]@users.noreply.github.com"; fi
AUTH="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$RELEASE_PUSH_TOKEN" | base64 -w0)"

for attempt in 1 2 3; do
  if git -c "http.https://github.com/.extraheader=$AUTH" push origin HEAD:main; then
    exit 0
  fi
  echo "Release push attempt $attempt was rejected; re-applying onto the latest main"
  git -c "http.https://github.com/.extraheader=$AUTH" fetch origin main
  if ! bash "$HERE/reapply-release-on-main.sh" "$RELEASE_SHA" "$BASE_SHA"; then
    echo "::error::Could not re-apply the release onto the latest main" >&2
    exit 1
  fi
done

echo "::error::Could not push the release commit to main after 3 attempts" >&2
exit 1
