{ inputs, pkgs, ... }:

{
  home.packages = [
    # Pinned newer nixpkgs' yt-dlp; see nixpkgs-ytdlp in flake.nix.
    inputs.nixpkgs-ytdlp.legacyPackages.${pkgs.stdenv.hostPlatform.system}.yt-dlp
  ]
  ++ (with pkgs; [
    ffmpeg
    mpv
    poppler
  ]);
}
