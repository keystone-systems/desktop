# 2026-12-28: Export multi-user `lib.mkHome`, `shared-home-closure`, and HM-free `nixosModules`

- Guarded `home-manager.*` configuration in `flake.nix` (`nixosModules.default`) and `modules/nixos/default.nix` behind `optionalAttrs (options ? home-manager)` so NixOS hosts running out-of-band Home Manager do not need `home-manager.nixosModules` imported.
- Added `lib.mkHome` to evaluate standalone `ks/desktop` Home Manager generations for arbitrary `username` / `homeDirectory` / `stateVersion`.
- Added `legacyPackages.x86_64-linux.shared-home-closure` linking `home-manager`, `dotfile-templates`, and each username-independent shared package output directly via `pkgs.linkFarm` for airgap/ISO prebaking.
- Added `checks.x86_64-linux.mk-home-multi-user` and `checks.x86_64-linux.nixos-without-home-manager` (forcing `system.build.toplevel.drvPath` evaluation).
