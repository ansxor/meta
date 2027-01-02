# Mudfish Cloud VPN (pkgs/mudfish) in a network namespace of its own. Full VPN
# mode replaces the default route, but only the namespace's: programs started
# with `mudfish-run` go through Mudfish, everything else never sees it.
#
#   mudfish-run CMD   run CMD in the namespace, starting Mudfish if needed
#   127.0.0.1:8282    the dashboard; opening it also starts Mudfish
{ lib, pkgs, ... }:

let
  mudfish = pkgs.callPackage ../../pkgs/mudfish/package.nix { };
  optDir = "/opt/mudfish/${mudfish.version}";

  netns = "/run/netns/mudfish";
  dashboard = "127.0.0.1:8282";
  # Outside 10.192.0.0/10, which Mudfish routes to its own nodes.
  hostAddress = "192.168.213.1";
  netnsAddress = "192.168.213.2";

  # Keep dqxclarity's translations and updates off the metered tunnel.
  # GitHub redirects archives to codeload and language packs to release-assets.
  directHosts = [
    "openrouter.ai"
    "api.github.com"
    "github.com"
    "codeload.github.com"
    "raw.githubusercontent.com"
    "release-assets.githubusercontent.com"
  ];

  # systemd-resolved's stub listens on the host's loopback only.
  resolvConf = pkgs.writeText "mudfish-resolv.conf" ''
    nameserver 1.1.1.1
    nameserver 8.8.8.8
  '';

  # Mudfish calls these by absolute path.
  sbin = pkgs.buildEnv {
    name = "mudfish-sbin";
    paths = [
      pkgs.iproute2
      pkgs.iptables
      pkgs.procps
    ];
    pathsToLink = [ "/bin" ];
  };

  # Joining a namespace takes CAP_SYS_ADMIN, which the security wrapper below
  # grants. It is gone again before the requested program starts.
  enterNetns =
    pkgs.runCommandCC "mudfish-enter"
      {
        buildInputs = [ pkgs.libcap ];
        source = ''
          #define _GNU_SOURCE
          #include <err.h>
          #include <fcntl.h>
          #include <sched.h>
          #include <sys/capability.h>
          #include <sys/mount.h>
          #include <unistd.h>

          int main(int argc, char **argv) {
            if (argc < 2)
              errx(2, "usage: mudfish-enter command [args...]");

            int ns = open("${netns}", O_RDONLY | O_CLOEXEC);
            if (ns < 0 || setns(ns, CLONE_NEWNET))
              err(1, "cannot join ${netns}");

            if (unshare(CLONE_NEWNS) ||
                mount(NULL, "/", NULL, MS_REC | MS_SLAVE, NULL) ||
                mount("${resolvConf}", "/etc/resolv.conf", NULL, MS_BIND, NULL))
              err(1, "cannot replace /etc/resolv.conf");

            if (cap_set_proc(cap_init()))
              err(1, "cannot drop capabilities");

            execvp(argv[1], argv + 1);
            err(127, "%s", argv[1]);
          }
        '';
        passAsFile = [ "source" ];
      }
      ''
        mkdir -p $out/bin
        $CC -O2 -Wall -Werror -x c "$sourcePath" -o $out/bin/mudfish-enter -lcap
      '';

  mudfishRun = pkgs.writeShellApplication {
    name = "mudfish-run";
    runtimeInputs = [
      pkgs.curl
      pkgs.iproute2
      pkgs.xdg-utils
    ];
    text = ''
      # Answers once Mudfish is up; the socket starts it on demand.
      curl -sS -o /dev/null http://${dashboard}/

      enter=/run/wrappers/bin/mudfish-enter
      if [[ $("$enter" ip route get 1.1.1.1) == *"dev uplink"* ]]; then
        echo "Mudfish is not connected in Full VPN mode; opening its dashboard." >&2
        xdg-open http://${dashboard}/ >/dev/null 2>&1 &
      fi
      exec "$enter" "$@"
    '';
  };

  desktopItem = pkgs.makeDesktopItem {
    name = "mudfish";
    desktopName = "Mudfish";
    exec = "xdg-open http://${dashboard}/";
    icon = "${mudfish}/share/mudrun_logo.png";
    categories = [ "Network" ];
  };
