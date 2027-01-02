# Dragon Quest X (the Japanese MMO) under umu-launcher and Proton-CachyOS,
# the Proton build the ethene.wiki Linux guide recommends because its
# pre-rendered cutscenes play. One prefix holds the game and dqxclarity (the
# English fan translation); nothing from Square Enix is built into the store.
#
#   dqx install    download the free-trial installer (~3 GB) and run it
#   dqx launcher   official launcher: first patch, account registration
#   dqx            dqxclarity; its Launch tab starts the game
#   dqx clarity    sync the Nix-built dqxclarity into the prefix
#
# With `vpnRunner` set, every command runs under it; `dqx --direct ...` does not.
{
  lib,
  stdenvNoCC,
  fetchurl,
  buildDotnetModule,
  dotnetCorePackages,
  python3,
  symlinkJoin,
  writeShellApplication,
  makeDesktopItem,
  umu-launcher,
  curl,
  unzip,
  dqxclaritySrc,
  prefix ? "$HOME/Games/dqx",
  vpnRunner ? null,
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

  # Upstream release zip used solely to extract the three MSVC/Windows-only
  # native DLLs (LocaleHook.dll, PacketWarden.dll, wanakana.dll) that
  # DqxClarity.csproj embeds into dqxclarity.exe; version.dll is in the repo.
  upstreamClarityZip = fetchurl {
    url = "https://github.com/dqx-translation-project/dqxclarity/releases/download/v6.10.0/dqxclarity.zip";
    hash = "sha256-DidKfPVJHJMo26HXl/MXPKhl+CfeJ6Ax6YHMSJFZo84=";
  };

  clarity = buildDotnetModule {
    pname = "dqxclarity";
    version = lib.strings.trim (builtins.readFile "${dqxclaritySrc}/version.update");
    src = dqxclaritySrc;

    projectFile = "DqxClarity/DqxClarity.csproj";
    nugetDeps = ./deps.json;
    dotnet-sdk = dotnetCorePackages.sdk_9_0;
    dotnet-runtime = dotnetCorePackages.runtime_9_0;

    runtimeId = "win-x64";
    selfContainedBuild = true;
    dotnetFlags = [
      "-p:EnableWindowsTargeting=true"
      "-p:PublishSingleFile=true"
    ];

    nativeBuildInputs = [ python3 ];

    preBuild = ''
      python3 ${./extract-native-dlls.py} ${upstreamClarityZip} DqxClarity/native
      for dll in LocaleHook.dll PacketWarden.dll wanakana.dll version.dll; do
        test -f "DqxClarity/native/$dll" || { echo "missing native/$dll" >&2; exit 1; }
      done
    '';

    # Publish a self-contained Windows PE single-file binary; skip Linux ELF fixups/wrappers.
    dontFixup = true;
    installPhase = ''
      runHook preInstall
      mkdir -p $out/misc_files
      dotnet publish DqxClarity/DqxClarity.csproj \
        --no-restore -c Release -r win-x64 --self-contained true \
        -p:EnableWindowsTargeting=true -p:PublishSingleFile=true \
        -p:Version="$version" -o publish_out
      cp publish_out/dqxclarity.exe $out/
      cp version.update $out/
      cp clarity_dialog.db $out/misc_files/
      runHook postInstall
    '';
  };

  dqx = writeShellApplication {
    name = "dqx";
    runtimeInputs = [
      umu-launcher
      curl
      unzip
    ];
    text = ''
      if [ "''${1:-}" = --direct ]; then
        shift
      ${lib.optionalString (vpnRunner != null) ''
        else
          exec ${vpnRunner} "$0" --direct "$@"
      ''}
      fi

      prefix=''${DQX_PREFIX:-${prefix}}
      game="$prefix/drive_c/Program Files (x86)/SquareEnix/DRAGON QUEST X"
      steamuser="$prefix/drive_c/users/steamuser"
      clarity_dir="$steamuser/dqxclarity"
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

      # The installers and launchers resolve paths like .\Bin.0\ against
      # the working directory, as when Steam or Explorer starts them.
      run() (
        cd "$(dirname "$1")"
        umu-run "$1"
      )

      require_game() {
        if [ ! -f "$game/Boot/DQXBoot.exe" ]; then
          echo "DQX is not installed in $prefix; run 'dqx install' first." >&2
          exit 1
        fi
      }

      install_clarity() {
        # Sync the locally built dqxclarity.exe into the prefix without touching
        # user_settings.ini, language-packs/, or an existing clarity_dialog.db cache.
        mkdir -p "$clarity_dir/misc_files"
        install -m 644 ${clarity}/dqxclarity.exe "$clarity_dir/dqxclarity.exe"
        install -m 644 ${clarity}/version.update "$clarity_dir/version.update"
        if [ ! -f "$clarity_dir/misc_files/clarity_dialog.db" ]; then
          install -m 644 ${clarity}/misc_files/clarity_dialog.db "$clarity_dir/misc_files/clarity_dialog.db"
        fi
        printf '%s
' "${clarity}" > "$clarity_dir/.nix-clarity-store"
      }

      ensure_clarity() {
        if [ ! -f "$clarity_dir/dqxclarity.exe" ]           || [ ! -f "$clarity_dir/.nix-clarity-store" ]           || [ "$(cat "$clarity_dir/.nix-clarity-store")" != "${clarity}" ]; then
          install_clarity
        fi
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
          run "$(find "$dir" -iname DQXInstaller_ft.exe -print -quit)"
          require_game
          rm -rf "$dir"
          echo "Installed. Run 'dqx launcher' to patch the game and register your account."
          ;;
        launcher)
          require_game
          run "$game/Boot/DQXBoot.exe"
          ;;
        clarity)
          require_game
          install_clarity
          ;;
        play)
          require_game
          ensure_clarity
          run "$clarity_dir/dqxclarity.exe"
          ;;
        *)
          echo "usage: dqx [--direct] [play|install|launcher|clarity]" >&2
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
  passthru = { inherit clarity; };
  meta = {
    description = "Dragon Quest X with locally built dqxclarity under umu-launcher and Proton-CachyOS";
    homepage = "https://ethene.wiki/wiki/Linux_Installation";
    platforms = [ "x86_64-linux" ];
    mainProgram = "dqx";
  };
}
