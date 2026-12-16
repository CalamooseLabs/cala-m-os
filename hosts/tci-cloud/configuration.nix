##################################
#                                #
#  TCI Cloud Server (public)     #
#  Hetzner Cloud CCX33 (US)      #
#  5.78.214.170                  #
#                                #
#  The Cobblemon Initiative      #
#  PUBLIC multiplayer fleet: no  #
#  whitelist, hub + warden + up  #
#  to ten worlds at once, solo   #
#  or co-op groups of up to      #
#  four on terms they choose.    #
#  Runs itself: no operator in   #
#  the loop. 8 vCPU / 32 GB /    #
#  240 GB.                       #
#                                #
##################################
#
# What this box is: the OPEN Cobblemon Initiative server. The cagelocke event
# it was first deployed for is over (2026-11) and the same CCX33 is rebuilt
# from scratch as a public fleet: anyone carrying the pack may join — no hub
# whitelist, no provisioning allowlist — and TheCalamoose is the only op.
# Nobody runs it day to day. Every dead end a player can reach is one they can
# leave by themselves: that is what the mod module's PUBLIC FLEET knobs set
# below are for (their manual is the header of nix/tci-server.nix in the
# cobblemon-initiative repo; the players' side is that repo's wiki page
# Development-Multiplayer-Server).
#   The player flow, in four steps:
#     1. Join 5.78.214.170 with the multiplayer pack. The lobby greets every
#        joiner with clickable [Play solo] [Co-op venture] [Watch a run]
#        [Status].
#     2. Solo: /tci-hub play boots your own world and transfers you into it;
#        /tci-hub candy on|off (or the greeting's [ON] [OFF]) chooses Mom's
#        Rare Candy for the next run that begins (soloTerms, mod 1.0.24).
#        Co-op: /tci-hub coop invite <name> (up to four); the founder sets the
#        terms — soul link (ONE health bar and ONE hunger bar, one death ends
#        it for all) or none (a fallen colleague can be revived within 120 s,
#        else the run fails for the group), PvP, trading & battling, Mom's
#        Rare Candy — everyone agrees, the founder signs, and /tci-hub play
#        boards the whole group. Three starters, four seats: the fourth to
#        choose gets 30 Poké Balls.
#     3. A run that ends by death walks its players back to the lobby by itself
#        (solo: some ten seconds after the death) and the next /tci-hub play
#        starts a fresh world — the Classic death, the standard (step 4).
#        /tci-hub abandon | coop leave | coop disband end a world or a group
#        for good — no operator.
#     4. In the world, /settings changes that run's rules for the rest of the
#        run (worldSettings, mod 1.0.25): difficulty (the world stays
#        hardcore), the death — Classic, or KEEP WORLD: the fallen go back to
#        the lobby ALIVE, the world is kept and closes, and they re-queue to
#        continue — the Nuzlocke rules and the progression knobs. The solo
#        owner or any member changes them, anyone else reads; the next run
#        starts on the standard rules. From the lobby, /tci-hub spectate
#        watches somebody else's run (header: Watching a run).
#
# Deploy from devbox at /etc/nixos, or from the box itself. The cobblemon-
# initiative input is a PRIVATE repo: on devbox only root's nix holds the GitHub
# token for it (modules/nix-github-token), so the devbox commands below run under
# sudo (--preserve-env=SSH_AUTH_SOCK lets root's ssh use your agent's YubiKey
# key). The box holds the SAME token itself: enableSecrets = "online" fetches it
# from Proton Pass into root's nix.conf (see below), so once installed it can
# `nixos-rebuild` straight from github:CalamooseLabs/cala-m-os and reinstall
# itself with no flags. Both need the Proton Pass PAT on the box; the first
# install seeds it (step 3).
#
#   First install (no custom ISO, no support ticket):
#     1. Create the server (x86 CCX, any placeholder image) with NO Volumes
#        attached, so the root disk is the only /dev/sdX (HETZNER-CLOUD/disko.nix).
#     2. `publicHost` below is the box's IPv4 literal (5.78.214.170): nothing to
#        resolve. When play.thecompany.inc gets an A record pointing at it
#        (`dig +short play.thecompany.inc @1.1.1.1`), switch publicHost AND the
#        client pack's --server-address to the name; the AAAA record only
#        after step 4.
#     3. Enable Rescue (linux64) with your SSH key, reset into it, and check the
#        box boots UEFI — this layout needs it, CCX servers do, the CX line does
#        not: `ls /sys/firmware/efi` in the rescue shell (and `lsblk` that
#        /dev/sda is the only disk). Then run:
#          mkdir -p extra/var/lib/proton-pass-cli
#          (umask 077; printf '%s' 'pst_…' >extra/var/lib/proton-pass-cli/pat)
#          sudo --preserve-env=SSH_AUTH_SOCK nix run github:nix-community/nixos-anywhere -- \
#            --flake .#tci-cloud --target-host root@5.78.214.170 \
#            --extra-files ./extra \
#            --generate-hardware-config nixos-generate-config \
#              ./machines/workstations/HETZNER-CLOUD/hardware-configuration.nix
#          rm -rf extra; ssh-keygen -R 5.78.214.170
#        (The PAT is a Proton Pass Personal Access Token granted the Cala-M-OS
#        vault, the one build-pat-iso / flash-iso --with-pat take. --extra-files
#        lands it at /var/lib/proton-pass-cli/pat, root 0600, BEFORE nixos-install
#        runs this config's activation, which fetches admin_password and
#        nix-github-token fail-closed: with no PAT and no session that activation
#        aborts before the users snippet and the install fails. The alternative is
#        the PAT-bearing installer, build-pat-iso or cala-reinstall on a box that
#        already holds the PAT, which seeds the same file (wiki: ISO-Installer).
#        --generate-hardware-config replaces the placeholder profile with the
#        real box's — commit it. Never rerun nixos-anywhere on an installed box
#        by accident: it wipes the disk; updates go through nixos-rebuild below.)
#        If the kexec step fails with "Address not available" (a kernel 7.0
#        rescue kernel), add `--kexec-extra-flags -c`.
#        nixos-anywhere kexecs the rescue system into a NixOS installer, applies
#        this host's disko layout and installs the FULL config in one pass. The
#        box comes up on DHCP (calamoose.hetznerCloud, both addresses null).
#     4. Pin the addresses: ipv4Address = "5.78.214.170" (DHCP off) and the
#        IPv6 /64 from the Cloud Console into ipv6Address below, redeploy, and
#        confirm `curl -6 https://ifconfig.co` works from the box. Only then
#        publish the AAAA record.
#   Updates — from devbox:
#     sudo --preserve-env=SSH_AUTH_SOCK nixos-rebuild switch --flake .#tci-cloud \
#       --target-host hub@5.78.214.170 --sudo
#   or on the box, whose root nix.conf !includes the token Proton Pass hands it
#   (/run/proton-secrets/nix-github-token, fetched at boot by
#   proton-secrets-fetch.service, which retries until Proton answers; `sudo
#   proton-secrets doctor` if a private fetch is refused):
#     ssh hub@5.78.214.170 sudo nixos-rebuild switch \
#       --flake github:CalamooseLabs/cala-m-os#tci-cloud
#   A switch that changes the warden's config restarts the warden (new caps
#   apply at once) but never the hub or a running world: both are
#   restartIfChanged = false and read their marker, JVM flags and unit
#   settings at launch. A restarted warden holds memory again for the worlds
#   it finds still booting, but no longer for one that had only just come up
#   (Sizing), and it reclaims nothing for its first hour (Nobody retires
#   worlds by hand). After changing a hub-side knob (greeting, coop.terms,
#   selfService, clientGate, soloTerms, worldSettings, spectate) restart the
#   hub when the lobby is quiet; worlds pick everything up as they next start.
#   The game bundle: the box builds it ITSELF (services.tci-server.bundleBuild,
#   the mod module's BUNDLE BUILD) from the flake input that pins the mod — the
#   repo's own `gradle build` + build_mrpack.py --profile server pipeline runs on
#   the box into /srv/tci/bundle-<version>-<source id>/ and flips /srv/tci/bundle.
#   A fresh box's hub waits for the first build (tci-bundle-ready), so a new
#   install needs no deploy step, and the bundle needs no GitHub fetch of its
#   own (the ~2 GB source travels inside the system closure). Whatever the pin
#   moves to gets its first full build ON THIS BOX — and the public co-op code
#   (new in mod 1.0.21; 1.0.22 was the go-live round, 1.0.23 followed on
#   2026-12-06; since the merge of the change that moved it, the pin names
#   1.0.25, which carries 1.0.24 as well: b4f93709, the head of the mod's
#   pull request #16) its first real play: watch that build, and walk the
#   player flow once yourself before the address circulates. The same
#   pipeline was run off the box for 1.0.22 (gradle build, then
#   build_mrpack.py --profile server --cache --out-dir) and again for the
#   1.0.23 pin on 2026-12-06 (from a git archive of 289f0035,
#   with a fresh gradle home), and both bundles booted with no function, tag
#   or mixin error: 107 mods on 1.0.22, 105 on 1.0.23 (the sorter and the
#   kyrptconfig nested in it are gone, and so is /invsort). That proves the
#   source builds and loads, not that THIS box's first build goes through.
#   1.0.24 and 1.0.25 had no such run before this pin: neither was built into
#   a bundle or a pack, and a lobby, the warden and a 1.0.25 world have never
#   run together as a fleet — each half was played on a dev server (from the
#   Gradle classpath, a hand-written marker, warden.py or a stub beside it;
#   the mod wiki's Development-Multiplayer-Server, Verified, and not). This
#   box's build is the first, and its first hub restart the first time the
#   candy choice, /settings, the gallery and the run ledger meet each other:
#   walk the flow yourself (ROLLING OUT, below). The 1.0.23 run's first try
#   failed on HTTP 429 (Too Many Requests) from Maven Central while fetching
#   the voxy build's dependencies, and a retry a minute later went through; if
#   the box's build fails that way, `sudo tci-bundle build` again.
#     ssh hub@5.78.214.170 'journalctl -fu tci-bundle-build'   # the first build also
#                                                   # downloads Maven/Modrinth/Fabric deps
#     ssh hub@5.78.214.170 sudo tci-bundle status   # pinned source, live link, pin, bundles
#   New game version = move the pin and redeploy: on devbox
#     sudo nix flake update cobblemon-initiative && <an Updates command above>
#   The switch returns at once and the box rebuilds in the background; the hub
#   and running worlds keep their bundle until restarted:
#     ssh hub@5.78.214.170 sudo systemctl restart tci-server-hub   # when the lobby is quiet
#   (`sudo tci-bundle build --restart-hub` does both by hand; `tci-bundle use
#   <dir>` pins the link to a kept bundle — a rollback — and `tci-bundle unpin`
#   follows new builds again.) Only a switch issued while the FIRST build is
#   still running waits for it, through the hub. scripts/deploy_server stays
#   usable as a manual fallback, but the next source change replaces its bundle.
#   The CLIENT pack is built on devbox, in the mod repo's dev shell, from the
#   same checkout the pin names:
#     build-multiplayer --server-address 5.78.214.170
#   (the public online client: no world, no resource packs, START GAME joins
#   this box). clientGate = "pack" below admits ANY pack version at the door, so
#   a bundle rebuild no longer makes every client reinstall: a 1.0.19, 1.0.20
#   or 1.0.21 pack keeps playing against a newer server. Two limits no knob
#   lifts: the pack itself is still required, and Fabric's registry sync
#   disconnects a client that lacks a registry entry the server has — so packs
#   older than 1.0.19 cannot join at all, and a later build that ADDS registry
#   content (an item, a block, an entity, a sound) forces the reinstall after
#   all. Publish the new pack with every release anyway: an old client is
#   admitted, it is not updated.
#   1.0.22 to 1.0.25 add no registry entry, payload or language key of the
#   mod's own, so that still holds. What an OLDER pack gets from a 1.0.22 server
#   is everything the server decides: gift Pokémon locked until the previous
#   town's badge, the closed Battle Frontier and its COMING SOON card, the
#   professor's call, the Circlet's EV sharing, the candy EV screen and the
#   EV-yield readout; from a 1.0.23 server also Lan's fix (the analyst on the
#   mezzanine of the Company's Hua Zhan City branch office stops hailing a
#   player who beat her or paid her 80 CD bow-out into a page with both
#   buttons locked and no way out; Yan at the same office's door had the same
#   trap after his 150 CD bow-out and is fixed the same way) and the rewrite of
#   Ludwig, the Jigglypuff on the wool house roof. In a world placed before
#   1.0.23 these NPCs keep their old pages until the world is recycled: Lan
#   and Yan stop hailing there too (that part is in the jar), but a player who
#   paid either bow-out and talks to them can still get stuck (mod wiki:
#   Development-Multiplayer-Server, Known limits). All three were played on a
#   dev server with a client on 2026-12-06; not on this box. From a 1.0.24
#   server an older pack also gets Mom's Rare Candy (Cobblemon's own
#   rare_candy with vanilla components; the choice is chat and commands), and
#   from a 1.0.25 one /settings, the Viewing Gallery (its menu is a vanilla
#   chest screen, a visit is vanilla spectator mode) and the run ledger — all
#   decided on the server. Read from the diffs: no pack older than 1.0.25 has
#   been tried against either, as a player or as a visitor. What an older pack
#   does NOT get is client-side: the repaired graphics selector, the 75 %
#   volume default and, on 1.0.22 only, the Inventory Sorting button and key
#   (1.0.24's one client change is the single-player candy row in the mod's
#   settings screen, which a fleet never reads; 1.0.25 has none).
#   Inventory Sorting was in 1.0.22 alone. The 1.0.22 bundle carries it (the
#   sort runs on the server): a client without the jar still joins — the mod
#   registers nothing, only three payloads — and middle- or double-click on an
#   empty slot still sorts for it. Its command `/invsort downloadBlacklist` is
#   open to every player and CRASHES a dedicated server (it runs client code);
#   the mod answers it with a refusal (compat/InventorySorterGuard, from mod
#   commit bc18ee44, an ancestor of every 1.0.22 rev this repo has pinned).
#   Hence the 1.0.22 rule, history now that the pin is past it: never ship that
#   jar to this box with a mod build older than 1.0.22. 1.0.23 (2026-12-06, the
#   owner's call: a poor sort, and its P key is also Cobblemon's summary key in
#   this pack and got in the way of opening the party) takes the sorter, its
#   blacklist config and the guard out of every pack, and so out of the bundle,
#   which is curated from the pack's mod list: a 1.0.23 server has no /invsort
#   and sorts nothing. That moves no floor (the sorter added no registry
#   entry). A 1.0.22 pack still carries the jar; on a 1.0.23 server it should
#   join and play, its button, P key and click sorts doing nothing — its
#   payloads reach a server that never registered them and are dropped
#   (reasoned from Fabric's codec fallback, NOT tested) — and its P key keeps
#   getting in the way until the player installs the 1.0.23 pack (a new
#   instance, as for every pack update). A 1.0.23 pack on a 1.0.22 server (a
#   `tci-bundle use` rollback, say) is a pack without the jar, as above: it
#   joins and the click sorts still run there. Equally untried.
#   ROLLING OUT 1.0.24 + 1.0.25 (this pin: Mom's Rare Candy, then world
#   settings, the Viewing Gallery and the run ledger). The warden goes FIRST,
#   the hub after it: the other way round — a 1.0.24+ lobby against the
#   1.0.23 warden — every co-op signing fails (the old warden answers the
#   fourth term with 400) and every solo start is told the office could not
#   confirm Mom's Rare Candy. A switch never restarts the hub, so the order
#   holds by itself as long as step 3 waits for step 2.
#     1. Merge the mod's pull request #16, then this repo's, whose flake.lock
#        pins that pull request's head (b4f93709). If the pull request gains
#        a commit before it merges, move this lock to the new head by hand
#        (rev, narHash, lastModified; step 2's q5xsfw0b changes with it)
#        before merging this one. With an older pin soloTerms,
#        worldSettings, spectate and runLedger do not exist, and the
#        evaluation fails on an unknown option.
#     2. Switch (an Updates command above). The warden restarts on its new
#        config — `journalctl -u tci-server-warden` says `solo terms: ON — …`,
#        `world settings: ON — …`, `viewing gallery: ON — …` and `run ledger:
#        ON — /var/lib/tci-server-ledger` — while the hub and every running
#        world go on untouched and the new bundle builds in the background:
#          ssh hub@5.78.214.170 'journalctl -fu tci-bundle-build'
#          ssh hub@5.78.214.170 sudo tci-bundle status   # wait until the new
#                                  # bundle-…-q5xsfw0b directory carries
#                                  # the * (q5xsfw0b: this pin's source id)
#     3. Once the new bundle is live, restart the hub WHEN THE LOBBY IS QUIET
#        (it reads its jar and its marker once; a restart drops whatever
#        paperwork is pending there — groups being formed, invitations):
#          ssh hub@5.78.214.170 sudo systemctl restart tci-server-hub
#        `journalctl -u tci-server-hub` then says `[Hub] WORLD SETTINGS on —
#        …` and `[Hub] VIEWING GALLERY on — …`; the greeting shows [Watch a
#        run] and the candy line, and /tci-hub candy and /tci-hub spectate
#        answer.
#     4. The gallery's own switch:
#          ssh hub@5.78.214.170 sudo tci-gallery status
#        The first line must read `The Viewing Gallery: ON`; if it reads OFF,
#        `sudo tci-gallery on`.
#     5. Worlds join the gallery and the ledger AS THEY RESTART. A world that
#        started before the new bundle went live (step 2's *) runs the old
#        jar — no /settings, never listed, no run summary — until it next
#        stops (five minutes empty) and starts on the new bundle. The proof
#        is per world: a fresh TCI_PRESENCE.json in its run dir, LISTED in
#        `tci-gallery status` while one of its players is on the floor (`not
#        listed — presence missing` before its restart), and its run in the
#        ledger. Nothing from before is backfilled; a run already under way
#        shows up as adopted.
#     6. The ledger (header: Run history):
#          ssh hub@5.78.214.170 sudo tci-runs        # the summary
#          ssh hub@5.78.214.170 sudo tci-runs list   # runs, newest first
#     7. Walk it once yourself, with a second account: a solo run begun with
#        the candy on, /settings in it, the second account watching it
#        through /tci-hub spectate while /gallery lists it, and the run in
#        `sudo tci-runs list`. Then build and publish the new client pack
#        (above); older packs keep playing.
#   Turning a part off again is not the reverse: the gallery comes off with
#   `sudo tci-gallery off` FIRST (header: Watching a run), and worldSettings
#   off changes runs in progress without a word to their players (its
#   comment below). A bundle rollback (`tci-bundle use` the 1.0.23 bundle)
#   keeps the new warden and options: a world that starts on the old jar
#   ignores them — never listed, no /settings, and a run that chose KEEP
#   WORLD is back on the Classic death — so it is worldSettings off for every
#   world that cycles (reasoned from the module, not tried).
#   Hetzner side (outside this repo): the Cloud Firewall, if one is attached,
#   must pass TCP 22, 25565 and 25600-25629 (sshd, the hub, and one port per
#   provisionable world, up to 25600 + maxProvisioned - 1). The event's rule
#   stopped at 25609 — WIDEN it, or every player whose world lands on slot 10
#   or higher hangs at the transfer. Nothing else is open: RCON and the warden
#   (127.0.0.1:25580) never leave the box. The Viewing Gallery needs no port of
#   its own: a visitor is transferred to the world's port in that range.
#   Reinstall in place (no media): `sudo cala-reinstall` on the box — it carries
#   the box's own Proton PAT (/var/lib/proton-pass-cli/pat): the installer
#   fetches the GitHub token from it (cala-nix-token) and seeds it back onto the
#   reinstalled box; --token-file / --pat-file are only for a box whose PAT is
#   gone — then pick tci-cloud in the installer's TUI (cala-installer; it runs
#   disko, which asks before wiping, because this host can't set wipeAllDisks).
#   By hand that is `disko --mode destroy,format,mount --flake <ref>#tci-cloud`,
#   then `INSTALL_SKIP_DISKO=1 install-cala-m-os tci-cloud` (wiki: ISO-Installer).
#   The PAT-bearing custom ISO (build-pat-iso) remains the alternative.
#   Rebuilding FROM SCRATCH as the public fleet — the changeover from the event
#   box, and any later clean slate. Make it a REINSTALL, not a switch: a switch
#   would keep the event's registry (team entries, twin pointers), match.json
#   and practice floors under /var/lib/tci-server, none of which the public
#   fleet reads or cleans up.
#     1. Merge BOTH pull requests first — the mod's (The-Company-Inc-Nerds/
#        the-cobblemon-initiative) and this repo's — and check that the
#        flake.lock on this repo's default branch pins a cobblemon-initiative
#        rev that carries the new module. `sudo cala-reinstall` pulls the
#        DEFAULT branch of github:CalamooseLabs/cala-m-os, never a PR branch or
#        devbox's checkout: unmerged, it reinstalls the event fleet, and with a
#        stale pin the options set below (clientGate, coop.terms, selfService,
#        reclaim, …) do not exist and the evaluation fails.
#     2. Copy off what only this box holds. The memory numbers, if they still
#        matter — they are the only measured sizing data there is:
#          scp hub@5.78.214.170:/var/lib/tci-server-metrics/mem.csv .
#        and the run ledger, which nothing regenerates (header: Run history —
#        the tarball, and where it goes back).
#     3. Widen the Cloud Firewall (above), then reinstall in place (above). The
#        first-install route from Rescue works too; it needs the PAT seeded
#        again (--extra-files) and gives the box new SSH host keys.
#     4. Restore nothing but the ledger. The reinstall wipes the worlds, the
#        registry and the name cache, every built bundle and its build caches,
#        the warden token, the metrics CSV and the run ledger, and all of it
#        but the ledger regenerates: the token at activation (tciWardenToken
#        below), the bundle from the pinned source (the hub waits for that
#        first build), the registry and the worlds as players arrive, the op's
#        uuid from Mojang at the hub's first start. Put the ledger back before
#        anyone plays (Run history), or the box starts a new one.
#        cala-reinstall carries the Proton PAT and the SSH host keys across.
#        `cat /run/current-system/nixos-version` — the system label, which the
#        boot-menu entry shows too — then starts with cala-2.0.0
#        (calamoose.version below): the public fleet; cala-1.0.0 means step 1
#        was skipped. (The `nixos-version` COMMAND prints neither: it shows the
#        nixpkgs version, not the label.)
#
# Sizing — honestly. The owner asked to TRY ten worlds at once on this plan
# (8 vCPU, 32 GB) and scale back if needed, so maxActive is 10. Ten BUSY modded
# worlds do not fit in 32 GB under any setting: a world is one JVM with a 4G
# heap ceiling plus roughly 1.5 GB the heap does not count (metaspace, JIT code,
# GC bookkeeping, thread stacks, direct buffers — an ESTIMATE, neither repo
# holds a measurement), so ten full ones want about 55 GB beside the hub's 3G
# ceiling and the OS, on ~31 GB of usable RAM. What the attempt leans on — each
# lowers the risk of running out of memory, none of them removes it:
#   - Heaps are UNPINNED here (calamoose.tciServer.pinHeap = false, see
#     modules/tci-server): no -Xms, no AlwaysPreTouch, so a world commits what
#     it has needed rather than its ceiling, and G1PeriodicGCInterval lets an
#     idle one hand heap back. Pinned — that module's default, what tci-private
#     runs — ten 4G worlds would commit 40 GB at start. INSTANCES only: the hub
#     unit takes no jvmOpts and grows into its 3G -Xmx on demand.
#   - The warden's MEMORY GATE (warden.minFreeMemoryMB = 5120). It starts a
#     further world only while MemAvailable, less 5 GB held for every world
#     that is still booting or came up in the last five minutes, still shows
#     5 GB — about one more world. The hold is there because a JVM that has
#     only just come up has not yet taken the memory it is going to use. A
#     world holds its 5 GB from its start until five minutes after the
#     warden first finds it up. Every start the warden accepts takes one (a
#     dead run restarted in place included), and so does a world the warden
#     merely FINDS booting: one systemd restarted by itself after a kill,
#     one that was booting while the warden restarted, one started by hand.
#     Not a world that has been up and only fails to answer on its port
#     for a moment — an empty one saving on its way down, a missed check:
#     that one takes nothing. A slow stop does not lose the hold (the old
#     JVM of a restarted world can take up to two minutes to save and
#     stop, and all that time the warden reports the world as starting, so
#     the lobby goes on preparing it); a boot that fails gives it back at
#     once. A closed gate acts exactly like a reached maxActive: the
#     hub puts the player in the line ("The building is at its power limit
#     …") until there is room again. So a burst cannot fill ten slots on one
#     reading: a box showing 27 GB available admits five worlds, and a sixth
#     only once holds have run out and the reading — which by then shows
#     what those five really took — still has 5 GB to spare. Under real load
#     expect the queue to form at four to six busy worlds, not at ten.
#     What the gate does NOT do: it rules on new starts and never touches a
#     running world. A world goes on growing after its five minutes and is
#     from then on seen through MemAvailable alone; the 5 GB held is a little
#     under the ~5.5 GB a full world is estimated at above; a world systemd
#     restarts by itself passes no gate — it comes back whatever the reading
#     says and only holds its 5 GB against the starts after it; and a warden
#     restart costs a world that was already up the rest of its five
#     minutes.
#     And one thing it does that nobody asked for: the lobby asks the warden
#     for a free slot before EVERY start, and a closed gate shows none. A
#     player or group whose run has just died and who press play at once —
#     their old world still up for its last seconds, so no new JVM would
#     start — therefore wait in the line like everyone else until the gate
#     reopens. The same wait can meet a play pressed for a world that was
#     STOPPED while it held its 5 GB (an abandon answered "try again in a
#     moment" and not repeated, a stop by hand of a world already seen
#     running) and is still shutting down: its own hold counts until it is
#     down — two minutes at most — so with less than 10 GB available the
#     gate is closed to it. A stop by hand of a world the warden started
#     and has NOT yet seen running (nothing made the warden look while it
#     was up) goes the other way: the warden reports it as starting until
#     it is down, so it keeps one of the ten slots and its 5 GB that long,
#     and a play pressed for it is told the office is being prepared, then
#     that it went dark.
#   - zram at 50 % of RAM (zstd; the module default is 25) and the 8G disk swap
#     behind it take up worlds that keep GROWING after the gate has closed.
#     That shows as GC stalls and lag in those worlds first. Past all of it
#     the kernel OOM killer takes a process — still the last resort, and one
#     the gate cannot rule out. It takes the largest, normally a world; the
#     lobby is shielded (OOMScoreAdjust = -500 on tci-server-hub, below) and
#     ranks below every world, so a kill does not also empty the lobby and the
#     line standing in it. systemd restarts a world that was taken
#     (Restart=on-failure); its players are disconnected and come back
#     through the lobby. No unit here carries a memory LIMIT.
#   - Turnover hands slots and RAM on: an empty world stops after 5 minutes
#     (emptyShutdownMinutes), a dead run's after about 10 s, and a player who
#     does nothing for 30 minutes is disconnected (player-idle-timeout — in
#     the worlds only, never in the lobby), so a client left open overnight
#     does not hold one of the ten slots and its memory. A gallery visitor
#     never keeps a world up, and loads no chunks of its own; the warden
#     issues no pass while the gate is closed (header: Watching a run).
# CPU is the second ceiling: 8 vCPUs for up to 11 JVMs, every cold boot copies
# a 3.5 GB world and starts a modded JVM (hub.preparingCapSeconds = 900 is the
# patience for that), and a bundle rebuild may be running beside them at Nice
# 10. Decide from data, not from this paragraph: metrics.memory writes per-unit
# cgroup/RSS rows every 10 s to /var/lib/tci-server-metrics/mem.csv (never
# rotated: truncate it once the question is settled), and the warden's journal
# (`journalctl -u tci-server-warden`) says when memory held the line: one
# `memory gate: CLOSED — …` line per spell and one `memory gate: OPEN again —
# first found open N s ago at …; last found closed N s ago` after it. The
# warden only looks when the lobby asks, and the lobby stops asking once its
# line is empty, so the second line can be written hours late: date the
# reopening by the two ages in it, never by its timestamp (a CLOSED with
# nothing after it may only mean that nobody has asked since). Spells less
# than a minute apart read as one. Scaling BACK is one number — lower
# maxActive (5 or 6 is what fits in RAM at 4G a world), or raise
# warden.minFreeMemoryMB so the gate closes earlier and holds more for each
# booting world (one busy world's MEASURED footprint is the number to aim
# for) — and a switch: the warden restarts with the new caps and no running
# world is touched. Scaling UP is a resize to the CCX43 (16 vCPU, 64 GB; the
# IPv4 stays), where ten 4G worlds fit in RAM and no setting in this file has
# to change. Disk: ~3.5 GB per provisioned world plus growth (30 slots ≈ 105 GB
# of the 240), a ~3 GB working copy + caches under /var/lib/tci-bundle and
# ~4 GB per kept bundle under /srv/tci (the live one + 2 older), beside the 8G
# swap partition and the nix store (every lock bump brings another ~2 GB of
# mod source until old generations are collected), and the run ledger (about
# 200 MB a year at 100 runs a day, never pruned — header: Run history). Thirty
# worlds is what this disk safely holds: maxProvisioned goes up only together
# with the disk.
#
# Nobody retires worlds by hand. Players end their own (selfService): /tci-hub
# abandon deletes a solo world and frees its slot, /tci-hub coop leave takes a
# member out while the world stays with the rest, /tci-hub coop disband (the
# founder) deletes the shared world for every signatory — each behind a
# [Confirm]. Nobody clears idlers by hand either: a player who does nothing in
# a world for 30 minutes is disconnected (the idle kick, instanceDefaults
# below). The run is kept — the emptied world stops five minutes later, and
# the player comes back through the lobby (/tci-hub play). For a co-op group
# that disconnect is like any other: the session is suspended, and unless the
# member is back within the 120 s grace the whole group is returned to the
# lobby with the run kept (a group without soul link that has a colleague
# down at that moment loses the run instead).
#   And the warden reclaims (reclaim) — only to make room, and never a run
# that is still in use. The owner's rule: A WORLD IS PROTECTED FOR 30 DAYS
# AFTER ITS LAST USE (reclaim.minIdleHours = 720), and there is no age limit
# (reclaim.idleDays stays at the module's 0: nothing is retired merely for
# being old). Every five minutes — the first pass an hour after the warden
# starts — and only while fewer than 2 of the 30 slots are free (keepFree),
# the warden releases STOPPED worlds until 2 are free again, in this order:
# first a world whose run has ended or that never started, once it has been
# quiet for an hour; then the least recently used world, provided nobody has
# used it for 30 days. Nothing else is ever taken: a world with a live run
# that was used in the last 30 days stays, whatever the demand — a run kept by
# a KEEP WORLD death (/settings) has not ended and is one. "Last used" is
# the latest of the world's last start, the last time the lobby asked the
# warden about it (its owner or a member at the desk; for a player waiting in
# the line the lobby asks again every two minutes) and the last time the
# warden found it up. It notes that whenever anything makes it look at the
# fleet — the lobby's polls while somebody is in the line, any lookup, any
# start — and makes no round of its own for it while 2 slots are free: a
# world that stayed up for more than 30 days while nobody asked the warden
# anything would be dated by its last start alone. The last two live only in
# the warden's memory — after a restart the last start is all it knows —
# which is why a restarted warden waits an hour before its first pass.
# Releasing a founder's world dissolves the group. One journal line per
# release: `journalctl -u tci-server-warden`.
#   The consequence, unsoftened: the box holds 30 worlds, so about thirty
# owners — a solo player, or a whole group of up to four — can have a live run
# at any one time. Once those are taken the next newcomer is told the building
# is full ("Every office in the building is taken … Please come back another
# day") — even with nothing running — until a slot comes free: when a player
# ends a world (/tci-hub abandon, a disband), an hour after a run has died if
# nobody has started the next one in it, or when a world has sat untouched for
# 30 days. The two levers are reclaim.minIdleHours (a shorter protection) and
# more disk with a higher maxProvisioned (a Hetzner Volume or a bigger plan).
# KEEP WORLD (/settings, mod 1.0.25) brings "full" sooner: a run whose players
# chose it does not end at a death, so fewer worlds come free that way — the
# lever is the same.
#
# Watching a run — the Viewing Gallery (spectate below, mod 1.0.25). Anyone in
# the lobby opens /tci-hub spectate (or the greeting's [Watch a run]): a menu
# of the runs being played right now, with their players, terms, custom
# rules, badges and seats. A click asks the warden for a visitor's PASS — 60
# seconds, for that player and that world, written into the world's run dir;
# refused while the kill switch is thrown or the memory gate is closed, to
# the run's own players, for a world that is not listed and for a full one —
# and the lobby transfers the player to the world's port. THE DOOR is the
# world's own: before the player exists in the world, the armed jar admits
# the run's players (by uuid), the op and pass holders — nobody else, a
# direct connection to the port included ("Visit through the lobby's Viewing
# Gallery."). Nix opens no door: the whitelist files render as before and
# only the armed jar lifts their check, so a world on an older jar keeps the
# vanilla door shut. A visitor spectates and does nothing else: no block,
# chest, NPC or Pokémon answers, no battle, trade, ride or advancement, no
# damage taken, no run ended; the commands are /lobby, /settings and
# /my-office (both read-only), /help and the quest tracker's keys; the camera
# stays on a run player (sneak to fly free; 128 blocks away the tether pulls
# them back); they load no chunks of their own and never keep a world up.
# quietVisitors (the module's default, stated below): visitors watch in
# silence — they cannot chat, the run's chat does not reach them (system
# lines do) and /msg /tell /w /me are not theirs. At most 4 visitors a world
# (maxVisitors; the op is not counted) and 60 minutes a visit
# (maxVisitMinutes — visitors are exempt from the idle kick, this bounds a
# visit instead). They are sent home when the run's players have been off the
# floor for 20 s, when the run ends, when its players close their gallery or
# show them out (/gallery; the `visitors` preference, open by default), and
# at the kill switch. A world is LISTED only while its own jar says it is
# playing, open and has a run player on the floor (TCI_PRESENCE.json): a
# world still running from before the switch is simply not listed.
#   `sudo tci-gallery status` shows the switch, the memory gate, the seats and
# every running world, LISTED or not and why. `sudo tci-gallery off` is the
# KILL SWITCH: every pass refused, nothing listed, the visitors inside every
# world sent home at once; it survives warden restarts, and `sudo
# tci-gallery on` reopens. To take the gallery away for good, `tci-gallery
# off` FIRST, then spectate.enable = false, switch and restart the hub;
# worlds disarm as they cycle, all but two server.properties keys a kept
# world holds until a new bundle re-seeds it (max-players and
# hide-online-players; the module's spectate.enable description has the
# overrides that take them back sooner). Journal: the warden's `gallery: pass
# for …` / `gallery: no pass for …`, the lobby's `[Hub] Gallery: …`, a
# world's `[Gallery] …` lines.
#
# Run history — the run ledger (runLedger below, mod 1.0.25, ON by default).
# Every solo and co-op run on the box is one JSON record: its players' names
# and uuids, play time, badges, dex, deaths, Pokémon lost, party and how it
# ended. Each world writes its run summary (TCI_RUN.json) and the warden
# harvests it every minute and whenever a run begins or ends, into
# /var/lib/tci-server-ledger (runLedger.dir, the default: root's, 0700, files
# 0600). That is outside the worlds' state, so no reset, abandon, disband,
# reclaim or retire touches it. Read it over SSH:
#     ssh hub@5.78.214.170 sudo tci-runs                   # the summary
#     ssh hub@5.78.214.170 sudo tci-runs list --wide       # runs, newest first
#     ssh hub@5.78.214.170 sudo tci-runs show <Name>-<n>   # one run in full
#     ssh hub@5.78.214.170 sudo tci-runs player <name>     # one account's runs
# (also `players`, `online`, `--since 7d`, `--json`). Nothing is pruned (about
# 200 MB a year at 100 runs a day), and it is personal data of the public's
# players, kept until root deletes it: delete only ENDED runs' records, then
# restart tci-server-warden, which rebuilds the index — the module's
# runLedger.enable description has the recipe.
#   cala-reinstall WIPES /var/lib, the ledger with it. Before any reinstall
# (the from-scratch steps above included), copy it off from devbox:
#     ssh hub@5.78.214.170 'sudo tar -C /var/lib -czf - tci-server-ledger' \
#       >ledger-$(date +%F).tgz
#     ssh hub@5.78.214.170 sudo tci-runs export >runs-$(date +%F).json
# The tarball is what goes back; the export is a jq-friendly copy that nothing
# reads back. Right after the reinstall, before anyone plays:
#     scp ledger-<date>.tgz hub@5.78.214.170:
#     ssh hub@5.78.214.170 'sudo systemctl stop tci-server-warden &&
#       sudo tar -C /var/lib -xzpf ledger-<date>.tgz &&
#       sudo systemctl start tci-server-warden'
# The warden rebuilds the index and its state from the records, every world's
# run numbers carry on, and runs still active at the reinstall are closed as
# retired (their worlds went with it).
#
# The op. TheCalamoose is level 4 on the hub AND in every world, rewritten into
# ops.json at each unit start: an in-game /op never sticks and nobody else is
# ever op. The name is Mojang-resolved at those starts and an unresolvable one
# REFUSES the start — after a wipe the name cache is empty, so the hub's first
# start needs api.mojang.com and the exact spelling. An op passes every
# whitelist and the player cap. In the lobby, /tci-hub info prints the warden's
# view (worlds running, starting and stopped, provisioned n/30, and
# memoryShort=true while the memory gate is closed), the queue and the
# gallery's line. The mod's /cobblemon-initiative commands are op-only in the
# lobby — they act on a run, and the lobby is open to strangers; the one
# exception is `track`, the quest tracker's keys, which only moves the
# caller's own cursor. In a world the op may change /settings like a run
# player (the announcement names him "(operator)").
# Any world can be joined straight on its port (the registry on the box maps
# players to ports: `sudo cat /var/lib/tci-server/registry.json`). A world
# that started on the 1.0.25 jar with the gallery on admits the op at its own
# door without a pass, as a PRIVILEGED VISITOR: in spectator, announced to the
# run's players like anyone ("… is watching from the gallery"), never muted or
# counted in a seat, kept through a closed gallery, the kill switch and the
# visit length, unable to be hurt, to end the run or to keep the world up —
# he leaves with the floor (the run's end, a closing, 20 s with none of its
# players connected) — and his /gallery adds the operator view (the door's
# counters, every visitor's camera). He acts as an op only by leaving
# spectator on purpose (/gamemode): don't, inside somebody's run. A world
# still running from before (or on an older jar) has the old door: on a
# co-op floor a visitor who is not on the roster is forced into spectator,
# but on a SOLO floor an op arrives as an ordinary survival player. Only the
# OWNER's death ends a solo run: an op who dies on a visit does not take the
# owner's world with him — and is not walked back to the lobby either (leave,
# or /gamemode out of it). Switch to /gamemode spectator at once all the same
# — a survival visitor is a second player inside somebody's solo run — and do
# not linger: there a visitor keeps the world from spinning down (the
# 30-minute idle kick applies to the op like anyone else). Root on the box
# adds the module's own tools: tci-server-reset <player|hub> (wipe + reseed),
# tci-server-retire <player> (delete a world and free its slot — what a
# player's own abandon / disband does), tci-bundle, tci-gallery (Watching a
# run) and tci-runs (Run history).
#
# Log in as `hub` with the YubiKey sk keys (users/server): the key is verified
# on the CLIENT, so the box itself needs no YubiKey. hub's login password is the
# shared admin_password from Proton Pass, as on every other host; SSH stays
# key-only (modules/openssh).
{
  lib,
  config,
  inputs,
  initialInstallMode,
  ...
}: let
  import_users = ["server"];
  machine_type = "Workstation";
  machine_uuid = "HETZNER-CLOUD";
