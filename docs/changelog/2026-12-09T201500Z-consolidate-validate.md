# One validate workflow, fast flake checks

CI is now three workflows: `validate.yaml`, `agent.yaml` and `release.yaml`. `validate.yaml` (named `Validate`) replaces `validate.yml` and runs two parallel jobs on `runner-latest`: `flake-check` runs `nix flake check`, and `shellcheck` lints every tracked `*.sh` file. Both run on every same-repository pull request, drafts included, so the `edited` trigger is gone. The status contexts are now `Validate / flake-check (pull_request)` and `Validate / shellcheck (pull_request)`; branch protection still names the old `Desktop native checks / desktop (pull_request)` and needs updating by a human.

`nix flake check` is now a fast tier. Two name lists in `flake.nix` move nine tests out of `checks`:

- `vmTests.template-dotfiles-twin`, the NixOS VM test, which needs KVM. CI already skipped it.
- `buildTests.{desktop-hyprland-lua,desktop-main-menu-entries,dpms-dispatch-contract,home-standalone,quattro-readonly-command-properties,quattro-runtime-contract,remote-desktop-contract,template-binaries}`. On a cold store these compile Hyprland, Quickshell, hypr-rdp or the terminal AI tools.

CI no longer runs those eight build tests. Run them by hand, for example `nix build -L .#buildTests.home-standalone`; the README lists the commands.

`bin/check-native` and `bin/check-nix` are deleted. Their work moved as follows:

- Nix parsing: a new `formatting` flake check runs `nixfmt --check` on every `.nix` file. `modules/home/ai-apps.nix` was reformatted to pass.
- `bash -n`: replaced by the `shellcheck` job.
- Template lint and the two Python script tests: already the `template-lint`, `desktop-timezone` and `desktop-power-debug-log` flake checks.

Shellcheck found one bug. The fingerprint menu's delete action built its command with an unescaped `%s`, so it ran `fprintd-delete` with an empty user name. It now passes the user. Two intentional patterns in `keystone-menu.sh` and `keystone-printer-menu.sh` carry `shellcheck disable` comments.

This workflow edit requires human CODEOWNER review. No desktop session or host activation is performed.
