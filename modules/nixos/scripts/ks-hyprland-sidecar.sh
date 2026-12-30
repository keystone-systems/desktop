#!/usr/bin/env bash
# Manage the out-of-band Hyprland/Omarchy sidecar runtime and Home Manager
# profile alongside a GNOME-only OS/desktop/terminal build.
set -euo pipefail

profile_root="${KS_HYPRLAND_SIDECAR_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles}"
runtime_profile="${profile_root}/hyprland-session"
home_profile="${profile_root}/hyprland-home"
active_marker="${profile_root}/hyprland-home.active"

resolve_flake() {
  if [[ -n "${KS_HYPRLAND_SIDECAR_FLAKE:-}" ]]; then
    printf '%s\n' "${KS_HYPRLAND_SIDECAR_FLAKE}"
    return 0
  fi
  if [[ -n "${KS_SIDECAR_FLAKE:-}" ]]; then
    printf '%s\n' "${KS_SIDECAR_FLAKE}"
    return 0
  fi
  if [[ -s /run/current-system/keystone-system-flake ]]; then
    tr -d '\n' < /run/current-system/keystone-system-flake
    printf '\n'
    return 0
  fi
  echo "ks-hyprland-sidecar: set keystone.hyprlandSidecar.flake or configure the system flake path" >&2
  return 1
}

resolve_host() {
  if [[ -n "${KS_HYPRLAND_SIDECAR_HOST:-}" ]]; then
    printf '%s\n' "${KS_HYPRLAND_SIDECAR_HOST}"
    return 0
  fi
  hostname -s 2>/dev/null || hostname
}

usage() {
  cat >&2 <<'EOF'
Usage: ks-hyprland-sidecar <status|sync|activate|remove> [--login-splash]
EOF
}

cmd="${1:-status}"
shift || true
login_splash=false
while (( $# > 0 )); do
  case "$1" in
    --login-splash) login_splash=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'ks-hyprland-sidecar: unknown argument: %s\n' "$1" >&2; usage; exit 2 ;;
  esac
done

case "${cmd}" in
  status)
    printf 'runtime: %s\n' "$(readlink -f "${runtime_profile}" 2>/dev/null || echo 'not installed')"
    printf 'home:    %s\n' "$(readlink -f "${home_profile}" 2>/dev/null || echo 'not installed')"
    ;;
  sync|activate)
    flake="$(resolve_flake)"
    host="$(resolve_host)"
    user="${USER:-$(id -un)}"
    default_home_attr='{user}@{host}-hyprland'
    home_attr="${KS_SIDECAR_HOME_ATTR_PATTERN:-${default_home_attr}}"
    home_attr="${home_attr//\{user\}/${user}}"
    home_attr="${home_attr//\{host\}/${host}}"
    if [[ ! "${home_attr}" =~ ^[a-zA-Z0-9_@.+-]+$ ]]; then
      echo "ks-hyprland-sidecar: invalid Home Manager attribute: ${home_attr}" >&2
      exit 2
    fi
    runtime_attr="${KS_SIDECAR_RUNTIME_ATTR:-hyprland-session-runtime}"
    mkdir -p "${profile_root}"

    runtime_staging="${runtime_profile}.staging"
    home_staging="${home_profile}.staging"
    cleanup() {
      rm -f -- "${runtime_staging}" "${home_staging}"
    }
    trap cleanup EXIT

    if [[ "${login_splash}" == true ]]; then
      clear 2>/dev/null || true
      printf '\n  Keystone — Preparing Hyprland session\n'
      printf '  Flake: %s (%s)\n\n' "${flake}" "${home_attr}"
    fi

    # Build both outputs into staging GC-root links before publishing either.
    if ! runtime_out="$(nix build --out-link "${runtime_staging}" --print-out-paths "${flake}#${runtime_attr}")"; then
      if [[ "${login_splash}" == true ]]; then
        printf '\n  Failed to build Hyprland sidecar runtime. Returning to login...\n' >&2
        sleep "${KS_HYPRLAND_SIDECAR_ERROR_SLEEP:-8}"
      fi
      exit 1
    fi

    if ! home_out="$(nix build --out-link "${home_staging}" --print-out-paths "${flake}#homeConfigurations.\"${home_attr}\".activationPackage")"; then
      if [[ "${login_splash}" == true ]]; then
        printf '\n  Failed to build Hyprland Home Manager profile. Returning to login...\n' >&2
        sleep "${KS_HYPRLAND_SIDECAR_ERROR_SLEEP:-8}"
      fi
      exit 1
    fi

    if [[ "${cmd}" == "activate" || "${login_splash}" == true ]]; then
      if [[ "${login_splash}" == true ]]; then
        printf '  Activating Hyprland user profile...\n'
      fi
      if ! "${home_out}/activate"; then
        if [[ "${login_splash}" == true ]]; then
          printf '\n  Failed to activate Hyprland user profile. Returning to login...\n' >&2
          sleep "${KS_HYPRLAND_SIDECAR_ERROR_SLEEP:-8}"
        fi
        exit 1
      fi
      printf '%s\n' "${home_out}" > "${active_marker}"
    fi

    # Publish registered Nix GC roots only after both builds (and activation) succeed.
    nix build --out-link "${home_profile}" "${home_out}" >/dev/null
    nix build --out-link "${runtime_profile}" "${runtime_out}" >/dev/null
    rm -f -- "${runtime_staging}" "${home_staging}"
    trap - EXIT

    if [[ "${login_splash}" == true ]]; then
      printf '\n  Hyprland sidecar ready. Launching session...\n'
    fi
    ;;
  remove)
    hm_current="${KS_HOME_MANAGER_PROFILE:-${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/home-manager}"
    current_hm="$(readlink -f "${hm_current}" 2>/dev/null || true)"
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
    if [[ -n "${matched_hypr}" ]]; then
      if ! command -v ks-home-apply >/dev/null 2>&1; then
        echo "ks-hyprland-sidecar: ks-home-apply is required to restore GNOME before removing the active Hyprland sidecar" >&2
        exit 1
      fi
      ks-home-apply
      restored_hm="$(readlink -f "${hm_current}" 2>/dev/null || true)"
      if [[ "${restored_hm}" == "${matched_hypr}" ]]; then
        echo "ks-hyprland-sidecar: failed to restore GNOME Home Manager profile; keeping sidecar links" >&2
        exit 1
      fi
    fi
    rm -f -- "${runtime_profile}" "${home_profile}" "${active_marker}"
    ;;
  *)
    usage
    exit 2
    ;;
esac
