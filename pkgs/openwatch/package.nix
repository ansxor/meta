{
  lib,
  buildGo127Module,
  fetchgit,
  pkgsCross,
  python3,
  makeWrapper,
  makeDesktopItem,
  writeShellApplication,
  symlinkJoin,
  bloom,
  proton,
  umu-launcher,
}:

let
  version = "1.0.25";
  rev = "99d790b6a7951e371d67d4df871bf42977926ba5";
  mingw = pkgsCross.mingwW64;
  meta = {
    description = "OpenWatch server and Proton launcher for a compatible local game client";
    homepage = "https://app.radicle.xyz/nodes/seed.radicle.at/rad:z4S2XbwjZoabBeiEaVqxuB4Ukvbp9";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
  };

  openwatch = buildGo127Module {
    pname = "openwatch";
    inherit version meta;
    src = fetchgit {
      url = "https://seed.radicle.at/z4S2XbwjZoabBeiEaVqxuB4Ukvbp9.git";
      inherit rev;
      hash = "sha256-YLrPAbE5dOkfKVSN+uwrSYuoY6H3sfFF0KIKBbGyBME=";
    };
    vendorHash = "sha256-nLcy9gPCPtG2DiL7aLrso7v94d31a/zRStPMstKqv3U=";

    nativeBuildInputs = [
      python3
      mingw.stdenv.cc
      makeWrapper
    ];

    # Only the Windows GUI enables cgo. Both it and its embedded DLL need
    # static MinGW runtimes: Proton doesn't provide the compiler's DLLs.
    env.CGO_ENABLED = "0";
    buildPhase = ''
      runHook preBuild
      substituteInPlace tools/build.py \
        --replace-fail '"-Wl,-Bstatic", "-lwinpthread", "-Wl,-Bdynamic"' \
          '"-static", "-L${mingw.windows.pthreads}/lib", "-lwinpthread", "-Wl,--no-insert-timestamp"'
      unset CC CXX
      OW_RELEASE=v${version} CGO_LDFLAGS=-static python3 tools/build.py --commit ${rev}
      runHook postBuild
    '';

    checkPhase = ''
      runHook preCheck
      build/OpenWatchServer version | grep -F 'v${version} ${rev}'
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      app=$out/libexec/openwatch
      install -Dm755 -t "$app" build/{OpenWatchServer,OpenWatchLauncher.exe,OpenWatchServer.exe,openwatch.dll}
      ln -s OpenWatchServer.exe "$app/openwatch.exe"
      install -Dm644 -t "$app/data" data/*.{json,csv}
      install -Dm644 -t "$app" LICENSE NOTICE REUSE.toml CREDITS.md
      cp -r LICENSES "$app/"
      install -Dm644 docs/assets/openwatch-mark.svg "$out/share/icons/hicolor/scalable/apps/openwatch.svg"
      makeWrapper "$app/OpenWatchServer" "$out/bin/OpenWatchServer" \
        --run 'export OPENWATCH_CONFIG_DIR="''${OPENWATCH_CONFIG_DIR:-''${XDG_DATA_HOME:-$HOME/.local/share}/openwatch}"'
      runHook postInstall
    '';
  };

  launcher = writeShellApplication {
    name = "openwatch";
    runtimeInputs = [
      bloom
      umu-launcher
    ];
    text = ''
      export PROTONPATH=${proton}
      export WINEPREFIX=/mnt/games/umu/openwatch
      exec bloom-game --profile default --direct=false \
        --latency one-frame --render 2560x1440 --cap 240 "$@" \
        -- umu-run ${openwatch}/libexec/openwatch/OpenWatchLauncher.exe
    '';
  };

  desktop = makeDesktopItem {
    name = "openwatch";
    desktopName = "OpenWatch";
    exec = "${launcher}/bin/openwatch";
    icon = "openwatch";
    categories = [ "Game" ];
  };
in
symlinkJoin {
  pname = "openwatch";
  inherit version;
  paths = [
    openwatch
    launcher
    desktop
  ];
  meta = meta // {
    mainProgram = "openwatch";
  };
}
