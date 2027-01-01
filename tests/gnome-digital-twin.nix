{
  self,
  nixpkgs,
  home-manager,
  system,
}:
let
  pkgs = import nixpkgs {
    inherit system;
    overlays = [ self.overlays.default ];
  };
  username = "alice";
  uid = 1000;
  homeDirectory = "/home/${username}";
  repoPath = "${homeDirectory}/repos/${username}/dotfiles";
  evidenceHelper = builtins.readFile ./lib/twin_evidence.py;
in
pkgs.testers.runNixOSTest {
  # Forgejo ubuntu-latest runners run inside Kata VMs without nested KVM;
  # allow software-emulated execution on CI while still using KVM when present.
  requiredFeatures.kvm = false;
  name = "keystone-desktop-gnome-digital-twin";

  nodes.machine =
    { lib, ... }:
    {
      imports = [
        home-manager.nixosModules.home-manager
        self.nixosModules.default
      ];

      nixpkgs.overlays = lib.mkForce [ self.overlays.default ];
      system.stateVersion = "25.05";

      virtualisation = {
        memorySize = 4096;
        cores = 2;
        diskSize = 4096;
        qemu.options = [
          "-vga none"
          "-device virtio-gpu-pci,xres=1280,yres=720"
        ];
      };

      users.users.${username} = {
        isNormalUser = true;
        inherit uid;
        home = homeDirectory;
        createHome = true;
        password = "testpass";
        extraGroups = [
          "wheel"
          "video"
          "audio"
        ];
      };

      keystone.desktop = {
        enable = true;
        user = username;
        environment = "gnome";
        obs.enable = false;
      };

      # Simulate a GNOME chooser/sidecar host where hypridle.service is also
      # installed system-wide in /etc/systemd/user. It MUST stay inactive
      # (ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE unmet) and NEVER fail
      # with start-limit-hit under GNOME.
      services.hypridle.enable = true;

      services.displayManager.autoLogin = {
        enable = true;
        user = username;
      };

      # Skip GNOME initial-setup wizard in the automated digital twin.
      services.gnome.gnome-initial-setup.enable = lib.mkForce false;

      # Enable Shell Eval API solely in the test VM so testScript can wait
      # deterministically for GNOME Shell startup completion and window focus.
      systemd.user.services."org.gnome.Shell@" = {
        serviceConfig = {
          ExecStart = [
            ""
            "${pkgs.gnome-shell}/bin/gnome-shell --unsafe-mode"
          ];
        };
      };

      # Provide /etc/resolv.conf in the offline twin so avahi-daemon starts cleanly,
      # and disable deprecated PipeWire JACK LD_LIBRARY_PATH in the VM harness
      # without altering the production desktop default.
      networking.nameservers = [ "127.0.0.1" ];
      services.pipewire.jack.enable = false;

      # Provide the production /run/current-system/keystone-system-flake pointer
      # so the unmodified keystoneAgentAssetSymlinks HM activation runs in full.
      system.systemBuilderCommands = ''
        printf '%s\n' '/var/lib/keystone-twin-flake' > "$out/keystone-system-flake"
      '';
      systemd.tmpfiles.rules = [
        "d /var/lib/keystone-twin-flake 0755 ${username} users -"
        "d /var/lib/keystone-twin-flake/agents 0755 ${username} users -"
      ];

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        users.${username} = {
          home = {
            inherit username homeDirectory;
            stateVersion = "25.05";
          };

          # Skip network repo cloning in the offline digital twin.
          keystone.repos = lib.mkForce { };

          keystone.terminal = {
            ai.enable = false;
            git.enable = false;
            sandbox.enable = false;
            dotfiles = {
              enable = true;
              inherit repoPath;
            };
          };

          keystone.desktop = {
            enable = true;
            environment = "gnome";
          };
        };
      };
    };

  testScript = ''
    import shlex

    ${evidenceHelper}

    USER = "${username}"
    UID = "${toString uid}"
    USER_ENV = (
        f"XDG_RUNTIME_DIR=/run/user/{UID} "
        f"DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{UID}/bus"
    )

    def run_user(cmd: str) -> str:
        return machine.succeed(f"su - {USER} -c {shlex.quote(f'{USER_ENV} {cmd}')}")

    def shell_eval(js: str) -> str:
        return run_user(
            f"gdbus call --session -d org.gnome.Shell -o /org/gnome/Shell "
            f"-m org.gnome.Shell.Eval {shlex.quote(js)}"
        )

    screenshots = []
    checks = {}

    start_all()

    with subtest("Boot GNOME with GDM auto-login and Home Manager activation"):
        machine.wait_for_unit("multi-user.target")
        machine.wait_for_unit(f"home-manager-{USER}.service")
        machine.wait_for_unit("display-manager.service")
        machine.wait_for_file(f"/run/user/{UID}/wayland-0")
        machine.wait_for_unit("graphical-session.target", USER)
        machine.wait_until_succeeds(
            f"su - {USER} -c {shlex.quote(f'{USER_ENV} gdbus call --session -d org.gnome.Shell -o /org/gnome/Shell -m org.gnome.Shell.Eval Main.layoutManager._startingUp')} | grep -q 'true,..false'"
        )
        checks["gnome_shell_started"] = True

    with subtest("Verify hypridle.service is skipped and 0 user units failed"):
        # Confirm the system hypridle unit and our ConditionEnvironment override exist.
        machine.succeed("test -e /etc/systemd/user/hypridle.service")
        machine.succeed(
            "grep -Fq 'ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE' "
            "/etc/systemd/user/hypridle.service.d/overrides.conf"
        )

        # Confirm HYPRLAND_INSTANCE_SIGNATURE is NOT set in GNOME.
        user_env = run_user("systemctl --user show-environment")
        assert "HYPRLAND_INSTANCE_SIGNATURE=" not in user_env, (
            f"Unexpected HYPRLAND_INSTANCE_SIGNATURE in GNOME env:\n{user_env}"
        )
        assert "NIXOS_OZONE_WL=1" in user_env, (
            f"Expected NIXOS_OZONE_WL=1 in GNOME env:\n{user_env}"
        )

        # Confirm hypridle.service did not start and did not fail.
        hypridle_props = dict(
            line.split("=", 1)
            for line in run_user(
                "systemctl --user show -p ActiveState,SubState,Result,ConditionResult hypridle.service"
            ).strip().splitlines()
            if "=" in line
        )
        assert hypridle_props.get("ActiveState") == "inactive", f"hypridle ActiveState unexpected: {hypridle_props}"
        assert hypridle_props.get("Result") == "success", f"hypridle Result unexpected: {hypridle_props}"
        assert hypridle_props.get("ConditionResult") == "no", f"hypridle ConditionResult unexpected: {hypridle_props}"
        checks["hypridle_state"] = hypridle_props

        # Confirm ZERO failed systemd user units and ZERO failed system units.
        failed_user_units = [
            line.strip()
            for line in run_user("systemctl --user --failed --no-legend --plain").splitlines()
            if line.strip()
        ]
        assert failed_user_units == [], f"Expected 0 failed user units in GNOME, got: {failed_user_units}"
        checks["failed_user_units"] = failed_user_units

        failed_system_units = [
            line.strip()
            for line in machine.succeed("systemctl --failed --no-legend --plain").splitlines()
            if line.strip()
        ]
        assert failed_system_units == [], f"Expected 0 failed system units in GNOME, got: {failed_system_units}"
        checks["failed_system_units"] = failed_system_units

    with subtest("Verify GNOME theming, automatic appearance, and dotfiles"):
        enabled_ext = run_user("dconf read /org/gnome/shell/enabled-extensions").strip()
        assert "${pkgs.gnomeExtensions.night-theme-switcher.extensionUuid}" in enabled_ext, (
            f"Expected ${pkgs.gnomeExtensions.night-theme-switcher.extensionUuid} in enabled-extensions, got: {enabled_ext}"
        )
        location_enabled = run_user("dconf read /org/gnome/system/location/enabled").strip()
        assert location_enabled == "true", f"Expected location enabled=true, got: {location_enabled}"
        machine.succeed(f"test -d {shlex.quote('${repoPath}')}/.git")
        checks["automatic_appearance"] = {
            "enabled_extensions": enabled_ext,
            "location_enabled": location_enabled,
        }

    with subtest("Capture GNOME desktop, overview, and terminal screenshots"):
        # Close initial Activities overview so we capture the clean desktop.
        machine.send_key("esc")
        machine.sleep(2)
        screenshots.append(capture_and_verify_screenshot(machine, "gnome-desktop"))

        # Open GNOME Activities overview / application launcher.
        machine.send_key("meta_l")
        machine.sleep(2)
        screenshots.append(capture_and_verify_screenshot(machine, "gnome-overview"))

        # Return to desktop and launch GNOME Console to verify app rendering.
        machine.send_key("esc")
        machine.sleep(1)
        run_user("gapplication launch org.gnome.Console")
        machine.wait_until_succeeds(
            f"su - {USER} -c {shlex.quote(f'{USER_ENV} gdbus call --session -d org.gnome.Shell -o /org/gnome/Shell -m org.gnome.Shell.Eval global.display.focus_window.wm_class')} | grep -q 'true,...org.gnome.Console'"
        )
        machine.sleep(1)
        screenshots.append(capture_and_verify_screenshot(machine, "gnome-terminal"))

    write_evidence_manifest("gnome", screenshots, checks)
  '';
}
