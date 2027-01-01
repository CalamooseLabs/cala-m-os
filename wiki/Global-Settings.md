# Global Settings (`settings.nix`)

`settings.nix` is a plain attrset, imported once in `flake.nix` as `cala-m-os` and injected into **every** module (system and home) through `specialArgs` / `extraSpecialArgs`. It's the single source of truth for fleet-wide constants.

```nix
# Access it anywhere
{cala-m-os, ...}:
cala-m-os.globals.defaultUser   # "hub"
cala-m-os.globals.TZ            # "America/Denver"
cala-m-os.ip.lab.gateway        # "10.10.10.1"
cala-m-os.fqdn                  # "calamooselabs.com"
```

```mermaid
flowchart LR
  S["settings.nix"] -->|"import in flake.nix"| CM["cala-m-os"]
  CM -->|specialArgs| SYS["every system module"]
  CM -->|"home-manager.extraSpecialArgs"| HM["every home module"]
```

---

## `globals`

| Key | Value | Used for |
|-----|-------|----------|
| `globals.defaultUser` | `"hub"` | Canonical primary username; greetd default session; nix trusted-users; `/etc/nixos` owner; the switcher account |
| `globals.adminGroup` | `"wheel"` | Admin group; `/etc/nixos` group; sudo |
| `globals.defaultEmail` | `"it@calamos.family"` | git config, ACME account email |
| `globals.fullName` | `"Cole J. Calamos"` | git, GECOS |
| `globals.TZ` | `"America/Denver"` | `time.timeZone` |

## Lab / FQDN / networking

| Key | Value | Used for |
|-----|-------|----------|
| `fqdn` | `"calamooselabs.com"` | Lab domain; ACME wildcard; Caddy vhosts |
| `networking.prefixLength` | `"26"` | Subnet prefix (/26) as a string |
| `networking.network-name` | `"10-macvtap"` | Name of the macvtap systemd-network definition |

Domain roles: `calamos.family` is the personal domain (and the NAS, `nas.calamos.family`); `calamooselabs.com` (`fqdn`) is the lab/company FQDN used for ACME/Caddy. `calamoose.version` is a free-form, human-set mark with no versioning scheme — it's surfaced in the boot tag.

## `ip` — static address tables

### `ip.lab` — homelab / streaming services (10.10.10.0/26)

| Key | Address | Host |
|-----|---------|------|
| `ip.lab.subnet` | `10.10.10.0/26` | CIDR |
| `ip.lab.prefixLength` | `26` (int) | Read by homelab, tci-private |
| `ip.lab.gateway` | `10.10.10.1` | Default gateway |
| `ip.lab.media` | `10.10.10.10` | media (Plex) guest |
| `ip.lab.homelab` | `10.10.10.15` | homelab host |
| `ip.lab.tci` | `10.10.10.16` | tci-private (soul-link fleet) |
| `ip.lab.tci-ai` | `10.10.10.17` | tci-ai (AI server for TCI 2) |
| `ip.lab.security` | `10.10.10.20` | security (UniFi Protect) guest |
| `ip.lab.torrent` | `10.10.10.35` | torrent guest |
| `ip.lab.htpc` | `10.10.10.40` | HTPC |
| `ip.lab.lanstation` | `10.10.10.41` | lanstation host |
| `ip.lab.lanstation-1` | `10.10.10.42` | the `lanstation-1` guest on tci-ai |
| `ip.lab.lanstation-2` | `10.10.10.43` | the `lanstation-2` guest on tci-ai |

### `ip.studio` — live broadcast / device control (10.2.10.0/26)

| Key | Address | Host |
|-----|---------|------|
| `ip.studio.subnet` | `10.2.10.0/26` | CIDR (battlestation tci-run `allowedSources`) |
| `ip.studio.prefixLength` | `26` (int) | |
| `ip.studio.gateway` | `10.2.10.1` | Default gateway |
| `ip.studio.broadcast` | `10.2.10.2` | broadcast |
| `ip.studio.battlestation` | `10.2.10.3` | battlestation |

Nix code reads these from `settings.nix`: the cobblemon-overlay firewall allowlist (battlestation /32), battlestation's tci-run `allowedSources` (the studio subnet), tci-run's default `overlayUrl` (broadcast `:8082/control`), mailroom's LAN address on broadcast (`calamoose.mailroom.lanAddress`: what `mailroom-ctl connect` prints and one of the names the dashboard answers to; reached under an address it was not given, the dashboard answers 403 "host not allowed") and moosewire's host list. `settings.nix` does not *assign* them — broadcast and battlestation are on DHCP (`networking.useDHCP` in their machine hardware configs), so a re-IP starts with the router's DHCP reservations and `settings.nix` follows. Literal copies to update by hand: the URL in any Companion button that calls tci-run's listener (`modules/tci-run/README.md`), and in the cobblemon-initiative repo the pack's `mrpack/overrides/config/cobblemon-initiative-streamsync.json` `endpointUrl` plus the compiled-in fallback in `StreamSyncConfig.java`, then a rebuilt mrpack.

