# Networking

This page collects the fleet's addressing plan and the networking mechanisms used across hosts and MicroVM guests.

---

## Address plan

Two `/26` subnets and one point-to-point `/30`, all defined in `settings.nix` (`cala-m-os.ip.lab`, `cala-m-os.ip.studio` and `cala-m-os.ip.tunnel`) — see [[Global Settings|Global-Settings]] for the full tables.

The **lab** subnet **`10.10.10.0/26`** holds the homelab and its services:

| Address | Host/role |
|---------|-----------|
| `10.10.10.1` | gateway |
| `10.10.10.10` | media (Plex) guest |
| `10.10.10.15` | homelab |
| `10.10.10.16` | tci-private |
| `10.10.10.17` | tci-ai (model API 8080, station control 8081; both open to lab + studio only) |
| `10.10.10.20` | security guest |
| `10.10.10.35` | torrent guest |
| `10.10.10.40` | htpc |
| `10.10.10.41` | lanstation |
| `10.10.10.42`–`43` | the `lanstation-1` and `lanstation-2` guests on tci-ai |

The **studio** subnet **`10.2.10.0/26`** holds the live-broadcast rig:

| Address | Host/role |
|---------|-----------|
| `10.2.10.1` | gateway |
| `10.2.10.2` | broadcast |
| `10.2.10.3` | battlestation |

`broadcast` is run from this subnet (it is headless), so its services listen on the LAN and open their own ports in the host firewall; what reaches them from outside the subnet is the router's business:

