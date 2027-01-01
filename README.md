# ks.systems/desktop

The Keystone desktop extends `ks.systems/terminal` with Hyprland session
wiring, graphical menus, graphical theme adapters, and graphical starter
templates. A desktop host always consumes the terminal product. A headless
host can consume the terminal product without this repository.

**Division of labor**: Nix owns binaries, session wiring
(greetd/uwsm/PAM/pipewire/portals), scripts/menus, and the templates
themselves. Runtime configuration — `hyprland.lua`, Quattro, wofi, walker
config, themes — lives in **your dotfiles repo**. Home Manager bootstraps a
missing checkout from the pinned templates, and it is yours thereafter. Nix
never overwrites an existing checkout or your editable config.

This flake owns the Hyprland compositor pin (currently v0.56.0) and the
matching hyprpaper pin — consumers get a coherent compositor/tooling set
without pinning anything themselves.

## Consumption

### Via ks.systems/os (default)

If you use keystone's `mkSystemFlake` / `nixosModules.desktop`, you already
consume this flake — keystone pins it and re-exports it with glue that wires
`keystone.desktop.user` to the admin user, enables the terminal module, and
injects the keystone-built integrations (`ks`, `agenix`, slidev). Just set:

```nix
keystone.desktop = {
  enable = true;
  user = "alice";
  environment = "hyprland"; # default; "gnome" supports an optional Hyprland sidecar
};
```

### Standalone (no keystone)

```nix
{
  inputs.desktop.url = "git+ssh://forgejo@git.ncrmro.com:2222/ks.systems/desktop.git";

  # in your nixosSystem modules — home-manager's NixOS module is required
  # because the desktop module registers home-manager.sharedModules:
  modules = [
    home-manager.nixosModules.home-manager
    desktop.nixosModules.default
    {
      keystone.desktop = {
        enable = true;
        user = "alice";
      };
    }
  ];
}
```

`homeModules.default` is shared into every HM user automatically. Keystone-
coupled menu surfaces (system update via `ks`, secrets via `agenix`) are
hidden automatically when `keystone.desktop.integration.{ksPackage,agenixPackage}`
are null (the standalone default).

À-la-carte per-DE modules exist as `nixosModules.{hyprland,gnome,niri}` but
`nixosModules.default` (which dispatches on `keystone.desktop.environment`)
is the supported entry point.

## Browser graphics

See [Hardware WebGPU in Linux Chrome](docs/chrome-webgpu.md) for the Vulkan
requirements, launcher flags, and a way to verify hardware acceleration.

## Storage warnings

The existing `keystone-disk-monitor` user timer checks every minute. It warns
at 80% usage and sends a persistent critical notification at 90%. Each local
filesystem is tracked independently, including mounted ZFS datasets whose
quotas can fill while `/` still has space. Explicit quota and refquota limits
on unmounted ZFS datasets and zvol parents are checked too. Memory filesystems
are excluded. Alerts rearm after usage falls below their threshold; no storage
is deleted automatically. The desktop health indicator shows the highest usage
and lists the checked filesystems in its tooltip.

Home Manager options under `keystone.desktop.health.disk` configure
`warningUsedPercent`, `criticalUsedPercent`, and `path`. Set
`allLocalFilesystems = false` to monitor only `path`.

## Remote desktop

Hyprland desktops can opt into a native RDP server:

```nix
keystone.desktop.remoteDesktop.enable = true;
```

The option defaults off. When enabled, `keystone-hypr-rdp.service` starts only
after the locked graphical session is ready. It captures the first active
Hyprland output that it did not create itself, rather than creating a separate
headless desktop. Set `keystone.desktop.remoteDesktop.output` when a
multi-monitor host needs an explicit connector such as `DP-1`.

The listener discovers and binds the host's Tailscale IPv4 address on port
3389 by default. On NixOS, configure this option at the NixOS level as shown;
Keystone passes it authoritatively to the selected primary desktop user's Home
Manager configuration and orders `user@.service` after
`tailscaled.service`. Systemd reverses that edge at shutdown, stopping the RDP
user service before Tailscale. Configure credentials before enabling it:

