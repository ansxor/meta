# answer's Nix config

Manages my desktop and Macbook. Maybe you'll find a fix to a thing you care about?

## What is here

```
flake.nix                     # inputs, crystalheart (NixOS) and macbook (nix-darwin)
checks.nix                    # `nix flake check`: formatting
wivrn-apk.nix                 # dev shell for building the WiVRn headset APK
hosts/crystalheart/
  default.nix                 # NixOS host composition
  hardware.nix                # CPU/GPU/Wi-Fi/audio/RGB/udev
  disks.nix                   # btrfs subvolumes + ESP
  home/                       # Home Manager profile for CrystalHeart
    packages/                 # apps: CLI, desktop, dev, gaming, media, Flatpaks
    programs/                 # fish, git, terminals, OMP, OpenClaw, user
                              # services, EasyEffects, ...
    dotfiles.nix              # Zellij/Fish/Nvim/Pi config links
hosts/macbook/
  default.nix                 # nix-darwin host composition
  home/                       # Home Manager profile for MacBook
    packages/                 # apps: CLI, dev, media
    programs/                 # fish, git, terminals, OMP, launchd user services
    dotfiles.nix              # Zellij/Fish/Nvim/Pi config links
modules/nixos/
  common.nix                  # users, locale, nix daemon, nix-ld
  boot.nix                    # GRUB, Zen kernel, zram, snapshots
  desktop.nix                 # GNOME, GDM, GSConnect
  services.nix                # NetworkManager, Tailscale, Mullvad, Flatpak
  gaming.nix                  # Steam, WiVRn, Logitech wheel driver
  game-handoff.nix            # game-handoff service
  virtualisation.nix          # Docker, libvirt/QEMU (VirtualBox omitted)
  vfio.nix                    # opt-in GPU passthrough
modules/darwin/
  common.nix                  # primary user, Touch ID sudo, nix daemon, shells
  homebrew.nix                # declarative Homebrew taps, brews, casks
  system.nix                  # macOS system defaults
pkgs/                         # local packages not in nixpkgs
dotfiles/                     # copied user configs (no production secrets)
scripts/                      # check, switch, build-wivrn-apk
```

## Everyday use

```sh
./scripts/check.sh            # check formatting and evaluate the host config
nix fmt                       # format with the pinned nixfmt
./scripts/switch.sh           # nixos-rebuild / darwin-rebuild switch
mise install                  # other tools in dotfiles/mise (OMP, Pi and Claude Code install themselves)
```

Both hosts sign Git commits and tags with the same 1Password SSH key. On macOS, install 1Password in `/Applications` and enable its SSH agent. Remove any legacy `user.signingkey` override from `~/.gitconfig` so Home Manager's key takes effect.

Build without activating:

```sh
# NixOS (CrystalHeart)
nix build .#nixosConfigurations.crystalheart.config.system.build.toplevel -o result-system

# macOS (MacBook)
nix build .#darwinConfigurations.macbook.system -o result-system
```

New files must be tracked by git (`git add -N <file>`): the flake is evaluated
from the git tree and ignores untracked files.

CrystalHeart installs `ovnfs` through Home Manager. Run `ovnfs new` from a
project directory to open a copy-on-write checkout. It uses NixOS's
`fusermount3` wrapper; update it in `pkgs/ovnfs/package.nix`, not with
`ovnfs update`.

CrystalHeart also installs OldUnreal's Unreal Tournament 2004 installer
(`install-ut2004`, or the matching application-menu entry) from
`pkgs/oldunreal-ut2004`. It downloads the game files and the latest patch
into `~/.local/share/OldUnreal/UT2004` when run, so the game itself is not
in the Nix store.

