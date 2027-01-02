##################################
#                                #
#          Stream Box            #
#   headless GPU mailroom host   #
#  mailroom + multichat + cards  #
#      cobblemon-overlay         #
#                                #
##################################
#
# No display manager, no compositor, no desktop session: what this host does is
# done by system services that are up at boot without anybody logging in.
# mailroom is the production: its own OBS, composited on the RTX PRO 4000 in
# an X server inside its unit, takes the feeds in and sends the show to Twitch
# and YouTube (modules/mailroom has how it works and the ports). Beside it run
# multichat (:8081), chat-cards (:8787), cobblemon-overlay (:8082), the secrets
# fetch and sshd. Those three are static services of this configuration today;
# each can be moved to a mailroom plugin, one at a time ("Plugins" and "Moving
# multichat, chat-cards and cobblemon-overlay to plugins" below).
#
# It is managed from the LAN:
#   http://10.2.10.2/        mailroom's dashboard, day to day (also on :8740,
#                            and as https://broadcast.calamooselabs.com/)
#   ssh hub@10.2.10.2        the keys in users/streamer/public_keys;
#                            `sudo mailroom-ctl connect` prints every address,
#                            password and the dashboard token
# and, the dashboard alone, from anywhere, by people with an account on the
# broadcast proxy ("From outside the LAN" below):
#   https://stream.thecompany.inc/
# The local console is the fallback for when the network is not there: a
# visible boot menu, a verbose boot and a login prompt on tty1 (see "Headless"
# and "Boot visibility" below).
#
# ── A stream day ────────────────────────────────────────────────────────────
#   The phone (or an IRL encoder) publishes to the ingest "live": the SRT line
#   from `mailroom-ctl connect`. Its remote-control app (Moblin: OBS remote
#   control) takes ws://10.2.10.2:4455 with the password on the dashboard,
#   "Ingest" as the main scene and "live" as the source. From outside the LAN
#   the feed comes in through the broadcast proxy (the addresses `mailroom-ctl
#   connect` prints for it); the remote control does not.
#   battlestation publishes its game feed to the ingest "battlestation" (OBS
#   there: Settings > Stream > Custom, the server and stream key from
#   `mailroom-ctl connect`). In mailroom's OBS that feed is the source
#   "battlestation"; the studio scene made from it is built once by hand
#   (modules/mailroom, "How a feed gets in").
#   On the dashboard: Rehearse (nothing public: Twitch gets its bandwidth
#   test, YouTube nothing), Go live, the scene buttons, End stream.
#   YouTube's vertical stream is per broadcast: in YouTube Studio's Live
#   Control Room turn on dual stream with Encoder as the vertical source and
#   the vertical key, press Arm on the dashboard, then go live. A show started
#   without it carries no vertical and says so.
#   After a power cut the box comes back OFF the air (resumeAfterReboot is
#   off): somebody presses Go live again.
#
# ── From outside the LAN ────────────────────────────────────────────────────
#   https://stream.thecompany.inc/   the same dashboard, for the people who
#                                    are not in the studio (the name is
#                                    settings.nix, broadcastProxy.domain)
# That name is the broadcast proxy (hosts/broadcast-proxy; its header is the
# runbook: the install, the bring-up in order, the accounts, the logs): a
# small box at the office that ends https, signs people in with an account of
# their own (a password, and an authenticator code where the account has one)
# and passes what they do on to this box. An account there is a full operator
# of the stream: go live, end it, the scenes, the destinations, the guest
# keys. The OBS desktop takes an account that is an ADMIN there, like
# managing plugins ("Plugins" below, "Who"): a script in OBS runs programs on
# this box as mailroom-obs, and those reach every service on its loopback, the
# plugins' own control endpoints among them. A plain account gets 403 for the
# desktop and no link to it; services.mailroom.api.proxyDesktop = false
# (modules/mailroom) would take it from the admins too. Nobody is given the
# dashboard token for any of it, and the token login on the LAN works as
# before, the desktop included.
#
# Between the two is a WireGuard tunnel (modules/mailroom-tunnel), which this
# box dials: it is on DHCP behind the router, the router forwards nothing for
# it, and the proxy has the public address. Through the tunnel the proxy
# reaches mailroom's dashboard, tcp 8740, and remote feeds reach two ingest
# ports (below); nothing else comes through: not sshd, not plain RTMP, not the
# obs-websocket gateway, not multichat or chat-cards, and nothing behind this
# box ("Firewall" below). mailroomd for its part believes
# the proxy only from the proxy's end of the tunnel and only with the proxy
# token, which is generated on this box (modules/mailroom, "From outside the
# LAN").
# Remote feeds, a guest's or the phone's, go to the same name: SRT on 8890/udp
# and RTMPS on 1936/tcp (settings.nix, broadcastProxy.feedPorts). The proxy
# passes them on unopened and mailroom asks for the ingest's password here.
# The dashboard shows such a sender as 198.18.x.x; `sudo mailroom-feeds` on
# the proxy has the real address. The remote-control app does NOT come this
# way: obs-websocket stays on the LAN.
#
# What this box has for the bring-up (the proxy's header has the order):
#   sudo mailroom-tunnel-key        this end's public key, for settings.nix
#                                   (broadcastProxy.publicKeys.broadcast)
#   systemctl status wireguard-wg-mailroom    "active (exited)" from the first
#                                   boot on. "failed" means a firewall rule of
#                                   the tunnel was missing; its log names it,
#                                   and modules/mailroom-tunnel says what then
#   sudo wg show wg-mailroom        "latest handshake", once both hosts run a
#                                   configuration that has both keys
#   sudo mailroom-ctl proxy-token   the proxy token, for the one-time copy to
#                                   the proxy (through a pipe; the line is in
#                                   modules/mailroom)
#   sudo iptables -vnL mailroom-tunnel-in     what came in through the tunnel
#                                   and, on the last rule, what was refused
# Until settings.nix has the proxy's key and address this end has no peer:
# the interface is there, nothing can cross it, and nothing else on the box
# is different. While the tunnel or the proxy is down the public name shows
# the proxy's error page (or nothing); the LAN dashboard, a running show and
# everything else on this box carry on.
#
# ── Rebuilding ──────────────────────────────────────────────────────────────
#   cd /etc/nixos && git pull
#   sudo nixos-rebuild switch --flake .#broadcast
# As root, because only root's nix holds the GitHub token for the private
# mailroom input ("The private mailroom input" below). A switch does not end a
# running show: mailroomd picks it up again from its state file, MediaMTX only
# reloads its configuration, and OBS is not restarted at all — the dashboard
# shows "OBS update pending" and mailroom restarts OBS itself once nothing is
# on the air. Rebuild off air all the same: a switch that brings a new
# MediaMTX package does restart MediaMTX, and every feed has to reconnect.
# So does the FIRST switch with calamoose.mailroom.plugins.enable (the deploy
# that brings plugins to this box, and the one that would take them away
# again): it adds a line to every unit that runs as mailroom's user, which
# hides the plugins' settings and secrets from them, so MediaMTX, the auth
# hook, the Twitch relay and the GPU quick check are restarted once, and the
# phone's and battlestation's ingests drop and reconnect. Later switches do
# not do that. mailroom's docs/PLUGINS.md, "Turning plugins on".
#
# NOT `switch` when the NVIDIA driver or the kernel changes — which is what a
# bump of the main `nixpkgs` pin does on this machine:
#   sudo nixos-rebuild boot --flake .#broadcast && sudo systemctl reboot
# A switch would leave the old kernel module loaded under new user-space
# libraries that refuse to talk to it: OBS keeps running, but its next start
# falls back to software rendering on x264 and the dashboard says "Reboot
# needed". Off air, "Reboot server" on the dashboard's GPU card does the
# reboot without SSH.
#
# ── Plugins ─────────────────────────────────────────────────────────────────
# A mailroom plugin is a small server beside mailroom that is installed,
# configured, started, stopped, updated and removed on the dashboard
# (Plugins), with no rebuild of this host; modules/mailroom ("Plugins") has
# how it is wired in. The feature is ON here (calamoose.mailroom.plugins.enable
# below) and by itself installs nothing: multichat, chat-cards and
# cobblemon-overlay stay the static services they are until each is moved
# (next part).
#   The list   The flake output mailroomPlugins of github:CalamooseLabs/antlers:
#              Multichat, Chat Cards and Cobblemon Overlay. "Fetch list" on the
#              dashboard reads it ("Refresh list" from then on); it never
#              refreshes by itself. It is read from antlers' DEFAULT branch
#              as it is at that moment, not from the antlers this flake has
#              locked (services.mailroom.plugins.catalog is not set). So the
#              antlers change that added the list (its pull request 5) must
#              be merged there BEFORE this host is deployed with plugins:
#              until then "Fetch list" ends with "The last refresh failed:
#              error: flake ... does not provide attribute
#              'mailroomPlugins'" and nothing can be installed. That is the
#              order, not a fault of antlers; the stopgap is
#              services.mailroom.plugins.catalog =
#              "github:CalamooseLabs/antlers/<revision>" in modules/mailroom,
#              taken out again once the default branch has the list.
#   A build    A plugin is BUILT ON THIS BOX when it is installed or updated:
#              nix fetches from GitHub and cache.nixos.org and builds what the
#              cache does not have. That takes minutes (the limit is 30) and
#              the Internet. The Nix daemon runs at idle CPU and disk priority
#              on this host and a plugin build on two cores, so OBS keeps what
#              it needs; do it off air all the same (on air the dashboard asks
#              before each one). The idle priority reaches what goes through
#              the daemon: the builds and list fetches of the user
#              mailroom-plugins, and any other nix that is not root's. `sudo
#              nixos-rebuild` is NOT held back by it: root's nix builds in
#              its own processes, outside the daemon, at normal priority, and
#              takes CPU and disk from OBS like any other program. That is
#              the reason to rebuild off air.
#   No token   The list and the builds are fetched by a user of their own,
#              mailroom-plugins, which does NOT have root's GitHub token:
#              antlers, and the multichat and chat-cards repositories two of
#              its plugins are built from, have to be readable without one.
#              Not tried on this box: "Fetch list" showing the three is the
#              test for antlers, each plugin's first install the test for its
#              sources.
#   Versions   A plugin's version is antlers', not this flake's lock: "Update
#              to <version>" on its card, after "Refresh list". A `nix flake
#              update` here changes no installed plugin.
#   State      On the box, and in no repository:
#                /var/lib/mailroom/plugins/<id>           what is installed,
#                    its settings, and its secrets (<id>/secrets, mode 0600)
#                /var/lib/private/mailroom-plugins/<id>   what the plugin
#                    itself keeps (multichat: the giveaway, the Twitch token)
#              Back both up. modules/mailroom/plugin-defaults.nix only fills
#              in a fresh install with The Company's values; it changes
#              nothing for a plugin that is installed.
#   Who        With the dashboard token (the LAN): everything. Through the
#              broadcast proxy every account may look, start, stop and restart
#              a plugin; installing, updating, rolling back, removing,
#              deleting data, refreshing the list and saving settings or
#              secrets take an account that is an ADMIN there.
#   Ports      A plugin cannot open a port in the firewall. modules/mailroom
#              opens the three that these plugins use ("Firewall" below).
#   Trouble    mailroom's docs/PLUGINS.md is the full reference; its
#              "Troubleshooting" table goes from what the dashboard or a log
#              says to the cause.
#
# ── Moving multichat, chat-cards and cobblemon-overlay to plugins ───────────
# Each of the three can run as a plugin instead of as a static service of
# this configuration. That is a move of ONE service at a time, off air, in
# this order: cobblemon-overlay (the least to lose), chat-cards, and multichat
# last (the giveaway's pool, winners and ledger cannot be made again). A
# service that has not been moved runs on exactly as before, and the seven
# overlays in OBS are the same before, during and after: they stay configured
# in modules/mailroom under their names and loopback ports.
# What the move changes for good is under "What it costs" at the end: read
# that first.
#
# The secrets are typed, not copied: the plugins do not read Proton Pass. From
# the vault Cala-M-OS, each item's field "secret":
#     Proton Pass item               plugin       its secret field
#     youtube-api-key                Multichat    YouTube API key
#     twitch-client-secret           Multichat    Twitch client secret
#     twitch-refresh-thecompanyinc   Multichat    Twitch refresh token (seed)
#     cardsight-api-key              Chat Cards   CardSight AI API key
#     pricecharting-token            Chat Cards   PriceCharting API token
# Cobblemon Overlay has none. The refresh token is the one of the channel with
# broadcaster id 1477084215, which is what this host fills into the plugin's
# setting "Twitch broadcaster id". Every other secret field of the three stays
# empty, as today: they talk to each other over loopback, without tokens.
#
# For one service; <id> is multichat, chat-cards or cobblemon-overlay, which
# is also the name of its static unit:
#   1. Install the plugin, stopped. With this configuration deployed, on the
#      dashboard: Plugins, "Fetch list", Install on the plugin's card. In the
#      dialog type its secrets (the table above) and leave "More secrets" and
#      "Advanced" as they are: mailroomd applies this host's settings, port
#      and LAN switch (modules/mailroom/plugin-defaults.nix) wherever the
#      dialog is left as it came, even where it shows the plugin's own
#      values. The install ends STOPPED whatever "Start it after the install"
#      says: the port belongs to the static service, and a Start before step
#      2 is refused for the same reason. Nothing has changed yet:
#        systemctl is-active multichat chat-cards cobblemon-overlay
#      says active three times. For multichat, note the pool down now:
#        multichat giveaway status --port 8081
#   2. Move the service. Add "<id>" to calamoose.mailroom.plugins.replaceStatic
#      below, commit and push, and on the box (off air):
#        cd /etc/nixos && git pull
#        sudo nixos-rebuild switch --flake .#broadcast
#      The switch stops the static unit for good and runs
#      mailroom-plugins-adopt@<id>.service, which copies the service's data
#      directory to the plugin's and never touches the original. Check:
#        systemctl status <id>         "Unit <id>.service could not be found."
#        journalctl -u mailroom-plugins-adopt@<id> -b
#                                      "<id>: copied … to
#                                      /var/lib/private/mailroom-plugins/<id>"
#        sudo ls -A /var/lib/private/mailroom-plugins/<id>
#                                      the service's files, and
#                                      .adopted-from-static
#      A failed unit shows at the end of the switch ("the following units
#      failed"; the new generation is active all the same) and names its
#      cause in that log; of the service's data it has copied all or nothing.
#      The unit runs again before every start of the plugin, and the plugin
#      starts only after a run that ended well, so it never starts on an
#      empty state. With the cause gone, Start on the plugin's card is
#      enough (`sudo systemctl start mailroom-plugins-adopt@<id>` runs the
#      unit alone, to read its answer first). Every moved service has a unit
#      of its own: one that fails holds back the plugin of its service and
#      no other.
#      At a second attempt (the move was taken back and is made again) the
#      log has one of three things in place of the plain "copied":
#        "adopted before (…): nothing to do"
#            The plugin holds the copy of the earlier attempt, and the static
#            service has written nothing since: that copy is its data.
#        "… is the copy of an earlier move, which the plugin never wrote to
#        …: what it held is now …/<id>.before-adopt-<time>", then "copied"
#            The static service ran again after the first copy. That copy is
#            set aside and the data copied as it is now.
#        "adopted before, and BOTH sides have changed since", the unit FAILED
#            The plugin wrote to its copy AND the static service ran again.
#            Nothing is copied or moved, and the plugin does not start until
#            a person has chosen one of the two ("The way back").
#   3. Start the plugin: Start on its card. A plugin whose adoption unit
#      has not ended well (step 2) does not start, and its card shows it:
#      "Starting…", after three tries "Crashing", and in the card's log the
#      line "not started: this plugin replaced the static service <id> …",
#      which ends with the command for the adoption unit's log; the reason
#      and the way out are there. The plugin tries again by itself, 2 s
#      apart at first and 15 s in the end, and starts at the first try after
#      the cause is gone; Stop on the card ends the tries. With the plugin
#      running:
#        sudo mailroom-ctl status      "overlays 7 of 7 pages answer"
#      and for the service that was moved:
#        cobblemon-overlay   curl -s http://127.0.0.1:8082/api/state.json
#                            "attempt" and the "memorial" list (the graveyard)
#                            from before; on battlestation, `curl
#                            http://10.2.10.2:8082/healthz` answers, and the
#                            next game event shows in OBS
#        chat-cards          curl -s http://127.0.0.1:8787/healthz
#                            "cardsight_key": true at once; "cardsight_auth"
#                            and "pricecharting" true once "checks" reads
#                            "done" (false is a key that was refused: save it
#                            again on the plugin's card); a card scanned on
#                            the phone (http://10.2.10.2:8787/scan) shows in
#                            OBS
#        multichat           multichat giveaway status --port 8081
#                            the pool of step 1;
#                            multichat status --port 8081
#                            the YouTube key's source, Twitch IRC and EventSub
#                            with nothing in capitals;
#                            multichat fake follow --port 8081
#                            an alert in OBS; http://10.2.10.2:8081/giveaway
#                            opens from another device; and after a rehearsal
#                            `sudo mailroom-ctl status` has "webhook
#                            plugin-multichat: … delivered", no FAILING (the
#                            static service's line was "webhook multichat")
#      On the Plugins view each of the plugin's overlays reads "shadowed by
#      the host configuration": that is the intended state, OBS shows the
#      host's entry of the same name.
#   4. Later, as changes of their own: once every overlay of the three reads
#      "shadowed", the seven overlay entries can leave modules/mailroom (the
#      plugins' own of the same names take their place in OBS); then the five
#      Proton Pass entries and the three static modules can leave the streamer
#      profile.
#      And the old data directories (/var/lib/private/multichat,
#      /var/lib/private/chat-cards, /var/lib/cobblemon-overlay). While one of
#      them is there it is not a leftover, it is a SOURCE: the adoption unit
#      runs at every boot, every switch and every start of the plugin, and a
#      plugin directory without the marker is given the old directory's
#      data again. After Remove with "Also delete its data" and a new
#      install, the plugin does not come back empty but with the service's
#      data of the day of the move; after a restore of the plugin's
#      directory that left the dot file .adopted-from-static out, what was
#      restored is set aside as <id>.before-adopt-<time> and the old data
#      takes its place. So once a move is verified and the way back is no
#      longer wanted, end adoption for that service by renaming its old
#      directory away (the unit then finds nothing to adopt and leaves the
#      plugin what it has):
#        sudo mv /var/lib/private/multichat \
#          /var/lib/private/multichat.moved-<date>
#        sudo mv /var/lib/private/chat-cards \
#          /var/lib/private/chat-cards.moved-<date>
#        sudo mv /var/lib/cobblemon-overlay \
#          /var/lib/cobblemon-overlay.moved-<date>
#      (to go back after all, rename it back first). The renamed directories
#      and any /var/lib/private/mailroom-plugins/<id>.before-adopt-* are
#      deleted by hand when nobody wants them any more. Nothing deletes them
#      for you.
#
# The way back.
#   The plugin was never started: take the id out of replaceStatic and switch,
#   or boot the previous generation. The static service is back with its data
#   as it left it. The copy made in step 2 stays in
#   /var/lib/private/mailroom-plugins/<id>, with its marker, and needs no
#   attention: when the service is moved again, the adoption unit sees that
#   the static service has written since that copy was made and that the
#   plugin never wrote to it, renames it to <id>.before-adopt-<time> and
#   copies the data as it is then.
#
#   The plugin has run: Stop it on its card FIRST, then take the id out and
#   switch, or boot the previous generation. A plugin that is still switched
#   on runs there too: whether or not the switch stops its unit, mailroomd
#   starts a switched-on plugin whose unit is stopped, and so does a boot,
#   beside the static service. The two fight for the port, and two
#   multichats on one Twitch refresh token invalidate it for each other.
#   With the plugin stopped first, the static service is back with its data
#   from the moment of step 2; what the plugin did since is in the plugin's
#   directory. To carry that back, with both stopped:
#     sudo cp -a /var/lib/private/mailroom-plugins/<id>/. <the old directory>/
#   (the old directories are named in step 4; the marker file comes along and
#   means nothing there), then start the static unit.
#   When that service is moved again, both sides have changed since the copy
#   of step 2: the plugin wrote to it, and the static service ran after it.
#   No rule says which of the two is right, so the adoption unit FAILS at the
#   switch, copies and moves nothing, and the plugin does not start until one
#   is chosen. The unit's log line has both commands, spelled out:
#     to keep what the plugin has (what the static service wrote since stays
#     in the old directory, unused):
#       sudo touch /var/lib/private/mailroom-plugins/<id>/.kept-over-static
#     to give the plugin the service's data as it is now (the choice after
#     the carry-back above; what the plugin had is kept under the new name),
#     with the plugin stopped:
#       sudo mv -T /var/lib/private/mailroom-plugins/<id> \
#         /var/lib/private/mailroom-plugins/<id>.before-adopt-<time>
#   then Start on the plugin's card. A plugin that was left switched on has
#   been trying all the while (its card: "Starting…", then "Crashing", step
#   3) and starts by itself at its next try after the `touch`; before the
#   `mv` it is stopped on its card, and Start follows. (Remove on the card
#   with "Also delete its data" also ends in the service's data at the next
#   install, and takes the install, its settings and its secrets along.)
#
#   If Twitch alerts stay off after a move in either direction: `multichat
#   status --port 8081` says what state the channel's token is in. Then a new
#   `multichat login`, and the new refresh token into the Proton Pass item
#   (static service) or into the plugin's "Twitch refresh token (seed)" field
#   (plugin).
#
# What it costs.
#   - The service is down from the switch of step 2 until Start in step 3.
#   - Its secrets leave Proton Pass's care. As a plugin's they are plain files
#     of mailroomd's, mode 0600, in /var/lib/mailroom/plugins/<id>/secrets:
#     not fetched from Proton, so a value rotated there has to be typed again
#     on the dashboard; not in the sealed cache; in the clear on the same disk
#     that holds the cache and the PAT, and in any backup of that directory.
#     (The five Proton entries are still fetched until step 4; the fetch only
#     notes that their units are not running.)
#   - Its settings leave this repository. They are state on the box, changed
#     on the dashboard, and plugin-defaults.nix matters only for a fresh
#     install. The version that runs is antlers', chosen by "Update", not by
#     this flake's lock.
#   - Installing and updating need the Internet and build on the box.
#   - The data exists twice from step 2 on, and nothing removes the original.
#     Until the old directory is renamed away (step 4) it is also what the
#     plugin is given again whenever its own directory has no marker: "Also
#     delete its data" does not leave a moved plugin empty at its next
#     install, it leaves it with the service's data of the day of the move.
#   - The `multichat` command on this box is this flake's pin while the server
#     is antlers': always pass `--port 8081`, and after an update of the
#     plugin a verb the older command does not know is the reason to bump the
#     input here.
#   - With cobblemon-overlay moved, nix-ld is no longer enabled on this box:
#     the static service's module was the only thing here that turned it on.
#
# ── First deploy, and the bring-up on the machine ───────────────────────────
# Nothing of the GPU path has run on this machine yet. The configuration below
# is where mailroom's guide (docs/GPU.md, "The way there") says to START;
# every further step is unlocked by a level of its validation kit passing ON
# THE BOX, and is marked NEXT below with the check that unlocks it. The order
# (the guide's section 9, "Bring-up"; each level prints what to prepare):
#    1. The first deploy comes from devbox, as root (step b below), with
#       `boot`, then a reboot.
#    2. sudo mailroom-gpu-check --level quick,host     everything PASS or SKIP
#    3. sudo mailroom-gpu-check --level nvenc          off air; N02: room for
#                                                      the 1440p60 plan?
#    4. obs.gpu.kit.dualFormatCheck = true, switch, then inside tmux with
#       inspector.twitch.tv open:
#       sudo mailroom-gpu-check --level stock-twitch   T01: Enhanced
#                                                      Broadcasting, T02: Dual
#                                                      Format
#    5. sudo mailroom-gpu-check --level display        the OBS desktop closed;
#       D01-D04, then raise the canvas (NEXT), switch, run it again
#    6. sudo mailroom-gpu-check --level outputs        inside tmux
#    7. sudo mailroom-gpu-check --level youtube        needs the test keys
#                                                      (NEXT); Y02: HEVC, Y03
#    8. twitch.encode = "enhanced" (NEXT), switch,
#       sudo mailroom-gpu-check --level twitch         W01-W04; W05 with Dual
#                                                      Format
#    9. sudo mailroom-gpu-check --level uplink         uploads stopped, the
#       test keys in and network.uplinkMbps set (both NEXT); U01
#   10. sudo mailroom-gpu-check --level soak           4 hours, ISO on
#   11. The reboot test (Reboot server on the dashboard, or `sudo systemctl
#       reboot`, off air): within two minutes everything is back without a
#       hand on it, and nothing is live (checklist l is the same reboot with
#       something running). Then a rehearsal against the real platforms, and
#       one before each show.
#   12. The reports stay in /var/lib/mailroom/gpu-check; run quick again after
#       every driver change.
# The off-air levels refuse to run while anything is live or recording. Over
# SSH run them inside tmux (installed for this), so a dropped connection does
# not cut a run short.
#
# ── First-boot checklist (what could not be checked off the box) ────────────
#   a. Before the first deploy. On the box, the three stream-key fields come
#      back: a missing or blank one now keeps mailroomd, and the dashboard
#      with it, from starting ("Stream keys" below). For each of 'Twitch',
#      'YouTube' and 'YouTube Vertical', a count well above 1:
#        sudo proton-secrets resolve --vault-name Cala-M-OS --item-title 'Stream Keys' --field 'Twitch' | wc -c
#      (`resolve` is also in the generation the box runs today; `sudo
#      proton-secrets doctor`, which lists every secret of the last fetch,
#      arrives with this one.) On devbox, where the first deploy is built,
#      root's nix can read the private input:
#        sudo nix flake metadata github:CalamooseLabs/mailroom
#      prints the flake's description and a Locked URL, not an HTTP 404
#      ("The private mailroom input" below says what to change when it is a
#      404).
#   b. The first deploy cannot be made on the box: evaluating this
#      configuration already needs the private input, and the token that
#      fetches it is delivered by the very generation being built (the box has
#      no git yet either). From devbox, whose root nix holds its own copy of
#      the token — the route hosts/tci-cloud uses for its updates:
#        sudo --preserve-env=SSH_AUTH_SOCK nixos-rebuild boot --flake .#broadcast \
#          --target-host hub@10.2.10.2 --sudo
#        ssh hub@10.2.10.2 sudo systemctl reboot
#      (devbox builds the system, the NVIDIA modules for this box's kernel
#      included, and copies it over.)
#   c. After the reboot, on the box:
#        systemctl status mailroom-secrets mailroom-auth mailroom-mediamtx \
#          mailroomd mailroom-obs mailroom-twitch-relay.socket \
#          mailroom-gpustat nvidia-persistenced
#      all active (mailroom-secrets: "active (exited)"), and
#        sudo mailroom-ctl status
#      says "off air", a "rendering" line with "(the card)" and "encoder
#      plan nvenc" — not SOFTWARE, not x264 — and no REBOOT NEEDED.
#      A mailroomd that is still "activating" after a minute is most likely
#      waiting for a stream key: `sudo proton-secrets doctor` lists every
#      secret of the last fetch, each with its reason.
#   d. The token now works on the box itself (afterwards "Rebuilding" above
#      is all it takes):
#        sudo nix flake metadata github:CalamooseLabs/mailroom
#      prints the flake's description and a Locked URL, not an HTTP 404.
#   e. This pin's OBS is 32.1.2; mailroom was verified with 32.2.2, and its
#      module warns about that at every evaluation. Mailroom's two flake
#      checks that tie it to an OBS (obs-mailroom's own tests, and
#      relay-obs-compat: OBS's code reading the Twitch relay's answers) do
#      build and pass against 32.1.2; the plugin inside the running OBS on
#      the card is what they cannot show. The kit's quick level (step 2)
#      must show Q07 PASS (mailroom's OBS plugin answers) and Q13 PASS (NVENC
#      registered); the dashboard's Outputs card must read "running:
#      single", with no alert "obs-mailroom unavailable". If the
#      plugin does not load, mailroom falls back to one encode for every
#      destination, without the vertical: then take OBS from the beta pin as
#      well (calamoose.beta.packages in modules/mailroom gains "obs-studio":
#      32.2.2, the verified one; the NVIDIA driver and the kernel stay where
#      they are).
#      One habit of 32.1.2 to know when reading `journalctl -u mailroom-obs`:
#      now and then it ends in "Trace/breakpoint trap" while it is being
#      STOPPED (seen off the box, in software rendering, about one stop in
#      five; an OBS 32.2.2 did not do it). The scene collection is saved
#      before that point and mailroom's launcher treats a requested stop as
#      clean either way, so nothing follows from it.
#   f. The two graphics: the board's own output (or an AMD card) drives the
#      console (the KVM), mailroom's X server must take the NVIDIA card. The
#      display level's D01 (step 5) settles it;
#      `sudo cat /run/mailroom-obs-state/renderer.json` shows
#      "mode": "nvidia-xorg" and an adapter naming the RTX PRO 4000.
#   g. A feed gets in. `sudo mailroom-ctl connect`, its SRT line for "live"
#      into the phone's encoder: `sudo mailroom-ctl status` then reads
#      "ingest live (main): online, … kbps". The same from battlestation's
#      OBS with the RTMP server and stream key of "battlestation": "ingest
#      battlestation: online". (That is the generated password, the auth
#      hook and the firewall in one go.)
#   h. The overlays under NVIDIA's X server: the dashboard's program picture
#      shows the chat column and, after `multichat fake follow --port 8081`
#      on the box, an alert; `sudo mailroom-ctl status` counts the overlay
#      pages that answer. OBS's browser draws pages on the CPU here (mailroom
#      starts it with the browser's hardware acceleration off); a blank
#      overlay whose service is up is the thing to report.
#   i. The software fallback: the display level's D05 (step 5) switches to
#      software rendering and back, and says whether this CPU keeps up.
#   j. From another device on the LAN: http://10.2.10.2:8740/ asks for the
#      token and opens. A 403 "host not allowed" means the name or address in
#      the browser is not one the dashboard answers to (api.allowedHosts
#      below; 10.2.10.2 itself is the router's DHCP reservation for this
#      box, see calamoose.mailroom.lanAddress). Then, off air, Restart OBS on
#      the dashboard's GPU card: OBS is back within about a minute. "Access
#      denied" there is polkit not letting mailroomd restart the unit, and
#      with it every recovery button of the dashboard: `journalctl -u polkit`.
#   k. multichat hears mailroom: start and end a rehearsal, then
#        sudo mailroom-ctl status      "webhook multichat: … delivered", no FAILING
#        multichat live --port 8081    "go-live boost: idle · 0/12 used today"
#      A rehearsal is not a public start, so nothing is looked for. After the
#      first real go-live the second line reads "go-live boost: ACTIVE …".
#      (A dropped event or two from a boot in which multichat came up after
#      mailroomd is no fault: the state is sent again. Once multichat is a
#      plugin the first line reads "webhook plugin-multichat: …".)
#   l. Nothing comes back on the air by itself: start a rehearsal, then
#        sudo systemctl reboot
#      (the dashboard's Reboot server refuses while one runs). After the boot
#      `sudo mailroom-ctl status` says "off air", and the dashboard's activity
#      log has "the server went down while rehearsing: not resumed after the
#      reboot".
#   m. The scratch array:
#        findmnt /recordings ; sudo ls -ld /recordings/mailroom-iso
#      an xfs on /dev/md…, and the directory mailroom:mailroom, drwxr-x---.
#   n. The console: at the KVM, log in as hub on tty1. That password is the
#      one typed at install; with no network it is the only way in.
#   o. The firmware: "restore on AC power loss" set to power on, or a power
#      cut leaves the box off until somebody walks to it. Cut the power once,
#      off air, to see it come back by itself.
#
# ── Setups: 1080p30 and the full one ────────────────────────────────────────
# What the box streams is one of these, changed off air and without a rebuild:
#   sudo mailroom-ctl setup default    1080p30, Twitch at 1080p beside it: what
#                                      this file sets, for an IRL stream, and
#                                      what the box starts with
#   sudo mailroom-ctl setup full       everything at once: YouTube at 2160p60
#                                      in HEVC, Twitch's Enhanced Broadcasting
#                                      at 1440p60, a vertical on both
#   sudo mailroom-ctl setup 4k60       YouTube at 2160p60, Twitch at 1080p60
#   sudo mailroom-ctl setup 1440p60    YouTube at 1440p60, Twitch at 1080p60
# A reboot and a rebuild go back to default. They are
# calamoose.mailroom.setups below.
#
# "full" has not run on this card with mailroom yet. Before a show does, these
# have to pass ON THE BOX, off air, in this order, inside tmux and with the OBS
# desktop closed. The first FAIL ends it: `sudo mailroom-ctl setup default`.
#   1. sudo mailroom-gpu-check --level quick,host,nvenc     (about 15 minutes)
#      N06 is the line that counts: everything at once. PASS: go on. A WARN
#      that names preset p5, or the YouTube vertical at 30 fps: put that into
#      setups.full below (obs.video.nvenc.preset, obs.vertical.fpsDivisor) and
#      rebuild. "only with Twitch's own transcoding": Creator Dashboard >
#      Settings > Stream has to show that for the channel; if it does not,
#      twitch.maxVideoTracks asks Twitch for fewer qualities.
#   2. sudo mailroom-gpu-check --level stock-twitch         (about 10 minutes)
#      T01: Twitch takes this card at 1440p with Enhanced Broadcasting.
#   3. sudo mailroom-ctl setup full
#      and after two minutes `sudo mailroom-ctl status`: "encoder plan nvenc",
#      no SOFTWARE.
#   4. sudo mailroom-gpu-check --level display,outputs      (about 12 minutes)
#      D04: OBS draws 4K in under half the time it has. O01: YouTube's stream
#      leaves as 3840x2160 at 60.
#   5. sudo mailroom-gpu-check --level twitch               (about 6 minutes)
#      W01-W05, in Twitch's bandwidth test, which nobody sees: the 1440p ladder
#      and Dual Format, accepted and steady.
#   6. The line. Everything together sends about 70 Mbit/s: 35 for YouTube, 12
#      for its vertical, about 22.5 for Twitch and the sound. With a third to
#      spare the line has to hold 91 Mbit/s of upload, measured wired, at the
#      hour of the show. (62 and 80 when Twitch transcodes for the channel.)
#      Set network.uplinkMbps below to what was measured.
#   7. All of it for real: YouTube's test keys in ("Left out until their
#      secrets exist" below), then `--level youtube,uplink`. That is the one
#      check that sends everything to both platforms at once, and nothing of
#      it is public. YouTube's keys on Variable resolution (YouTube Studio).
# Good to know: YouTube has no low-latency mode for 4K (chat answers come some
# seconds later), and an hour of it is about 16 GB on the boot disk, where the
# program recording stays for a day.
#
# ── Firewall ────────────────────────────────────────────────────────────────
# Open on the LAN, next to sshd's 22, multichat's 8081 and chat-cards' 8787
# (and cobblemon-overlay's 8082 for battlestation alone):
#   TCP  1935  RTMP ingest          UDP  8890  SRT ingest
#   TCP  1936  RTMPS ingest (RTMP inside TLS)
#   TCP  4455  obs-websocket gateway
#   TCP  8740  mailroom's dashboard and API
#   TCP  80    the same dashboard, through nginx on this box; 443 too, as
#              https://broadcast.calamooselabs.com
# 8081, 8787 and 8082 are opened twice over while the three run as static
# services: by their own modules, and by modules/mailroom for the plugins of
# the same ports (a plugin cannot open one). The rules are the same, so a
# service that is moved to a plugin keeps its port open to the same addresses.
# Nothing else of mailroom's is reachable: OBS's own websocket (4460) listens
# on every interface but is not opened, the rest is on loopback.
# The tunnel to the broadcast proxy (wg-mailroom, 10.3.10.2) is one more
# interface and NOT one more LAN. Of everything above, this is reachable
# through it:
#   TCP  8740  mailroom's dashboard and API, from 10.3.10.1 (the proxy's end)
#   UDP  8890, TCP 1936   SRT and RTMPS feeds from outside, from 198.18.0.0/15
#              (the addresses the proxy gives their senders)
# and everything else that arrives over it is dropped, whatever this host has
# open elsewhere, by a chain of its own ahead of the host's firewall
# (mailroom-tunnel-in; modules/mailroom-tunnel has the rules and why they
# stand even while the firewall is stopped). Nothing is forwarded between the
# tunnel and the LAN. The box opens no port for the tunnel either: it dials
# the proxy (udp 51820 there), and the answers are an established flow.
# So this box has one VPN, for the dashboard and remote feeds, and still no reverse proxy,
# and no TLS of its own but the RTMPS ingest's: https ends on the proxy, which
# speaks plain http to the dashboard inside the tunnel. Nothing else reaches
# the box from outside: the studio's router forwards nothing to it.
{
  lib,
  initialInstallMode,
  cala-m-os,
  ...
}: let
  import_users = ["streamer"];
  machine_type = "Workstation";
  machine_uuid = "B760-BROADCAST";
