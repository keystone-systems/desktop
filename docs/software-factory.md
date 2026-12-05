# desktop software factory

Shared policy and implementation: https://git.ncrmro.com/ncrmro/agents/pulls/4
Tracking: https://git.ncrmro.com/ncrmro/agents/issues/3

Authored records: `docs/changelog/YYYY-MM-DDTHHMMSSZ-*.md` (UTC).
Release notes: conventional commits → git-cliff → rolling release PR → human merge → version tag and Forgejo release. Curated history is preserved.

Keep main review/CI checks. Guard `v*` tags and publication with a dedicated `ks-release-publisher` and separate `RELEASE_TOKEN`; implementation/review bots must not be tag publishers. Do not protect release proposal branches. Publication verifies the human merger and exact commit. Release-object permissions still need live verification.

Enrollment remains pending review, credential approval and live verification. Shared tooling is pinned to canonical main commit `48d21c100ed5cc26fab91895d22b98b1e03eda1c`. ks-config already consumes platform main through ks-dev; no machine activation is included.

## Activation switch

New agent/release jobs are disabled until the repository variable SOFTWARE_FACTORY_ENABLED is true. Leave it unset while credentials, bot access, main review checks and v* tag guards are pending. Configure and verify these first, then enable the variable. The triage job in `.forgejo/workflows/agent.yml` assigns newly opened issues to Luce while the factory is disabled. It yields to the shared action when the factory is enabled; there is no separate issue-triage workflow. This merge does not configure credentials or activate the factory.

Set SOFTWARE_FACTORY_ENABLED per repository, never at organization scope. A failed stale publication still refreshes the proposal before reporting failure; review and merge that replacement. Explicit recovery requires an actual same-repository release PR.
