# mailroom-tunnel — the WireGuard link between the broadcast proxy and
# broadcast. One file for both ends; a host says which end it is:
#
#     calamoose.mailroomTunnel = { enable = true; role = "proxy"; };       the public way in
#     calamoose.mailroomTunnel = { enable = true; role = "broadcast"; };   the stream box
#
# (modules/mailroom-proxy sets the first, modules/mailroom's
# calamoose.mailroom.proxy.enable the second; both hosts enrol this module
# through extra_user_modules.) Everything else is settings.nix:
#
#     ip.tunnel                 10.3.10.0/30: the proxy is .1, broadcast .2
#     broadcastProxy.port       the proxy's WireGuard port (udp), opened there
#     broadcastProxy.endpoint   the proxy's public name (or IPv4), what broadcast
#                               dials
#     broadcastProxy.publicKeys both ends' public keys
#     broadcastProxy.feedPorts  the ingest ports the proxy passes on ("Remote
#     ip.tunnel.senders         feeds" below), and the addresses it gives the
#                               senders
#
# broadcast sits on DHCP behind the studio's router and nothing is forwarded
# to it, so it is the end that dials (and keeps the router's mapping alive:
# persistentKeepalive); the proxy has the public address and listens. (At the
# office that address is the router's, which forwards the port to the proxy.)
# An endpoint that is a name is looked up again every five minutes, by a unit
# that runs beside everything else: no resolver holds up a boot or a switch.
#
# ── What crosses it ─────────────────────────────────────────────────────────
# Two things: TCP connections that the mailroom-proxy service on the proxy
# opens to mailroom's dashboard on broadcast (10.3.10.2:8740), and remote
# feeds on the ports of feedPorts, with their answers. That is not what a
# WireGuard interface does by itself. On
# broadcast every port a service opens is open on every interface (sshd, the
# ingests, the obs-websocket gateway, multichat, whose /api/giveaway takes any
# private source address, chat-cards), and on the proxy any local process can
# send into an interface. So each end gets a fence, in the firewall:
#
#   broadcast   in over the tunnel: answers, tcp 8740 from the proxy's
#               address, and feedPorts from the senders' addresses. Nothing
#               else, whatever the host has open.
#   proxy       in over the tunnel: answers only. Out into the tunnel: new
#               connections to 10.3.10.2:8740 by the user "mailroom-proxy"
#               only; a Caddy that was taken over, or any other process on
#               that box, gets "no route to host".
#               Forwarded: the feeds, from the outside to broadcast's
#               feedPorts, and their answers. Nothing else, on any interface:
#               the box is no router for the network it stands in.
#   both        the other end's tunnel address is reached through the tunnel
#               or not at all (see below). broadcast forwards nothing into or
#               out of it.
#
# ── Remote feeds ────────────────────────────────────────────────────────────
# What arrives at the proxy on a port of broadcastProxy.feedPorts goes on to
# the same port of broadcast, packet by packet. The proxy opens none of it: it
# does not know the ingests or their passwords, and TLS (RTMPS) ends on
# broadcast. mailroom's own check of user and password is the only door, as it
# is for a feed on the LAN.
#   The sender   keeps an address of its own. The proxy gives each sender one
#              out of ip.tunnel.senders, always the same one (the kernel
#              derives it from the real address). If they all arrived as
#              10.3.10.1, mailroom's lockout would shut every remote feed out
#              after one stranger's six wrong passwords. The dashboard
#              therefore shows 198.18.x.x for a remote feed;
#                  sudo mailroom-feeds
#              on the proxy says which real address that is, while it sends.
#   Sizes      an SRT packet with the usual 1316 bytes of video is 1360 bytes
#              and fits into the tunnel's 1420. Encoders set to 1456 are
#              1500: they get cut in two or told to send less, which works
#              but costs; leave pkt_size=1316 in the address. TCP agrees on
#              its size by itself.
#   IPv4 only  as the tunnel.
#
# The tunnel addresses are never routed anywhere else. While wg-mailroom does
# not exist (its unit stopped for a switch, failed, or not yet started at
# boot) the route to the other end's address is the host's default route: the
# proxy's daemon would send the proxy token in clear towards the router,
# to whatever answers there for 10.3.10.2. So each end also refuses, on every
# other interface, packets to the other end's tunnel address (rejected on the
# way out) and from it (dropped on the way in).
#
# How it is built is in "The fence" below, with the reason for every rule.
# To look at it on a box:
#
#     sudo wg show wg-mailroom                    the peer, its latest handshake
#     sudo iptables -vnL mailroom-tunnel-in       and -out (proxy), -fwd
#     systemctl status wireguard-wg-mailroom      "active (exited)". "failed" with
#                                                 "not creating wg-mailroom" in
#                                                 its log: a firewall rule was
#                                                 missing, and the log names it
#
# The counters say what each rule took since the firewall last started or
# reloaded; a count on a chain's last rule is something that tried and was
# refused. On the proxy, to try the one path that is open, be the daemon's
# user (root is refused like everybody else):
#
#     sudo -u mailroom-proxy curl -s -o /dev/null -w '%{http_code}\n' http://10.3.10.2:8740/
#
# prints mailroomd's HTTP status once the tunnel is up (whichever it is:
# mailroomd answered); as root the same line prints 000 at once, because
# the fence refused the connection.
#
# What the fence does not do. Root on the proxy can take the proxy's own rules
# away, and holds the upstream token anyway: a proxy that is taken over as root
# is a full operator of the stream, with what an admin account of the proxy
# has on top: the plugins and the OBS desktop (the proxy host's header,
# "Trust", says what those reach). It can also read the passwords of SRT feeds
# as they pass (SRT carries them in the open; RTMPS does not) and try
# passwords under as many sender addresses as it likes, past the lockout.
# What still holds then is broadcast's side: the proxy reaches the dashboard
# and the ingests of feedPorts, and nothing else on that box or behind it.
#
# ── Keys, and the two deploys ───────────────────────────────────────────────
# Each box makes its own private key at the first start
# (/var/lib/wireguard/mailroom.key, root, 0600; it never leaves the box and is
# in no vault). `sudo mailroom-tunnel-key` prints the public half and says
# where it goes. The public keys are committed, so the bring-up takes two
# rounds: deploy with the other end's key still null (the interface comes up
# without a peer and nothing can cross), read both keys, put them and the
# proxy's address into settings.nix, deploy both hosts again.
# A new key (a reinstall keeps none, or to rotate one):
#
#     sudo rm /var/lib/wireguard/mailroom.key
#     sudo systemctl restart wireguard-wg-mailroom-key wireguard-wg-mailroom
#     sudo mailroom-tunnel-key          then settings.nix, and both hosts again
#
# ── Why the scripted WireGuard units ────────────────────────────────────────
# nixpkgs has two WireGuard backends behind networking.wireguard.interfaces.
# On a systemd-networkd host (networking.useNetworkd; neither end is one
# today) the networkd one is the default, and it refuses
# generatePrivateKeyFile at evaluation ("cannot be used with networkd"): the
# key would have to exist before networkd starts. It refuses preSetup the
# same way, which is where this module checks the firewall before there is
# an interface. So this module turns the networkd backend off for WireGuard
# on any host it is enabled on, and both ends run the same scripted units:
#
#     wireguard-wg-mailroom-key.service    makes the key, once
#     wireguard-wg-mailroom.service        the interface and its address
#     wireguard-wg-mailroom-peer-<other end>.service   the peer, once its key
#                                                      is in settings.nix
#
# networkd leaves an interface it has no .network file for alone (the Hetzner
# module's unit matches en* only), and so does NetworkManager on broadcast: an
# interface it did not make is "unmanaged" in `nmcli device`, also after a
# restart of NetworkManager.
{
  cala-m-os,
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.calamoose.mailroomTunnel;
  settings = cala-m-os.broadcastProxy;
  net = cala-m-os.ip.tunnel;

  isProxy = cfg.role == "proxy";
  otherRole =
    if isProxy
    then "broadcast"
    else "proxy";
  ownKey = settings.publicKeys.${cfg.role};
  otherKey = settings.publicKeys.${otherRole};
  # What each end is called where an operator reads it.
  hostOf = {
    proxy = "the proxy (hosts/broadcast-proxy)";
    broadcast = "broadcast";
  };

  # Remote feeds: [{proto; port;}], empty when the proxy passes none on.
  feeds =
    map (port: {
      proto = "udp";
      inherit port;
    })
    settings.feedPorts.udp
    ++ map (port: {
      proto = "tcp";
      inherit port;
    })
    settings.feedPorts.tcp;
  hasFeeds = feeds != [];
  relays = isProxy && hasFeeds;
  feedsText = lib.concatMapStringsSep ", " (f: "${toString f.port}/${f.proto}") feeds;

  wg = cfg.interface;
  # The other end's tunnel address: the only address this host sends to
  # through the tunnel, and one it must never send to any other way.
  otherAddress = net.${otherRole};
  keyFile = "/var/lib/wireguard/mailroom.key";
  dashboard = "${net.broadcast} --dport ${toString cfg.dashboardPort}";

  # The account the proxy's daemon runs as (the mailroom flake's proxy module
  # makes it: a static system user, because Caddy joins its group). iptables
  # and nft both look the name up when the rule is loaded, and an unknown name
  # is an error there. What keeps that from ever costing the host its
  # firewall:
  #   - the rule that lets the user into the tunnel is only written when this
  #     configuration declares the user (a warning says so when it does not),
  #     and a declared user is there before either firewall loads: NixOS
  #     makes the accounts in the activation script, before any unit starts,
  #     at boot and at a switch;
  #   - iptables: should the name still not resolve (with userborn or
  #     systemd-sysusers the firewall may start before the accounts exist at
  #     a first boot), the script closes that one chain and carries on
  #     (fenceFunction): the firewall starts, nothing gets into the tunnel,
  #     and the next firewall reload, or boot, puts it right;
  #   - nftables has no such second line: nft refuses a ruleset whole when it
  #     cannot resolve a name in it (at a reload the loaded one stays; at boot
  #     there is none). nftables.service is ordered after sysinit.target,
  #     which userborn and systemd-sysusers both finish before, so the
  #     accounts are there when it loads.
  proxyUser = "mailroom-proxy";
  proxyUserDeclared = config.users.users ? ${proxyUser};

  nftables = config.networking.firewall.backend == "nftables";
  ipv6 = config.networking.enableIPv6;

  # One part of a dotted IPv4 address, 0 to 255 and without a leading zero.
  # Anything else is a host name to wg, which it then tries to resolve, with
  # WG_ENDPOINT_RESOLUTION_RETRIES=infinity. In nixpkgs' ordinary peer unit
  # that holds up a switch and the boot for as long as no resolver answers, so
  # an endpoint that is a name gets the refreshing one (peers, below), which
  # nothing waits for.
  octet = "(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])";
  isIPv4 = value: builtins.match "${octet}(\\.${octet}){3}" value != null;
  # A name that is looked up: letters in its last part, so that a mistyped
  # address is not taken for one.
  isName = value: builtins.match "([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\\.)+[a-zA-Z]([a-zA-Z0-9-]*[a-zA-Z0-9])?" value != null;

  # A WireGuard public key as `wg pubkey` prints it: 32 bytes in base64.
  isKey = key: builtins.match "[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=" key != null;

  # ---- The fence, iptables ---------------------------------------------------
  # nixpkgs' firewall builds its chain nixos-fw from nothing at every start and
  # reload, runs networking.firewall.extraCommands immediately before the chain's
  # final "refuse", and only then hooks the chain into INPUT; its stop script
  # (which also runs when a reload fails) unhooks it and leaves the host open.
  # Rules of this module inside nixos-fw would have to be inserted above the
  # interface-agnostic accepts (allowedTCPPorts and friends come first). They
  # would not stay on top (`nixos-firewall-tool open` inserts its accept as
  # the chain's first rule), and they would go away with the chain: a stopped
  # or failed firewall would put every port of broadcast on the tunnel. So
  # the fence is chains of its own:
  #
  #     mailroom-tunnel-in     INPUT   -i wg-mailroom
  #     mailroom-tunnel-out    OUTPUT  -o wg-mailroom     (proxy only)
  #     mailroom-tunnel-fwd    FORWARD -i and -o wg-mailroom; on a proxy that
  #                            passes feeds on, all of FORWARD
  #
  # each jumped to from the FIRST rule of its built-in chain, so a packet on
  # the tunnel is decided there, before nixos-fw and whatever else is in that
  # chain, and no packet to or from this host itself on another interface ever
  # enters one of them: the fence cannot take SSH on the LAN (or anything
  # else) away.
  # Two more first rules (IPv4 only) keep the other end's tunnel address off
  # every other interface, for the time the tunnel interface does not exist
  # (header, "What crosses it"):
  #
  #     OUTPUT  ! -o wg-mailroom -d <other end>/32  REJECT
  #     INPUT   ! -i wg-mailroom -s <other end>/32  DROP
  #
  # They match no packet on the tunnel and no packet to or from any other
  # address, so they cannot take anything else away either. They are verdicts
  # in the built-in chain itself, not jumps: a jump into mailroom-tunnel-out
  # would let the proxy's daemon out on the default route.
  # "First" is where a rule is put when it is added. nixpkgs' firewall and
  # NAT modules only ever append to the built-in chains, so it stays first on
  # these two hosts. A tool that inserts rules of its own at the top later
  # (Docker does, in FORWARD) would be asked before the fence; neither host
  # runs one, and a host that gets one needs this looked at again.
  #
  # extraCommands rebuilds them at every firewall start and reload:
  #   - a chain's rules are replaced in ONE commit (iptables-restore --noflush
  #     with the chain declared: the kernel swaps old for new). The chain is
  #     never empty or half-built, and running this twice gives the same
  #     chain: nothing is appended to what the last run left.
  #   - rules the kernel or iptables refuses change nothing, and the chain is
  #     then replaced by a single DROP: nothing crosses there until a later
  #     run succeeds. The reason is on the unit's log (journalctl -u firewall).
  #   - the first rules (jumps and the two address rules) are only added when
  #     they are missing, and never removed.
  #   - no step can end the firewall's own script (it runs under `sh -e`, and a
  #     firewall that stops half-way is an open host).
  # Nothing is undone in extraStopCommands, on purpose: the fence does not
  # depend on nixos-fw, so it keeps standing while the firewall is stopped or
  # after a reload that failed. (A host that drops this module keeps the three
  # chains and the two address rules until its next boot; they name an
  # interface that is gone and an address nothing else uses.)
  # The last piece is on the interface: wireguard-wg-mailroom.service refuses
  # to create it while one of the first rules is missing (fenceCheck), so
  # there is no tunnel without its fence, for example after a boot in which
  # the firewall failed.
  # The unit is then failed, with the missing rule in its log, and stays
  # failed: a firewall that did not start is a matter for a person. Once the
  # firewall is back, `systemctl start wireguard-wg-mailroom.target` brings the
  # tunnel up, and every switch and every boot does that by itself.
  # There is no Restart= on the unit, on purpose. Measured in a VM: nixpkgs
  # makes the peer unit both wanted by and requiring the interface unit, so
  # systemd starts it "retroactively" the moment the interface unit enters its
  # restart delay, that start asks for the interface at once, and the delay is
  # skipped. Three failed starts within seconds, then start-limit-hit.
  fenceFunction = ''
    # ---- mailroom-tunnel: the fence around ${wg} (modules/mailroom-tunnel) ----
    # mailroom_tunnel_chain <iptables|ip6tables> <chain>
    # replaces <chain> by the rules on stdin in one commit, or by a single DROP
    # when they are refused. It never fails.
    mailroom_tunnel_chain() {
      local ipt="$1" chain="$2" rules
      rules=$(cat)
      if ! printf '*filter\n:%s - [0:0]\n%s\nCOMMIT\n' "$chain" "$rules" | "$ipt-restore" -w --noflush; then
        echo "mailroom-tunnel: $ipt refused the rules of $chain: the chain drops everything until a firewall reload succeeds" >&2
        printf '*filter\n:%s - [0:0]\n-A %s -j DROP\nCOMMIT\n' "$chain" "$chain" | "$ipt-restore" -w --noflush ||
          echo "mailroom-tunnel: $ipt could not close $chain either" >&2
      fi
    }
    # mailroom_tunnel_hook <iptables|ip6tables> <built-in chain> <rule>...
    # makes <rule> the first rule of the built-in chain, unless the chain has
    # it already (anywhere: it was first when it was added). It never fails.
    mailroom_tunnel_hook() {
      local ipt="$1" builtin="$2"
      shift 2
      "$ipt" -w -C "$builtin" "$@" 2>/dev/null ||
        "$ipt" -w -I "$builtin" 1 "$@" ||
        echo "mailroom-tunnel: $ipt could not add to $builtin: $*" >&2
    }
  '';

  # ---- Remote feeds, on the proxy --------------------------------------------
  # Two chains in the nat table, rebuilt like the fence's (one commit each):
  #
  #     mailroom-feeds-to      PREROUTING   a feed for this box goes to broadcast
  #     mailroom-feeds-from    POSTROUTING  and gets its sender's address there
  #
  # Neither decides what may pass: mailroom-tunnel-fwd does. When one of them
  # is refused or missing, remote feeds do not work and nothing else changes:
  # without the first a feed ends on this box, where nothing listens, and
  # without the second WireGuard on broadcast drops it for its source address.
  # --persistent is what ties a sender to one address, whatever port it uses.
  feedRules = ''
    # ---- mailroom-tunnel: remote feeds (${feedsText}) go on to broadcast ----
    if ! iptables-restore -w --noflush <<'EOF'
    *nat
    :mailroom-feeds-to - [0:0]
    :mailroom-feeds-from - [0:0]
    ${lib.concatMapStringsSep "\n" (f: "-A mailroom-feeds-to -p ${f.proto} --dport ${toString f.port} -j DNAT --to-destination ${net.broadcast}") feeds}
    -A mailroom-feeds-from -m conntrack --ctstate DNAT -j SNAT --to-source ${net.senders.first}-${net.senders.last} --persistent
    COMMIT
    EOF
    then
      echo "mailroom-tunnel: iptables refused the rules for remote feeds: no feed is passed on until a firewall reload succeeds" >&2
    fi
    for hook in \
      "PREROUTING ! -i ${wg} -m addrtype --dst-type LOCAL -j mailroom-feeds-to" \
      "POSTROUTING -o ${wg} -j mailroom-feeds-from"; do
      # shellcheck disable=SC2086 # the words of a rule
      iptables -w -t nat -C $hook 2>/dev/null ||
        iptables -w -t nat -A $hook ||
        echo "mailroom-tunnel: iptables could not add to nat: $hook" >&2
    done
  '';
  # One call of mailroom_tunnel_chain. `rules` is iptables-restore text, whose
  # lines must start in the first column (its "#" lines are comments, and stay
  # in the script).
  fenceChain = ipt: chain: rules:
    "mailroom_tunnel_chain ${ipt} ${chain} <<'EOF'\n"
    + rules
    + "EOF\n";
  # One call of mailroom_tunnel_hook. A hook is a list: the built-in chain,
  # then the rule's words.
  fenceHook = ipt: hook: "mailroom_tunnel_hook ${ipt} ${lib.escapeShellArgs hook}\n";

  chainIn = "mailroom-tunnel-in";
  chainOut = "mailroom-tunnel-out";
  chainFwd = "mailroom-tunnel-fwd";

  # In over the tunnel, IPv4.
  v4In =
    (
      if isProxy
      then ''
        # Answers to the connections the proxy's daemon opened (the chain
        # ${chainOut} decides which those are), and ICMP errors about them.
      ''
      else ''
        # The later packets of the connections the next rule let in, and ICMP
        # errors about them. WireGuard itself only hands over packets whose
        # source is the proxy's address (the peer's allowed-ips).
      ''
    )
    + ''
      -A ${chainIn} -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    ''
    + lib.optionalString (!isProxy) ''
      # The one thing the proxy may open: mailroom's dashboard. Accepted here,
      # so it does not depend on the dashboard's own openFirewall; mailroomd
      # then asks for the proxy token on every request.
      -A ${chainIn} -p tcp -s ${net.proxy} -d ${dashboard} -j ACCEPT
    ''
    + lib.optionalString (!isProxy && hasFeeds) ''
      # Remote feeds, from the addresses the proxy gives their senders. mailroom
      # asks each for the ingest's password.
      ${lib.concatMapStringsSep "\n" (f: "-A ${chainIn} -p ${f.proto} -s ${net.senders.subnet} -d ${net.broadcast} --dport ${toString f.port} -j ACCEPT") feeds}
    ''
    + (
      if isProxy
      then ''
        # Everything else: nothing on broadcast has a reason to open a
        # connection to this server through the tunnel.
      ''
      else ''
        # Everything else, whatever the host's firewall has open: sshd, the
        # other ingests, the obs-websocket gateway, multichat, chat-cards, ping.
      ''
    )
    + ''
      -A ${chainIn} -j DROP
    '';

  # Out into the tunnel, IPv4, on the proxy.
  v4Out =
    ''
      # The later packets of the connections the next rule let out. Matched by
      # their state and not by their owner: a socket the daemon has closed
      # belongs to nobody while its last packets are still on the way.
      -A ${chainOut} -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    ''
    + lib.optionalString proxyUserDeclared ''
      # A new connection to the dashboard, from a socket of ${proxyUser}:
      # the proxy's daemon and nothing else on this server.
      -A ${chainOut} -p tcp -d ${dashboard} -m conntrack --ctstate NEW -m owner --uid-owner ${proxyUser} -j ACCEPT
    ''
    + ''
      # Everything else any process here sends towards broadcast, root's
      # included. REJECT, not DROP: the caller gets its error at once.
      -A ${chainOut} -j REJECT --reject-with icmp-admin-prohibited
    '';

  # Through this host, either family. broadcast does not forward
  # (net.ipv4.ip_forward is off); this keeps the tunnel shut as a route when a
  # module turns forwarding on for something else.
  fwd = ''
    # Nothing is routed into the tunnel or out of it: it is no way into the
    # network behind either end.
    -A ${chainFwd} -j DROP
  '';
  # On a proxy that passes feeds on, forwarding is on, for the whole host: this
  # chain then takes everything that is forwarded, whatever its interfaces.
  # Only what mailroom-feeds-to redirected is let in (ctstate DNAT), so a
  # machine beside the proxy cannot use it as a route to broadcast's address.
  fwdFeeds = ''
    # The later packets of a feed, and broadcast's answers.
    -A ${chainFwd} -o ${wg} -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    -A ${chainFwd} -i ${wg} -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    # A new feed, to one of broadcast's ingests.
    ${lib.concatMapStringsSep "\n" (f: "-A ${chainFwd} ! -i ${wg} -o ${wg} -p ${f.proto} -d ${net.broadcast} --dport ${toString f.port} -m conntrack --ctstate DNAT -j ACCEPT") feeds}
    # Nothing else is routed through this host.
    -A ${chainFwd} -j DROP
  '';

  # IPv6. The tunnel has no IPv6 address and WireGuard hands no IPv6 packet
  # over (the peer's allowed-ips is one IPv4 address); these say so in the
  # firewall as well.
  v6In = ''
    # The tunnel carries no IPv6.
    -A ${chainIn} -j DROP
  '';
  v6Out = ''
    # The tunnel carries no IPv6.
    -A ${chainOut} -j REJECT --reject-with icmp6-adm-prohibited
  '';

  # The chains of this end, with their rules per family, and the first rules
  # of the built-in chains (`fenceHooks`): the jumps into those chains, for
  # packets on the tunnel, and the two rules that keep the other end's
  # address off every other interface. The firewall script (iptablesFence)
  # and the interface's check (fenceCheck) are both made from these lists, so
  # the check asks for exactly the rules the script adds.
  fenceChains =
    [
      {
        name = chainIn;
        jumps = [["INPUT" "-i" wg]];
        rules = {
          iptables = v4In;
          ip6tables = v6In;
        };
      }
    ]
    ++ lib.optional isProxy {
      name = chainOut;
      jumps = [["OUTPUT" "-o" wg]];
      rules = {
        iptables = v4Out;
        ip6tables = v6Out;
      };
    }
    ++ [
      {
        name = chainFwd;
        jumps =
          if relays
          then [["FORWARD"]]
          else [["FORWARD" "-i" wg] ["FORWARD" "-o" wg]];
        rules = {
          iptables =
            if relays
            then fwdFeeds
            else fwd;
          ip6tables = fwd;
        };
      }
    ];
  # The other end's address has no IPv6 twin, so these are IPv4 only.
  # On broadcast the senders' range is treated the same: it lives in the tunnel.
  strayAddresses = ["${otherAddress}/32"] ++ lib.optional (!isProxy && hasFeeds) net.senders.subnet;
  strayHooks =
    lib.concatMap (address: [
      # Anything this host sends to the other end's address on another
      # interface (only possible while ${wg} does not exist, when the default
      # route would take it): refused here, at once, with an error to the
      # sender.
      ["OUTPUT" "!" "-o" wg "-d" address "-j" "REJECT" "--reject-with" "icmp-admin-prohibited"]
      # Anything that arrives on another interface claiming the other end's
      # address: not the other end.
      ["INPUT" "!" "-i" wg "-s" address "-j" "DROP"]
    ])
    strayAddresses;
  fenceHooks = ipt:
    lib.concatMap (
      chain: map (jump: jump ++ ["-j" chain.name]) chain.jumps
    )
    fenceChains
    ++ lib.optionals (ipt == "iptables") strayHooks;
  # ip6tables only where the host has IPv6 at all, as in nixpkgs' firewall.
  fenceFamilies = ["iptables"] ++ lib.optional ipv6 "ip6tables";

  # The chains first (a jump needs its chain), then the first rules.
  iptablesFence =
    fenceFunction
    + lib.concatMapStrings (
      ipt:
        lib.concatMapStrings (chain: fenceChain ipt chain.name chain.rules.${ipt}) fenceChains
        + lib.concatMapStrings (fenceHook ipt) (fenceHooks ipt)
    )
    fenceFamilies
    + lib.optionalString relays feedRules;

  # ---- The fence, nftables ---------------------------------------------------
  # The same decisions as a table of its own. Its chains hook in ahead of the
  # firewall's (priority filter - 10): a drop here is final, and what is
  # accepted here still goes through the firewall's own input chain, which
  # takes answers by itself and gets the dashboard rule through
  # extraInputRules (those are appended AFTER the firewall's interface-agnostic
  # accepts, so they can add an accept but could never fence anything in).
  # nixpkgs loads all tables in one transaction: a ruleset that is refused
  # changes nothing, and a reload never leaves a moment without the table.
  # Unlike the iptables chains the table goes when nftables.service is
  # stopped, so the interface is tied to that unit (below). That takes the
  # rules for the other end's address away with it: while nftables.service is
  # stopped, the host has no firewall at all and the proxy's daemon dials
  # 10.3.10.2 on the default route. Stopping it is a person's act, and
  # neither host runs nftables today.
  nftTable = "mailroom-tunnel";
  nftDashboard = "ip daddr ${net.broadcast} tcp dport ${toString cfg.dashboardPort}";
  # The lines of the table, with the reason for each rule as a comment in the
  # ruleset file itself (nixpkgs writes it to the store; `nft list table inet
  # mailroom-tunnel` shows the rules and their counters, without comments).
  nftFence = lib.concatStringsSep "\n" (
    [
      "chain input {"
      "  type filter hook input priority filter - 10; policy accept;"
      "  # The other end's address on any other interface: not the other end."
      "  iifname != \"${wg}\" ip saddr ${otherAddress} counter drop"
      "  # Not the tunnel: none of this table's business. On to the firewall's"
      "  # own chain, which decides."
      "  iifname != \"${wg}\" accept"
    ]
    ++ (
      if isProxy
      then [
        "  # Answers to the connections the proxy's daemon opened (the chain output"
        "  # decides which those are), and ICMP errors about them."
      ]
      else [
        "  # The later packets of the connections the next rule let in, and ICMP"
        "  # errors about them."
      ]
    )
    ++ ["  ct state established,related accept"]
    ++ lib.optionals (!isProxy) [
      "  # The one thing the proxy may open: mailroom's dashboard."
      "  ip saddr ${net.proxy} ${nftDashboard} accept"
    ]
    ++ [
      "  # Everything else that arrives over the tunnel, whatever the host's"
      "  # firewall has open, and all IPv6. Final: no later chain is asked."
      "  counter drop"
      "}"
    ]
    ++ [
      "chain output {"
      "  type filter hook output priority filter - 10; policy accept;"
      "  # The other end's address on any other interface (only while ${wg} does"
      "  # not exist, when the default route would take it): refused at once."
      "  oifname != \"${wg}\" ip daddr ${otherAddress} counter reject with icmpx type admin-prohibited"
    ]
    ++ lib.optionals isProxy (
      [
        "  # Not into the tunnel: none of this table's business."
        "  oifname != \"${wg}\" accept"
        "  # The later packets of the connections the next rule let out (by state,"
        "  # not by owner: a closed socket's last packets belong to nobody)."
        "  ct state established,related accept"
      ]
      ++ lib.optionals proxyUserDeclared [
        "  # A new connection to the dashboard, from a socket of ${proxyUser}:"
        "  # the proxy's daemon and nothing else on this server."
        "  ${nftDashboard} ct state new meta skuid \"${proxyUser}\" accept"
      ]
      ++ [
        "  # Everything else any process here sends towards broadcast, root's"
        "  # included, and all IPv6. reject, not drop: the caller gets its error"
        "  # at once."
        "  counter reject with icmpx type admin-prohibited"
      ]
    )
    ++ ["}"]
    ++ [
      "chain forward {"
      "  type filter hook forward priority filter - 10; policy accept;"
      "  # Nothing is routed into the tunnel or out of it: it is no way into the"
      "  # network behind either end."
      "  iifname \"${wg}\" counter drop"
      "  oifname \"${wg}\" counter drop"
      "}"
      ""
    ]
  );

  # ---- No interface without its fence ----------------------------------------
  # Runs in wireguard-wg-mailroom.service before the interface is created
  # (preSetup). On a healthy system the first rules are there by then: at boot the
  # firewall is ordered before every network unit, and at a switch it is
  # reloaded before new units are started. A missing one means the firewall
  # did not get as far as this module's rules; the unit then fails and says
  # which one is missing.
  fenceCheck =
    ''
      mailroom_tunnel_unfenced() {
        echo "mailroom-tunnel: not creating ${wg}: its firewall rules are not in place ($1)" >&2
        exit 1
      }
    ''
    + (
      if nftables
      then ''
        ${pkgs.nftables}/bin/nft list table inet ${nftTable} >/dev/null 2>&1 ||
          mailroom_tunnel_unfenced "no table inet ${nftTable}; systemctl status nftables"
      ''
      else
        lib.concatMapStrings (
          ipt:
            lib.concatMapStrings (hook: let
              rule = lib.escapeShellArgs hook;
            in ''
              ${config.networking.firewall.package}/bin/${ipt} -w -C ${rule} 2>/dev/null ||
                mailroom_tunnel_unfenced ${lib.escapeShellArg "${ipt} has no ${lib.concatStringsSep " " hook}; systemctl status firewall"}
            '')
            (fenceHooks ipt)
        )
        fenceFamilies
    );

  # ---- mailroom-tunnel-key ---------------------------------------------------
  tunnelKey = pkgs.writeShellApplication {
    name = "mailroom-tunnel-key";
    runtimeInputs = [pkgs.coreutils pkgs.wireguard-tools];
    text = ''
      # mailroom-tunnel-key: this box's WireGuard public key on stdout (alone,
      # so it can be piped or pasted), and what to do with it on stderr.
      if [ "$(id -u)" -ne 0 ]; then
        exec sudo -- "$0" "$@"
      fi

      key_file=${lib.escapeShellArg keyFile}
      # What settings.nix held for this end when this system was built.
      committed=${lib.escapeShellArg (
        if ownKey == null
        then ""
        else ownKey
      )}

      if [ ! -s "$key_file" ]; then
        echo "mailroom-tunnel-key: no private key yet: $key_file is missing or empty." >&2
        echo "  sudo systemctl restart wireguard-${wg}-key    makes one (and restarts the tunnel);" >&2
        echo "  systemctl status wireguard-${wg}-key          says why there is none" >&2
        exit 1
      fi
      if ! public=$(wg pubkey <"$key_file"); then
        echo "mailroom-tunnel-key: $key_file does not hold a WireGuard key" >&2
        exit 1
      fi
      printf '%s\n' "$public"

      {
        echo
        echo "That line is the public key of this box, the ${cfg.role} end of the tunnel"
        echo "(${wg}, ${net.${cfg.role}}). It is no secret; the private key stays in $key_file."
        echo
        if [ "$committed" = "$public" ]; then
          echo "The settings.nix this system was built from has it (broadcastProxy.publicKeys.${cfg.role}):"
          echo "nothing to do for this end."
        else
          if [ -z "$committed" ]; then
            echo "The settings.nix this system was built from has no key for this end. Set"
          else
            echo "The settings.nix this system was built from has ANOTHER key for this end"
            echo "($committed): this box made a new one since"
            echo "(a reinstall, or the key file was removed). Replace it:"
          fi
          echo "  broadcastProxy.publicKeys.${cfg.role} = \"$public\";"
          ${lib.optionalString isProxy ''
        echo "(broadcastProxy.endpoint${lib.optionalString (settings.endpoint != null) ", ${settings.endpoint} today,"} is where broadcast dials: it must lead to this box.)"
      ''}
          echo "commit, and deploy BOTH hosts, ${hostOf.proxy} and ${hostOf.broadcast}:"
          echo "each end only talks to the key the other was built with."
        fi
        echo
        ${
        if otherKey == null
        then ''
          echo "This system was built without the other end's key (broadcastProxy.publicKeys.${otherRole}"
          echo "is null): ${wg} is up without a peer, and nothing can cross it."
        ''
        else ''
          echo "This system was built with the other end's key. Once both ends are: sudo wg show ${wg}"
          echo "shows a \"latest handshake\" on each."
        ''
      }
      } >&2
    '';
  };

  # ---- mailroom-feeds --------------------------------------------------------
  # Who sends what right now, out of the kernel's connection table.
  feedList = pkgs.writeShellApplication {
    name = "mailroom-feeds";
    runtimeInputs = [pkgs.conntrack-tools pkgs.gawk];
    text = ''
      # mailroom-feeds: the remote feeds that pass through this box, one line
      # each: the sender's real address, the port, and the address broadcast
      # (its dashboard, its lockouts) knows the sender by.
      if [ "$(id -u)" -ne 0 ]; then
        exec sudo -- "$0" "$@"
      fi
      printf '%-22s %-10s %s\n' "SENDER" "PORT" "ON BROADCAST"
      for proto in udp tcp; do
        conntrack -L -p "$proto" --dst-nat ${net.broadcast} 2>/dev/null || true
      done | awk '{
        n = 0
        for (i = 1; i <= NF; i++) {
          split($i, kv, "=")
          if (kv[1] == "src" || kv[1] == "dst" || kv[1] == "sport" || kv[1] == "dport") v[++n] = kv[2]
        }
        # the original direction (1-4: src dst sport dport), then the answers (5-8)
        printf "%-22s %-10s %s\n", v[1] ":" v[3], v[4] "/" $1, v[6]
      }'
    '';
  };
