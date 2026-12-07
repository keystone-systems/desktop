# Nix checks: VM skip and lock-recovery race

The first `nix-checks` runs failed on two pre-existing problems.

`template-dotfiles-twin` is a NixOS VM test, which needs the `kvm` system feature. Ocean's shared Nix daemon does not provide it. `bin/check-nix` now skips `vm-test-run-*` checks when `CHECK_NIX_SKIP_KVM=1` and lists them as SKIP; the CI job sets that variable. Drop it once a kvm-capable builder is attached.

`desktop-lock-recovery` waited for the lid waiter by probing its singleton lock with `flock`. When the probe held the lock just as the waiter started, the waiter exited as a duplicate, so the test timed out. It failed on both CI and a local ZFS-backed sandbox. `/proc/locks` is not a usable replacement because that sandbox does not list flock locks. The test now resets the fake `busctl` LidClosed query count before starting each waiter and waits for the first query, which the waiter makes only after taking the lock. The bound is 10 seconds. Three fresh local builds passed. `keystone-suspend` itself is unchanged.
