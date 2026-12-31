# Export NIXOS_OZONE_WL across desktop environments and drop obsolete CHROMIUM_FLAGS

Exported `NIXOS_OZONE_WL = "1"` as a `mkDefault` session variable in both
`modules/nixos/common.nix` and `modules/home/default.nix` (and in Hyprland's
generated `uwsm/env`), so Nixpkgs Chromium and Electron wrappers enable Wayland
consistently across Hyprland, GNOME, and Niri without per-consumer boilerplate.

Removed the obsolete `CHROMIUM_FLAGS="--enable-features=UseOzonePlatform --ozone-platform=wayland --gtk-version=4"`
export from `modules/home/hyprland.nix`: `UseOzonePlatform` was removed from
Chromium, `google-chrome-stable` ignores `CHROMIUM_FLAGS`, and a trailing
`--enable-features` switch would clobber earlier feature flags such as `Vulkan`
or `WaylandWindowDecorations` in wrappers that read it.

Added evaluation checks covering both Hyprland (`eval-hyprland`, `uwsm/env`,
`homeStandalone`) and GNOME (`eval-gnome`, `homeStandaloneGnome`).

Observability: N/A
Product metrics: N/A
