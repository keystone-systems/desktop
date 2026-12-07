# Keystone Desktop — GNOME environment (minimal stub).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.keystone.desktop;
  rdp = cfg.remoteDesktop;
  gnomeEnabled = cfg.enable && cfg.environment == "gnome";
  rdpEnabled = gnomeEnabled && rdp.enable;
  port = toString rdp.port;
  grd = pkgs.gnome-remote-desktop;

  # gnome-remote-desktop has no bind-address setting: it always listens on
  # every address (g_socket_listener_add_inet_port, upstream through 2026-12).
  # This is the documented exception to the Tailscale-only bind rule. Packets
  # for the RDP port are dropped on every interface except loopback and
  # tailscale0, before any host firewall rule can accept them. The filter only
  # drops: whether tailscale0 may reach the port stays host firewall policy.
  filterTable = "keystone-remote-desktop";
  filterChain = ''
    chain input {
      type filter hook input priority filter - 10; policy accept;
      tcp dport ${port} iifname != { "lo", "tailscale0" } drop
    }
  '';
  # Loaded as its own nftables table so it also applies on hosts whose NixOS
  # firewall uses the iptables backend. The empty add makes the delete
  # idempotent, and nft -f applies the file as one transaction.
  filterRuleset = pkgs.writeText "keystone-remote-desktop.nft" ''
    table inet ${filterTable} {}
    delete table inet ${filterTable}
    table inet ${filterTable} {
    ${filterChain}
    }
  '';
  nftablesBackend = config.networking.nftables.enable;
  # The system unit whose active state proves the filter is loaded. With the
  # nftables backend the table is part of the ruleset nftables.service loads;
  # a separate unit would be flushed by every ruleset reload.
  filterUnit =
    if nftablesBackend then "nftables.service" else "keystone-remote-desktop-filter.service";

  setupCommand = pkgs.writeShellApplication {
    name = "keystone-gnome-rdp-setup";
    runtimeInputs = [
      grd
      pkgs.coreutils
      pkgs.openssl
      config.systemd.package
    ];
    text = ''
      # Fail closed: never configure a wildcard listener without the filter.
      if ! systemctl is-active --quiet ${filterUnit}; then
        echo "keystone-gnome-rdp-setup: ${filterUnit} is not active; refusing to enable RDP" >&2
        exit 1
      fi

      umask 077
      tls_dir="''${XDG_DATA_HOME:-$HOME/.local/share}/gnome-remote-desktop"
      tls_cert="$tls_dir/rdp-tls.crt"
      tls_key="$tls_dir/rdp-tls.key"
      mkdir -p "$tls_dir"
      if [ ! -s "$tls_cert" ] || [ ! -s "$tls_key" ]; then
        openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 -nodes \
          -subj "/CN=$(uname -n)" -keyout "$tls_key" -out "$tls_cert" 2>/dev/null
      fi

      grdctl rdp set-tls-cert "$tls_cert"
      grdctl rdp set-tls-key "$tls_key"
      grdctl rdp set-port ${port}
      grdctl rdp disable-port-negotiation
      grdctl rdp disable-view-only
      # The password is read from stdin so it never appears in argv.
      grdctl rdp set-credentials ${lib.escapeShellArg rdp.username} < ${lib.escapeShellArg rdp.passwordFile}
      ${gsettings} set org.gnome.desktop.remote-desktop.rdp enable true
    '';
  };

  # Set enable directly rather than through `grdctl rdp enable`, which also
  # enables the unit in the user's home. Keystone owns startup declaratively,
  # and the flag is cleared again when the session stops.
  gsettings = "GSETTINGS_SCHEMA_DIR=${lib.escapeShellArg (pkgs.glib.getSchemaPath grd)} ${lib.getExe' pkgs.glib "gsettings"}";
  disableCommand = pkgs.writeShellScript "keystone-gnome-rdp-disable" ''
    ${gsettings} set org.gnome.desktop.remote-desktop.rdp enable false
  '';
in
{
  config = lib.mkIf gnomeEnabled (
    lib.mkMerge [
      {
        services.displayManager.gdm.enable = true;
        services.desktopManager.gnome.enable = true;
        # Warning, not assertion — stubs must evaluate and boot.
        warnings = [
          "keystone.desktop: gnome support is a minimal stub — no keystone theming, menus, or lock integration"
        ];
        # No keystone HM desktop config is applied (the HM tree gates on hyprland).
      }

      (lib.mkIf rdp.enable {
        assertions = [
          {
            assertion = rdp.bindAddress == null;
            message = "keystone.desktop.remoteDesktop.bindAddress must be null on GNOME: gnome-remote-desktop cannot bind one address, so Keystone restricts it to lo and tailscale0 with a packet filter";
          }
          {
            assertion = rdp.output == null;
            message = "keystone.desktop.remoteDesktop.output is Hyprland-only; GNOME shares the primary monitor";
          }
          {
            assertion = rdp.username != null && rdp.passwordFile != null;
            message = "keystone.desktop.remoteDesktop.username and passwordFile are required on GNOME";
          }
          {
            assertion =
              rdp.passwordFile == null
              || (
                lib.hasPrefix "/" rdp.passwordFile
                && !builtins.hasContext rdp.passwordFile
                && !lib.hasPrefix "${builtins.storeDir}/" rdp.passwordFile
              );
            message = "keystone.desktop.remoteDesktop.passwordFile must be an absolute runtime path outside the Nix store and must not carry Nix string context";
          }
          {
            assertion = config.services.gnome.gnome-remote-desktop.enable;
            message = "keystone.desktop.remoteDesktop on GNOME requires services.gnome.gnome-remote-desktop.enable";
          }
        ];

        networking.nftables.tables.${filterTable} = lib.mkIf nftablesBackend {
          family = "inet";
          content = filterChain;
        };

        systemd.services.keystone-remote-desktop-filter = lib.mkIf (!nftablesBackend) {
          description = "Restrict GNOME RDP to loopback and Tailscale";
          # Same placement as the NixOS firewall unit: loaded before networking.
          wantedBy = [ "sysinit.target" ];
          wants = [ "network-pre.target" ];
          after = [ "systemd-modules-load.service" ];
          before = [
            "network-pre.target"
            "shutdown.target"
          ];
          conflicts = [ "shutdown.target" ];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${lib.getExe pkgs.nftables} -f ${filterRuleset}";
            ExecStop = "${lib.getExe pkgs.nftables} delete table inet ${filterTable}";
          };
        };

        # The filter must be loaded before any user session can start the
        # daemon. The setup unit also checks it, so a failed filter keeps RDP
        # off without blocking login.
        systemd.services."user@" = {
          wants = [ filterUnit ];
          after = [ filterUnit ];
        };

        # NixOS user units apply to every user; ConditionUser limits this to
        # the primary desktop user. A skipped condition does not fail the
        # Requires= below, so other users keep stock GNOME behaviour.
        systemd.user.services.keystone-gnome-rdp = {
          description = "Configure GNOME Remote Desktop for Keystone";
          wantedBy = [ "gnome-session.target" ];
          wants = [ "gnome-remote-desktop.service" ];
          before = [ "gnome-remote-desktop.service" ];
          requiredBy = [ "gnome-remote-desktop.service" ];
          partOf = [ "gnome-session.target" ];
          unitConfig.ConditionUser = cfg.user;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = lib.getExe setupCommand;
            ExecStop = disableCommand;
          };
        };
      })
    ]
  );
}
