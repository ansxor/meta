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

    inputs.self.packages.${stdenv.hostPlatform.system}.openwatch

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
    # pkgs/dqx). The prefix lives on the games drive, outside the backup. Runs
    # in Mudfish's network namespace (modules/nixos/mudfish.nix).
    (callPackage ../../../../pkgs/dqx/package.nix {
      dqxclaritySrc = inputs.dqxclarity;
      prefix = "/mnt/games/dqx";
      vpnRunner = "mudfish-run";
    })

    # Bare-metal HSA/HIP dual-model Hy-MT3-1.8B Q8_0 translator + resident
    # LFM3-1.7B QAD-Q4_0 lore distiller (`slime` and pre-configured `slime-dqx`,
    # reachable from inside Mudfish at http://192.168.213.1:8084 and from host
    # at http://127.0.0.1:8084).
    inputs.slime.packages.${stdenv.hostPlatform.system}.slime
    (writeShellApplication {
      name = "slime-dqx";
      runtimeInputs = [ inputs.slime.packages.${stdenv.hostPlatform.system}.slime ];
      text = ''
        distill_model="''${SLIME_DISTILL_MODEL-$HOME/.cache/huggingface/lfm3-1.7b-gguf/LFM3-1.7B-QAD-Q4_0.gguf}"
        extra_args=()
        if [[ -n "$distill_model" && -f "$distill_model" ]]; then
          extra_args+=(--distill-model "$distill_model")
        fi
        exec slime \
          -m "''${SLIME_MODEL:-$HOME/.cache/huggingface/hy-mt3-1.8b-gguf/Hy-MT3-1.8B-Q8_0.gguf}" \
          "''${extra_args[@]}" \
          --clarity-db "''${SLIME_CLARITY_DB:-/mnt/games/dqx/drive_c/users/steamuser/dqxclarity/misc_files/clarity_dialog.db}" \
          --demo-db "''${SLIME_DEMO_DB:-$HOME/.local/share/slime/lore/dqx_hand_demos.tsv}" \
          --host "''${SLIME_HOST:-0.0.0.0}" \
          --port "''${SLIME_PORT:-8084}" \
          "$@"
      '';
    })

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
