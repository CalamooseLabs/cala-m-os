# Hosts

A **host** answers one question: *who and what is this machine?* It picks its users and its hardware identity, then inherits everything else from `hosts/_core`. Hosts are **hardware-agnostic** — the only exception is a VM host that must pass a device through to its guests.

See [[Configuration Hierarchy|Configuration-Hierarchy]] for how a host file expands into a full system.

---

## Flake-wired hosts

These are the machines declared in `flake.nix` under `nixosConfigurations` (buildable with `nixos-rebuild ... --flake .#<name>`):

| Host | `machine_uuid` | Type | User profile | Secrets | Notes |
|------|----------------|------|--------------|---------|-------|
| `lanstation` | `B760-PLUS` | Workstation | `gamer` | on | VFIO/VM host; receives `self`; static NICs (NetworkManager forced off) |
| `devbox` | `FW16-AMD-AI` | Workstation | `debugger` | on | Framework 16 + NVIDIA 5070; printing; docs forced on |
| `ephemeral` | `ZIMA` | Workstation | `void` | on | Zima Board 2 SBC |
| `camera-monitor` | `SURFACE-GO-3` | Workstation | `kiosk` | **off** | Camera monitor tablet: boots into a checklist of the UniFi cameras, then shows and plays the ticked ones; a client of the `security` guest's camera wall. Module `camera-monitor`, added through `extra_user_modules` |
| `homelab` | `MS-02` | Workstation | `server` | on | MicroVM host (media + torrent + security + monitor guests); ACME certs; receives `self`; see [[Disaster Recovery|Disaster-Recovery]] |
| `simple` | `FW13-12XXP` | Workstation | `basic` | on | Framework 13 (12th-gen Intel); imports `_core/configuration.nix` directly |
| `battlestation` | `B850-MAX` | Workstation | `gamer` | **off** | Ryzen 9800X3D + RTX 5090; PipeWire |
| `broadcast` | `B760-BROADCAST` | Workstation | `streamer` | online | ASUS Prime B760-PLUS + RTX Pro 4000; headless GPU mailroom host (mailroom's own OBS on the card, to Twitch + YouTube; multichat, chat-cards and cobblemon-overlay beside it, as static services that can each be moved to a mailroom plugin), greetd off; its dashboard is also served outside the LAN by `broadcast-proxy`, and remote feeds come in through it, over a WireGuard tunnel this box dials; private `mailroom` input, fetched with the GitHub token the box gets from Proton Pass |
| `openreturn` | `Small` | **VM** | `server` | **off** | MicroVM guest for the OpenReturn service |
| `livedata` | `MS-01` | Workstation | `server` | **off** | MicroVM host (openreturn + quorumcall guests) |
| `ai` | `ZIMA` | Workstation | `developer` | online | Headless TTY dev box (impermanent root); runs background Claude sessions |
| `tci-cloud` | `HETZNER-CLOUD` | Workstation (cloud VM) | `server` | online | The Cobblemon Initiative public multiplayer fleet (no whitelist, one op: hub + up to 10 worlds at once, solo or co-op groups of up to four on terms the group chooses; players end their own worlds and the warden makes room only from ended runs and worlds unused for 30 days, no operator; the box builds its own game bundle from the flake input); Hetzner Cloud CCX33 at 5.78.214.170; private `cobblemon-initiative` input, fetched with the GitHub token the box gets from Proton Pass (installer-seeded PAT), so it deploys from devbox or rebuilds itself |
| `tci-private` | `TCI-LOCAL` | Workstation | `server` | on | The Cobblemon Initiative soul-link fleet; static lab IP |
| `tci-ai` | `TRX50-AI` | Workstation | `server` | **off** | AI server for TCI 2 (llama.cpp on the RTX 5090) and MicroVM host for two gaming stations (`lanstation-1` + `lanstation-2`), off until started over HTTP; greetd off; static lab IP |
| `cala-web` | `HETZNER-CPX` | Workstation (cloud VM) | `webmaster` | **off** | Public Caddy web server; Hetzner Cloud CPX02 (x86_64, 1 GB RAM — built on devbox, never on the box) |
| `broadcast-proxy` | `ZIMA-PROXY` | Workstation | `webmaster` | **off** | The public sign-in gateway in front of `broadcast`'s mailroom dashboard (`https://stream.thecompany.inc/`) and the way in for remote video feeds; a Zima Board 2 at the office, behind its router. Caddy, `services.mailroom-proxy` and the proxy end of the WireGuard tunnel, added through `extra_user_modules` (`mailroom-proxy`, `mailroom-tunnel`). Private `mailroom` input and no GitHub token on the box: evaluated and built on devbox as root, never on the box |
| `iso` | — | — | — | — | Custom installer image; built directly (not via `mkSystem`) |
| `installer-kexec`, `installer-kexec-vm`, `…-aarch64` | — | — | — | — | The same installer as RAM-only kexec images for `cala-reinstall` (`vm` = no linux-firmware); built directly |

`lanstation` and `homelab` are the only hosts that receive `self` in `specialArgs`. Hosts with `calamoose.enableSecrets = false` build without needing Yubikey-decryptable secrets — see [[Secrets & Security|Secrets-and-Security]].

> **All wired hosts are single-user today.** Each `users_list` has exactly one profile, so the [[persona switching|User-Switching]] feature is not active on any of them. The machinery is ready the moment a host lists two or more profiles.

---

## Guest / unwired host directories

`hosts/` also contains directories that are **not** in `flake.nix`'s `nixosConfigurations`. They fall into two groups:

**MicroVM guests** (built *inside* a VM host via `cala-vm-manager`, not standalone):

| Dir | Type | Built by | Role |
|-----|------|----------|------|
| `media` | VM `Medium` | `homelab` | Plex media server |
| `torrent` | VM `X-Small` | `homelab` | \*arr stack + qBittorrent over VPN |
| `security` | VM `X-Small` | `homelab` | UniFi Protect camera wall (`10.10.10.20`) |
| `monitor` | VM `X-Small` | `homelab` | Status dashboard: Gatus + Homepage (`10.10.10.21`, eno1); see [[Services|Services#homelab-status-dashboard]] |
| `quorumcall` | VM `Small` | `livedata` | QuorumCall service |
| `htpc` | VM `Large` | (planned) | Home-theater PC |
| `lanstation-vm` | VM `Large` | `tci-ai` as `lanstation-1` and `lanstation-2` | Gaming stations that boot into Steam Big Picture, on a passed-through RX 9060 XT (`10.10.10.42`) and W7600 PRO (`10.10.10.43`) |
| `vault` | VM `Small` | (planned) | Local Steam cache (Arion lancache) |

> A guest's hostname is set by the manager via `networking.hostName = lib.mkForce <name>`. The `openreturn` guest reuses the flake host `openreturn` via `hostOverride`. See [[MicroVMs|MicroVMs]].

**Other variants / WIP:** `lanstation-vm` (GPU-passthrough gaming guest config used via `hostOverride` — `lanstation` will split into one such VM, but does not yet import its `vms.nix`). On `tci-ai` the same config is the `lanstation-1` and `lanstation-2` guests.

---

## Anatomy of a host file

```nix
{cala-m-os, ...}: let
  import_users = ["gamer"];
  machine_type = "Workstation";
  machine_uuid = "B850-MAX";
in {
  imports = [
    (import ../_core/default.nix {
      users_list = import_users;
      machine_type = machine_type;
      machine_uuid = machine_uuid;
      extra_user_modules = {};
    })
  ];

  networking.hostName = "battlestation";

  # host-specific extras only — e.g. PipeWire
  security.rtkit.enable = true;
  services.pipewire = { enable = true; alsa.enable = true; pulse.enable = true; };
}
```

A host file should contain **only** what is genuinely host-specific: the hostname, host-level service tweaks, static networking, `calamoose.enableSecrets = false`, and (for VM hosts) a `vms.nix` import. Hardware belongs in [[Machines|Machines]]; programs belong in [[Modules|Modules]].

### VM hosts add a `vms.nix`

```nix
imports = [ (import ../_core/default.nix { … }) ]
  ++ lib.optional (!initialInstallMode) ./vms.nix;
```

The `!initialInstallMode` guard keeps VMs out of the minimal first install pass. See [[MicroVMs|MicroVMs]] and [[ISO & Installer|ISO-Installer]].

### Special host behaviors worth knowing

- **`broadcast`** is headless: `services.greetd.enable = lib.mkForce false` (as on `ai`, `cala-web` and `broadcast-proxy`), so it boots to `multi-user.target` with a login prompt on tty1 and no autologin. mailroom, multichat, chat-cards and cobblemon-overlay run as system services; sleep is disabled (`systemd.sleep.settings`), and a short press of the power button is logind's clean poweroff. It is the **GPU mailroom host**: mailroom (`modules/mailroom`) runs its own OBS on the NVIDIA card and is operated from other devices on the LAN — the dashboard at `http://10.2.10.2:8740/` (token from `sudo mailroom-ctl connect`), remote-control apps on `ws://10.2.10.2:4455`. The host file's header is the runbook: the stream day, rebuilding (as root, since only root's nix holds the token for the private `mailroom` input; `nixos-rebuild boot` plus a reboot — not `switch` — whenever the NVIDIA driver or the kernel changes), the bring-up order of mailroom's validation kit (`mailroom-gpu-check`) with each later configuration step marked NEXT, and the first-boot checklist. After a reboot nothing is on the air by itself.
- **`broadcast`**'s dashboard is also served outside the LAN, by `broadcast-proxy`: `calamoose.mailroom.proxy.enable = true` lets mailroomd answer the gateway there, and the host's `extra_user_modules` adds `mailroom-tunnel` (role `"broadcast"`), the WireGuard interface `wg-mailroom` this box dials out on. Through the tunnel come the dashboard (tcp 8740, from `10.3.10.1`) and remote feeds on `broadcastProxy.feedPorts` (SRT `8890/udp`, RTMPS `1936/tcp`, from `198.18.0.0/15`), nothing else; plain RTMP and the obs-websocket gateway stay on the LAN. Once both tunnel keys are in `settings.nix`, guest invites print the public name. See [[Networking|Networking]].
- **`broadcast`** can run multichat, chat-cards and cobblemon-overlay as **mailroom plugins** instead of the static services: `calamoose.mailroom.plugins.enable = true` turns on the dashboard's Plugins page (the list comes from `github:CalamooseLabs/antlers`, and a plugin is built on the box by the user `mailroom-plugins`), and `calamoose.mailroom.plugins.replaceStatic` (`[]` today) is the switch. Adding an id there forces that static unit off, and `mailroom-plugins-adopt@<id>.service` copies the service's data into the plugin's directory once (the original is never touched; the plugin does not start while that unit fails, and while the old directory exists a plugin directory without the marker is filled from it again). The plugin's settings and secrets are typed on the dashboard and kept on the box: a plugin does not read Proton Pass. The header of the host file has the order (cobblemon-overlay first, multichat last, off the air) and the way back; the steps are also in [[Common Tasks|Common-Tasks]].
- **`broadcast-proxy`** is never evaluated on the box: it takes the private `mailroom` input (for `services.mailroom-proxy`) and holds no GitHub token and no secrets backend. It is built on devbox as root and pushed with `--target-host` (never `--build-host`), first installed with nixos-anywhere over ssh with `--build-on local` (from whatever Linux runs on the board, or the installer stick), and reinstalled the same way: the installer ISO and `cala-reinstall` would both evaluate the flake on the box. Its accounts, sessions, lockouts, log, certificate and WireGuard key are state on the box, in no vault. The header of the host file is the runbook (first install, bring-up, day to day, rotations, reinstalling, and what to do when the box itself may be taken over).
- **`lanstation`** forces `networking.networkmanager.enable = lib.mkForce false` (static interface config) — overriding the `non-vm.nix` default.
- **`simple`** bypasses `_core/default.nix` and imports `_core/configuration.nix` directly (so no install-mode switch).
- **`devbox`** sets `documentation.enable = lib.mkForce true`.
- **`camera-monitor`** gives the power button to its own program (`services.logind` ignores it): a press opens a menu with Screen off (only the panel's light; the sound stays on), Power off and Cancel, and with the screen off a press only lights it again. Sleep is disabled. Its session is greetd → cage → `camera-monitor` → Chromium, restarted by itself at every step, and it goes on with the cameras it was showing; only a reboot asks again. It needs tcp 8460 on the `security` guest from whatever network the tablet is on. The header of the host file has the install steps and what to check on the tablet.
- **`tci-ai`** keeps its RTX 5090 for itself and passes the other cards on. The stations in `hosts/tci-ai/stations.nix` start with `http://10.10.10.17:8081/start` (or `/lanstation-1/start`) and shut down with `/stop`; `/status` says which are up. A station holds its 16 GB only while it runs. The model's API is `http://10.10.10.17:8080/v1/chat/completions`.
- **`tci-cloud`** and **`cala-web`** run on Hetzner Cloud: their machines import `machines/modules/hetzner-cloud`, and the hosts set `calamoose.hetznerCloud.ipv4Address` / `ipv6Address` (null = IPv4 over Hetzner's DHCP, no IPv6 — what a first install runs on). See [[Machines|Machines]] and the deploy steps in each host's header.
- **`tci-cloud`** overcommits memory on purpose: it allows 10 worlds at once on 32 GB, so it sets `calamoose.tciServer.pinHeap = false` (declared in `modules/tci-server`; the default `true` pins every instance heap with `-Xms` = `-Xmx` + `AlwaysPreTouch`, which is what `tci-private` runs), raises `zramSwap.memoryPercent` to 50 and sets the fleet's `warden.minFreeMemoryMB`: the warden starts another world only while that much memory is available on top of the same amount held for each world that is still booting or came up in the last five minutes (whoever started it — a world systemd restarted after a kill holds its share too), and the hub queues the player otherwise. That lowers the risk of an OOM kill without ruling one out — a running world keeps growing — and `OOMScoreAdjust = -500` on the hub unit makes the kernel take a world before the lobby. Ten busy worlds still do not fit; its header has the arithmetic and how to scale back.
- **`tci-cloud`** protects a world for 30 days after its last use (`reclaim = { keepFree = 2; minIdleHours = 720; }`, no `idleDays`): the warden releases stopped worlds only while fewer than 2 of the 30 slots (`maxProvisioned`) are free — first one whose run has ended or that never started (after an hour of quiet), then the least recently used one that nobody has used for 30 days. So about thirty owners (a solo player, or a whole group of up to four) can hold a live run at one time; after that the next newcomer is told the building is full, even with nothing running, until a player ends a world, a run has been dead for an hour, or a world has sat untouched for 30 days. The levers are `reclaim.minIdleHours` (a shorter protection) and more disk with a higher `maxProvisioned`. Its worlds — never the lobby — also set `player-idle-timeout = 30` (`instanceDefaults.serverProperties`): an idle player is disconnected after 30 minutes and the emptied world stops, instead of holding one of the ten running slots.
- **Every physical host** carries `cala-reinstall` (imported by `hosts/_core/non-vm.nix`): `sudo cala-reinstall` reboots the running machine into the installer in RAM. See [[ISO & Installer|ISO-Installer]].

---

## Adding a new host

```mermaid
flowchart LR
  A["1. machines/&lt;type&gt;/&lt;UUID&gt;<br/>(if new hardware)"] --> B["2. hosts/&lt;name&gt;/configuration.nix<br/>users_list, machine_type, machine_uuid"]
  B --> C["3. flake.nix<br/>add to nixosConfigurations via mkSystem"]
  C --> D["4. (optional) settings.nix<br/>add an IP entry"]
```

1. **Hardware** — if the machine is new, create `machines/workstations/<UUID>/` (or use an existing one). See [[Machines|Machines]].
2. **Host file** — `hosts/<name>/configuration.nix` declaring `users_list`, `machine_type`, `machine_uuid`, and importing `_core/default.nix`.
3. **Register** — add `<name> = mkSystem "<name>" {};` to `flake.nix`.
4. **Network** — add a `settings.nix` `ip.<name>` entry if it needs a static address.

Then `nix flake init -t .#host` gives you a starting skeleton, and `sudo nixos-rebuild switch --flake .#<name>` builds it. Recipe in [[Common Tasks|Common-Tasks]].
