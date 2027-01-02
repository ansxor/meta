{
  config,
  pkgs,
  lib,
  ...
}:

# Arch `systemctl --user` units that are still relevant and run code that
# lives in the home directory (not packaged by nixpkgs). Each unit mirrors the
# Arch unit it replaces; the binaries stay at their $HOME paths. Each unit
# is conditioned on its program (or config), so it is skipped rather than
# restart-looped where that is missing.
#
# Units provided by NixOS or Home Manager already (pipewire, wireplumber,
# darkman, mpd, syncthing, opentabletdriver, gnome-keyring, xdg-user-dirs,
# ghostty, systemd-tmpfiles) are intentionally absent: their Arch copies were
# removed instead of being duplicated here.

let
  home = config.home.homeDirectory;
  user = config.home.username;

  # NixOS-provided binaries first, then the per-user dirs the Arch units
  # relied on. No /usr or /usr/local: those do not exist on NixOS.
  systemPath = [
    "/run/current-system/sw/bin"
    "/etc/profiles/per-user/${user}/bin"
  ];
  homePath = [
    "${home}/.local/bin"
    "${home}/bin"
    "${home}/.nix-profile/bin"
    "${home}/.npm-global/bin"
    "${home}/.bun/bin"
    "${home}/.cargo/bin"
    "${home}/go/bin"
    "${home}/.local/share/pnpm/bin"
  ];
  basePath = lib.concatStringsSep ":" (systemPath ++ homePath);

  agentT3 = pkgs.writeShellScriptBin "agent-t3" ''
    export T3CODE_HOME="$HOME/.local/state/agent-t3"
    exec ${pkgs.t3code}/bin/t3 "$@"
  '';
  tern = "${home}/.local/bin/tern";
  ovnfs = lib.getExe (pkgs.callPackage ../../../../pkgs/ovnfs/package.nix { });
  agentDesktop = pkgs.writeShellScript "agent-desktop" ''
    set -eu
    export XDG_SESSION_TYPE=x11 XDG_CURRENT_DESKTOP=Openbox
    export TERN_DAEMON_SOCKET="$RUNTIME_DIRECTORY/tern.sock"
    printf '%s\n' "DISPLAY=$DISPLAY" "XAUTHORITY=$XAUTHORITY" \
      "DBUS_SESSION_BUS_ADDRESS=$DBUS_SESSION_BUS_ADDRESS" \
      "XDG_SESSION_TYPE=$XDG_SESSION_TYPE" "XDG_CURRENT_DESKTOP=$XDG_CURRENT_DESKTOP" \
      "TERN_DAEMON_SOCKET=$TERN_DAEMON_SOCKET" > "$RUNTIME_DIRECTORY/environment"
    NOTIFY_SOCKET="$READY_SOCKET" ${pkgs.systemd}/bin/systemd-notify --ready
    unset READY_SOCKET
    exec ${pkgs.systemd}/bin/systemd-inhibit --what=idle:sleep \
      --who=agent-desktop --why="Remote agents" ${pkgs.openbox}/bin/openbox
  '';
  startDesktop = pkgs.writeShellScript "start-agent-desktop" ''
    set -eu
    # Don't let the private bus announce readiness before the display file exists.
    export READY_SOCKET="$NOTIFY_SOCKET"
    unset NOTIFY_SOCKET
    exec ${pkgs.xvfb-run}/bin/xvfb-run -a -s "-screen 0 1600x900x24 -nolisten tcp" \
      ${pkgs.dbus}/bin/dbus-run-session -- ${agentDesktop}
  '';
  agentEnvironment = {
    Slice = "agents.slice";
    Environment = [ "PATH=${home}/.local/share/mise/shims:${basePath}" ];
    UnsetEnvironment = "WAYLAND_DISPLAY WAYLAND_SOCKET SWAYSOCK GDK_BACKEND QT_QPA_PLATFORM";
    Restart = "on-failure";
    RestartSec = 10;
  };
  serveOnTailnet =
    name: command:
    toString (
      pkgs.writeShellScript name ''
        set -eu
        ip=$(${pkgs.tailscale}/bin/tailscale ip -4)
        test -n "$ip"
        exec ${command}
      ''
    );
  # Menu launches must run as a systemd service named app-gnome-steam@<x>, like
  # the autostart unit below: that name gives xdg-desktop-portal the app id
  # "steam", so the saved RemoteDesktop approval applies. A scope does not
  # work; Steam ends up back under gnome-shell's cgroup. -pipewire is the flag
  # the old hand-written steam.desktop passed.
  steamLauncher = pkgs.writeShellScript "steam-launcher" ''
    steam=/run/current-system/sw/bin/steam
    if systemctl --user --quiet is-active app-gnome-steam@autostart.service app-gnome-steam@desktop.service; then
      exec "$steam" "$@"
    fi
    exec systemd-run --user --quiet --collect --slice=app.slice \
      --unit=app-gnome-steam@desktop.service \
      -p Type=exec -p KillMode=process \
      "$steam" -pipewire "$@"
  '';
