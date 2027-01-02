{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  terminal = "${pkgs.foot}/bin/foot --config=/dev/null ${pkgs.fish}/bin/fish";
  # The session's logind idle inhibitor must not suppress local lock timeouts.
  screenIdle = pkgs.swayidle.override { systemdSupport = false; };
  lock = "${pkgs.swaylock}/bin/swaylock -f -c 000000";
  swaymsg = "${pkgs.sway}/bin/swaymsg";
  nightConfig = pkgs.writeText "agent-night.conf" ''
    output * bg #000000 solid_color
    xwayland disable
    bindsym Mod4+Return exec ${terminal}
    bindsym Mod4+l exec ${lock}
    bindsym Mod4+Shift+e exit
    exec ${terminal}
    exec ${screenIdle}/bin/swayidle -w \
      timeout 120 '${lock}' \
      timeout 130 '${swaymsg} "output * power off"' \
      resume '${swaymsg} "output * power on"'
    exec ${pkgs.swayidle}/bin/swayidle -w before-sleep '${lock}'
  '';
  nightSession = pkgs.writeShellScript "agent-night" ''
    power="agent-night-power@$XDG_SESSION_ID.service"
    systemctl --no-ask-password start "$power"
    systemctl --user start agent-desktop.service
    rgb() {
      timeout 10 ${pkgs.openrgb}/bin/openrgb --client 127.0.0.1:6742 "$@"
    }
    restore() {
      systemctl --no-ask-password stop "$power"
      if [[ $saved == yes ]]; then
        rgb --profile agent-night-restore
      fi
    }
    trap restore EXIT
    saved=no
    if rgb --save-profile agent-night-restore; then
      saved=yes
      rgb --color 000000
    fi
    systemd-inhibit --what=idle --why="Agent Night" \
      ${pkgs.sway}/bin/sway -c ${nightConfig}
  '';
in
{
  security.pam.services.swaylock = { };
  services.displayManager.sessionPackages = [
    (pkgs.writeTextFile {
      name = "agent-night-session";
      destination = "/share/wayland-sessions/agent-night.desktop";
      passthru.providedSessions = [ "agent-night" ];
      text = ''
        [Desktop Entry]
        Name=Agent Night
        Type=Application
        Exec=${nightSession}
        DesktopNames=sway
      '';
    })
  ];

  services.xserver.enable = true;
  services.xserver.xkb.layout = "us,ca";
  services.libinput.enable = true;

  services.displayManager.gdm.enable = true;
  services.displayManager.defaultSession = "bloom";
  services.desktopManager.gnome.enable = true;
  services.desktopManager.plasma6.enable = false;
  services.desktopManager.bloom = {
    enable = true;
    skydive.enable = true;
    package = inputs.bloom.packages.${pkgs.stdenv.hostPlatform.system}.bloom-with-speech;
    configFile = (pkgs.formats.toml { }).generate "bloom.toml" {
      display = {
        hdr = true;
        vrr = true;
        tearing = "fullscreen";
      };
      shortcuts.save-report = [ "<Super><Control>F12" ];
    };
  };

  # KDE Connect protocol through the GSConnect GNOME Shell extension.
  programs.kdeconnect = {
    enable = true;
    package = lib.mkForce pkgs.gnomeExtensions.gsconnect;
  };

  # KDE Partition Manager with its kpmcore root helper.
  programs.partition-manager.enable = true;

  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      xdg-desktop-portal-gnome
    ];
  };

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    jack.enable = true;
  };
  services.pulseaudio.enable = false;

  services.printing.enable = true;
  services.avahi = {
    enable = true;
    nssmdns4 = true;
  };

  services.gvfs.enable = true;
  services.udisks2.enable = true;
  services.devmon.enable = true;
  services.upower.enable = true;

  environment.systemPackages = with pkgs.gnomeExtensions; [
    appindicator
    forge
    pomodoro-timer
    just-perfection
  ];

  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-color-emoji
      cascadia-code
      monaspace
      input-fonts
      nerd-fonts.symbols-only
      nerd-fonts.fira-code
      nerd-fonts.jetbrains-mono
    ];
    fontDir.enable = true;
  };
}
