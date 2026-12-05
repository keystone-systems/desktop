# Consolidated runners

Ordinary checks, release and forwarding jobs use runner-latest with its shared NVMe Nix and package caches. Agent jobs use agents-latest-spark and the pinned profile image with preinstalled Pi. Agent and release tooling pin merged agents PR 9 (48d21c100ed5cc26fab91895d22b98b1e03eda1c), whose actual local-inference readiness checks passed. The agent profile enforces concurrency one and blocks external inference endpoints.

Existing checks, event gates, identities and merge policies are unchanged. CI must pass on the new runner; human CODEOWNER review remains required for these workflow edits. No desktop session or host activation is performed.
