# OldUnreal's Linux installer for Unreal Tournament 2004, pinned to one
# upstream commit. The script is self-contained (its src/ fragments are
# compiled into it upstream); at run time it downloads the game files and
# the latest patch into ~/.local/share/OldUnreal/UT2004 (override with
# `-d`), so no game data is built into the store. The wrapper supplies the
# tools the script checks for instead of relying on the host PATH: curl,
# jq, tar, 7z, unshield (UT2004's InstallShield CABs), zenity (GUI prompts
# and progress on GNOME) and magick (extracts the game icon for the
# application entry the installer creates; without it the entry points at
# the raw .ico).
{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  makeDesktopItem,
  bash,
  coreutils,
  curl,
  findutils,
  gzip,
  gnutar,
  imagemagick,
  jq,
  p7zip,
  unshield,
  xz,
  zenity,
  zstd,
}:

let
  rev = "2b65df17078286badc5e73a340b7d12650420a84";

  desktopItem = makeDesktopItem {
    name = "install-ut2004";
    desktopName = "Install Unreal Tournament 2004";
    genericName = "Game Installer";
    comment = "Install UT2004 from OldUnreal (downloads the game files on run)";
    exec = "install-ut2004 --application-entry=install";
    terminal = true;
    categories = [
      "Game"
      "Utility"
    ];
  };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "oldunreal-ut2004-installer";
  version = "1.3.2";

  src = fetchurl {
    url = "https://raw.githubusercontent.com/OldUnreal/FullGameInstallers/${rev}/Linux/install-ut2004.sh";
    hash = "sha256-IP+F6FSuVO4lrZ5ggnCWhNsOusMTwz5Aw1mCXgHFPNs=";
  };

  nativeBuildInputs = [ makeWrapper ];

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/lib/oldunreal-ut2004/install-ut2004.sh
    makeWrapper $out/lib/oldunreal-ut2004/install-ut2004.sh $out/bin/install-ut2004 \
      --prefix PATH : ${
        lib.makeBinPath [
          bash
          coreutils
          curl
          findutils
          gzip
          gnutar
          imagemagick
          jq
          p7zip
          unshield
          xz
          zenity
          zstd
        ]
      }
    install -Dm644 ${desktopItem}/share/applications/install-ut2004.desktop \
      $out/share/applications/install-ut2004.desktop
    runHook postInstall
  '';

  meta = {
    description = "OldUnreal installer for Unreal Tournament 2004 (Linux)";
    homepage = "https://github.com/OldUnreal/FullGameInstallers";
    mainProgram = "install-ut2004";
    platforms = lib.platforms.linux;
  };
})