in
{
  xdg.desktopEntries.steam = {
    name = "Steam";
    comment = "Application for managing and playing games on Steam";
    exec = "${steamLauncher} %U";
    icon = "steam";
    terminal = false;
    categories = [
      "Network"
      "FileTransfer"
      "Game"
    ];
    mimeType = [
      "x-scheme-handler/steam"
      "x-scheme-handler/steamlink"
    ];
    settings.PrefersNonDefaultGPU = "true";
  };

  home.packages = [ agentT3 ];

  xdg.configFile."bloom/away.d/lighting".source = pkgs.writeShellScript "bloom-away-lighting" ''
    set -eu
    rgb() {
      ${pkgs.coreutils}/bin/timeout 5 ${pkgs.openrgb}/bin/openrgb --client 127.0.0.1:6742 "$@"
    }
    rgb --save-profile bloom-away-restore
    trap 'rgb --profile bloom-away-restore' EXIT
    rgb --color 000000
    read -r _ || :
  '';

  xdg.configFile."bloom/away.d/quiet-power".source = pkgs.writeShellScript "bloom-quiet-power" ''
    set -eu
    unit="agent-night-power@$XDG_SESSION_ID.service"
    power() {
      ${pkgs.coreutils}/bin/timeout 5 ${pkgs.systemd}/bin/systemctl --system --no-ask-password --quiet "$1" "$unit"
    }
    if power is-active; then
      exit 0
    else
      status=$?
      [[ $status == 3 ]] || exit "$status"
    fi
    trap 'power stop' EXIT
    power start
    read -r _ || :
  '';

  systemd.user.slices.agents.Slice.CPUQuota = "300%";

  systemd.user.services = {
    agent-desktop = {
      Unit = {
        Description = "Private X11 desktop for remote agents";
        Wants = [
          "agent-t3.service"
          "tern-remote.service"
        ];
      };
      Service = agentEnvironment // {
        Type = "notify";
        NotifyAccess = "all";
        RuntimeDirectory = "agent-desktop";
        RuntimeDirectoryMode = "0700";
        ExecStart = toString startDesktop;
      };
    };

    agent-t3 = {
      Unit = {
        Description = "T3 on the private agent desktop";
        BindsTo = [ "agent-desktop.service" ];
        PartOf = [ "agent-desktop.service" ];
        After = [ "agent-desktop.service" ];
      };
      Service = agentEnvironment // {
        Type = "exec";
        EnvironmentFile = "%t/agent-desktop/environment";
        ExecStart = serveOnTailnet "agent-t3-server" ''${agentT3}/bin/agent-t3 serve --host "$ip" --port 3773'';
        # The headless startup banner includes a pairing credential.
        StandardOutput = "null";
        SuccessExitStatus = 130;
      };
    };

    tern-remote = {
      Unit = {
        Description = "Tern remote on Tailscale";
        ConditionFileIsExecutable = tern;
        After = [ "agent-desktop.service" ];
        PartOf = [ "agent-desktop.service" ];
      };
      Service = agentEnvironment // {
        Type = "exec";
        EnvironmentFile = "-%t/agent-desktop/environment";
        ExecStart = serveOnTailnet "tern-remote" ''
          ${tern} remote serve --user --state-dir ${home}/.config/tern \
            --listen "$ip:8376" --relay none --no-stun --no-portmap
        '';
        RestartPreventExitStatus = 2;
      };
      Install.WantedBy = [ "bloom-session.target" ];
    };

    # Mounts ~/checkouts at login. Otherwise the daemon starts only with the
    # first ovnfs command, and until then every checkout looks deleted.
    ovnfs = {
      Unit = {
        Description = "ovnfs checkouts mount";
        # Replacing the daemon would unmount checkouts that agents are using.
        X-SwitchMethod = "keep-old";
      };
      Service = {
        # `start` succeeds when an ovnfs command already started the daemon.
        Type = "oneshot";
        RemainAfterExit = true;
        Environment = [ "PATH=/run/wrappers/bin:${basePath}" ];
        ExecStart = "${ovnfs} start";
        # A busy mount refuses the first stop; systemd's SIGTERM is the second,
        # which forces it.
        ExecStop = "-${ovnfs} stop";
        TimeoutStopSec = 10;
      };
      Install.WantedBy = [ "default.target" ];
    };

    # Silent Steam at login. The unit name follows the systemd app naming
    # convention (app-<launcher>-<app id>@<instance>.service), which is how
    # xdg-desktop-portal learns the app id "steam". Started from
    # ~/.config/autostart, Steam ran inside gnome-session-manager@gnome.service
    # with no app id, so the portal could not remember the RemoteDesktop
    # ("remote control") approval the Steam Controller asks for.
    "app-gnome-steam@autostart" = {
      Unit = {
        Description = "Steam (silent autostart)";
        ConditionFileIsExecutable = "/run/current-system/sw/bin/steam";
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        Type = "exec";
        ExecStart = "/run/current-system/sw/bin/steam -silent";
        # Steam re-execs itself; only the main process belongs to the unit.
        KillMode = "process";
        Slice = "app.slice";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # ~/SteamControllerGyroDSU — prebuilt ELF binary, runs through nix-ld
    # (needs libhidapi-hidraw.so.0; see programs.nix-ld.libraries).
    SteamControllerGyroDSU = {
      Unit = {
        Description = "Steam Controller Gyro DSU Server";
        ConditionFileIsExecutable = "${home}/SteamControllerGyroDSU/SteamControllerGyroDSU";
        After = [ "sockets.target" ];
        StartLimitIntervalSec = 0;
      };
      Service = {
        Type = "simple";
        ExecStart = "${home}/SteamControllerGyroDSU/SteamControllerGyroDSU --port 26761";
        Restart = "always";
        RestartSec = 1;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
