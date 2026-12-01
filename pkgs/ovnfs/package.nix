{
  lib,
  stdenvNoCC,
  fetchurl,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "ovnfs";
  version = "0.11.0";

  src = fetchurl {
    url = "https://github.com/stencil-hq/ovnfs/releases/download/v${finalAttrs.version}/ovnfs_${finalAttrs.version}_linux_amd64.tar.gz";
    hash = "sha256-FQnQjmaURRekyq89hFzmXVvKf2c4qXc8mKOd6Dt3ldM=";
  };

  sourceRoot = ".";
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 ovnfs "$out/bin/ovnfs"
    runHook postInstall
  '';

  meta = {
    description = "Copy-on-write checkouts of local directories";
    homepage = "https://github.com/stencil-hq/ovnfs";
    license = lib.licenses.mit;
    mainProgram = "ovnfs";
    platforms = [ "x86_64-linux" ];
  };
})