```nix
keystone.desktop.remoteDesktop = {
  enable = true;
  username = "alice";
  passwordFile = "/run/secrets/hypr-rdp-password";
};
```

`passwordFile` MUST point to a runtime secret and MUST NOT be produced with
Nix text, because Nix store contents are readable by local users. A
non-loopback listener without credentials allows any client that can reach the
port to view and control the active desktop; the module emits an evaluation
warning for that configuration. This Home Manager option does not open the
NixOS firewall. Expose port 3389 only on the intended private interface.

Set `bindAddress = "127.0.0.1"` to opt out of Tailscale discovery and require
an SSH tunnel. An explicit address also overrides Tailscale discovery.
Automatic Tailscale binding requires `services.tailscale.enable = true`.
NixOS orders the user manager after `tailscaled.service`; shutdown reverses
that order, stopping user services before Tailscale. The launcher reads the
Tailscale IPv4 address once and starts RDP. It has no readiness wait or retry
loop, and never falls back to another address. A missing address fails only
RDP, without preventing the desktop session from starting. Normal shutdown
sends SIGTERM to the RDP process group, with a five-second stop limit.

Advanced encoder, audio, resolution, and session-hook settings remain in the
user-owned `~/.config/hypr-rdp/config.toml`. Keystone's command-line wiring
always owns the bind address, captured output, and authentication arguments so
mutable configuration cannot silently override those security boundaries.

### GNOME

The same option enables `gnome-remote-desktop` when
`keystone.desktop.environment = "gnome"`, sharing the primary user's logged-in
session on the same port with the same credentials. One RDP client profile
(for example Windows App on macOS pointed at `<host>.<tailnet>.ts.net:3389`)
works with either desktop.

```nix
keystone.desktop = {
  environment = "gnome";
  remoteDesktop = {
    enable = true;
    username = "alice";
    passwordFile = "/run/secrets/rdp-password";
  };
};
```

On GNOME, `username` and `passwordFile` are required, and `bindAddress` and
`output` must stay null. gnome-remote-desktop cannot bind one address, so it
listens on every address. Keystone compensates with an nftables filter that
drops the RDP port on every interface except `lo` and `tailscale0`, loaded
before any user session starts. On hosts whose NixOS firewall uses nftables,
the filter is part of that ruleset; otherwise it is its own
`keystone-remote-desktop-filter.service`. Keystone still does not open the
port: allow it on `tailscale0` in host firewall policy, for example
`networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 3389 ];`.

At each login of the primary user, `keystone-gnome-rdp.service` refuses to
continue unless the filter is active. It then creates a self-signed TLS
certificate under `~/.local/share/gnome-remote-desktop/` if none exists, sets
the port, turns port negotiation and view-only mode off, stores the
credentials from `passwordFile` in the login keyring, and enables RDP for the
session. The daemon requires this unit, so a failed setup keeps RDP off. RDP
is disabled again when the session stops. The login keyring must be unlocked
at login (password login through GDM does this); with auto-login, setup waits
on the keyring.

## Activating your dotfiles

Set this in the user's Home Manager configuration:

```nix
keystone.terminal.dotfiles.enable = true;
```

That option is the complete first-boot action. If the configured `repoPath`
does not exist, Home Manager copies the exact release-pinned Terminal and
Desktop templates into a writable checkout, initializes a local Git
repository, and stows it. If the path already exists, Home Manager treats it
as the user's own dotfiles, does not seed or overwrite it, and only validates
and restows the selected packages. Set
`keystone.terminal.dotfiles.bootstrap.enable = false` to require an
externally managed checkout to exist before activation.

