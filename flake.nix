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
      vmTestNames = [ "template-dotfiles-twin" ];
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
          ];
          # Hoisted here, NEVER computed from _module.args (see above).
          _module.args.desktopInputs = desktopInputs;
          # Theming and the hyprland module reference
          # pkgs.keystone-desktop.{write-polkit-theme,hyprpolkitagent,
          # keystone-dpms-wake}; the wrapper applies the overlay so consumers
          # do not have to.
          nixpkgs.overlays = [ self.overlays.default ];
          home-manager.sharedModules = [ self.homeModules.default ];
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
        in
        {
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
