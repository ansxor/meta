{
  lib,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  gtk4,
  webkitgtk_6_0,
  glib,
  libglvnd,
  libpulseaudio,
  libx11,
  libxcb,
  libxcursor,
  libxi,
  libxkbcommon,
  patchelf,
  vulkan-loader,
  wayland,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "openbnet";
  version = "0-unstable-2026-12-20";

  src = fetchFromGitHub {
    owner = "GloriousEggroll";
    repo = "openbnet";
    rev = "487fb5a65e0916e9cc1d58187d8fe401516c044e";
    hash = "sha256-AbVr7GLLGMleghUf9H5zHPcdCCorYaIsUqqc7HhJWzY=";
  };

  cargoLock = {
    lockFile = "${finalAttrs.src}/Cargo.lock";
  };

  # The default workspace members plus the GTK sign-in window. openbnet-webpane
  # is left out: it needs WPE WebKit, which nixpkgs' webkitgtk_6_0 does not
  # build. Without it openbnet shows its own simpler home page and opens the
  # shop in the browser. openbnet-gamelogin (the Windows helper that signs
  # games in when Battle.net's services are switched on) is also left out;
  # games then show their own login screen.
  cargoBuildFlags = [
    "-p"
    "openbnet"
    "-p"
    "openbnet-webview"
    "-p"
    "openbnet-voice"
  ];

  nativeBuildInputs = [
    pkg-config
    patchelf
  ];

  buildInputs = [
    gtk4
    webkitgtk_6_0
    glib
    libglvnd
    libx11
    libxkbcommon
    vulkan-loader
    wayland
  ];

  doCheck = false;

  # winit, xkbcommon-dl and wgpu dlopen libwayland, libxkbcommon, the X11
  # libraries and libvulkan at runtime instead of linking them, so the
  # launcher binary would not find them in the Nix store without this RUNPATH.
  # openbnet-voice dlopens libpulse the same way. This runs in postFixup
  # because the patchelfHook in fixupPhase would otherwise rewrite RUNPATH
  # to only the linked libraries' directories.
  postFixup = ''
    patchelf --add-rpath ${
      lib.makeLibraryPath [
        wayland
        libxkbcommon
        vulkan-loader
        libglvnd
        libx11
        libxcb
        libxcursor
        libxi
      ]
    } $out/bin/openbattlenet
    patchelf --add-rpath ${lib.makeLibraryPath [ libpulseaudio ]} $out/bin/openbnet-voice
  '';

  installPhase = ''
    runHook preInstall
    for bin in openbattlenet openbnet-webview openbnet-voice; do
      install -Dm755 target/*/release/$bin $out/bin/$bin
    done
    install -Dm644 crates/openbnet/assets/openbattlenet.desktop $out/share/applications/openbattlenet.desktop
    install -Dm644 crates/openbnet/assets/openbattlenet.svg $out/share/icons/hicolor/scalable/apps/openbattlenet.svg
    runHook postInstall
  '';

  meta = {
    description = "Open-source Battle.net launcher for Linux (OpenBattlenet)";
    homepage = "https://github.com/GloriousEggroll/openbnet";
    license = lib.licenses.gpl3Plus;
    mainProgram = "openbattlenet";
    platforms = [ "x86_64-linux" ];
  };
})
