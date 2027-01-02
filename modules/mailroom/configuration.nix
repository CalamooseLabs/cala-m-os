# mailroom — the stream relay with a real OBS on the server. MediaMTX takes the
# feeds in, an OBS that mailroom starts and drives composes them, and the
# program goes out to Twitch and YouTube; mailroomd switches scenes on the
# feed's bitrate and serves the dashboard. It IS the production on a host that
# enrols it (broadcast, streamer profile): there is no desktop OBS beside it.
# Upstream is the reference for everything below: its README, and docs/GPU.md
# for a host with an NVIDIA card.
#
# Nobody sits at the box. It is run from other devices on the LAN:
#
#     http://<host>:8740/     the dashboard: go live, rehearse, end, the scenes
#                             and their layout editor, the destinations, the
#                             OBS desktop in the browser, the GPU card. Log in
#                             with any user name and the token as the password.
#                             With calamoose.mailroom.defaultPorts.enable also
#                             http://<host>/ and https://<rtmps.host>/
#                             (./default-ports.nix).
#     ws://<host>:4455        obs-websocket for remote-control apps (Moblin,
#                             Stream Deck, Companion), through mailroom's
#                             gateway; the password is on the dashboard
#                             (Setup > Remote control)
#     sudo mailroom-ctl ...   over SSH: connect | status | live | stop | scene
#                             | setup
#
# and, where a host turns calamoose.mailroom.proxy.enable on, from anywhere:
#
#     https://<domain>/       the same dashboard through the login proxy, with
#                             an account of the proxy ("From outside the LAN")
#
# ── How a feed gets in ──────────────────────────────────────────────────────
# Every ingest is a MediaMTX path with a user (its own name) and a password:
#
#     srt://<host>:8890?streamid=publish:<ingest>:<ingest>:<password>&pkt_size=1316
#     rtmp://<host>:1935/<ingest>?user=<ingest>&pass=<password>
#
# and, where a host turns calamoose.mailroom.rtmps.enable on, the RTMP one over
# TLS, under the name its certificate has ("RTMPS" below):
#
#     rtmps://<rtmps.host>:1936/<ingest>?user=<ingest>&pass=<password>
#
# `sudo mailroom-ctl connect` prints them all for every ingest with the real
# passwords, next to the dashboard's address and token. "live" is the MAIN
# ingest (the phone, or an IRL encoder): its bitrate is what switches between
# the scenes Ingest, Ingest Low-bitrate and Ingest Offline. A host names more
# ingests in calamoose.mailroom.extraIngests. OBS gets each one as a media
# source under the ingest's name (hidden, in the Ingest scene); none of them
# drives the switching and none gets a scene by itself, so a show made from one
# is a scene you build once: Open OBS desktop, add a scene, add the existing
# source to it (and the Overlay sources wanted), then take that scene on the
# dashboard. Taking any scene but the three Ingest ones pauses the switching
# until Auto.
#
# ── RTMPS ───────────────────────────────────────────────────────────────────
# calamoose.mailroom.rtmps.enable opens a third way in, tcp 1936: RTMP inside
# TLS. RTMP and SRT stay as they are. An encoder checks the certificate, so the
# feed has to be sent to the NAME in it (rtmps.host), never to the address.
#   The certificate   Let's Encrypt's, ordered and renewed on this box by
#              security.acme the way the homelab host gets its wildcard
#              (services/certs): DNS-01 through Cloudflare, so nothing has to
#              reach this box from the Internet. It is a certificate of its
#              own, for that one name: services/certs itself is not used here,
#              it turns the box's DNS caching off and Caddy on.
#              A renewal ends with a reload of mailroom-mediamtx, which takes
#              the new certificate with every feed staying connected.
#   The token  Proton Pass, vault Cala-M-OS, item "cloudflare-dns-token",
#              field "secret": a Cloudflare API token that may edit the DNS of
#              the one zone rtmps.host is in, and nothing else. The bare
#              token, without a NAME= in front. It is an optional secret: while
#              it is missing, the listener runs on the self-signed placeholder
#              security.acme makes at the first boot, encoders refuse it, and
#              nothing else on the box is affected.
#   The name   has to lead to this box on the LAN: one DNS record for
#              rtmps.host with the LAN address, on the router or, DNS-only
#              (grey cloud), at Cloudflare.
#   Trouble    systemctl status acme-order-renew-<rtmps.host>
#              echo | openssl s_client -connect <rtmps.host>:1936 2>/dev/null | openssl x509 -noout -issuer -enddate
#              ("minica" as the issuer is the placeholder.)
#
# ── A stream day ────────────────────────────────────────────────────────────
#   1. Start the encoder. The dashboard's Live view shows the feed's bitrate.
#   2. "Before you go live" lists what needs a look (the feed, OBS, each
#      destination's key, the GPU). Rehearse runs the whole show with nothing
#      public — Twitch receives it as a bandwidth test, every other destination
#      is skipped — and ends by itself after 30 minutes.
#   3. Go live. From a rehearsal the same button (after a question) makes it
#      the show.
#   4. Scenes are one tap: BRB, Starting soon, Ending, Privacy, Auto.
#   5. End stream.
# After a reboot nothing is on the air, records or stays armed by itself
# (output.resumeAfterReboot below); the show starts when a person says so.
#
# ── From outside the LAN ────────────────────────────────────────────────────
# calamoose.mailroom.proxy.enable puts the dashboard behind the broadcast
# proxy: a small public server (hosts/broadcast-proxy, which has the runbook)
# where people sign in with an account of their own, and which forwards what
# they do to this box over a WireGuard tunnel (modules/mailroom-tunnel). The
# switch does four things here:
#   - this end of the tunnel (10.3.10.2; the box dials out, nothing is
#     forwarded on the router), fenced so that the proxy reaches tcp 8740, the
#     dashboard, and the ingest ports of broadcastProxy.feedPorts, and nothing
#     else on this box;
#   - api.trustedProxies = the proxy's end of the tunnel (10.3.10.1), the one
#     address the proxy token counts from;
#   - api.proxyTokenFile = a token generated on this box (below). A request
#     from the proxy that carries it is a signed-in person's: it needs no
#     dashboard token, and the activity log names the account. The dashboard
#     token itself never leaves this box;
#   - api.allowedHosts gains the public name (settings.nix,
#     broadcastProxy.domain): the proxy passes the Host header on as typed.
# Remote feeds (a guest, the phone out of the house) take the same way: the
# proxy passes what arrives on broadcastProxy.feedPorts (SRT and RTMPS) on to
# the ingests here, unopened, and mailroom asks for the ingest's password as
# always. From the deploy on that has both tunnel keys, publicHost is the public
# name, so the dashboard's connect panel and the guest invites print addresses
# that work from anywhere. In the studio use the LAN address all the same
# (`mailroom-ctl connect` prints both): the public one goes through the
# office's internet line and back.
#   RTMPS      checks the name in the certificate, rtmps.host. From outside,
#              that name has to lead to the proxy, and on the LAN to this box:
#              two records, the public one and one on the LAN's own resolver.
#   RTMP       without TLS is not passed on. An invite still prints that line
#              (mailroom knows one list of protocols): it works on the LAN only.
#   Plugins    the dashboard links a plugin's page under publicHost too, where
#              nothing answers: open it under the LAN address.
# The token is copied to the proxy once, without showing it (from a machine
# that reaches both):
#
#     ssh hub@<this box> sudo mailroom-ctl proxy-token | ssh hub@<proxy> sudo mailroom-proxy upstream-token
#
# An account of the proxy is a full operator: mailroomd knows no roles for the
# stream, so whoever the proxy lets in goes live, ends the show and reads the
# guest keys. Two things take an account that the proxy marks an ADMIN:
# managing plugins (services.mailroom.plugins.proxyAdminOnly, mailroom's
# default) and the OBS desktop. The desktop is the whole OBS window, and a
# script in it runs programs as mailroom-obs, which reach every service on
# this box's loopback, the plugins' own control endpoints among them: open to
# every account it would get round the rule for plugins. A plain account gets
# 403 for it and no link on the dashboard, and
# services.mailroom.api.proxyDesktop = false takes it from the admins too.
# The LAN side is unchanged: the token login on http://<host>:8740/ works as
# before, the desktop included, proxy or not.
#
# ── Secrets made on the box ─────────────────────────────────────────────────
# The ingest passwords and the dashboard token are in no vault:
# mailroom-secrets.service writes them once, before the mailroom units start,
# into /var/lib/mailroom-secrets (root, 0700), and they stay as they are across
# rebuilds and reboots:
#
#     api-token         48 lower-case letters and digits (mailroomd wants >= 16)
#     ingest-<name>     32 of the same (mailroom-auth wants 8-128 of the set
#                       MediaMTX takes; these also survive an RTMP URL)
#     proxy-token       48 of the same, only with calamoose.mailroom.proxy.enable
#                       (mailroomd wants >= 32, and not the api-token's value)
#
# The mailroom units read them through LoadCredential= when they start, and a
# unit whose file is not there yet just retries (none has a start limit). To
# replace one, off air — the encoder or the browser needs the new value:
#
#     sudo rm /var/lib/mailroom-secrets/ingest-live
#     sudo systemctl restart mailroom-secrets mailroom-auth    # an ingest password
#     sudo systemctl restart mailroom-secrets mailroomd        # the token
#
# and the proxy token the same way as the token (rm proxy-token, the same two
# units), followed by the copy above: until the proxy has the new one, every
# request through it ends in its "upstream-credential" error page. The people
# signed in at the proxy stay signed in.
#
# ── The other services on the box ───────────────────────────────────────────
# Wired here when their modules are enrolled next to this one:
#   multichat   is told when the show goes public and when it ends
#               (integrations.webhooks, over loopback), and its chat, alerts
#               and giveaway pages are overlays;
#   chat-cards  its card overlay;
#   cobblemon-overlay   the toasts, badge and graveyard pages.
# See "Overlays" below for where each one sits and how to show a hidden one.
# Each of the three can also run as a mailroom plugin instead (next part); the
# overlays are the same seven either way.
#
# ── Plugins ─────────────────────────────────────────────────────────────────
# A plugin is a mini server beside mailroom that is installed, configured,
# started, stopped, updated and removed on the dashboard (Plugins), with no
# rebuild: mailroom's own feature, services.mailroom.plugins, whose reference
# is upstream's docs. The list of what can be installed is a flake output of
# github:CalamooseLabs/antlers (mailroomPlugins), and it has multichat,
# chat-cards and cobblemon-overlay. A plugin is BUILT ON THE BOX when it is
# installed or updated (nix, from GitHub and cache.nixos.org): that is for off
# air. Each runs as a user of its own in mailroom-plugin@<id>.service, keeps its
# state in /var/lib/private/mailroom-plugins/<id>, and its settings and secrets
# are files of mailroomd's in /var/lib/mailroom/plugins/<id>.
#
# calamoose.mailroom.plugins.enable turns the feature on and adds what only
# the host can give:
#   - what an install of one of the three is filled in with
#     (./plugin-defaults.nix: port, the LAN switch, the settings; never a
#     secret), and that such an install ends STOPPED while the static service
#     of the same name still runs and holds the port;
#   - the firewall: a plugin cannot open a port. 8081 and 8787 for every
#     address, 8082 for battlestation alone, as the static services have them;
#   - the Nix daemon on idle CPU and disk scheduling, so that a plugin's
#     build does not take either from OBS. A `sudo nixos-rebuild` is not held
#     back by it: root builds outside the daemon.
# By itself that moves nothing: the three static services run on as before.
#
# calamoose.mailroom.plugins.replaceStatic = [ "<id>" ... ] is the move, one
# service at a time. For a service in the list:
#   - its static unit is switched off (services.<name>.enable, forced), and
#     for multichat the go-live webhook of this module goes with it: the
#     plugin brings a target of its own, "plugin-multichat";
#   - its overlays stay configured HERE, under the same names and on the same
#     loopback ports, so nothing changes in OBS whatever the plugin's state
#     is. The plugin's own overlays of those names show on the dashboard as
#     "shadowed by the host configuration";
#   - an install of its plugin now starts by default;
#   - mailroom-plugins-adopt@<id>.service, a unit of its own for each moved
#     service, copies the static service's data directory to the plugin's,
#     once, before mailroomd and before the plugin may start, and never
#     touches the original: the previous generation still boots with its
#     data. Every start of the plugin runs that unit first and goes on
#     only when its last run ended well, so a plugin of a moved service
#     does not start on an empty state when its copy failed, and the
#     plugins of the other services are not held by it. A plugin that is
#     switched on and held this way tries again by itself every few
#     seconds: its card reads "Starting", after three tries "Crashing",
#     its log says where to look, and it starts at the first try after the
#     cause is gone. A move that is taken back and made again is decided by
#     the unit, not by the first copy: it copies anew when the plugin never
#     wrote to that copy, and refuses until a person chooses when both
#     sides have changed ("Plugins: the data of a replaced static service"
#     below has every case).
# hosts/broadcast has the order to do it in, what to check and the way back.
#
# ── Ports (the defaults, as evaluated on broadcast) ─────────────────────────
#   open in the firewall   8890/udp SRT ingest, 1935/tcp RTMP ingest,
#                          1936/tcp RTMPS ingest (with rtmps.enable),
#                          8740/tcp dashboard + API, 4455/tcp obs-websocket
#                          gateway; 80/tcp and 443/tcp, the dashboard again
#                          (with defaultPorts.enable)
#   through the tunnel     8740/tcp alone, from the proxy's address (with
#                          proxy.enable; modules/mailroom-tunnel)
#   for the plugins        8081/tcp multichat and 8787/tcp chat-cards for every
#                          address, 8082/tcp cobblemon-overlay for battlestation
#                          alone (with plugins.enable; the same ports the
#                          static services open for themselves until they are
#                          moved)
#   every interface, NOT opened   4460/tcp OBS's own obs-websocket (it cannot
#                          bind loopback; only mailroomd and its validation
#                          kit talk to it)
#   loopback only          4461 Twitch relay, 9996 auth hook, 9997 MediaMTX API,
#                          9998 MediaMTX metrics, 8888 HLS preview, and 9995
#                          MediaMTX playback with ISO recording
{
  inputs,
  cala-m-os,
  lib,
  config,
  options,
  pkgs,
  ...
}: let
  cfg = config.services.mailroom;
  hostCfg = config.calamoose.mailroom;

  # What is generated on the box (mailroom-secrets.service, below).
  ingestPasswordFile = name: "${hostCfg.secretsDir}/ingest-${name}";
  apiTokenFile = "${hostCfg.secretsDir}/api-token";
  proxyTokenFile = "${hostCfg.secretsDir}/proxy-token";
  generatedIngests = ["live"] ++ hostCfg.extraIngests;

  # The login proxy (calamoose.mailroom.proxy.enable). Its public name and the
  # tunnel's addresses are settings.nix. `options.calamoose ? mailroomTunnel`
  # asks whether modules/mailroom-tunnel is enrolled on this host: its option
  # can only be set where it is declared, and a profile that enrols mailroom
  # without the tunnel must still evaluate.
  proxyDomain = cala-m-os.broadcastProxy.domain;
  hasTunnel = options.calamoose ? mailroomTunnel;

  # The sibling services, when their modules are enrolled on this host too.
  # `config.services ? x` asks whether the option exists at all: a profile that
  # enrols mailroom without them must still evaluate. A service that a plugin
  # has replaced (below) is switched off, so its `has...` is false as well.
  multichat = config.services.multichat;
  hasMultichat = config.services ? multichat && multichat.enable;
  chatCards = config.services.chat-cards;
  hasChatCards = config.services ? chat-cards && chatCards.enable;
  cobblemon = config.services.cobblemon-overlay;
  hasCobblemon = config.services ? cobblemon-overlay && cobblemon.enable;
  loopback = port: "http://127.0.0.1:${toString port}";

  # ---- Plugins (calamoose.mailroom.plugins) ----------------------------------
  pluginCfg = hostCfg.plugins;
  # The Company's values for the three plugins, by plugin id: port, lan and
  # settings (./plugin-defaults.nix; `start` is added below).
  pluginDefaults = import ./plugin-defaults.nix;
  # The three services a plugin can take over, by plugin id: the option the
  # static service is switched off with, its unit, and the directory its data
  # is in (the real one: for the two DynamicUser services /var/lib/<name> is
  # a symbolic link into /var/lib/private).
  staticServices = {
    multichat = {
      option = "multichat";
      unit = "multichat.service";
      dataDir = "/var/lib/private/multichat";
      runs = hasMultichat;
    };
    chat-cards = {
      option = "chat-cards";
      unit = "chat-cards.service";
      dataDir = "/var/lib/private/chat-cards";
      runs = hasChatCards;
    };
    cobblemon-overlay = {
      option = "cobblemon-overlay";
      unit = "cobblemon-overlay.service";
      dataDir = "/var/lib/cobblemon-overlay";
      runs = hasCobblemon;
    };
  };
  # `replaced <id>`: that service has been moved to its plugin on this host.
  replaced = id: pluginCfg.enable && lib.elem id pluginCfg.replaceStatic;
  # In the order they are moved in (hosts/broadcast): the one whose state can
  # be made again first, the one whose state cannot last.
  replacedIds = lib.filter replaced ["cobblemon-overlay" "chat-cards" "multichat"];
  pluginUnit = id: "mailroom-plugin@${id}.service";
  # One adoption unit per moved service ("Plugins: the data of a replaced
  # static service", below).
  adoptUnit = id: "mailroom-plugins-adopt@${id}.service";
  # Where that unit's script says that its last run for a service ended well:
  # a file <id>, which the plugin's unit looks for before it starts (the
  # gate). In /run, so that nothing of it is left after a boot.
  adoptStampDir = "/run/mailroom-plugins-adopt";

  # What the overlays of a service are built from: the static service's own
  # options while it runs, the plugin's defaults once the plugin has replaced
  # it. Both say the same today; the second does not need the static module.
  multichatPort =
    if replaced "multichat"
    then pluginDefaults.multichat.port
    else multichat.port;
  alertsTheme =
    if replaced "multichat"
    then pluginDefaults.multichat.settings.config.alerts.activeTheme
    else multichat.alerts.activeTheme;
  chatCardsPort =
    if replaced "chat-cards"
    then pluginDefaults.chat-cards.port
    else chatCards.port;
  cobblemonPort =
    if replaced "cobblemon-overlay"
    then pluginDefaults.cobblemon-overlay.port
    else cobblemon.port;

  # What ./plugin-defaults.nix names that the locked antlers does not have: a
  # plugin id that is not in its list, a setting the plugin does not declare.
  # (An antlers from before the plugin list has no `mailroomPlugins` output:
  # nothing can be compared then, and nothing is said.)
  catalogue = inputs.antlers.mailroomPlugins.plugins or {};
  unknownDefaults = lib.optionals (catalogue != {}) (lib.concatLists (lib.mapAttrsToList (
      id: entry:
        if !(catalogue ? ${id})
        then ["the plugin ${id}"]
        else
          map (key: "${id}'s setting ${key}")
          (lib.subtractLists (map (s: s.key) catalogue.${id}.settings) (lib.attrNames (entry.settings or {})))
    )
    pluginDefaults));

  # Overlay geometry is written down for a 1920x1080 canvas (half the 3840x2160
  # the studio scenes were laid out on) and scaled here to whatever canvas the
  # host configures, so a fresh layout lands in the same place on any 16:9
  # canvas. `at` rounds a position down, which keeps a box that touches the
  # right or bottom edge inside the canvas.
  canvasScale = cfg.obs.video.height / 1080.0;
  at = v: builtins.floor (v * canvasScale);
  overlay = {
    url,
    width,
    height,
    x ? 0,
    y ? 0,
    scale ? 1.0,
    scenes,
    visible ? true,
  }: {
    inherit url width height scenes visible;
    x = at x;
    y = at y;
    scale = scale * canvasScale;
  };
  # Every scene a viewer sits on while chatting: the three Ingest scenes, BRB
  # and Starting soon. (Privacy takes no overlay: mailroom refuses it.)
  chatScenes = ["live" "low" "offline" "brb" "starting"];
  # The full-frame layers that belong to a running show.
  showScenes = ["live" "low"];

  # ---- mailroom-secrets: the on-box passwords and the token -----------------
  secretsGenerator = pkgs.writeShellApplication {
    name = "mailroom-secrets";
    runtimeInputs = [pkgs.coreutils];
    text = ''
      # mailroom-secrets [DIR]: write each secret that is not there yet.
      umask 077
      dir="''${1:-${hostCfg.secretsDir}}"
      mkdir -p "$dir"
      chmod 0700 "$dir"

      # gen <name> <length>: lower-case letters and digits, without a newline.
      # A file that holds something is left alone, so this never changes a
      # password an encoder already uses; an empty one (a power cut right
      # after its creation) is made again.
      gen() {
        local file="$dir/$1" value tmp
        if [ -s "$file" ]; then
          return 0
        fi
        value=$(head -c 4096 /dev/urandom | tr -dc 'a-z0-9')
        value=''${value:0:$2}
        if [ "''${#value}" -ne "$2" ]; then
          echo "mailroom-secrets: could not generate $file" >&2
          exit 1
        fi
        tmp=$(mktemp "$file.XXXXXX")
        printf '%s' "$value" >"$tmp"
        sync "$tmp"
        mv -f "$tmp" "$file"
        echo "mailroom-secrets: wrote $file ($2 characters)"
      }

      gen api-token 48
      ${lib.concatMapStrings (name: ''
          gen ${lib.escapeShellArg "ingest-${name}"} 32
        '')
        generatedIngests}
      ${lib.optionalString hostCfg.proxy.enable ''
        # What the login proxy presents to mailroomd (api.proxyTokenFile).
        gen proxy-token 48
      ''}
    '';
  };

  # ---- mailroom-plugins-adopt: a plugin takes over a static service's data ---
  # Run as root by mailroom-plugins-adopt@<id>.service (below, where the
  # units' place in the boot and in a switch is written down), with the id of
  # one moved service. It copies that service's data directory to where the
  # plugin's unit keeps its state and leaves a marker in the copy. The
  # marker's time is the line between what was copied and what was written
  # afterwards, on either side. A run that ends well leaves the file
  # /run/mailroom-plugins-adopt/<id> (adoptStampDir), which every run takes
  # away first: the plugin's unit does not start without it (adoptGate,
  # below).
  #
  # `systemctl` comes from the unit's PATH and not from runtimeInputs, which
  # would put a store path in front of it: the script is exercised off the box
  # with a stand-in on PATH. coreutils is pinned because the steps lean on
  # GNU's cp -a, mv -T --no-clobber, mktemp, install, touch, sync, du and df;
  # findutils is for the looks at what changed after the marker was written.
  adoptScript = pkgs.writeShellApplication {
    name = "mailroom-plugins-adopt";
    runtimeInputs = [pkgs.coreutils pkgs.findutils];
    text = ''
      # mailroom-plugins-adopt <id>: the plugin that replaced the static
      # service <id> gets that service's data. It copies and never moves: the
      # previous generation must still boot with its data.
      umask 077
      export LC_ALL=C

      private=/var/lib/private
      plugins="$private/mailroom-plugins"
      # In the plugin's directory. The marker is written with the copy and
      # by nobody else: its time is the line between what was copied and
      # what was written afterwards. The second file is a person's, made
      # with `touch` to keep the plugin's state over what the static service
      # wrote later (both_changed, below): the old directory then counts as
      # changed only by what is newer than THAT file. Being newer than the
      # marker itself, it also marks the directory as the plugin's own for
      # good, which a `touch` of the marker would make this script forget.
      marker=.adopted-from-static
      kept=.kept-over-static
      # Outside it: <id> in here says that the last run for <id> ended well.
      # The plugin's unit looks for it before it starts (the gate).
      stamps=${lib.escapeShellArg adoptStampDir}

      declare -A old_dir old_unit
      ${lib.concatMapStrings (id: ''
          old_dir[${lib.escapeShellArg id}]=${lib.escapeShellArg staticServices.${id}.dataDir}
          old_unit[${lib.escapeShellArg id}]=${lib.escapeShellArg staticServices.${id}.unit}
        '')
        replacedIds}

      id="''${1:-}"
      if [ "$#" -ne 1 ] || [ -z "$id" ] || [ -z "''${old_dir[$id]:-}" ]; then
        echo "usage: mailroom-plugins-adopt <id>, for a service that calamoose.mailroom.plugins.replaceStatic names on this host (${lib.concatStringsSep ", " replacedIds})" >&2
        exit 2
      fi
      old="''${old_dir[$id]}"
      static_unit="''${old_unit[$id]}"
      unit="mailroom-plugin@$id.service"
      target="$plugins/$id"
      stamp="$stamps/$id"
      # Set by plugin_stop: the plugin ran, was stopped, and is started again
      # once it has the service's data.
      restart=0

      say() {
        echo "mailroom-plugins-adopt: $id: $*"
      }
      complain() {
        echo "mailroom-plugins-adopt: $id: $*" >&2
      }

      # unit_state <unit>: systemd's ActiveState of it; "inactive" for a unit
      # systemd has no file for (a static service after its move).
      unit_state() {
        systemctl show --property=ActiveState --value -- "$1"
      }

      # discard <directory>: remove an unfinished copy of this script's own
      # making. Of what holds data, the one thing it ever deletes.
      discard() {
        rm -rf --one-file-system -- "$1" ||
          complain "could not remove the unfinished copy $1: remove it by hand"
      }

      # first_newer <directory> [<marker file>]: the first thing in the
      # directory (itself included) that was changed after the marker got its
      # time, or nothing; the marker is the one in the plugin's directory
      # unless another is named. A file that goes away while this looks (a
      # running plugin's temporary file) is no error.
      first_newer() {
        find "$1" -ignore_readdir_race -newer "''${2:-$target/$marker}" -print -quit
      }

      # plugin_stop: stop the plugin when a process of it runs, for the time
      # its directory is replaced, and record that it is to be started again.
      # A plugin without a process is left alone: one that is stopped or
      # failed, and one that systemd is about to start again by itself
      # ("activating", in auto-restart). The last is what every run sees that
      # a waiting plugin asked for: its start is queued behind this unit and
      # must stay queued, and a stop would also end the back-off between
      # systemd's tries.
      plugin_stop() {
        local state sub
        state=$(unit_state "$unit") || {
          complain "systemd does not say whether $unit runs: nothing was changed"
          return 1
        }
        sub=$(systemctl show --property=SubState --value -- "$unit") || {
          complain "systemd does not say whether $unit runs: nothing was changed"
          return 1
        }
        case "$state/$sub" in
          inactive/* | failed/* | activating/auto-restart | activating/auto-restart-queued) ;;
          *)
            say "stopping $unit ($state) to give it the static service's data"
            systemctl stop -- "$unit" || {
              complain "could not stop $unit: nothing was changed"
              return 1
            }
            restart=1
            ;;
        esac
        return 0
      }

      # set_aside <why>: the plugin's directory gets another name beside it.
      # Nothing in it is changed or deleted.
      set_aside() {
        local aside
        aside="$target.before-adopt-$(date -u +%Y%m%dT%H%M%SZ)"
        if [ -e "$aside" ] || [ -L "$aside" ]; then
          complain "$aside is there already: nothing was changed (start this unit again in a second)"
          return 1
        fi
        mv -T --no-clobber -- "$target" "$aside" || {
          complain "could not rename $target to $aside: nothing was copied"
          return 1
        }
        # (-L as well: -e alone is false for a symbolic link whose
        # destination is not there, which is a name all the same)
        if [ -e "$target" ] || [ -L "$target" ] || { [ ! -e "$aside" ] && [ ! -L "$aside" ]; }; then
          complain "$target is still there after renaming it to $aside: nothing was copied"
          return 1
        fi
        say "$1: what it held is now $aside"
        return 0
      }

      # both_changed <in the old directory> <newer than what> <in the
      # plugin's directory>: the refusal when the static service ran again
      # after the copy AND the plugin's directory is no longer that copy.
      # Neither side is the newer one by any rule this script could know, so
      # a person chooses.
      both_changed() {
        local stopped=""
        if [ "$restart" = 1 ]; then
          stopped=" $unit ran and has been stopped to look; it stays stopped."
        fi
        complain "adopted before, and BOTH sides have changed since: the static service ran again ($1 is newer than $2), and the plugin's directory is no longer the copy that was made ($3 is newer than $target/$marker). Nothing was copied or moved, and the plugin does not start until one of the two is chosen.$stopped To keep what the plugin has: sudo touch $target/$kept. To give the plugin the service's data as it is now: Stop the plugin on its card, then sudo mv -T $target $target.before-adopt-$(date -u +%Y%m%dT%H%M%SZ). After either: Start on the plugin's card. (A plugin whose card reads Starting or Crashing is waiting for this choice: it tries again by itself every few seconds and starts at its first try after the choice.)"
      }

      # adopt. Every step that matters is checked by hand: a function called
      # from an `if` runs with errexit off.
      adopt() {
        local state since changed wrote stale work copy newest need free
        local why="" recheck=0

        # Never beside the service it replaces: the two would fight for the
        # port, and for multichat each would use up the other's Twitch
        # refresh token (Twitch replaces the token every time it is used).
        # The unit conflicts with the old unit, so systemd has stopped that
        # before this runs; this is the check that the stop really happened.
        state=$(unit_state "$static_unit") || {
          complain "systemd does not say whether $static_unit runs: nothing was copied"
          return 1
        }
        case "$state" in
          inactive | failed) ;;
          *)
            complain "$static_unit is $state: the static service must be stopped before its plugin may have its data, or start. Nothing was copied. Stop it (systemctl stop $static_unit) and start this unit again."
            return 1
            ;;
        esac

        if [ -L "$old" ] || [ ! -d "$old" ]; then
          say "$old is not a directory (the static service kept nothing on this box, or its data was moved away): nothing to adopt, the plugin keeps what it has"
          return 0
        fi

        if [ -e "$target/$marker" ]; then
          # Adopted before. From its first start on the plugin's state is
          # the newer one and nothing is copied over it; while the old
          # directory is as it was when the copy was made (or when a person
          # last chose the plugin's state over it), that is all.
          since="$target/$marker"
          if [ "$target/$kept" -nt "$since" ]; then
            since="$target/$kept"
          fi
          changed=$(first_newer "$old" "$since") || {
            complain "could not look through $old: nothing was changed"
            return 1
          }
          if [ -z "$changed" ]; then
            say "adopted before ($since is there, and nothing in $old is newer than it): nothing to do"
            return 0
          fi
          # Something in the old directory is newer: the static service RAN
          # AGAIN after the copy was made. The move was taken back and is
          # now made a second time, and the copy is the first move's. What
          # the plugin starts from is decided here, not left to a line in a
          # log that nobody has to read:
          #   - the plugin's directory changed as well (the plugin wrote to
          #     it, or a person chose it before): refused (both_changed);
          #   - it is the copy as it was made: of no use to anybody. It is
          #     set aside and the service's data is copied anew, below.
          wrote=$(first_newer "$target") || {
            complain "could not look through $target: nothing was changed"
            return 1
          }
          if [ -n "$wrote" ]; then
            both_changed "$changed" "$since" "$wrote"
            return 1
          fi
          why="$target is the copy of an earlier move, which the plugin never wrote to, and the static service ran again after it was made ($changed is newer than the marker)"
          recheck=1
        elif [ -e "$target" ] || [ -L "$target" ]; then
          # A target without the marker: the plugin was started before its
          # service was moved here and made a state of its own. That one is
          # kept under another name, and the plugin gets the service's data.
          # (An EMPTY one is no state: systemd makes the directory for every
          # start of the plugin, also for one that the gate then refuses. It
          # is removed instead, below.)
          why="$target had no marker (the plugin ran before its service was moved)"
        fi

        # What an earlier run left half done (a power cut, a full disk).
        for stale in "$plugins/.adopt-$id."*; do
          if [ -e "$stale" ] || [ -L "$stale" ]; then
            say "removing the unfinished copy $stale of an earlier run"
            rm -rf --one-file-system -- "$stale" || {
              complain "could not remove $stale: nothing was copied"
              return 1
            }
          fi
        done

        if [ -n "$why" ]; then
          plugin_stop || return 1
          if [ "$recheck" = 1 ] && [ "$restart" = 1 ]; then
            # The plugin ran on the copy until a moment ago: what it wrote
            # while it stopped counts like anything it wrote before.
            wrote=$(first_newer "$target") || {
              complain "could not look through $target: the plugin is stopped, nothing else was changed"
              return 1
            }
            if [ -n "$wrote" ]; then
              both_changed "$changed" "$since" "$wrote"
              return 1
            fi
          fi
          # rmdir takes a directory only while nothing is in it, so the test
          # for "empty" and the removal are one step.
          if [ "$recheck" = 0 ] && [ ! -L "$target" ] && [ -d "$target" ] && rmdir -- "$target" 2>/dev/null; then
            say "$target had no marker and was empty (systemd makes it for a start of the plugin, also for one that is then refused): removed"
          else
            set_aside "$why" || return 1
          fi
        fi

        # /var/lib/private is systemd's (0700, root's): a plain mkdir -p
        # would leave it open to every user until a unit set it right.
        if [ ! -e "$private" ]; then
          install -d -m 0700 -- "$private" || {
            complain "could not create $private: nothing was copied"
            return 1
          }
        fi
        if [ ! -e "$plugins" ]; then
          install -d -m 0755 -- "$plugins" || {
            complain "could not create $plugins: nothing was copied"
            return 1
          }
        fi

        # Room for the copy, asked before it is tried: a plugin that waits
        # for its data starts this unit again every few seconds, and a copy
        # that cannot fit would fill the disk and empty it again each time,
        # under everything else that writes there. du's and df's numbers, in
        # KiB. The copy has to leave a tenth of its own size and 64 MB free,
        # which also covers what the two numbers do not show (the
        # directories themselves, another block size).
        need=$(du -sk -- "$old" | cut -f1) || need=""
        free=$(df -k --output=avail -- "$plugins" | tail -n 1 | tr -d ' ') || free=""
        case "$need" in "" | *[!0-9]*) need="" ;; esac
        case "$free" in "" | *[!0-9]*) free="" ;; esac
        if [ -z "$need" ] || [ -z "$free" ]; then
          complain "could not measure $old, or the room below $plugins: nothing was copied"
          return 1
        fi
        if [ "$free" -lt $((need + need / 10 + 65536)) ]; then
          complain "no room for the copy: $old holds $(((need + 1023) / 1024)) MB and $plugins has $((free / 1024)) MB free (the copy must leave a tenth of its size and 64 MB). Nothing was copied, $old is as it was. Make room on that disk."
          return 1
        fi

        # The copy is made under a name no plugin can have, gets the marker,
        # reaches the disk, and only then takes the plugin's name with one
        # rename that replaces nothing. Whatever stops this before the rename
        # leaves no target, so the next run starts over.
        work=$(mktemp -d -- "$plugins/.adopt-$id.XXXXXX") || {
          complain "could not write below $plugins: nothing was copied"
          return 1
        }
        copy="$work/$id"
        cp -a -- "$old" "$copy" || {
          complain "copying $old failed (a full disk?): the unfinished copy is removed, $old is as it was"
          discard "$work"
          return 1
        }
        printf 'copied from %s by mailroom-plugins-adopt on %s\n' "$old" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$copy/$marker" || {
          complain "could not write the marker into the copy: the copy is removed, $old is as it was"
          discard "$work"
          return 1
        }
        # The marker's time is what later runs compare both directories
        # with, so it has to be no earlier than anything in the old
        # directory as it is now. It is "now", which is that on a box whose
        # clock is right. On one whose clock is behind (a boot with an empty
        # clock battery, before the time has come from the network) the old
        # directory and the files copied from it, which keep their times, would
        # look like later writes on both sides, and the next run would
        # refuse: the marker then gets the time of the newest thing in the
        # old directory. (The directory itself is usually that: a file that
        # is replaced by a rename changes it last.)
        newest=$(find "$old" -newer "$copy/$marker" -printf '%T@\n' | sort -n | tail -n 1) || {
          complain "could not look through $old once more: the copy is removed, $old is as it was"
          discard "$work"
          return 1
        }
        if [ -n "$newest" ]; then
          touch -d "@$newest" -- "$copy/$marker" || newest=""
          if [ -z "$newest" ] || [ -n "$(first_newer "$old" "$copy/$marker")$(first_newer "$copy" "$copy/$marker")" ]; then
            complain "could not give the marker the time of the newest thing in $old: the copy is removed, $old is as it was"
            discard "$work"
            return 1
          fi
          say "the clock of this box is behind the newest thing in $old: the marker has that time"
        fi
        sync --file-system -- "$copy/$marker" || {
          complain "could not flush the copy to the disk: the copy is removed, $old is as it was"
          discard "$work"
          return 1
        }
        mv -T --no-clobber -- "$copy" "$target" || {
          complain "could not rename the copy to $target: the copy is removed, $old is as it was"
          discard "$work"
          return 1
        }
        if [ -e "$copy" ] || [ ! -e "$target/$marker" ]; then
          complain "$target appeared while $old was being copied and was not replaced: the copy is removed, $old is as it was"
          discard "$work"
          return 1
        fi
        rmdir -- "$work" || complain "could not remove the empty $work"
        sync --file-system -- "$target" || complain "could not flush $plugins to the disk"
        say "copied $old to $target; $old stays where it is, for the previous generation"
        return 0
      }

      # The word of an earlier run goes first: whatever ends this one early,
      # the plugin does not start on it.
      rm -f -- "$stamp" || {
        complain "could not remove $stamp, the note of an earlier run: nothing was looked at"
        exit 1
      }
      if ! adopt; then
        complain "not adopted (above). The plugin does not start while this stands: every start of it runs this unit first, and a plugin that is switched on tries again by itself every few seconds (its card reads Starting, then Crashing, and its log points here). With the cause gone it starts at its next try, or at once with Start on its card."
        exit 1
      fi
      if ! install -d -m 0755 -- "$stamps" || ! date -u +%Y-%m-%dT%H:%M:%SZ >"$stamp"; then
        complain "could not write $stamp, which the plugin's unit looks for before it starts: the plugin does not start. The data is as this run left it (above)."
        exit 1
      fi
      if [ "$restart" = 1 ]; then
        # --no-block: the plugin's unit waits for this one to finish.
        say "starting $unit again"
        systemctl start --no-block -- "$unit" ||
          complain "could not start $unit again: start it on the dashboard"
      fi
    '';
  };
  # What the plugin of a moved service runs before every start, as root
  # (ExecStartPre=+ in its drop-in, below): the start goes on only when the
  # last run of the adoption script for that service ended well. That is the
  # whole refusal. It is here and not in a Requires= on the adoption unit
  # because of what each leaves behind: a start that fails for a dependency
  # leaves the plugin's unit "inactive" and nothing in the plugin's own log.
  # mailroomd waits 15 s for such a start to show, takes it as failed, and
  # sends the next one 30 s later: one start every 45 s, under a card that
  # reads "Stopped" with "cannot start: systemd took its start and the unit
  # stayed inactive". That points at the unit's journal, not at the
  # adoption, and the plugin is up to 45 s late once the cause is gone.
  # (The mailroomd this was first measured with sent the start every second
  # instead, 60 starts in 60 s, under a card that read "Starting" and gave
  # no reason.) A start that fails HERE makes the unit
  # one that systemd restarts by itself (Restart=always in mailroom's
  # template, 2 s to 15 s apart), which mailroomd leaves alone and shows as
  # "Crashing" after three tries, with this line in the card's log.
  adoptGate = pkgs.writeShellApplication {
    name = "mailroom-plugins-adopt-gate";
    runtimeInputs = [];
    text = ''
      # mailroom-plugins-adopt-gate <id>
      id="''${1:-}"
      if [ -n "$id" ] && [ -e ${lib.escapeShellArg adoptStampDir}/"$id" ]; then
        exit 0
      fi
      echo "not started: this plugin replaced the static service $id, and that service's data has not been handed to it (the last run of mailroom-plugins-adopt@$id.service did not end well). The reason and the way out are in that unit's log: sudo journalctl -u mailroom-plugins-adopt@$id -n 20. This start is tried again by itself." >&2
      exit 1
    '';
  };
  # mailroom-plugins-adopt@<id>.service, the unit that runs the script for one
  # moved service; nothing for a service that is not moved. Why it is ordered
  # and wanted the way it is, and why it does not stay active, is written
  # down where the units are defined ("Plugins: the data of a replaced static
  # service", below).
  adoptService = id:
    lib.mkIf (replaced id) {
      description = "Mailroom plugins: the data of the static service ${id}, for the plugin that replaced it";
      wantedBy = ["multi-user.target"];
      before = ["mailroomd.service" (pluginUnit id)];
      after = [staticServices.${id}.unit];
      conflicts = [staticServices.${id}.unit];
      # Every start of the plugin starts this unit first, the automatic
      # restarts of a plugin that keeps dying among them, and mailroom's
      # template has no start limit for the plugin. systemd's default for
      # this unit (5 starts in 10 s) would be the one limit in that chain: a
      # plugin restarted a few times in a row would find this unit refused,
      # with nothing wrong with the data.
      startLimitIntervalSec = 0;
      unitConfig.RequiresMountsFor = ["/var/lib"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe adoptScript} ${id}";
        UMask = "0077";
      };
    };

  # ---- mailroom-ctl: the operator's shortcuts over SSH ----------------------
  ingestNames = lib.attrNames cfg.ingests;
  mainIngest =
    lib.findFirst (n: cfg.ingests.${n}.main) (lib.head ingestNames) ingestNames;
  # the main one first
  ctlIngests = [mainIngest] ++ lib.remove mainIngest ingestNames;
  # The gateway's password: a file of the host's, or the one mailroomd makes at
  # its first start.
  obsWsPasswordFile =
    if cfg.obsWebSocket.passwordFile != null
    then cfg.obsWebSocket.passwordFile
    else "${cfg.dataDir}/obs-websocket.password";
  publicHost =
    if cfg.publicHost == null
    then hostCfg.lanAddress
    else cfg.publicHost;

  # Remote feeds through the proxy (header, "From outside the LAN"): what this
  # box offers of broadcastProxy.feedPorts, and whether the tunnel has both its
  # keys, before which nothing can come through it.
  feedPorts = cala-m-os.broadcastProxy.feedPorts;
  relayedPorts = feedPorts.udp ++ feedPorts.tcp;
  relayReady =
    hostCfg.proxy.enable
    && relayedPorts != []
    && lib.all (key: key != null) (lib.attrValues cala-m-os.broadcastProxy.publicKeys);
  # Whether plain RTMP is offered on the public name: unless that is the proxy,
  # which passes on only what feedPorts says.
  rtmpOutside = publicHost != proxyDomain || lib.elem cfg.listeners.rtmp.port feedPorts.tcp;

  # What the RTMPS certificate is for, and the unit that orders and renews it.
  rtmpsHost = hostCfg.rtmps.host;
  rtmpsAddress = "${rtmpsHost}:${toString cfg.listeners.rtmps.port}";
  rtmpsOrder = "acme-order-renew-${rtmpsHost}";

  # The dashboard on the default ports (./default-ports.nix), for `connect`.
  defaultPortAddresses = lib.optionals hostCfg.defaultPorts.enable (
    ["http://${hostCfg.lanAddress}/"]
    ++ lib.optional hostCfg.rtmps.enable "https://${rtmpsHost}/   (needs the DNS record RTMPS needs)"
  );

  ctl = pkgs.writeShellApplication {
    name = "mailroom-ctl";
    runtimeInputs = [pkgs.coreutils pkgs.curl pkgs.jq];
    text = ''
      usage() {
        cat <<'EOF'
      usage: mailroom-ctl <command>
        connect        what to paste into an encoder, a browser and a remote-control app
        status         on air or not, the scene, the feed, the destinations, the renderer
        live           go live; while a rehearsal runs, `live --confirm` makes it the show
        stop           end the show, or the rehearsal
        scene <name>   auto, live, low, offline, brb, starting, ending or privacy,
                       or any OBS scene by its name
        setup <name>   change to another set of stream settings, off air:
                       ${lib.concatStringsSep ", " (["default"] ++ lib.attrNames hostCfg.setups)};
                       until `setup default`, a reboot or a rebuild
        proxy-token    the token the login proxy presents to mailroomd, alone on
                       stdout: for the one-time copy to the proxy, through a pipe
      Everything but proxy-token is also on the dashboard. It reads the secrets in
      ${hostCfg.secretsDir}, so it runs itself through sudo.
      EOF
      }

      die() {
        echo "mailroom-ctl: $*" >&2
        exit 1
      }

      case "''${1:-}" in
        connect | status | live | stop | scene | setup | proxy-token) ;;
        "" | help | -h | --help)
          usage
          exit 0
          ;;
        *)
          usage >&2
          exit 2
          ;;
      esac

      if [ "$(id -u)" -ne 0 ]; then
        exec sudo -- "$0" "$@"
      fi

      base="http://127.0.0.1:${toString cfg.api.port}"
      token_file=${lib.escapeShellArg (toString cfg.api.tokenFile)}
      proxy_token_file=${lib.escapeShellArg proxyTokenFile}
      proxy_domain=${lib.escapeShellArg proxyDomain}
      lan_host=${lib.escapeShellArg hostCfg.lanAddress}
      public_host=${lib.escapeShellArg publicHost}

      # secret <file>: its content the way mailroom reads a credential
      # (without line ends); fails when the file is missing or empty.
      secret() {
        local value
        [ -r "$1" ] || return 1
        value=$(tr -d '\r\n' <"$1")
        [ -n "$value" ] || return 1
        printf '%s' "$value"
      }

      # request <GET|POST> <path> [<json body>]: prints the answer's body; any
      # status but 200 ends the command with mailroomd's own words. The token
      # goes to curl on stdin, never on a command line.
      request() {
        local method="$1" path="$2" data="{}" token out code body
        if [ "$#" -ge 3 ]; then
          data="$3"
        fi
        token=$(secret "$token_file") || die "no dashboard token: $token_file is missing or empty (systemctl status mailroom-secrets)"
        local args=(--silent --show-error --noproxy '*' --max-time 20 --config - --write-out '\n%{http_code}' --request "$method")
        if [ "$method" = POST ]; then
          args+=(--header 'X-Mailroom: 1' --header 'Content-Type: application/json' --data "$data")
        fi
        out=$(printf 'header = "Authorization: Bearer %s"\n' "$token" | curl "''${args[@]}" "$base$path") ||
          die "mailroomd does not answer on $base (systemctl status mailroomd)"
        code=''${out##*$'\n'}
        body=''${out%$'\n'*}
        if [ "$code" != 200 ]; then
          die "$method $path: HTTP $code: $(jq -r '.error // .message // empty' <<<"$body" 2>/dev/null || true)"
        fi
        printf '%s\n' "$body"
      }

      show_ingest() { # <host> <name> <user> <password file> <label>
        local host="$1" name="$2" user="$3" file="$4" label="$5" pw
        echo
        echo "$label \"$name\""
        if [ -z "$file" ]; then
          echo "  (no password file: see the dashboard's Setup view)"
          return 0
        fi
        if ! pw=$(secret "$file"); then
          echo "  (no password yet: $file is missing or empty; systemctl status mailroom-secrets)"
          return 0
        fi
        ${lib.optionalString cfg.listeners.srt.enable ''
        echo "  SRT    srt://$host:${toString cfg.listeners.srt.port}?streamid=publish:$name:$user:$pw&pkt_size=1316"
      ''}
        ${lib.optionalString cfg.listeners.rtmp.enable ''
        if [ "$host" = "$lan_host" ] || ${lib.boolToString rtmpOutside}; then
          echo "  RTMP   rtmp://$host:${toString cfg.listeners.rtmp.port}/$name?user=$user&pass=$pw"
          echo "         as server + stream key:  rtmp://$host:${toString cfg.listeners.rtmp.port}/$name   ?user=$user&pass=$pw"
        fi
      ''}
        ${lib.optionalString cfg.listeners.rtmps.enable ''
        # under the certificate's name, whatever $host is
        echo "  RTMPS  rtmps://${rtmpsAddress}/$name?user=$user&pass=$pw"
        echo "         as server + stream key:  rtmps://${rtmpsAddress}   $name?user=$user&pass=$pw"
      ''}
      }

      show_ingests() { # <host>
        ${lib.concatMapStrings (name: let
          i = cfg.ingests.${name};
        in ''
          show_ingest "$1" ${lib.escapeShellArgs [
            name
            i.user
            (
              if i.passwordFile == null
              then ""
              else i.passwordFile
            )
            (
              if name == mainIngest
              then "Main ingest"
              else "Ingest"
            )
          ]}
        '')
        ctlIngests}
      }

      connect() {
        local token pw
        echo "Mailroom on ${config.networking.hostName}: what to paste where"
        echo
        echo "Dashboard (any user name; the token is the password)"
        ${lib.concatMapStrings (address: ''
          echo ${lib.escapeShellArg "  ${address}"}
        '')
        defaultPortAddresses}
        echo "  http://$lan_host:${toString cfg.api.port}/"
        if token=$(secret "$token_file"); then
          echo "  token  $token"
        else
          echo "  (no token yet: $token_file is missing or empty; systemctl status mailroom-secrets)"
        fi
        ${lib.optionalString hostCfg.proxy.enable ''
        echo
        echo "Dashboard from outside the LAN (the login proxy: sign in with an account of the proxy, not with the token)"
        echo "  https://$proxy_domain/"
      ''}
        show_ingests "$lan_host"
        ${lib.optionalString cfg.obsWebSocket.enable ''
        echo
        echo "Remote control (obs-websocket: Moblin, Stream Deck, Companion)"
        echo "  ws://$lan_host:${toString cfg.obsWebSocket.port}"
        if pw=$(secret ${lib.escapeShellArg obsWsPasswordFile}); then
          echo "  password  $pw"
        else
          echo "  (mailroomd makes the password at its first start; it is also on the dashboard, Setup > Remote control)"
        fi
      ''}
        if [ "$public_host" != "$lan_host" ]; then
          echo
          echo "From outside the LAN (publicHost $public_host), the ingests:"
          show_ingests "$public_host"
        fi
      }

      status() {
        request GET /api/status | jq -r --arg main ${lib.escapeShellArg mainIngest} '
          "state         " + (
            if .rehearsal != null then "REHEARSAL (nothing public)"
            elif .streaming then "LIVE"
            else "off air" end)
            + (if .recording then ", recording" else "" end),
          "scene         " + (.sceneLabel // "?")
            + (if .switcherEnabled then "" else " (automatic switching is off)" end),
          "ingest        \(.ingest.name // $main) (main): " + (
            if .ingest.unknown then "unknown (MediaMTX does not answer)"
            elif .ingest.online then "online, \(.ingest.kbps | floor) kbps"
            else "offline" end),
          ((.iso.paths // [])[] | select(.kind == "ingest" and .path != $main) |
            "ingest        \(.path): " + (if .online then "online" else "offline" end)),
          ((.destinations.destinations // [])[] |
            "destination   \(.name): "
            + (if .enabled then "on" else "off" end)
            + ", " + (.state // "?")
            + (if .paused then ", " + .paused else "" end)
            + (if .arm == "perSession" then (if .armed then ", armed" else ", NOT armed" end) else "" end)
            + (if .configError then " [" + .configError + "]" elif .lastError then " [" + .lastError + "]" else "" end)),
          ((.outputs.list // [])[] |
            "output        \(.label // .name): \(.state // "?")"
            + (if .size then " " + .size + (if .fps then "@\(.fps)" else "" end) else "" end)
            + (if .encoder then " " + .encoder else "" end)),
          (if .outputs.modeText then "mode          " + .outputs.modeText else empty end),
          "rendering     " + (
            if .gpu.renderer == null then "no GPU configured"
            elif .gpu.renderer.mode == null then "OBS has not started yet"
            elif .gpu.renderer.hardware then (.gpu.renderer.label // .gpu.renderer.mode) + " (the card)"
            else (.gpu.renderer.label // .gpu.renderer.mode) + " (SOFTWARE"
              + (if .gpu.renderer.why then ": " + .gpu.renderer.why else "" end) + ")" end)
            + (if .outputs.encoder.plan then ", encoder plan " + .outputs.encoder.plan else "" end),
          ((.obs.overlays // []) as $o | if ($o | length) == 0 then empty else
            "overlays      \([$o[] | select(.pageAnswers == true)] | length) of \($o | length) pages answer"
            + ([$o[] | select(.error != null) | " [" + .name + ": " + .error + "]"] | join("")) end),
          ((.integrations.webhooks // [])[] |
            "webhook       \(.name): \(.delivered) delivered, \(.dropped) dropped"
            + (if .failing then ", FAILING [" + (.lastError // "?") + "]" else "" end)),
          ((.goLive.items // [])[] | select(.state == "fail" or .state == "warn") |
            "check         \(.state): \(.label): \(.detail)"),
          (if .mediamtx.up then empty else "MediaMTX does not answer (systemctl status mailroom-mediamtx)" end),
          ((.gpu.rebootNeeded // []) | if length > 0 then "REBOOT NEEDED: " + join("; ") else empty end),
          (if .outputs.updatePending then "OBS update pending (" + .outputs.updatePending + "): it applies itself off air" else empty end)
        '
      }

      # The proxy token on stdout and nothing else, so that it can go down a
      # pipe without ever being on a screen or in a file of the operator's.
      proxy_token() {
        ${
        if hostCfg.proxy.enable
        then ''
          local token
          token=$(secret "$proxy_token_file") || die "no proxy token: $proxy_token_file is missing or empty (systemctl status mailroom-secrets)"
          printf '%s\n' "$token"
          if [ -t 1 ]; then
            {
              echo
              echo "That is the token mailroomd takes from the login proxy, and only from its end of"
              echo "the tunnel (${cala-m-os.ip.tunnel.proxy}). It belongs in one other place, on the proxy. Copy it"
              echo "there without showing it, from a machine that reaches both:"
              echo "  ssh hub@$lan_host sudo mailroom-ctl proxy-token | ssh hub@$proxy_domain sudo mailroom-proxy upstream-token"
            } >&2
          fi
        ''
        else ''
          die "this host has no login proxy in front of its dashboard (calamoose.mailroom.proxy.enable): there is no $proxy_token_file, and nothing of this box behind $proxy_domain"
        ''
      }
      }

      # Another setup (calamoose.mailroom.setups) is a variant of the
      # installed system, built with it: switching to one takes no rebuild and
      # changes nothing about the next boot. `default` is the way back and must
      # work on a bad day, so a mailroomd that does not answer does not stop it.
      setup() {
        local system=/nix/var/nix/profiles/system target
        case "$1" in
          default) target="$system" ;;
          ${lib.concatStringsSep " | " (map lib.escapeShellArg (lib.attrNames hostCfg.setups ++ ["-"]))}) target="$system/specialisation/setup-$1" ;;
          *) die "setup: which one? (${lib.concatStringsSep ", " (["default"] ++ lib.attrNames hostCfg.setups)})" ;;
        esac
        [ -x "$target/bin/switch-to-configuration" ] || die "the installed system has no setup $1 ($target)"
        if (request GET /api/status) 2>/dev/null | jq -e '.streaming or (.rehearsal != null)' >/dev/null; then
          die "on the air, or rehearsing: end it first (mailroom-ctl stop)"
        fi
        "$target/bin/switch-to-configuration" test
        echo
        echo "Setup: $1. OBS restarts on it by itself within a minute or two (close the OBS desktop, which holds that back)."
        echo "Check with: mailroom-ctl status"
      }

      command="$1"
      shift
      case "$command" in
        connect) connect ;;
        status) status ;;
        proxy-token) proxy_token ;;
        setup) setup "''${1:-}" ;;
        live)
          if [ "''${1:-}" = --confirm ]; then
            answer=$(request POST /api/stream/start '{"confirm": true}')
          else
            answer=$(request POST /api/stream/start)
          fi
          jq -r '.message' <<<"$answer"
          if [ "$(jq -r '.needsConfirm // false' <<<"$answer")" = true ]; then
            echo "Nothing changed. mailroom-ctl live --confirm makes the rehearsal the show; mailroom-ctl stop ends it."
            exit 3
          fi
          ;;
        stop)
          request POST /api/stream/stop | jq -r '.message'
          ;;
        scene)
          name="$*"
          [ -n "$name" ] || die "scene: which one? (auto, live, low, offline, brb, starting, ending, privacy, or an OBS scene's name)"
          case "$name" in
            auto | live | low | offline | brb | starting | ending | privacy)
              request POST /api/scene "$(jq -cn --arg scene "$name" '{scene: $scene}')" | jq -r '.message'
              ;;
            *)
              request POST /api/obs/scene "$(jq -cn --arg name "$name" '{name: $name}')" | jq -r '.message'
              ;;
          esac
          ;;
      esac
    '';
  };
in {
  imports = [
    inputs.mailroom.nixosModules.default
    ./default-ports.nix

    # ---- A replaced static service is switched off ---------------------------
    # plugins.replaceStatic forces services.<name>.enable off, so that the
    # static unit and the plugin never both hold the port (and, for
    # multichat, the Twitch refresh token). The guard is `optionalAttrs` on
    # the OPTION's existence, with the mkIf inside it. The other two ways do
    # not evaluate: a definition under a false mkIf still needs the option
    # to be declared ("The option `services.multichat' does not exist" on a
    # profile that no longer enrols the module), and asking `config.services
    # ? multichat` to decide whether to define something under
    # config.services is infinite recursion. Written this way the profile
    # can stop enrolling the old modules later without this file changing.
    # (A module of its own because the attribute names it defines depend on
    # `options`; the rest of this file's config does not have to.)
    {
      config = lib.mkMerge (lib.mapAttrsToList (
          id: service:
            lib.optionalAttrs (options.services ? ${service.option}) {
              services.${service.option}.enable = lib.mkIf (replaced id) (lib.mkForce false);
            }
        )
        staticServices);
    }
  ];

  options.calamoose.mailroom = {
    lanAddress = lib.mkOption {
      type = lib.types.str;
      example = "10.2.10.2";
      description = ''
        The address this host has on the LAN the stream is run from. The
        dashboard answers to it (api.allowedHosts), it is what
        `mailroom-ctl connect` prints, and until the host sets
        services.mailroom.publicHost it is also what the dashboard's connect
        panel and the guest invites show encoders.
      '';
    };
    extraIngests = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      example = ["battlestation"];
      description = ''
        Ingests besides "live" (the main one). Each becomes
        services.mailroom.ingests.<name> with a password generated on the box
        (secretsDir/ingest-<name>), and OBS gets it as a media source of that
        name. Names follow mailroom's rule: lower-case letters, digits and "-".
      '';
    };
    secretsDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/mailroom-secrets";
      description = ''
        Root-only directory (0700) for what mailroom-secrets.service generates
        once on the box: the dashboard token, the ingest passwords and, with
        proxy.enable, the proxy token. On the persistent root, so a reboot and
        a rebuild keep them.
      '';
    };
    setups = lib.mkOption {
      type = lib.types.attrsOf lib.types.deferredModule;
      default = {};
      example = lib.literalExpression ''
        {
          "4k60".services.mailroom.obs.video = {
            width = lib.mkForce 3840;
            height = lib.mkForce 2160;
            fps = lib.mkForce 60;
            codec = lib.mkForce "hevc";
          };
        }
      '';
      description = ''
        Other stream settings to change to on the box without a rebuild, by
        name (lower-case letters, digits and "-"): each a module on top of
        this configuration, with lib.mkForce for what it sets differently.
        Each is built with the system as the specialisation setup-<name>;
        `mailroom-ctl setup <name>` changes to it off air and
        `mailroom-ctl setup default` back, and so does a reboot. What a setup
        does not name stays as configured. It costs an entry per name in the
        boot menu, which nothing chooses by itself, and evaluation time.
      '';
    };
    rtmps.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether this host also takes feeds over RTMPS (tcp 1936, opened in the
        firewall), with a Let's Encrypt certificate for rtmps.host that the
        box orders and renews itself through Cloudflare's DNS. Needs the
        Proton Pass item "cloudflare-dns-token" and a DNS record for the name;
        the header ("RTMPS") has both.
      '';
    };
    rtmps.host = lib.mkOption {
      type = lib.types.str;
      default = "${config.networking.hostName}.${cala-m-os.fqdn}";
      defaultText = lib.literalExpression "\"\${config.networking.hostName}.\${cala-m-os.fqdn}\"";
      description = ''
        The name in the RTMPS certificate, and the one encoders are given. In
        a zone whose DNS the Cloudflare token may edit.
      '';
    };
    proxy.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether this host's dashboard is also served through the broadcast
        proxy, the public login gateway of settings.nix `broadcastProxy`
        (hosts/broadcast-proxy). Turns on this end of the WireGuard tunnel
        (calamoose.mailroomTunnel with role "broadcast"; the host must enrol
        modules/mailroom-tunnel), tells mailroomd to take the proxy's token
        from the proxy's end of the tunnel and from nowhere else
        (services.mailroom.api.trustedProxies and api.proxyTokenFile; the
        token is generated on this box as secretsDir/proxy-token and printed
        by `mailroom-ctl proxy-token` for the one-time copy), and adds the
        public name to api.allowedHosts. An account of the proxy is then a
        full operator of this host's stream, and one that is an admin there
        also manages plugins and opens the OBS desktop. Access from the LAN
        with the dashboard token is not changed by it.
      '';
    };
    plugins.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether mailroom's plugins are on (services.mailroom.plugins): mini
        servers beside mailroom that are installed, configured, started and
        stopped on the dashboard, without a rebuild. multichat, chat-cards
        and cobblemon-overlay are in the list they are installed from
        (github:CalamooseLabs/antlers). This also sets what an install of
        one of the three is filled in with (./plugin-defaults.nix), opens
        their ports the way the static services had them, and puts the Nix
        daemon on idle CPU and disk scheduling, because a plugin is built on
        the box, through the daemon, when it is installed (a
        `sudo nixos-rebuild` does not go through the daemon and is not held
        back). By itself it moves nothing: the static
        services run on, and an install of one of the three ends stopped
        while its static service holds the port (plugins.replaceStatic).
      '';
    };
    plugins.replaceStatic = lib.mkOption {
      type = lib.types.listOf (lib.types.enum ["multichat" "chat-cards" "cobblemon-overlay"]);
      default = [];
      example = ["cobblemon-overlay"];
      description = ''
        Which of the three statically declared services have been moved to
        their plugin on this host. For a service that is not listed nothing
        changes. For one that is: its services.<name>.enable is forced off
        (whether or not the profile still enrols its module), its OBS
        overlays stay configured here under the same names and loopback
        ports, an install of its plugin starts by default, and
        mailroom-plugins-adopt@<name>.service copies the service's data to
        the plugin once (it never moves or changes the original); the plugin
        does not start while that unit fails. For multichat
        the go-live webhook of this module goes with the static service; the
        plugin brings its own. One service at a time, off air, in the order
        hosts/broadcast gives, which also has the way back. Needs
        plugins.enable.
      '';
    };
  };

  config = {
    # The one package the main nixpkgs pin is too old for: mailroom's module
    # refuses a MediaMTX below 1.20 at evaluation (it would reject the
    # generated configuration and restart for ever), and the main pin has
    # 1.18. MediaMTX is a Go binary that only moves streams around; it touches
    # neither the GPU nor OBS, so taking it alone from nixpkgs-beta mixes
    # nothing that matters. Everything else of mailroom's stays on the main
    # pin, next to the NVIDIA driver. Drop this line once the main pin carries
    # MediaMTX 1.20 or newer (the assertion says so by passing without it).
    # Until then `nix flake update nixpkgs-beta` moves the ingest server: the
    # next switch restarts MediaMTX on the new version, every feed with it.
    # Take such a bump off air and look at `systemctl status
    # mailroom-mediamtx` afterwards: a MediaMTX that no longer accepts the
    # configuration mailroom generates restarts for ever, and there is no
    # ingest until the host is back on its previous generation.
    calamoose =
      {
        beta.packages = ["mediamtx"];
        # ---- RTMPS: the token for its certificate (header, "RTMPS") -----------
        secrets."cloudflare-dns-token" = lib.mkIf hostCfg.rtmps.enable {
          vaultName = "Cala-M-OS";
          itemTitle = "cloudflare-dns-token";
          field = "secret";
          optional = true;
          restartUnits = ["${rtmpsOrder}.service"];
        };
      }
      # ---- The login proxy: this end of the tunnel -------------------------
      # proxy.enable makes this box the "broadcast" end of the WireGuard link
      # to the proxy; modules/mailroom-tunnel has the interface, its key and
      # the firewall rules that leave the proxy nothing but the dashboard and
      # the feed ports.
      # The guard is on the option's existence, which a definition inside a
      # false mkIf would still need (asserted below with what to do).
      // lib.optionalAttrs hasTunnel {
        mailroomTunnel = lib.mkIf hostCfg.proxy.enable {
          enable = true;
          role = "broadcast";
        };
      };

    assertions = [
      {
        assertion = !hostCfg.proxy.enable || hasTunnel;
        message = "calamoose.mailroom.proxy.enable needs modules/mailroom-tunnel on this host: add \"mailroom-tunnel\" to the profile's extra_user_modules in the host's configuration.nix.";
      }
      {
        # Both ends of the tunnel are built from that one number: this box's
        # firewall admits it and the proxy's upstream URL names it.
        assertion = !(hostCfg.proxy.enable && hasTunnel) || cfg.api.port == config.calamoose.mailroomTunnel.dashboardPort;
        message = "services.mailroom.api.port (${toString cfg.api.port}) is not the port the tunnel to the login proxy lets through (calamoose.mailroomTunnel.dashboardPort). Change that option's default in modules/mailroom-tunnel and deploy both hosts.";
      }
      {
        assertion =
          !hostCfg.proxy.enable
          || lib.subtractLists (lib.optional cfg.listeners.srt.enable cfg.listeners.srt.port) feedPorts.udp
          ++ lib.subtractLists (lib.optional cfg.listeners.rtmp.enable cfg.listeners.rtmp.port ++ lib.optional cfg.listeners.rtmps.enable cfg.listeners.rtmps.port) feedPorts.tcp
          == [];
        message = "settings.nix: broadcastProxy.feedPorts names a port on which mailroom takes no feed here. The ingests are services.mailroom.listeners: srt (udp), rtmp and rtmps (tcp).";
      }
      {
        # Without plugins there is nothing to run in a moved service's place.
        assertion = pluginCfg.replaceStatic == [] || pluginCfg.enable;
        message = "calamoose.mailroom.plugins.replaceStatic names ${lib.concatStringsSep ", " pluginCfg.replaceStatic}, but calamoose.mailroom.plugins.enable is off: set it, or empty the list.";
      }
    ];

    # ./plugin-defaults.nix against the plugin list of the locked antlers. A
    # warning and not an assertion: the defaults only fill in an install, and
    # a key that antlers renamed must not keep a stream box from rebuilding.
    warnings = lib.optional (pluginCfg.enable && unknownDefaults != []) "modules/mailroom/plugin-defaults.nix names what the plugin list of the locked antlers (flakes/mailroom-plugins/catalogue.nix) does not have: ${lib.concatStringsSep ", " unknownDefaults}. mailroomd leaves such a value out when the plugin is installed: use the ids and keys of the list.";

    services.mailroom = {
      enable = true;

      # A real OBS on the server; what makes overlays, scenes of one's own and
      # the GPU path (hosts set obs.gpu.enable) possible.
      engine = "obs";

      # ---- Ingest --------------------------------------------------------
      # The listeners keep mailroom's defaults (SRT 8890/udp, RTMP 1935/tcp)
      # and are opened in the host firewall, like multichat's and chat-cards'
      # ports. Who reaches them from outside the LAN is the router's business.
      # SRTLA bonding (several modems into one feed) is not set up: it is
      # ingests.<name>.srtla = { enable = true; passphraseFile = ...; } on an
      # ingest of its own, with its UDP port (5000) opened by this same switch
      # (and a warning from mailroom about hiding /proc, which it explains).
      openFirewall = true;
      # RTMPS beside them (header, "RTMPS"). systemd reads the two files as root
      # and hands them to MediaMTX, at its start and at every reload.
      listeners.rtmps = lib.mkIf hostCfg.rtmps.enable {
        enable = true;
        host = rtmpsHost;
        certFile = "/var/lib/acme/${rtmpsHost}/fullchain.pem";
        keyFile = "/var/lib/acme/${rtmpsHost}/key.pem";
      };
      ingests =
        {
          live = {
            main = true;
            passwordFile = ingestPasswordFile "live";
          };
        }
        // lib.genAttrs hostCfg.extraIngests (name: {
          passwordFile = ingestPasswordFile name;
        });

      # What the connect panel and the guest invites print: the public name as
      # soon as remote feeds can come through the proxy, the LAN address until
      # then. A host that is reached from outside in another way sets it itself.
      publicHost = lib.mkDefault (
        if relayReady
        then proxyDomain
        else hostCfg.lanAddress
      );

      # ---- The dashboard, from the LAN -------------------------------------
      # The box is headless, so the dashboard listens on every address and is
      # opened in the firewall. mailroom then insists on a token (asserted),
      # and answers only to the names it is told: publicHost, the loopback
      # names and these. A request under any other name gets 403 "host not
      # allowed" before any login — that is what keeps a DNS-rebinding page
      # away — so a host lists the names its LAN really uses for it.
      #
      # With proxy.enable the login proxy is one more way in (header, "From
      # outside the LAN"): mailroomd takes proxyTokenFile from trustedProxies,
      # the proxy's end of the tunnel, and from no other address (there it is
      # a wrong token like any other), and answers to the public name, which
      # the proxy sends on as the Host header. The name is in allowedHosts
      # whether or not it is publicHost as well (above).
      api = {
        listenAddress = "0.0.0.0";
        openFirewall = true;
        tokenFile = apiTokenFile;
        allowedHosts =
          [hostCfg.lanAddress config.networking.hostName]
          ++ lib.optional hostCfg.proxy.enable proxyDomain;
        trustedProxies = lib.mkIf hostCfg.proxy.enable [cala-m-os.ip.tunnel.proxy];
        proxyTokenFile = lib.mkIf hostCfg.proxy.enable proxyTokenFile;
      };

      # ---- Remote-control apps ----------------------------------------------
      # obs-websocket through mailroom's gateway, on its default port and every
      # address (the module's default), with the password mailroomd generates
      # and shows on the dashboard. The gateway is what a phone's Start button
      # talks to: in a rehearsal it makes the rehearsal the show.
      # mailroom's module warns about this at every evaluation, on purpose:
      # obs-websocket has no TLS, so the login and the session cross the
      # network in the clear. That is accepted here — the port is reachable
      # from the LAN only, behind the owner's router, the same trust the
      # dashboard's plain http already takes — and the warning is left visible
      # rather than silenced, so that it is read again the day the port is
      # forwarded or the box moves to a network that is not the owner's.
      obsWebSocket = {
        enable = true;
        openFirewall = true;
        # The proxy does not pass this port on, so the dashboard shows the LAN
        # address for it, also when publicHost is the public name.
        publicUrl = lib.mkIf relayReady "ws://${hostCfg.lanAddress}:${toString cfg.obsWebSocket.port}";
      };

      # ---- Never on the air by itself --------------------------------------
      # A box that is power-cycled with nobody watching must not go live,
      # record or stay armed when it comes back: after a reboot mailroomd
      # starts off the air and says in the activity log what it did not
      # resume. Restarts within one boot (a rebuild, a crash, Restart OBS)
      # still resume a running show; Privacy comes back on whatever this says.
      output = {
        autoStart = "manual";
        resumeAfterReboot = false;
      };

      # switcher.offlineTimeoutMinutes stays unset. It ends a show after the
      # MAIN ingest has been offline that long, whatever scene is on program:
      # a show made from another ingest (a game feed, with no phone connected)
      # would be stopped by it in mid-air. A host that only ever streams from
      # its main ingest sets it (mailroom's example uses 15).

      # ---- Recovery without SSH --------------------------------------------
      # "Reboot server" on the dashboard's GPU card: what a headless box has
      # in place of someone pressing the button, for a driver change or a GPU
      # that fell off the bus. mailroomd refuses it while anything is live or
      # recording and asks for a confirmation; the reboot itself is one root
      # unit, the only root unit polkit lets mailroomd start.
      recovery.allowReboot = true;

      # ---- multichat is told about the show -------------------------------
      # One POST per event to multichat's go-live hint, over loopback (which
      # is the only place multichat takes it from, and why there is no token).
      # A go-live, or a rehearsal made the show, is stream.started: multichat
      # stops waiting for its next YouTube poll and looks now. A rehearsal is
      # NOT a start: mailroom sends stream.state with streaming = false for
      # it, which multichat reads as "not live", so nothing public is looked
      # for or announced.
      # stateIntervalSeconds repeats the state every minute while the show is
      # on, and after it for as long as a delivery had been given up on. That
      # is the only thing that tells a multichat that was restarting at the
      # start that the show is on, and the only repair for a stream.stopped
      # it missed. multichat starts no second boost for a "still live" it
      # already knows.
      #
      # The webhook is the STATIC service's and goes with it: a multichat
      # that is a plugin brings a target of its own, "plugin-multichat", to
      # the same /api/live (the plugin's manifest), and two targets would
      # tell it everything twice. The repeated state does not go: it is set
      # whenever plugins are on, because the plugin's target relies on it in
      # exactly the same way.
      integrations = lib.mkMerge [
        (lib.mkIf hasMultichat {
          webhooks.multichat.url = "${loopback multichat.port}/api/live";
        })
        (lib.mkIf (hasMultichat || pluginCfg.enable) {
          stateIntervalSeconds = 60;
        })
      ];

      # ---- Plugins -----------------------------------------------------------
      # Header, "Plugins". Three things are this host's and not the
      # dashboard's:
      #   defaults    what an install of one of the three is filled in with
      #               (./plugin-defaults.nix), and whether it starts: not
      #               while the static service of the same name runs and
      #               holds the port, so that an install made ahead of the
      #               move ends stopped instead of failing to bind. An entry
      #               of that file for a plugin with no static service here
      #               passes through as written (it starts unless it says
      #               `start = false`).
      #   openPorts   a plugin cannot open a firewall port. 8081 and 8787 for
      #               every address, as the static services have them (they
      #               open the same two themselves until they are moved:
      #               harmless twice);
      #   openPortsFrom   8082 for battlestation alone, the rule the static
      #               cobblemon-overlay module makes: its ingest and its
      #               /control take no login.
      # The three numbers are a contract with battlestation's game mod and
      # with the overlays below, which is why they are opened by number and
      # not as a range for whatever a plugin might ask for.
      plugins = lib.mkIf pluginCfg.enable {
        enable = true;
        defaults = lib.mapAttrs (id: entry: entry // lib.optionalAttrs (staticServices ? ${id}) {start = !staticServices.${id}.runs;}) pluginDefaults;
        openPorts = [pluginDefaults.multichat.port pluginDefaults.chat-cards.port];
        openPortsFrom.${toString pluginDefaults.cobblemon-overlay.port} = ["${cala-m-os.ip.studio.battlestation}/32"];
      };

      # ---- Overlays ----------------------------------------------------------
      # Pages of the other services on this box as browser sources "Overlay
      # <name>", which mailroom keeps in OBS: after a reinstall or a new scene
      # collection they are back without anyone opening OBS, and a page that
      # was not being served when OBS started is reloaded once it answers.
      #
      # url, width and height are mailroom's and are written back at every
      # start; change them here. x, y, scale and visible are where an item is
      # FIRST put, once per scene. After that the item is the operator's: move,
      # resize or hide it in the dashboard's layout editor (Scenes view) or in
      # OBS, and it stays that way — nothing here moves it again.
      #
      # The positions are the retired studio scenes' (see `at` above). OBS
      # keeps Mailroom's scenes in relative coordinates, so when a host raises
      # its canvas every item grows with it and keeps its place; the pages
      # themselves keep the pixel size given here, magnified. Sharper text
      # after such a raise is a bigger page here, at the cost of drawing it:
      # OBS draws every page on the CPU, GPU or not, which is why each has the
      # size of what it shows and the full-frame ones start hidden.
      #
      # "Hidden" layers are there to be switched on when wanted: dashboard >
      # Scenes, pick the scene, tick the item's eye. The Overlay sources can
      # also be added to a scene of one's own there (Add source).
      # Privacy takes no overlay and the vertical canvas's scenes get none;
      # mailroom refuses the first and leaves the second to the layout editor.
      #
      # The overlays of a service that a plugin has replaced
      # (plugins.replaceStatic) STAY configured here, under the same names
      # and on the same loopback ports, whether its plugin is installed,
      # stopped or removed. That is on purpose: mailroom deletes an
      # overlay's OBS input, and with it the operator's layout for it, when
      # the overlay leaves the configuration, and a plugin's own overlays
      # leave it whenever the plugin is removed. While the entries are here
      # the move changes nothing in OBS, and the Plugins view shows the
      # plugin's overlays of the same names as "shadowed by the host
      # configuration". (Dropping the entries so that the plugin's own take
      # over is a later change, to make off air once each shows as shadowed.)
      obs.overlays = lib.mkMerge [
        (lib.mkIf (hasMultichat || replaced "multichat") {
          # The chat column on the left edge. direction=down is multichat's
          # default flow (newest at the bottom), spelled out as the studio
          # source had it.
          chat = overlay {
            url = "${loopback multichatPort}/overlay?direction=down";
            width = 350;
            height = 475;
            x = 0;
            y = 223;
            scenes = chatScenes;
          };
          # Follow, cheer, sub and raid pop-ups, top right. The theme is the
          # one modules/multichat makes active, by name, so the two cannot
          # drift apart (for a multichat that is a plugin: the one its
          # defaults make active).
          alerts = overlay {
            url = "${loopback multichatPort}/alerts?theme=${lib.escapeURL alertsTheme}";
            width = 1000;
            height = 800;
            x = 1420;
            y = 0;
            scale = 0.5;
            scenes = chatScenes;
          };
          # The giveaway's case reel, full frame. The page is see-through and
          # empty between draws; it still costs a full-frame layer, so it is
          # switched on for a draw.
          giveaway = overlay {
            url = "${loopback multichatPort}/giveaway?overlay";
            width = 1920;
            height = 1080;
            scenes = showScenes;
            visible = false;
          };
        })
        (lib.mkIf (hasChatCards || replaced "chat-cards") {
          # chat-cards' pack-opening overlay, full frame (the page is made
          # for 1920x1080).
          cards = overlay {
            url = "${loopback chatCardsPort}/overlay";
            width = 1920;
            height = 1080;
            scenes = showScenes;
            visible = false;
          };
        })
        (lib.mkIf (hasCobblemon || replaced "cobblemon-overlay") {
          # The Cobblemon Initiative's pages, where the studio's Gameplay
          # scene had them: capture and loss pop-ups top centre, the badge
          # count bottom right, the graveyard strip along the bottom. They
          # only mean something while the game runs, so all three wait hidden.
          cobblemon-toasts = overlay {
            url = "${loopback cobblemonPort}/overlay/toasts";
            width = 800;
            height = 600;
            x = 558;
            y = 0;
            scale = 1.44;
            scenes = showScenes;
            visible = false;
          };
          cobblemon-badges = overlay {
            url = "${loopback cobblemonPort}/overlay/badges";
            width = 250;
            height = 100;
            x = 1570;
            y = 820;
            scale = 1.4;
            scenes = showScenes;
            visible = false;
          };
          # The page anchors its whole scene to the bottom edge and leaves
          # everything above the skyline see-through. The studio source was
          # 600 px high with the top 381 cropped away; mailroom has no crop,
          # so the page is given the height of what it draws instead.
          cobblemon-graveyard = overlay {
            url = "${loopback cobblemonPort}/overlay/graveyard?tooltips=1";
            width = 1000;
            height = 220;
            x = 360;
            y = 736;
            scale = 1.56;
            scenes = showScenes;
            visible = false;
          };
        })
      ];

      # chat.twitch stays off: multichat owns chat on this box, and mailroom's
      # bot would need a long-lived chat token of its own (a new secret).
      # Nothing is lost with it. Every command upstream's guides give as chat
      # (!rehearse, !yv on, !obs gpu, ...) has its button on the dashboard,
      # and the Live view's command box runs any of them as typed. To have
      # the bot after all: chat.twitch = { enable = true; channels = [...];
      # nick = "<bot account>"; tokenFile = <an optional calamoose.secrets
      # entry with restartUnits = ["mailroomd.service"]>; }.
    };

    # ---- Other stream settings (setups) --------------------------------------
    specialisation =
      lib.mapAttrs' (name: module: lib.nameValuePair "setup-${name}" {configuration = module;})
      hostCfg.setups;

    # ---- RTMPS: the certificate (header, "RTMPS") -----------------------------
    security.acme = lib.mkIf hostCfg.rtmps.enable {
      acceptTerms = true; # Let's Encrypt's, as on the homelab host
      defaults.email = cala-m-os.globals.defaultEmail;
      certs.${rtmpsHost} = {
        dnsProvider = "cloudflare";
        credentialFiles.CLOUDFLARE_DNS_API_TOKEN_FILE = config.calamoose.secrets."cloudflare-dns-token".path;
        # Asked directly whether the record is there yet: the LAN's resolver
        # may answer for rtmps.host by itself, or remember that there was none.
        dnsResolver = "1.1.1.1:53";
        reloadServices = ["mailroom-mediamtx.service"];
      };
    };
    systemd.services.${rtmpsOrder} = lib.mkIf hostCfg.rtmps.enable {
      # TLS to Let's Encrypt needs a clock that is right. While the token is not
      # there the unit cannot start; like every consumer of an online secret it
      # is not ordered onto the fetch but tries again (upstream: 15 minutes
      # apart), and the token's arrival restarts it at once.
      after = ["time-sync.target"];
      wants = ["time-sync.target"];
      serviceConfig.Restart = "on-failure";
    };
    systemd.services.mailroom-mediamtx = lib.mkIf hostCfg.rtmps.enable {
      # MediaMTX, and with it every ingest and the program, starts only when both
      # files are there. This unit makes them on a fresh box (self-signed, without
      # the network) and does nothing once a real certificate has been issued.
      after = ["acme-${rtmpsHost}.service"];
      wants = ["acme-${rtmpsHost}.service"];
    };

    # Generated once, before the units that read them (mailroomd also loads
    # the proxy token as a credential, where a host has one). A unit rather
    # than an activation snippet, so that its place in the boot order is
    # written down (before =) and a failed run is tried again.
    systemd.services.mailroom-secrets = {
      description =
        "Mailroom: "
        + (
          if hostCfg.proxy.enable
          then "the ingest passwords, the dashboard token and the proxy token"
          else "the ingest passwords and the dashboard token"
        )
        + ", generated once";
      wantedBy = ["multi-user.target"];
      before = [
        "mailroom-auth.service"
        "mailroom-mediamtx.service"
        "mailroomd.service"
        "mailroom-gpu-check-quick.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe secretsGenerator;
        # A failure (a full disk) is tried again by itself; the units that
        # wait for a file retry on their own and start once it is there.
        Restart = "on-failure";
        RestartSec = 10;
        UMask = "0077";
        NoNewPrivileges = true;
        PrivateNetwork = true;
        ProtectHome = true;
      };
    };

    # ---- Plugins: a build must not take the box from OBS ----------------------
    # A plugin is built on this box when it is installed or updated. The
    # user mailroom-plugins asks for the build, and what a user other than
    # root asks of nix is done by the Nix daemon: the builders and the
    # downloads run there, not in the plugins' slice with its CPU ceiling.
    # Idle scheduling for the daemon's CPU time and its disk access is what
    # keeps such a build from taking either from OBS: it gets what nothing
    # else wants.
    # That is all these two options reach: what goes THROUGH the daemon (the
    # plugin builds and list fetches of mailroom-plugins, and any other nix
    # that is not root's). `sudo nixos-rebuild` is not among it: root's nix
    # opens the store itself and builds in its own process tree, at normal
    # priority (as root, `nix store info` answers "Store URL: local", not
    # "daemon", also with the daemon's socket in place; seen with Nix 2.34,
    # not on the box). A rebuild on the box competes with OBS for the CPU
    # and the disk like any other program, which is the reason to rebuild
    # off air (hosts/broadcast).
    nix.daemonCPUSchedPolicy = lib.mkIf pluginCfg.enable "idle";
    nix.daemonIOSchedClass = lib.mkIf pluginCfg.enable "idle";

    # ---- Plugins: the data of a replaced static service ------------------------
    # mailroom-plugins-adopt@<id>.service, one unit for each service in
    # plugins.replaceStatic, runs the script above (adoptScript) for that
    # service. What it copies:
    #   multichat           /var/lib/private/multichat      (the giveaway's
    #                       pool, winners and turns, the rotated Twitch
    #                       refresh token, the YouTube quota ledger)
    #   chat-cards          /var/lib/private/chat-cards     (the pack session,
    #                       the captures)
    #   cobblemon-overlay   /var/lib/cobblemon-overlay      (the attempt
    #                       counter, the cemetery)
    # to /var/lib/private/mailroom-plugins/<id>, the state directory of
    # mailroom-plugin@<id>.service. The copy holds a marker file,
    # .adopted-from-static, and the marker's time is the line between what
    # was copied and what either side wrote afterwards. With the old
    # directory a real directory:
    #   - no target yet (the plugin was installed stopped, as this host's
    #     defaults have it): the old directory is copied with cp -a under a
    #     temporary name beside the target, gets the marker, and is renamed
    #     into place with a rename that replaces nothing;
    #   - a target without the marker (the plugin was started before its
    #     service was moved and made a state of its own): the plugin is
    #     stopped, its directory renamed to <id>.before-adopt-<UTC time>,
    #     the copy made as above, and the plugin started again if it ran.
    #     An EMPTY one is removed instead of renamed: systemd makes the
    #     directory for every start of the plugin, also for a start that
    #     is then refused (the gate, below), and there is nothing in it to
    #     keep;
    #   - a target with the marker, and nothing in the old directory that is
    #     newer than the marker: nothing. That is every run after a move;
    #   - a target with the marker, and something in the old directory IS
    #     newer: the static service ran again after the copy was made (the
    #     move was taken back, and is now made a second time). When the
    #     plugin never wrote to that copy (nothing in it is newer than the
    #     marker), the copy is renamed to <id>.before-adopt-<UTC time> and
    #     the service's data copied anew, as above. When it did, each side
    #     holds something the other lacks and no rule says which is right:
    #     the unit FAILS, changes nothing, and its log names the two ways
    #     out with the commands: `touch` a file .kept-over-static in the
    #     plugin's directory to keep the plugin's state, or rename the
    #     plugin's directory away to take the service's. The kept file
    #     settles what the service had written until then and no more: a
    #     later run of the static service is asked about again.
    # Without an old directory there is nothing to adopt, and nothing
    # happens. That is also how adoption ends for a service: its old
    # directory is renamed away once the way back is no longer wanted
    # (hosts/broadcast, step 4). Until then the old directory stays a
    # source: a plugin directory that loses the marker (the plugin Removed
    # with "Also delete its data", a restore that skipped the dot file) is
    # filled from it again at the next run.
    # The script never moves, changes or deletes the original and never
    # overwrites a target: the previous generation still boots with its
    # data, and a second run changes nothing. What it removes is a copy of
    # its own that it could not finish, and a plugin directory with
    # nothing in it. Before it copies it asks whether the copy fits (the
    # data's size, a tenth more, and 64 MB to spare) and fails without
    # writing anything when it does not. systemd hands the copy to the
    # plugin's dynamic user at the plugin's next start (it re-owns a state
    # directory whose owner is another user's).
    #
    # When a unit runs, and what waits for it:
    #   - before mailroomd and before its plugin's unit, at every boot and at
    #     every switch (it is wanted by multi-user.target and does NOT stay
    #     active, last point). The switch that moves a service removes its
    #     static unit, and switch-to-configuration stops removed units
    #     before it starts anything; `conflicts` and `after` on the old unit
    #     say the same to systemd, and the script still refuses, with a
    #     failure, while the old unit is anything but stopped;
    #   - before every start of its plugin: the plugin's unit wants it and
    #     is ordered after it (the drop-in below), so each start, the
    #     automatic restart after a crash among them, gets a new answer
    #     from it. The answer is a file: a run that ends well writes
    #     /run/mailroom-plugins-adopt/<id>, every run removes it first, and
    #     the gate (adoptGate, ExecStartPre= of the plugin's unit through
    #     the same drop-in) lets the plugin start only while it is there.
    #     So the plugin of a moved service does not start when the copy
    #     failed or was refused. It must not: started on an empty directory
    #     it would run the giveaway without its pool, and what viewers
    #     entered in the meantime would be set aside by the next,
    #     successful, run;
    #   - wanted and gated, not required. With Requires= a failed run fails
    #     the plugin's start as a dependency and leaves its unit
    #     "inactive": mailroomd then sends the plugin's start once every
    #     45 s (15 s of waiting for it to show, 30 s of back-off), and the
    #     card reads "Stopped", with a reason that does not name the
    #     adoption (adoptGate has the details). A start that the gate
    #     refuses fails in the unit
    #     itself, and mailroom's template restarts that by itself with a
    #     back-off of 2 s to 15 s: a state mailroomd leaves alone. The
    #     card reads "Starting", after three tries "Crashing" (a state
    #     mailroom's alert watch is told of), its log has the gate's line
    #     with where to look, and the plugin starts by itself at the first
    #     try after the cause is gone. While it waits, this unit runs at each
    #     try, four times a minute at the end: for a refusal that is two
    #     looks through the directories and its lines in the journal
    #     (about 6 KB a minute), which is why the copy is not tried
    #     without room for it. Wants= also keeps a stop or restart of this
    #     unit by hand from reaching the plugin;
    #   - no start limit (adoptService): it runs at every start of the
    #     plugin, and the plugin has none;
    #   - one unit for each service, not one for all. A plugin whose
    #     adoption unit fails does not start. With one unit, a copy that
    #     does not fit on the disk for the service being moved today would
    #     take that from the plugins that were moved last week;
    #   - no RemainAfterExit, on purpose. A start of a unit that is still
    #     active does nothing, so a unit that stayed active would not look
    #     again when the plugin starts, and its note would be the word of
    #     the boot. A oneshot that ends is run again by every start that
    #     wants it, which costs a few stat calls once the marker is there.
    # Measured with these units and drop-ins as rendered, the script and
    # the gate, under a systemd 260 manager with a stand-in for the plugin
    # (mailroom's restart settings and StateDirectory=) and one for
    # mailroomd's reconciler (start what is "inactive", look again a
    # second later: mailroomd as it was then. It has since been given a
    # wait of 15 s before it sends a start again, so it sends no more
    # starts than the stand-in did): a start of a plugin runs its unit, and
    # no other service's, first and the plugin finds the copied data; a
    # plugin's automatic restart after a crash and a switch that changed the
    # units' text each run it again and leave a running plugin its process,
    # and so do a stop and a restart of the adoption unit by hand; a plugin
    # whose process dies right after every start, restarted by hand twice
    # in ten seconds, goes on being restarted as without the drop-in. A
    # second move with both sides changed, then Start: in 60 s two starts
    # were sent (the operator's, and one of mailroomd's while the first
    # still waited), the script ran 8 times, the plugin's process never,
    # and the plugin was up 6 s after the `touch` that chose its state,
    # with nothing else done; Stop on the card ends the tries. A copy
    # without room: refused 7 times in 45 s with the disk's use unchanged
    # throughout, and the plugin up with the data 6 s after room was made.
    # While one service's unit fails, the plugin of another is started,
    # and restarted after a crash, as if nothing were wrong. A plugin that
    # runs, or sits between two automatic restarts, on a state of its own
    # at the switch that moves its service ends up running on the
    # service's data, its own set aside. Not exercised: systemd as PID 1
    # with the real template (DynamicUser, the log namespace), and
    # mailroomd itself beside it.
    systemd.services."mailroom-plugins-adopt@cobblemon-overlay" = adoptService "cobblemon-overlay";
    systemd.services."mailroom-plugins-adopt@chat-cards" = adoptService "chat-cards";
    systemd.services."mailroom-plugins-adopt@multichat" = adoptService "multichat";
    # A plugin's unit is an instance of mailroom's template
    # mailroom-plugin@.service; an instance gets settings of its own through
    # a drop-in. Written as unit text and not as systemd.services.<name>:
    # that would also write NixOS's default Environment= lines (PATH among
    # them) into the drop-in, over whatever the template sets. Only the
    # plugins of moved services get one, each for its own adoption unit:
    # the unit is wanted and waited for, and the gate is added to the
    # template's ExecStartPre=. It runs after mailroom's stager, which
    # writes to the unit's runtime directory and nowhere in its state
    # directory: a start that ends at the gate leaves that one empty.
    systemd.units = lib.listToAttrs (map (id:
      lib.nameValuePair (pluginUnit id) {
        overrideStrategy = "asDropin";
        text = ''
          [Unit]
          Wants=${adoptUnit id}
          After=${adoptUnit id}

          [Service]
          ExecStartPre=+${lib.getExe adoptGate} ${id}
        '';
      })
    replacedIds);

    # On every login's PATH. mailroom's own validation kit (mailroom-gpu-check)
    # is put there by its module once a host sets obs.gpu.enable; tmux is for
    # running it: its off-air levels take minutes to hours, and upstream's
    # guide wants them inside tmux so a dropped SSH session does not end one.
    # The `multichat` command comes with the static service's module; once
    # multichat is a plugin it is put here instead, because the checklists
    # use it (hosts/broadcast). It is this flake's multichat and the plugin
    # runs antlers': both talk to whatever answers on the port they are
    # given, so always give it (`--port 8081`).
    environment.systemPackages =
      [ctl pkgs.tmux]
      ++ lib.optional (replaced "multichat") inputs.multichat.packages.${pkgs.stdenv.hostPlatform.system}.default;
  };
}
