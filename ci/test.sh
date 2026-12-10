#!/bin/bash
# test.sh <image>: the proofs every build must pass (spec: infra docs/specs/2026-12-07-08-edge-vm-design.md 4.1).
# Needs docker, openssl, curl and readelf on the runner. Prints PASS/FAIL per proof; exits 1 on any FAIL.
set -uo pipefail
image="$1"
here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
. <(grep -E '^[A-Z0-9_]+_VERSION=' "$here/sources.lock")
work="$(mktemp -d)"; name="nginx-test-$$"
trap 'docker rm -f "$name" >/dev/null 2>&1; rm -rf "$work"' EXIT
failed=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; failed=$((failed + 1)); }
nx() { docker run --rm --entrypoint /usr/sbin/nginx -v "$work/certs:/etc/nginx/certs:ro" "$image" "$@"; }

mkdir -p "$work/certs/example"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 -subj /CN=probe.example.test \
  -keyout "$work/certs/example/privkey.pem" -out "$work/certs/example/fullchain.pem" 2>/dev/null
chmod 0644 "$work/certs/example/"*.pem

v="$(nx -V 2>&1)"
grep -q "nginx/$NGINX_VERSION\$" <<<"$(head -1 <<<"$v")" && pass "version $NGINX_VERSION" || fail "version: $(head -1 <<<"$v")"
grep -q "built with OpenSSL $OPENSSL_VERSION" <<<"$v" && pass "OpenSSL $OPENSSL_VERSION built in" \
  || fail "OpenSSL: $(grep -o 'built with OpenSSL [^ ]*' <<<"$v")"
grep -q 'ngx_brotli' <<<"$v" && pass "brotli module" || fail "no brotli module"
grep -q 'lua-nginx-module' <<<"$v" && pass "lua module" || fail "no lua module"

t="$(nx -t 2>&1)" && pass "nginx -t on the example configuration" || fail "nginx -t: $(tail -3 <<<"$t")"

docker run -d --name "$name" -p 127.0.0.1:18080:8080 -p 127.0.0.1:18443:8443 \
  -v "$work/certs:/etc/nginx/certs:ro" "$image" >/dev/null
sleep 3
uids="$(docker top "$name" -eo pid,uid,comm | awk 'NR > 1 {print $2}' | sort -u | tr '\n' ' ')"
[ "$uids" = "8001 " ] && pass "every process runs as uid 8001" || fail "process uids: $uids"

code="$(curl -sk -o "$work/body" -D "$work/headers" -w '%{http_code}' --resolve probe.example.test:18443:127.0.0.1 \
  https://probe.example.test:18443/)"
[ "$code" = 200 ] && pass "known name answers 200" || fail "known name: HTTP $code"
grep -qi '^x-robots-tag: noindex, nofollow' "$work/headers" && pass "X-Robots-Tag noindex, nofollow" \
  || fail "no X-Robots-Tag"
curl -sk --resolve unknown.example.test:18443:127.0.0.1 https://unknown.example.test:18443/ -o /dev/null
rc=$?; [ "$rc" = 35 ] && pass "unknown name: TLS handshake refused" || fail "unknown name on 443: curl exit $rc"
curl -s -H 'Host: unknown.example.test' http://127.0.0.1:18080/ -o /dev/null
rc=$?; [ "$rc" = 52 ] && pass "unknown name: no reply on 80" || fail "unknown name on 80: curl exit $rc"
logs="$(docker logs "$name" 2>&1)"
grep -q '\[Crowdsec\] Initialisation done' <<<"$logs" && ! grep -qE '\[emerg\]|init_by_lua error' <<<"$logs" \
  && pass "CrowdSec bouncer initialised" || fail "bouncer: $(grep -E 'emerg|error|Crowdsec' <<<"$logs" | tail -3)"

# Shared libraries: only the C library family from the base, or what the build put in /usr/local/lib.
docker cp "$name:/usr/sbin/nginx" "$work/nginx" >/dev/null
bad=""
for lib in $(readelf -d "$work/nginx" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p'); do
  case "$lib" in
    libc.so.*|libm.so.*|libgcc_s.so.*|libcrypt.so.*|libdl.so.*|libpthread.so.*|ld-linux*) ;;
    libluajit-5.1.so.*) docker cp "$name:/usr/local/lib/$lib" "$work/" >/dev/null 2>&1 || bad="$bad $lib(missing)" ;;
    *) bad="$bad $lib" ;;
  esac
done
[ -z "$bad" ] && pass "no shared library from a distribution package besides the C library" || fail "libraries:$bad"

echo "${failed} failed"
[ "$failed" = 0 ]
