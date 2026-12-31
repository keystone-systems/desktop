# Scope hypridle to Hyprland sessions

Remove the obsolete GNOME stub warning. GNOME supports an optional Hyprland
sidecar session.

The NixOS and Home Manager hypridle units now require the Hyprland instance
signature in the user manager environment. UWSM imports the signature before
activating the graphical session. GNOME can reach the same graphical target
without starting hypridle and exhausting its restart limit.

The flake checks cover both unit definitions and the NixOS drop-in on a GNOME
sidecar host with the system service enabled.

- Observability: N/A
- Product metrics: N/A
