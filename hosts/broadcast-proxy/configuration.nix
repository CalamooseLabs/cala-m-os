##################################
#                                #
#   Broadcast Proxy (hub)        #
#   Hetzner Cloud CPX02          #
#   (x86_64, 1 GB RAM)           #
#                                #
#  The public way in to          #
#  broadcast's mailroom          #
#  dashboard: people sign in     #
#  here with an account, and     #
#  what they do reaches the      #
#  stream box through a          #
#  WireGuard tunnel.             #
#                                #
##################################
#
# What this box is: https://mailroom.thecompany.inc/ (the name is settings.nix,
# broadcastProxy.domain). A small public server that ends https (Caddy), signs
# people in with an account of their own (mailroom-proxy: a password, and a
# code from an authenticator app where the account has one), and passes what
# they do on to mailroom's dashboard on broadcast through a WireGuard tunnel
# that broadcast dials. modules/mailroom-proxy says what runs here and how a
# request travels; modules/mailroom-tunnel has the tunnel and its fence.
# The stream itself does not come this way: the feeds and the remote-control
# apps go to broadcast directly (hosts/broadcast, "From outside the LAN").
#
# Trust, both ways:
#   - An account here is a FULL OPERATOR of the stream. mailroomd knows no
#     roles for it: whoever signs in goes live and ends the show, changes
#     scenes and destinations, reads the guests' keys and the obs-websocket
#     password, and starts and stops plugins. Give an account to people who
#     would be handed the stream anyway.
#   - An account that is an ADMIN here can do more on broadcast than run the
#     stream. Two things on the dashboard take one: managing plugins (install,
#     update, remove, settings and secrets) and the OBS desktop, which is a
#     mouse and a keyboard in OBS on broadcast (its scripts and file dialogs
#     included). A script in OBS runs programs as mailroom-obs, and those
#     reach every service on broadcast's loopback, the plugins' own control
#     endpoints among them: that is why a plain account gets 403 for the
#     desktop and no link to it. Make an admin only of somebody who is trusted
#     with every service on that box. services.mailroom.api.proxyDesktop =
#     false on broadcast takes the desktop from the admins too.
#   - Root on this box is as much as an admin: it holds the upstream token and
#     makes accounts, admins among them. So is the Hetzner account: its web
#     console lands in a shell as hub (below, "Headless"), and Rescue mounts
#     the disk. Keep a second factor on that account.
#   - What still holds when this box is taken over: broadcast's side of the
#     tunnel. This box reaches tcp 8740 there, the dashboard, and nothing else
#     on broadcast or behind it. On the dashboard it then acts as an admin
#     does, so the bullet on admins says what that reaches (nothing through
#     the OBS desktop once api.proxyDesktop is false on broadcast). What to
#     do then, in order, is "When this box may be taken over" below.
#   - This box holds no secret of this repository: no Proton PAT, no GitHub
#     token, no agenix identity (enableSecrets = false). What it holds is
#     made on it (the accounts, sessions and logs, the tunnel key) or copied
#     to it once (the upstream token), all under /var/lib and none of it
#     backed up.
#
# ── Deploying ───────────────────────────────────────────────────────────────
# From devbox at /etc/nixos, as root, and never on the box:
#   - mailroom is a PRIVATE flake input, and evaluating this host fetches it.
#     On devbox only root's nix holds the GitHub token for it
#     (modules/nix-github-token), so the commands below run under sudo
#     (--preserve-env=SSH_AUTH_SOCK lets root's ssh use your agent's YubiKey
#     key). This box holds no token and is not to get one: it faces the
#     Internet. That rules out everything that evaluates the flake ON the
#     box: `nixos-rebuild` there, the installer ISO's TUI, `cala-reinstall`.
#   - 1 GB of RAM cannot run a nix build either (hosts/cala-web's header).
# devbox evaluates and builds, and copies the closure over.
#
#   Updates:
#     sudo --preserve-env=SSH_AUTH_SOCK nixos-rebuild switch --flake .#broadcast-proxy \
#       --target-host hub@<ipv4> --sudo
#   Never --build-host: that makes the box build. A switch signs nobody out,
#   unless the disk is full ("Day to day" below).
#
# ── First install ───────────────────────────────────────────────────────────
#   1. In the Hetzner Cloud Console create the server: x86, CPX02 (the
#      smallest CPX; this is the machine cala-web runs on), any placeholder
#      image, NO Volumes attached. CPX boots UEFI, which the disk layout needs
#      (machines/workstations/HETZNER-CPX; the CX line is legacy BIOS: do not
#      use it). Note the server's IPv4.
#   2. DNS, BEFORE the first start: an A record for mailroom.thecompany.inc
#      to that IPv4, DNS-only (grey cloud on Cloudflare: proxied breaks the
#      ACME challenge, and would put a third party in front of the sign-in).
#      Check it: `dig +short mailroom.thecompany.inc @1.1.1.1`. Caddy asks
#      Let's Encrypt for the certificate when it first starts; without the
#      record that fails and is retried with a growing delay (step 6). No
#      AAAA record: the box has no IPv6 until step 7.
#   3. The Hetzner Cloud Firewall, if one is attached to the server, must
#      pass, inbound:
#        tcp 22      sshd
#        tcp 80      Let's Encrypt's challenge, and the redirect to https
#        tcp 443     the site
#        udp 51820   WireGuard: broadcast dials in, from an address that
#                    changes (a home line), so the source cannot be narrowed
#      Not udp 443: HTTP/3 is off on this box. That is also all the box's own
#      firewall opens. On tcp 80 and 443 it lets one address hold 64
#      connections at a time and no more ("Day to day").
#   4. Rescale the powered-off server UP for the install: "CPU and RAM only"
#      to a CPX with 4 GB or more (this leaves the disk at 20 GB, so it can
#      scale back down). The installer of step 5 runs from RAM, and 1 GB
#      cannot hold it.
#   5. Enable Rescue (linux64) with your SSH key and reset the server into
#      it. In the rescue shell: `ls /sys/firmware/efi` (it exists: UEFI) and
#      `lsblk` (/dev/sda is the only disk). Then on devbox, in /etc/nixos:
#        sudo --preserve-env=SSH_AUTH_SOCK nix run github:nix-community/nixos-anywhere -- \
#          --flake .#broadcast-proxy --target-host root@<ipv4> --build-on local
#        ssh-keygen -R <ipv4>
#        sudo ssh-keygen -R <ipv4>
#      The last two lines forget the host keys this address had before (the
#      Rescue system's, and on a reinstall the old installation's): in your
#      list and in root's, because the updates run ssh as root (sudo
#      nixos-rebuild) and root's ssh keeps its own, /root/.ssh/known_hosts.
#      On a first install root has no entry yet, and the second line answers
#      "not found" (or that the file is not there): that is fine.
#      --build-on local is what keeps the private input off the server:
#      devbox evaluates and builds the system, and the server is sent the
#      finished closure. nixos-anywhere turns Rescue into a NixOS installer
#      (kexec; add `--kexec-extra-flags -c` if that step fails with "Address
#      not available"), applies this host's disk layout, which WIPES
#      /dev/sda, and installs the full configuration in one pass. Never run
#      it against an installed box by accident; updates are the nixos-rebuild
#      line above.
#   6. The server reboots into this configuration, on DHCP. Check
#      `ssh hub@<ipv4>`, then power off, rescale back down to CPX02 (CPU and
#      RAM only) and power on. https://mailroom.thecompany.inc/ now shows the
#      sign-in page with a valid certificate (nobody can sign in yet: there
#      is no account). If the A record was added after the box came up, run
#      `sudo systemctl restart caddy`: that skips what is left of the ACME
#      retry delay, which can reach hours. Caddy logs errors only
#      (`journalctl -u caddy`), so a certificate that was issued prints
#      nothing.
#   7. Addresses (calamoose.hetznerCloud below): ipv4Address = the server's
#      IPv4 turns DHCP off. For IPv6 copy the /64 from the Cloud Console into
#      ipv6Address, deploy, confirm `curl -6 https://ifconfig.co` from the
#      box, and only THEN publish an AAAA record: Let's Encrypt validates
#      over IPv6 first, so an AAAA record without working IPv6 breaks the
#      certificate. The tunnel is IPv4 only either way. Over IPv6 the
#      firewall's cap on connections ("Day to day") counts a /64 as one
#      address, so a sender whose network is larger than that has 64
#      connections for every /64 in it, which no single IPv4 sender has:
#      publish an AAAA record when somebody needs one, not before.
#
# ── Bring-up: the tunnel, the credential, the first account ─────────────────
# In this order. Until step 2 is done the tunnel has no peer (the interface
# is there on both boxes, nothing can cross it), and until step 3 the gateway
# has nothing to show mailroomd. `sudo mailroom-proxy status` on this box
# says at any time which step is missing. Run the commands of steps 1 to 3
# from a machine that reaches both boxes (devbox in the studio).
#   1. This box's tunnel key and address. After the first boot:
#        ssh hub@<ipv4> sudo mailroom-tunnel-key
#      prints the public key (one line; what to do with it follows on
#      stderr). Into settings.nix:
#        broadcastProxy.publicKeys.proxy = "<that key>";
#        broadcastProxy.endpoint = "<ipv4>";      # this server's public IPv4
#   2. broadcast's key. broadcast makes its own at the first start of a
#      configuration that has calamoose.mailroom.proxy.enable (deploy it once
#      if it has not run one yet; hosts/broadcast, "Rebuilding"). Then
#        ssh hub@10.2.10.2 sudo mailroom-tunnel-key
#      and into settings.nix:
#        broadcastProxy.publicKeys.broadcast = "<that key>";
#      Commit and push (broadcast rebuilds from its own checkout), then
#      deploy BOTH hosts again: each end only talks to the key the other was
#      built with. Within half a minute, on either box,
#        sudo wg show wg-mailroom
#      shows the peer with a "latest handshake". No handshake:
#      `systemctl status wireguard-wg-mailroom` on both ("active (exited)" is
#      right; modules/mailroom-tunnel says what "failed" means), the Cloud
#      Firewall's udp 51820, and `sudo mailroom-tunnel-key` once more on
#      each, which says whether the committed key is the box's.
#   3. The upstream credential, once. mailroomd takes requests from this box
#      only with a token that broadcast generated; it is copied here through
#      a pipe, so that it is never on a screen or in a shell history:
#        ssh hub@10.2.10.2 sudo mailroom-ctl proxy-token | ssh hub@<ipv4> sudo mailroom-proxy upstream-token
#      (two YubiKey touches, one per connection). Then on this box
#        sudo mailroom-proxy status
#      shows, under the site: "token file present", "connects ok", "host
#      allowed", "credential accepted", "as proxy yes". "connects NO" names
#      the case (the tunnel, broadcast, or mailroomd); a refused host or
#      credential says which setting on broadcast to look at. The one PROBLEM
#      left at this point is that no account can sign in.
#   4. The first account, on this box (a terminal is needed for the prompts:
#      log in, or `ssh -t`):
#        sudo mailroom-proxy user add <name> --admin
#      It asks for the password twice (12 characters or more; it is never an
#      argument). --totp also sets up the code from an authenticator app: it
#      shows a QR code and wants one current code before anything is saved.
#      The first account is an admin whatever is asked: an admin sees, on the
#      gateway's page, the activity, sessions and locks of everybody, and may
#      manage plugins and open the OBS desktop on the dashboard ("Trust"
#      above says what that hands over). The command ends with a device link,
#      good once and for 10 minutes: opened in the person's browser it makes
#      that browser a known one, which is what gets them in while somebody
#      else is guessing at their name.
#      Then open https://mailroom.thecompany.inc/ and sign in.
#   5. What to check:
#        - The sign-in page has a valid certificate, and http:// redirects.
#          Under any other name, or by its bare address, there is no
#          page and no redirect: the connection is closed, or the TLS
#          handshake fails (modules/mailroom-proxy, "Other names on this
#          address").
#        - After signing in, the dashboard is the one on the LAN, with the
#          account's name in its top bar (it links to the gateway's page,
#          https://mailroom.thecompany.inc/_proxy/).
#        - That page's Activity (admins) shows the sign-in, and the first
#          thing changed on the dashboard within about a minute. The same
#          from here: `sudo mailroom-proxy log`. broadcast's own activity log
#          names the account too.
#        - The OBS desktop opens from the dashboard, from an admin account
#          (the first account is one). An account that is not an admin has no
#          link to it, and /desktop/ answers it 403 "the OBS desktop is
#          offered through the proxy to admin accounts only".
#        - The firewall's cap on connections, on this box:
#          `sudo iptables -S nixos-fw 1` and `sudo ip6tables -S nixos-fw 1`
#          each print a rule with "connlimit-above 64", and
#          `journalctl -b -u firewall` has no line "refused the cap" ("Day
#          to day" says what the rule is for).
#        - The guard: from a browser that has never signed in (a private
#          window), a wrong password five times within 15 minutes locks that
#          address out of signing in for one minute: the page says so,
#          `sudo mailroom-proxy locks` lists it, and
#          `sudo mailroom-proxy unlock <address>` lifts it. Every further
#          lock of the address within 24 hours lasts twice as long, up to an
#          hour; an unlock forgets that history too, so the next lock after
#          one is a first lock again, also for somebody who is guessing. A
#          browser that HAS signed in is counted by itself (five
#          wrong passwords lock that browser for a minute, 15 at most), so
#          its owner still gets in while the address is locked.
#
# ── Day to day ──────────────────────────────────────────────────────────────
# Everything is `sudo mailroom-proxy …` on this box, over SSH (the whole list
# is in modules/mailroom-proxy; `mailroom-proxy <command> --help`):
#   sudo mailroom-proxy status              the first thing to run when
#                                           something is off: the daemon, the
#                                           upstream checks, accounts, logs
#   sudo mailroom-proxy user add <name>     a new person (--generate makes
#                                           the password and prints it once)
#   sudo mailroom-proxy user list           who has an account
#   sudo mailroom-proxy user disable <name>     shuts an account and ends
#                                           its sessions (enable opens it;
#                                           del removes it)
#   sudo mailroom-proxy user device <name>  a new one-time device link (a new
#                                           phone, or to get in during a lock)
#   sudo mailroom-proxy sessions [<name>]   who is signed in, from where,
#                                           with each session's ID
#   sudo mailroom-proxy revoke --id <ID>    ends one session at once, its
#                                           open OBS desktop included
#                                           (revoke <name>: all of one
#                                           account; revoke --all: everybody)
#   sudo mailroom-proxy locks               what the guard has locked
#   sudo mailroom-proxy unlock <address|name>   lifts a lock (--all: every one)
#   sudo mailroom-proxy log --follow        sign-ins, sessions, locks and
#                                           what people changed, as it happens
# People see and end their own sessions on https://<domain>/_proxy/; admins
# see everybody's there, with Activity, Requests, Locked out and Accounts.
#
# The logs are files in /var/lib/mailroom-proxy/log (JSON lines; four
# streams: security, actions, attempts, requests; 90 days and 272 MB at
# most), read with `mailroom-proxy log` (--stream, --user, --address,
# --since) or on the gateway's page. What the daemon records is also in the
# journal, where the service user cannot rewrite it: sign-ins (failed ones
# too), sessions, locks, device links and actions, with
# `journalctl -u mailroom-proxy`. Account changes and a new upstream token
# are NOT there: the CLI makes those and writes its record (account.*,
# upstream.token, with who ran the command) into the security log file
# alone. The journal's trace of one is sudo's line for the command:
# `journalctl -t sudo`. Caddy writes no access log for the site. SSH logins
# to this box are in `journalctl -u sshd`.
#
# A rebuild, a restart of the daemon and a reboot sign nobody out: the
# sessions are on disk. That holds only while the daemon can write its files.
# When `sudo mailroom-proxy status` shows a PROBLEM line with "cannot be
# written" (a full disk), it goes on from memory, and a restart or a reboot
# reads the files as they were when the disk filled: people who signed in
# since are signed out, locks set since are gone, and sessions revoked since
# are valid again. Then make room first (`df -h /var/lib/mailroom-proxy`,
# `du -sh /var/lib/mailroom-proxy/log`; the journal and the Nix store are the
# usual large users of 20 GB) and do NOT restart or reboot; the daemon writes
# again by itself within seconds. While the disk is full, `revoke` and
# `unlock` still work, in the running daemon only, and say so: after their
# usual line they print "not saved: …" and end with exit status 5.
# `user passwd` and `user enable`, when there was still room for the account
# file, lift that name's locks in the running daemon only as well: they then
# print "locks of NAME are lifted in the running daemon only: …" and still
# end with exit status 0, because the account change itself is saved, and
# `sudo mailroom-proxy unlock NAME` lifts those locks again after a restart.
# If the daemon was restarted all the same, check `sudo mailroom-proxy
# sessions` and revoke again what had been ended.
# mailroom's docs/PROXY.md, "When the disk is full" and "Troubleshooting".
# While the daemon restarts, a request waits up to 5 s
# in Caddy and then gets "The sign-in gateway is restarting"; what was open
# as a stream (the OBS desktop, a download) is cut and opened again by hand.
# A rebuild that changes Caddy's configuration or package restarts Caddy
# (the mailroom module turns Caddy's admin API off, and the reload that
# needs it: modules/mailroom-proxy, "Caddy"): the site does not answer for
# the moment that takes, and streams are cut the same way.
# A session ends by itself after 12 hours without use (30 minutes when the
# sign-in was ticked "Shared computer"), and a week after the sign-in: then
# at the first ten minutes without a request, so not in the middle of a show,
# and 12 hours past the week whatever is running.
#
# When the tunnel is down, or broadcast is off, a signed-in person gets the
# page "The broadcast box does not answer", which names the case and tries
# again every 5 seconds; signing in still works. `sudo mailroom-proxy status`
# and `sudo wg show wg-mailroom` on this box say which end it is. broadcast,
# a running show and the dashboard on the LAN carry on without this box.
#
# One address holds at most 64 connections to tcp 80 and 443 together (an
# IPv4 address; over IPv6 a /64 counts as one). The firewall answers the SYN
# of a 65th with a reset: that connection is refused, and the browser shows
# an error page of its own, none of the gateway's. The rule is there because
# a connection costs Caddy memory for as long as its client keeps it, up to
# about 110 kB, and nothing else on this box bounds them: without it ONE
# sender, with no account, took Caddy from 52 MB to 616 MB with 5000 of
# them, and this box has 1 GB (modules/mailroom-proxy, "One address, 64
# connections": the measurements, how the rule is built, its limits). People
# do not get near it: the gateway itself gives one address 56 requests at a
# time.
#   sudo iptables -vnL nixos-fw 1     the rule, and the SYNs it has refused
#                                     since the firewall last started or
#                                     reloaded (ip6tables: the same for IPv6)
#   ss -Htn state established '( sport = :443 or sport = :80 )' |
#     awk '{print $4}' | sed 's/:[0-9]*$//' | sort | uniq -c | sort -rn | head
#                                     who holds connections right now: the
#                                     count per address
# What it does not stop: many senders at once (each address has its 64, and
# a hundred of them fill the box as before), one IPv6 network that is larger
# than a /64, and somebody who sends packets under an operator's address to
# use up that address's 64. Nothing on this box does.
# A Caddy that was killed (what the kernel does to a process when the memory
# is full) is started again by its unit after 5 s, ten starts within four
# hours at most: that is nixpkgs' start limit for Caddy. After that the site
# stays down, `systemctl status caddy` says "start-limit-hit", and a plain
# start or restart is refused (measured in a VM, on a unit with Caddy's
# restart settings and a limit of three) until
#   sudo systemctl reset-failed caddy && sudo systemctl start caddy
# Nobody is signed out by a Caddy that goes away: the sessions are the
# daemon's.
#
# ── Rotating ────────────────────────────────────────────────────────────────
#   The upstream token (when this box may have been read by someone, or an
#   account with a shell on it leaves). On broadcast, off air:
#     sudo rm /var/lib/mailroom-secrets/proxy-token
#     sudo systemctl restart mailroom-secrets mailroomd
#   then the copy line of bring-up step 3 again. In between every request
#   through the gateway ends in its page about the credential; the people
#   signed in here stay signed in.
#   An account's password:
#     sudo mailroom-proxy user passwd <name>
#   It ends that account's sessions and forgets its known browsers, and
#   prints a new device link.
#   The WireGuard keys, one box at a time (modules/mailroom-tunnel):
#     sudo rm /var/lib/wireguard/mailroom.key
#     sudo systemctl restart wireguard-wg-mailroom-key wireguard-wg-mailroom
#     sudo mailroom-tunnel-key
#   then the new public key into settings.nix and both hosts deployed again.
#   The tunnel is down from the restart until both run the new configuration.
#   The key behind the "known browser" cookies:
#     sudo mailroom-proxy rotate-key
#   Every browser is unknown again (sessions stay); people ask for a device
#   link or sign in as from a new browser.
#   The certificate renews by itself (Caddy).
#
# ── Reinstalling ────────────────────────────────────────────────────────────
# The first install again, from step 4 (same server: the IPv4 and the DNS
# record stay). It wipes /var/lib with the disk: the accounts, the sessions
# and logs, the upstream token and the tunnel key are gone, and so are the SSH
# host keys. The new host keys are why step 5 has BOTH `ssh-keygen -R <ipv4>`
# and `sudo ssh-keygen -R <ipv4>`: every update so far ran ssh as root, so
# root's known_hosts holds the old key, and without the second line the next
# update stops at "REMOTE HOST IDENTIFICATION HAS CHANGED". Afterwards:
# bring-up step 1 (a NEW public key into settings.nix, both hosts again),
# step 3 and step 4. A server that is deleted and created anew also gets a
# new IPv4: the A record and broadcastProxy.endpoint.
# `sudo cala-reinstall` is on this box like on every physical host, but the
# installer it boots evaluates the flake on the box, which needs the GitHub
# token this box does not have: not the route here.
#
# ── When this box may be taken over ─────────────────────────────────────────
# Not for an account in the wrong hands: `sudo mailroom-proxy user disable
# <name>` shuts that and ends its sessions at once ("Day to day"). This is
# for the box itself: a login nobody made, an account nobody added, files
# that changed. Whoever holds the box holds the upstream token and the tunnel
# key, and is as much as an admin account ("Trust": the stream, the plugins,
# the OBS desktop) until broadcast stops listening to it. In this order:
#   1. On broadcast, at once, on air too:
#        ssh hub@10.2.10.2 sudo systemctl stop wireguard-wg-mailroom
#      That takes the tunnel interface away on broadcast's side. From then on
#      nothing this box does reaches the dashboard, and neither does anything
#      done elsewhere with a copy of its key and token. No unit of mailroom
#      depends on the tunnel: the show, the feeds and the dashboard on the
#      LAN carry on. It stays stopped until broadcast's next boot or switch,
#      and both start it again: before either, do step 3, or have
#      calamoose.mailroom.proxy.enable = false in hosts/broadcast for that
#      switch (no tunnel at all then, and mailroomd takes no proxy token).
#      When nobody who can reach broadcast is at hand (its sshd is on the
#      LAN): power this server off in the Hetzner Cloud Console. That stops
#      this box, not a copy of its key and token, so the line above still
#      follows as soon as somebody can.
#   2. Keep the record, before step 4 wipes the log files and the journal
#      with the disk. From the running box:
#        ssh hub@<ipv4> sudo tar -C /var/lib/mailroom-proxy -cz log > proxy-log.tgz
#        ssh hub@<ipv4> 'sudo journalctl -o json | gzip' > proxy-journal.json.gz
#      (the whole journal, one JSON object per line: the gateway, sshd, sudo).
#      Or, when the box is off or not to be logged in to, from Rescue (first
#      install, step 5; `ssh-keygen -R <ipv4>` first, Rescue has a host key
#      of its own):
#        ssh root@<ipv4> mount -o ro /dev/disk/by-partlabel/disk-main-root /mnt
#        ssh root@<ipv4> tar -C /mnt -cz var/lib/mailroom-proxy/log var/log/journal > proxy-record.tgz
#      (`journalctl -D <unpacked>/var/log/journal/<id>` reads the journal in
#      it.) Read all of it as what an intruder may have left: the service
#      user can rewrite the log files but not the journal, root both.
#   3. Off air: a new upstream token on broadcast, the two lines of
#      "Rotating" (its copy to this box waits for step 5). The old token is
#      then worth nothing, wherever a copy of it is.
#   4. Reinstall this box ("Reinstalling"). If the way in is not known it may
#      have been the Hetzner account, whose console is a shell as hub: a new
#      password and second factor there first.
#   5. Bring-up steps 1, 3 and 4 again. Step 1 puts this box's NEW tunnel
#      key into settings.nix and deploys both hosts: that starts broadcast's
#      tunnel again, and broadcast then talks to the new key only. Step 4
#      makes the accounts again, each with a new password and, where it had
#      one, the authenticator app set up anew: users.json held the password
#      hashes and the authenticator secrets, and a daemon that was taken
#      over saw every password typed into it.
# What an operator reads on the dashboard is also known to whoever held the
# box: the guests' keys and the obs-websocket password. They are broadcast's
# to replace, and they work only where the ingests and obs-websocket are
# reached: on the LAN and through what the router forwards (hosts/broadcast,
# publicHost).
#
# Log in as `hub` with the YubiKey sk keys (users/webmaster). Each SSH
# connection needs one touch. hub has no password (there is no secrets
# backend to bring one) and sudo asks for none.
{
  lib,
  cala-m-os,
  modulesPath,
  initialInstallMode,
  ...
}: let
  import_users = ["webmaster"];
  machine_type = "Workstation";
  machine_uuid = "HETZNER-CPX";
