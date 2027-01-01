# Services

`services/` holds the heavier infrastructure pieces — the ones that warrant being written the idiomatic NixOS way: real modules with an `options` block and a `config = lib.mkIf cfg.enable {…}` body, configured declaratively by hosts. They live under the **`services.cala-*`** namespace (prefixed `cala-` to avoid colliding with upstream options like `services.caddy`).

```mermaid
flowchart LR
  H["host imports services/&lt;svc&gt;<br/>+ sets services.cala-&lt;svc&gt;.* "] --> O["options block"]
  O --> C["config = mkIf cfg.enable { … }"]
  C --> R["real NixOS config<br/>(services.caddy, security.acme, microvm.vms)"]
```

There are three: **`cala-caddy`**, **`cala-certs`**, **`cala-vm-manager`**.

---

## `cala-caddy` — reverse proxy

`services/caddy/` wraps upstream `services.caddy` with project TLS defaults.

**Options** (`services.cala-caddy`):

| Option | Type | Default | Purpose |
|--------|------|---------|---------|
| `enable` | bool | false | Turn the proxy on |
| `reverseProxies` | attrsOf str | `{}` | `domain → upstream` map |
| `tlsCert` | str | `/mnt/acme/cert.pem` | Cert served for all vhosts |
| `tlsKey` | str | `/mnt/acme/key.pem` | Key served for all vhosts |

**Behavior:** builds `services.caddy.virtualHosts` from `reverseProxies` (each vhost does `tls <cert> <key>` + `reverse_proxy <target>`), opens TCP 80/443, and hardens the systemd unit (`Restart=on-failure`, `AmbientCapabilities=CAP_NET_BIND_SERVICE`).

**Usage** (`hosts/torrent/configuration.nix`):

```nix
imports = [ … ../../services/caddy ];

services.cala-caddy = {
  enable = true;
  reverseProxies = {
    "radarr.${cala-m-os.fqdn}"   = "localhost:7878";
    "sonarr.${cala-m-os.fqdn}"   = "localhost:8989";
    "prowlarr.${cala-m-os.fqdn}" = "localhost:9696";
    "qbit.${cala-m-os.fqdn}"     = "10.200.200.2:8080";
  };
};
```

---

## `cala-certs` — ACME wildcard certs

`services/certs/` issues a wildcard cert via Cloudflare DNS-01 and hardens DNS so propagation checks work.

**Options** (`services.cala-certs`):

| Option | Type | Purpose |
|--------|------|---------|
| `enable` | bool | Turn it on |
| `domain` | str | Base domain (a `*.domain` wildcard is also issued) |
| `tokenPath` | str | Path to the Cloudflare API token env file (a `calamoose.secrets` entry; on the agenix backend the first order is ordered after `agenix-rerun`) |

**Behavior:** disables DNS caching (`services.resolved` with `Cache=no`, forces `nscd` off, NM DNS `none`), then `security.acme` requests `<domain>` + `*.<domain>` via the `cloudflare` provider, email from `cala-m-os.globals.defaultEmail`, cert group `caddy`. Also enables upstream `services.caddy` (so the `caddy` group exists for the cert).

**Usage** (`hosts/homelab/vms.nix`):

```nix
services.cala-certs = {
  enable = true;
  domain = cala-m-os.fqdn;
  tokenPath = config.calamoose.secrets.cloudflare-token.path;
};
```

---

## `cala-vm-manager` — MicroVM host management

`services/vm-manager/` turns a declarative `vms` set into MicroVM guests. This one has the most depth — full treatment in [[MicroVMs|MicroVMs]]; here's the service shape.

**Options** (`services.cala-vm-manager`):

| Option | Type | Purpose |
|--------|------|---------|
| `enable` | bool | Turn it on |
| `devicePath` | path | Directory of per-device `host.nix`/`guest.nix` passthrough modules |
| `networkInterface` | str | Host NIC the guests' macvtap bridges attach to |
| `vms` | attrsOf (submodule) | The guests, keyed by name (typed submodule: `storage`, `devices`, `shares`, `secrets`, `autostart`, `ipOverride`, …) |

`vms.<name>.secrets` scopes the host secrets a guest receives: `null` (default) shares every secret the host decrypts, a list shares only those names (a per-guest copy under `/run/vm-hostsecrets.d/<name>`), `[]` drops the `/run/hostsecrets` mount. An assertion rejects a name the host does not declare. On `homelab`: `torrent` gets `proton-vpn.conf` + `qbit-password`, `security` the two `protect-*` files, `media` and `monitor` nothing.

**The one constraint that shapes its usage:** NixOS forbids `imports` from depending on `config`. The per-device **host** passthrough files must be top-level imports, but they're derived from the `vms` set. So they're split into a tiny static helper:

```nix
# hosts/<vmhost>/vms.nix
imports =
  [ ../../services/vm-manager ]
  ++ (import ../../services/vm-manager/host-imports.nix {
       devicePath = ./devices; inherit vms; });

services.cala-vm-manager = {
  enable = true;
  devicePath = ./devices;
  networkInterface = "eno2";
  inherit vms;
};
```

`host-imports.nix` is a pure function `{devicePath, vms} → [ device host.nix paths ]`. Everything else (the `microvm.vms` config, guest networking) flows through the `config = mkIf cfg.enable` block. The microvm host module is imported statically inside the service module.

---

## `cala-health` — homelab dashboard health checks

