{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoconf,
  bison,
  flex,
  perl,
  python3,
  pkgsCross,
}:

let
  version = "11.0-20261204";
  wineRev = "deb9b85fce70bf6198128499891cea28a2641978";
  user32 = stdenv.mkDerivation {
    pname = "wine-cachyos-user32-pointer";
    inherit version;
    src = fetchurl {
      url = "https://codeload.github.com/CachyOS/wine-cachyos/tar.gz/${wineRev}";
      name = "wine-cachyos-${wineRev}.tar.gz";
      hash = "sha256-9C/uQ8jVOmTme6WOLgUDeDpj/kQYjQ2rbE+34aJ/CPg=";
    };
    patches = [ ./mouse-pointer.patch ];
    nativeBuildInputs = [
      autoconf
      bison
      flex
      perl
      python3
      pkgsCross.mingwW64.stdenv.cc
    ];
    preConfigure = ''
      patchShebangs tools/make_requests tools/make_specfiles dlls/winevulkan/make_vulkan
      XDG_CACHE_HOME=$TMPDIR bash autogen.sh
    '';
    configureFlags = [
      "--enable-win64"
      "--without-x"
      "--without-freetype"
      "--disable-tests"
    ];
    enableParallelBuilding = true;
    buildFlags = [ "dlls/user32/x86_64-windows/user32.dll" ];
    installPhase = ''
      install -Dm644 dlls/user32/x86_64-windows/user32.dll $out/user32.dll
    '';
    dontFixup = true;
  };
in
stdenvNoCC.mkDerivation {
  pname = "proton-cachyos-pointer";
  inherit version;
  src = fetchurl {
    url = "https://github.com/CachyOS/proton-cachyos/releases/download/cachyos-${version}-slr/proton-cachyos-${version}-slr-x86_64_v3.tar.xz";
    hash = "sha256-h11fT9gq/J8KEnAHMJL9hIVeMry3tIl59uTrLK+4cuk=";
  };
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;
  installPhase = ''
    mkdir -p $out
    cp -a ./. $out/
    install -m644 ${user32}/user32.dll $out/files/lib/wine/x86_64-windows/user32.dll
  '';
  meta = {
    description = "CachyOS Proton x86-64-v3 with Wine mouse GetPointerInfo for 64-bit Gio applications";
    platforms = [ "x86_64-linux" ];
    license = lib.licenses.bsd3;
  };
}