in {
  # Online (Proton Pass) secrets: fetched by a boot-time unit and at every
  # switch, and (cache.enable below) restored from a sealed last-known-good
  # copy before any service starts. modules/secrets has the whole boot story.
  # Consumed here:
  #   users/_core/secrets/default.nix -> admin_password (hub hashedPasswordFile)
  #   modules/multichat/secrets       -> youtube-api-key, twitch-client-secret,
  #                                      twitch-refresh-* (multichat)
  #   modules/chatcards/secrets       -> cardsight-api-key, pricecharting-token
  #                                      (chat-cards)
  #   modules/nix-github-token        -> nix-github-token and
  #                                      nix-github-token-CalamooseLabs (the
  #                                      access-tokens line in root's nix.conf,
  #                                      for the private mailroom input)
  #   this file (below)               -> stream-key-* (mailroomd: the keys of
  #                                      the three destinations)
  # mailroom's ingest passwords, its dashboard token and the proxy token are
  # NOT here: the box generates them itself (modules/mailroom,
  # mailroom-secrets.service). Nor is the tunnel's WireGuard key
  # (modules/mailroom-tunnel: /var/lib/wireguard/mailroom.key, made at the
  # first start; only its public half is written down, in settings.nix).
  # multichat's three and chat-cards' two are read by the STATIC services
  # only. A service that has been moved to a mailroom plugin takes its
  # secrets from the plugin's fields on the dashboard, typed there once
  # (header, "Moving multichat, chat-cards and cobblemon-overlay to
  # plugins"); the entries here are then fetched for nobody until they are
  # taken out.
  calamoose.enableSecrets = "online";

  # 2.0.0: the box changes roles. 1.x was the desktop production and then the
  # headless services host; from here on it is the GPU mailroom host. The
  # label (`cat /run/current-system/nixos-version`, and the boot-menu entry)
  # starts with cala-2.0.0 once this configuration is the one that booted.
  calamoose.version = "2.0.0";

  # The installer-seeded PAT (same pattern as `ai`): the file the fetch logs in
  # from whenever this box has no usable Proton session. The installer seeds it
  # to /var/lib/proton-pass-cli/pat when you supply a PAT at the prompt (or
  # pre-provision one with `flash-iso --with-pat`). A session made from it
  # persists here (persistent root) and is reused, but not for ever: Proton can
  # drop it, and a power cut shortly after a login can leave its files unusable.
  # The fetch then logs in from this file again, and having it is also what
  # lets the fetch throw such a session away by itself; with no PAT that repair
  # is by hand (`sudo proton-secrets repair --force`, then `sudo proton-secrets
  # login`). The session is NOT tied to the machine — it is bound to neither the
  # machine-id nor the hostname — so nothing needs redoing when those change.
  # A PAT expires (one year at most) and can be deleted from the account. When
  # Proton rejects it the fetch unit stops with exit 78 and stays failed —
  # `systemctl status proton-secrets-fetch`, and `sudo proton-secrets doctor`
  # says pat-invalid — until this file holds a valid one and `sudo
  # proton-secrets repair`, then `sudo proton-secrets refresh`, have been run.
  # Give this box a long-lived PAT of its own, not whatever the install media
  # carried (wiki: ISO-Installer).
  #
  # Applied as a conditional import — NOT
  # `services.proton-secrets.patFile = mkIf (!initialInstallMode) …` — because the
  # option-existence check fires on the definition path regardless of the mkIf
  # condition, so during the minimal-install pass (where the proton-secrets module
  # is absent) mkIf would still error "option does not exist". lib.optional drops
  # the definition entirely there. Everything of mailroom's rides the same
  # block: its options, and the modules that declare them, exist only in the
  # full configuration.
  imports =
    [
      (import ../_core/default.nix {
        users_list = import_users;
        machine_type = machine_type;
        machine_uuid = machine_uuid;
        # nix-github-token = the PAT that lets Nix fetch the PRIVATE mailroom
        # flake input at eval time (keyed by the user PROFILE, as on tci-cloud).
        # mailroom-tunnel = this box's end of the WireGuard link to the
        # broadcast proxy; calamoose.mailroom.proxy.enable (below) turns it on.
        extra_user_modules = {streamer = ["nix-github-token" "mailroom-tunnel"];};
      })
    ]
    ++ lib.optional (!initialInstallMode) ({config, ...}: {
      services.proton-secrets.patFile = "/var/lib/proton-pass-cli/pat";

      # Secrets are best-effort on this box: a switch that could not read every
      # secret installs what it did read, keeps the previous value of the rest,
      # warns and goes through (the default would change nothing and fail the
      # switch), so a Proton hiccup or one bad vault field never blocks a
      # deploy. The boot-time unit behaves this way whatever is set here, and
      # reports through its exit code instead. What that unit can still change
      # is how a switch ENDS: switch-to-configuration lists every unit that is
      # failed, or retrying after a failure, when it finishes, and then exits
      # 4 ("the following units failed: proton-secrets-fetch.service") — the
      # new generation is active all the same; `sudo proton-secrets doctor`
      # says what the unit is unhappy about. This is not what keeps the boot
      # safe: the fetch is skipped inside the initrd whatever it is set to (the
      # gen2 "no usable init" hang, see machines/workstations/TRX50-SAGE).
      services.proton-secrets.failClosed = false;

      # Keep a sealed last-known-good copy of every secret on disk and restore
      # it before any service starts (proton-secrets-restore.service). What it
      # buys an always-on box: multichat's and chat-cards' secrets and the
      # stream keys are there at boot with the values last read from Proton,
      # without waiting for it; an expired PAT, a broken session or a Proton
      # or internet outage does not leave the stream box without them at its
      # next power cycle; and a secret rotated in Proton Pass still arrives
      # with the next successful fetch, which also restarts the units named in
      # its restartUnits.
      # What it costs, honestly: the secrets now exist at rest. They are
      # encrypted by systemd-creds with the host key,
      # /var/lib/systemd/credential.secret — which lives on the same
      # unencrypted disk as the cache, and as the PAT. So this protects a copy
      # of /var/lib/proton-secrets-cache that leaves the box on its own (a
      # backup, a stray rsync); it does NOT protect a stolen disk — but a
      # stolen disk gives the vault away regardless: the PAT on it opens it.
      # A secret revoked in Proton also stays usable from the cache until the
      # next successful fetch replaces it.
      services.proton-secrets.cache.enable = true;

      # ---- The private mailroom input ---------------------------------------
      # CalamooseLabs/mailroom is a PRIVATE repository, so nix needs a GitHub
      # token to evaluate this host at all. Two Proton items hold one (vault
      # Cala-M-OS, field secret): nix-calamooselabs-token for CalamooseLabs,
      # the owner of mailroom, and nix-github-token, the item tci-cloud reads,
      # for The-Company-Inc-Nerds (bookkeeper, cobblemon-initiative) and the
      # rest of github.com. The secrets facade fetches both,
      # nix-access-tokens.service merges them, and nix.conf !includes the
      # result. The files are root's: ROOT's nix on this box fetches the
      # input, which is why rebuilds here are `sudo nixos-rebuild` (header,
      # "Rebuilding"). modules/nix-github-token has the rest. The installer's
      # cala-nix-token reads the same two items (iso/tools.nix).
      # devbox, which builds the first deploy, has its own copy of the line:
      # the agenix file modules/nix-github-token/secrets/nix-github-token.age.
      # It has to open CalamooseLabs/mailroom too (checklist a). With one
      # fine-grained token per owner that is a line with both, the owners
      # written as in flake.nix:
      #   access-tokens = github.com/The-Company-Inc-Nerds=github_pat_… github.com/CalamooseLabs=github_pat_…
      # A box that is ever reinstalled goes through `sudo cala-reinstall`,
      # which carries this box's own token line and its Proton PAT into the
      # installer, and installs the DEFAULT branch — merge first.
      programs.nix-github-token = {
        enable = true;
        ownerItems.CalamooseLabs = "nix-calamooselabs-token";
      };

      # ---- Stream keys ------------------------------------------------------
      # Stream keys for The Company, Inc. — one Proton Pass item ("Stream
      # Keys", vault Cala-M-OS) with a field per destination, read by mailroomd
      # as the keys of its three destinations (below).
      # Root-only: no owner, group or mode is set, so the facade passes none on
      # and the backend's default applies, root:root 0400. mailroomd takes them
      # through LoadCredential=, which systemd reads as root when the unit
      # starts.
      # That makes them start-up requirements: while ONE of the three files is
      # missing mailroomd does not start, and with it the dashboard and stream
      # control are down (it retries every 3 s, for as long as it takes, and
      # comes up within seconds of the file appearing). On this box the files
      # are restored from the sealed cache before any service starts, so that
      # is the state only of a key that was never read at all: a missing,
      # renamed or blank field. The fetch reports such a secret by name — in
      # `sudo proton-secrets doctor` (the per-secret lines of the last fetch,
      # each with its reason), in /run/proton-secrets.status, and in
      # `systemctl status proton-secrets-fetch`, which is not active until
      # every secret was read. A switch is not stopped by it: its fetch step
      # only warns (failClosed above). To check a field without printing it —
      # the count should be well above 1; 0 or 1 means it came back empty:
      #   sudo proton-secrets resolve --vault-name Cala-M-OS --item-title 'Stream Keys' --field 'YouTube Vertical' | wc -c
      #
      # restartUnits: a key replaced in Proton Pass arrives with the next
      # fetch (a boot, a switch, `sudo proton-secrets refresh`), and the fetch
      # then restarts mailroomd, which reads its credentials only when it
      # starts. A restart of mailroomd does not end a running show (mailroom's
      # README, "Restarts, reboots and late secrets"), but the destination
      # whose key changed has to connect anew with it: replace keys off air.
      # No ordering onto the fetch unit, as for every consumer
      # (modules/secrets).
      calamoose.secrets = let
        streamKey = field: {
          vaultName = "Cala-M-OS";
          itemTitle = "Stream Keys";
          inherit field;
          restartUnits = ["mailroomd.service"];
        };
      in {
        "stream-key-twitch" = streamKey "Twitch";
        "stream-key-youtube" = streamKey "YouTube";
        "stream-key-youtube-vertical" = streamKey "YouTube Vertical";
      };

      # ---- The NVIDIA card, as mailroom's GPU guide wants the host ----------
      # machines/modules/nvidia-gpu (shared with the other NVIDIA machines)
      # already gives this one what the guide's section 1 asks first: the
      # driver selected with no X server or display manager on the host, the
      # OPEN kernel modules (the only ones a Blackwell card runs on),
      # modesetting, and nvidiaPackages.stable — on this pin 595.80, the
      # production branch the guide names. What it lacks or sets otherwise is
      # set here, for this host only:
      hardware.nvidia = {
        # Asserted by mailroom's module. Keeps the card initialised between
        # OBS starts: OBS's own NVENC check gives up after 2.5 s, a cold GPU
        # can take longer, and OBS would then run without NVENC.
        nvidiaPersistenced = true;
        # nixpkgs turns it on by default and mailroom's module warns while it
        # is: nvidia-vaapi-driver only decodes, and OBS does not use it.
        videoAcceleration = false;
        # The settings GUI of a desktop; there is no session to open it in.
        # (The shared module turns it on, hence the force.)
        nvidiaSettings = lib.mkForce false;
      };
      # 32-bit GL is for Steam and Wine. Both GPU modules ask for it because
      # their other machines game; nothing in the streamer profile is a 32-bit
      # program, and the guide's host has none. Off, the driver's 32-bit half
      # leaves the closure, one thing less to line up at a driver change.
      hardware.graphics.enable32Bit = lib.mkForce false;
      # (The console needs nothing from here: the board's own video output, or
      # an AMD card in its place, loads its kernel driver by itself.)

      # ---- /recordings: the scratch array, for mailroom's ISO takes ---------
      # The RAID0 array (disko mounts it at /recordings, nofail) holds the ISO
      # recordings: each ingest as it arrived, for the edit — disk, not CPU,
      # about 0.45 GB per hour for every Mbit/s of a feed. The PROGRAM
      # recording is not here: with Twitch on its own encode MediaMTX writes it
      # to /var/lib/mailroom/recordings on the boot disk and deletes it after a
      # day (recording.deleteAfter).
      #
      # nofail means the array is not ordered before local-fs.target, and may
      # be missing altogether. Three things follow:
      #   - tmpfiles alone would race the mount: a directory it made on the
      #     boot disk is covered when the array mounts over it. So the
      #     directory is asserted by a unit bound to the mount, and only when
      #     /recordings really is a mount point. It also takes the array's
      #     root back from hub, whose scratch disk it was for the desktop OBS.
      #   - mailroom's units are ordered AFTER the mount — ordered, not
      #     dependent: with the array there they start once it is mounted (so
      #     their sandboxes see the real directory), with a member missing
      #     they start once the device timeout has passed (30 s, disko.nix).
      #     The stream is never held up for a recordings disk.
      #   - without the array ISO does not stop: mailroom's own tmpfiles rule
      #     makes the directory on the boot disk and the takes land there,
      #     within maxSizeGB and never below 5 GB free. Once the array is back
      #     (reboot off air) they sit hidden under the mount point;
      #     `sudo umount /recordings`, off air, shows them.
      systemd.tmpfiles.rules = ["d /recordings 0755 root root -"];
      systemd.services.mailroom-recordings = let
        m = config.services.mailroom;
      in {
        description = "Mailroom: the ISO directory on the scratch array";
        wantedBy = ["recordings.mount"];
        after = ["recordings.mount"];
        before = ["mailroom-mediamtx.service" "mailroomd.service" "mailroom-obs.service"];
        unitConfig.ConditionPathIsMountPoint = "/recordings";
        serviceConfig.Type = "oneshot";
        script = ''
          chown root:root /recordings
          chmod 0755 /recordings
          install -d -m 0750 -o ${m.user} -g ${m.group} ${m.recording.iso.directory}
        '';
      };
      systemd.services.mailroom-mediamtx.after = ["recordings.mount"];
      systemd.services.mailroomd.after = ["recordings.mount"];
      systemd.services.mailroom-obs.after = ["recordings.mount"];

      # ---- mailroom on this host ----------------------------------------------
      # modules/mailroom has what any host would want (the LAN dashboard, the
      # generated secrets, the overlays, multichat's hint). Here: this box's
      # addresses, its second feed, the card, and the three destinations.
      calamoose.mailroom = {
        # 10.2.10.2 (settings.nix). Nothing here assigns it: the box is on
        # DHCP and the address is the router's reservation for it. It is
        # baked into what `mailroom-ctl connect` and the dashboard's connect
        # panel print and into the names the dashboard answers to, so a box
        # that comes up under another address still takes feeds and SSH
        # there, but its dashboard answers 403 "host not allowed" until the
        # reservation (or settings.nix) is put right.
        lanAddress = cala-m-os.ip.studio.broadcast;
        # battlestation's game feed over the LAN — what the HDMI capture card
        # was for the desktop OBS. A feed of its own, with its own password;
        # it never drives the automatic switching (that is "live").
        extraIngests = ["battlestation"];
        # Feeds over RTMPS too (tcp 1936), under broadcast.calamooselabs.com
        # with a Let's Encrypt certificate the box renews by itself
        # (modules/mailroom, "RTMPS"). Before it is of use: the Proton Pass item
        # "cloudflare-dns-token" (vault Cala-M-OS, field "secret": a Cloudflare
        # token for that zone's DNS alone) and a DNS record that leads the name
        # to 10.2.10.2. Without the item the box runs as before, and RTMPS shows
        # a certificate that encoders refuse. The switch that brings this
        # restarts MediaMTX once, and every feed reconnects: off air.
        rtmps.enable = true;
        # The dashboard without a port in the address: http://10.2.10.2/, and
        # https://broadcast.calamooselabs.com/ with the certificate and the DNS
        # record above. 8740 keeps working (modules/mailroom/default-ports.nix).
        defaultPorts.enable = true;
        # What `sudo mailroom-ctl setup <name>` changes to (header, "Setups");
        # `... setup default` is this file without any of them. 4K is in HEVC:
        # one H.264 stream of that size at 60 fps has to fit on a single
        # encoder engine of the card and by NVIDIA's figures barely does, and
        # YouTube asks 35 Mbit/s for HEVC where it asks 50 for H.264.
        setups = let
          force = lib.mapAttrsRecursive (_: lib.mkForce);
          uhd = {
            width = 3840;
            height = 2160;
            fps = 60;
            codec = "hevc";
          };
        in {
          "1440p60".services.mailroom = force {
            obs.video = {
              width = 2560;
              height = 1440;
              fps = 60;
            };
          };
          "4k60".services.mailroom = force {obs.video = uhd;};
          # Twitch is given 1440p, the most it takes, out of the 4K picture by
          # mailroom itself. The vertical canvas is on already: YouTube's
          # stream of it still goes out only when it is armed for the show,
          # Twitch's goes with Dual Format.
          full = {
            services.mailroom = force {
              obs.video = uhd;
              destinations.twitch.twitch = {
                encode = "enhanced";
                dualFormat = true;
              };
            };
            # Twitch's key is loaded by the relay too then.
            calamoose.secrets."stream-key-twitch".restartUnits = ["mailroom-twitch-relay.service"];
          };
        };
        # The dashboard from outside the LAN, through the broadcast proxy
        # (header, "From outside the LAN"). This is this box's half: its end
        # of the tunnel (modules/mailroom-tunnel, enrolled above), the proxy
        # token, and the public name among the names the dashboard answers
        # to. It is safe to deploy before the proxy exists: with
        # broadcastProxy.publicKeys.proxy and .endpoint still null in
        # settings.nix the tunnel has no peer, and mailroomd takes the proxy
        # token from an address nobody has. To take the public way in away
        # again, set this to false and switch: the tunnel interface goes at
        # the switch (its firewall chains at the next boot; they match
        # nothing until then) and mailroomd stops taking the proxy token.
        # The token file stays in /var/lib/mailroom-secrets.
        proxy.enable = true;
        # Mailroom plugins (header, "Plugins"). On, so that multichat,
        # chat-cards and cobblemon-overlay can each be INSTALLED as a plugin
        # ahead of its move. By itself this installs nothing and changes
        # nothing about the three static services: they keep running and keep
        # their ports, and an install of one of them ends stopped for as long
        # as its static service runs. What it adds to the box: the Plugins
        # view of the dashboard, the units and the build user behind it, the
        # firewall rules for the plugins' ports (the ones the static services
        # have already), and the Nix daemon at idle priority.
        plugins.enable = true;
        # Which of the three static services have been moved to plugins: none
        # yet. An id in this list is step 2 of "Moving multichat, chat-cards
        # and cobblemon-overlay to plugins" in the header, not the whole
        # move: its plugin is installed first (step 1), or the service is
        # gone until it has been. One id at a time, off air, cobblemon-overlay
        # first and multichat last. The ids are the plugins':
        # "cobblemon-overlay", "chat-cards", "multichat".
        plugins.replaceStatic = [];
      };

      services.mailroom = {
        # publicHost, what the dashboard's connect panel and the guest invites
        # print for encoders, is the module's: the LAN address until both keys
        # of the tunnel to the broadcast proxy are in settings.nix, the public
        # name from then on. `mailroom-ctl connect` then prints both.

        # More names the dashboard answers to, besides the LAN address, the
        # bare host name and, with proxy.enable, the proxy's public name
        # (modules/mailroom). Each is a name the LAN's resolver has to serve
        # for this box before it does anything; a browser that uses another
        # one gets 403 "host not allowed" (checklist j).
        api.allowedHosts = ["broadcast.local" "broadcast.calamos.family"];

        obs = {
          # OBS composites on the card and encodes with NVENC; when the GPU
          # path fails it falls back to software rendering by itself and says
          # so on the dashboard, until "Try GPU again" or a reboot.
          gpu.enable = true;

          # START: 1920x1080 at 30 fps in H.264 — the guide's starting canvas,
          # and all the software fallback can carry anyway.
          # NEXT (display level, D01-D04 pass at this canvas):
          #   video = { width = 2560; height = 1440; fps = 60; };
          #   then switch and run the display level again. The overlays keep
          #   their place: OBS scales every item with the canvas.
          # NEXT (youtube level, Y02 — needs the test keys below):
          #   video.codec = "hevc";
          #
          # To try others without changing this: the setups above.
          video = {
            width = 1920;
            height = 1080;
            fps = 30;
            codec = "h264";
          };

          # The portrait canvas (1080x1920) for YouTube's vertical stream, and
          # later Twitch's Dual Format. The guide allows it from the start: it
          # is only drawn on the card with NVENC, and its destination is
          # paused, and says so, whenever OBS is in software rendering.
          # NEXT (nvenc level, only if N02 says NVENC is short of headroom):
          #   vertical.fpsDivisor = 2;
          vertical.enable = true;

          # NEXT (bring-up step 4, for the stock-twitch run only; it compiles
          # the kit's patched Aitum Vertical on the box, and can go again
          # afterwards):
          #   gpu.kit.dualFormatCheck = true;
        };

        destinations = {
          # Twitch on an encode of its own: one 1080p H.264 track at 6000
          # kbps, while the program goes to YouTube at YouTube's own rate
          # (10000 kbps at 1080p30). In a rehearsal Twitch gets the real key
          # as a bandwidth test, which it measures and never shows.
          # NEXT (stock-twitch T01, then the twitch level's W01-W04 in a
          # rehearsal): twitch.encode = "enhanced" — Twitch's Enhanced
          #   Broadcasting, the ladder Twitch answers (2K once the canvas is
          #   2560x1440). The relay then loads the key too, so the Twitch key
          #   above becomes
          #     "stream-key-twitch" = streamKey "Twitch" // {restartUnits =
          #       ["mailroomd.service" "mailroom-twitch-relay.service"];};
          # NEXT (T02 and W05, with "enhanced"): twitch.dualFormat = true;
          twitch = {
            platform = "twitch";
            streamKeyFile = config.calamoose.secrets."stream-key-twitch".path;
            twitch.encode = "single";
          };

          # YouTube gets the program. In YouTube Studio set the key's
          # resolution to Variable: it changes with the canvas, and on a
          # fallback to software rendering. A rehearsal skips YouTube until it
          # has a test key (below).
          youtube = {
            platform = "youtube";
            streamKeyFile = config.calamoose.secrets."stream-key-youtube".path;
          };

          # YouTube's second (Encoder) key: the vertical canvas's stream; a
          # key of its own, set to Variable resolution like the main one.
          # Armed per broadcast (the default for it): YouTube takes the
          # vertical only when the broadcast was set up for it before it
          # started, so it is off until Arm is pressed, off air.
          # NEXT (youtube level, Y03, if YouTube keeps Encoder selected from
          # one broadcast to the next): arm = "always";
          youtube-vertical = {
            platform = "youtube";
            feed = "vertical";
            streamKeyFile = config.calamoose.secrets."stream-key-youtube-vertical".path;
          };
        };

        # ISO: every ingest recorded as received, while live (the default
        # mode), onto the scratch array. 200 GB is the guide's starting
        # budget; the oldest takes go first, and everything after 7 days.
        # NEXT (soak level, S1, and a real show's worth of takes): size
        # maxSizeGB to the array — battlestation's feed weighs far more than
        # the phone's.
        recording.iso = {
          enable = true;
          directory = "/recordings/mailroom-iso";
          maxSizeGB = 200;
        };

        # NEXT (before the uplink level; U01 measures the real figure): the
        # line's sustained upload in Mbit/s. The dashboard then compares what
        # the show plans to send against it.
        #   network.uplinkMbps = <Mbit/s>;
      };

      # ---- Left out until their secrets exist --------------------------------
      # Two things the guide's configuration has need vault entries nobody has
      # made yet. Both are written as OPTIONAL secrets, so a missing item is
      # reported by the fetch and never fails it — but mailroomd loads each as
      # a credential, and does not start while a declared file is missing.
      # So: create the field first, check it (the `resolve … | wc -c` line
      # above), and only then add the lines, inside this block.
      #
      # YouTube's rehearsal keys. With them a rehearsal sends YouTube's main
      # and vertical streams to a private test broadcast instead of skipping
      # YouTube, the kit's youtube level has something to check (it leaves
      # out a YouTube destination that rehearsals skip) and its uplink level
      # measures the line (without them it sends to the kit's own sinks on
      # loopback: the encoders, not the uplink). That is what unlocks HEVC
      # (Y02) and arm = "always" (Y03). In YouTube Studio: a private test
      # broadcast with dual stream on, Encoder as its vertical source, and two
      # keys of its own, both set to Variable resolution; the keys go into two
      # new fields of the "Stream Keys" item.
      #   calamoose.secrets."stream-key-youtube-test" = {
      #     vaultName = "Cala-M-OS"; itemTitle = "Stream Keys"; field = "YouTube Test";
      #     optional = true; restartUnits = ["mailroomd.service"];
      #   };
      #   calamoose.secrets."stream-key-youtube-vertical-test" = {
      #     vaultName = "Cala-M-OS"; itemTitle = "Stream Keys"; field = "YouTube Vertical Test";
      #     optional = true; restartUnits = ["mailroomd.service"];
      #   };
      #   services.mailroom.destinations.youtube.rehearsal = {
      #     mode = "testKey";
      #     streamKeyFile = config.calamoose.secrets."stream-key-youtube-test".path;
      #   };
      #   services.mailroom.destinations.youtube-vertical.rehearsal = {
      #     mode = "testKey";
      #     streamKeyFile = config.calamoose.secrets."stream-key-youtube-vertical-test".path;
      #   };
      #
      # The alert webhook. mailroom's alerts (a destination down, a fallback
      # to software rendering, NVENC gone, Reboot needed, the ISO disk) show
      # on the dashboard either way; with a webhook they also reach a phone
      # nobody is holding the dashboard on. The secret is the whole URL of a
      # private ntfy topic (or a Discord webhook, format = "discord").
      #   calamoose.secrets."mailroom-alert-url" = {
      #     vaultName = "Cala-M-OS"; itemTitle = "mailroom-alert-url"; field = "secret";
      #     optional = true; restartUnits = ["mailroomd.service"];
      #   };
      #   services.mailroom.alerts.webhook = {
      #     urlFile = config.calamoose.secrets."mailroom-alert-url".path;
      #     format = "ntfy";
      #   };
    });

  networking.hostName = "broadcast";

  # ---- Headless -----------------------------------------------------------
  # Core turns greetd on for every host (hosts/_core/configuration.nix). There
  # is no session to start here, so it is forced off — the switch `ai`,
  # `cala-web` and modules/tci-server use. Without it the system boots to
  # multi-user.target and tty1 carries a plain getty: a login prompt, no
  # autologin. That prompt is the local way in when the network is not there;
  # hub logs in with the password typed at install (wiki: ISO-Installer — the
  # admin_password secret only seeds an account that is created while the
  # file is readable). Day to day the box is reached over SSH with hub's keys
  # (users/streamer/public_keys), and sudo asks for no password.
  services.greetd.enable = lib.mkForce false;

  # Physical power button: a short press is a clean shutdown. logind handles
  # the key itself and has systemd power the machine off, so every service
  # gets its stop signal and the filesystems are unmounted before the power
  # goes. That is logind's default; it is written down because this box
  # depends on it — there is no session and no screen to shut it down from,
  # and somebody standing in front of it has only this button.
  services.logind.settings.Login.HandlePowerKey = "poweroff";

  # Always on. The services here have to be there whenever a stream starts
  # and nobody sits at this box to wake it, so the machine must never put
  # itself to sleep. Nothing in the streamer profile asks for sleep, but that
  # is an absence, not a guarantee: one `systemctl suspend` or a future module
  # would take the services down until someone walked to the box. sleep.conf
  # makes every sleep verb fail instead. Coming back by itself after a power
  # cut is the other half and lives outside this repo: the firmware's
  # "restore on AC power loss" must be set to power on (after that every
  # service here starts unattended; none of them waits for a login).
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };

  # Core's nix-gc is daily at midnight with Persistent=true and a three-day
  # horizon, which is wrong for this box two ways. A missed midnight run fires
  # at the next boot, i.e. while the box is being brought up for a stream. And
  # a box that is rebuilt once in a while loses every older generation after
  # three days, while their boot-menu entries stay (configurationLimit below)
  # and point at inits that are gone, so the known-good generation this host
  # keeps the menu visible for is not there when it is needed.
  # Weekly, off air, a month of generations, never caught up at boot.
  nix.gc = {
    dates = lib.mkForce "Mon 05:00";
    options = lib.mkForce "--delete-older-than 30d";
    persistent = false;
  };

  # Boot visibility + recoverability. A stage-1 failure on this box once showed
  # only a bare "no usable init" — the console was silenced (loglevel=0, from
  # core's consoleLogLevel = 0) and the hidden boot menu (core timeout 0) made
  # picking a working generation needlessly hard on a machine that's rarely at
  # hand. Keep boot visible here; a stream box boots off-air anyway.
  boot.plymouth.enable = false; # no splash painting over the console
  boot.consoleLogLevel = lib.mkForce 6; # emits loglevel=6, last-wins over core's 3/0
  # Stage-1 is systemd-based (boot.initrd.systemd), so core's quiet/
  # rd.systemd.show_status=false would still hide unit status — and its
  # boot.shell_on_fail is a scripted-initrd param that is inert here. mkAfter
  # wins (later rd.systemd.show_status overrides the earlier one), and
  # emergencyAccess is the systemd-initrd equivalent of shell_on_fail: on a
  # stage-1 failure drop to a root emergency shell (physical-access box).
  boot.kernelParams = lib.mkAfter ["rd.systemd.show_status=true" "systemd.show_status=true"];
  boot.initrd.systemd.emergencyAccess = true;
  boot.loader.timeout = 5; # core defaults 0 (hidden menu)
  boot.loader.systemd-boot.configurationLimit = 10; # bounded, keeps fallback gens
}