First-time Hyprland consumers MUST include the `omarchy` Stow package. It
owns the editable `~/.config/omarchy/shell.json` that selects Keystone's
supported Quattro plugins; the shell service does not create that user
configuration. See the [Quattro compatibility boundary](docs/quattro-compatibility.md)
for the packaged runtime and command contracts.

Quattro's QML menu is the primary launcher: `Super+Space` opens its root,
`Super+Alt+Space` opens its native application provider, and `Super+Escape`
or the power key opens its System route. The bar button drives the same QML
state. Walker remains installed for subordinate workflows that require
Elephant providers, previews, dmenu input, or secure text entry.

The `seed-dotfiles` package remains available as an explicit maintenance
tool. It skips files that already exist; pass `--force` to overwrite. Normal
users do not need to invoke it. After automatic bootstrap, the files are
yours — edit and commit them freely.

`ks.systems/terminal` owns the four terminal adapters and the
`keystone-theme-switch` command. This product appends graphical adapter
requirements, a filtered Omarchy `quattro` branch catalog, a sparse Keystone
graphical source catalog, and a graphical reload hook. Every composed desktop
theme MUST satisfy both contracts. A theme switch affects new Zellij sessions.
It does not change a running session.

### The Lua runtime contract

Hyprland 0.56 loads `~/.config/hypr/hyprland.lua`. The main module applies the
base settings first. It then loads the active theme with an absolute
`loadfile` plus `pcall` and loads the seeded user and host overlays with
`pcall(require, ...)`:

```lua
local chunk = loadfile(os.getenv("HOME") .. "/.config/themes/current/hyprland.lua")
if chunk then pcall(chunk) end
pcall(require, "user") -- identity and personal rules
pcall(require, "monitors") -- Walker-managed monitor rules
pcall(require, "host") -- remaining host setup
```

Edit these files first:

- **`user.lua`** — personal binds, window rules, and compositor-local startup actions. Same on
  every machine.
- **`monitors.lua`** — monitor layout (`hl.monitor({...})` calls), also updated
  by Walker's **Save connected layout** action.
- **`host.lua`** — other compositor-local machine settings. Keep a
  `hyprland-<hostname>` stow package per host and stow the right one.

Both modules load last, so they can override the base and theme settings. A
module error remains visible in Hyprland's configuration diagnostics.

UWSM reads `.config/uwsm/env` for the common session environment and
`.config/uwsm/env-hyprland` for `HYPR*` variables. Graphical application binds
use `uwsm app --`. Home Manager owns persistent background processes as
services that require and start after `graphical-session.target`.

For power diagnostics, set `keystone.desktop.powerDebug.enable = true` in the
Home Manager configuration. The optional `keystone-hyprland-power-log` user
service follows the current instance's existing
`$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.log` and forwards
bounded records to the journal. Query them with
`journalctl --user -t keystone-hyprland-power-log` (add `-b` for this boot or
`-f` to follow). Persistent journal storage and retention are OS policy. This
captures only messages Hyprland already emits; it does not increase compositor
log verbosity or recover messages from before the service began beyond the
last 1 MiB of a still-present log file.

`hl.on("hyprland.start", ...)` MAY perform compositor-local dispatch or
configuration work. It MUST NOT launch GUI applications or long-lived
processes before the lock gate.

The required `keystone-startup-lock.service` starts after
`wayland-session-waitenv.service` and before `graphical-session.target`. The
graphical services cannot start until Hyprland exposes an observable session
lock. That first Hyprlock uses the account password to create or unlock GNOME
Keyring. Later locks MAY use the fingerprint support from the user's mutable
Hyprlock configuration. GCR is the sole desktop SSH agent and listens on
`$XDG_RUNTIME_DIR/gcr/ssh`; the desktop product disables Home Manager's
OpenSSH agent and rejects terminal SSH auto-load. Headless terminal hosts keep
their separate OpenSSH-agent policy. See `conventions/os.hyprland-autostart.md`.

## Pinning / overriding the desktop version

Consumers of ks.systems/os follow os's desktop pin transitively — a
`nix flake update keystone` bumps os and its pinned desktop together. To pin
or override desktop independently in your consumer flake:

