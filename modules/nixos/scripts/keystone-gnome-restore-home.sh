#!/usr/bin/env bash
# Restore the declared GNOME Home Manager profile before GNOME Shell and
# graphical user services start when returning from a sidecar Hyprland session.
set -euo pipefail

profile_root="${KS_HYPRLAND_SIDECAR_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles}"
home_profile="${profile_root}/hyprland-home"
active_marker="${profile_root}/hyprland-home.active"
hm_current="${KS_HOME_MANAGER_PROFILE:-${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/home-manager}"

current_hm="$(readlink -f "${hm_current}" 2>/dev/null || true)"
[[ -n "${current_hm}" ]] || exit 0

matched_hypr=""
if [[ -f "${active_marker}" ]]; then
  marker_gen="$(tr -d '\n' < "${active_marker}")"
  if [[ -n "${marker_gen}" && "${current_hm}" == "${marker_gen}" ]]; then
    matched_hypr="${marker_gen}"
  fi
fi
if [[ -z "${matched_hypr}" && -L "${home_profile}" ]]; then
  link_gen="$(readlink -f "${home_profile}" 2>/dev/null || true)"
  if [[ -n "${link_gen}" && "${current_hm}" == "${link_gen}" ]]; then
    matched_hypr="${link_gen}"
  fi
fi

if [[ -z "${matched_hypr}" ]]; then
  rm -f -- "${active_marker}"
  exit 0
fi

if ! command -v ks-home-apply >/dev/null 2>&1; then
  echo "keystone-gnome-restore-home: ks-home-apply is missing; cannot restore GNOME Home Manager profile" >&2
  exit 1
fi

ks-home-apply

restored_hm="$(readlink -f "${hm_current}" 2>/dev/null || true)"
if [[ "${restored_hm}" == "${matched_hypr}" ]]; then
  echo "keystone-gnome-restore-home: ks-home-apply did not replace the active Hyprland Home Manager generation" >&2
  exit 1
fi

rm -f -- "${active_marker}"