CrystalHeart installs OpenBattlenet (`openbattlenet`), an open-source
Battle.net launcher that runs games through umu-launcher and Proton, from
`pkgs/openbnet` (built from source; upstream has no releases). It ships
without the WPE web pane (nixpkgs' WebKitGTK has no WPE flavor), so the
shop opens in a browser instead of in-window, and without the Windows
game-login helper, so games show their own login screen. Update the pinned
rev in `pkgs/openbnet/package.nix` to move it.

LearnHarness applies a local catalog patch for GPT-6.2 Sol and Astra to the
upstream AppImage at build time. The ChatGPT picker still only shows models
reported by the connected account. The package also backports the Codex
prompt-caching fix for [Pi #12273](https://github.com/earendil-works/pi/issues/12273).
Drop each patch once the bundled Pi version includes its change. The launcher
also finds the mise-managed `claude` when it is missing from the desktop `PATH`.
Enable it under **Settings → Providers → External CLI → Claude Code**.

CrystalHeart uses GNOME by default in GDM. The KDE Plasma session is disabled;
standalone KDE applications and GSConnect remain available.

Choose **Agent Night** in GDM for a quiet local terminal. Super+Enter opens
another terminal, Super+L locks, and Super+Shift+E logs out. After two minutes
it locks, then powers down the monitors. OpenRGB saves the current lighting
as `agent-night-restore`, sets devices to black and reloads the profile on
logout. Cooling stays automatic; the agent service gets up to three CPUs.
Only the Agent Night login switches the CPU to powersave with a power-saving
energy preference and disables boost. Logging out restores performance and
boost, even if the T3 server keeps running. Starting T3 from GNOME leaves
the gaming power settings alone.

Agent Night starts T3 Code and Tern on the same private 1600×900 X11 desktop
with a shared three-CPU budget. From GNOME, run `systemctl --user start
agent-desktop`. Both listen on the machine's Tailscale IPv4 address. Connect
your phone to the same tailnet, then:

- **T3 Code** (TCP 3773): run `agent-t3 pair` and scan the QR code.
- **Tern** (UDP 8376, relay disabled): use **Connect from mobile…** in Tern
  to pair. The service uses `~/.local/bin/tern` and your existing host keys.
  Without that executable, only T3 starts.

These run as `answer`, not in a sandbox. Pair only trusted devices. Locking
or logging out leaves both running. `systemctl --user stop agent-desktop`
ends both servers and their sessions. The agent desktop blocks idle sleep
and normal suspend requests while running, including after logout. Stop it
before suspending. Agent Night itself also prevents idle sleep until logout.

For HDR with Steam Input in GNOME or Plasma Wayland, enable HDR on the display
that will host the game. Run Proton through nested Gamescope on XWayland: leave
`PROTON_ENABLE_WAYLAND` unset. The system enables Gamescope's Vulkan WSI layer.
In the game's Steam launch options:

```text
gamescope -f --hdr-enabled -e --virtual-connector-strategy SingleApplication -- %command%
```

`SingleApplication` goes after `-e` so Gamescope selects the game window instead
of waiting for Steam. Gamescope sets `DXVK_HDR=1` for the game when it detects HDR;
enable HDR in the game's settings as well.

Stock Gamescope 3.16.31 rejects Mutter's HDR10 support because Mutter doesn't
advertise optional scRGB and mastering-metadata features. CrystalHeart backports
[Gamescope #2358](https://github.com/ValveSoftware/gamescope/pull/2358) to negotiate
HDR10 separately, and composites scRGB to HDR10 when Mutter can't accept scRGB
directly. Remove both patches once the pinned Gamescope release handles both paths.

## Shared agent skills

On switch, Home Manager installs skills from `dotfiles/agents/skills/` for OMP,
Claude Code, Pi, OpenCode, Codex, and Antigravity, unless a skill's `meta.nix`
restricts its harnesses. Antigravity's App, IDE, and CLI share
`~/.gemini/config/skills/`. On CrystalHeart, launch the desktop app with
`antigravity` and view active skills under **Settings → Projects → Customizations**.

The shared `herdr-delegation` skill reads the installed `hc --skill` manual
and launches subagents in separate tabs from the main agent in Herdr Desktop.

## Antigravity MCP on MacBook

Home Manager manages `~/.gemini/config/mcp_config.json` for Antigravity and
launches Cua Driver from `~/.local/bin/cua-driver`. Install Cua Driver there
before use. Before the first switch, move any existing unmanaged MCP config
aside; migrate any other server entries into `hosts/macbook/home/dotfiles.nix`.

T3 Code runs Antigravity ACP with an isolated profile. On switch, Home Manager
links the shared MCP config into existing T3 Antigravity profiles with missing
or empty configs, leaving custom configs alone. After adding a T3 profile,
run another switch, then start a fresh Antigravity ACP session.

## Docs

- [Configuration harness](docs/config-harness.md)
- [FL Studio under Wine](docs/fl-studio.md)
- [Storage and backups](docs/storage.md)
