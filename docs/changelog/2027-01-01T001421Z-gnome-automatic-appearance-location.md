# Fix GNOME automatic appearance location and terminal theme catalog

- Set `dconf.settings."org/gnome/system/location".enabled = lib.mkDefault true`
  when `keystone.desktop.automaticAppearance` is enabled on GNOME. GNOME
  defaults Location Services to `false`, causing Night Theme Switcher's GeoClue
  query for `org.gnome.Shell` to fail on startup and persist
  `manual-schedule = true` (06:00-20:00).
- Prepend the built-in `terminal` theme catalog with `lib.mkBefore` on GNOME so
  consumers appending custom catalogs via `lib.mkAfter` do not drop the
  built-in `catppuccin-latte` / `tokyo-night` terminal themes used by
  `keystone-theme-switch --system` and `keystone-theme-appearance.service`.
- Added the `gnome-automatic-appearance` evaluation check covering default
  GNOME wiring, `automaticAppearance = false` opt-out, consumer `dconf.settings`
  and `theme.catalogs` merging, and Hyprland isolation.
- Documented the paired location opt-out and one-time `manual-schedule` reset
  for profiles that previously hit a GeoClue error.

Observability: N/A. Product metrics: N/A.
