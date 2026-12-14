# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

**Cala-M-OS** is a multi-host NixOS flake configuration managing workstations, servers, VMs, and a custom installer ISO. The flake defines 15 host outputs: `lanstation`, `devbox`, `ephemeral`, `homelab`, `simple`, `battlestation`, `broadcast`, `openreturn`, `livedata`, `ai`, `tci-cloud`, `tci-private`, `cala-web`, `broadcast-proxy`, and `iso`. Several other host directories are microVM **guests** (`media`, `torrent`, `lanstation-vm`, `htpc`, `vault`, plus `quorumcall`) that a parent host builds via its `vms.nix` — they are not top-level outputs. Note: `lab` and `studio` are **subnet names** in `settings.nix`, not hosts.

## Common Commands

```bash
# Rebuild and switch current host
sudo nixos-rebuild switch --flake .#<hostname>

# Rebuild with verbose output / show trace on error
sudo nixos-rebuild switch --flake .#<hostname> --show-trace

# Format Nix files
alejandra .

# Check flake for errors
nix flake check

# Enter dev shell (provides alejandra, nixd, nil, claude-code)
nix develop

# Build the custom installer ISO
nix build .#nixosConfigurations.iso.config.system.build.isoImage

# Build the RAM-only installer that `sudo cala-reinstall` kexecs a running host into
# (every physical host has cala-reinstall; -vm = without linux-firmware, for VMs/cloud;
# the same two exist under packages.aarch64-linux, for a future ARM host)
nix build .#installer-kexec
nix build .#installer-kexec-vm

# The live installer's tools (cala-installer TUI + token-aware install-cala-m-os), the
# package the TUI's "Update the installer" pulls from the flake onto an old stick
nix build .#installer-tools

# Install on new hardware (run from ISO)
INITIAL_INSTALL_MODE=1 sudo nixos-install --flake .#<hostname>
```

## Architecture

### Configuration Hierarchy

Configurations flow top-down through layers of abstraction:

```
flake.nix  (mkSystem → 14 host outputs; iso + installer-kexec{,-vm}{,-aarch64} built directly)
  └── hosts/<hostname>/configuration.nix  (host-specific params: users_list, machine_uuid, machine_type)
        └── hosts/_core/default.nix  (parameterized common config — imports core + machine + users)
              ├── hosts/_core/configuration.nix  (boot, networking, GC, greetd, firewall, timezone)
              ├── hosts/_core/home.nix  (home-manager entry point)
              ├── machines/workstations/<UUID>/configuration.nix  (hardware-specific)
              └── users/<username>/default.nix  (user profile → imports modules)
```

### Module System

Modules live in `modules/<name>/` and ship **both** files (one may be a near-empty stub):
- `configuration.nix` — NixOS system-level config
- `home.nix` — Home-manager user config

Users opt into modules by bare name in the `modules` list in `users/<username>/default.nix`. The `debugger` user (used by devbox) is the most comprehensive with ~63 modules. Not every module is enrolled by a user — some are kept as an intentional "available/shelf" set. A host can add modules to one of its profiles with `extra_user_modules = {<profile> = ["<name>"];}` in its `configuration.nix`: that is how `broadcast` gets `nix-github-token` and `mailroom-tunnel`, and how `broadcast-proxy` gets `mailroom-proxy` and `mailroom-tunnel` on top of the shared `webmaster` profile.

### Key Files

| File | Purpose |
|------|---------|
| `flake.nix` | Entry point; defines inputs, overlays, and all host outputs |
| `settings.nix` | Global constants (user, timezone, network IPs, NFS paths) injected via `specialArgs` as `cala-m-os` |
| `hosts/_core/default.nix` | Parameterized core config; imports machine + user layers |
| `hosts/_core/non-vm.nix` | Workstation-only settings (unfree, auto-optimize, activation scripts) |
| `machines/workstations/<UUID>/` | Per-machine hardware config, disko layout, and home config |
| `machines/vms/_core/` | Base VM config (microvm.nix/QEMU, parameterized by cores/memory) |

### Hosts

Flake outputs (built with `nixos-rebuild ... --flake .#<host>`):

