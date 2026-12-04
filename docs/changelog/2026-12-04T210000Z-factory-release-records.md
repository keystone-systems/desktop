# Factory change records and release ownership

Keep authored change records in `docs/changelog/YYYY-MM-DDTHHMMSSZ-*.md`.
Release notes and versions come from conventional commits through the release-please-style git-cliff flow, independently of those records. The release helper only writes `.release/base`, `.release/version` and `.release/notes.md`; it never rewrites curated CHANGELOG.md files.

Guard v* tags with a dedicated ks-release-publisher identity and the human owner, not the implementation/review bots. RELEASE_TOKEN is a separate publisher secret. Publication still requires the exact release PR to have been merged by a configured human. No release/* branch rule is installed; main retains ordinary review and CI requirements. Forgejo release API authorization must be verified live; tag protection alone does not prove release-object protection.

Validation: shared release integration preserves an existing curated changelog. Runtime credentials and permissions remain unapplied.
