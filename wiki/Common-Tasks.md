# Common Tasks (Cookbook)

Practical recipes. See the linked pages for the underlying mechanics.

---

## Rebuild & switch

```bash
sudo nixos-rebuild switch --flake .#<hostname>          # apply now
sudo nixos-rebuild switch --flake .#<hostname> --show-trace   # debug eval errors
sudo nixos-rebuild boot   --flake .#<hostname>          # apply on next boot
```

Convenience module `rebuild-config` wraps this: it stages via `lazygit` if the tree is dirty, then runs `nh os switch /etc/nixos`.

> On workstations any `wheel` user can edit `/etc/nixos` in place — `non-vm.nix` chowns it `hub:wheel` and sets `775`/`664` on every activation. See [[Configuration Hierarchy|Configuration-Hierarchy]].

---

## Format & check

```bash
alejandra .            # format all Nix files (== nix fmt)
nix flake check        # evaluate all configs
nix develop            # dev shell: alejandra, nixd, nil, claude-code, flash-iso, build-pat-iso, zed
```

---

## Build & flash the installer ISO

```bash
nix build .#nixosConfigurations.iso.config.system.build.isoImage   # == nix build .#default
nix develop -c flash-iso                                           # build + flash to USB (interactive)
```

See [[ISO & Installer|ISO-Installer]].

---

## Install on new hardware

From the booted ISO:

```bash
sudo install-cala-m-os <hostname>
```

Two-pass: minimal (`INITIAL_INSTALL_MODE=1`) → full rebuild → set passwords → reboot. Then restore Yubikey GPG/SSH keys ([[ISO & Installer|ISO-Installer]]).

### Install a host onto different hardware

```bash
sudo install-cala-m-os devbox MS-01     # build the devbox host onto an MS-01 box
```

The optional 2nd arg overrides the host's default machine (auto-detects Workstation vs VM). It's used live for disko + both install passes, then persisted to `machine-override.nix` so future rebuilds on the box keep it. To override an already-installed box without reinstalling, edit `machine-override.nix` (`{ devbox = "MS-01"; }`) and rebuild. See [[ISO & Installer|ISO-Installer]].

---

## Add a host

```mermaid
flowchart LR
  A["machines/&lt;type&gt;/&lt;UUID&gt;<br/>(new hardware only)"] --> B["hosts/&lt;name&gt;/configuration.nix"] --> C["flake.nix: mkSystem"] --> D["settings.nix ip (optional)"]
```

1. (New hardware) create `machines/workstations/<UUID>/` with `configuration.nix`, `disko.nix`, `hardware-configuration.nix`, `home.nix`. See [[Machines|Machines]].
2. `nix flake init -t .#host` → `hosts/<name>/configuration.nix`; set `users_list`, `machine_type`, `machine_uuid`, `networking.hostName`.
3. In `flake.nix` add `<name> = mkSystem "<name>" {};`.
4. (Optional) add `ip.<name>` in `settings.nix`.

Details: [[Hosts|Hosts]].

---

## Add a module

1. `nix flake init -t .#module` → `modules/<name>/{configuration,home}.nix` (keep both; one may be an empty `{...}: {}`).
2. Put system config in `configuration.nix`, user/home config in `home.nix`.
3. Add `"<name>"` to the `modules` list in the relevant `users/<profile>/default.nix`.
4. Rebuild.

Details: [[Modules|Modules]].

---

## Add a user / profile

1. `nix flake init -t .#user` → `users/<name>/default.nix`.
2. Set its `modules` list (bare module-name strings).
3. Add groups/mounts in `users/<name>/configuration.nix`; home overrides in `home.nix`.
4. Add `<name>` to a host's `users_list`. **A second entry enables [[persona switching|User-Switching]].**
5. Rebuild.

Details: [[Users & Profiles|Users-and-Profiles]].

---

## Add a secret

```bash
nix flake init -t .#secret              # scaffolds secrets/{secrets.nix,default.nix}
agenix -e <name>.age -i ./identities/yubi.key   # run from the bundle dir
```