in {
  # 2.0.0 = the PUBLIC fleet (1.0.0 was the cagelocke event fleet). The
  # installer prints it and the system label carries it (`cat
  # /run/current-system/nixos-version`, the boot-menu entry), so after the
  # changeover it is the proof the box installed THIS config (header: from
  # scratch).
  calamoose.version = "2.0.0";

  # No YubiKey on a Cloud VM, so secrets come from Proton Pass (online) instead
  # of agenix. Consumed here, both fetched by the boot-time unit and at every
  # switch, with the session the installer-seeded PAT mints (patFile below):
  #   users/_core/secrets/default.nix -> admin_password (hub's hashedPasswordFile)
  #   modules/nix-github-token (below) -> nix-github-token (the access-tokens line
  #                                      for the private cobblemon-initiative input)
  # The warden token is not a backend item: the box generates it
  # (tciWardenToken below).
  calamoose.enableSecrets = "online";

  imports =
    [
      (import ../_core/default.nix {
        users_list = import_users;
        machine_type = machine_type;
        machine_uuid = machine_uuid;
        # tci-server        = the dedicated fleet (headless hardening + Aikar JVM).
        # nix-github-token  = the PAT that lets Nix fetch the PRIVATE
        #                     cobblemon-initiative flake input at eval time.
        # (cala-reinstall rides along on every physical host — _core/non-vm.nix.)
        extra_user_modules = {server = ["tci-server" "nix-github-token"];};
      })
    ]
    # tci-server, nix-github-token, proton-secrets (modules/secrets) and the
    # HETZNER-CLOUD machine's hetzner-cloud module exist only in the full config,
    # not the minimal INITIAL_INSTALL_MODE
    # pass, so their settings ride this conditional import: an unguarded
    # definition fails that pass with "option does not exist".
    ++ lib.optional (!initialInstallMode) {
      # GitHub token for the private cobblemon-initiative input. Online host: the
      # secrets facade fetches Proton item nix-github-token (vault Cala-M-OS,
      # field secret — the module defaults) to /run/proton-secrets/nix-github-token
      # and !includes it into nix.conf, so root's nix ON THE BOX fetches the input
      # (on-box nixos-rebuild, cala-reinstall). Deploying from devbox keeps
      # working: its evaluator uses its own copy of the same token. agenixFile is
      # ignored on online hosts, so it is not set.
      programs.nix-github-token.enable = true;

      # The installer-seeded PAT (the `ai` / `broadcast` pattern): the file the
      # fetch logs in from whenever the box has no usable Proton session.
      # nixos-anywhere --extra-files (header step 3), build-pat-iso and
      # cala-reinstall all land it at this path. A session made from it persists
      # (persistent root) and is reused; the PAT is needed again whenever the
      # session has to be made anew — Proton dropped it, or a power cut left its
      # files unusable — and having it is what lets the fetch replace such a
      # session by itself. (The session is not bound to the machine-id.) A PAT
      # expires, one year at most: once Proton rejects it the fetch unit stays
      # failed (exit 78) until this file holds a valid one; `sudo proton-secrets
      # doctor` says which it is. No PAT and no session: `sudo proton-secrets
      # login` on the box. Rides this lib.optional block because the
      # proton-secrets module is absent in the minimal INITIAL_INSTALL_MODE pass
      # (a plain mkIf would still fail "option does not exist" there).
      services.proton-secrets.patFile = "/var/lib/proton-pass-cli/pat";

      # ---- Hetzner Cloud networking (machines/modules/hetzner-cloud) ----------
      # Hetzner's network is routed (Layer 3): IPv4 is a /32 behind the off-subnet
      # gateway 172.31.1.1, and IPv6 is configured statically (no router
      # advertisements to rely on). Both null =
      # IPv4 over Hetzner's DHCP (systemd-networkd handles the odd gateway) and no
      # IPv6 — what a first install runs on, before the addresses are known.
      # Afterwards (header step 4): ipv4Address = "5.78.214.170" takes DHCP out
      # entirely (Hetzner notes its Layer-3 model can trip some DHCP clients) and
      # ipv6Address = "<the /64 from the Cloud Console>::1/64" (then publish AAAA).
      calamoose.hetznerCloud = {
        ipv4Address = null; # → "5.78.214.170" once the box is up
        ipv6Address = null; # e.g. "2a01:4f8:c012:3456::1/64"
      };

      # ---- Memory policy for "try ten" (header: Sizing) -----------------------
      # Ten 4G worlds cannot be heap-PINNED on 32 GB: the modules/tci-server
      # default (-Xms = -Xmx + AlwaysPreTouch) would commit 40 GB at start.
      # Unpinned, a world commits what it has needed and an idle one hands heap
      # back; the warden's memory gate (warden.minFreeMemoryMB below) then
      # rules on how many are started. The option lives in modules/tci-server,
      # so it rides this block like every other fleet setting.
      calamoose.tciServer.pinHeap = false;
      # The other half: zram from the module's 25 % to half of RAM. With
      # overcommitted heaps it is the DESIGNED overflow for worlds that keep
      # growing after the gate has closed — compressed RAM first, the 8G disk
      # swap (HETZNER-CLOUD/disko.nix) behind it: lag first, the kernel's OOM
      # killer only past both.
      zramSwap.memoryPercent = 50;
      # And if the OOM killer does come, it takes a world before the lobby:
      # -500 puts the hub below every ordinary process in the killer's
      # ranking without making it unkillable (-1000 would). A killed world
      # costs its own players a reconnect; a killed lobby would cost everyone
      # in it their place in the line. The unit is the mod module's — this
      # adds the one directive, read when the hub next starts.
      systemd.services.tci-server-hub.serviceConfig.OOMScoreAdjust = -500;

      # ---- Warden token + deploy dir + StreamSync off (box-level glue) --------
      # The warden token stays off the secrets backend: it is a plain file the
      # module reads at RUNTIME as root (warden.py at start, the hub's preStart
      # via LoadCredential) — so generate it on the box at activation, root-only,
      # once. On this fleet only the warden and the hub hold it: plain instances
      # carry no token at all (cagelocke and the fleet-wide soul link are off, so
      # no world talks to the warden). Rotating it therefore needs no world to be
      # down: delete the file, switch again (this script writes a new one), then
      # `systemctl restart tci-server-warden tci-server-hub` — the warden reads
      # the file once at start and the hub bakes it into its marker at preStart;
      # a token file is no unit change, so the switch alone bounces neither, and
      # a hub left running keeps the old token and 401s on every warden call.
      system.activationScripts.tciWardenToken = ''
        (
          umask 077
          mkdir -p /var/lib/tci-secrets
          f=/var/lib/tci-secrets/warden-token
          if [ ! -s "$f" ]; then
            head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' >"$f"
          fi
        )
      '';

      # tci-bundle-build (root) creates /srv/tci itself; this rule only keeps
      # the manual fallback usable — scripts/deploy_server rsyncs there as the
      # ssh user (hub) — without a chown first.
      systemd.tmpfiles.rules = ["d /srv/tci 0755 hub users -"];

      # No StreamSync endpoint is reachable from this box: the overlay ingest
      # (modules/cobblemon-overlay on broadcast) is studio-LAN-only and
      # unauthenticated, while the bundle ships that LAN endpoint ENABLED (a
      # hardcoded studio-LAN <broadcast>:8082). Process env tops StreamSyncConfig's
      # precedence, so this keeps every public world from pushing its players'
      # run data at an unroutable address every few seconds. The mkIf drops it
      # once streamSync.endpointUrl is set — the module then defines "true" on
      # the same unit and the two would conflict.
      systemd.services."tci-server@".environment.STREAMSYNC_ENABLED =
        lib.mkIf (config.services.tci-server.streamSync.endpointUrl == null) "false";

      # ---- The Cobblemon Initiative PUBLIC fleet -------------------------------
      services.tci-server = {
        enable = true;
        eula = true; # accepting Mojang's EULA (required to run the server)
        # The symlink the box's own bundle build flips (bundleBuild below; also
        # what a manual scripts/deploy_server would flip). The game version IS
        # the flake input's pin: a lock bump + switch builds and links the new
        # bundle, and each unit picks it up at its next start. `sudo tci-bundle
        # use <dir>` pins a specific build instead (a rollback: later builds
        # install beside it without flipping; `tci-bundle unpin` resumes).
        bundle = "/srv/tci/bundle";
        # Build the bundle on the box from the pinned mod source (header): the
        # repo's gradle + build_mrpack pipeline into /srv/tci/bundle-<version>-
        # <source id>/, the hub gated on the first build. A lock bump + switch
        # rebuilds in the background; `sudo tci-bundle status|build|use|unpin|prune`.
        bundleBuild = {
          enable = true;
          source = inputs.cobblemon-initiative;
        };

        # Where CLIENTS reach the box: every transfer (lobby → world, world →
        # lobby) targets this address, so it MUST resolve from the players'
        # machines. The IPv4 literal until play.thecompany.inc has an A record —
        # then switch it here AND in the client pack's --server-address.
        publicHost = "5.78.214.170";

        hub.enable = true; # always-on front door (warden.enable follows hub.enable)
        # The lobby greets every joiner with clickable [Play solo] / [Co-op
        # venture] / [Watch a run] (spectate below) / [Status], and with the
        # solo candy's [ON] / [OFF] line (soloTerms below; it needs this key):
        # on an open box nobody is there to explain /tci-hub.
        hub.greeting = true;
        # hub.portal and hub.lobbyBounds stay unset: both are coordinates in the
        # bundle's reception world and have to be measured in game. Until then
        # entry is by command (the greeting's buttons) and the lobby is
        # UNCONTAINED — the hub says so at every start; the module's lobby
        # hardening (adventure mode, peaceful, 64 seats) applies regardless.

        # OPEN DOORS. Empty hub.whitelist = the hub runs with its whitelist off:
        # anyone carrying the pack walks in. Empty players = anyone in the lobby
        # may be provisioned a world. The WORLDS stay closed to PLAYERS all the
        # same — a stranger cannot play in someone else's run — and since the
        # gallery (spectate below) they open only to watchers with a pass.
        # Each instance still whitelists only its owner, or its co-op group, by
        # the uuid the hub authenticated, and on a world that started on the
        # 1.0.25 jar the DOOR is the jar's: at the configuration phase it admits
        # the run's players by uuid, the op, and the holder of a 60-second
        # visitor's pass the warden writes when /tci-hub spectate asks for one
        # — nobody else, a direct connection to an open world port included
        # ("Visit through the lobby's Viewing Gallery."). A pass holder only
        # watches: spectator, can't touch, battle, trade or be hurt, and with
        # quietVisitors (below) can't chat either. A world on an older jar
        # keeps the plain whitelist door shut and is never listed. `sudo
        # tci-gallery off` shuts every gallery door at once (header: Watching
        # a run).
        # ops is the one name with authority anywhere (level 4 on the hub and in
        # every world, header: The op); it is Mojang-resolved when a unit starts
        # and an unresolvable name REFUSES that start, so spell it exactly.
        players = [];
        hub.whitelist = [];
        ops = ["TheCalamoose"];

        # The door check: the pack is still required, its VERSION is not — the
        # default "exact" would turn every installed client away at each bundle
        # rebuild. Fabric's registry sync remains a second lock no knob lifts
        # (header: the CLIENT pack).
        clientGate = "pack";

        # Co-op: groups of up to four, formed in the lobby, on terms the group
        # chooses before it signs — soul link, PvP, trading & battling, and
        # from mod 1.0.24 Mom's Rare Candy (a contract filed before reads it as
        # off and cannot add it).
        # coop.terms.reviveSeconds (120) and .starterBalls (30) stay at the
        # module defaults: the revive window of a group WITHOUT soul link, and
        # the fourth member's Poké Balls where the three starters run out.
        coop.enable = true;
        coop.maxGroupSize = 4;
        coop.terms.enable = true;
        # NOT the group's soul link above. This switch is the FLEET-wide link
        # bus: it ties every run on the box into one shared fate and opens every
        # world's whitelist to the whole registry — never on a public fleet
        # (and worldSettings below is refused with it, asserted).
        soulLink.enable = false;

        # Mom's Rare Candy for a SOLO run (mod 1.0.24): /tci-hub candy on|off in
        # the lobby, and the [ON] / [OFF] line on the greeting and at the desk.
        # Mom then hands the player, with the Running Shoes, a Rare Candy that
        # is never used up — one level a bite, never past the level cap, EVs
        # banked as with any Rare Candy — and works only for its owner. Fixed
        # per RUN: the hub sends the choice on its /start, and the warden
        # records it only when that start BEGINS a run; a resumed run keeps
        # what it began with, and the lobby says so. A group's candy is its
        # fourth coop term instead. Off by default. Switch first, then restart
        # the hub (header: ROLLING OUT) — until then the lobby has no
        # /tci-hub candy.
        soloTerms.enable = true;
        # IN-WORLD SETTINGS (mod 1.0.25): /settings on every solo and co-op
        # world — the difficulty (Peaceful behind a confirm, Easy, Normal or
        # the standard Hard; the world stays hardcore), the death (the
        # standard Classic, or KEEP WORLD: the fallen go to the lobby alive,
        # the floor closes and the world is KEPT, and they re-queue to
        # continue), seven Nuzlocke rules, five progression knobs (level cap,
        # starting cap, wild levels, Mom's candy, Exp. Share) and the four
        # office preferences (/my-office becomes their page). The solo owner,
        # any roster member or the op changes them, anyone else reads; no
        # vote — every change is announced to the world and journalled,
        # applies at once and lasts for the run; the next run starts on the
        # standard rules. The lobby labels a run on custom rules ("This run:
        # custom rules — …") from the world's TCI_RULES.json, which the warden
        # echoes. Worlds pick it up at their next start. Turning it OFF again
        # is NOT an undo: each run keeps its files but from its world's next
        # start they are ignored, with no word to its players — a KEEP WORLD
        # run is back on the Classic death (a death wipes it), on Hard and on
        # the fleet's rules — so only on an empty fleet or after telling them.
        worldSettings.enable = true;

        # No operator in the loop. selfService: players end their own worlds
        # (/tci-hub abandon | coop leave | coop disband). reclaim: the warden
        # makes room, and only when room is needed. While fewer than 2 of the
        # 30 slots are free (keepFree) it releases stopped worlds: first one
        # whose run has ended or that never started (after an hour of quiet),
        # then the least recently used one that nobody has used for 30 DAYS
        # (minIdleHours = 720 — the owner's rule: a world is protected for 30
        # days after its last use). No idleDays: the module's 0 means no age
        # limit, so nothing is ever retired merely for being old. The price:
        # with 30 live runs on file the next newcomer is told the building is
        # full, even with nothing running (header: Nobody retires worlds by
        # hand — the consequence and the two levers).
        selfService.enable = true;
        reclaim = {
          keepFree = 2;
          minIdleHours = 720;
        };

        # Fleet shape. maxActive = WORLDS running at once (a co-op group of four
        # is ONE): the owner's "try ten" — an allowance the memory gate below
        # rules on, not a promise (header: Sizing). maxProvisioned = worlds on
        # DISK (~3.5 GB each plus growth), the width of the port range the
        # firewall opens (25600-25629), and so the number of owners who can
        # hold a live run at one time (reclaim above).
        maxActive = 10;
        maxProvisioned = 30;
        instanceDefaults = {
          # A ceiling a world grows towards, not a reservation: heaps are
          # unpinned on this box (calamoose.tciServer.pinHeap above).
          memory = "4G";
          # An empty world hands its slot and its RAM back after five minutes —
          # THE spin-down that lets ten slots serve more than ten parties.
          emptyShutdownMinutes = 5;
          # No daily 04:00 return to the lobby: the box keeps America/Denver
          # time and an open server has players in every timezone (that is
          # midday in Europe). Empty worlds stop on their own anyway.
          dailyReturnAt = null;
          # The idle kick: a player who gives no input for 30 minutes is
          # disconnected (vanilla player-idle-timeout, in minutes), so a
          # client left open does not hold one of the ten slots — the world
          # empties, stops five minutes later (above) and the run is kept.
          # WORLDS only, never hub.serverProperties: the line stands idle in
          # the lobby by design, and a kick there would cost a place in it.
          # In a co-op group the idle member's disconnect suspends the session
          # like any other, and after the 120 s grace (coop.graceSeconds)
          # everyone is back in the lobby (header: Nobody retires worlds by
          # hand). Input, to vanilla, is a swing or a click in the world, a
          # used item, an inventory click, a hotbar change, sneaking or
          # sprinting, chat or a command — NOT walking or looking around, and
          # not a turn taken in a Cobblemon battle (those travel in Cobblemon's
          # own packets). 30 is well beyond a single battle or cutscene; raise
          # it if one is ever cut short. Written to server.properties as each
          # world next starts.
          serverProperties."player-idle-timeout" = 30;
          # The OWNER's death ends a solo run by itself: the world is condemned
          # at once and 8 s later — death screen clicked or not — the farewell
          # and the transfer back to the lobby begin; the next /tci-hub play is
          # a fresh world. Only the owner's: a visitor who dies there (the op,
          # on a world from before the gallery) ends nothing. That is the
          # Classic death; a run whose players chose KEEP WORLD (/settings,
          # above) is kept instead. (A group's run ends through its co-op
          # session.)
          deathReturnSeconds = 8;
          # No max-players override, and leave it so: the bundle ships 4 — the
          # co-op cap — and with the gallery on the module renders
          # max-players = 4 + 2 × spectate.maxVisitors (12) and
          # hide-online-players = true (the server-list ping names nobody)
          # into every world BEFORE these serverProperties, which would win
          # over them: vanilla counts every connection at login, so the
          # headroom is for the visitors, while the armed jar enforces the
          # real caps (the run's own four, maxVisitors visitors). The op
          # bypasses the limit.
        };
        hub.memory = "3G";
        # A cold world boot (3.5 GB copy + modded JVM + the install run)
        # outlasts the 120 s default, more so with several booting at once on 8
        # vCPUs, and a timeout drops the waiting player or party.
        hub.preparingCapSeconds = 900;

        # The MEMORY GATE beside maxActive: the warden starts a further world
        # only while MemAvailable, less 5 GB held for every world that is
        # still booting or came up in the last five minutes, still shows
        # 5 GB — about one more world — and the hub queues the player
        # otherwise. It makes "try ten" queue before memory runs out: that
        # lowers the risk of an OOM kill, it cannot rule one out (header:
        # Sizing). The one number is both the threshold and what is held for
        # each such world.
        warden.minFreeMemoryMB = 5120;
        # Warden auth, as defence in depth. The warden listens on 127.0.0.1
        # only, but every world's JVM sits on that loopback too, takes its
        # input from the open internet and holds no token: with this set, a
        # compromised one cannot drive /start or /release for somebody else's
        # world. Only the hub presents it. Generated at activation (above).
        warden.tokenFile = "/var/lib/tci-secrets/warden-token";

        openFirewall = true; # hub 25565 + worlds 25600-25629 (maxProvisioned)
        # No backups. A public run is hardcore and disposable — its own death
        # wipes it, unless its players chose KEEP WORLD — while the tarballs
        # would sit on this same disk (up to 30 worlds × 7 nightly copies of
        # ~3.5 GB) and protect nothing against losing the box; the 03:30
        # sweep also save-offs LIVE worlds. If that ever changes, turn it on
        # with a small backup.keep. (The run ledger is no backup: it keeps
        # what happened in each run, not the world.)
        backup.enable = false;
        # Per-unit cgroup/RSS CSV every 10 s — the numbers that decide whether
        # ten stays ten: /var/lib/tci-server-metrics/mem.csv
        metrics.memory.enable = true;

        # THE VIEWING GALLERY (mod 1.0.25; header: Watching a run). Off by
        # default on every fleet. Anyone in the lobby watches a run being
        # played — /tci-hub spectate, or the greeting's [Watch a run] — through
        # a 60-second pass the warden writes for the world's own door (OPEN
        # DOORS above): a visitor spectates, cannot touch, battle, trade, be
        # hurt or end the run, and never keeps a world up. maxVisitors (4 a
        # world, the op not counted) and maxVisitMinutes (60 a visit; visitors
        # are exempt from the idle kick) stay at the module defaults.
        # quietVisitors is the module default too, stated because it is the
        # policy on a box open to strangers: visitors watch in silence — no
        # chat from them, the run's chat never reaches them (system lines
        # do), no /msg /tell /w /me. The run's players can close their own
        # gallery or show a visitor out (/gallery). To stop it fleet-wide:
        # `sudo tci-gallery off` FIRST (passes refused, nothing listed, every
        # visitor sent home at once; `tci-gallery on` reopens) — and only to
        # remove it for good, then false here, switch, restart the hub. After
        # the rollout `sudo tci-gallery status` must read ON (header: ROLLING
        # OUT).
        spectate.enable = true;
        spectate.quietVisitors = true;
        # THE RUN LEDGER (mod 1.0.25; header: Run history). ON BY DEFAULT on a
        # fleet with the hub and the warden and without cagelocke, so this
        # line changes nothing — it says so. Every run as one JSON record in
        # runLedger.dir (left at /var/lib/tci-server-ledger: root's, 0700),
        # read with `sudo tci-runs`; cala-reinstall wipes it, so tar it off
        # first. Worlds start writing at their next start on the 1.0.25 jar;
        # nothing from before is backfilled.
        runLedger.enable = true;
      };
    };

  networking.hostName = "tci-cloud";

  # ---- Remote access ------------------------------------------------------
  # The `server` profile authorizes the YubiKey (sk-ssh-ed25519) keys; sshd
  # verifies those against the public key alone, so they work on a box with no
  # YubiKey of its own. Only add a plain key here if you need to log in from a
  # machine WITHOUT the YubiKey (the account is `hub`):
  # users.users.hub.openssh.authorizedKeys.keys = [
  #   "ssh-ed25519 AAAA... you@host"
  # ];
}
