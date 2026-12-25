# Standardize desktop audio realtime option and add opt-in Wine NTSync

## Summary

- Added `keystone.desktop.audio.realtime` (default `true`) to gate primary user membership in the `pipewire` group, and updated the comment in `modules/nixos/common.nix` to cover JACK and low-latency audio clients generally rather than referencing WineASIO as the sole reason.
- Preserved `services.pipewire.jack.enable = mkDefault true` and stock PipeWire quantum defaults to avoid hurting laptop battery life.
- Added opt-in `keystone.desktop.wine.ntsync.enable` (default `false`), which loads the `ntsync` kernel module and installs a `KERNEL=="ntsync", MODE="0666"` udev rule so `/dev/ntsync` is accessible to unprivileged Wine/Proton processes across kernel and systemd versions.
- Extended `eval-hyprland` in `tests/default.nix` to verify `audio.realtime = false` opt-out behavior and `wine.ntsync.enable` default-off / opt-in behavior.
