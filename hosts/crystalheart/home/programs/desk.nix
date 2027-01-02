{ inputs, pkgs, ... }:

{
  home.packages = [
    inputs.bloom.packages.${pkgs.stdenv.hostPlatform.system}.cua-driver-bloom
  ];

  # Applies to every desk-<id>.slice: it goes away with its desktop, and one
  # runaway app cannot take the machine.
  xdg.configFile."systemd/user/desk-.slice.d/desk.conf".text = ''
    [Unit]
    StopWhenUnneeded=yes

    [Slice]
    MemoryMax=8G
  '';
}
