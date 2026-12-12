#!/bin/bash
# refresh-lock.sh [base-ref]: after Renovate bumps a *_VERSION in sources.lock, rewrites the matching *_SHA256 from a
# fresh download (trust on first download of the new version). Only the sources whose *_VERSION or *_URL line differs
# from base-ref (default origin/main) are bumped and refreshed. A source that was not bumped but whose download no
# longer matches its pinned sha256 is never re-pinned: the script names it and fails, since a replaced release
# artifact must be looked at, not absorbed into an unrelated pull request. The signature checks of fetch-sources.sh
# (nginx, OpenSSL) still run on the result; the diff is reviewed in the pull request before merge. Prints the names
# it changed.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
lock="$here/sources.lock"
base_ref="${1:-origin/main}"
base="$(git -C "$here" show "$base_ref:sources.lock")"
set -a
# shellcheck disable=SC1090
. "$lock"
set +a
changed_unbumped=""
for n in $(grep -oE '^[A-Z0-9_]+_URL=' "$lock" | sed 's/_URL=//'); do
  url_var="${n}_URL"; sum_var="${n}_SHA256"
  new="$(curl -fsSL --retry 3 "${!url_var}" | sha256sum | cut -d' ' -f1)"
  [ "$new" != "${!sum_var}" ] || continue
  if [ "$(grep -E "^${n}_(VERSION|URL)=" "$lock")" = "$(grep -E "^${n}_(VERSION|URL)=" <<<"$base" || true)" ]; then
    changed_unbumped="$changed_unbumped $n"
    continue
  fi
  sed -i.bak "s/^${n}_SHA256=.*/${n}_SHA256=${new}/" "$lock" && rm -f "$lock.bak"
  echo "$n"
done
if [ -n "$changed_unbumped" ]; then
  echo "refresh-lock: download changed without a version bump, not re-pinned:$changed_unbumped" >&2
  exit 1
fi
