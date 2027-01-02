# Modules

Modules are the lightweight building blocks: a program plus its settings, or a shell script. There are ~125 of them under `modules/`. Users opt into modules by name; the core wires them in.

---

## The two-file convention

Every module directory ships **both** files (one may be an empty `{...}: {}` stub):

```
modules/<name>/
├── configuration.nix   # NixOS system-level config
└── home.nix            # home-manager (user-level) config
```

```mermaid
flowchart TD
  M["modules/&lt;name&gt;"] --> C["configuration.nix<br/>system layer"]
  M --> H["home.nix<br/>home-manager layer"]
  C -->|"collected by hosts/_core<br/>(union of all profiles, deduped)"| SYS["system imports"]
  H -->|"resolved by users/_core<br/>per profile"| HM["home-manager.users.&lt;user&gt;"]
```

- **`configuration.nix`** is collected at the **host layer** (`hosts/_core/configuration.nix`): the union of every referenced module name across all profiles, deduplicated with `lib.unique`, imported once. System config is machine-global.
- **`home.nix`** is resolved at the **user layer** (`users/_core`): one import per module name, per profile, attached under `home-manager.users.<username>`. Each persona gets its own home tree.

A module can provide either half or both. The resolver tolerates a missing file. Full mechanics in [[Configuration Hierarchy|Configuration-Hierarchy]] and [[Users & Profiles|Users-and-Profiles]].

---

## How a user pulls in a module

In `users/<profile>/default.nix`, modules are listed as **bare name strings**:

```nix
modules = [ "bash" "git" "neovim" "hyprland" "waybar" "agenix" ];
```

Each `name` resolves to `modules/<name>/{configuration,home}.nix`. No paths, no imports — just names. See [[Users & Profiles|Users-and-Profiles]].

---

## Module catalog

> Generated from `modules/` — grouped by role. All ship both files; "system" / "home" notes which half carries the substance.

> **Wired vs. available.** Listing here does **not** mean a module is active. A module is only *wired* when some `users/<profile>/default.nix` names it. Many entries below are *available/shelf* — present in `modules/` but not enrolled by any user (e.g. `davinci-resolve`, `plex-desktop`, `winboat`, `bottles`, `yt-dlp`, `tailscale`, `proton-vpn`, `abiword`, `libreoffice`). They cost nothing until a profile opts in.

### Shell / terminal / CLI
`bash`, `ghostty` (terminal; sets `TERMINAL=ghostty`), `ttyd`, `btop`, `bat`, `direnv`, `nh` (nix helper), `sc-im`, `lf`, `yazi`

### Editors
`neovim` (full config: telescope, nvim-tree, bufferline, devicons…), `zed-editor`

### Desktop / Wayland / Hyprland
`hyprland`, `hyprlock`, `hypridle`, `hyprpaper`, `hyprscrolling`, `niri`, `waybar`, `ashell`, `nwg-dock`, `rofi`, `stylix` (system theming), `fonts`, `nautilus`, `imv`, `flameshot`, `fade-in`

### Dev / config tooling
`git` (GPG-signed commits, identity from `cala-m-os.globals`), `lazygit`, `rebuild-config` (lazygit-if-dirty → `nh os switch`), `restore-config` (`nix-store --verify --repair`), `edit-config`, `appimage`

### Hardware / peripherals
`fingerprint-scanner`, `flipperzero`, `solaar`, `streamdeck`, `bitfocus-companion`, `scanner`, `rpi-imager`, `teleprompter` (+DisplayLink), `ios`, `easyeffects`

### Networking / VPN / remote
`tailscale`, `proton-vpn`, `vpn`, `wifi`, `bridge-internet` (dnsmasq + nftables NAT bridge), `lanserver`, `remote-desktop`, `ssh`, `openssh`, `mailroom-tunnel` (`calamoose.mailroomTunnel`: the WireGuard link `wg-mailroom` between the broadcast proxy and `broadcast`, one module for both ends, with the firewall fence that lets only the dashboard (tcp 8740) and remote feeds cross it, and the passing on of those feeds on the proxy (`sudo mailroom-feeds`); see [[Networking|Networking]])

### Security / secrets / identity
`agenix`, `agenix-boot` (currently a no-op), `gpg`, `yubikey`, `proton-pass`, `user-switching`

