# The Company's values for the three mailroom plugins that replace the static
# multichat, chat-cards and cobblemon-overlay services (modules/mailroom,
# calamoose.mailroom.plugins): what services.mailroom.plugins.defaults is on a
# host that turns plugins on. modules/mailroom adds `start` to each entry and
# opens the ports named here.
#
# ── What this file is, and what it is not ───────────────────────────────────
# A SEED. mailroomd fills these values in when a plugin is installed and the
# install dialog left the matching field as it found it; a plugin that is
# installed keeps what it has. From the install on, a plugin's settings are
# state on the box (/var/lib/mailroom/plugins/<id>), changed on the dashboard:
# editing this file changes nothing for an installed plugin, and nothing here
# installs one.
#
# Until a service is moved (calamoose.mailroom.plugins.replaceStatic), its
# static module stays the truth for it: modules/multichat/configuration.nix,
# modules/chatcards/configuration.nix, modules/cobblemon-overlay/
# configuration.nix. This file says the same thing in the plugins' own setting
# ids, so that the plugin starts as the service it replaces. After the move
# this file is the truth for a FRESH install, and the box for a running one.
# Change one side before the move, change the other with it.
#
# ── The ids are antlers' ────────────────────────────────────────────────────
# A plugin's id, its settings' keys and their types are the catalogue's:
# github:CalamooseLabs/antlers, flakes/mailroom-plugins/catalogue.nix. At an
# install mailroomd drops a key the plugin does not declare without a word, and
# drops a value of the wrong type with a line in its log; modules/mailroom
# therefore warns at evaluation about an id or a key the locked antlers does
# not have. The types that matter below: a "list" is a list of texts, "json"
# any JSON value, a "number" that is a count is written without a decimal
# point.
#
# ── No secret belongs here ──────────────────────────────────────────────────
# This file ends up in the Nix store and in mailroomd's configuration, both
# readable by every user of the box. The five secrets of these services are
# typed into the plugins' secret fields on the dashboard (hosts/broadcast has
# which Proton Pass entry goes into which field). multichat's plugin would
# also drop every key and token it found in `config` below.
let
  # The Twitch application's client id, the channel and its numeric id: not
  # secrets (modules/multichat/ids.nix says why), and the one place they are
  # written down for the static service and the plugin alike.
  ids = import ../multichat/ids.nix;

  # The ports are a contract with what is outside this repository's reach at
  # run time: battlestation's game mod pushes to :8082 (modules/tci-run,
  # overlayUrl), the producer's phone opens :8787/scan, the giveaway is run
  # from the LAN on :8081/giveaway, and the OBS overlays of modules/mailroom
  # name all three on loopback. They are the static services' ports, and the
  # catalogue's own.
  multichatPort = 8081;
  chatCardsPort = 8787;
  cobblemonPort = 8082;

  # modules/multichat/configuration.nix has the reasoning for each of these;
  # the comments here only say what a value is.
  # The number of packs the campaign hands out, quoted in the terms. Entrants
  # 1 to packCap are a guaranteed queue; it is not a lock on the draw button.
  packCap = 1000;
  # Where the terms are published; the bot answers !terms with it.
  termsUrl = "https://store.thecompany.inc/pages/giveaway-terms";
  # The /alerts theme. modules/mailroom puts this name into the URL of the
  # "alerts" overlay once multichat is a plugin.
  alertsTheme = "The Company, Inc";
in {
  multichat = {
    port = multichatPort;
    # Every interface, as the static service: the /giveaway page is used from
    # another device on the LAN. (The catalogue's own answer is loopback.)
    lan = true;
    settings = {
      twitchChannels = [ids.channel];
      # An entry that starts with "@" is a handle, anything else a channel id.
      youtubeChannels = ["UCP3z2Yd_oe3b2Jnj3gaLsgA"];
      # The Open, Close and Draw buttons answer the LAN, with no control
      # token: who is on this LAN is the router's business.
      controlAccess = "lan";
      # EventSub (alerts, the follow gate, chat replies): all three or none;
      # the plugin refuses to start on a part of them. The two secrets that
      # belong to them are the Twitch client secret and the refresh token of
      # the channel with THIS broadcaster id.
      twitchClientId = ids.clientId;
      twitchLogin = ids.channel;
      twitchBroadcasterId = ids.broadcasterId;
      # Merged over the settings.json the plugin generates from the fields
      # above: the three blocks the static service's settings.json carries
      # besides them, value for value.
      config = {
        # Follows pop up as The Company, Inc office memo; every other kind of
        # alert keeps the default card.
        alerts = {
          activeTheme = alertsTheme;
          themes = [
            {
              name = alertsTheme;
              style = "company-memo";
              events = ["follow"];
              options = {};
            }
          ];
        };
        # The !enter giveaway. requireFollow and replies need the EventSub
        # token; they are on because the three ids above are set.
        giveaway = {
          enabled = true;
          channel = ids.channel;
          prefix = "!";
          command = "enter";
          requireFollow = true;
          replies = true;
          firstN = packCap;
          # No milestone draws: with a step of 0 the pool beyond firstN is
          # only drawn from by hand.
          followerStep = 0;
          milestoneDraws = 1;
          # Not a fixed "MST": the zone has to follow daylight saving time.
          timezone = "America/Denver";
          messages = {
            entered = "Thank you for entering, @{user}!";
            enteredPool = "Thank you for entering, @{user}! All ${toString packCap} packs are spoken for — you are on the waitlist.";
            terms = "@{user} 📋 Full giveaway terms & conditions: {terms}";
          };
          # An informational command, not a gate on entering.
          terms = {
            required = true;
            command = "terms";
            version = "1";
            url = termsUrl;
          };
          # What the winner types in chat to say what happens to the pull.
          disposition = {
            enabled = true;
            mail = "mail";
            donate = "donate";
            destroy = "destroy";
            pass = "pass";
          };
        };
        # Each drawn winner gets a five-card pack opened by chat-cards, over
        # loopback: same box, so neither side needs a token.
        integrations.subscribers = [
          {
            name = "chat-cards";
            adapter = "chat-cards";
            baseUrl = "http://127.0.0.1:${toString chatCardsPort}";
            events = ["giveaway.turn.start"];
            enabled = true;
            packSize = 5;
          }
        ];
      };
    };
  };

  chat-cards = {
    port = chatCardsPort;
    # The producer's phone opens /scan.
    lan = true;
    settings = {
      segment = "pokemon";
      packSize = 5;
      # The other half of multichat's giveaway loop: every pack is reported
      # to its ledger. Loopback, so no token.
      reportUrl = "http://127.0.0.1:${toString multichatPort}/api/turn-report";
    };
  };

  cobblemon-overlay = {
    port = cobblemonPort;
    # battlestation pushes the game state to /ingest. The firewall lets that
    # one address in and nobody else (modules/mailroom, openPortsFrom).
    lan = true;
    # The static service runs on the app's own values, which are the
    # catalogue's defaults too: nothing to say here.
    settings = {};
  };
}
