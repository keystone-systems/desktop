# Keystone Desktop — NixOS-level option surface and environment dispatch.
# Implements REQ-002 (Keystone Desktop)
# See conventions/process.enable-by-default.md (ks.systems/os)
{
  config,
  lib,
  options,
  ...
}:
with lib;
let
  cfg = config.keystone.desktop;
  tailscaleRemoteDesktop = cfg.remoteDesktop.enable && cfg.remoteDesktop.bindAddress == null;
in
{
  # nix-flatpak is imported via flake.nix nixosModules.default (hoisted to
  # avoid _module.args infinite recursion when desktopInputs is used in
  # imports). Each per-DE module below self-gates on cfg.environment.
  imports = [
    ./common.nix
    ./timezone.nix
    ./hyprland.nix
    ./gnome.nix
    ./hyprland-sidecar-session.nix
    ./niri.nix
  ];

  options.keystone.desktop = {
    enable = mkEnableOption "Keystone Desktop - Core desktop packages and utilities";

    user = mkOption {
      type = types.str;
      description = "Primary desktop user for the graphical session";
    };

    environment = mkOption {
      type = types.enum [
        "hyprland"
        "gnome"
        "niri"
      ];
      default = "hyprland";
      description = ''
        Desktop environment to configure. "gnome" supports an optional
        Hyprland sidecar session. "niri" has minimal integration.
      '';
    };

    remoteDesktop = (import ../remote-desktop-options.nix { inherit lib; }) // {
      managedOutOfBand = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Acknowledge that the primary user's standalone Home Manager flake owns
          the Hyprland remote-desktop user service when embedded Home Manager is
          absent, while keeping NixOS-level Tailscale assertions and `user@`
          startup/shutdown ordering active.
        '';
      };
    };

    camera.libcamera.enable = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Enable WirePlumber discovery of cameras through libcamera. Set this to
        false only on hardware where libcamera prevents WirePlumber from
        stopping cleanly; V4L2 camera discovery remains enabled.
      '';
    };

    audio.realtime = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Grant the primary desktop user membership in the pipewire group so
        JACK and low-latency audio clients receive realtime scheduling
        priority, negative nice levels, and increased memlock limits.
      '';
    };

    wine.ntsync.enable = mkEnableOption ''
      Linux kernel NTSync synchronization primitive (/dev/ntsync) for Wine and
      Proton. Loads the ntsync kernel module and ensures /dev/ntsync is
      accessible to unprivileged users
    '';

    obs = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Enable OBS Studio for screen recording and streaming";
      };
      # TODO: Teach hosts to declare their GPU type and derive this default
      # automatically so desktop systems do not need to set OBS GPU support
      # manually.
      gpuType = mkOption {
        type = types.nullOr (
          types.enum [
            "amd"
            "intel"
            "nvidia"
          ]
        );
        default = null;
        description = ''
          GPU type for hardware-accelerated encoding in OBS.
          - amd: enables VA-API and Vulkan capture plugins
          - intel: enables VA-API plugin
          - nvidia: enables Vulkan capture plugin (NVENC is built into OBS core)
          When null, only PipeWire audio capture is included (no GPU-specific plugins).
          Future desktop hosts SHOULD declare their GPU type so Keystone can
          select this automatically.
        '';
      };
    };
  };

  config = mkIf cfg.enable (mkMerge [
    # Pass the DE selection down to Home Manager when the embedded HM NixOS
    # module is present. In out-of-band Home Manager mode, HM is reconciled
    # per-user by ks-home-apply@<user>.service instead of NixOS rebuilds.
    (optionalAttrs (options ? home-manager) {
      home-manager.sharedModules = [
        { keystone.desktop.environment = lib.mkDefault cfg.environment; }
      ];

      # The NixOS policy is authoritative and belongs only to the primary
      # desktop user. sharedModules would broadcast the listener and credential
      # path to every Home Manager user on a multi-user host. Only Hyprland's
      # server lives in Home Manager; GNOME's is configured in ./gnome.nix.
      home-manager.users =
        lib.mkIf
          (cfg.remoteDesktop.enable && !cfg.remoteDesktop.managedOutOfBand && cfg.environment == "hyprland")
          {
            ${cfg.user}.keystone.desktop.remoteDesktop = builtins.removeAttrs cfg.remoteDesktop [
              "managedOutOfBand"
            ];
          };
    })

    {
      assertions =
        lib.optional tailscaleRemoteDesktop {
          assertion = config.services.tailscale.enable;
          message = "Tailscale must be enabled when keystone.desktop.remoteDesktop uses automatic Tailscale binding";
        }
        ++
          lib.optional
            (
              !(options ? home-manager)
              && cfg.remoteDesktop.enable
              && !cfg.remoteDesktop.managedOutOfBand
              && cfg.environment == "hyprland"
            )
            {
              assertion = false;
              message = "keystone.desktop.remoteDesktop on Hyprland cannot be projected without embedded Home Manager; set keystone.desktop.remoteDesktop.managedOutOfBand = true to keep NixOS Tailscale ordering while configuring the listener in the user's standalone Home Manager flake";
            };

      # This system-manager edge is deliberately attached to the user manager,
      # not to the RDP user unit: user units cannot order themselves against a
      # system unit. After= starts the manager after tailscaled and reverses at
      # shutdown, so every graphical user service, including hypr-rdp, is gone
      # before tailscaled stops. Wants= puts both units in the startup transaction.
      systemd.services."user@" = mkIf tailscaleRemoteDesktop {
        wants = [ "tailscaled.service" ];
        after = [ "tailscaled.service" ];
      };
    }
  ]);
}
