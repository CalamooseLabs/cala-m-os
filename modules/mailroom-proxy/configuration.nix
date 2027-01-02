# mailroom-proxy — the public sign-in gateway in front of broadcast's mailroom
# dashboard: everything that runs on the broadcast proxy for it
# (hosts/broadcast-proxy enrols this module, and its header is the runbook:
# the install, the bring-up in order, day to day, rotating).
#
#   browser ──https──> Caddy ──unix socket──> mailroom-proxyd ──WireGuard──> mailroomd
#            (443)               (this box)                (wg-mailroom)    (broadcast, 10.3.10.2:8740)
#
# The gateway itself is the mailroom flake's (inputs.mailroom.nixosModules.proxy,
# services.mailroom-proxy; its option reference is nix/proxy-module in that
# repository). This file is the site's part: the public name and the upstream
# address from settings.nix, this end of the tunnel, Caddy's account e-mail,
# the sites for every other name, the firewall's cap on the connections one
# address holds to Caddy, and two checks at build time (the Caddyfile, the
# cap).
#
# ── What runs here ──────────────────────────────────────────────────────────
#   caddy.service             ends https for broadcastProxy.domain (the
#                             certificate is Let's Encrypt's, got and renewed
#                             by Caddy itself) and redirects http for that
#                             name. A request under any other name gets no
#                             answer (below, "Other names"). HTTP/1.1
#                             and HTTP/2 only: the mailroom module turns
#                             HTTP/3 off for Caddy as a whole, so 443/udp
#                             stays closed. The same module turns Caddy's
#                             admin API off (below, "Caddy"), so a changed
#                             Caddyfile restarts it.
#   mailroom-proxy.service    mailroom-proxyd: the sign-in page, the accounts,
#                             sessions, locks and logs, and the forwarding to
#                             the dashboard. User "mailroom-proxy".
#   wireguard-wg-mailroom.service   this end of the tunnel (10.3.10.1), with
#                             its fence (modules/mailroom-tunnel, role "proxy").
#
# ── The path of a request ───────────────────────────────────────────────────
#   1. The firewall lets one address hold 64 connections to Caddy's two
#      ports at a time and resets what comes beyond that (below, "One
#      address, 64 connections": why, and what it does not stop).
#      Caddy takes the connection and hands each request on over
#      /run/mailroom-proxy/http.sock. The socket is 0660 with the group
#      mailroom-proxy, and Caddy's user is in that group: no other user on
#      this box, and nothing on the network, can talk to the daemon and claim
#      a client address of its choosing. Caddy writes no access log for the
#      site (a query string can carry a one-time device link).
#   2. mailroom-proxyd answers only for the public name. Without a session a
#      request gets the sign-in page; a password is checked only after the
#      guard let the attempt through (wrong ones lock the address, the user
#      name or the browser for a while: the numbers are in the host's header).
#      With a session the request goes on to http://10.3.10.2:8740, with the
#      upstream token and the account's name added and the gateway's own
#      cookies taken out.
#   3. Where the daemon can connect to is closed twice. The unit's packets go
#      to loopback and to 10.3.10.2 and nowhere else (IPAddressDeny=any: no
#      host on the Internet, whatever the daemon is talked into), and the
#      tunnel's fence lets only this user open connections into the tunnel,
#      and only to tcp 8740.
#      Loopback is this box, so what listens on it counts. Today that is
#      sshd (keys only) and Caddy's two ports. Caddy's admin API would be one
#      more, and the mailroom module turns it off for that reason (below,
#      "Caddy").
#      What this does not close: a daemon that was taken over can still have
#      names looked up by the box's name service, a slow way to pass data
#      out, and can put what it knows into the answer to a request that came
#      in through Caddy. The filter keeps it from opening connections of its own; it
#      does not keep on the box what the daemon can read.
#   4. mailroomd on broadcast takes the upstream token from this box's tunnel
#      address alone (modules/mailroom, "From outside the LAN") and writes the
#      account's name into its own activity log.
#
# ── What is stored on this box ──────────────────────────────────────────────
# /var/lib/mailroom-proxy (0700, user mailroom-proxy), all of it written by
# the daemon and the CLI, none of it in a vault or in this repository:
#   users.json        the accounts: name, password hash (scrypt), admin or
#                     not, the authenticator secret where there is one
#   sessions.json     who is signed in (hashes of the session tokens): a
#                     restart of the daemon or of the box signs nobody out,
#                     as long as the daemon can write here (with a full
#                     disk it cannot: hosts/broadcast-proxy, "Day to day")
#   guard.json        the locks and failure counts
#   secret.key        signs the "known browser" cookies and the forms
#   upstream-token    what the gateway presents to mailroomd: a copy of
#                     /var/lib/mailroom-secrets/proxy-token on broadcast
#                     (`mailroom-proxy upstream-token` writes it)
#   log/              four logs as JSON lines, each with a size budget of its
#                     own (272 MB together), 90 days at most:
#                     security (sign-ins, sessions, locks, account changes),
#                     actions (what signed-in people changed), attempts
#                     (failed and refused sign-ins), requests (reads, per
#                     minute). The daemon also prints what it writes to the
#                     first two, and each failed sign-in, into the journal
#                     (journalctl -u mailroom-proxy), where the service user
#                     cannot rewrite it. Account changes and a new upstream
#                     token are NOT in that copy: the CLI makes them and
#                     appends its record (account.*, upstream.token, with
#                     who ran the command) to the security file alone. The
#                     journal's trace of one is sudo's line for the command
#                     (journalctl -t sudo).
# Beside it: /var/lib/caddy (the certificate and the Let's Encrypt account;
# Caddy gets both again by itself) and /var/lib/wireguard/mailroom.key (this
# end's private key; modules/mailroom-tunnel).
# Nothing here is backed up. A reinstall starts with no accounts, no logs, no
# upstream token and a new tunnel key: the bring-up in the host's header is
# done again from its first step.
#
# ── The CLI ─────────────────────────────────────────────────────────────────
# Accounts exist only through `mailroom-proxy`, over SSH on this box: the
# gateway has no web page that makes, removes or re-keys one. As hub it runs
# itself through sudo (the commands below are written with it):
#   sudo mailroom-proxy status                    what runs, whether broadcast
#                                                 answers and takes the token
#   sudo mailroom-proxy user add NAME [--admin] [--totp]
#   sudo mailroom-proxy user list | show NAME | passwd NAME | del NAME
#   sudo mailroom-proxy user disable NAME | enable NAME | admin NAME on|off
#   sudo mailroom-proxy user totp NAME on|off     the authenticator code
#   sudo mailroom-proxy user device NAME          a one-time link that makes a
#                                                 browser a known one
#   sudo mailroom-proxy sessions [NAME]           who is signed in, from where
#   sudo mailroom-proxy revoke NAME | --id ID | --all
#   sudo mailroom-proxy locks                     what the guard has locked
#   sudo mailroom-proxy unlock ADDRESS|NAME | --all
#   sudo mailroom-proxy log [--follow] [--user U] [--since 2h] [--stream S]
#   sudo mailroom-proxy upstream-token            reads the token from stdin
#   sudo mailroom-proxy rotate-key                forgets every known browser
# A password is typed at a prompt (twice), read from stdin (--password-stdin)
# or made by the CLI (--generate, shown once); it is never an argument.
# `mailroom-proxy <command> --help` has the rest.
#
# ── An account here is a full operator of the stream ────────────────────────
# mailroomd knows no roles for the stream. Whoever signs in here goes live and
# ends the show, changes scenes and destinations, reads the guests' keys and
# the obs-websocket password, and starts and stops plugins. "Admin" on the
# gateway adds three things:
#   - the gateway page's view of everybody's activity, sessions and locks;
#   - managing plugins on the dashboard (install, update, remove, their
#     settings and secrets: services.mailroom.plugins.proxyAdminOnly on
#     broadcast, mailroom's default);
#   - the OBS desktop: mouse and keyboard in OBS on broadcast, its scripts and
#     file dialogs included. A script in OBS runs programs as mailroom-obs,
#     and those reach every service on broadcast's loopback, the plugins' own
#     control endpoints among them: offered to a plain account, the desktop
#     would get round the rule for plugins. So mailroomd answers a plain
#     account 403 for it ("the OBS desktop is offered through the proxy to
#     admin accounts only") and the dashboard shows that account no link.
#     services.mailroom.api.proxyDesktop = false on broadcast takes the
#     desktop from the admins too. With the dashboard token on the LAN it
#     opens as before.
# So an account is given to people who would be handed the stream anyway, and
# the admin mark to people who are trusted with every service on broadcast.
# Root on this box (it holds the upstream token and makes admins) is as much
# as an admin.
{
  inputs,
  cala-m-os,
  config,
  options,
  lib,
  pkgs,
  ...
}: let
  # The tunnel (modules/mailroom-tunnel) is a module of its own, enrolled by
  # the host next to this one. Asked of `options`: a definition for an option
  # that no module declares fails the evaluation before any assertion is
  # read, and `config.calamoose ? …` here would be infinite recursion
  # (modules/mailroom guards its end the same way).
  hasTunnel = options.calamoose ? mailroomTunnel;

  # ---- The cap on connections per address ------------------------------------
  # The words of the firewall rule that lets one address hold only so many
  # connections to Caddy ("One address, 64 connections" below has the reasons
  # and the limits). They are data here because two things are made from
  # them, the firewall's commands and the build-time check of those commands,
  # and the two must not drift apart.
  #
  # Caddy's two ports: what the mailroom module opens for it (its
  # openFirewall, left on below).
  capPorts = [80 443];
  # The most connections one address holds to those ports, both together.
  capConnections = 64;
  # What "one address" is, as a prefix length: an IPv4 address by itself, and
  # for IPv6 a /64, which is what one subscriber's network is given.
  capMask = {
    iptables = 32;
    ip6tables = 64;
  };
  # ip6tables only where the host has IPv6 at all, as in nixpkgs' firewall.
  capFamilies = ["iptables"] ++ lib.optional config.networking.enableIPv6 "ip6tables";
  # The rule, as iptables' words after the chain: the SYN of a new connection
  # to one of the ports, from an address that has more than capConnections
  # open, is answered with a TCP reset. `connlimit` stands last on purpose:
  # only a packet that got past the words before it is counted.
  capRule = ipt: [
    "-p"
    "tcp"
    "-m"
    "multiport"
    "--dports"
    (lib.concatMapStringsSep "," toString capPorts)
    "--syn"
    "-m"
    "connlimit"
    "--connlimit-above"
    (toString capConnections)
    "--connlimit-mask"
    (toString capMask.${ipt})
    "-j"
    "REJECT"
    "--reject-with"
    "tcp-reset"
  ];
  # The command that puts the rule FIRST into the firewall's chain.
  capCommand = ipt: "${ipt} -w -I nixos-fw 1 ${lib.escapeShellArgs (capRule ipt)}";
  capPortsText = lib.concatMapStringsSep " and " toString capPorts;
  capCommands =
    ''
      # ---- mailroom-proxy: one address holds at most ${toString capConnections} connections to tcp ${capPortsText} (modules/mailroom-proxy) ----
    ''
    + lib.concatMapStrings (ipt: ''
      ${capCommand ipt} ||
        echo "mailroom-proxy: ${ipt} refused the cap on connections to tcp ${capPortsText}: one address can hold any number of them until a firewall reload succeeds" >&2
    '')
    capFamilies;

  # The cap is an iptables rule in nixpkgs' iptables firewall.
  iptablesFirewall = config.networking.firewall.enable && config.networking.firewall.backend == "iptables";
  # The script firewall.service runs at its start, the file the box will run:
  # the check reads the cap's commands in it. nixpkgs writes ExecStart as
  # "@<script> firewall-start".
  firewallStart = lib.removePrefix "@" (lib.head (lib.splitString " " config.systemd.services.firewall.serviceConfig.ExecStart));
