# Gate Hyprland-only user units and add GNOME + Hyprland digital twin screenshot evidence

- Gated every Hyprland-only Home Manager user service (`hyprpaper`, `hyprsunset`, `hyprpolkitagent`, `keystone-hypr-rdp`, `keystone-hyprland-power-log`, `omarchy-shell`, `mako`, `swayosd`, `walker`, `elephant`, `wl-clip-persist`, `clipse-listen`, alongside `hypridle`) with `ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE`, and enforced this invariant in `checks.x86_64-linux.desktop-session-lifecycle`.
- Fixed `modules/home/theming/default.nix` so `terminal` and `desktop` theme catalogs use `builtins.path` store references carrying Nix string context into standalone VM/fresh-host closures.
- Added booted QEMU/KVM digital twin VM tests for both desktop environments (`vmTests.gnome-digital-twin` and `vmTests.hyprland-digital-twin`) with strict PNG pixel/dimension/distinctness validation and `manifest.json` generation (`tests/lib/twin_evidence.py`).
  - `gnome-digital-twin` enables `services.hypridle.enable = true` to reproduce chooser/sidecar hosts and asserts `hypridle.service` stays cleanly skipped (`ActiveState=inactive`, `ConditionResult=no`, `Result=success`) with 0 failed systemd user units, capturing `gnome-desktop.png`, `gnome-overview.png`, and `gnome-terminal.png`.
  - `hyprland-digital-twin` boots greetd/UWSM through fail-closed `keystone-startup-lock.service`, unlocks `hyprlock-startup`, asserts `hypridle.service`, `walker.service`, `elephant.service`, `omarchy-shell.service`, `hyprpaper.service`, and `mako.service` are active with 0 failed user units, verifies `omarchy-shell` IPC and `hyprctl` monitors, and captures `hyprland-startup-lock.png`, `hyprland-terminal.png` (Ghostty), and `hyprland-launcher.png` (Wofi `drun` + themed Mako notification).
- Wired `digital-twin-evidence` in `.forgejo/workflows/validate.yaml` and `release-evidence` in `.forgejo/workflows/release.yaml` to build both digital twins and upload screenshot + manifest artifacts for GNOME and Hyprland.

Observability: N/A
Product metrics: N/A
