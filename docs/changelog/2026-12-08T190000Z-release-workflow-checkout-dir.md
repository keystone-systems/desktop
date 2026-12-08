# Release workflow enters its checkout itself

The release step used `working-directory: target`, which fails on `runner-latest` with
`mkdir: cannot create directory 'target': Permission denied`. The step now runs
`cd "$GITHUB_WORKSPACE/target"` first instead.