in {
  options.calamoose.mailroomTunnel = {
    enable = lib.mkEnableOption ''
      this host's end of the WireGuard tunnel between the broadcast proxy and
      broadcast, with the firewall rules that let nothing cross it but the
      proxy's requests to mailroom's dashboard and the remote feeds of
      `broadcastProxy.feedPorts`'';

    role = lib.mkOption {
      type = lib.types.enum ["proxy" "broadcast"];
      example = "broadcast";
      description = ''
        Which end this host is. "proxy" is the public server: it takes
        `ip.tunnel.proxy`, listens on `broadcastProxy.port` (opened in the
        firewall), and only its user `mailroom-proxy` may send into the tunnel;
        what arrives on `broadcastProxy.feedPorts` it passes on to broadcast.
        "broadcast" is the stream box: it takes `ip.tunnel.broadcast`, dials
        `broadcastProxy.endpoint`, and lets the proxy reach `dashboardPort` and
        the feed ports, nothing else. No default: a host that enables the tunnel says which.
      '';
    };

    interface = lib.mkOption {
      type = lib.types.strMatching "[a-zA-Z0-9_-]{1,15}";
      default = "wg-mailroom";
      description = ''
        Name of the WireGuard interface (15 characters at most, the kernel's
        limit). The unit names follow it (`wireguard-<interface>.service`), and
        so do the firewall rules, which match packets by this name.
      '';
    };

    dashboardPort = lib.mkOption {
      type = lib.types.port;
      default = 8740;
      readOnly = true;
      description = ''
        The one port the proxy itself may reach through the tunnel: mailroom's
        dashboard and API on broadcast. Read-only, because both ends are built from it
        and have to agree: broadcast's firewall admits it, the proxy's lets its
        daemon out to it, and the proxy's upstream URL names it. modules/mailroom
        asserts that `services.mailroom.api.port` is this number. To move the
        dashboard, change the default here and deploy both hosts.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.networking.firewall.enable;
        message = "calamoose.mailroomTunnel needs networking.firewall.enable: the interface ${wg} is only created behind this module's firewall rules, and they are installed by the firewall.";
      }
      {
        assertion = config.networking.firewall.backend != "firewalld";
        message = "calamoose.mailroomTunnel has rules for the iptables and the nftables firewall, not for firewalld (networking.firewall.backend).";
      }
      {
        assertion = isProxy || otherKey == null || settings.endpoint != null;
        message = "settings.nix: broadcastProxy.endpoint must be set once broadcastProxy.publicKeys.proxy is. broadcast is the end that dials, and has nothing to dial without the proxy's public name or IPv4.";
      }
      {
        assertion = settings.endpoint == null || isIPv4 settings.endpoint || isName settings.endpoint;
        message = "settings.nix: broadcastProxy.endpoint (${toString settings.endpoint}) must be the proxy's public host name, or its public IPv4 address (four numbers from 0 to 255 without leading zeros), without a port (that is broadcastProxy.port).";
      }
      {
        assertion = !hasFeeds || !nftables;
        message = "calamoose.mailroomTunnel passes remote feeds on (settings.nix, broadcastProxy.feedPorts) with the iptables firewall only; this host uses nftables (networking.firewall.backend).";
      }
      {
        assertion = !relays || lib.intersectLists settings.feedPorts.tcp config.networking.firewall.allowedTCPPorts ++ lib.intersectLists settings.feedPorts.udp config.networking.firewall.allowedUDPPorts == [];
        message = "settings.nix: broadcastProxy.feedPorts names a port that this host, the proxy, serves itself: it would go to broadcast and never reach the service here.";
      }
      {
        assertion = lib.all (key: key == null || isKey key) (lib.attrValues settings.publicKeys);
        message = "settings.nix: broadcastProxy.publicKeys must each be null or a WireGuard public key as `sudo mailroom-tunnel-key` prints it (44 characters of base64).";
      }
      {
        assertion = settings.publicKeys.proxy == null || settings.publicKeys.proxy != settings.publicKeys.broadcast;
        message = "settings.nix: broadcastProxy.publicKeys.proxy and .broadcast are the same key. Each box has its own; run `sudo mailroom-tunnel-key` on both.";
      }
    ];

    warnings =
      lib.optional (isProxy && !proxyUserDeclared)
      "calamoose.mailroomTunnel: this host has no user \"${proxyUser}\" (the mailroom flake's proxy module makes it), so no process may open a connection into the tunnel. Enable services.mailroom-proxy, or the tunnel carries nothing.";

    # Both ends on the scripted units (header, "Why the scripted WireGuard
    # units"). This is host-wide: a host that enables the tunnel has no
    # networkd-made WireGuard interface. None of the two has another one.
    networking.wireguard.useNetworkd = false;

    networking.wireguard.interfaces.${wg} = {
      ips = ["${net.${cfg.role}}/${toString net.prefixLength}"];
      privateKeyFile = keyFile;
      generatePrivateKeyFile = true;
      # Only the proxy listens on a known port; broadcast dials from whatever
      # port the kernel gives it, through the router's NAT.
      listenPort = lib.mkIf isProxy settings.port;
      preSetup = fenceCheck;
      # An endpoint that is a name: a unit of its own sets it, and again every
      # five minutes, so that the tunnel follows a new address (and waits for
      # a resolver without anything waiting for it).
      dynamicEndpointRefreshSeconds =
        lib.mkIf (!isProxy && settings.endpoint != null && !isIPv4 settings.endpoint)
        (lib.mkDefault 300);
      # No peer until the other end's key is known: the interface exists and
      # has its address, and WireGuard drops everything for want of a peer.
      # allowedIPs is the other end's address (on broadcast also the senders'
      # range): WireGuard accepts no packet from the peer under another source
      # and sends it no other destination, and that is all it makes routes for.
      peers =
        if isProxy
        then
          lib.optional (otherKey != null) {
            name = "broadcast";
            publicKey = otherKey;
            allowedIPs = ["${net.broadcast}/32"];
            # No endpoint: the proxy learns where broadcast is from the
            # packets it receives (a home line's address changes).
          }
        else
          lib.optional (otherKey != null && settings.endpoint != null) {
            name = "proxy";
            publicKey = otherKey;
            # The proxy, and the addresses it gives the senders of feeds.
            allowedIPs = ["${net.proxy}/32"] ++ lib.optional hasFeeds net.senders.subnet;
            endpoint = "${settings.endpoint}:${toString settings.port}";
            dynamicEndpointRefreshRestartSeconds = 10;
            # broadcast never speaks first inside the tunnel (it only
            # answers), and the router forgets an idle UDP mapping within a
            # minute or so: without this the proxy could not reach it. It is
            # also what brings the tunnel back after either end restarted.
            persistentKeepalive = 25;
          };
    };

    # nixpkgs' key unit writes the key once and leaves any file that exists
    # alone. An EMPTY file is a power cut right after that write: nothing can
    # use it and nothing would replace it, on a box nobody is at. It is removed
    # here, so the unit's own script makes a key again (the care
    # modules/mailroom takes of the secrets it generates). A file that holds
    # something is never touched.
    systemd.services."wireguard-${wg}-key".preStart = ''
      if [ -e ${lib.escapeShellArg keyFile} ] && [ ! -s ${lib.escapeShellArg keyFile} ]; then
        echo "mailroom-tunnel: ${keyFile} is empty: removing it, so that a key is generated" >&2
        rm -f ${lib.escapeShellArg keyFile}
      fi
    '';

    # The nftables table is gone when nftables.service is stopped, and was
    # never there when its start failed: no interface without it. (The
    # iptables chains outlive firewall.service, and that unit is ordered
    # before every network unit already, so nothing is added for it.)
    systemd.services."wireguard-${wg}" = lib.mkIf nftables {
      requires = ["nftables.service"];
      after = ["nftables.service"];
      partOf = ["nftables.service"];
    };

    networking.firewall = lib.mkMerge [
      {
        # WireGuard's own packets, on the end that listens. broadcast needs
        # nothing opened: it dials, and the answers are an established flow.
        allowedUDPPorts = lib.mkIf isProxy [settings.port];
      }
      (lib.mkIf (!nftables) {
        extraCommands = iptablesFence;
      })
      (lib.mkIf (nftables && !isProxy) {
        # The firewall's own input chain still sees what the table above
        # accepted; this is its accept for the dashboard on the tunnel.
        extraInputRules = ''
          iifname "${wg}" ip saddr ${net.proxy} ${nftDashboard} accept
        '';
      })
    ];

    networking.nftables = lib.mkIf nftables {
      tables.${nftTable} = {
        family = "inet";
        content = nftFence;
      };
      # nixpkgs checks the ruleset at build time, in a sandbox that has no
      # such user: give the check a number in the name's place.
      preCheckRuleset = lib.mkIf (isProxy && proxyUserDeclared) ''
        sed -i 's/meta skuid "${proxyUser}"/meta skuid 65534/' ruleset.conf
      '';
    };

    # A proxy that passes feeds on is a router for them (the fence's forward
    # chain: and for nothing else). IPv4 only.
    boot.kernel.sysctl = lib.mkIf relays {"net.ipv4.ip_forward" = 1;};

    environment.systemPackages = [tunnelKey] ++ lib.optional relays feedList;
  };
}
