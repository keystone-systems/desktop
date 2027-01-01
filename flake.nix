{
  description = "ks.systems/desktop — Keystone desktop environments (Hyprland session wiring, scripts, menus, theming, dotfile templates)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Used by the checks only; consumers bring their own home-manager.
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    terminal = {
      url = "github:keystone-systems/terminal/52e88f381131d357c5c4c715ecdf81cee143b541";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-x86-darwin.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    hypr-rdp = {
      url = "github:MuNeNICK/hypr-rdp";
      # Keep libva and the rest of the graphical runtime aligned with the
      # desktop package set instead of mixing libraries from two nixpkgs pins.
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-flatpak.url = "github:gmodena/nix-flatpak";

    # Quattro is the sole Omarchy source for QML, themes, templates, assets,
    # and the explicitly allowlisted compatibility scripts.
    omarchy = {
      url = "github:basecamp/omarchy/quattro";
      flake = false;
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      home-manager,
      terminal,
      hypr-rdp,
      nix-flatpak,
      omarchy,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # Inputs handed to the modules via _module.args. Named desktopInputs — a
      # distinct name that cannot collide with keystone terminal's
      # keystoneInputs at HM scope (the documented "defined multiple times"
      # trap when both module trees are active in one HM evaluation).
      desktopInputs = {
        inherit
          hypr-rdp
          omarchy
          ;
        terminalThemeCatalog = terminal.lib.templatesPath + "/themes/.config/themes";
        terminalThemeNames = terminal.lib.themeNames;
        desktopSelf = self;
      };

      # nixpkgs with this flake's overlay applied, for the packages output.
      overlaidPkgs = import nixpkgs {
        inherit system;
        overlays = [ self.overlays.default ];
      };
      mkHome =
        {
          system ? "x86_64-linux",
          username,
          homeDirectory ? "/home/${username}",
          stateVersion ? "25.05",
          environment ? "hyprland",
          extraModules ? [ ],
          pkgs ? import nixpkgs {
            inherit system;
            overlays = [ self.overlays.default ];
          },
        }:
        home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            self.homeModules.default
            {
              home.username = nixpkgs.lib.mkDefault username;
              home.homeDirectory = nixpkgs.lib.mkDefault homeDirectory;
              home.stateVersion = nixpkgs.lib.mkDefault stateVersion;
              programs.home-manager.enable = nixpkgs.lib.mkDefault true;
              keystone.terminal = {
                enable = nixpkgs.lib.mkDefault true;
                ai.enable = nixpkgs.lib.mkDefault false;
                git.enable = nixpkgs.lib.mkDefault false;
              };
              keystone.desktop = {
                enable = nixpkgs.lib.mkDefault true;
                environment = nixpkgs.lib.mkDefault environment;
              };
            }
          ]
          ++ extraModules;
        };
      desktopManifest = terminal.lib.dotfiles.manifestFrom ./templates;
      manifestOverlap = nixpkgs.lib.intersectLists (map (
        entry: entry.path
      ) terminal.lib.dotfiles.manifest) (map (entry: entry.path) desktopManifest);
      manifestOverlapMessage = "terminal and desktop dotfile templates overlap: ${nixpkgs.lib.concatStringsSep ", " manifestOverlap}";

      tests = import ./tests {
        inherit
          self
          nixpkgs
          home-manager
          omarchy
          terminal
          ;
        inherit system;
      };
      # Tests that compile Hyprland, Quickshell, hypr-rdp or the terminal AI
      # tools when the store is cold. Too slow for `nix flake check`.
      buildTestNames = [
        "desktop-hyprland-lua"
        "desktop-main-menu-entries"
        "dpms-dispatch-contract"
        "home-standalone"
        "quattro-readonly-command-properties"
        "quattro-runtime-contract"
        "remote-desktop-contract"
        "template-binaries"
      ];
      # NixOS VM tests, which need KVM.
      vmTestNames = [
        "template-dotfiles-twin"
        "gnome-digital-twin"
        "hyprland-digital-twin"
      ];
    in
    {
      nixosModules = {
        default = {
          # nix-flatpak is imported here, hoisted at the flake level: deriving
          # imports from _module.args is keystone's documented infinite
          # recursion trap — flake-module imports must never depend on
          # module-system arguments.
          imports = [
            nix-flatpak.nixosModules.nix-flatpak
            ./modules/nixos/default.nix
            (
              { options, ... }:
              {
                config = nixpkgs.lib.optionalAttrs (options ? home-manager) {
                  home-manager.sharedModules = [ self.homeModules.default ];
                };
              }
            )
          ];
          # Hoisted here, NEVER computed from _module.args (see above).
          _module.args.desktopInputs = desktopInputs;
          # Theming and the hyprland module reference
          # pkgs.keystone-desktop.{write-polkit-theme,hyprpolkitagent,
          # keystone-dpms-wake}; the wrapper applies the overlay so consumers
          # do not have to.
          nixpkgs.overlays = [ self.overlays.default ];
        };
        # Bare per-DE modules, à-la-carte. They read the option surface
        # declared by modules/nixos/default.nix and expect desktopInputs in
        # _module.args — importing them standalone requires providing both.
        hyprland = ./modules/nixos/hyprland.nix;
        gnome = ./modules/nixos/gnome.nix;
        niri = ./modules/nixos/niri.nix;
      };

      homeModules.default = {
        imports = [
          terminal.homeModules.default
          ./modules/home/default.nix
        ];
        _module.args.desktopInputs = desktopInputs;
      };

      overlays.default = nixpkgs.lib.composeManyExtensions [
        terminal.overlays.default
        (import ./pkgs { inherit hypr-rdp; })
      ];

      packages.${system} = {
        inherit (overlaidPkgs.keystone-desktop)
          keystone-dpms-wake
          keystone-lock
          keystone-suspend
          write-polkit-theme
          hyprpolkitagent
          hypr-rdp
          ;

        # Published separately so registering the GDM session does not add
        # the compositor or its portal to the GNOME NixOS closure.
        hyprland-session-runtime = overlaidPkgs.buildEnv {
          name = "hyprland-session-runtime";
          paths = with overlaidPkgs; [
            hyprland
            uwsm
            hyprlock
            xdg-desktop-portal-hyprland
          ];
          pathsToLink = [
            "/bin"
            "/share"
          ];
        };

        # The composed terminal + desktop tree as one starter set. The two
        # manifests MUST NOT contain the same file path.
        dotfile-templates =
          assert nixpkgs.lib.assertMsg (manifestOverlap == [ ]) manifestOverlapMessage;
          pkgs.runCommand "keystone-dotfile-templates" { } ''
            mkdir -p $out
            cp -r ${terminal.packages.${system}.dotfile-templates}/. $out/
            chmod -R u+w $out
            cp -r ${./templates}/. $out/
          '';

        # Seed a user's dotfiles checkout with the template stow packages.
        # Templates are a starter set the user COPIES and then owns — nix
        # never links or stows them from the store. Existing files are
        # skipped unless --force is given.
        seed-dotfiles = pkgs.writeShellApplication {
          name = "seed-dotfiles";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.findutils
          ];
          text = ''
            usage() {
              echo "Usage: seed-dotfiles [--force] <dotfiles-packages-dir>" >&2
              echo "  e.g. seed-dotfiles ~/repos/\$USER/dotfiles/packages" >&2
            }

            force=0
            target=""
            for arg in "$@"; do
              case "$arg" in
                --force) force=1 ;;
                -h | --help)
                  usage
                  exit 0
                  ;;
                *) target="$arg" ;;
              esac
            done

            if [ -z "$target" ]; then
              usage
              exit 2
            fi

            templates=${self.packages.${system}.dotfile-templates}
            mkdir -p "$target"

            cd "$templates"
            find . -type f -print0 | while IFS= read -r -d "" f; do
              rel="''${f#./}"
              dest="$target/$rel"
              if [ -e "$dest" ] && [ "$force" -ne 1 ]; then
                echo "skip (exists): $rel"
                continue
              fi
              # install (not cp): store files are read-only; the seeded copy
              # must be writable — the user owns it from here on.
              install -D -m 0644 "$f" "$dest"
              echo "seeded: $rel"
            done
          '';
        };
      };

      lib = {
        inherit mkHome;
        templatesPath = ./templates;
        dotfiles.manifest =
          assert nixpkgs.lib.assertMsg (manifestOverlap == [ ]) manifestOverlapMessage;
          terminal.lib.dotfiles.manifest ++ desktopManifest;
      };

      # `nix flake check` is the fast lint tier: it builds only these.
      checks.${system} = removeAttrs tests (buildTestNames ++ vmTestNames) // {
        # Also rejects any tracked .nix file that does not parse.
        formatting = pkgs.runCommand "formatting" { nativeBuildInputs = [ self.formatter.${system} ]; } ''
          find ${self} -name '*.nix' -exec nixfmt --check {} +
          touch $out
        '';
        mk-home-multi-user =
          let
            alice = mkHome {
              inherit system;
              pkgs = overlaidPkgs;
              username = "alice";
            };
            bob = mkHome {
              inherit system;
              pkgs = overlaidPkgs;
              username = "bob";
            };
            drvKey = p: builtins.unsafeDiscardStringContext p.drvPath;
            bDrvs = builtins.listToAttrs (
              map (p: {
                name = drvKey p;
                value = true;
              }) bob.config.home.packages
            );
            sharedCount = builtins.length (
              builtins.filter (p: builtins.hasAttr (drvKey p) bDrvs) alice.config.home.packages
            );
            totalCount = builtins.length alice.config.home.packages;
          in
          assert nixpkgs.lib.assertMsg (
            alice.config.home.username == "alice" && alice.config.home.homeDirectory == "/home/alice"
          ) "mkHome must bind alice's username and homeDirectory";
          assert nixpkgs.lib.assertMsg (
            bob.config.home.username == "bob" && bob.config.home.homeDirectory == "/home/bob"
          ) "mkHome must bind bob's username and homeDirectory";
          assert nixpkgs.lib.assertMsg (totalCount > 0 && sharedCount * 10 >= totalCount * 8)
            "at least 80% of desktop home.packages must be shared username-independently (got ${toString sharedCount}/${toString totalCount})";
          pkgs.runCommand "desktop-mk-home-multi-user" { } ''
            touch $out
          '';
        nixos-without-home-manager =
          let
            eval = nixpkgs.lib.nixosSystem {
              inherit system;
              modules = [
                self.nixosModules.default
                {
                  system.stateVersion = "25.05";
                  boot.loader.systemd-boot.enable = true;
                  fileSystems."/" = {
                    device = "/dev/null";
                    fsType = "ext4";
                  };
                  users.users.alice.isNormalUser = true;
                  keystone.desktop = {
                    enable = true;
                    user = "alice";
                  };
                }
              ];
            };
            evalRemoteDesktop = nixpkgs.lib.nixosSystem {
              inherit system;
              modules = [
                self.nixosModules.default
                {
                  system.stateVersion = "25.05";
                  boot.loader.systemd-boot.enable = true;
                  fileSystems."/" = {
                    device = "/dev/null";
                    fsType = "ext4";
                  };
                  users.users.alice.isNormalUser = true;
                  services.tailscale.enable = true;
                  keystone.desktop = {
                    enable = true;
                    user = "alice";
                    environment = "hyprland";
                    remoteDesktop.enable = true;
                  };
                }
              ];
            };
            evalRemoteDesktopOutOfBand = nixpkgs.lib.nixosSystem {
              inherit system;
              modules = [
                self.nixosModules.default
                {
                  system.stateVersion = "25.05";
                  boot.loader.systemd-boot.enable = true;
                  fileSystems."/" = {
                    device = "/dev/null";
                    fsType = "ext4";
                  };
                  users.users.alice.isNormalUser = true;
                  services.tailscale.enable = true;
                  keystone.desktop = {
                    enable = true;
                    user = "alice";
                    environment = "hyprland";
                    remoteDesktop = {
                      enable = true;
                      managedOutOfBand = true;
                    };
                  };
                }
              ];
            };
            failedRemoteDesktopAssertions = builtins.filter (
              a: !a.assertion
            ) evalRemoteDesktop.config.assertions;
          in
          assert nixpkgs.lib.assertMsg (
            !(eval.options ? home-manager)
          ) "desktop nixosModules.default must evaluate cleanly without embedded home-manager";
          assert nixpkgs.lib.assertMsg eval.config.keystone.desktop.enable
            "desktop nixosModules.default must remain enabled without embedded home-manager";
          assert nixpkgs.lib.assertMsg (builtins.isString eval.config.system.build.toplevel.drvPath)
            "desktop nixosModules.default must evaluate system.build.toplevel cleanly without home-manager";
          assert nixpkgs.lib.assertMsg
            (builtins.any (
              a: nixpkgs.lib.hasInfix "keystone.desktop.remoteDesktop on Hyprland" a.message
            ) failedRemoteDesktopAssertions)
            "HM-free desktop evaluation must reject NixOS-level Hyprland remoteDesktop instead of silently dropping it";
          assert nixpkgs.lib.assertMsg
            (
              builtins.isString evalRemoteDesktopOutOfBand.config.system.build.toplevel.drvPath
              &&
                builtins.elem "tailscaled.service"
                  evalRemoteDesktopOutOfBand.config.systemd.services."user@".after
              &&
                builtins.elem "tailscaled.service"
                  evalRemoteDesktopOutOfBand.config.systemd.services."user@".wants
            )
            "HM-free desktop evaluation with managedOutOfBand = true must retain NixOS Tailscale user@ ordering";
          pkgs.runCommand "desktop-nixos-without-home-manager" { } ''
            touch $out
          '';
        flake-lock-hygiene =
          let
            lock = builtins.fromJSON (builtins.readFile ./flake.lock);
            nodes = builtins.attrValues lock.nodes;
            countRepo =
              repo: builtins.length (builtins.filter (n: (n.original.repo or n.locked.repo or "") == repo) nodes);
            nixpkgsCount = countRepo "nixpkgs";
            hmCount = countRepo "home-manager";
            craneCount = countRepo "crane";
          in
          assert nixpkgs.lib.assertMsg (
            nixpkgsCount == 1
          ) "flake.lock must contain exactly 1 nixpkgs node (found ${toString nixpkgsCount})";
          assert nixpkgs.lib.assertMsg (
            hmCount <= 1
          ) "flake.lock must contain at most 1 home-manager node (found ${toString hmCount})";
          assert nixpkgs.lib.assertMsg (
            craneCount <= 1
          ) "flake.lock must contain at most 1 crane node (found ${toString craneCount})";
          pkgs.runCommand "desktop-flake-lock-hygiene" { } ''
            touch $out
          '';
      };

      # Tests `nix flake check` never builds; run one by name, for example
      # `nix build .#buildTests.home-standalone`, or a whole tier with `.all`.
      legacyPackages.${system} =
        let
          tier =
            name: names:
            let
              selected = nixpkgs.lib.getAttrs names tests;
            in
            selected // { all = pkgs.linkFarm name selected; };
          sampleA = mkHome {
            inherit system;
            pkgs = overlaidPkgs;
            username = "keystone-prebake-a";
          };
          sampleB = mkHome {
            inherit system;
            pkgs = overlaidPkgs;
            username = "keystone-prebake-b";
          };
          drvKey = p: builtins.unsafeDiscardStringContext p.drvPath;
          bDrvs = builtins.listToAttrs (
            map (p: {
              name = drvKey p;
              value = true;
            }) sampleB.config.home.packages
          );
          sharedPackages = builtins.filter (
            p: builtins.hasAttr (drvKey p) bDrvs
          ) sampleA.config.home.packages;
        in
        {
          shared-home-closure = overlaidPkgs.linkFarm "keystone-desktop-shared-home-closure" (
            [
              {
                name = "home-manager";
                path = home-manager.packages.${system}.home-manager;
              }
              {
                name = "dotfile-templates";
                path = self.packages.${system}.dotfile-templates;
              }
            ]
            ++ nixpkgs.lib.imap0 (i: p: {
              name = "packages/${toString i}-${nixpkgs.lib.getName p}";
              path = p;
            }) sharedPackages
          );
          buildTests = tier "build-tests" buildTestNames;
          vmTests = tier "vm-tests" vmTestNames;
        };

      formatter.${system} = pkgs.nixfmt;

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          nixfmt
          nil
          shellcheck
          jq
        ];
      };
    };
}
