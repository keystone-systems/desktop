# AI desktop apps: the graphical half of the terminal's AI offer.
#
# ks.systems/terminal owns keystone.terminal.ai and installs the coding CLIs.
# This module adds the matching vendor desktop apps. Each app follows its CLI
# by default, so one set of terminal toggles covers both:
#
#   keystone.terminal.ai.claudeCode.enable  ->  Claude desktop
#   keystone.terminal.ai.codex.enable       ->  ChatGPT desktop (bundles Codex)
#
# The follow only applies where the app can be installed: x86_64-linux with
# unfree packages allowed. Setting keystone.desktop.ai.<app>.enable overrides
# it either way. Like the terminal, this only installs; it writes no app
# configuration.
{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.keystone.desktop;
  terminalAi = config.keystone.terminal.ai;
  installable =
    pkgs.stdenv.hostPlatform.system == "x86_64-linux" && (pkgs.config.allowUnfree or false);
  follows = cli: installable && terminalAi.enable && (terminalAi.${cli}.enable or true);
  mkApp = name: attr: cli: {
    enable = mkOption {
      type = types.bool;
      default = follows cli;
      defaultText = literalExpression ''
        x86_64-linux && allowUnfree && keystone.terminal.ai.enable
        && keystone.terminal.ai.${cli}.enable
      '';
      description = "Install the ${name} desktop app (x86_64-linux, unfree).";
    };
    package = mkOption {
      type = types.package;
      default = pkgs.keystone-desktop.ai-apps.${attr};
      defaultText = literalExpression "pkgs.keystone-desktop.ai-apps.${attr}";
      description = "Package providing the ${name} desktop app.";
    };
  };
in
{
  options.keystone.desktop.ai = {
    chatgpt = mkApp "ChatGPT" "chatgpt" "codex";
    claude = mkApp "Claude" "claude-desktop" "claudeCode";
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion =
          !(cfg.ai.chatgpt.enable || cfg.ai.claude.enable)
          || pkgs.stdenv.hostPlatform.system == "x86_64-linux";
        message = "keystone.desktop.ai apps are only packaged for x86_64-linux.";
      }
    ];

    home.packages =
      # The ChatGPT app bundles Codex, whose Linux sandbox needs bwrap on PATH.
      optionals cfg.ai.chatgpt.enable [
        cfg.ai.chatgpt.package
        pkgs.bubblewrap
      ]
      ++ optional cfg.ai.claude.enable cfg.ai.claude.package;
  };
}
