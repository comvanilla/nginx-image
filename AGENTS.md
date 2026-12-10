# AGENTS.md — nginx-image

Public repository: the build of an nginx image from verified source (nginx mainline from nginx.org, OpenSSL, LuaJIT,
the OpenResty Lua modules, Brotli and the CrowdSec Lua bouncer) on Debian 13 distroless, built, tested, attested and
published on GitHub Actions (`.github/workflows/build.yml`).

- Changes only through pull requests; `main` is protected.
- Every source is pinned in `sources.lock` and verified before use (PGP signature where the project signs, sha256
  always). A source that fails verification fails the build. No distribution package in the nginx critical path.
- Nothing secret here, and nothing about the environments that use the image (domains, addresses, machine names).
- Version bumps come from Renovate pull requests; never auto-merged.
- Code, file names and commit messages in English. Commits carry no agent co-author trailer.