in {
  imports = [inputs.mailroom.nixosModules.proxy];

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = hasTunnel;
          message = "modules/mailroom-proxy needs modules/mailroom-tunnel on this host (the gateway reaches broadcast's dashboard through that tunnel and no other way): add \"mailroom-tunnel\" next to \"mailroom-proxy\" in the profile's extra_user_modules in the host's configuration.nix.";
        }
      ];
    }

    (lib.optionalAttrs hasTunnel {
      # ---- This end of the tunnel --------------------------------------------
      # The proxy is the end that listens (broadcastProxy.port, opened by the
      # tunnel module). Its fence lets one user send into the tunnel, the
      # gateway's, and writes that rule only when this configuration has the
      # user: services.mailroom-proxy below makes it.
      calamoose.mailroomTunnel = {
        enable = true;
        role = "proxy";
      };

      # ---- The gateway ---------------------------------------------------------
      services.mailroom-proxy = {
        enable = true;
        # The public name: Caddy's virtual host and certificate, the only Host
        # the daemon answers for, and what its cookies belong to. broadcast
        # lists the same name in services.mailroom.api.allowedHosts
        # (modules/mailroom): the gateway passes the Host header on as typed.
        domain = cala-m-os.broadcastProxy.domain;
        # The dashboard on broadcast, through the tunnel. An address, not a
        # name: that is what gives the unit its egress filter (it may send to
        # loopback and to this address), and the daemon needs no DNS. The port
        # is the one port the tunnel lets through, taken from the tunnel
        # module so that the fence and this URL cannot disagree.
        upstream.url = "http://${cala-m-os.ip.tunnel.broadcast}:${toString config.calamoose.mailroomTunnel.dashboardPort}";
        # upstream.tokenFile stays the module's default,
        # /var/lib/mailroom-proxy/upstream-token: the place `mailroom-proxy
        # upstream-token` writes. caddy.enable and openFirewall stay on
        # (below), caddy.http3 off, and every limit at the daemon's default
        # (sessions, sign-in locks, logs: the host's header gives the ones an
        # operator meets).
      };

      # ---- Caddy -------------------------------------------------------------
      # The mailroom module declares what Caddy needs for the gateway: it turns
      # Caddy on, writes the virtual host for the domain (forwarding to the
      # daemon's socket, no access log), puts Caddy's user into the group
      # mailroom-proxy, in /etc/group and in caddy.service's
      # SupplementaryGroups, writes the global `servers` block (`protocols h1
      # h2`, which is HTTP/3 off) and turns Caddy's admin API off (next
      # comment).
      # Its own openFirewall (default on) opens 80/tcp, for Let's Encrypt's
      # challenge and the redirect, and 443/tcp. So of what
      # hosts/cala-web/sites sets for Caddy only two things are left for this
      # file: the e-mail and the build-time check. NOT services.caddy.openFirewall:
      # it would also open 443/udp, for an HTTP/3 this Caddy does not speak.
      # The e-mail is the Let's Encrypt account's, where expiry notices go.
      services.caddy.email = cala-m-os.globals.defaultEmail;

      # ---- Other names on this address ---------------------------------------
      # The gateway's site is the only one this Caddy serves, and Caddy
      # answers only for that name what the daemon answers. Left at that, a
      # request that arrives under another name still gets an answer, Caddy's
      # own (measured with Caddy 2.11.7 on this host's Caddyfile; mailroom's
      # docs/PROXY.md, "Other names on the same address"):
      #   - 443, the gateway's server name in the TLS handshake and another
      #     Host header: an empty 200 with `Server: Caddy`;
      #   - 80, whatever the name: a 308 to https:// and the name the request
      #     gave, with `Server: Caddy`.
      # Neither reaches the daemon or the dashboard. They are closed all the
      # same: every scanner of the address is told what listens here, and a
      # request with a made-up Host gets a 200 where nothing is served. The
      # mailroom module leaves this to the host, because a site for every
      # other name can clash with a site of another module on the same
      # Caddy. This Caddy has no other site, so the three sites of that guide
      # are declared here. logFormat = null on each: nixpkgs writes an access
      # log per site otherwise, and this box keeps none (the header, "The
      # path of a request").
      # Not changed by them: a server name Caddy has no certificate for
      # still fails in the TLS handshake, before any site; and Let's
      # Encrypt's HTTP challenge on port 80 is answered by Caddy before any
      # site as well (a test ACME server issued the certificate with these
      # three in place).
      services.caddy.virtualHosts = {
        # 443, a Host that is not the gateway's: the connection is closed
        # and nothing is answered (an HTTP/2 stream is reset). A site
        # address without a name is Caddy's site for every name that has
        # no site of its own.
        "https://" = {
          logFormat = null;
          extraConfig = "abort";
        };
        # 80, a name that is not the gateway's: the same, where Caddy
        # redirected to https:// and whatever name was asked for.
        "http://" = {
          logFormat = null;
          extraConfig = "abort";
        };
        # 80, the gateway's name: the redirect to https. Caddy makes one
        # for the name by itself, with the site above in place as well (a
        # 308 with `Server: Caddy`; measured). This site takes its place
        # so that the redirect carries no Server header, as the gateway's
        # own answers carry none; it is a 301.
        "http://${config.services.mailroom-proxy.domain}" = {
          logFormat = null;
          extraConfig = ''
            header -Server
            redir https://{host}{uri} permanent
          '';
        };
      };

      # Caddy's admin API is off. That is the mailroom module's setting and
      # not this file's: with services.mailroom-proxy.caddy.enable (its
      # default, left as it is above) the module writes `admin off` into
      # services.caddy.globalConfig and sets services.caddy.enableReload =
      # false. Neither is repeated here: a second `admin off` only puts the
      # line into the Caddyfile twice.
      # Why this box wants it off: left alone, Caddy listens for the API on
      # localhost:2019 without authentication, and whoever reaches it replaces
      # Caddy's whole configuration (POST /load). Loopback is the one place
      # besides broadcast that the gateway's unit may send to
      # (IPAddressAllow=localhost, the mailroom module's), and Caddy has no
      # such filter: a daemon that was taken over could have made Caddy
      # forward to any host on the Internet, which is the way out its own
      # filter closes, or serve /var/lib/caddy, the certificate's private key
      # included.
      # nixpkgs uses that API for one thing, `caddy reload` at a switch that
      # changed the Caddyfile, which is why the module turns the reload off
      # with it: such a switch restarts Caddy instead. The site is away for
      # the moment that takes and what was open as a stream is cut, as when
      # the daemon restarts; the certificate is on disk and is not asked for
      # again.
      # What this file adds is the check below: it fails the build when the
      # generated Caddyfile leaves the API on, whichever module was to turn
      # it off.
      # The mailroom module also fails the evaluation itself, with an
      # assertion each, when a host forces services.caddy.enableReload on or
      # writes an `admin` line of its own, other than `admin off`, into
      # services.caddy.globalConfig (or forces the module's line out of it);
      # the check below stays all the same, as the exact one of the two: the
      # assertion reads the option's text line by line, and the check reads
      # the built Caddyfile the way Caddy will.
      #
      # nixpkgs' Caddy module only formats the Caddyfile (`caddy fmt`), which
      # takes unknown directives and unbalanced braces. This runs `caddy
      # validate` on the generated file with the service's own binary, so a
      # virtual host this Caddy would refuse fails the build on devbox and
      # not the switch on a public box (where a Caddy that does not start is
      # a sign-in page nobody reaches). It loads the configuration without
      # starting it: no port is bound and no certificate is asked for. The
      # file is used as generated: the gateway's site writes no log file, so
      # there is no path to move for the sandbox (what the same check on
      # cala-web has its sed for), and a later change that adds one fails
      # here, where it is seen. HOME is where Caddy puts its data directory,
      # and the sandbox's does not exist: this Caddy (2.11) validates without
      # writing there, and one that starts to must not fail the build for it.
      # The second step reads the same file the way Caddy will (`caddy adapt`
      # prints the JSON it runs from) and wants the admin API off in it. The
      # line that does it is written in another repository: `admin off` is
      # one of the mailroom module's definitions of
      # services.caddy.globalConfig (the other is its `servers` block), and
      # they are joined with nixpkgs' own (the e-mail, the log level) into
      # the file's global block. What the header says about loopback rests
      # on that line, so this is where it is noticed when a later mailroom
      # no longer writes it, or when a definition in this flake replaces
      # the option (lib.mkForce): neither must reach the box unseen.
      system.checks = [
        (pkgs.runCommand "mailroom-proxy-caddyfile-validate" {
            nativeBuildInputs = [config.services.caddy.package pkgs.jq];
          } ''
            export HOME="$TMPDIR"
            caddy validate --adapter caddyfile --config ${config.services.caddy.configFile}
            if ! caddy adapt --adapter caddyfile --config ${config.services.caddy.configFile} |
              jq -e '.admin.disabled == true' > /dev/null; then
              echo "mailroom-proxy: the generated Caddyfile leaves Caddy's admin API on (the mailroom module, services.mailroom-proxy.caddy.enable, is to write \"admin off\" into services.caddy.globalConfig: modules/mailroom-proxy, \"Caddy\")" >&2
              exit 1
            fi
            touch "$out"
          '')
      ];
    })

    {
      # ---- One address, 64 connections ---------------------------------------
      # The firewall counts the connections each address has open to Caddy's
      # two ports, 80 and 443 together, and answers the SYN of a 65th with a
      # TCP reset. One address is an IPv4 address, or an IPv6 /64.
      #
      # Why. Nothing else on this box bounds them. A connection costs Caddy
      # memory for as long as its client keeps it, and the one that costs
      # most is a request whose body stops arriving: Caddy holds it until the
      # client goes (the daemon keeps none of them, and its answer does not
      # free Caddy's side; of 500 held for 400 s none was closed), at about
      # 110 kB each.
      # Measured with Caddy 2.11.4, the pinned one, on this host's Caddyfile
      # and behind this host's firewall, from ONE address and without an
      # account: 5000 such requests took Caddy from 52 MB to 616 MB (the small
      # server this was measured for had 1 GB; the Zima Board has 16). With the
      # rule the same address got 64 of them and 4936 resets, Caddy stood at
      # 59 MB, and the sign-in page answered another address as before.
      #
      # Why 64. The gateway lets one address have 56 requests in progress, 48
      # signed in and 8 not (its limits.connectionsPerAddress and
      # limits.anonymousPerAddress). Over HTTP/1.1 each of those is a
      # connection of its own; a browser on HTTP/2 carries them in one or two.
      # So the count is above what the gateway itself gives one address, the
      # people of a household or an office behind it included, and whoever is
      # slowed down meets the gateway's limits, with their pages and their
      # log records, before this one. A browser that does meet it gets no
      # page: it says that the connection was refused.
      #
      # How it is built. One rule per family, inserted as the FIRST rule of
      # nixos-fw: networking.firewall.extraCommands run after the chain's
      # accepts for the open ports, and a rule appended there is never asked
      # (measured: 100 of 100 connected). It matches the SYN of a new
      # connection to the two ports and nothing else. `connlimit` keeps, per
      # source address, the connections that came past the rule and are still
      # in the kernel's connection table, closed ones left out. A place is
      # free again soon after its connection has ended, not in the same
      # instant (measured: of 64 closed at once, 9 places were back for a
      # burst that followed at once, all 64 one second later). A burst of
      # refused SYNs leaves nothing behind (30000 within half a second from
      # an address at its 64: another address connected right after, and
      # the first had its 64 again once it had closed them). That the rule
      # stands before the chain's accept for loopback means connections from
      # this box to its own Caddy are counted like any other.
      # nixpkgs builds nixos-fw from nothing at every start and reload of the
      # firewall, so the insert cannot pile up (two reloads: one rule), and
      # there is nothing to undo in extraStopCommands. The rule is not in a
      # chain of its own that outlives the firewall, as the tunnel's fence is
      # (modules/mailroom-tunnel): with the firewall stopped every port of
      # this box is open, and a cap on two of them holds nothing then.
      # A rule that iptables or the kernel refuses must not end the firewall's
      # script: it runs under `bash -e`, and one that stops here never hooks
      # nixos-fw into INPUT, which is an open host. So a refusal is one line
      # on the unit's log ("refused the cap", journalctl -u firewall) and a
      # firewall that starts without the cap; the check below is there so
      # that this is not first seen on the box. To look:
      #
      #     sudo iptables -vnL nixos-fw 1     the rule, and the SYNs it has
      #     sudo ip6tables -vnL nixos-fw 1    refused since the firewall last
      #                                       started or reloaded
      #
      # What it does not do.
      #   - Many addresses. Each one has its 64, about 7 MB of Caddy's memory
      #     at the worst: a flood from a hundred addresses fills this box as
      #     before. So does ONE network over IPv6 when its prefix is shorter
      #     than a /64, with 64 connections for every /64 in it (a /48 has
      #     65536 of those). Nothing on this box stops either.
      #   - A forged source address. A connection is counted from its first
      #     packet. Whoever can send packets under an operator's address, and
      #     knows that address, uses up its 64 with handshakes that are never
      #     finished, each good for about a minute (measured), and the
      #     operator is refused for as long as they keep coming. The dashboard
      #     on the LAN is not behind this box.
      #   - Connections that were open when the firewall started or was
      #     reloaded (a switch that changes it reloads it): the count begins
      #     again with the rule.
      #   - The other open ports, sshd's and WireGuard's, are not under it.
      # No twin for nftables is written: this host's firewall is the iptables
      # one, and the assertion below stops a configuration that changes that,
      # with what the rule needs there.
      assertions = [
        {
          assertion = iptablesFirewall;
          message = "modules/mailroom-proxy: the cap on connections per address to tcp ${capPortsText} (\"One address, ${toString capConnections} connections\" in that file) is a rule in nixpkgs' iptables firewall, and this configuration does not run that firewall (networking.firewall.enable, networking.nftables.enable). Without the cap one address can take as much of the box's memory as it likes. Write the rule for the firewall in use there before changing the backend: with nftables it needs a table of its own with a chain ahead of the firewall's, as modules/mailroom-tunnel has (networking.firewall.extraInputRules come after the accepts for the open ports and refuse nothing).";
        }
      ];
      networking.firewall.extraCommands = lib.mkIf iptablesFirewall capCommands;

      # The cap ("One address, 64 connections" above) fails quietly on the
      # box: a rule that is not there, or that iptables does not take, is a
      # firewall that starts all the same, and at most one line in a log.
      # So it is looked at here, at build time, in two steps per family.
      # The first reads the script firewall.service will run and wants the
      # cap's command in it, word for word. That fails when a definition
      # in this flake replaces networking.firewall.extraCommands
      # (lib.mkForce), or when the line that adds the command goes from
      # this file. The second has the firewall's own iptables read the
      # rule's words (`iptables-translate` parses a rule and prints it for
      # nftables; it asks no kernel, so it runs in the sandbox): a
      # misspelled match, option or reject type fails here.
      # What neither step sees is the kernel: whether it has the match
      # (xt_connlimit) and counts as the comment above says. That was
      # tried by hand and is not repeated at every build: the script this
      # host builds, in a network namespace, and the same commands under
      # nixpkgs' firewall.service in a NixOS VM on this nixpkgs' kernel.
      system.checks = lib.optional iptablesFirewall (pkgs.runCommand "mailroom-proxy-connection-cap" {} (
        ''
          script=${firewallStart}
          if ! [ -f "$script" ]; then
            echo "mailroom-proxy: the firewall's start script is not at $script (read from systemd.services.firewall.serviceConfig.ExecStart: modules/mailroom-proxy, firewallStart)" >&2
            exit 1
          fi
        ''
        + lib.concatMapStrings (ipt: ''
          if ! grep -qxF -- ${lib.escapeShellArg "${capCommand ipt} ||"} "$script"; then
            echo "mailroom-proxy: the firewall this configuration builds does not run the ${ipt} rule that caps the connections one address holds to tcp ${capPortsText} (modules/mailroom-proxy, \"One address, ${toString capConnections} connections\"); it is to run:" >&2
            echo ${lib.escapeShellArg "  ${capCommand ipt}"} >&2
            exit 1
          fi
          if ! ${config.networking.firewall.package}/bin/${ipt}-translate -I nixos-fw 1 ${lib.escapeShellArgs (capRule ipt)} > /dev/null; then
            echo "mailroom-proxy: ${ipt} does not take the words of the rule that caps the connections one address holds to tcp ${capPortsText} (modules/mailroom-proxy, capRule): on the box the firewall would start without the cap" >&2
            exit 1
          fi
        '')
        capFamilies
        + ''
          touch "$out"
        ''
      ));
    }
  ];
}
