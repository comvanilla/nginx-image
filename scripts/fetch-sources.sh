#!/bin/bash
# fetch-sources.sh <dir>: downloads every source of sources.lock into <dir>, checks each sha256 and, for nginx and
# OpenSSL, the PGP signature with the keys in keys/. Any mismatch stops with an error and leaves nothing unverified.
set -euo pipefail
dest="$1"
here="$(cd "$(dirname "$0")/.." && pwd)"
set -a
# shellcheck disable=SC1091
. "$here/sources.lock"
set +a
mkdir -p "$dest"
gnupg="$(mktemp -d)"; trap 'rm -rf "$gnupg"' EXIT
names="$(grep -oE '^[A-Z0-9_]+_URL=' "$here/sources.lock" | sed 's/_URL=//')"
for n in $names; do
  url_var="${n}_URL"; sum_var="${n}_SHA256"; url="${!url_var}"; sum="${!sum_var}"
  file="$dest/$n.tar.gz"
  curl -fsSL --retry 3 -o "$file" "$url"
  echo "$sum  $file" | sha256sum -c --quiet - || { echo "sha256 mismatch: $n $url" >&2; exit 1; }
done
verify_sig() { # <name> <keyring files...>
  local n="$1"; shift
  local url_var="${n}_URL"
  curl -fsSL --retry 3 -o "$dest/$n.tar.gz.asc" "${!url_var}.asc"
  gpg --homedir "$gnupg" --batch --quiet --dearmor -o "$gnupg/$n.gpg" < <(cat "$@")
  gpgv --keyring "$gnupg/$n.gpg" "$dest/$n.tar.gz.asc" "$dest/$n.tar.gz"
}
verify_sig NGINX "$here"/keys/nginx-*.key
verify_sig OPENSSL "$here/keys/openssl.asc"
echo "all sources verified"
