# nginx-image

nginx mainline from nginx.org, compiled from source with OpenSSL, LuaJIT, `lua-nginx-module` (with the OpenResty Lua
libraries it ships with), Brotli and the CrowdSec Lua bouncer (with AppSec), on Debian 13 distroless, running as
uid/gid 8001.

- `sources.lock`: every source with its version, URL and sha256 (PGP keys for nginx and OpenSSL in `keys/`).
- `Dockerfile`: builds on Debian 13, keeps only the binary, the libraries it built and the Lua files.
- `ci/test.sh <image>`: the proofs every build must pass.
- `images/*.Dockerfile`: the companion images (CrowdSec agent, `lego`) pinned by digest.
- Releases: `images.env` (the image references by digest) and `SHA256SUMS`, attested by `build.yml` on `main`.

Verify a release: `gh attestation verify SHA256SUMS -R comvanilla/nginx-image --signer-workflow
comvanilla/nginx-image/.github/workflows/build.yml --source-ref refs/heads/main`.
