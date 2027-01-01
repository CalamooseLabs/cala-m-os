# ISO & Installer

Cala-M-OS ships a custom installer ISO that you can SSH into using only a Yubikey, and a **two-pass install** that bootstraps a minimal system before building the full configuration.

```mermaid
flowchart TD
  B["Build ISO<br/>nix build .#…iso… (or flash-iso)"] --> B2["Boot target from USB"]
  B2 --> I["install-cala-m-os &lt;host&gt;"]
  I --> S1["1. disko: destroy/format/mount"]
  S1 --> S2["2. clone repo + INITIAL_INSTALL_MODE=1 nixos-install --impure<br/>(minimal first pass)"]
  S2 --> S3["3. prefetch unfree blobs"]
  S3 --> S4["4. nixos-rebuild boot --flake .#&lt;host&gt;<br/>(full second pass)"]
  S4 --> S5["5. set hub + root passwords"]
  S5 --> R["reboot"]
```

---

## Building the ISO

```bash
nix build .#nixosConfigurations.iso.config.system.build.isoImage   # == nix build .#default
# or, interactively build + flash to USB:
nix develop -c flash-iso
```

The ISO is also the flake's `packages.default`. `flash-iso` is documented in [[Flake & Inputs|Flake-and-Inputs]].

---

## Proton PAT on the media → private flake inputs (`iso/calapat.nix`)

