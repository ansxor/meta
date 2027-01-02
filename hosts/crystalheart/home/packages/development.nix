{ inputs, pkgs, ... }:

let
  # Newer nixpkgs' Radicle; see nixpkgs-radicle in flake.nix. Every Radicle 1.x
  # is marked insecure: node traffic is unencrypted and peers can be
  # impersonated, so use it for public repositories only until Radicle 2.
  # https://radicle.dev/2026/09/23/disclosure-of-vulnerability-in-network-protocol.html
  radiclePkgs = import inputs.nixpkgs-radicle {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.permittedInsecurePackages = [ "radicle-node-1.12.0" ];
  };
in
{
  home.packages = with pkgs; [
    # Editors
    neovim
    helix
    kakoune
    emacs-pgtk
    vscode
    super
    sublime4
    zed-editor
    dafny
    alloy6
    jetbrains-toolbox

    # Coding agents and skill tooling
    antigravity-hub
    (callPackage ../../../../pkgs/ovnfs/package.nix { })
    (callPackage ../../../../pkgs/statechart/package.nix { })
    (callPackage ../../../../pkgs/qcscrawl/package.nix { })

    # Toolchains
    gcc
    cmake
    ninja
    meson
    pkg-config
    autoconf
    automake
    libtool
    bison
    flex
    patch
    gettext
    texinfo
    gdb
    valgrind
    ctags
    global
    glib
    cli11
    spirv-cross
    ghc
    cabal-install
    haxe
    jdk
    openjfx
    dotnet-sdk_8
    nodejs
    pnpm
    bun
    deno
    uv
    poetry
    pipx
    pyenv
    asdf-vm
    mise

    # Python environment carried over from the Arch install
    (python3.withPackages (
      ps: with ps; [
        numpy
        openpyxl
        huggingface-hub
        websocket-client
        playwright
        pyqt6
        pyqt6-webengine
        pyqt6-sip
        mysqlclient
        faster-whisper
        openai-whisper
        torch
      ]
    ))

    # DevOps / cloud / code quality
    terraform
    helm
    kubectl
    k9s
    kind
    kompose
    vultr-cli
    awscli2
    stripe-cli
    github-cli
    gh
    (callPackage ../../../../pkgs/tg/package.nix { })
    act
    ngrok
    upterm
    mkcert
    just
    jujutsu
    radiclePkgs.radicle-node
    fossil
    git-filter-repo
    git-crypt
    ruff
    prettier
    pyright
    basedpyright
    typescript-language-server
    bandit
    hugo
    # `bd` issue tracker (Linuxbrew on Arch); bundles its own Dolt.
    beads

    # Databases
    mysql-workbench
    letos
    valkey
    postgresql
    mariadb.client

    # Local AI / ROCm
    llama-cpp-vulkan
    rocmPackages.clr
    rocmPackages.rocm-smi
    rocmPackages.rocminfo

    # Android / security
    android-tools
    scrcpy
    radare2
    ghidra

    # Virtualisation clients
    distrobox
    winboat
    looking-glass-client
    virt-manager
  ];
}
