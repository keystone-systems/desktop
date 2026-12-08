{
  version,
  sha256,
  pname,
  repository,
  launcher,
  description,
  homepage,
  extraBuildInputs ? [ ],
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  addDriverRunpath,
  wrapGAppsHook3,
  makeWrapper,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  gcc-unwrapped,
  gdk-pixbuf,
  glib,
  gtk3,
  libdrm,
  libgbm,
  libglvnd,
  libnotify,
  libsecret,
  libXtst,
  libuuid,
  libusb1,
  libxkbcommon,
  nspr,
  nss,
  openssl,
  pango,
  systemd,
  tpm2-tss,
  vulkan-loader,
  xdg-utils,
  libX11,
  libxcb,
  libXcomposite,
  libXdamage,
  libXext,
  libXfixes,
  libXrandr,
}:

stdenv.mkDerivation (finalAttrs: {
  inherit pname version;

  src = fetchurl {
    url = "${repository}/pool/main/c/${pname}/${pname}_${finalAttrs.version}_amd64.deb";
    inherit sha256;
  };

  nativeBuildInputs = [
    autoPatchelfHook
    dpkg
    makeWrapper
    wrapGAppsHook3
  ];

  buildInputs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    gcc-unwrapped.lib
    gdk-pixbuf
    glib
    gtk3
    libdrm
    libgbm
    libglvnd
    libnotify
    libsecret
    libXtst
    libuuid
    libusb1
    libxkbcommon
    nspr
    nss
    openssl
    pango
    systemd
    tpm2-tss
    vulkan-loader
    libX11
    libxcb
    libXcomposite
    libXdamage
    libXext
    libXfixes
    libXrandr
  ]
  ++ extraBuildInputs;

  runtimeDependencies = [ systemd ];

  # The vendor bundle carries optional Qt shims and non-glibc prebuilds, but
  # its Debian package intentionally does not depend on Qt or musl.
  autoPatchelfIgnoreMissingDeps = [
    "libQt5Core.so.5"
    "libQt5Gui.so.5"
    "libQt5Widgets.so.5"
    "libQt6Core.so.6"
    "libQt6Gui.so.6"
    "libQt6Widgets.so.6"
    "libc.musl-x86_64.so.1"
  ];

  unpackPhase = ''
    runHook preUnpack
    # Vendor Chromium helpers may carry setuid bits. Use the user namespace sandbox.
    dpkg-deb --fsys-tarfile "$src" | tar -xf - --no-same-owner --mode=u-s,g-s
    runHook postUnpack
  '';

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib" "$out/share"
    cp -a "usr/lib/${pname}" "$out/lib/"
    cp -a usr/share/. "$out/share/"

    makeWrapper "$out/lib/${pname}/${launcher}" "$out/bin/${pname}" \
      --prefix PATH : ${lib.makeBinPath [ xdg-utils ]} \
      --prefix LD_LIBRARY_PATH : "${
        lib.makeLibraryPath [
          libglvnd
          vulkan-loader
        ]
      }:${addDriverRunpath.driverLink}/lib"

    runHook postInstall
  '';

  meta = {
    inherit description homepage;
    license = lib.licenses.unfree;
    mainProgram = pname;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
})
