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
# and a check of the Caddyfile at build time.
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
#   1. Caddy takes the connection and hands each request on over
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
#      sshd (keys only), Caddy's two ports and the box's resolver
#      (systemd-resolved, 127.0.0.53). Caddy's admin API would be one more,
#      and the mailroom module turns it off for that reason (below, "Caddy").
#      What this does not close: a daemon that was taken over can still have
#      names looked up by the resolver, a slow way to pass data out, and can
#      put what it knows into the answer to a request that came in through
#      Caddy. The filter keeps it from opening connections of its own; it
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
  ];
}