> **agenix** (Yubikey-backed) is the **only** secret backend in this flake — there is no `sops`.

### Media / entertainment
`spotify`, `termusic`, `vlc`, `obs-studio`, `davinci-resolve`, `rawtherapee`, `imagemagick`, `plex`, `plex-desktop`, `geforce-now` (gamescope+gamemode+flatpak; exposes `geforceNow.gpuType`), `steam`, `minecraft`, `hytale`, `winboat`, `bottles`, `yt-dlp`

### Media server (\*arr stack)
`sonarr`, `radarr`, `prowlarr`, `qbittorrent`

### Camera monitor
`unifi-protect-monitor` (the camera wall service on the `security` guest), `unifi-protect-viewer` (that wall in a browser window), `big-picture` (a machine on a TV: Steam Big Picture at login), `camera-monitor` (a whole machine as a touch-screen monitor for that wall: checklist, pictures and sound, power button, alarms; options under `calamoose.cameraMonitor`; its program and tests are in `app/`)

### Browsers
`librewolf`, `vivaldi`, `qutebrowser`, `orion`

### Office / documents
`libreoffice`, `abiword`, `pdf-editor`, `zathura`

### Virtualization
`virt-manager`

### First-party flake-input wrappers
`openreturn` (`services.openreturn`), `quorumcall` (`services.quorumcall`), `openswitcher`, `lanserver`, `multichat` (`services.multichat`: the Twitch + YouTube chat viewer, alerts and giveaway), `chatcards` (`services.chat-cards`: the pack-opening scanner and overlay), `cobblemon-overlay` (`services.cobblemon-overlay`, from antlers), `mailroom` (`services.mailroom`: the stream relay with its own OBS — the dashboard on the LAN, ingest passwords and dashboard token generated on the box, the sibling services' pages as OBS overlays, multichat's go-live webhook, and the `mailroom-ctl` operator command; private input. `calamoose.mailroom.proxy.enable` lets mailroomd answer the broadcast proxy, `calamoose.mailroom.plugins.enable` turns on mailroom's plugins with this host's defaults (`plugin-defaults.nix`) and firewall ports, and `calamoose.mailroom.plugins.replaceStatic` moves multichat, chat-cards or cobblemon-overlay from its static service to its plugin), `mailroom-proxy` (`services.mailroom-proxy`, from the same private input: the public sign-in gateway in front of that dashboard, with Caddy before it; enrolled by `broadcast-proxy` together with `mailroom-tunnel`)

---

## Spotlight modules

| Module | System | Home | Purpose |
|--------|:------:|:----:|---------|
| `hyprland` | ✓ portals, UWSM, `programs.hyprland` | ✓ WM settings, `wl-clipboard` | Core Wayland compositor; hardware monitor specifics overridden per-machine |
| `waybar` | stub | ✓ | Status bar; reacts to `osConfig.userSwitching.enable` to add the persona indicator (see [[User Switching|User-Switching]]) |
| `git` | stub | ✓ | Signed commits (key `50D56BF0B93CA212`), identity from `cala-m-os.globals` |
| `tailscale` | ✓ service, firewall trust, secret | stub | Mesh VPN; auth key from agenix |
| `yubikey` | ✓ `pcscd` | ✓ `yubioath-flutter` | Smartcard support |
| `stylix` | ✓ base16 scheme | stub | System-wide theming |
| `rebuild-config` | stub | ✓ script | `lazygit` (if dirty) then `nh os switch /etc/nixos` |
| `geforce-now` | ✓ | ✓ | gamescope + gamemode + flatpak; `geforceNow.gpuType` enum option |

---

## Adding a module

1. Create `modules/<name>/configuration.nix` and/or `home.nix` (create both even if one is a stub — it's the convention; the resolver also tolerates a missing `home.nix`).
2. Add `"<name>"` to the `modules` list in the relevant `users/<profile>/default.nix`.
3. Rebuild.

`nix flake init -t .#module` scaffolds the directory. Recipe in [[Common Tasks|Common-Tasks]].

> Hardware-enablement modules (GPU/CPU) live separately under `machines/modules/` and are imported by workstation configs, not by users. See [[Machines|Machines]].
