# Consolidate Forgejo workflows

Move GitHub mirroring to the release workflow. The mirror retains its main and v-tag triggers and job-level OIDC. Release proposal jobs stay main-only.

Merge after the prerequisite OpenBao and Kubernetes identity changes are active. https://git.ncrmro.com/ncrmro/ks-config/pulls/1065

Observability and product metrics are unaffected.