| Host | Machine | Primary User | Notes |
|------|---------|-------------|-------|
| `devbox` | FW16-AMD-AI | `debugger` | Framework 16 daily laptop; builds/tests modules; printing |
| `simple` | FW13-12XXP | `basic` | Minimal privacy laptop for family |
| `ai` | ZIMA | `developer` | Headless TTY dev box (impermanent); runs background Claude sessions |
| `ephemeral` | ZIMA | `void` | Throwaway impermanent test box (niri) |
| `battlestation` | B850-MAX | `gamer` | Gaming desktop + stream source |
| `lanstation` | B760-PLUS | `gamer` | RTX 5090 host; VFIO — splits into a GPU-passthrough gaming VM (WIP) |
| `broadcast` | TRX50-SAGE | `streamer` | Headless, always-on **GPU mailroom host**: `services.mailroom` (`modules/mailroom`, the PRIVATE `mailroom` input) runs its own OBS on the RTX PRO 4000 — composited in an X server inside its unit, NVENC — and sends the show to Twitch and YouTube; there is no desktop OBS. It sits at the STARTING configuration of mailroom's `docs/GPU.md` (1080p30 H.264, Twitch on its own `single` encode, the vertical canvas with YouTube's vertical key armed per broadcast); every later step (1440p60, HEVC, Enhanced Broadcasting, Dual Format, `arm = "always"`, the uplink figure, ISO sizing) is marked NEXT in the host file with the `mailroom-gpu-check` level that unlocks it on the box, and the header carries the bring-up order and a first-boot checklist. Managed from the LAN: dashboard `:8740` behind a token, the obs-websocket gateway `:4455`, ingest on SRT `8890/udp` and RTMP `1935/tcp` (all four opened), `sudo mailroom-ctl connect\|status\|live\|stop\|scene` over SSH. From outside the LAN the dashboard alone is also at `https://mailroom.thecompany.inc/` (`calamoose.mailroom.proxy.enable = true`): people sign in on `broadcast-proxy` with an account of their own, and its requests arrive over the WireGuard tunnel `wg-mailroom` (`modules/mailroom-tunnel`, role "broadcast", 10.3.10.2; broadcast dials out, the router forwards nothing). An account there is a full operator of the stream; one that is an admin there adds the gateway page's view of everybody and, on this dashboard, managing plugins and the OBS desktop (its scripts run programs as `mailroom-obs` and reach every service on this box's loopback, so a plain account gets 403 for it; `services.mailroom.api.proxyDesktop = false` takes it from admins too; with the dashboard token on the LAN nothing changes). Through the tunnel only tcp 8740 from 10.3.10.1 is reachable, whatever else the host has open, and mailroomd takes the proxy token from that address alone; the ingests and obs-websocket are not behind the proxy. Ingests `live` (main: the phone) and `battlestation` (the game feed, a source to build a scene from); their passwords, the dashboard token and the proxy token are generated ON the box (`mailroom-secrets.service` → `/var/lib/mailroom-secrets`; `sudo mailroom-ctl proxy-token` prints the proxy token for the one-time copy to the proxy). After a reboot nothing is on the air (`output.resumeAfterReboot = false`). multichat (:8081), chat-cards (:8787) and cobblemon-overlay (:8082, battlestation only) run beside it and are wired in as OBS overlays; multichat also gets mailroom's go-live webhook over loopback. Those three are static services of this configuration today. mailroom's plugins are on (`calamoose.mailroom.plugins.enable = true`): servers that are installed, configured, started and updated on the dashboard from the `mailroomPlugins` list of `github:CalamooseLabs/antlers`, built ON the box at install time (so off air; by the user `mailroom-plugins`, which has no GitHub token), with `modules/mailroom/plugin-defaults.nix` seeding an install of one of the three with The Company's values. By itself that installs and moves nothing. `calamoose.mailroom.plugins.replaceStatic` (`[]` today) is the switch that moves a service to its plugin, one id at a time and off air, cobblemon-overlay first and multichat last: its static unit is forced off, `mailroom-plugins-adopt@<id>.service` (one unit per moved service; every start of the plugin runs it first and goes on only when that run ended well, and a plugin held this way retries by itself with its card at "Starting…", then "Crashing") copies its data directory to `/var/lib/private/mailroom-plugins/<id>` and never touches the original, and its overlay entries stay in `modules/mailroom`, so nothing changes in OBS. A move that is taken back and made again is decided by that unit: it copies anew when the plugin never wrote to the first copy and fails, with the two ways out in its log, when both sides changed; while the old directory exists, a plugin directory without the marker is filled from it again. A moved service's settings and secrets are then state on the box (`/var/lib/mailroom/plugins/<id>`, typed on the dashboard): the plugin reads neither this repository nor Proton Pass (the five Proton Pass declarations stay, and are still fetched, until a later change takes them out of the streamer profile); the header has the steps, the checks, the way back and what it costs. No display manager or desktop session (greetd forced off, `multi-user.target`, login prompt on tty1); RTX Pro 4000 + AMD GPU (console), the host adds `nvidiaPersistenced` and drops `videoAcceleration`, `nvidiaSettings` and 32-bit GL; MediaMTX alone comes from `nixpkgs-beta` (the module needs ≥ 1.20). `enableSecrets="online"` (Proton Pass: admin_password, the multichat and chat-cards secrets, the three stream keys mailroomd loads, and `nix-github-token` for the private input) with the sealed secrets cache. Rebuild as root (`sudo nixos-rebuild`; only root's nix holds the token) — with `boot` + a reboot, never `switch`, when the NVIDIA driver or the kernel changes; the first deploy comes from devbox (header) |
| `homelab` | MS-02 | `server` | Homelab VM host (media + torrent + security); owns agenix secrets + cala-certs |
| `livedata` | MS-01 | `server` | Client app/VM host (openreturn + quorumcall); `enableSecrets=false` |
| `openreturn` | Small VM | `server` | OpenReturn app; standalone output *and* a `livedata` guest |
| `tci-cloud` | HETZNER-CLOUD | `server` | The Cobblemon Initiative **public multiplayer** fleet on a Hetzner Cloud CCX33 (8 vCPU / 32 GB) at 5.78.214.170: no whitelist, `TheCalamoose` the only op; hub + warden + up to 10 worlds running at once (`maxActive`; 30 on disk, ports 25600-25629), solo or co-op groups of up to four on terms the group chooses in the lobby (soul link or revive, PvP, trading & battling). It runs itself: a death returns players to the lobby, a player idle for 30 minutes in a world is disconnected (`player-idle-timeout`, worlds only, never the lobby), players end their own worlds (`/tci-hub abandon`, `coop leave`, `coop disband`), and `clientGate = "pack"` admits any 1.0.19+ pack. A world is protected for 30 days after its last use (`reclaim = { keepFree = 2; minIdleHours = 720; }`, no `idleDays`): the warden only makes room while fewer than 2 of the 30 slots are free — first worlds whose run has ended or that never started, then ones nobody has used for 30 days — so about thirty owners (a solo player or a whole group) can hold a live run at a time, and the next newcomer is told the building is full, even with nothing running (levers: `reclaim.minIdleHours`, or more disk with a higher `maxProvisioned`). Ten busy worlds do NOT fit in 32 GB: instance heaps are unpinned (`calamoose.tciServer.pinHeap = false`, declared in `modules/tci-server`; the default `true` keeps tci-private pinned), zram is 50 % and the warden's memory gate (`warden.minFreeMemoryMB`, which also holds that much room for each world that is still booting or came up in the last five minutes) queues players while memory is short; that lowers the risk of an OOM kill without ruling one out, and the hub's `OOMScoreAdjust = -500` makes the kernel take a world before the lobby. The box builds its own game bundle from the `cobblemon-initiative` flake input (`services.tci-server.bundleBuild`, `sudo tci-bundle status`). `enableSecrets = "online"` (Proton Pass: `admin_password` + `nix-github-token`, the session re-minted from the installer-seeded PAT at `/var/lib/proton-pass-cli/pat`; the warden token is generated on the box at activation), so the box fetches the private `cobblemon-initiative` input itself: first install with nixos-anywhere from devbox as root (`--extra-files` seeds the PAT), then on-box `nixos-rebuild` or from devbox; a from-scratch rebuild is `sudo cala-reinstall`, which pulls the default branch, so merge first (steps, firewall range + sizing in its header) |
| `tci-private` | TCI-LOCAL | `server` | The Cobblemon Initiative soul-link fleet on a LAN box; static lab IP |
| `cala-web` | HETZNER-CPX | `webmaster` | Minimal public web server on a Hetzner Cloud CPX02 (x86_64, 1 vCPU / 1 GB RAM / 20 GB disk). Caddy auto-HTTPS serves each module under `hosts/cala-web/sites/<site>/`. `enableSecrets=false`. Installed with the cala-m-os installer (ISO via Hetzner support, or `cala-reinstall`) while temporarily rescaled up ("CPU and RAM only"): the installer runs from RAM and evaluates the flake on the box, which 1 GB can't hold. After that it is built on devbox and pushed with `--target-host` (never `--build-host`). Steps are in its header |
| `broadcast-proxy` | HETZNER-CPX | `webmaster` | The public sign-in gateway in front of `broadcast`'s mailroom dashboard, on a Hetzner Cloud CPX02 of its own (x86_64, 1 vCPU / 1 GB RAM / 20 GB disk). Caddy ends https for `broadcastProxy.domain` (`mailroom.thecompany.inc`; HTTP/1.1 and HTTP/2, no HTTP/3) and answers under no other name: three `services.caddy.virtualHosts` in `modules/mailroom-proxy` close a request with another `Host` on 443 and one for another name on 80 without an answer, and redirect port 80 for the one name without Caddy's `Server` header. `services.mailroom-proxy` (`nixosModules.proxy` of the PRIVATE `mailroom` input, wired by `modules/mailroom-proxy`) signs people in with accounts of their own (a password, and an authenticator code where the account has one) and forwards what they do to `http://10.3.10.2:8740` through the WireGuard tunnel `wg-mailroom` (`modules/mailroom-tunnel`, role "proxy": 10.3.10.1/30, listens on udp 51820, broadcast dials). Both modules come through the host's `extra_user_modules`; the name, the port, the tunnel addresses, both public keys and the endpoint are `settings.nix` (`broadcastProxy`, `ip.tunnel`). The firewall opens tcp 22, 80, 443 and udp 51820, and lets one address (an IPv4 address, an IPv6 /64) hold at most 64 connections to 80 and 443 together: the SYN of a 65th is reset by a `connlimit` rule that `modules/mailroom-proxy` inserts first into `nixos-fw` (without it 5000 connections from one sender took Caddy from 52 MB to 616 MB, and the box has 1 GB; it does not stop a flood from many addresses, and a build-time check, `mailroom-proxy-connection-cap`, fails when the built firewall script lacks the rule or iptables does not take its words). The gateway's unit may send to loopback and 10.3.10.2 only, the tunnel's fence admits only the user `mailroom-proxy`, to tcp 8740, and Caddy's admin API (by default on loopback, without authentication) is off, so a switch that changes the Caddyfile restarts Caddy (both are the mailroom module's settings, `admin off` and `services.caddy.enableReload = false`, not repeated in this repository; the build-time check in `modules/mailroom-proxy` fails when the generated Caddyfile leaves the API on). The mailroom module also fails the evaluation itself, with an assertion each, when a host forces `services.caddy.enableReload` on or writes an `admin` line of its own, other than `admin off`, into `services.caddy.globalConfig`; the build-time check stays, as the exact one of the two (it reads the built Caddyfile the way Caddy will, where the assertion reads the option's text line by line). An account is a FULL OPERATOR of the stream (mailroomd has no roles for it). An admin account adds the gateway page's view of everybody and, on the dashboard, managing plugins and the OBS desktop: a script in OBS runs programs on `broadcast` as `mailroom-obs`, which reach every service on its loopback, so a plain account gets 403 for the desktop, and `services.mailroom.api.proxyDesktop = false` on `broadcast` takes it from admins too. Root on this box is as much as an admin. `enableSecrets=false`, no Proton PAT and no GitHub token: the accounts, sessions and logs (`/var/lib/mailroom-proxy`), the upstream token (copied once from broadcast: `ssh hub@10.2.10.2 sudo mailroom-ctl proxy-token \| ssh hub@<ipv4> sudo mailroom-proxy upstream-token`), the certificate and the tunnel key are state on the box, in no vault and not backed up, and a reinstall starts the bring-up again. With no token the flake is never evaluated ON the box: devbox builds it as root and pushes it (`sudo --preserve-env=SSH_AUTH_SOCK nixos-rebuild switch --flake .#broadcast-proxy --target-host hub@<ipv4> --sudo`, never `--build-host`); the first install is nixos-anywhere with `--build-on local` from Hetzner Rescue while rescaled up, not the installer ISO and not `cala-reinstall`. Accounts and everything day to day are `sudo mailroom-proxy …` over SSH (`status`, `user add <name> [--admin] [--totp]`, `sessions`, `revoke`, `locks`, `unlock`, `log`). The header is the runbook: the install, the bring-up in order (tunnel keys into `settings.nix` and both hosts deployed again, the upstream token, the first account), day to day, rotating, reinstalling, and what to do when the box itself may be taken over (first: `sudo systemctl stop wireguard-wg-mailroom` on `broadcast`, which also works on air) |
| `iso` | — | — | Custom installer with disko + agenix |

**microVM guests** (built by a parent host's `vms.nix`, not top-level outputs): `media` (Medium) + `torrent` (X-Small) + `security` (X-Small, UniFi Protect camera wall) on `homelab`; `openreturn` + `quorumcall` (Small) on `livedata`; `lanstation-vm` (Large, the gaming guest) on `lanstation` (WIP). `htpc` and `vault` (local Steam cache) are defined but not yet wired to a parent.

### Hetzner Cloud hosts + reinstall-in-place

- `machines/modules/hetzner-cloud` is shared by the `HETZNER-CLOUD` machine (`tci-cloud`) and the `HETZNER-CPX` machine (`cala-web` and `broadcast-proxy`: two servers, one machine directory): systemd-networkd for Hetzner's **routed (Layer 3)** network — IPv4 over Hetzner's DHCP (a /32 behind the off-subnet gateway 172.31.1.1, which networkd handles) until the host sets `calamoose.hetznerCloud.ipv4Address` (then DHCP is off and the /32 + on-link default route are static); IPv6 only via `ipv6Address` (Hetzner configures IPv6 statically and no router advertisements are documented or observed; gateway `fe80::1`); Hetzner's resolvers on both paths; `qemu-guest` profile + guest agent (Console password reset); visible boot menu, no Plymouth (web-console only). Hosts set the addresses inside their `lib.optional (!initialInstallMode)` block because the module (and its options) is not part of the minimal install pass. First installs run on DHCP (addresses unknown); fill them in afterwards, and publish AAAA records only once `curl -6` works (`broadcast-proxy`: also only when somebody needs one, because its firewall's cap on connections counts an IPv6 /64 as one address, so a network larger than that has 64 connections for every /64 in it).
- `tci-cloud` and `broadcast-proxy` are first installed with **nixos-anywhere from Hetzner's Rescue system**; `cala-web` with the **cala-m-os installer ISO** (steps in each host's header). `broadcast-proxy` is **built on devbox, always**: it takes the private `mailroom` input and holds no GitHub token (it faces the Internet and is not to get one), so root's nix on devbox evaluates and builds it for the install (`--build-on local`) and for every update (`--target-host`), and nothing that evaluates the flake on the box is a route for it: not an on-box `nixos-rebuild`, not the installer ISO's TUI, not `cala-reinstall`. `install-cala-m-os` can't auto-wipe the Hetzner hosts (`wipeAllDisks` needs a by-id pin and the root disk's by-id name varies between Hetzner servers), so the installer TUI runs disko interactively for such hosts (it asks for a typed `yes`) and then installs with `INSTALL_SKIP_DISKO=1`. CPX/CCX/CAX servers boot UEFI (what the disko layouts assume); the CX line is legacy BIOS. Every install path runs an installer from RAM, which a 1 GB CPX02 (`cala-web`, `broadcast-proxy`) can't hold: rescale it up ("CPU and RAM only", disk unchanged) until the full configuration has booted, then back down.
- **`cala-reinstall` is on every physical host** (`hosts/_core/non-vm.nix`; microVM guests are rebuilt by their parent instead): `sudo cala-reinstall` kexecs the running host into the RAM-only installer. (`broadcast-proxy` has the command like every Workstation, but the installer it boots would evaluate the flake on the box without a token: its reinstall is the nixos-anywhere install again.) Flake outputs `installer-kexec` (with linux-firmware, bare metal) and `installer-kexec-vm` (without, ~half the size — fits a 4 GB cloud VM; `cala-reinstall` refuses on less than ~2 GB) exist for x86_64 and aarch64 (`packages.<system>`); `cala-reinstall` picks `vm` under `systemd-detect-virt` (`--variant`). The installer image builds antlers' scripts by calling `pkgs.callPackages` on antlers' `flakes/scripts/package.nix` (and `callPackage` on `flakes/proton-secrets/package.nix`) against its own package set — not antlers' x86_64-only `packages.<system>`, and not its overlay, whose attribute names depend on `final` and recurse inside nixpkgs — which is what lets the aarch64 image exist. It exports `CALA_INSTALLER_HOSTS/_MACHINES/_VM_MACHINES` (computed from the flake) for the TUI's pickers, which also refresh from the flake once online. `iso/tools.nix` holds those tools as plain derivations and the flake exposes them as `packages.<system>.installer-tools`: the TUI's **"Update the installer"** entry builds that from the flake it installs from and re-executes itself from the result (PATH-first), so an old ISO/stick runs today's installer without reflashing; the image exports `CALA_INSTALLER_MEDIA_DIR` so the pulled `cala-nix-token` still finds this image's PAT.