1. List the recipients in the bundle's `secrets.nix` (nano + backup always; dev/server as needed).
2. Register it in the bundle's `default.nix` (`age.secrets.<name> = …`), gated by `calamoose.enableSecrets`.
3. Consume via `config.age.secrets.<name>.path`.

Details: [[Secrets & Security|Secrets-and-Security]].

---

## Add a MicroVM guest

1. Create `hosts/<guest>/configuration.nix` with `machine_type = "VM"` and a size `machine_uuid` (`X-Small`…`Large`).
2. Add an entry to the VM host's `vms` set in `hosts/<vmhost>/vms.nix` (`storage`, optional `devices`, `ipOverride`, `shares`…).
3. For passthrough, add `devices/<dev>/{host.nix,guest.nix}` and list `<dev>` in the guest's `devices`.
4. Rebuild the **host** (`nixos-rebuild switch --flake .#<vmhost>`).

Details: [[MicroVMs|MicroVMs]].

---

## Enable / disable secrets on a host

```nix
# in hosts/<name>/configuration.nix
calamoose.enableSecrets = false;   # build without Yubikey-decryptable secrets
```

Default is `"offline"` (agenix; `true` means the same). Currently `false` on `battlestation`, `livedata`, `openreturn`, `quorumcall`, `cala-web`, `broadcast-proxy` and `tci-ai` with its guests (and on the homelab guests `media`, `torrent`, `security`); `broadcast`, `ai` and `tci-cloud` set `"online"` instead (Proton Pass, see [[Secrets & Security|Secrets-and-Security]]).

---

## Deploy the broadcast proxy