in {
  calamoose.version = "1.0.0";

  # No YubiKey attached, and nothing from a vault is wanted on a box that
  # faces the Internet: secrets stay off (header, "Trust").
  calamoose.enableSecrets = false;

  imports =
    [
      (modulesPath + "/profiles/minimal.nix")

      (import ../_core/default.nix {
        users_list = import_users;
        machine_type = machine_type;
        machine_uuid = machine_uuid;
        # mailroom-proxy  = the sign-in gateway, Caddy in front of it, and the
        #                   site's settings for both (the public name and the
        #                   upstream are settings.nix: broadcastProxy, ip.tunnel).
        # mailroom-tunnel = the WireGuard link to broadcast; mailroom-proxy
        #                   makes this box its "proxy" end.
        # Nothing of either is set in this file: everything that differs
        # between the two ends is in settings.nix.
        extra_user_modules = {webmaster = ["mailroom-proxy" "mailroom-tunnel"];};
      })
    ]
    # The HETZNER-CPX machine's hetzner-cloud module (and its options) exists
    # only in the full config, not the minimal INITIAL_INSTALL_MODE pass, so
    # its settings ride this conditional import: an unguarded definition
    # fails that pass with "option does not exist". (The two modules above
    # are not part of that pass either. This host is not installed through
    # it, see "First install"; the pass still has to evaluate, because the
    # installer lists every host of the flake.)
    ++ lib.optional (!initialInstallMode) {
      # ---- Hetzner Cloud networking (machines/modules/hetzner-cloud) ----------
      # IPv4 over Hetzner's DHCP until ipv4Address is set; IPv6 only once
      # ipv6Address is (Hetzner configures IPv6 statically, nothing to fall
      # back on). Header step 7 has the order around the AAAA record. The
      # IPv4 is also settings.nix broadcastProxy.endpoint, what broadcast
      # dials.
      calamoose.hetznerCloud = {
        ipv4Address = null; # for example "203.0.113.10"
        ipv6Address = null; # for example "2a01:4f8:c012:3456::1/64"
      };
    };

  networking.hostName = "broadcast-proxy";

  # ---- Headless ------------------------------------------------------------
  # greetd pulls in the whole graphical-desktop stack (pipewire, mesa, fonts,
  # graphical.target). Turn it off and let Hetzner's web console land in a
  # plain autologin TTY. That console is the break-glass path when networking
  # is broken, and it sits behind the Hetzner account, which could rescue-boot
  # and mount this disk anyway (header, "Trust": that account is root here).
  # (The visible boot menu and no Plymouth come from the hetzner-cloud machine
  # module.)
  services.greetd.enable = lib.mkForce false;
  services.getty.autologinUser = cala-m-os.globals.defaultUser;

  # 1 GB of RAM: keep /tmp on disk, not in RAM.
  boot.tmp.useTmpfs = lib.mkForce false;
  boot.tmp.cleanOnBoot = true;

  # Internet-facing: keys only, and no PAM keyboard-interactive path either.
  services.openssh.settings.KbdInteractiveAuthentication = false;
  # profiles/minimal.nix turns logrotate off, but it is the only thing that
  # rotates /var/log/btmp. Every failed SSH probe from the internet appends to it.
  services.logrotate.enable = true;
}