### Secrets / Security

- **agenix** manages secrets encrypted to age-plugin-yubikey (PIV P-256, slot 1) recipients; the stubs in `modules/agenix/identities/` hold no secret. Decryption cannot happen at activation time (pcscd is not up yet), so `modules/agenix` ships `agenix-rerun.service`; anything that needs a secret at boot orders after it (`services/vm-manager`, `services/certs`, `modules/vpn`). Its `ageBin` wrapper passes only the identities of the connected YubiKeys, because Go age aborts on the first identity that is a recipient of the secret but whose YubiKey is absent (with `server.key` first, every secret with a server stanza failed on the other keys). The `install-cala-m-os` shim (`iso/tools.nix`) exposes the live pcscd to the install chroot through `/dev/shm` + `PCSCLITE_CSOCK_NAME`
- **Online (Proton Pass) backend** — `calamoose.enableSecrets = "online"` on `broadcast`, `ai`, `tci-cloud`: the facade `modules/secrets/configuration.nix` turns the same `calamoose.secrets.<name>` declarations into antlers' `services.proton-secrets`, which fetches them with `pass-cli` into a ramfs at `/run/proton-secrets/<name>`. The secrets are gone at every boot and the boot-time activation has no network, so `proton-secrets-fetch.service` fetches them after `network-online.target` and retries a temporary failure with back-off for as long as it takes; it ends **failed** only on exit 78, when a human must act (PAT rejected, no session and no PAT, a required field missing or blank, a vault the PAT cannot see). `nixos-rebuild switch` runs the same fetch from activation (`failClosed`, default true; `broadcast` sets false). Each secret is fetched on its own and keeps its linked (or cached) value when it fails, so `/run/proton-secrets` existing does not mean every secret is there. `calamoose.secrets.<name>.restartUnits` (units restarted when that secret's content changed; `multichat.service`, `chat-cards.service`, and `mailroomd.service` for broadcast's stream keys) and `.optional` are online-only. **Never order a consumer onto the fetch unit** (`After=`/`Wants=`/`Requires=`): it must start from the restored copy without waiting for a slow fetch, or retry by itself until the file exists, and `Wants=` would defeat the unit's back-off; the facade's header has the reasoning. `broadcast` also sets `services.proton-secrets.cache.enable`: `proton-secrets-restore.service` links sealed last-known-good copies (`/var/lib/proton-secrets-cache`, `systemd-creds` with the host key on the same disk: protects a copied cache directory, not a stolen disk) before any service starts, so the box comes up without Proton. The host's PAT (`/var/lib/proton-pass-cli/pat`, `services.proton-secrets.patFile`, set inside each host's `lib.optional (!initialInstallMode)` block) is what the fetch logs in from; it expires after a year at most. On the box: `sudo proton-secrets doctor | repair | refresh`, `/run/proton-secrets.status`; runbook in `wiki/Secrets-and-Security.md`. `hashedPasswordFile` from an online secret relies on `users.mutableUsers = true` (the facade warns otherwise) and only seeds an account that is created while the file is readable; nothing applies it at boot
- **Made on the box, in no vault** (`broadcast` and `broadcast-proxy`): neither backend holds these, nothing backs them up, and a reinstall makes or needs them again. On `broadcast`: `/var/lib/mailroom-secrets` (the ingest passwords, the dashboard token, the proxy token; `mailroom-secrets.service`), the tunnel's private key `/var/lib/wireguard/mailroom.key`, and, for a service that has been moved to a mailroom plugin, its settings and secrets (`/var/lib/mailroom/plugins/<id>`, the secrets as plain 0600 files typed on the dashboard: not fetched from Proton Pass and not in the sealed cache) and its data (`/var/lib/private/mailroom-plugins/<id>`). On `broadcast-proxy` (`enableSecrets = false`, no PAT, no GitHub token, no agenix identity): `/var/lib/mailroom-proxy` (the accounts with their password hashes and authenticator secrets, sessions, locks, logs, the key that signs the "known browser" cookies and `upstream-token`, the copy of broadcast's proxy token), `/var/lib/caddy` (the certificate) and its own tunnel key. Only the two WireGuard PUBLIC keys are committed (`settings.nix`, `broadcastProxy.publicKeys`). `wiki/Secrets-and-Security.md` has the table and the rotations
- **GPG** and **Yubikey** modules handle hardware key integration
- The ISO boots with Yubikey SSH auth; installs using `INITIAL_INSTALL_MODE=1` for a minimal first pass, then does a full rebuild
- `homelab` and its guests rebuild from scratch via `wiki/Disaster-Recovery.md`: guest state comes back through `calamoose.install.firstBootCommands` restores (plex/radarr/sonarr/prowlarr/qbittorrent) from the NAS backup shares

