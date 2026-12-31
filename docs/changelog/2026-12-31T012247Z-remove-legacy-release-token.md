# Remove the legacy release job

Remove the release job that requires the missing static `RELEASE_TOKEN` and
runs the shared `release.mjs` script on pushes to `main`.
Keep the existing OpenBao OIDC GitHub mirror job in `.forgejo/workflows/release.yaml`
for pushes to `main`, version tags, and manual runs on those refs.

Observability and product metrics are unaffected.
