#!/bin/bash
# test-refresh-lock.sh: proofs of scripts/refresh-lock.sh, offline (file:// sources in a throwaway git repository).
# A bumped source gets its sha256 refreshed; a source that was not bumped but whose download changed is never
# re-pinned: the script fails and names it. Prints PASS/FAIL per proof; exits 1 on any FAIL.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failed=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; failed=$((failed + 1)); }
sum() { sha256sum "$1" | cut -d' ' -f1; }

repo="$work/repo"; src="$work/src"
mkdir -p "$repo/scripts" "$src"
cp "$here/scripts/refresh-lock.sh" "$repo/scripts/"
echo "alpha 1.0" > "$src/alpha-1.0.tar.gz"
echo "beta 2.0" > "$src/beta-2.0.tar.gz"
cat > "$repo/sources.lock" <<EOF
ALPHA_VERSION=1.0
ALPHA_URL=file://$src/alpha-\${ALPHA_VERSION}.tar.gz
ALPHA_SHA256=$(sum "$src/alpha-1.0.tar.gz")

BETA_VERSION=2.0
BETA_URL=file://$src/beta-\${BETA_VERSION}.tar.gz
BETA_SHA256=$(sum "$src/beta-2.0.tar.gz")
EOF
git -C "$repo" init -q -b main
git -C "$repo" -c user.name=t -c user.email=t@example.test add -A
git -C "$repo" -c user.name=t -c user.email=t@example.test commit -qm base
git -C "$repo" update-ref refs/remotes/origin/main HEAD
beta_pinned="$(sum "$src/beta-2.0.tar.gz")"

# Renovate bumps alpha; beta's download is replaced upstream without a version change.
echo "alpha 1.1" > "$src/alpha-1.1.tar.gz"
echo "beta 2.0, replaced" > "$src/beta-2.0.tar.gz"
sed -i.bak 's/^ALPHA_VERSION=1.0$/ALPHA_VERSION=1.1/' "$repo/sources.lock" && rm "$repo/sources.lock.bak"

out="$("$repo/scripts/refresh-lock.sh" 2>&1)"; rc=$?
grep -qx "ALPHA_SHA256=$(sum "$src/alpha-1.1.tar.gz")" "$repo/sources.lock" \
  && pass "bumped source gets its sha256 refreshed" || fail "bumped source not refreshed"
grep -qx "BETA_SHA256=$beta_pinned" "$repo/sources.lock" \
  && pass "unbumped source keeps its pinned sha256" || fail "unbumped source re-pinned to its new download"
[ "$rc" -ne 0 ] && grep -q BETA <<<"$out" \
  && pass "changed download of an unbumped source fails the refresh, naming it" \
  || fail "refresh exited $rc without naming the changed unbumped source: $out"

# Without the unbumped change, the refresh succeeds and prints only the bumped name.
echo "beta 2.0" > "$src/beta-2.0.tar.gz"
git -C "$repo" checkout -q -- sources.lock
sed -i.bak 's/^ALPHA_VERSION=1.0$/ALPHA_VERSION=1.1/' "$repo/sources.lock" && rm "$repo/sources.lock.bak"
out="$("$repo/scripts/refresh-lock.sh" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && [ "$out" = ALPHA ] && pass "clean bump: exit 0, prints only ALPHA" \
  || fail "clean bump: exit $rc, output: $out"

[ "$failed" -eq 0 ] || exit 1
