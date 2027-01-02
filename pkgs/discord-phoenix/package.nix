{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  brotli,
  copyDesktopItems,
  makeDesktopItem,
  makeWrapper,
  alsa-lib,
  at-spi2-core,
  cairo,
  cups,
  curl,
  dbus,
  expat,
  fontconfig,
  glib,
  gst_all_1,
  libgbm,
  libglvnd,
  libpulseaudio,
  libva,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  nspr,
  nss,
  pango,
  pipewire,
  systemd,
  vulkan-loader,
  wayland,
  xdg-utils,
}:

let
  # Match distros.linux-x86_64 in https://assets.sunbird.tools/discord.json.
  sunbirdVersion = "0.8.9";
  sunbird = fetchurl {
    url = "https://github.com/sunbird-tools/sunbird/releases/download/v${sunbirdVersion}/libphoenix-linux-x86_64.so";
    hash = "sha256-7JMmIqLXg+aDLxL01EVzPnSThuEs4goZ4Kyfdvgeswc=";
  };
  # Phoenix loads GStreamer, appsink, video, DMA-BUF and VA by soname.
  gstLibs = with gst_all_1; [
    gstreamer.out
    gst-plugins-base
    gst-plugins-bad
  ];
  gstPlugins =
    gstLibs
    ++ (with gst_all_1; [
      gst-plugins-good
      gst-libav
    ]);
  runtimeLibs = gstLibs ++ [
    curl
    fontconfig
    libgbm
    libglvnd
    libva
    libx11
    libxcb
    pipewire
    vulkan-loader
    wayland
  ];
in
stdenv.mkDerivation rec {
  pname = "discord-phoenix";
  version = "2.0.101652";

  src = fetchurl {
    url = "https://stable.dl2.discordapp.net/distro/phoenix/stable/linux/x64/${version}/full.distro";
    hash = "sha256-UXd5pUiBUTFOCiiwI3ZQm+iWwF7L/iNf0GJpO/kaZN0=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    brotli
    copyDesktopItems
    makeWrapper
  ];

  buildInputs = [
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    expat
    glib
    libgbm
    libpulseaudio
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    nspr
    nss
    pango
    stdenv.cc.cc.lib
    systemd
  ];

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/discord-phoenix
    brotli -dc < "$src" | tar -xC $out/opt/discord-phoenix --strip-components=1 files

    # The sandboxed helper loads OpenH264 without the wrapper's library path.
    patchelf --add-needed libstdc++.so.6 $out/opt/discord-phoenix/lib/discord-phoenix/discord-openh264-helper

    makeWrapper $out/opt/discord-phoenix/bin/discord-phoenix $out/bin/discord-phoenix \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibs} \
      --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : ${lib.makeSearchPath "lib/gstreamer-1.0" gstPlugins} \
      --prefix PATH : ${lib.makeBinPath [ xdg-utils ]} \
      --prefix LD_PRELOAD : ${sunbird}
    install -Dm644 ${./sunbird.svg} $out/share/icons/hicolor/scalable/apps/discord-phoenix.svg

    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "com.discord.libdiscord";
      desktopName = "Discord Phoenix (Sunbird)";
      exec = "discord-phoenix %U";
      icon = "discord-phoenix";
      startupWMClass = "com.discord.libdiscord";
      categories = [
        "Network"
        "InstantMessaging"
      ];
    })
  ];

  meta = {
    description = "Discord's native desktop client with Sunbird ${sunbirdVersion}";
    homepage = "https://sunbird.tools/";
    license = lib.licenses.unfree;
    mainProgram = "discord-phoenix";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
