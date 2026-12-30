#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="${REPO_ROOT:-$(cd "${script_dir}/.." && pwd -P)}"
bash_bin="$(command -v bash)"

export USER=alice
export KS_SIDECAR_HOME_ATTR_PATTERN='desktop.{host}.{user}'
export KS_SIDECAR_RUNTIME_ATTR='packages.x86_64-linux.sidecar-runtime'
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/profiles" "$tmp/runtime/bin" "$tmp/runtime/share" "$tmp/home" "$tmp/gnome-home"
cat > "$tmp/runtime/bin/Hyprland" <<EOF
#!${bash_bin}
exit 0
EOF
cat > "$tmp/runtime/bin/uwsm" <<EOF
#!${bash_bin}
printf 'UWSM_EXEC:%s\n' "\$*" >> "\${TEST_LOG}"
EOF
cat > "$tmp/home/activate" <<EOF
#!${bash_bin}
if [[ "\${FAIL_ACTIVATE:-0}" == "1" ]]; then
  exit 1
fi
ln -sfn "$tmp/home" "$tmp/profiles/home-manager"
printf 'HOME_ACTIVATED\n' >> "\${TEST_LOG}"
EOF
chmod +x "$tmp/runtime/bin/Hyprland" "$tmp/runtime/bin/uwsm" "$tmp/home/activate"

cat > "$tmp/bin/nix" <<EOF
#!${bash_bin}
out_link=""
target=""
while (( \$# > 0 )); do
  case "\$1" in
    --out-link) out_link="\$2"; shift 2 ;;
    --print-out-paths|build) shift ;;
    *) target="\$1"; shift ;;
  esac
done
case "\$target" in
  "$tmp/flake#packages.x86_64-linux.sidecar-runtime"|"$tmp/runtime")
    [[ -n "\$out_link" ]] && ln -sfn "$tmp/runtime" "\$out_link"
    printf '%s\n' "$tmp/runtime"
    ;;
  "$tmp/flake#homeConfigurations.\"desktop.desktop-test.alice\".activationPackage"|"$tmp/home")
    if [[ "\${FAIL_HOME_BUILD:-0}" == "1" ]]; then
      exit 1
    fi
    [[ -n "\$out_link" ]] && ln -sfn "$tmp/home" "\$out_link"
    printf '%s\n' "$tmp/home"
    ;;
  *) exit 1 ;;
