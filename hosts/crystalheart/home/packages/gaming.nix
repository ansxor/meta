{ inputs, pkgs, ... }:

{
  home.packages = with pkgs; [
    # ETS2 Local Radio: `ets2-local-radio` installs the plugin and runs the
    # server in the Proton prefix (see pkgs/ets2-local-radio).
    (callPackage ../../../../pkgs/ets2-local-radio/package.nix { })

    # Open-source Battle.net launcher (`openbattlenet`); runs games through
    # umu-launcher and Proton below. Built from source in pkgs/openbnet (no
    # upstream releases); without the WPE web pane it opens the shop in a
    # browser instead of in-window.
    (callPackage ../../../../pkgs/openbnet/package.nix { })

    # BizHawk (`emuhawk-2_11_1-bin`, a prebuilt release; see pkgs/bizhawk).
    # Its own cores, including melonDS for the DS, ship in the release, so no
    # libretro cores are built. Add nixpkgs `libretro.*` cores here if needed.
    (import ../../../../pkgs/bizhawk/package.nix {
      inherit pkgs;
      src = inputs.bizhawk;
      libretroCores = [ ];
    })

    # OldUnreal's UT2004 installer (`install-ut2004`; see
    # pkgs/oldunreal-ut2004). Downloads the game and patch into
    # ~/.local/share/OldUnreal/UT2004 on run; nothing is built into the store.
    (callPackage ../../../../pkgs/oldunreal-ut2004/package.nix { })

    # Dragon Quest X + dqxclarity under umu and Proton-CachyOS (`dqx`; see
    # pkgs/dqx). The prefix lives on the games drive, outside the backup.
    (callPackage ../../../../pkgs/dqx/package.nix { prefix = "/mnt/games/dqx"; })

    lutris
    heroic
    # JNativeHook in MCSR Fairplay dlopens these X libraries, which are not on
    # the wrapper's default library path (see its NEEDED list).
    (prismlauncher.override {
      additionalLibs = [
        libxtst
        libxt
        libxinerama
        libxkbcommon
        libx11
        libxcb
      ];
    })
    atlauncher
    runelite
    # Third-party Jagex launcher for Linux (Jagex account login; launches RuneLite/RS3).
    bolt-launcher
    protontricks
    mangohud
    goverlay
    mame
    cemu
    mgba
    mesen
    dwarf-fortress
    overlayed
    intiface-central
    sidequest
    wayvr
    opencomposite
    sunshine
    herdr
    handy
    kando
    protonup-qt
    vkbasalt
    vulkan-tools
    umu-launcher
    opentrack
    deadlock-mod-manager
    # Wrapper keeps ~/.local/share/Archipelago writable; see pkgs/archipelago.
    (callPackage ../../../../pkgs/archipelago/package.nix { })
    # Ship of Harkinian (`soh`). Needs your own OoT ROM on first launch to
    # generate oot.o2r in ~/.local/share/soh.
    shipwright
  ];
}