### specialArgs Pattern

Global config (`settings.nix`) is available throughout the tree as `cala-m-os`:

```nix
# Access in any module
{ cala-m-os, ... }:
cala-m-os.globals.defaultUser  # "hub"
cala-m-os.globals.TZ           # "America/Denver"
cala-m-os.ip.lab.gateway       # "10.10.10.1"
```

### Beta Channel (staged upgrades)

Two nixos-unstable pins: `nixpkgs` (the system) and `nixpkgs-beta` (rides ahead).
`nix flake update nixpkgs-beta` bumps ONLY beta; the system pin stays put. Per-host opt-in:

- `calamoose.beta.packages = ["obs-studio"];` — swap single **top-level** attrs host-wide (an overlay, so it reaches home-manager too via `useGlobalPkgs`). Nested attrs need an explicit overlay.
- `calamoose.modules."<name>".beta = true;` — flip a **beta-aware** cala module wholesale (set from a host or a user profile; host-global either way). The option set is generated from the `modules/` directory listing, so a typo'd name fails eval. A module opts in by taking `betaPkgsFor` in its args, selecting `pkgs = betaPkgsFor "<name>";` in both `configuration.nix` and `home.nix`, and declaring `calamoose.modules."<name>".betaAware = true;` (reference: `modules/obs-studio`). Flipping a module that isn't beta-aware (or isn't enrolled) emits an eval warning. Kernel bits (`config.boot.*`) always stay on the main pin.

Graduate by bumping the main `nixpkgs` and clearing the beta lists. Options + assertions live in `hosts/_core/options.nix`.

### Adding a New Module

1. Scaffold from the template: `nix flake init -t .#module` (or create `modules/<name>/` by hand)
2. Provide **both** `modules/<name>/configuration.nix` and `modules/<name>/home.nix` (stub the unused one)
3. `git add` the new files before evaluating, then opt in by adding the bare `<name>` to the `modules` list of the relevant user profile(s) in `users/<username>/default.nix`

### Adding a New Host

1. Scaffold from the template: `nix flake init -t .#host` (or create `hosts/<hostname>/configuration.nix` by hand), specifying `users_list`, `machine_uuid`, `machine_type`. Import `../_core/default.nix` (the wrapper that adds the `initialInstallMode` installer branch), **not** `../_core/configuration.nix` directly.
2. Add to `flake.nix` under `nixosConfigurations` using `mkSystem`
3. Add machine hardware config under `machines/workstations/<UUID>/` if it's new hardware (resolved via `machines/resolve.nix`). Its `hardware-configuration.nix` owns `nixpkgs.hostPlatform`, and that wins over mkSystem's x86 `system` fallback. A machine that sets `aarch64-linux` there builds an ARM host.
4. For a microVM **guest** instead of a top-level host, declare it in a parent host's `vms.nix` rather than adding a `mkSystem` output