```nix
{
  inputs = {
    desktop.url = "git+ssh://forgejo@git.ncrmro.com:2222/ks.systems/desktop.git";
    keystone.inputs.desktop.follows = "desktop";
  };
}
```

For local development against a checkout, use path overrides instead of
editing inputs:

```sh
nixos-rebuild build --flake .#<host> --override-input keystone/desktop path:$HOME/repos/ks.systems/desktop
```

(ks-config users: `bin/ks-dev` applies this override automatically when the
checkout exists.)

Note the compositor pin (Hyprland v0.56.0, hyprpaper v0.8.4) lives here on
purpose — hyprctl-based scripts, the hyprpaper unit, and the compositor are
all taken from the same input, so overriding this flake's `hyprland` input
piecemeal is not recommended.

## Development

```sh
nix develop        # nixfmt, nil, shellcheck, jq
nix flake check    # fast tier: formatting, template lint, cheap contract and module evals
nix fmt            # nixfmt
```

`nix flake check` builds no Hyprland, Quickshell, hypr-rdp or VM. The slower
tests are separate flake outputs that CI does not run. Run them by name before
changing what they cover:

```sh
nix build -L .#buildTests.home-standalone        # needs long builds when the store is cold
nix build -L .#vmTests.template-dotfiles-twin    # NixOS VM test, needs KVM
nix build -L .#vmTests.gnome-digital-twin        # booted GNOME QEMU twin + PNG screenshots + manifest.json
nix build -L .#vmTests.hyprland-digital-twin     # booted Hyprland QEMU twin + PNG screenshots + manifest.json
nix build -L .#buildTests.all                    # every build test
nix eval .#buildTests --apply builtins.attrNames # list them
```

The two name lists in `flake.nix` (`buildTestNames`, `vmTestNames`) decide
which tier a test in `tests/default.nix` belongs to. CI also runs shellcheck
over every tracked `*.sh` file:

```sh
git ls-files -z -- '*.sh' | xargs -0 shellcheck --shell=bash
```

See `AGENTS.md` for editing conventions (in particular: never probe live
Wayland sessions from checks, and never reintroduce Nix-side settings
generation) and `SPEC.md` for the full behavioral spec.

### Automatic GNOME appearance

The GNOME Home Manager profile adds [Night Theme Switcher](https://extensions.gnome.org/extension/2236/night-theme-switcher/)
to the configured Shell extensions and enables GNOME Location Services
(`org/gnome/system/location` `enabled = true`, via `lib.mkDefault`) so local
sunrise and sunset work out of the box via GeoClue on fresh profiles. Because
Home Manager reapplies `dconf.settings` on activation, disabling Location in
GNOME Settings does not stick; to opt out of location access without triggering
Night Theme Switcher's GeoClue error fallback, set
`dconf.settings."org/gnome/system/location".enabled = false;` together with
either `manual-location = true` (and coordinates) under
`org/gnome/shell/extensions/nightthemeswitcher/location` or
`manual-schedule = true` under
`org/gnome/shell/extensions/nightthemeswitcher/time`. If a profile previously
hit a GeoClue error (including an offline login), Night Theme Switcher persists
`manual-schedule = true`; reset it once with
`dconf reset /org/gnome/shell/extensions/nightthemeswitcher/time/manual-schedule`
(or disable Manual Schedule in the extension preferences) and re-login. Night
Light controls display temperature independently. Set
`keystone.desktop.automaticAppearance = false;` to omit this integration when
managing appearance yourself. Keep other enabled extensions in the Home Manager
list, which is declarative.

Apps supporting the system preference can follow it unless pinned in their
own settings. Legacy GTK themes and existing Stow files are left alone.
Hyprland retains its graphical adapters and reload hooks without writing
the GTK theme or color scheme. It gets no GNOME Shell scheduler. A separate
appearance provider can update GSettings there.
