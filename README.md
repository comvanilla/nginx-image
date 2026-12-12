# nginx-image

nginx mainline from nginx.org, compiled from source with OpenSSL, LuaJIT, `lua-nginx-module` (with the OpenResty Lua
libraries it ships with), Brotli and the CrowdSec Lua bouncer (with AppSec), on Debian 13 distroless, running as
uid/gid 8001.

- `sources.lock`: every source with its version, URL and sha256 (PGP keys for nginx and OpenSSL in `keys/`).
- `Dockerfile`: builds on Debian 13, keeps only the binary, the libraries it built and the Lua files.
- `ci/test.sh <image>`: the proofs every build must pass.
- `images/*.Dockerfile`: the companion images (CrowdSec agent, `lego`) pinned by digest.
- Releases: `images.env` (the image references by digest) and `SHA256SUMS`, attested by `build.yml` on `main`. A release
  whose only change is in `images/` reuses the nginx image of the previous one (`NGINX_RECIPE_SHA256` unchanged).
- `build.yml`: job `test` (every pull request and `main`, read-only token), job `refresh` (Renovate branches only,
  writes the refreshed sha256), job `release` (`main` only: GHCR, attestations, release). Actions pinned by SHA.
- `main` is protected: changes through pull requests, with the `test` check required (set once with `gh api -X PUT
  repos/comvanilla/nginx-image/branches/main/protection`, body in the pull request that introduced it).

Verify a release: `gh attestation verify SHA256SUMS -R comvanilla/nginx-image --signer-workflow
comvanilla/nginx-image/.github/workflows/build.yml --source-ref refs/heads/main`.
