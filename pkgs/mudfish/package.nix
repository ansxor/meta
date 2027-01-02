# Mudfish Cloud VPN: upstream's Makeself installer, unpacked instead of run.
# The binaries hard-code /opt/mudfish/<version>/ for their siblings, etc/ and
# var/, so modules/nixos/mudfish.nix mounts this package there for the service.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  writeShellScriptBin,
  bzip2,
  dhcpcd,
  glib,
  elfutils,
  zlib,
  openssl,
  gcc,
}:

let
  # Mudfish shells out to dhclient (gone from nixpkgs) in exactly two shapes:
  # `dhclient -d -pf <pidfile> <iface>` and `dhclient -pf <pidfile> -r <iface>`.
  # Translate both to dhcpcd, writing our own pid so it matches the pidfile
  # Mudfish handed us. Full VPN mode's catch-all routes arrive as classless
  # static routes, which dhcpcd only installs if it requests them. The
  # resolv.conf hook and udev would both reach the host from inside Mudfish's
  # network namespace.
  dhclient = writeShellScriptBin "dhclient" ''
    pidfile=""
    release=0
    iface=""
    while [ $# -gt 0 ]; do
      case "$1" in
        -pf) pidfile=$2; shift 2 ;;
        -r) release=1; shift ;;
        -*) shift ;;
        *) iface=$1; shift ;;
      esac
    done
    if [ "$release" = 1 ]; then
      exec ${lib.getExe dhcpcd} -k "$iface"
    fi
    if [ -n "$pidfile" ]; then
      printf '%s\n' "$$" > "$pidfile"
    fi
    exec ${lib.getExe dhcpcd} --nobackground --noarp --nodev \
      --nohook resolv.conf --option classless_static_routes "$iface"
  '';
in
stdenv.mkDerivation rec {
  pname = "mudfish";
  version = "6.7.3";

  src = fetchurl {
    url = "https://mudfish.net/releases/mudfish-${version}-linux-x86_64.sh";
    hash = "sha256-9YC073c+XdKgTIhPubngItKDNnHCwOrEdNM+8lY1bgA=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    bzip2
  ];
  buildInputs = [
    glib
    elfutils
    zlib
    openssl
    gcc.cc.lib
  ];

  unpackPhase = ''
    runHook preUnpack
    mkdir unpacked
    skip=$(sed -n 's/^skip="\([0-9][0-9]*\)"/\1/p' "$src" | head -n 1)
    tail -n +$((skip + 1)) "$src" | bzip2 -dc | tar -xf - -C unpacked
    runHook postUnpack
  '';
  sourceRoot = "unpacked";

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/etc" "$out/sbin" "$out/share" "$out/var"
    cp -r bin/. "$out/bin/"
    cp -r etc/. "$out/etc/"
    cp -r sbin/. "$out/sbin/"
    # Upstream's setup script writes to /opt and /usr; the NixOS module
    # provides those paths instead.
    rm -f "$out/bin/pkg_linux_setup.sh"
    # mudstat needs the non-wide NCURSES6_* symbol versions, which nixpkgs'
    # ncurses does not provide (wide-only libncurses). Nothing else in the
    # package references it, so drop the standalone diagnostic rather than
    # ship a binary that cannot load.
    rm -f "$out/bin/mudstat"
    cp share/mudrun_logo.png "$out/share/"
    runHook postInstall
  '';

  passthru = { inherit dhclient; };

  meta = {
    description = "Mudfish Cloud VPN (game-routing VPN client and launcher)";
    homepage = "https://mudfish.net/";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "mudrun-headless";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