in
{
  environment.systemPackages = [
    mudfishRun
    desktopItem
  ];

  security.wrappers.mudfish-enter = {
    source = lib.getExe' enterNetns "mudfish-enter";
    owner = "root";
    group = "root";
    capabilities = "cap_sys_admin+ep";
  };

  boot.kernelModules = [ "tun" ];

  networking.nat = {
    enable = true;
    internalIPs = [ "${netnsAddress}/32" ];
  };

  systemd.services.mudfish-netns = {
    description = "Network namespace for Mudfish";
    after = [ "nat.service" ];
    wants = [ "nat.service" ];
    path = [ pkgs.iproute2 ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStopPost = [
        "-${lib.getExe' pkgs.iproute2 "ip"} link del mudfish0"
        "-${lib.getExe' pkgs.iproute2 "ip"} netns del mudfish"
      ];
    };
    script = ''
      ip netns add mudfish
      ip link add mudfish0 type veth peer name uplink netns mudfish
      ip addr add ${hostAddress}/30 dev mudfish0
      ip link set mudfish0 up
      ip -n mudfish addr add ${netnsAddress}/30 dev uplink
      ip -n mudfish link set lo up
      ip -n mudfish link set uplink up
      ip -n mudfish route add default via ${hostAddress}
    '';
  };

  systemd.services.mudfish = {
    description = "Mudfish Cloud VPN";
    bindsTo = [ "mudfish-netns.service" ];
    after = [ "mudfish-netns.service" ];
    path = [ mudfish.dhclient ];
    serviceConfig = {
      ExecStart = "${optDir}/bin/mudrun-headless -B";
      ExecStartPost = "${lib.getExe pkgs.curl} -s -o /dev/null --retry 30 --retry-delay 1 --retry-connrefused http://${dashboard}/";
      Restart = "on-failure";
      NetworkNamespacePath = netns;
      StateDirectory = "mudfish";
      StateDirectoryMode = "0700";
      BindPaths = [ "/var/lib/mudfish:${optDir}/var" ];
      BindReadOnlyPaths = [
        "${mudfish}:${optDir}"
        "${sbin}/bin:/usr/sbin"
        "${resolvConf}:/etc/resolv.conf"
      ];
    };
  };

  systemd.services.mudfish-direct = {
    description = "Routes around Mudfish";
    wantedBy = [ "mudfish.service" ];
    partOf = [ "mudfish.service" ];
    bindsTo = [ "mudfish-netns.service" ];
    after = [ "mudfish-netns.service" ];
    path = [
      pkgs.getent
      pkgs.iproute2
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      # Keep the host veth gateway (slime-dqx on 192.168.213.1:8084) off the VPN tunnel.
      ip -n mudfish route replace ${hostAddress}/32 dev uplink
      for host in ${lib.escapeShellArgs directHosts}; do
        addresses=$(getent ahostsv4 "$host")
        while read -r address _; do
          ip -n mudfish route replace "$address" via ${hostAddress}
        done <<< "$addresses"
      done
    '';
  };

  # The dashboard listens on the namespace's loopback; carry it to the host's.
  systemd.sockets.mudfish-dashboard = {
    description = "Mudfish dashboard";
    wantedBy = [ "sockets.target" ];
    listenStreams = [ dashboard ];
  };
  systemd.services.mudfish-dashboard = {
    description = "Mudfish dashboard proxy";
    bindsTo = [ "mudfish.service" ];
    after = [ "mudfish.service" ];
    serviceConfig = {
      ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd ${dashboard}";
      NetworkNamespacePath = netns;
      DynamicUser = true;
    };
  };
}
