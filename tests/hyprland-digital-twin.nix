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
  name = "keystone-desktop-hyprland-digital-twin";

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

      # Software GL rendering for Hyprland / Aquamarine / Quickshell inside
      # headless QEMU virtio-gpu without host GPU passthrough.
      environment.sessionVariables = {
        LIBGL_ALWAYS_SOFTWARE = "1";
        QSG_RHI_BACKEND = "opengl";
        WLR_RENDERER_ALLOW_SOFTWARE = "1";
        WLR_NO_HARDWARE_CURSORS = "1";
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
          "render"
          "audio"
        ];
      };

      keystone.desktop = {
        enable = true;
        user = username;
        environment = "hyprland";
        obs.enable = false;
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
            environment = "hyprland";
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
        return machine.succeed(f"su - {USER} -c {shlex.quote(f'export {USER_ENV}; {cmd}')}")

    def run_hypr(cmd: str) -> str:
        return run_user(
            f'eval "$(systemctl --user show-environment | grep -E "^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE|OMARCHY_PATH)=" | sed "s/^/export /")"; {cmd}'
        )

    screenshots = []
    checks = {}

    start_all()

    with subtest("Boot Hyprland with greetd/UWSM and fail-closed startup lock"):
        machine.wait_for_unit("multi-user.target")
        machine.wait_for_unit(f"home-manager-{USER}.service")
        machine.wait_for_unit("greetd.service")
        machine.wait_for_file(f"/run/user/{UID}/bus")
        # greetd starts UWSM asynchronously after PAM; wait until UWSM activates
        # graphical-session.target and the startup lock service.
        machine.wait_until_succeeds(
            f"su - {USER} -c {shlex.quote(f'{USER_ENV} systemctl --user is-active --quiet graphical-session.target')}",
            timeout=90,
        )
        machine.wait_for_unit("keystone-startup-lock.service", USER)
        machine.wait_for_unit("keystone-hyprlock-startup.service", USER)

        # Let hyprlock render its frame before capturing the startup lock screen.
        machine.sleep(2)
        screenshots.append(capture_and_verify_screenshot(machine, "hyprland-startup-lock"))
        checks["startup_lock_active"] = True

    with subtest("Unlock startup hyprlock and verify live Hyprland session"):
        machine.send_chars("testpass\n")
        machine.wait_until_succeeds(
            f"su - {USER} -c {shlex.quote(f'export {USER_ENV}; test \"$(systemctl --user is-active keystone-hyprlock-startup.service || true)\" = inactive')}",
            timeout=60,
        )
        checks["startup_lock_unlocked"] = True

        # Wait for core Hyprland user services to settle.
        for svc in [
            "hypridle.service",
            "hyprpaper.service",
            "omarchy-shell.service",
            "mako.service",
            "elephant.service",
            "walker.service",
        ]:
            machine.wait_for_unit(svc, USER)

        # Verify HYPRLAND_INSTANCE_SIGNATURE and NIXOS_OZONE_WL are exported.
        user_env = run_user("systemctl --user show-environment")
        assert "HYPRLAND_INSTANCE_SIGNATURE=" in user_env, (
            f"Missing HYPRLAND_INSTANCE_SIGNATURE in Hyprland env:\n{user_env}"
        )
        assert "NIXOS_OZONE_WL=1" in user_env, (
            f"Missing NIXOS_OZONE_WL=1 in Hyprland env:\n{user_env}"
        )

        # Verify hypridle.service is active (running) in Hyprland.
        hypridle_props = dict(
            line.split("=", 1)
            for line in run_user(
                "systemctl --user show -p ActiveState,SubState,Result,ConditionResult hypridle.service"
            ).strip().splitlines()
            if "=" in line
        )
        assert hypridle_props.get("ActiveState") == "active", f"hypridle not active: {hypridle_props}"
        assert hypridle_props.get("ConditionResult") == "yes", f"hypridle condition unmet: {hypridle_props}"
        checks["hypridle_state"] = hypridle_props

        # Verify hyprsunset cleanly skipped on virtio DRM (not failed).
        hyprsunset_state = run_user("systemctl --user is-active hyprsunset.service || true").strip()
        assert hyprsunset_state != "failed", f"hyprsunset failed on virtio GPU: {hyprsunset_state}"

        # Verify ZERO failed systemd user units and ZERO failed system units.
        failed_user_units = [
            line.strip()
            for line in run_user("systemctl --user --failed --no-legend --plain").splitlines()
            if line.strip()
        ]
        assert failed_user_units == [], f"Expected 0 failed user units in Hyprland, got: {failed_user_units}"
        checks["failed_user_units"] = failed_user_units

        failed_system_units = [
            line.strip()
            for line in machine.succeed("systemctl --failed --no-legend --plain").splitlines()
            if line.strip()
        ]
        assert failed_system_units == [], f"Expected 0 failed system units in Hyprland, got: {failed_system_units}"
        checks["failed_system_units"] = failed_system_units

    with subtest("Verify Hyprland monitor, theme/wallpaper, and dotfiles"):
        monitors = json.loads(run_hypr("hyprctl monitors -j"))
        assert len(monitors) >= 1, f"Expected at least 1 Hyprland monitor, got: {monitors}"
        machine.succeed(f"test -d {shlex.quote('${repoPath}')}/.git")
        machine.succeed(f"test -e {shlex.quote('${homeDirectory}/.config/themes/current')}")
        machine.succeed(f"test -e {shlex.quote('${homeDirectory}/.config/keystone/current/background')}")
        checks["monitors"] = [m.get("name") for m in monitors]

    with subtest("Verify Quattro shell IPC and capture Hyprland terminal and launcher screenshots"):
        # Verify Quickshell IPC responds cleanly.
        ping_cmd = (
            f"su - {USER} -c "
            + shlex.quote(
                f'export {USER_ENV}; eval "$(systemctl --user show-environment | grep -E "^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE|OMARCHY_PATH)=" | sed "s/^/export /")"; omarchy-shell -q shell reloadConfig'
            )
        )
        machine.wait_until_succeeds(ping_cmd, timeout=60)
        checks["omarchy_shell_ipc"] = True

        # Launch Ghostty terminal via Hyprland's Lua dispatcher and wait for it to map.
        run_hypr("hyprctl dispatch 'hl.dsp.exec_cmd(\"ghostty\")'")
        machine.wait_until_succeeds(
            f"su - {USER} -c "
            + shlex.quote(
                f'export {USER_ENV}; eval "$(systemctl --user show-environment | grep -E "^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE)=" | sed "s/^/export /")"; hyprctl clients -j | grep -qi ghostty'
            ),
            timeout=60,
        )
        machine.sleep(1)
        screenshots.append(capture_and_verify_screenshot(machine, "hyprland-terminal"))

        # Send a themed Mako notification and launch Wofi over the desktop,
        # waiting for both surfaces to be confirmed by makoctl and Hyprland layers.
        run_hypr("notify-send 'Keystone Digital Twin' 'Hyprland session verified with 0 failed user units'")
        machine.wait_until_succeeds(
            f"su - {USER} -c "
            + shlex.quote(
                f'export {USER_ENV}; eval "$(systemctl --user show-environment | grep -E "^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE)=" | sed "s/^/export /")"; makoctl list | grep -Fq "Keystone Digital Twin"'
            ),
            timeout=30,
        )
        checks["mako_notification_visible"] = True

        run_hypr("hyprctl dispatch 'hl.dsp.exec_cmd(\"wofi --show drun\")'")
        machine.wait_until_succeeds(
            f"su - {USER} -c "
            + shlex.quote(
                f'export {USER_ENV}; eval "$(systemctl --user show-environment | grep -E "^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE)=" | sed "s/^/export /")"; hyprctl layers -j | grep -qi wofi'
            ),
            timeout=30,
        )
        checks["launcher_layer_mapped"] = True

        machine.sleep(1)
        screenshots.append(capture_and_verify_screenshot(machine, "hyprland-launcher"))

    write_evidence_manifest("hyprland", screenshots, checks)
  '';
}
