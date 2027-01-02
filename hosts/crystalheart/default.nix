{ inputs, ... }:

{
  imports = [
    ./hardware.nix
    ./disks.nix
    ./local-ai.nix

    ../../modules/nixos/common.nix
    ../../modules/nixos/backup.nix
    ../../modules/nixos/boot.nix
    ../../modules/nixos/desktop.nix
    ../../modules/nixos/dns-block.nix
    ../../modules/nixos/gaming.nix
    ../../modules/nixos/game-handoff.nix
    ../../modules/nixos/mudfish.nix
    ../../modules/nixos/services.nix
    ../../modules/nixos/virtualisation.nix
    ../../modules/nixos/vfio.nix

    inputs.bloom.nixosModules.default
    inputs.nixos-hardware.nixosModules.common-cpu-amd
    inputs.nixos-hardware.nixosModules.common-gpu-amd
    inputs.nixos-hardware.nixosModules.common-pc-ssd
  ];

  # Same as Arch (the flake attribute stays lowercase), so LAN/Tailscale
  # names, GSConnect (KDE Connect) peers, and Syncthing see the same machine.
  networking.hostName = "CrystalHeart";

  nix.settings.extra-substituters = [
    "https://sonora.cachix.org"
    "https://albedo.cachix.org"
    "https://tg.cachix.org"
  ];
  nix.settings.extra-trusted-public-keys = [
    "sonora.cachix.org-1:qbPeDsvZPbwUWHpQS5Oe0bjz5oHAVscHem+MCzwrc9Q="
    "albedo.cachix.org-1:IS9j0mxv++EvWfedcgFRTQFBUBL+H/ahWy0LzK67qJ0="
    "tg.cachix.org-1:e2ux5xNOJcVN2s4iA0+Q1Ptc50scVTx63EDRr8S6B+Q="
  ];

  # Set once at install time. Do not bump this on upgrades.
  system.stateVersion = "26.05";
}
