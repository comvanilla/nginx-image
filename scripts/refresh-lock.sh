#!/bin/bash
# refresh-lock.sh: after Renovate bumps a *_VERSION in sources.lock, rewrites the matching *_SHA256 from a fresh
# download. The signature checks of fetch-sources.sh (nginx, OpenSSL) still run on the result; the diff is reviewed
# in the pull request before merge. Prints the names it changed.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
lock="$here/sources.lock"
set -a
# shellcheck disable=SC1090
. "$lock"
set +a
for n in $(grep -oE '^[A-Z0-9_]+_URL=' "$lock" | sed 's/_URL=//'); do
  url_var="${n}_URL"; sum_var="${n}_SHA256"
  new="$(curl -fsSL --retry 3 "${!url_var}" | sha256sum | cut -d' ' -f1)"
  if [ "$new" != "${!sum_var}" ]; then
    sed -i "s/^${n}_SHA256=.*/${n}_SHA256=${new}/" "$lock"
    echo "$n"
  fi
done
