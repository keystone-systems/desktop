# AI desktop apps

The desktop product can install the ChatGPT and Claude desktop apps.

- New options `keystone.desktop.ai.{chatgpt,claude}.{enable,package}`.
- Each app follows the terminal's matching CLI toggle by default
  (`keystone.terminal.ai.codex` for ChatGPT, `keystone.terminal.ai.claudeCode`
  for Claude), but only on x86_64-linux with unfree packages allowed. Set the
  desktop option to override.
- Packages live at `pkgs.keystone-desktop.ai-apps.{chatgpt,claude-desktop}`,
  repackaged from the vendors' Debian packages. The builder and pins
  (`pkgs/ai-apps/releases.json`) are ported from ks-config. No updater ships
  with them yet.
- The desktop installs the apps and nothing else; it writes no app
  configuration.
