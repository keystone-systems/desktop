# ks.systems/desktop — Editing Guide

This repo extends `ks.systems/terminal`. It MUST import the terminal Home
Manager module and compose the terminal overlay. It MUST NOT redeclare the
terminal option tree or theme selector. A headless host MUST be able to use
terminal themes without this product.

Nix owns **binaries, session
wiring (greetd/uwsm/PAM/pipewire/portals), scripts/menus, and theming
activation**; runtime configuration (hyprland.lua, Quattro, wofi, walker
config, themes) is owned by the **user's dotfiles**. Home Manager automatically
bootstraps a missing checkout from `templates/`; an existing checkout is
never seeded or overwritten. `seed-dotfiles` remains an explicit maintenance
tool. Do not reintroduce Nix-side settings generation
(`wayland.windowManager.hyprland.settings`,
`programs.hyprlock`, `services.hypridle.settings`, …) —
that tree was verified dead in production and deliberately deleted during the
extraction. Config changes go to `templates/` (and the user's own dotfiles);
wiring changes go to `modules/`.

Conventions: this repo follows ks.systems/os conventions
(`code.shell-scripts`, `process.enable-by-default`) plus the locally-enforced
[`conventions/os.hyprland-autostart.md`](conventions/os.hyprland-autostart.md).
Formatting is nixfmt everywhere; shell scripts use `writeShellApplication`
(shellcheck-clean).

## Layout

| Path | Contents |
| --- | --- |
| `modules/nixos/` | `default.nix` (option surface + DE dispatch), `common.nix` (DE-agnostic), `hyprland.nix` (full), `gnome.nix`/`niri.nix` (stubs) |
| `modules/home/` | `default.nix` (HM option surface), `hyprland.nix` (session units), `components/`, `scripts/`, `theming/` (terminal contract extension) |
| `pkgs/` | overlay: `pkgs.keystone-desktop.{write-polkit-theme,hyprpolkitagent,keystone-dpms-wake,ai-apps}` |
| `templates/` | user-agnostic graphical Stow starter set; terminal files come from `ks.systems/terminal` |
| `tests/` | eval/grep checks; `flake.nix` puts the fast ones in `checks.x86_64-linux` and the rest in `buildTests`/`vmTests` (see README, Development) |

## AI desktop apps (`modules/home/ai-apps.nix`)

`keystone.desktop.ai.{chatgpt,claude}` installs the vendor desktop apps and
writes no app configuration. Each app follows the terminal's matching CLI
toggle by default (`keystone.terminal.ai.codex` for ChatGPT,
`keystone.terminal.ai.claudeCode` for Claude), only on x86_64-linux with
unfree packages allowed. The terminal option tree MUST stay read-only here.
Pins live in `pkgs/ai-apps/releases.json`.

## NixOS Level (`modules/nixos/`)

```nix
keystone.desktop = {
  enable = true;
  user = "alice";              # Primary desktop user for the session
  environment = "hyprland";    # "hyprland" (full) | "gnome" | "niri" (stubs)
  obs.enable = true;           # OBS Studio (default: true, disable per-host)
};
```

**Included at NixOS level**: Hyprland + UWSM, greetd session launch (agreety
default session + `initial_session` auto-login into a locked session), startup
`hyprlock` authentication (`programs.hyprlock.enable` provides
`/etc/pam.d/hyprlock`), PipeWire audio, Bluetooth, CUPS printing with colord,
NetworkManager, power profiles, flatpak, Nerd Fonts (JetBrains Mono, Caskaydia
Mono), polkit, OOM protection (Docker/Podman get `OOMScoreAdjust = 1000`), OBS
Studio with PipeWire audio capture, and **every binary the templates invoke by
bare name** (wofi, mako, hypr* tools, grim/slurp/satty, clipse, brightnessctl,
playerctl, keystone-dpms-wake, …). The `template-binaries` build test (run by hand, not in CI) enforces that
union — stowed configs run outside any HM wrapper PATH.

**Quattro runtime invariant**: `environment.systemPackages` exposes only the
public, bin-only compatibility wrappers. Quickshell and the complete client
tool closure belong to the private `omarchy-shell` service PATH; do not append
`quattro.runtimePackages` to the global profile. NetworkManager, BlueZ,
fprintd, UPower, power-profiles-daemon, PipeWire, and XDG portals each have one
NixOS service owner. A service module MAY contribute its provider package to
the system profile once. Additional interactive tools MUST use bin-only
projections when the full package also carries D-Bus activation metadata, as
the fingerprint clients do.

**Security invariant**: when `keystone.desktop.enable = true`, the session MUST
fail closed if startup `hyprlock` cannot start. Missing theme or wallpaper state
MUST NOT expose an unlocked desktop.

**DE dispatch invariant**: every DE branch is `mkIf`-gated on the
`environment` enum; greetd and gdm must never both be configured (the
`eval-*` checks assert this). Stubs warn, they do not assert — a stub that
evaluates and minimally works beats a hard fail.

OS-level changes require a full `nixos-rebuild switch` — not just `ks build`.

## Validation safety

Desktop validation MUST NOT probe real Wayland binaries against the developer's
active session. Tools such as `hyprlock`, `hyprpaper`, `hypridle`, and
`hyprctl` will attach to the current compositor when environment variables such
as `WAYLAND_DISPLAY`, `HYPRLAND_INSTANCE_SIGNATURE`, and `XDG_RUNTIME_DIR` are
in scope.

When validating generated desktop config:

1. Prefer rendered-config assertions first.
2. Run real-binary smoke tests only in an isolated environment that does not
   inherit the live session variables above.
3. Prefer Nix check derivations or other non-interactive test wrappers over
   ad hoc terminal probes on the developer machine.
4. If a real session is required, use a dedicated test compositor or test host
   — never the operator's current unlocked desktop session.

CRITICAL: live-session validation can lock the operator screen, kill the active
wallpaper process, or otherwise mutate the running desktop while debugging.

## Home-Manager Level (`modules/home/`)

Session wiring only — units, scripts, menus, theming activation. Components:

| Component  | File                        | Key Detail                                              |
| ---------- | --------------------------- | ------------------------------------------------------- |
| Session    | `hyprland.nix`              | hypridle/hyprpaper/lock user units + envelope target    |
| Launcher   | `components/launcher.nix`   | walker/elephant units + `keystone-*.lua` menus; sole importer of the walker HM module; `programs.walker.enable = false` (config from dotfiles) |
| Screenshot | `components/screenshot.nix` | `keystone-screenshot` wrapper (grim + slurp + satty)    |
| Mako       | `components/mako.nix`       | Notification daemon (themed)                            |
| Clipboard  | `components/clipboard.nix`  | clipse + wl-clipboard + wl-clip-persist wiring          |
| SwayOSD    | `components/swayosd.nix`    | Volume/brightness OSD service                           |
| Btop       | `components/btop.nix`       | System monitor (themed)                                 |
| Ghostty    | `components/ghostty.nix`    | JetBrains Mono Nerd Font, 12pt, 0.95 opacity            |
| Scripts    | `scripts/`                  | `keystone-*.sh` menus/utilities (shellcheck-enforced)   |
| Theming    | `theming/`                  | graphical requirements and post-switch reload hook      |

Keystone-coupled packages are nullable:
`keystone.desktop.integration.{ksPackage,agenixPackage}` default to
`pkgs.keystone.* or null`; menus needing a null package are omitted (same
env-var gating as photos/agents). The `home-standalone` build test (run by hand, not in CI) evals the HM
tree against vanilla nixpkgs to keep this decoupling honest.

**Arg-name rule**: flake inputs reach modules via `_module.args.desktopInputs`
(hoisted in the flake wrappers, NEVER computed inside modules — recursion
trap). The name deliberately differs from keystone terminal's
`keystoneInputs` to avoid the "defined multiple times" HM-scope collision.

## Templates (`templates/`)

Stow-package layout, copied (never linked) into a user's dotfiles repo. Keep
them user-agnostic: no absolute home paths, no personal identifiers, no
hardware serials (`template-lint` enforces). `keystone-startup-lock.service`
must remain a required gate after UWSM Wayland readiness and before
`graphical-session.target` (`template-startup-lock` enforces this).
Personal and host configuration belongs in the `user.lua` and `host.lua`
extension modules.

## Theming

Themes are owned by the dotfiles repository. The terminal product seeds and
validates terminal adapters. This product seeds and validates graphical
adapters. Their template manifests MUST NOT overlap. The terminal product
owns `keystone-theme-switch` and `keystone.terminal.theme.name`. This product
MAY append required paths and post-switch hooks. Startup `hyprlock` MUST NOT
depend on mutable theme or wallpaper links for password entry.

Available themes: tokyo-night (default), kanagawa, catppuccin,
catppuccin-latte, ethereal, everforest, flexoki-light, gruvbox, hackerman,
matte-black, nord, osaka-jade, ristretto, rose-pine, royal-green.

## Key bindings note

Bindings live in the template `hyprland.lua`, not in Nix.
**CRITICAL keyboard note**: `altwin:swap_alt_win` is enabled in the template
input block — the physical Alt key (thumb-accessible) triggers `$mod`
(`SUPER`) bindings, while physical Super + arrows send Alt + arrows for
browser back/forward. `ctrl:nocaps` remaps Caps Lock to Control.

## Tailscale service ordering

Tailnet listeners MUST bind only their configured Tailscale address. The one
documented exception is GNOME's gnome-remote-desktop, which cannot bind a
single address; it is confined by the nftables filter in
`modules/nixos/gnome.nix` instead (see SPEC.md, Remote Desktop). Prefer
native nonblocking support for binding before the interface is ready when the
service supports it. Otherwise use normal systemd ordering: `After=` plus
`Wants=tailscaled.service` starts after the daemon and stops before it.
User units cannot order against system units; express any cross-manager edge
in the NixOS system-manager configuration.

Do not add readiness polling, sleeps, retry/restart loops, or startup/shutdown
wait guards to hide ordering races. Network readiness MUST NOT block boot,
login, or shutdown. Daemon startup ordering is not proof that an address is
assigned; verify the service's binding behavior without a wildcard fallback.

## Issue, review and release workflow

Use the repository Agent workflow and shared ncrmro/agents skills. Keep bug and feature reports in Forgejo issues, reference the issue in the PR, and verify the exact head before requesting independent review. Application changes may squash-merge after required checks and reviews. Policy and workflow files require the human CODEOWNER.

The release-please--main PR is human-only: never merge it, even after approval. A human merge publishes its version; ordinary main commits refresh the same proposal. See docs/software-factory.md.

## Change records

Every change except a generated release proposal includes `docs/changelog/YYYY-MM-DDTHHMMSSZ-<slug>.md` (UTC). Release notes are generated separately from conventional commits by the release-please-style workflow. Never overwrite authored change records to generate release notes.
