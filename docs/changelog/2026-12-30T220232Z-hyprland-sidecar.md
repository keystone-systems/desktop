# Add a Hyprland sidecar session for GDM

`keystone.hyprlandSidecar.enable` adds a Hyprland session to GDM on GNOME hosts.
The launcher can prepare the Hyprland runtime and activate its Home Manager
generation from a consumer flake. Returning to GNOME requires a successful
restore of the declared GNOME generation before the GNOME session starts.

Set `keystone.hyprlandSidecar.flake` to the runtime checkout path or flake
reference. By default, the launcher uses the system flake marker. The consumer
exports the desktop flake's `hyprland-session-runtime` package or sets
`runtimeAttribute` to another runtime output. Set `homeAttributePattern` to the
consumer's Home Manager key, with optional `{user}` and `{host}` substitutions.
The default is `{user}@{host}-hyprland`. The consumer supplies `ks-home-apply`
on the system PATH to restore its GNOME Home Manager generation.

The low battery service and timer now require a `BAT*` power supply in sysfs.

The flake checks evaluate GNOME and Hyprland session wiring and exercise the
sidecar in a headless fixture. Live GDM login is outside this validation.
