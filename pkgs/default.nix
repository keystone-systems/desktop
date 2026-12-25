# Overlay that provides keystone-desktop packages.
# Receives flake inputs as arguments so that paths and flake references resolve
# correctly when a consumer flake applies the overlay.
{ hypr-rdp }:
let
  # Paths must be captured in `let` BEFORE the overlay function, otherwise they
  # get evaluated in the wrong context when the overlay is applied by a consumer flake
  write-polkit-theme-src = ./write-polkit-theme;
  hyprpolkitagent-src = ./hyprpolkitagent;
  keystone-dpms-wake-src = ./keystone-dpms-wake.nix;
  keystone-lock-src = ./keystone-lock.nix;
  keystone-suspend-src = ./keystone-suspend.nix;
  ai-apps-src = ./ai-apps;
in
final: prev: {
  keystone-desktop = {
    write-polkit-theme = final.callPackage write-polkit-theme-src { };
    hyprpolkitagent = final.callPackage hyprpolkitagent-src { };
    hypr-rdp = hypr-rdp.packages.${final.stdenv.hostPlatform.system}.hypr-rdp.overrideAttrs (old: {
      buildInputs = (old.buildInputs or [ ]) ++ [ final.zstd ];
    });
    keystone-dpms-wake = final.callPackage keystone-dpms-wake-src {
      hyprlandPkg = final.hyprland;
    };
    keystone-lock = final.callPackage keystone-lock-src {
      hyprlandPkg = final.hyprland;
    };
    # Vendor AI desktop apps (unfree, x86_64-linux). Built only on request.
    ai-apps = final.callPackage ai-apps-src { };
    keystone-suspend = final.callPackage keystone-suspend-src {
      inherit (final.keystone-desktop) keystone-lock;
    };
  };
}