| Port | Service |
|------|---------|
| `22/tcp` | sshd |
| `1935/tcp` | mailroom: RTMP ingest |
| `1936/tcp` | mailroom: RTMPS ingest, under `broadcast.calamooselabs.com` (a Let's Encrypt certificate the box renews itself, DNS-01 through Cloudflare) |
| `8890/udp` | mailroom: SRT ingest |
| `8740/tcp` | mailroom: dashboard and API (token) |
| `80/tcp`, `443/tcp` | The same dashboard on the default ports, through nginx on the box: `http://10.2.10.2/`, and `https://broadcast.calamooselabs.com/` with the RTMPS certificate |
| `4455/tcp` | mailroom: obs-websocket gateway for remote-control apps (plain `ws://`, password) |
| `8081/tcp` | multichat |
| `8787/tcp` | chat-cards |
| `8082/tcp` | cobblemon-overlay — from `battlestation` (`10.2.10.3`) only |

Everything else of mailroom's stays on loopback, except OBS's own websocket (`4460/tcp`), which listens on every interface and is deliberately not opened.

The last three rows hold whether the service behind the port is the static one or its mailroom plugin. A plugin cannot open a firewall port, so `modules/mailroom` opens the three by number for the plugins (`services.mailroom.plugins.openPorts` for `8081` and `8787`, `openPortsFrom` for `8082` from `10.2.10.3/32`), next to the rules the static services make for themselves until they are moved. Moving a service with `calamoose.mailroom.plugins.replaceStatic` therefore changes nothing in this table.

That table is the LAN. `broadcast` has one more interface, the WireGuard tunnel to the broadcast proxy, and through it only `8740/tcp` is reachable, from the proxy's address alone, and the ingests `8890/udp` and `1936/tcp`, for remote feeds (see [The broadcast tunnel](#the-broadcast-tunnel)).

The **tunnel** subnet **`10.3.10.0/30`** is the WireGuard link between the broadcast proxy and `broadcast`. It has no gateway and no DHCP, and nothing is routed behind either address:

| Address | Host/role |
|---------|-----------|
| `10.3.10.1` | the broadcast proxy (the public way in; WireGuard listens on `51820/udp` there) |
| `10.3.10.2` | broadcast (dials the proxy; opens no port for the tunnel) |

The broadcast proxy is the host `broadcast-proxy`, a Zima Board 2 behind the office's router, which forwards ports to it; `broadcast` dials it by its public name (`broadcastProxy.endpoint` in `settings.nix`). Senders of remote feeds appear on `broadcast` under addresses of `198.18.0.0/15` (`ip.tunnel.senders`), which exist in the tunnel only. What the proxy opens to the Internet is in [The broadcast proxy](#the-broadcast-proxy).

A separate **`10.1.10.0/24`** segment is used by the `livedata` guests (`openreturn` `10.1.10.41`, `quorumcall` `10.1.10.42`, gateway `10.1.10.1`) via per-guest `ipOverride`/`gatewayOverride`/`dns`.

---

## Host networking models

```mermaid
flowchart TD
  subgraph "Workstations (default)"
    NM["networking.networkmanager.enable = true<br/>(non-vm.nix mkDefault)"]
  end
  subgraph "Static hosts"
    ST["lanstation: NM forced off<br/>static interface config"]
  end
  subgraph "VM hosts"
    MT["macvtap bridge on a physical NIC<br/>systemd-networkd"]
  end
```

- **Default workstation:** NetworkManager on (`non-vm.nix`, `mkDefault`). WiFi credentials come from agenix `.nmconnection` secrets in `modules/wifi`. See [[Secrets & Security|Secrets-and-Security]].
- **`lanstation`:** forces `networking.networkmanager.enable = lib.mkForce false` and uses static interface config across its NICs (`10.10.10.41`–`44`).
- **Hetzner Cloud hosts** (`tci-cloud`, `cala-web`): `machines/modules/hetzner-cloud` turns NetworkManager off and configures systemd-networkd for Hetzner's routed network (IPv4 over DHCP until the host sets `calamoose.hetznerCloud.ipv4Address`, IPv6 only once it sets `ipv6Address`). See [[Machines|Machines]].
- **VM hosts:** use systemd-networkd with macvtap bridges (below).
- **Firewall:** `networking.firewall.enable = true` in `_core`; modules open the ports they need (e.g. `cala-caddy` opens 80/443; tailscale trusts `tailscale0`). Ports are opened on every interface; the one interface that must not get them, the broadcast tunnel, has chains of its own ahead of the firewall (below).

---

## MicroVM macvtap networking

Each guest attaches a `macvtap` interface (bridge mode) to the VM host's `networkInterface`, so guests appear as first-class devices on the LAN. Managed by [[`cala-vm-manager`|MicroVMs]].

```mermaid
flowchart LR
  NIC["host NIC (eno2 / enp88s0)"] --> MV1["macvtap vm-media"]
  NIC --> MV2["macvtap vm-torrent"]
  MV1 --> G1["media guest"]
  MV2 --> G2["torrent guest"]
```

- **MAC derivation:** explicit `mac` → from a static IP's last octet (`02:00:00:00:00:<octet>`) → hashed from the guest name.
- **Static IP:** systemd-networkd matches the MAC, sets `address`, a default route via the gateway (`GatewayOnLink = true`), and DNS (`dns` or gateway).
- **DHCP:** used when no static IP is resolvable.
- The host adds a `<network-name>-noip` rule (`network-name = "10-macvtap"`) marking `vm-*` links unmanaged so the host itself doesn't try to address them, plus a `19-docker` `veth*` unmanaged rule inside guests.

---

## The broadcast tunnel

`modules/mailroom-tunnel` (option `calamoose.mailroomTunnel = { enable; role = "proxy" | "broadcast"; }`) is one module for both ends of the WireGuard link `wg-mailroom`. Everything else comes from `settings.nix`: the addresses (`ip.tunnel`), the proxy's port, public address and both public keys (`broadcastProxy`).

```mermaid
flowchart LR
  B["browser"] -->|"https"| PX["broadcast proxy<br/>10.3.10.1 · 51820/udp"]
  E["remote encoder"] -->|"SRT 8890/udp<br/>RTMPS 1936/tcp"| PX
  PX ==>|"wg-mailroom<br/>8740/tcp, 8890/udp, 1936/tcp"| BC["broadcast<br/>10.3.10.2"]
  BC -.->|"dials, keepalive 25 s"| PX
```

- **Who dials:** `broadcast` is on DHCP behind the studio's router and nothing is forwarded to it, so it dials the proxy and keeps the router's mapping alive (`persistentKeepalive = 25`). The proxy listens (`broadcastProxy.port`, opened in its firewall).
- **Keys:** each box generates its own private key at the first start (`/var/lib/wireguard/mailroom.key`, root-only, in no vault). `sudo mailroom-tunnel-key` prints the public key and says where it goes. The public keys are committed in `settings.nix`, so the bring-up is two rounds: deploy with the keys still `null` (the interface comes up without a peer and nothing can cross), read both keys, commit them, deploy both hosts again. `sudo wg show wg-mailroom` then shows a handshake on each.
- **Backend:** both ends use nixpkgs' scripted WireGuard units (`wireguard-wg-mailroom.service`, `-key`, `-peer-<other end>`; on `broadcast` `-peer-proxy-refresh`, which looks the proxy's name up every five minutes). The module sets `networking.wireguard.useNetworkd = false`, because on a networkd host the networkd backend refuses `generatePrivateKeyFile` at evaluation.

