# lego, the ACME client of the deployments (DNS-01). Pinned by digest; Renovate bumps it; the release carries the
# reference to the deployment. A change here alone reuses the nginx image of the previous release.
FROM docker.io/goacme/lego:v5.10.0@sha256:433f118def4a00a75abe7737ae28e26f03e5250ae14a5f5195b471371c0eaef2
