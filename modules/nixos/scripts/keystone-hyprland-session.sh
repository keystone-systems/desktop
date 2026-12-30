#!/usr/bin/env bash
# GDM Wayland session entrypoint for the sidecar Hyprland/Omarchy session.
# Launches immediately when the sidecar runtime and Hyprland Home Manager
# profile are already deployed and active; otherwise opens a lightweight
# fullscreen Cage + Foot loading screen to build/activate them on demand
# before exec'ing into Hyprland.
set -euo pipefail

profile_root="${KS_HYPRLAND_SIDECAR_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles}"
runtime_profile="${profile_root}/hyprland-session"
home_profile="${profile_root}/hyprland-home"
hm_current="${KS_HOME_MANAGER_PROFILE:-${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/home-manager}"

export XDG_SESSION_CLASS=user
export XDG_CURRENT_DESKTOP=Hyprland
export XDG_SESSION_DESKTOP=Hyprland

if [[ ! -x "${runtime_profile}/bin/Hyprland" || ! -x "${runtime_profile}/bin/uwsm" || ! -x "${home_profile}/activate" ]]; then
  cage -s -- foot --fullscreen --title "Keystone — Loading Hyprland" \
    -e ks-hyprland-sidecar sync --login-splash
else
  # Ensure the Hyprland Home Manager profile is active (a GNOME Home Manager
  # update between Hyprland logins replaces the active generation).
  desired_home="$(readlink -f "${home_profile}")"
  current_home="$(readlink -f "${hm_current}" 2>/dev/null || true)"
  if [[ "${current_home}" != "${desired_home}" ]]; then
    "${home_profile}/activate"
  fi
  printf '%s\n' "${desired_home}" > "${profile_root}/hyprland-home.active"
fi

if [[ ! -x "${runtime_profile}/bin/Hyprland" || ! -x "${runtime_profile}/bin/uwsm" || ! -x "${home_profile}/activate" ]]; then
  echo "keystone-hyprland-session: Hyprland sidecar is not ready at ${profile_root}" >&2
  exit 1
fi

export PATH="${runtime_profile}/bin:${PATH}"
export XDG_DATA_DIRS="${runtime_profile}/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

exec "${runtime_profile}/bin/uwsm" start -F -D Hyprland "${runtime_profile}/bin/Hyprland"