The [[MicroVMs|MicroVMs]] manager looks up `cala-m-os.ip.lab.<vmName>` to assign a guest its static IP (unless overridden). See [[Networking|Networking]].

### `ip.tunnel` — the broadcast tunnel (10.3.10.0/30)

| Key | Address | Host |
|-----|---------|------|
| `ip.tunnel.subnet` | `10.3.10.0/30` | CIDR |
| `ip.tunnel.prefixLength` | `30` (int) | Read by `modules/mailroom-tunnel` |
| `ip.tunnel.proxy` | `10.3.10.1` | the broadcast proxy's end |
| `ip.tunnel.broadcast` | `10.3.10.2` | broadcast's end |

Unlike the two LANs these ARE assigned from here: `modules/mailroom-tunnel` puts the address on each end's WireGuard interface (`wg-mailroom`). The same two addresses are in the firewall rules that fence the tunnel, in `services.mailroom.api.trustedProxies` on broadcast (`ip.tunnel.proxy`: the one address mailroomd takes the proxy token from) and, on the proxy, in the gateway's upstream URL (`ip.tunnel.broadcast`: `services.mailroom-proxy.upstream.url` is `http://10.3.10.2:8740`, set by `modules/mailroom-proxy`). It is a point-to-point link: no gateway, no DHCP, nothing routed behind either end. Nothing else on either end's network may use these addresses: each end refuses the other's address on every interface but the tunnel, so that a packet for it never leaves on the default route while `wg-mailroom` is down. See [[Networking|Networking]].

## `broadcastProxy` — the public login gateway of broadcast's dashboard

| Key | Value | Used for |
|-----|-------|----------|
| `broadcastProxy.domain` | `"stream.thecompany.inc"` | The public name of the dashboard (an A record must point at the proxy). On the proxy it is `services.mailroom-proxy.domain` (`modules/mailroom-proxy`): Caddy's virtual host and certificate, and the only Host the gateway answers for. On broadcast it is added to `services.mailroom.api.allowedHosts` and printed by `mailroom-ctl connect` |
| `broadcastProxy.port` | `51820` | WireGuard, udp, on the proxy: its `listenPort`, opened in its firewall, and the port broadcast dials |
| `broadcastProxy.endpoint` | `null` until known | The proxy's public IPv4 (the address alone), what broadcast dials. Asserted to be set once `publicKeys.proxy` is. The same address is `calamoose.hetznerCloud.ipv4Address` in `hosts/broadcast-proxy/configuration.nix`, set there by hand |
| `broadcastProxy.publicKeys.proxy` | `null` until known | The proxy's WireGuard public key: broadcast's peer |
| `broadcastProxy.publicKeys.broadcast` | `null` until known | broadcast's WireGuard public key: the proxy's peer |

The three `null`s are filled in during the bring-up: each box generates its private key at its first start and `sudo mailroom-tunnel-key` prints the public one (and compares it with what this table held when the system was built). While a side's peer key is `null` its interface exists without a peer, and nothing can cross the tunnel; both hosts are deployed again once the values are committed (the order, with the commands, is "Bring-up" in the header of `hosts/broadcast-proxy/configuration.nix`). `modules/mailroom-tunnel` checks the shapes at evaluation (a key is 44 characters of base64, the endpoint an IPv4 address without a port).

## `nfs` — NAS paths

NFS server: `nfs.server = "nas.calamos.family"`.

| Key | Path |
|-----|------|
| `nfs.media.movies` | `/mnt/Media Library/Movies` |
| `nfs.media.tv-shows` | `/mnt/Media Library/TV-Shows` |
| `nfs.media.music` | `/mnt/Media Library/Music` |
| `nfs.media.lancache` | `/mnt/Media Library/Cache` |
| `nfs.backup.plex` | `/mnt/Media Library/Backups/Plex` |
| `nfs.backup.radarr` | `/mnt/Media Library/Backups/Radarr` |
| `nfs.backup.sonarr` | `/mnt/Media Library/Backups/Sonarr` |
| `nfs.backup.prowlarr` | `/mnt/Media Library/Backups/Prowlarr` |

These are the export paths on the NAS used by the Plex/\*arr media stack.

---

## Conventions & gotchas

- **Prefer `cala-m-os` over literals.** Module code reads `cala-m-os.globals.*`, `cala-m-os.ip.*`, etc. rather than hard-coding values.
- **`prefixLength` is a string.** Some hosts that need an integer hard-code `26` rather than reading the string — be aware when reusing it.
- **The `iso` config does not receive `cala-m-os`.** It's built with `specialArgs = { inherit inputs; }` only. Don't reference `cala-m-os` from `iso/`.