`broadcast-proxy` is never rebuilt on the box: it takes the private `mailroom` input, and holds no GitHub token. From devbox, in `/etc/nixos`, as root (only root's nix holds the token; `--preserve-env=SSH_AUTH_SOCK` lets root's ssh use your agent's YubiKey key):

```bash
sudo --preserve-env=SSH_AUTH_SOCK nixos-rebuild switch --flake .#broadcast-proxy \
  --target-host hub@<address> --sudo
```

`<address>` is the box's LAN address beside it, and `stream.thecompany.inc` from anywhere else (the office's router then has to forward tcp 22). Never `--build-host`: that makes the box build. A switch, a restart of the daemon and a reboot sign nobody out, as long as the gateway can write its files. When `sudo mailroom-proxy status` shows a `PROBLEM` line with "cannot be written" (a full disk), make room first (`df -h /var/lib/mailroom-proxy`) and do **not** restart or reboot: a restart reads the files as they were when the disk filled, so people who signed in since are signed out, locks set since are gone and sessions revoked since are valid again (mailroom's `docs/PROXY.md`, "When the disk is full" and "Troubleshooting"). The first install (nixos-anywhere over ssh, with `--build-on local`), the bring-up of the tunnel, the credential and the first account, and a reinstall are in the header of `hosts/broadcast-proxy/configuration.nix`.

---

## The sign-in gateway: accounts, locks, log

Everything is `sudo mailroom-proxy …` on `broadcast-proxy`, over SSH (`ssh hub@<address>`; one YubiKey touch per connection). `sudo mailroom-proxy status` is the first thing to run when something is off: the daemon, whether `broadcast` answers and takes the token, the accounts, the logs. `mailroom-proxy <command> --help` has every flag.

**Add an account.** The prompts need a terminal, so log in first or use `ssh -t`:

```bash
sudo mailroom-proxy user add <name>            # asks for the password twice (12 characters or more)
sudo mailroom-proxy user add <name> --generate # makes the password and prints it once
sudo mailroom-proxy user add <name> --totp     # also sets up an authenticator code (QR code, one current code to confirm)
sudo mailroom-proxy user add <name> --admin    # an admin: sees everybody on the gateway's page, and may manage plugins and open the OBS desktop on the dashboard
```

The command ends with a device link, good once and for 10 minutes: opened in the person's browser it makes that browser a known one. An account is a **full operator of the stream**, admin or not (go live, end the show, scenes, destinations, the guests' keys); give one to people who would be handed the stream anyway. `user list` shows who has one, `user passwd <name>` sets a new password (and ends that account's sessions), `user disable <name>` shuts an account and ends its sessions (`enable` opens it, `del` removes it), `user device <name>` prints a new device link.

An admin adds three things: the gateway page's view of everybody's activity, sessions and locks, managing plugins on the dashboard, and the OBS desktop (`user admin <name> on|off` changes it and ends that account's sessions; the first account is an admin whatever is asked). The desktop is an admin's because a script in OBS runs programs on `broadcast` as `mailroom-obs`, and those reach every service on its loopback, the plugins' own control endpoints among them: a plain account gets 403 for it ("the OBS desktop is offered through the proxy to admin accounts only") and no link, and `services.mailroom.api.proxyDesktop = false` on `broadcast` takes it from admins too. So make an admin only of somebody who is trusted with every service on that box.

**Unlock an address.** Five wrong passwords within 15 minutes lock an address out of signing in for one minute, and every further lock within 24 hours lasts twice as long, up to an hour:

```bash
sudo mailroom-proxy locks                    # what the guard has locked
sudo mailroom-proxy unlock <address|name>    # lifts one lock (--all: every one)
sudo mailroom-proxy user device <name>       # or: a one-time link that gets the person in during a lock
```

An unlock also forgets what made the lock longer: the next lock of that address or name is a first one again, for somebody who is guessing too. The device link lets one person in and leaves the locks as they are.

**See and end sessions.**

```bash
sudo mailroom-proxy sessions [<name>]        # who is signed in, from where, with each session's ID
sudo mailroom-proxy revoke --id <ID>         # ends one session at once (revoke <name>: all of one account; revoke --all: everybody)
```

While the disk is full (`status` shows "cannot be written"), `revoke` and `unlock` change the running daemon only: after their usual line they print "not saved: …" and end with exit status 5. `user passwd` and `user enable`, when there was still room for the account file, lift that name's locks in the running daemon only as well: they then print "locks of NAME are lifted in the running daemon only: …" and still end with exit status 0, because the account change itself is saved, and `sudo mailroom-proxy unlock NAME` lifts those locks again after a restart. Make room and do not restart ([above](#deploy-the-broadcast-proxy)).

**Read the log.**

```bash
sudo mailroom-proxy log --follow             # sign-ins, sessions, locks and what people changed, as it happens
sudo mailroom-proxy log --user <name> --since 2h
sudo mailroom-proxy log --address <address> --stream attempts
journalctl -u mailroom-proxy                 # the daemon's copy of sign-ins (failed ones too), sessions, locks, device links and actions, where the service user cannot rewrite it
journalctl -t sudo                           # who ran which `mailroom-proxy` command: the journal's only trace of an account change
```

The logs are JSON lines in `/var/lib/mailroom-proxy/log`, in four streams (`security`, `actions`, `attempts`, `requests`), 90 days and 272 MB at most. Account changes and a new upstream token are made by the CLI, which writes its record (`account.*`, `upstream.token`, with who ran the command) into the security log file alone: they are in `mailroom-proxy log`, not in `journalctl -u mailroom-proxy`. Caddy writes no access log for the site (`journalctl -u caddy` has its errors); SSH logins to the box are in `journalctl -u sshd`. Admins see the same on the gateway's page, `https://stream.thecompany.inc/_proxy/`.

Where the accounts and the token are kept, how each is rotated, and what to do when the box itself may be taken over: [[Secrets & Security|Secrets-and-Security]].

---

## Mailroom plugins on broadcast

A mailroom plugin is a small server beside mailroom that is installed, configured, started, stopped, updated and removed on the dashboard's **Plugins** page, with no rebuild of `broadcast`. The list is the `mailroomPlugins` output of `github:CalamooseLabs/antlers` (Multichat, Chat Cards, Cobblemon Overlay). The header of `hosts/broadcast/configuration.nix` ("Plugins" and "Moving multichat, chat-cards and cobblemon-overlay to plugins") is the full text; this is the short form.

### Install a plugin

Before the first deploy with plugins, the antlers change that added the list must be merged into antlers' default branch: the box reads the list from there, not from this flake's lock, and until then "Fetch list" fails with "does not provide attribute 'mailroomPlugins'". The deploy that turns plugins on restarts MediaMTX and the other units that run as mailroom's user once, so every ingest reconnects: do it off air.

1. Off air. On the dashboard: **Plugins**, "Fetch list" ("Refresh list" from then on; the list never refreshes by itself).
2. **Install** on the plugin's card. Type its secrets in the dialog and leave "More secrets" and "Advanced" as they are: mailroomd fills in this host's settings, port and LAN switch from `modules/mailroom/plugin-defaults.nix`.
3. The plugin is built on the box (nix, from GitHub and cache.nixos.org): minutes, 30 at most, and it needs the Internet.

While the static service of the same name still runs, the install ends **stopped** and a Start is refused: the port belongs to the static service. Through the broadcast proxy, installing, updating, removing and saving settings or secrets take an account that is an admin there; every account may start, stop and restart a plugin. A plugin's version is antlers', not this flake's lock: "Update to …" on its card, after "Refresh list".

### Move a static service to its plugin

One service at a time, off air, in this order: `cobblemon-overlay`, `chat-cards`, `multichat` last. Read "What it costs" in the host's header first: the service's secrets and settings leave Proton Pass and this repository and become state on the box.

1. Install the plugin as above, with its secrets typed from Proton Pass (the table is in [[Secrets & Security|Secrets-and-Security]]). It ends stopped. For multichat, note the pool down: `multichat giveaway status --port 8081`.
2. Add the id to the list in `hosts/broadcast/configuration.nix`, commit and push, and switch on the box:

   ```nix
   calamoose.mailroom.plugins.replaceStatic = ["cobblemon-overlay"];
   ```

   ```bash
   cd /etc/nixos && git pull
   sudo nixos-rebuild switch --flake .#broadcast
   ```

   The switch stops the static unit for good and runs `mailroom-plugins-adopt@<id>.service`, which copies the service's data directory to `/var/lib/private/mailroom-plugins/<id>` and never touches the original. Check:

   ```bash
   systemctl status <id>                              # "Unit <id>.service could not be found."
   journalctl -u mailroom-plugins-adopt@<id> -b       # "<id>: copied … to /var/lib/private/mailroom-plugins/<id>"
   sudo ls -A /var/lib/private/mailroom-plugins/<id>  # the service's files, and .adopted-from-static
   ```

   A failed adoption shows at the end of the switch ("the following units failed"), names its cause in that log and has copied all or nothing. The unit runs again before every start of the plugin, and the plugin starts only after a run that ended well; with the cause gone, **Start** on the plugin's card is enough (`sudo systemctl start mailroom-plugins-adopt@<id>` runs the unit alone). Each moved service has a unit of its own, so one that fails holds back the plugin of its service and no other.

   At a second attempt (the move was taken back and is made again), "adopted before (…): nothing to do" means the plugin holds the copy of the first attempt and the static service has written nothing since. When the static service did run again, the unit decides what the plugin starts from: a copy the plugin never wrote to is set aside as `<id>.before-adopt-<time>` and the data is copied as it is now; when the plugin wrote to its copy as well, the unit **fails** ("BOTH sides have changed since"), copies nothing, and the plugin does not start until one of the two commands in that log line has been run (keep the plugin's state, or take the service's).
3. **Start** on the plugin's card, then `sudo mailroom-ctl status` ("overlays 7 of 7 pages answer"). A plugin whose adoption has not ended well does not start: its card reads "Starting…", after three tries "Crashing", and the card's log has the line "not started: this plugin replaced the static service <id> …" with the command for the adoption unit's log, where the reason is. It tries again by itself every few seconds and starts at the first try after the cause is gone (after the `touch` that keeps the plugin's state, for example); **Stop** on the card ends the tries. The seven overlays in OBS are the same before and after: they stay configured in `modules/mailroom`, and the plugin's own show on the dashboard as "shadowed by the host configuration".

The per-service checks, the way back (stop the plugin **first**, then take the id out and switch) and the clean-up that follows later are in the host's header. mailroom's `docs/PLUGINS.md` is the full reference for the Plugins page; its "Troubleshooting" table goes from what the dashboard or a log says to the cause.

While a moved service's old data directory is still there (`/var/lib/private/multichat`, `/var/lib/private/chat-cards`, `/var/lib/cobblemon-overlay`), it stays a source: a plugin directory without the marker file is given that data again. Remove with "Also delete its data" followed by a new install therefore brings back the service's data of the day of the move, and a restore of the plugin's directory without `.adopted-from-static` is set aside for it. Once a move is verified and the way back is no longer wanted, rename the old directory away, which ends adoption for that service:

```bash
sudo mv /var/lib/private/multichat /var/lib/private/multichat.moved-<date>    # likewise the other two
```

---

## Troubleshooting

| Symptom | Likely cause |
|---------|--------------|
| `getEnv`/impure eval error during install | Missing `--impure` (needed because the flake reads `INITIAL_INSTALL_MODE`) |
| Eval fails on a VM host referencing a device | A `devices/<dev>/` dir is missing for a name in some guest's `devices` (`host-imports.nix`/guest import resolves the path) |
| Secret path is null | `calamoose.enableSecrets = false` on that host, or the secret isn't registered in a bundle `default.nix` |
| Evaluating `.#broadcast` or `.#broadcast-proxy` cannot fetch the `mailroom` input | Not run as root on a host that holds the GitHub token (`modules/nix-github-token`): the input is private. `broadcast-proxy` is evaluated on devbox only |
| `https://stream.thecompany.inc/` shows "The broadcast box does not answer" | The tunnel is down or `broadcast` is off; `sudo mailroom-proxy status` and `sudo wg show wg-mailroom` on the proxy say which end. The LAN dashboard and a running show carry on |
| "Fetch list" on `broadcast` fails with "does not provide attribute 'mailroomPlugins'" | antlers' default branch does not have the list yet: merge the antlers change first (or pin `services.mailroom.plugins.catalog`, header of `hosts/broadcast/configuration.nix`, "The list") |
| One browser says the connection to `https://stream.thecompany.inc/` was refused, others get the page | That address holds 64 connections to the proxy's ports 80 and 443: the firewall's cap per address (an IPv4 address, an IPv6 `/64`). On the proxy, `sudo iptables -vnL nixos-fw 1` shows the SYNs the rule refused; the header of `hosts/broadcast-proxy/configuration.nix`, "Day to day", has the line that counts connections per address. [[Networking|Networking]], "One address, 64 connections" |
| `https://stream.thecompany.inc/` does not answer at all, and `systemctl status caddy` on the proxy says "start-limit-hit" | Caddy was killed again and again (the kernel does that to a process when the memory is full, for example under a flood from many addresses, which the cap per address does not stop), and nixpkgs' start limit for it, ten starts within four hours, keeps it down. `sudo systemctl reset-failed caddy && sudo systemctl start caddy`; a plain start or restart is refused until then. Nobody was signed out |
| `sudo mailroom-proxy status` on `broadcast-proxy` shows "cannot be written" | The disk is full: make room, do not restart or reboot (above, and mailroom's `docs/PROXY.md`, "When the disk is full") |
| A remote feed (SRT or RTMPS from outside) does not reach `broadcast` | On the proxy, `sudo mailroom-feeds` while the encoder tries: nothing listed means it does not get that far (the office router's forwards for `8890/udp` and `1936/tcp`, the DNS record); listed means it reaches the tunnel (`sudo wg show wg-mailroom`), or `broadcast` refuses its password (the dashboard's Security panel shows it locked under its `198.18.x.x`) |
| A plugin on `broadcast` installs but will not start | Its static service still holds the port: the id is not in `calamoose.mailroom.plugins.replaceStatic` yet (above) |
| `non-vm.nix` applied to a VM | `machine_type` typed lowercase `"vm"` — use `"VM"` exactly (the guard is case-sensitive) |
| Persona indicator missing in waybar | Host is single-user, so `userSwitching.enable` is false (expected) |
