# Sidecar Hyprland/Omarchy login session for GNOME-configured hosts.
# Evaluates ZERO Hyprland or Omarchy packages in the NixOS system closure; the
# Hyprland runtime and Home Manager profile are built/deployed to the side via
# `ks-hyprland-sidecar` (either ahead of time or on demand through a login-time
# Cage + Foot loading screen when selecting Hyprland at GDM).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.keystone.hyprlandSidecar;

  sidecarTool = pkgs.writeShellApplication {
    name = "ks-hyprland-sidecar";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.ncurses
      pkgs.hostname
      pkgs.nix
    ];
    text = ''
      KS_SIDECAR_FLAKE=${lib.escapeShellArg (if cfg.flake == null then "" else cfg.flake)}
      KS_SIDECAR_HOME_ATTR_PATTERN=${lib.escapeShellArg cfg.homeAttributePattern}
      KS_SIDECAR_RUNTIME_ATTR=${lib.escapeShellArg cfg.runtimeAttribute}
      ${builtins.readFile ./scripts/ks-hyprland-sidecar.sh}
    '';
  };

  sessionLauncher = pkgs.writeShellApplication {
    name = "keystone-hyprland-session";
    runtimeInputs = [
      pkgs.cage
      pkgs.coreutils
      pkgs.foot
      sidecarTool
    ];
    text = builtins.readFile ./scripts/keystone-hyprland-session.sh;
  };

  gnomeRestore = pkgs.writeShellApplication {
    name = "keystone-gnome-restore-home";
    runtimeInputs = [
      pkgs.coreutils
    ];
    text = builtins.readFile ./scripts/keystone-gnome-restore-home.sh;
  };

  hyprlandSession =
    pkgs.runCommand "hyprland-sidecar-login-session"
      {
        passthru.providedSessions = [ "hyprland" ];
      }
      ''
        mkdir -p "$out/share/wayland-sessions"
        cat > "$out/share/wayland-sessions/hyprland.desktop" <<DESKTOP
        [Desktop Entry]
        Name=Hyprland
        Comment=Switch to the sidecar Hyprland/Omarchy session
        Type=Application
        Exec=${lib.getExe sessionLauncher}
        DesktopNames=Hyprland
        DESKTOP
      '';
in
{
  options.keystone.hyprlandSidecar = {
    enable = lib.mkEnableOption "sidecar Hyprland/Omarchy GDM session without evaluating Hyprland in the GNOME OS build";

    flake = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/home/alice/repos/example/fleet";
      description = "Consumer flake reference or absolute checkout path at runtime. Null reads /run/current-system/keystone-system-flake.";
    };

    homeAttributePattern = lib.mkOption {
      type = lib.types.str;
      default = "{user}@{host}-hyprland";
      example = "{user}-hypr";
      description = "Attribute name under homeConfigurations. {user} and {host} expand at login.";
    };

    runtimeAttribute = lib.mkOption {
      type = lib.types.str;
      default = "hyprland-session-runtime";
      description = "Flake attribute for the sidecar runtime containing Hyprland and UWSM.";
    };

    sessionPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = hyprlandSession;
      description = "GDM wayland-sessions package launching the sidecar Hyprland session.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.displayManager.gdm.enable;
        message = "keystone.hyprlandSidecar requires GDM.";
      }
    ];
    services.displayManager.sessionPackages = [ cfg.sessionPackage ];

    environment.systemPackages = [
      sidecarTool
      sessionLauncher
      gnomeRestore
    ];

    # Restore the declared GNOME Home Manager profile strictly before GNOME
    # Shell and graphical user services start when returning from Hyprland.
    # requiredBy propagates failure so GNOME does not start with Hyprland's HM.
    systemd.user.services.keystone-gnome-restore-home = {
      description = "Restore GNOME Home Manager profile before GNOME session startup";
      # Keystone OS installs ks-home-apply in the active system profile.
      path = [ "/run/current-system/sw" ];
      requiredBy = [ "gnome-session-pre.target" ];
      before = [
        "gnome-session-pre.target"
        "graphical-session-pre.target"
      ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe gnomeRestore;
      };
    };

    # Pure PAM rules so hyprlock inside the sidecar session can unlock the
    # login keyring without pulling pkgs.hyprlock into the GNOME OS closure.
    security.pam.services = {
      hyprlock.enableGnomeKeyring = lib.mkDefault true;
      hyprlock-startup = {
        enableGnomeKeyring = lib.mkDefault true;
        fprintAuth = lib.mkForce false;
      };
    };
  };
}
