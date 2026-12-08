# Vendor desktop AI apps, repackaged from the vendors' Debian packages.
#
# x86_64-linux only and unfree. Nothing here is built unless a consumer
# enables keystone.desktop.ai.<app>, so these stay out of the flake's packages
# and checks.
{
  callPackage,
  libseccomp,
  libcap_ng,
  pipewire,
}:
let
  releases = builtins.fromJSON (builtins.readFile ./releases.json);
in
{
  chatgpt = callPackage ./desktop-deb.nix (
    releases.chatgpt-linux
    // {
      pname = "chatgpt";
      launcher = "codex-launcher";
      repository = "https://persistent.oaistatic.com/codex-app-prod/linux/deb";
      description = "ChatGPT desktop app with Codex integration";
      homepage = "https://chatgpt.com/codex/";
    }
  );
  claude-desktop = callPackage ./desktop-deb.nix (
    releases.claude-desktop
    // {
      pname = "claude-desktop";
      launcher = "claude-desktop";
      extraBuildInputs = [
        libseccomp
        libcap_ng
        pipewire
      ];
      repository = "https://downloads.claude.ai/claude-desktop/apt/stable";
      description = "Anthropic Claude desktop app";
      homepage = "https://claude.com/download";
    }
  );
}
