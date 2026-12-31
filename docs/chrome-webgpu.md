# Hardware WebGPU in Linux Chrome

Chrome can use the GPU for WebGPU on a Linux desktop with a working Vulkan
driver. On NixOS, check that the host exposes its Mesa Vulkan driver manifest
under `/run/opengl-driver/share/vulkan/icd.d/`. Mesa uses RADV for AMD GPUs
and ANV for supported Intel GPUs.

Set the flags in the consumer's Home Manager configuration. This example
uses the `pkgs.keystone.google-chrome` package provided by Keystone OS.

```nix
{ lib, pkgs, ... }:
let
  chrome = pkgs.keystone.google-chrome.override {
    commandLineArgs = "--enable-features=WaylandWindowDecorations,Vulkan --use-angle=vulkan";
  };
in
{
  home.packages = [ chrome ];

  # Use the same package for any custom Chrome profile entries.
  xdg.desktopEntries.chrome-work = {
    name = "Google Chrome (Work)";
    exec = "${lib.getExe chrome} --profile-directory=\"Profile 1\" --new-window %U";
    icon = "google-chrome";
  };
}
```

The Chrome wrapper can add `--enable-features=WaylandWindowDecorations`
before the consumer flags in a Wayland session. Chrome uses the last
`--enable-features` switch, so include both features in that switch. Keep the
overridden package as the only Chrome entry in `home.packages` so the packaged
desktop entry and `google-chrome-stable` agree with any custom launchers.

Keep `--enable-unsafe-webgpu` out of everyday launchers. Chromium warns that
it can expose security issues to websites and recommends it only for
development. For an experiment that needs it, use a separate Chrome user
data directory and open only trusted test pages. [Chromium flag description](https://chromium.googlesource.com/chromium/src/+/main/chrome/browser/flag_descriptions.h)

Apply the Home Manager configuration and fully quit and reopen Chrome. In
`chrome://version`, check the command line for both switches. In
`chrome://gpu`, check the renderer for ANGLE Vulkan and the hardware driver.
On a trusted HTTPS page or localhost, run this in DevTools to check the
adapter the WebGPU API actually selects.

```js
const adapter = await navigator.gpu?.requestAdapter();
console.log(adapter && {
  vendor: adapter.info.vendor,
  architecture: adapter.info.architecture,
  fallback: adapter.info.isFallbackAdapter,
  shaderF16: adapter.features.has("shader-f16"),
  maxBufferSize: adapter.limits.maxBufferSize,
});
```

A missing adapter means WebGPU is unavailable to the page. SwiftShader or
`fallback: true` means the probe did not confirm hardware WebGPU. A Vulkan
manifest and the renderer reported by `chrome://gpu` are useful diagnostics.
The adapter returned to the page is the hardware check.

On Chrome 158.0.8127.107 with an AMD Radeon RX 9070 XT and Mesa RADV, this
recipe returned `amd` / `rdna-4`, `fallback: false`, `shaderF16: true`, and
a buffer limit of 4,294,967,292 bytes in headless Chrome. This result covers
WebGPU adapter selection on that setup. Verify the adapter in your desktop
session, especially on a different GPU or driver.

To restore Chrome's standard launch behavior, remove the override, apply
Home Manager, and fully quit and reopen Chrome.