**What may cross it.** A WireGuard interface is an interface like any other: every port `broadcast` opens is open on it, and any process on the proxy can send into it. The module therefore fences it, on both ends:

| Path | Allowed | Everything else |
|------|---------|-----------------|
| proxy → broadcast | new TCP connections to `10.3.10.2:8740` (mailroom's dashboard and API), opened on the proxy by the user `mailroom-proxy` | on the proxy: rejected for every other user (root and Caddy included) and every other destination; on broadcast: dropped, whatever the host has open (`22`, `1935`, `4455`, `8081`, `8787`, ping) |
| outside → proxy → broadcast | remote feeds: `8890/udp` and `1936/tcp` (`broadcastProxy.feedPorts`), from `198.18.0.0/15` once in the tunnel | dropped on the proxy, and again on broadcast |
| broadcast → proxy | answers to those connections | dropped on the proxy |
| through either host, otherwise | nothing | dropped (the proxy is a router for the feeds and for nothing else, on any interface) |
| IPv6 on the tunnel | nothing | dropped / rejected |
| the other end's tunnel address on any other interface | nothing | rejected on the way out, dropped on the way in |

**The tunnel addresses are never routed anywhere else.** While `wg-mailroom` does not exist (its unit stopped for a switch, failed after its firewall check, or not yet started at boot), the route to the other end's address is the host's default route: the proxy's daemon would send the proxy token in clear towards the router, to whatever answers there for `10.3.10.2`. So each end also refuses packets to the other end's tunnel address on every other interface (`OUTPUT ! -o wg-mailroom -d <other end>/32 -j REJECT`) and drops packets from it (`INPUT ! -i wg-mailroom -s <other end>/32 -j DROP`). These two are first rules of `INPUT` and `OUTPUT` themselves, not jumps (a jump into `mailroom-tunnel-out` would let the daemon out on the default route), and are kept like the chains below: added at every firewall start and reload when missing, never removed.

With the iptables firewall (every host today) these are three chains of the module's own (`mailroom-tunnel-in`, `mailroom-tunnel-out` on the proxy only, and `mailroom-tunnel-fwd`), each jumped to from the **first** rule of `INPUT`, `OUTPUT` and `FORWARD` for packets on `wg-mailroom` only (on the proxy, for everything in `FORWARD`). They are installed from `networking.firewall.extraCommands` but do not live in `nixos-fw`:

- a packet on the tunnel is decided before the host's own rules, so neither an `allowedTCPPorts` entry nor a port opened by hand with `nixos-firewall-tool open` (it inserts at the top of `nixos-fw`) opens anything to the tunnel, and no packet on another interface ever enters these chains (the LAN and SSH are not affected);
- the chains are replaced atomically at every firewall start and reload (`iptables-restore --noflush`), so a reload neither duplicates rules nor leaves a moment without them, and an open dashboard connection survives it;
- rules that cannot be loaded leave that chain as a single `DROP` (the reason is in `journalctl -u firewall`), and the firewall's own script carries on;
- they stay in place while the firewall is stopped or after a failed reload (nixpkgs' firewall then leaves the host open; the tunnel stays fenced);
- `wireguard-wg-mailroom.service` refuses to create the interface while one of these first rules is missing: the unit fails with the missing rule in its log and stays failed (a firewall that did not start is a matter for a person). Once the firewall is back, `sudo systemctl start wireguard-wg-mailroom.target` brings the tunnel up; every switch and every boot does that by itself.

**Remote feeds.** The proxy redirects what arrives on a feed port to `10.3.10.2` (chain `mailroom-feeds-to` in the `nat` table) and gives each sender an address out of `198.18.0.0/15` (`mailroom-feeds-from`, `SNAT --persistent`: the same sender always gets the same one). It opens nothing: the password is checked by mailroom on `broadcast`, and RTMPS's TLS ends there. The addresses matter because mailroom locks an address out after six wrong passwords; under one shared address a stranger could lock every remote feed out. `sudo mailroom-feeds` on the proxy lists who sends, with the real address and the one `broadcast` shows. A feed costs the office's line its bitrate twice, down and (about 8 % more) up. This part exists for the iptables firewall only (asserted).

With `networking.nftables.enable` the same decisions are a table `inet mailroom-tunnel` whose chains hook in ahead of the firewall's (`priority filter - 10`), and the WireGuard unit is bound to `nftables.service`. The table goes when that unit is stopped, the address rules with it: a host with a stopped `nftables.service` has no firewall at all.

To look: `sudo wg show wg-mailroom` (the peer and its latest handshake), `systemctl status wireguard-wg-mailroom` (`failed` with "not creating wg-mailroom" in its log: a firewall rule was missing, and the log names it) and `sudo iptables -vnL mailroom-tunnel-in` (and `-out`, `-fwd`); a count on a chain's last rule is something that was refused. On the proxy the one open path can only be tried as the daemon's user: `sudo -u mailroom-proxy curl -s -o /dev/null -w '%{http_code}\n' http://10.3.10.2:8740/` prints mailroomd's HTTP status, and the same line as root prints `000`.

What the fence does not cover: the iptables jumps are first when they are added, and nixpkgs' firewall and NAT only append after them, but a tool that later inserts rules of its own at the top of a built-in chain (Docker does, in `FORWARD`) would be asked first; neither host runs one. And root on the proxy can remove the proxy's own rules and holds the proxy token, so a proxy that is taken over as root is a full operator of the stream, with what an admin account of the proxy has on top (the plugins and the OBS desktop: [The broadcast proxy](#the-broadcast-proxy)). It also sees the passwords of SRT feeds that pass through it. `broadcast`'s side still holds then: the proxy reaches the dashboard and the feed ports, and nothing else on that box or behind it. mailroomd for its part takes the proxy token from `10.3.10.1` only (`services.mailroom.api.trustedProxies`).

---

## The broadcast proxy

`broadcast-proxy` is the public address of `broadcast`'s dashboard, and of its ingests for remote feeds ([above](#the-broadcast-tunnel)): `https://stream.thecompany.inc/` (`broadcastProxy.domain`). `modules/mailroom-proxy` wires three units on it: Caddy, the sign-in gateway `mailroom-proxyd` (`services.mailroom-proxy`, from the private `mailroom` flake input) and the proxy end of the tunnel above.

```mermaid
flowchart LR
  B["browser"] -->|"https · 443/tcp"| C["Caddy"]
  C -->|"unix socket<br/>/run/mailroom-proxy/http.sock"| G["mailroom-proxyd<br/>user mailroom-proxy"]
  G ==>|"wg-mailroom<br/>http://10.3.10.2:8740"| M["mailroomd<br/>on broadcast"]
```

**What it opens to the Internet.** The office's router forwards these to the box, and nothing else:

| Port | Service |
|------|---------|
| `22/tcp` | sshd (keys only); only needed to update the box from elsewhere |
| `80/tcp` | Caddy: Let's Encrypt's challenge and the redirect to https |
| `443/tcp` | Caddy: the site, HTTP/1.1 and HTTP/2 |
| `51820/udp` | WireGuard (`broadcastProxy.port`): `broadcast` dials in from an address that changes, so the source cannot be narrowed |
| `8890/udp` | SRT feeds, passed on to `broadcast` |
| `1936/tcp` | RTMPS feeds, passed on to `broadcast` |

`443/udp` stays closed: the mailroom module turns HTTP/3 off for Caddy as a whole (the `protocols h1 h2` line of its global `servers` block), and the module does not set `services.caddy.openFirewall`, which would open it.

**One address, 64 connections.** On `80/tcp` and `443/tcp` together the host firewall lets one address hold at most 64 connections: one IPv4 address, or one IPv6 `/64`. The SYN of a 65th is answered with a TCP reset (the browser says the connection was refused; there is no page). `modules/mailroom-proxy` inserts the rule as the first rule of `nixos-fw` (`networking.firewall.extraCommands`: `-m connlimit --connlimit-above 64`, with `--connlimit-mask 32` for iptables and `64` for ip6tables), because nothing else on the box bounds connections and each one costs Caddy memory for as long as its client keeps it, up to about 110 kB for a request whose body stops arriving. Measured with the pinned Caddy on this host's Caddyfile and firewall: 5000 such requests from one address, without an account, took Caddy from 52 MB to 616 MB; with the rule that address got 64 of them and Caddy stood at 59 MB. 64 is above what the gateway itself gives one address (56 requests in progress), so people do not meet it.

It does not stop a flood from many addresses (each has its 64), one IPv6 network that is larger than a `/64` (64 connections for every `/64` in it), or somebody who sends packets under an operator's address to use up that address's 64 (a handshake that is never finished holds its place for about a minute). Connections that were open when the firewall started or reloaded are not counted. To look, on the proxy: `sudo iptables -vnL nixos-fw 1` (and `ip6tables`) shows the rule and the SYNs it has refused since the firewall last started or reloaded. A build-time check in the module (`mailroom-proxy-connection-cap`) fails when the firewall script this configuration builds lacks the rule, or when iptables does not take its words; the module refuses a configuration whose firewall is not the iptables one.

On the two Caddy ports the box answers for `stream.thecompany.inc` and for no other name. `modules/mailroom-proxy` declares three more sites for that (`services.caddy.virtualHosts`, from mailroom's `docs/PROXY.md`, "Other names on the same address"): a request on `443` with another `Host` and a request on `80` for another name, or for the bare address, are closed without an answer, and `80` redirects the one name to https without Caddy's `Server` header. Let's Encrypt's HTTP challenge on `80` is answered by Caddy before any site and is not affected.

**How a request travels.**

1. Caddy ends https for the one name (the certificate is Let's Encrypt's, got and renewed by Caddy) and hands each request to the daemon over `/run/mailroom-proxy/http.sock`. The socket is `0660` with the group `mailroom-proxy`, and Caddy's user is in that group: no other user on the box, and nothing on the network, can talk to the daemon. Caddy writes no access log for the site.
2. `mailroom-proxyd` answers only for the public name. Without a session a request gets the sign-in page. With one, the request goes on to `http://10.3.10.2:8740` with the upstream token and the account's name added.
3. mailroomd on `broadcast` accepts that token from `10.3.10.1` alone and lists the public name in `services.mailroom.api.allowedHosts` (both set by `calamoose.mailroom.proxy.enable`).

**What the gateway may reach.** Where the daemon can connect to is closed twice. The unit `mailroom-proxy.service` may send to loopback and to `10.3.10.2` and nowhere else (`IPAddressAllow` with `IPAddressDeny=any`: no host on the Internet), and the tunnel's fence lets only the user `mailroom-proxy` open connections into the tunnel, and only to tcp `8740`. Loopback is the box itself: sshd (keys only) and Caddy's two ports. Caddy's admin API, which by default listens on `localhost:2019` without authentication and replaces Caddy's whole configuration for whoever reaches it, is turned off for that reason. The mailroom module does that (`admin off` in Caddy's global options, with `services.caddy.enableReload = false`: a switch that changes the Caddyfile restarts Caddy), the module fails the evaluation when a host forces the reload back on or writes an `admin` line of its own, and a build-time check in `modules/mailroom-proxy` fails when the generated Caddyfile leaves it on. Not closed by any of this: a daemon that was taken over can still have names looked up by the box's name service, a slow way to pass data out, and can put what it knows into the answer to a request that came in through Caddy. Through the tunnel the gateway therefore reaches mailroom's dashboard and API and nothing else on `broadcast`: not sshd, not the obs-websocket gateway, not the chat and overlay ports. That is the network's limit, not the dashboard's: an admin account of the gateway opens the OBS desktop, and a script in OBS runs programs on `broadcast` as `mailroom-obs`, which reach every service on that box's loopback (the reason the desktop takes an admin account; `services.mailroom.api.proxyDesktop = false` on `broadcast` closes it for admins too). Remote feeds pass beside the gateway, in the kernel; remote-control apps (obs-websocket) stay on the studio's LAN.

To look, on the proxy: `sudo mailroom-proxy status` (the daemon, whether `broadcast` answers and takes the token), `sudo wg show wg-mailroom`, `journalctl -u caddy` (errors only) and `journalctl -u mailroom-proxy`. The runbook is the header of `hosts/broadcast-proxy/configuration.nix`; the day-to-day commands are in [[Common Tasks|Common-Tasks]].

---

## Reverse proxy & TLS

`cala-caddy` fronts services with TLS; `cala-certs` issues a `*.calamooselabs.com` wildcard via Cloudflare DNS-01. Guests that serve behind Caddy get the cert over a virtiofs `acmecerts` share. See [[Services|Services]].

The two public web hosts do not use `cala-caddy` or `cala-certs`: `cala-web` and `broadcast-proxy` run nixpkgs' `services.caddy`, which gets a Let's Encrypt certificate per name by itself (the account e-mail is `globals.defaultEmail`). On `broadcast-proxy` the virtual host comes from the mailroom flake's proxy module; see [The broadcast proxy](#the-broadcast-proxy).

---

## VPN & mesh

- **`mailroom-tunnel`** — the WireGuard link between the broadcast proxy and `broadcast`, for mailroom's dashboard and remote feeds; see [The broadcast tunnel](#the-broadcast-tunnel).
- **`tailscale`** — mesh VPN; firewall trusts `tailscale0`; auth key from agenix.
- **`vpn` / `proton-vpn`** — NetworkManager VPN connections from agenix `.nmconnection` secrets.
- **torrent guest** — qBittorrent runs behind a WireGuard (ProtonVPN) tunnel; the WG config arrives via virtiofs at `/run/hostsecrets/proton-vpn.conf`.
- **`bridge-internet`** module — dnsmasq + nftables NAT/DHCP for sharing a connection.

---

## Quick reference

| Concern | Where |
|---------|-------|
| Static IP table | `settings.nix` → `cala-m-os.ip` |
| Broadcast tunnel: addresses, port, endpoint, public keys | `settings.nix` → `cala-m-os.ip.tunnel`, `cala-m-os.broadcastProxy` |
| Broadcast tunnel: interface and firewall rules | `modules/mailroom-tunnel` |
| Broadcast proxy: Caddy, the gateway, its upstream | `modules/mailroom-proxy` (runbook: the header of `hosts/broadcast-proxy/configuration.nix`) |
| Broadcast: what the gateway may do on mailroomd | `modules/mailroom` → `calamoose.mailroom.proxy.enable` |
| Broadcast: firewall ports of the plugins | `modules/mailroom` → `services.mailroom.plugins.openPorts` / `openPortsFrom` |
| Subnet prefix | `settings.nix` → `networking.prefixLength` ("26") |
| macvtap network name | `settings.nix` → `networking.network-name` ("10-macvtap") |
| WiFi/VPN credentials | `modules/wifi`, `modules/vpn` (agenix) |
| Per-guest networking | `vms.<name>.{ipOverride,gatewayOverride,dns,mac}` |
| Firewall base | `hosts/_core/configuration.nix` |
