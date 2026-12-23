# Dragon Quest X (the Japanese MMO) under umu-launcher and Proton-CachyOS,
# the Proton build the ethene.wiki Linux guide recommends because its
# pre-rendered cutscenes play. One prefix holds the game and dqxclarity (the
# English fan translation); nothing from Square Enix is built into the store.
#
#   dqx install    download the free-trial installer (~3 GB) and run it
#   dqx launcher   official launcher: first patch, account registration
#   dqx            dqxclarity; its Launch tab starts the game
#   dqx clarity    download or update dqxclarity
{
  lib,
  stdenvNoCC,
  fetchurl,
  symlinkJoin,
  writeShellApplication,
  makeDesktopItem,
  umu-launcher,
  curl,
  unzip,
  prefix ? "$HOME/Games/dqx",
}:

let
  proton = stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "proton-cachyos";
    version = "11.0-20260703";
    src = fetchurl {
      url = "https://github.com/CachyOS/proton-cachyos/releases/download/cachyos-${finalAttrs.version}-slr/proton-cachyos-${finalAttrs.version}-slr-x86_64.tar.xz";
      hash = "sha256-Yv9LJ1AYByPMAFOGCP5ofiHR2Rox72TOGnyfRsPbMQs=";
    };
    # Runs inside umu's Steam Runtime container, so its binaries and
    # shebangs stay as shipped.
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;
    installPhase = ''
      mkdir -p $out
      cp -a ./. $out/
    '';
  });

  dqx = writeShellApplication {
    name = "dqx";
    runtimeInputs = [
      umu-launcher
      curl
      unzip
    ];
    text = ''
      prefix=''${DQX_PREFIX:-${prefix}}
      game="$prefix/drive_c/Program Files (x86)/SquareEnix/DRAGON QUEST X"
      steamuser="$prefix/drive_c/users/steamuser"
      logs=''${XDG_STATE_HOME:-$HOME/.local/state}/dqx

      # Launch options from https://ethene.wiki/wiki/Linux_Installation.
      # The game and its installers need a Japanese locale; the DLL
      # overrides let cutscenes play and let dqxclarity's version.dll hook
      # load. PROTON_LOG=1 is the guide's stability workaround.
      export WINEPREFIX="$prefix" GAMEID=umu-dqx PROTONPATH=${proton}
      export PROTON_USE_WOW64=1 PROTON_LOG=1 PROTON_LOG_DIR="$logs"
      export LANG=ja_JP.UTF-8 LC_ALL=ja_JP.UTF-8
      export WINEDLLOVERRIDES="d3dx9_43=n,b;qasf,wmvdecod,wmadmod=n,b;version=n,b"
      mkdir -p "$prefix" "$logs"

      require_game() {
        if [ ! -f "$game/Boot/DQXBoot.exe" ]; then
          echo "DQX is not installed in $prefix; run 'dqx install' first." >&2
          exit 1
        fi
      }

      install_clarity() {
        zip="$steamuser/dqxclarity.zip"
        curl -fL -o "$zip" https://github.com/dqx-translation-project/dqxclarity/releases/latest/download/dqxclarity.zip
        # Overwrites in place so user_settings.ini (API keys, login) survives.
        unzip -oq "$zip" -d "$steamuser"
        rm "$zip"
      }

      case ''${1:-play} in
        install)
          # The installer refuses to run from outside the Windows drive.
          [ -f "$prefix/system.reg" ] || umu-run wineboot -u
          dir="$prefix/drive_c/DQXInstaller"
          zip="$dir/DQXInstaller_ft.zip"
          mkdir -p "$dir"
          if [ ! -f "$zip" ]; then
            curl -fL -C - -o "$zip.part" https://download.dqx.jp/dqlaunc/DQXInstaller_ft.zip
            mv "$zip.part" "$zip"
          fi
          unzip -oq "$zip" -d "$dir"
          umu-run "$(find "$dir" -iname DQXInstaller_ft.exe -print -quit)"
          require_game
          rm -rf "$dir"
          echo "Installed. Run 'dqx launcher' to patch the game and register your account."
          ;;
        launcher)
          require_game
          exec umu-run "$game/Boot/DQXBoot.exe"
          ;;
        clarity)
          require_game
          install_clarity
          ;;
        play)
          require_game
          [ -f "$steamuser/dqxclarity/dqxclarity.exe" ] || install_clarity
          exec umu-run "$steamuser/dqxclarity/dqxclarity.exe"
          ;;
        *)
          echo "usage: dqx [play|install|launcher|clarity]" >&2
          exit 2
          ;;
      esac
    '';
  };

  entry =
    name: desktopName: exec:
    makeDesktopItem {
      inherit name desktopName exec;
      icon = "applications-games";
      categories = [
        "Game"
        "RolePlaying"
      ];
    };
in
symlinkJoin {
  name = "dqx";
  paths = [
    dqx
    (entry "dqx" "Dragon Quest X" "dqx")
    (entry "dqx-launcher" "Dragon Quest X Launcher" "dqx launcher")
  ];
  meta = {
    description = "Dragon Quest X with dqxclarity under umu-launcher and Proton-CachyOS";
    homepage = "https://ethene.wiki/wiki/Linux_Installation";
    platforms = [ "x86_64-linux" ];
    mainProgram = "dqx";
  };
}