Hosts with a **private** `github:` input (tci-cloud's `cobblemon-initiative`, battlestation/devbox's `bookkeeper`, broadcast's `mailroom`) can't be evaluated without a GitHub `access-tokens` line (`broadcast-proxy` takes `mailroom` too, but it is never installed through this installer: [Hetzner Cloud](#hetzner-cloud-tci-cloud-cala-web-broadcast-proxy) below), and that line lives in Proton Pass: vault `Cala-M-OS`, field `secret`, in two items. `nix-calamooselabs-token` is for the private repositories of `CalamooseLabs` (`mailroom`), `nix-github-token` for everything else on github.com. Each may hold the whole `access-tokens = …` line or just the token. When the install media carries a Proton Pass PAT, the live installer logs in with it, fetches both and merges them (one of them is enough to go on; `journalctl -u cala-nix-token` names one it couldn't read):

| PAT source | Written by | Use |
|---|---|---|
| `/iso/calapat/pat` inside the ISO | `build-pat-iso` | an ISO **file**, for cloud custom-ISO slots (a virtual CD-ROM has no partition table, so a CALAPAT partition is invisible) |
| `CALAPAT`-labelled partition | `flash-iso --with-pat` | a USB stick |

- `cala-nix-token` runs at boot (`cala-nix-token.service`, retrying while the network is down and giving up on errors a retry can't fix) and again, synchronously, from an `install-cala-m-os` shim before the install starts. It logs in with its own throwaway session, logs out, and writes `/dev/shm/cala-install/nix-access-tokens.conf` (root, 0600) in canonical `access-tokens = host=token` form, the CalamooseLabs token as `github.com/CalamooseLabs=…`, which Nix prefers for that owner's repositories.
- The live `nix.conf` `!include`s that file. The shim also exports it as `NIX_USER_CONF_FILES`, because Step Four's `nixos-enter` reads the **target's** `nix.conf` and mounts a fresh `/run`. It does rbind `/dev`, though, so `/dev/shm` survives into the chroot, and the environment is inherited.
- The same shim exposes the live `pcscd` to those chroots. It bind-mounts `/run/pcscd` to `/dev/shm/cala-install/pcscd` and exports `PCSCLITE_CSOCK_NAME`. Without this, Step Five's `nixos-enter -- chpasswd` (which runs the full system's activation) has no pcscd socket, and every agenix secret fails with `age: pcscd is not reachable (/run/pcscd/pcscd.comm is missing) …` (targets built before the agenix `ageBin` wrapper printed `Could not open YubiKey with serial …` instead). The secrets then only decrypt after the first boot, through `agenix-rerun.service`.
- `cala-installer` runs `cala-nix-token` once more when it starts as root, because it evaluates the host before it calls the shim. After *"Update the installer"* on an older stick that is what fetches an item the stick's own version didn't know about; no reflash needed.
- `PROTON_PASS_PAT_FILE=/iso/calapat/pat` is set system-wide, so cala-installer's own Proton step for online hosts picks up the same PAT.
- With no PAT on the media nothing changes: the service exits and Nix ignores the missing include.
- The token is never written to the target or the store; it lives in RAM for the length of the install.

### Building one: `build-pat-iso`

Anyone holding the ISO can use the PAT, and Proton PAT grants are per vault. So the ISO should carry a PAT that can only read the tokens: put a copy of `nix-github-token` and `nix-calamooselabs-token` in its own vault, create a plain (non-agent) PAT with a short expiry, and grant it **viewer on that vault only**. The vault has to be granted as a whole; `--vault-name` lookups don't see item-only grants.

That advice is for media that install hosts **without** online secrets. For an online-secrets host (`broadcast`, `ai`, `tci-cloud`) the PAT on the media does not stay on the media: see [The media PAT becomes the host's PAT](#the-media-pat-becomes-the-hosts-pat) before building.

```bash
nix develop -c build-pat-iso --vault Cala-M-OS-Install       # prompts for the PAT; writes ~/cala-m-os-installer-pat.iso (0600)
nix develop -c build-pat-iso --vault Cala-M-OS-Install --pat-file ~/pat --out /path/on/share/installer.iso
#   --shared-vault          read the shared Cala-M-OS vault instead (exposes whatever the PAT is granted there)
#   --item/--field          a differently named token item (default nix-github-token / secret); nix-calamooselabs-token is read beside it
#   --no-check              skip the pre-flight check (offline build)
```

Before building, it does what the installer will do: it logs in with the PAT in a throwaway session and reads the token item, so a bad PAT or a missing grant fails here rather than on the cloud box. It then builds the normal ISO and uses xorriso to add `/calapat/` (root-only) to a **copy** outside the nix store, replaying the original El Torito/MBR/GPT boot records. Before writing the output it verifies the PAT reads back and the boot setup matches the original. It refuses to write inside the flake.

> Revoke the PAT after the install, and delete the ISO from the share and from the provider. Exception: if you install an online-secrets host from this ISO, cala-installer seeds the PAT onto it, so revoking it would cut that host off (next section).

### The media PAT becomes the host's PAT

When an online-secrets host is installed, the installer copies the PAT it was given (typed at its prompt, or found on the media: `build-pat-iso`, `flash-iso --with-pat`, a kexec'd `cala-reinstall`) to `/var/lib/proton-pass-cli/pat` on the target. From then on that file is the host's **permanent** credential (`services.proton-secrets.patFile`): the secrets fetch logs in from it whenever the host has no usable Proton session. Two things follow.

- **A short-expiry media PAT does not stay harmless on such a host.** A PAT always expires (the choices are `1d`, `1w`, `1m`, `3m`, `6m`, `1y`; one year is the most there is). The fetch only presents the PAT when it has to log in, so the day it lapses can pass unnoticed. The first login after that fails, and from then on the host cannot fetch its secrets until someone replaces the file.
- **The media PAT's grants are the host's grants.** A PAT that can only read a one-item install vault cannot fetch the host's own secrets from `Cala-M-OS`.

So give every online host **a PAT of its own**: created for that host, with the longest expiry (`pass-cli personal-access-token create --name <host> --expiration 1y`), granted the `Cala-M-OS` vault, its expiry date written down where you will see it. Either install with that PAT in the first place (type it at the installer's prompt; for tci-cloud it is the file `--extra-files` seeds), or install from whatever media you have and replace the file afterwards:

```bash
# on the host, as root
(umask 077; cat >/var/lib/proton-pass-cli/pat)    # paste the PAT, Enter, Ctrl-D
proton-secrets repair                              # reset the session, log in from the new PAT
proton-secrets refresh                             # fetch now and show the result per secret
```

Only then revoke the media PAT. Renew the host's PAT before it lapses (`pass-cli personal-access-token renew --personal-access-token-name <host> --expiration 1y`, or create a new one) from a `pass-cli` that is logged in to the account itself, not from the host, whose login is a PAT login; if that leaves you with a new token, it goes into the same file the same way. `cala-reinstall` carries the host's own PAT across a reinstall, so a host that has a good one keeps it.

**How a rejected PAT shows up** on the host: `proton-secrets-fetch.service` ends **failed** with exit 78 and is not retried (`systemctl status proton-secrets-fetch`); its journal says Proton rejected the personal access token and names the file; `sudo proton-secrets doctor` prints `error: pat-invalid`. On `broadcast` the services keep the values they have, across a reboot too (the sealed cache); on `ai` and `tci-cloud` the secrets are gone after the next boot. The fix is the three commands above. The full runbook is in [[Secrets & Security|Secrets-and-Security]].

### Hetzner Cloud (tci-cloud, cala-web, broadcast-proxy)

The three Hetzner Cloud hosts share `machines/modules/hetzner-cloud` (see [[Machines|Machines]]): systemd-networkd for Hetzner's **routed (Layer 3)** network. Hetzner notes that "the Cloud Server network model is always based on Layer 3, so automatic network configuration may fail with some custom operating systems": the public IPv4 is a /32 whose gateway (172.31.1.1) is outside it, and IPv6 is configured statically (no router advertisements are documented or observed). The module runs IPv4 over Hetzner's DHCP (systemd-networkd handles the off-subnet gateway) until the host sets `calamoose.hetznerCloud.ipv4Address`, which turns DHCP off and writes the static /32 + on-link default route; IPv6 exists only once `ipv6Address` is set (static, gateway `fe80::1`). A first install therefore runs on DHCP; fill the addresses in afterwards and redeploy, and publish AAAA records only once `curl -6` works on the box.

**cala-web** is installed with the installer ISO (the alternative below) onto a new CPX02 that has been rescaled up first ("CPU and RAM only", to 4 GB or more; the disk stays at 20 GB so it can scale back down): the installer runs from RAM and evaluates and fetches the flake on the box, which 1 GB can't hold. Once the full configuration has booted, rescale back to CPX02; from then on devbox builds and pushes (`--target-host`). Its header has the steps.

**broadcast-proxy** runs on the same machine (`HETZNER-CPX`, a CPX02 of its own) but is **not** installed with the installer ISO, and not reinstalled with `cala-reinstall`: both evaluate the flake on the box, and this host takes the private `mailroom` input while holding no GitHub token and no Proton PAT (it faces the Internet, and is not to get either). Its only route is nixos-anywhere from Hetzner's Rescue system with `--build-on local`, run from devbox in `/etc/nixos` as root, with the server rescaled up to 4 GB or more for the install:

```bash
sudo --preserve-env=SSH_AUTH_SOCK nix run github:nix-community/nixos-anywhere -- \
  --flake .#broadcast-proxy --target-host root@<ipv4> --build-on local
```

devbox evaluates and builds the system and the server is sent the finished closure, so the server never fetches the private input and never holds a token for it. No `--extra-files`: the host has no online secrets, so there is no PAT to seed. Updates are `nixos-rebuild switch --target-host … --sudo` from devbox, again as root. Its header has every step, the DNS record and Cloud Firewall ports that come first, and the bring-up that follows. The installer's host picker lists `broadcast-proxy` like every host of the flake; an install started there would evaluate the flake on the box, without a token for `mailroom`.

**Preferred first install for tci-cloud — nixos-anywhere from Hetzner's Rescue system** (no custom ISO, no support ticket). Each host's header has the exact commands; in short: create the server with no Volumes attached, point DNS at its IPv4, enable Rescue with your SSH key, reset into it, confirm it boots UEFI (`ls /sys/firmware/efi`; CPX/CCX/CAX do, the CX line does not), then from devbox `nix run github:nix-community/nixos-anywhere -- --flake .#<host> --target-host root@<ipv4>` (`--build-on local` for cala-web and broadcast-proxy, each rescaled above its 1 GB first — the kexec'd installer doesn't fit; `sudo --preserve-env=SSH_AUTH_SOCK …` for tci-cloud, whose private `cobblemon-initiative` input only root's nix on devbox can fetch, plus `--extra-files` with the Proton Pass PAT at `var/lib/proton-pass-cli/pat` (0600): tci-cloud is an online-secrets host and the install's activation fetches its secrets fail-closed, so without the PAT the install fails; its header has the exact lines). nixos-anywhere kexecs the rescue system into a NixOS installer, applies the host's disko layout (`/dev/sda`) and installs the full configuration in one pass.

**Alternative — the installer ISO** (cala-web's route; for tci-cloud, the PAT-bearing ISO, needed only when the box must install itself without a devbox at hand. cala-web has no private inputs, so any ISO works):

1. Put the ISO on the share behind a **direct-download** link that needs no login. Then open a Hetzner support ticket (project → Support → "Miscellaneous") with the link and "x86". The ISO becomes private to the project; the API can't upload or delete ISOs, so removal also takes a ticket.
2. Server → ISO Images → mount it, then reboot. It boots under UEFI from a virtual CD (`/dev/sr0`); the root disk stays `/dev/sda`. Use the web console (noVNC).
   - **Network on the live ISO.** Hetzner warns that a custom-ISO install may not pick up the gateway over DHCP (its network is routed: the IPv4 is a /32 behind the off-subnet gateway 172.31.1.1). If the TUI reports no network, choose **"Hetzner Cloud: set the static address"** in its no-network menu: it asks for the server's IPv4 (Cloud Console → Networking) and, optionally, an IPv6 address from the server's /64, and creates the NetworkManager connection Hetzner documents (the /32, gateway 172.31.1.1 with an explicit host route, Hetzner's resolvers; IPv6 via fe80::1). This is the installer's network only; the installed host brings its own (`machines/modules/hetzner-cloud`).
   - **Updating the installer on the Hetzner ISO** works the same as anywhere: *"Update the installer"* pulls `installer-tools` from the flake over the network. It first runs `cala-nix-token` (the PAT ISO's GitHub token), which the update itself does not need — evaluating the installer package touches only public inputs — but which the install that follows does for a private-input host such as tci-cloud.
3. Pick the host in cala-installer. The HETZNER machines can't set `wipeAllDisks` (that needs a `/dev/disk/by-id` pin, and the root disk's by-id name varies between Hetzner servers), so the TUI runs disko itself for them: disko lists the device it is about to erase and asks for a typed `yes`, then the install continues with `INSTALL_SKIP_DISKO=1`. The same by hand, from **Drop to a shell**:
   ```bash
   sudo -i
   disko --mode destroy,format,mount --flake github:CalamooseLabs/cala-m-os#tci-cloud
   INSTALL_SKIP_DISKO=1 install-cala-m-os tci-cloud
   ```
   `journalctl -u cala-nix-token` shows whether the GitHub token was fetched. `cala-nix-token` retries it by hand.

**Reinstall** — `sudo cala-reinstall` on the box (below), then the same install from the kexec'd installer (not for broadcast-proxy: its reinstall is the nixos-anywhere install again, and it wipes the accounts, the logs, the upstream token and the tunnel key with the disk). tci-cloud holds its Proton PAT (`/var/lib/proton-pass-cli/pat`, online secrets), which cala-reinstall carries by default and the installer turns into the GitHub token, so no flag is needed; cala-web has no private inputs, so `--no-token` — and at 1 GB of RAM it must first be rescaled up ("CPU and RAM only") for the installer to fit, then back down to CPX02 afterwards. cala-reinstall wipes `/var/lib`, and on tci-cloud that holds the run ledger, which nothing regenerates: copy it off first (`ssh hub@5.78.214.170 'sudo tar -C /var/lib -czf - tci-server-ledger' >ledger-$(date +%F).tgz`) and put it back before anyone plays (the restore is under *Run history* in the header of `hosts/tci-cloud/configuration.nix`).

---

## Reinstall in place: `cala-reinstall` (no USB or ISO)

**Every physical host** has `cala-reinstall` (`modules/cala-reinstall`, imported by `hosts/_core/non-vm.nix`; microVM guests don't — their root image is rebuilt by the parent host). It turns the running host back into the installer: it kexecs into a RAM-only build of the same installer, the flake output `installer-kexec` (`iso/kexec.nix`, a netboot image that keeps the whole store in the initrd). This suits remote boxes and cloud VMs, where there is nothing to plug in.

The image comes in two flavours and two architectures: `installer-kexec` carries linux-firmware (a bare-metal NIC may need a blob to come back with network), `installer-kexec-vm` leaves it out (`iso/kexec-vm.nix`) and is about half the size — what fits a 4 GB cloud VM. `cala-reinstall` picks `vm` by itself when `systemd-detect-virt` reports a VM (`--variant full|vm` overrides; `programs.cala-reinstall.variant` sets the default), and `<flake>#installer-kexec[-vm]` resolves through `packages.<system>` to the host's own architecture (`installer-kexec-aarch64` / `installer-kexec-vm-aarch64` behind it, for an ARM host).

```bash
sudo cala-reinstall --dry-run     # build the payload and load the image, then unload it
sudo cala-reinstall               # type the hostname to confirm; the session drops
#   --flake REF | --image DIR      where the kexec image comes from (default: github:CalamooseLabs/cala-m-os)
#   --variant full|vm              with / without linux-firmware (default: vm on a virtual machine, else full)
#   --token-file / --pat-file      what it carries for private inputs (default: the host's own)
#   --no-token                     go ahead with neither (hosts without private inputs)
#   --no-keys / --no-network       don't carry SSH keys / static addresses
```

It appends a small payload to the image's initrd. The installer copies it to `/var/lib/cala-reinstall` (`cala.installer.mediaDir`):

| Carried | From | Used for |
|---|---|---|
| `nix-access-tokens.conf` | this host's `nix config show access-tokens` (or `--token-file`) | private flake inputs; no Proton round trip |
| `pat` | `/var/lib/proton-pass-cli/pat` (or `--pat-file`) | fetching the token itself; seeded onto an online-secrets host it reinstalls |
| `authorized_keys` | the host's plain SSH key lines | extra root keys in the installer |
| `ssh/ssh_host_*` | `services.openssh.hostKeys` | the same host key, so `known_hosts` still matches |
| `network` | static (never-expiring) global addresses, default gateways and DNS, keyed by NIC MAC | a NetworkManager profile per NIC (matched by MAC); DHCP/RA networks need none |
| `hostname` | | the login hint in the installer |

- **Nothing on disk changes until you run the install.** A hard reset before then boots the old system.
- It refuses to run when it would carry neither a token nor a PAT, unless you pass `--no-token`. tci-cloud holds its Proton PAT at `/var/lib/proton-pass-cli/pat` (online secrets), so it needs no flag; `--token-file` (an `access-tokens = github.com=…` line) or `--pat-file` is for a box whose PAT is gone.
- The installer comes up with SSH (same host key, the host's keys plus the YubiKey keys) and the TUI on the console. Then install as usual: pick the host in the TUI — for the Hetzner hosts (`wipeAllDisks = false`) it runs disko itself and asks for a typed `yes`, then continues with `INSTALL_SKIP_DISKO=1`; the shell steps above remain the manual alternative.
- It needs RAM: the full initrd is about 1.4 GB because it includes linux-firmware, like the ISO, and the installer briefly holds it twice, so the full image needs roughly 4 GB; the `vm` flavour is about half that. It checks first and refuses when the box is short.
- Kexec skips the firmware reset. That's fine for VMs, but on a workstation with a GPU, rebooting into a USB or ISO is safer.
- A host that uses Hetzner's DHCP carries no static addresses (DHCP networks need none); one with `calamoose.hetznerCloud.ipv4Address` / `ipv6Address` set carries them, and the installer restores them as a NetworkManager profile with the off-subnet gateway.
- The aarch64 image is untested so far (the x86 QEMU test below is what has been run), and no host runs on ARM today.
- Static addresses become one NetworkManager profile per NIC, matched by MAC, so a renamed or late-appearing NIC still gets them. A NIC that also had DHCP keeps DHCP alongside them. Addresses on VLANs, bonds or bridges without a physical member aren't carried; it says so.
- The default flake ref only has the `installer-kexec*` outputs once they are on master. Until then use `--flake github:CalamooseLabs/cala-m-os/<branch>`.

Tested in QEMU, from a static-IP NixOS VM:
- After the jump, the host key was unchanged and root SSH worked with the carried key.
- The static address was restored onto the renamed NIC (eth0 → ens3) by MAC, and GitHub was reachable.
- The carried token reached Nix.
- A dry run leaves nothing loaded, and it refuses to run with no token.
- A reset booted the old system with the same host key.

---

## What's on the ISO (`iso/default.nix`)

- Based on `installation-cd-minimal.nix`; flakes + `nix-command` + `allowUnfree`.
- **SSH forced up** (`sshd.wantedBy = ["multi-user.target"]`); root authorized keys are the two `sk-ssh-ed25519` FIDO2 keys in `iso/public_keys/`; `pcscd` enabled. → You can SSH into the live installer with only the Yubikey.
- Hostname `cala-m-os-installer`; `forceTextMode`; `lz4` squashfs.
- Packages: `disko`, `git`, `neovim`, hardware-inspection tools, and antlers' `install-cala-m-os` (with its bash-completion), `cala-installer` and `proton-secrets` — built by `pkgs.callPackages` on antlers' `flakes/scripts/package.nix` (and `callPackage` on `flakes/proton-secrets/package.nix`) against the image's own package set rather than antlers' x86_64-only `packages.<system>`, which is what lets the aarch64 kexec image exist.
- **Update the installer in place**: the TUI's top menu has *"Update the installer (pull the latest from the flake)"*. It builds `packages.<system>.installer-tools` from the flake ref it installs from (`iso/tools.nix`: `cala-installer`, the token-aware `install-cala-m-os` shim + backend, `cala-nix-token`, for this image's architecture), puts that `bin/` first on `PATH` and re-executes the TUI from it — so an old ISO or stick runs today's installer without being reflashed. "Already the latest" is judged on the whole bundle (every tool it ships, not just the TUI), so a backend- or `cala-nix-token`-only fix is still picked up. Nothing is written outside the nix store (a reboot is back to the image's tools), and the update lives only in the TUI's process: **Drop to a shell** (and an abort) returns to the login shell with the image's `PATH`, so the TUI prints the pulled bundle's path to run `install-cala-m-os` from (`sudo <bundle>/bin/install-cala-m-os <host>`) and its abort hint names it. Offline, or on a flake without the package, it keeps the current TUI. The same package is `nix build .#installer-tools` from a checkout. The image exports `CALA_INSTALLER_MEDIA_DIR`, so a bundle built with the default media dir still reads this image's PAT (ISO: `/iso/calapat`, kexec: `/var/lib/cala-reinstall`).
- **Every host and machine is offered**: `iso/installer.nix` computes `CALA_INSTALLER_HOSTS` (every `nixosConfigurations` entry except the installer images), `CALA_INSTALLER_MACHINES` and `CALA_INSTALLER_VM_MACHINES` (the `machines/workstations` and `machines/vms` directories) from the flake and exports them; cala-installer's pickers and the `install-cala-m-os` bash completion read them, and once online cala-installer refreshes both from the flake ref it installs from, so a host added upstream shows up without a new image.

> The `iso` config is built directly (not via `mkSystem`) and gets only `inputs` in `specialArgs` — no `cala-m-os`, no `initialInstallMode`.

---

## `install-cala-m-os <host>` — step by step

| Step | Action |
|------|--------|
| **1. Format** | `disko --mode destroy,format,mount --flake github:CalamooseLabs/cala-m-os#<host> --yes-wipe-all-disks` — pulls the host's disko layout from GitHub and partitions/mounts at `/mnt` |
| **2. Minimal install** | clone repo to `/mnt/etc/nixos`, then `INITIAL_INSTALL_MODE=1 nixos-install --flake /mnt/etc/nixos#<host> --impure --no-root-password` |
| **3. Prefetch** | `nix-prefetch-url file:///mnt/etc/nixos/prefetch/displaylink-620.zip` (host + inside `nixos-enter`) — pre-seeds the unfree DisplayLink blob |
| **4. Full build** | `nixos-enter -- nixos-rebuild boot --flake /etc/nixos#<host>` — the full config (all users/modules/secrets/VMs) becomes the boot generation |
| **5. Passwords** | prompt + confirm, then `chpasswd` for `hub` and `root` |

Then reboot.

Notes:
- The ISO auto-starts the `cala-installer` TUI on tty1 (a gum front-end over `install-cala-m-os`): on an older stick pick **"Update the installer"** first to pull the current TUI/backend from the flake (media flashed before that entry existed: `sudo -i`, then `out=$(nix build --no-link --print-out-paths github:CalamooseLabs/cala-m-os#installer-tools)` and `PATH=$out/bin:$PATH CALA_INSTALLER_UPDATED=$out cala-installer`), then pick the host, then **"Use the host's default machine"** for any existing host. The **"Generate a fresh config for THIS box (self)"** choice is for brand-new hardware only — it neither sets `wipeAllDisks` nor pins the disk by id, so it cannot install a host like `homelab`.
- Hosts whose `calamoose.install.wipeAllDisks` is `false` (the default; the Hetzner cloud hosts, dual-boot boxes) can't be wiped unattended by `install-cala-m-os`. The TUI runs `disko --mode destroy,format,mount` for them itself — disko shows the device(s) and asks for a typed `yes` — and then installs with `INSTALL_SKIP_DISKO=1`. Only `battlestation`, `broadcast` and `homelab` set `wipeAllDisks = true`.
- The first (minimal) pass uses the flake's pinned `disko` input, so it needs nothing beyond the clone.
- Reinstalling onto a **replaced OS disk**: the machine's `disko.nix` pins the drive by id; pass the new path with `sudo INSTALL_OS_DISK=/dev/disk/by-id/... install-cala-m-os <host>` — variable after `sudo` — (MS-02 supports this; a non-by-id value is refused) and update the pin afterwards. Full homelab procedure: [[Disaster Recovery|Disaster-Recovery]].
- The password entered in Step 5 is `hub`'s password of record: `users.mutableUsers` is on, so the `admin_password` secret only seeds accounts that are created while it is readable.

---

## Machine override — build a host onto different hardware

A host has a **default** machine (its `machine_uuid`), but you can override which machine it builds to at install time — e.g. to try the `devbox` software stack on an `MS-01` box:

```bash
sudo install-cala-m-os devbox MS-01
```

The optional second argument is any directory name under `machines/workstations/` or `machines/vms/` (the type — Workstation vs VM — is auto-detected from which folder contains it). Tab-completion offers the machine list.

How it flows:

```mermaid
flowchart TD
  A["install-cala-m-os devbox MS-01"] --> B["export MACHINE_OVERRIDE=MS-01"]
  B --> C["disko (--impure) → formats MS-01's layout"]
  B --> D["nixos-install (--impure) → minimal MS-01"]
  B --> E["write machine-override.nix:<br/>{ devbox = \"MS-01\"; }"]
  E --> F["nixos-rebuild boot (--impure) → full MS-01"]
  E --> G["future rebuilds on the box<br/>read the file → stay on MS-01"]
```

- **Live (install):** the `MACHINE_OVERRIDE` env var is read by `flake.nix` (`builtins.getEnv`, like `INITIAL_INSTALL_MODE`) and injected via `specialArgs`. Because disko evaluates with `--impure` and both install passes pass `--impure`, every step resolves to the overridden machine.
- **Persistent (after install):** the installer writes a per-host entry into `machine-override.nix` on the target, so future `nixos-rebuild` on that box keeps targeting the override without the env var. The env var takes precedence over the file.

Resolution lives in `machines/resolve.nix`, used by both `hosts/_core/configuration.nix` and the minimal install config, so the override applies to the disko/hardware in both passes. See [[Machines|Machines]] and [[Configuration Hierarchy|Configuration-Hierarchy]].

> **Persisting without reinstalling:** add an entry to `machine-override.nix` directly, e.g. `{ devbox = "MS-01"; }`, and rebuild. Remove it to revert to the host default.

---

## `INITIAL_INSTALL_MODE` — the two-pass switch

The flake reads the env var at eval time (impure, hence `--impure`):

```nix
initialInstallMode = builtins.getEnv "INITIAL_INSTALL_MODE" == "1";
```

It threads into every host's `specialArgs` and drives the branch in `_core/default.nix`:

```mermaid
flowchart LR
  E{"INITIAL_INSTALL_MODE == 1 ?"}
  E -->|yes| MIN["import iso/minimal-config<br/>bare bootable, no users/secrets/VMs"]
  E -->|no| FULL["import hosts/_core/configuration.nix<br/>full system"]
```

It also:
- **gates VM stacks**: `lib.optional (!initialInstallMode) ./vms.nix` on `homelab` and `livedata` — VMs (which depend on host secrets) are skipped on the first pass.
- **propagates into guests**: `cala-vm-manager` re-injects `initialInstallMode` into each guest's `specialArgs`.

This is what lets a brand-new machine reach a bootable state **before** the Yubikey-backed secrets and VMs come online. The second pass (env var unset) builds everything.

---

## `iso/minimal-config/configuration.nix`

The minimal first-pass system: takes `{machine_type, machine_uuid}`, computes the machine path, and imports `_core/options.nix` (so `calamoose.enableSecrets` exists), the machine's `hardware-configuration.nix`, the disko module + the machine's `disko.nix`. Sets systemd-boot/EFI, NetworkManager, timezone, flakes, `allowUnfree`, `pcscd`, and packages `disko` + `git`. Bootable and disko-aware, but no users or secrets.

---

## Post-install key setup

After first boot, restore the Yubikey-backed keys (also in the README):

**GPG signing key**
```bash
sudo cp /run/agenix/yubigpg.asc .
sudo chown <you>:users yubigpg.asc
gpg --import yubigpg.asc
rm yubigpg.asc
```

**SSH (FIDO2 resident keys)**
```bash
cd ~/.ssh
ssh-keygen -K                 # pull resident keys off the Yubikey
eval "$(ssh-agent -s)"
# rename to id_ed25519_sk{,.pub}
ssh-add ~/.ssh/id_ed25519_sk
```

See [[Secrets & Security|Secrets-and-Security]] for the trust model.
