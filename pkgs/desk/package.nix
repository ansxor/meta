# Private headless Wayland desktops for agents, driven through cua-driver.
{
  lib,
  writeShellApplication,
  writeText,
  writeTextDir,
  runtimeShell,
  at-spi2-core,
  coreutils,
  cua-driver,
  dbus,
  gnugrep,
  jq,
  procps,
  sway,
  systemd,
  util-linux,
  wtype,
}:

let
  swayConfig = writeText "desk-sway-config" ''
    output HEADLESS-1 mode 1600x900
    default_border none
    default_floating_border none
    focus_on_window_activation focus
    exec exec "$DESK" _session
  '';

  # The launcher listens on $XDG_RUNTIME_DIR/at-spi/bus and would replace the
  # user's own socket there. Its default dbus-broker needs systemd on the bus.
  accessibilityBus = writeTextDir "org.a11y.Bus.service" ''
    [D-BUS Service]
    Name=org.a11y.Bus
    Exec=${runtimeShell} -c 'XDG_RUNTIME_DIR=$RUNTIME_DIRECTORY ATSPI_DBUS_IMPLEMENTATION=dbus-daemon exec ${at-spi2-core}/libexec/at-spi-bus-launcher'
  '';

  # Only the accessibility bus can be activated. The system's session.conf would
  # also start second copies of the user's own services (darkman, portals).
  busConfig = writeText "desk-session-bus.conf" ''
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
      "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig>
      <type>session</type>
      <listen>unix:tmpdir=/tmp</listen>
      <servicedir>${accessibilityBus}</servicedir>
      <policy context="default">
        <allow send_destination="*" eavesdrop="true"/>
        <allow eavesdrop="true"/>
        <allow own="*"/>
      </policy>
    </busconfig>
  '';
in
writeShellApplication {
  name = "desk";
  runtimeInputs = [
    coreutils
    cua-driver
    dbus
    gnugrep
    jq
    procps
    sway
    systemd
    util-linux
    wtype
  ];
  text = ''
    sway_config=${swayConfig}
    bus_config=${busConfig}
    ${builtins.readFile ./desk.sh}
  '';
  meta = {
    description = "Private Wayland desktops for agents";
    platforms = lib.platforms.linux;
  };
}