esac
EOF
cat > "$tmp/bin/cage" <<EOF
#!${bash_bin}
printf 'CAGE_SPLASH\n' >> "\${TEST_LOG}"
shift # -s
shift # --
exec "\$@"
EOF
cat > "$tmp/bin/foot" <<EOF
#!${bash_bin}
while (( \$# > 0 )); do
  if [[ "\$1" == "-e" ]]; then shift; exec "\$@"; fi
  shift
done
EOF
cat > "$tmp/bin/ks-hyprland-sidecar" <<EOF
#!${bash_bin}
exec "${bash_bin}" "${repo_root}/modules/nixos/scripts/ks-hyprland-sidecar.sh" "\$@"
EOF
cat > "$tmp/bin/ks-home-apply" <<EOF
#!${bash_bin}
if [[ "\${FAIL_GNOME_RESTORE:-0}" == "1" ]]; then
  exit 1
fi
ln -sfn "$tmp/gnome-home" "$tmp/profiles/home-manager"
printf 'GNOME_RESTORED\n' >> "\${TEST_LOG}"
EOF
chmod +x "$tmp/bin/nix" "$tmp/bin/cage" "$tmp/bin/foot" "$tmp/bin/ks-hyprland-sidecar" "$tmp/bin/ks-home-apply"

# 1. Failed home build on cold start: runtime must NOT be published
export TEST_LOG="$tmp/fail.log"
: > "$TEST_LOG"
if PATH="$tmp/bin:$PATH" \
  FAIL_HOME_BUILD=1 \
  KS_HYPRLAND_SIDECAR_DIR="$tmp/profiles" \
  KS_HOME_MANAGER_PROFILE="$tmp/profiles/home-manager" \
  KS_SIDECAR_FLAKE="$tmp/flake" \
  KS_HYPRLAND_SIDECAR_HOST="desktop-test" \
  KS_HYPRLAND_SIDECAR_ERROR_SLEEP="0" \
    "${bash_bin}" "${repo_root}/modules/nixos/scripts/keystone-hyprland-session.sh"; then
  echo "Expected failure when home build fails" >&2
  exit 1
fi
if [[ -e "$tmp/profiles/hyprland-session" || -L "$tmp/profiles/hyprland-session" ]]; then
  echo "Runtime profile was published despite home build failure" >&2
  exit 1
fi

# 2. Cold start: sidecar absent -> launches Cage+Foot splash, builds+activates, publishes GC roots, then execs uwsm
export TEST_LOG="$tmp/cold.log"
: > "$TEST_LOG"
PATH="$tmp/bin:$PATH" \
KS_HYPRLAND_SIDECAR_DIR="$tmp/profiles" \
KS_HOME_MANAGER_PROFILE="$tmp/profiles/home-manager" \
KS_SIDECAR_FLAKE="$tmp/flake" \
KS_HYPRLAND_SIDECAR_HOST="desktop-test" \
KS_HYPRLAND_SIDECAR_ERROR_SLEEP="0" \
  "${bash_bin}" "${repo_root}/modules/nixos/scripts/keystone-hyprland-session.sh"

grep -qFx 'CAGE_SPLASH' "$TEST_LOG"
grep -qFx 'HOME_ACTIVATED' "$TEST_LOG"
grep -q 'UWSM_EXEC:start -F -D Hyprland ' "$TEST_LOG"

# 3. Warm start while Hyprland HM is already active -> skips splash and re-activation
export TEST_LOG="$tmp/warm.log"
: > "$TEST_LOG"
PATH="$tmp/bin:$PATH" \
KS_HYPRLAND_SIDECAR_DIR="$tmp/profiles" \
KS_HOME_MANAGER_PROFILE="$tmp/profiles/home-manager" \
KS_SIDECAR_FLAKE="$tmp/flake" \
KS_HYPRLAND_SIDECAR_HOST="desktop-test" \
  "${bash_bin}" "${repo_root}/modules/nixos/scripts/keystone-hyprland-session.sh"

if grep -qFx 'CAGE_SPLASH' "$TEST_LOG"; then
  echo "Unexpected CAGE_SPLASH on warm start" >&2
  exit 1
fi
if grep -qFx 'HOME_ACTIVATED' "$TEST_LOG"; then
  echo "Unexpected HOME_ACTIVATED when Hyprland HM already active" >&2
  exit 1
fi
grep -q 'UWSM_EXEC:start -F -D Hyprland ' "$TEST_LOG"

# 4. Warm start after a GNOME HM update replaced active generation -> re-activates Hyprland HM before uwsm
ln -sfn "$tmp/gnome-home" "$tmp/profiles/home-manager"
export TEST_LOG="$tmp/warm-reactivate.log"
: > "$TEST_LOG"
PATH="$tmp/bin:$PATH" \
KS_HYPRLAND_SIDECAR_DIR="$tmp/profiles" \
KS_HOME_MANAGER_PROFILE="$tmp/profiles/home-manager" \
KS_SIDECAR_FLAKE="$tmp/flake" \
KS_HYPRLAND_SIDECAR_HOST="desktop-test" \
  "${bash_bin}" "${repo_root}/modules/nixos/scripts/keystone-hyprland-session.sh"

if grep -qFx 'CAGE_SPLASH' "$TEST_LOG"; then
  echo "Unexpected CAGE_SPLASH on warm reactivate" >&2
  exit 1
fi
grep -qFx 'HOME_ACTIVATED' "$TEST_LOG"
grep -q 'UWSM_EXEC:start -F -D Hyprland ' "$TEST_LOG"

# 5. Return to GNOME with failing ks-home-apply -> fails loudly and keeps marker
export TEST_LOG="$tmp/restore-fail.log"
: > "$TEST_LOG"
if PATH="$tmp/bin:$PATH" \
  FAIL_GNOME_RESTORE=1 \
  KS_HYPRLAND_SIDECAR_DIR="$tmp/profiles" \
  KS_HOME_MANAGER_PROFILE="$tmp/profiles/home-manager" \
    "${bash_bin}" "${repo_root}/modules/nixos/scripts/keystone-gnome-restore-home.sh"; then
  echo "Expected failure when ks-home-apply fails" >&2
  exit 1
fi
test -f "$tmp/profiles/hyprland-home.active"

# 6. Return to GNOME -> restores GNOME Home Manager profile before session start
export TEST_LOG="$tmp/restore-ok.log"
: > "$TEST_LOG"
PATH="$tmp/bin:$PATH" \
KS_HYPRLAND_SIDECAR_DIR="$tmp/profiles" \
KS_HOME_MANAGER_PROFILE="$tmp/profiles/home-manager" \
  "${bash_bin}" "${repo_root}/modules/nixos/scripts/keystone-gnome-restore-home.sh"

grep -qFx 'GNOME_RESTORED' "$TEST_LOG"
test "$(readlink -f "$tmp/profiles/home-manager")" = "$(readlink -f "$tmp/gnome-home")"

# 7. Sync publishes newer hyprland-home while older Hyprland generation is still active -> GNOME restore still restores GNOME!
mkdir -p "$tmp/home-v2"
ln -sfn "$tmp/home" "$tmp/profiles/home-manager"
printf '%s\n' "$tmp/home" > "$tmp/profiles/hyprland-home.active"
ln -sfn "$tmp/home-v2" "$tmp/profiles/hyprland-home"
export TEST_LOG="$tmp/sync-while-active.log"
: > "$TEST_LOG"
PATH="$tmp/bin:$PATH" \
KS_HYPRLAND_SIDECAR_DIR="$tmp/profiles" \
KS_HOME_MANAGER_PROFILE="$tmp/profiles/home-manager" \
  "${bash_bin}" "${repo_root}/modules/nixos/scripts/keystone-gnome-restore-home.sh"

grep -qFx 'GNOME_RESTORED' "$TEST_LOG"
test "$(readlink -f "$tmp/profiles/home-manager")" = "$(readlink -f "$tmp/gnome-home")"

# 8. Hyprland -> remove (even after sync moved hyprland-home to v2) -> restores GNOME first, then removes sidecar links
ln -sfn "$tmp/home" "$tmp/profiles/home-manager"
printf '%s\n' "$tmp/home" > "$tmp/profiles/hyprland-home.active"
ln -sfn "$tmp/home-v2" "$tmp/profiles/hyprland-home"
export TEST_LOG="$tmp/remove-ok.log"
: > "$TEST_LOG"
PATH="$tmp/bin:$PATH" \
KS_HYPRLAND_SIDECAR_DIR="$tmp/profiles" \
KS_HOME_MANAGER_PROFILE="$tmp/profiles/home-manager" \
  "${bash_bin}" "${repo_root}/modules/nixos/scripts/ks-hyprland-sidecar.sh" remove

grep -qFx 'GNOME_RESTORED' "$TEST_LOG"
test "$(readlink -f "$tmp/profiles/home-manager")" = "$(readlink -f "$tmp/gnome-home")"
if [[ -e "$tmp/profiles/hyprland-session" || -L "$tmp/profiles/hyprland-session" || -e "$tmp/profiles/hyprland-home" || -L "$tmp/profiles/hyprland-home" ]]; then
  echo "Sidecar links were not removed" >&2
  exit 1
fi

echo "HYPRLAND_SIDECAR_TESTS_OK"
