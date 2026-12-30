# Resolve ks-home-apply during GNOME session restore

The GNOME restore user service explicitly adds the active NixOS system profile
to its PATH. Keystone OS installs `ks-home-apply` there for out-of-band Home
Manager, so switching back from Hyprland can restore the GNOME generation
before `gnome-session-pre.target` without depending on the login environment.

The sidecar flake check asserts that the evaluated unit has the system profile
in its PATH and exercises GNOME restoration with a headless fixture.

- Observability: N/A
- Product metrics: N/A