`services/cala-health/` runs one machine's checks for the [[homelab status dashboard|Services#homelab-status-dashboard]]. Enable it with `services.cala-health = { enable = true; machine = "<host|media|torrent|security>"; };` — the checks themselves live in `services/cala-health/checks/<machine>.nix` (a check is a bash body: exit 0 passes, the last line printed is the message shown on the dashboard).

- `cala-health.timer` → `cala-health.service` (root, every minute, each check under a timeout) writes `/run/cala-health/status.json`.
- `cala-health-http.socket` (tcp `homelabStatus.healthPort`, 9876; the firewall admits `ip.lab.monitor` only) → `cala-health-http@` (DynamicUser, one per request): `GET /status`, `GET /check/<name>` → 200 when passed and fresh, else 503. A result older than 5 minutes reads as **stale** (failed).
- On the box: `sudo cala-health` runs every check now and prints the results.

## `cala-vfio` — cards that belong to guests

For a host that uses a graphics card itself and passes others through (`tci-ai`). `services/vfio-reserve` marks each guest's card for `vfio-pci` before any driver can load, whatever its model, and checks a guest's addresses before it starts: a GPU has to be a graphics card, a USB entry a USB controller, and neither may share its IOMMU group. A wrong address stops that guest and nothing else.

```nix
services.cala-vfio.guests.lanstation-1 = {
  gpu = "0000:43:00";
  usb = ["0000:46:00.0"];
};
```

`sudo cala-passthrough` lists every card and USB controller with its address and whether it can be passed on. microvm.nix does the passthrough itself (`microvm.devices` in the guest).

## `cala-nfs-guard` — services that need the NAS

`services/nfs-guard/` replaces `RequiresMountsFor=` for services that must never run without their NFS paths (Plex would purge its library, the \*arr apps would back up to the local root): `services.cala-nfs-guard.services.<unit> = [paths]` adds `WantsMountsFor=` + `StopPropagatedFrom=` the mount units (stopping a mount still stops the service), a root `ExecStartPre` that starts the mount units and waits (~70 s), and `Restart=on-failure`. A NAS that comes up after the guest (normal after a power cut) no longer leaves the service "dependency failed" for good: it starts a minute or two after the NAS. Used by `plex`, `radarr`, `sonarr`, `prowlarr`, (on `/data`) `qbittorrent`, and every `calamoose.install.firstBootCommands` entry's `requiresMounts`, so a first-boot restore also retries within the same boot instead of letting its app come up empty first.

## Homelab status dashboard

The `monitor` guest (`hosts/monitor`, X-Small on `homelab`'s **eno1**, `10.10.10.21`) is the dashboard:

| URL | What |
|-----|------|
| `https://status.calamooselabs.com` | Gatus: every check with uptime history; hover a red check for the reason |
| `https://home.calamooselabs.com` | Homepage: status summary, live traffic per interface (Glances), traffic totals, links to the apps |
| `https://home.calamooselabs.com/traffic/` | vnStat graphs per interface (hourly, 5-minute, daily, monthly) |

Both names need a LAN DNS record pointing at `10.10.10.21`. Nothing in the dashboard holds a password or API key.

**Why eno1:** a macvtap guest cannot reach the host's own address on the same NIC. The host's IP is on eno2 (with `torrent` and `security`), so a dashboard on the host could not see those guests; from eno1 the monitor reaches the host and every guest through the switch.

**What is checked**

- *Directly by Gatus:* gateway, Internet, LAN DNS, the NAS (ping + NFS port), each VM, Plex/Radarr/Sonarr/Prowlarr/qBittorrent through their HTTPS names (and the certificate, ≥ 21 days left), qBittorrent's API through Caddy, the camera wall.
- *By each machine (`cala-health`):*
  - host: guests running, secrets decrypted (YubiKey present at boot), the wildcard cert is real (not the placeholder) and ≥ 21 days, disk < 85 %, eno1/eno2 up;
  - media: Plex up, claimed with libraries, **remote access mapped** (Plex's own `/myplex/account` state), the Arc B50 render node, NFS mounts, daily backup < 36 h;
  - torrent: **VPN kill-switch** (default via wg0, `unreachable` fallback, no IPv6 path, forward filter present), WireGuard handshake < 5 min, **exit IP ≠ home IP**, **DNS only through the tunnel**, qBittorrent bound to wg0 and connected, **Plex reachable on the home IP from the Internet** (tested from inside the VPN), each \*arr app's own health, NFS mounts, backups;
  - security: service up, every camera connected (asked of the Protect console itself, not the camera wall's cached list);
  - every machine: no failed units.
- *Traffic:* the host's `eno1`/`eno2` carry everything; each guest's `vm-<name>` link is a host interface whose rx/tx is that guest's download/upload. Glances (loopback, live) and vnStat (history) on the host, served to the monitor only on `http://10.10.10.15:9877`.

The Gatus history (sqlite in the guest) is disposable: nothing to back up or restore.

---

## Why this pattern

Before, these were function-imports: `(import ../../services/x/default.nix { args })`. Converting them to `options` + `mkIf` modules means:

- Hosts read declaratively (`services.cala-caddy.enable = true`) — consistent with the rest of NixOS and with the project's own `calamoose.enableSecrets` option.
- Option types validate inputs (e.g. the `vms` submodule rejects a malformed guest).
- Defaults live in one place.

A service module is imported only by the hosts that use it, so its options exist exactly where needed.
