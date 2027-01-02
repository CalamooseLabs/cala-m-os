# Glossary

Project-specific terms and where to read more.

| Term | Meaning |
|------|---------|
| **Cala-M-OS** | The product name: this repo, one NixOS flake building the whole Calamoose Labs fleet |
| **`cala-m-os`** | The settings attrset (`settings.nix`) injected everywhere via `specialArgs`. Note the case: `Cala-M-OS` is the product, `cala-m-os` is the attr. See [[Global Settings|Global-Settings]] |
| **`calamoose.*`** | The custom NixOS option namespace this repo defines (e.g. `calamoose.enableSecrets`, `calamoose.userSwitching`) |
| **`cala-*`** | The prefix for repo service modules (`services.cala-*`) and boot tags (e.g. `cala-certs`, `cala-vm-manager`) |
| **host** | A configurable machine: `hosts/<name>/`. Declares users + machine identity; hardware-agnostic. See [[Hosts|Hosts]] |
| **`lab` / `studio`** | Subnet names, **not** hosts: `ip.lab` (10.10.10.0/26) and `ip.studio` (10.2.10.0/26) in `settings.nix`. The hosts on those networks are `homelab` (MS-02) and `broadcast` (B760-BROADCAST) + `battlestation` (B850-MAX) respectively. See [[Global Settings|Global-Settings]] |
| **`_core`** | The shared layer every host expands into (`hosts/_core/`). See [[Configuration Hierarchy|Configuration-Hierarchy]] |
| **machine** | The hardware layer: `machines/workstations/<UUID>/` or `machines/vms/<size>/`. See [[Machines|Machines]] |
| **`machine_uuid`** | The hardware directory name a host selects (e.g. `FW16-AMD-AI`, `Small`) |
| **`machine_type`** | `"Workstation"` or `"VM"` — selects hardware source + whether `non-vm.nix` applies |
| **hardware module** | `machines/modules/<gpu\|cpu>` — driver enablement imported by workstation configs |
| **module** | A program + its settings: `modules/<name>/{configuration,home}.nix`. See [[Modules|Modules]] |
| **two-file convention** | Every module ships both a system (`configuration.nix`) and home (`home.nix`) file, even if one is an empty stub |
| **service** | Heavier infrastructure as an idiomatic NixOS module under `services.cala-*`. See [[Services|Services]] |
| **profile** | A user definition: `users/<profile>/`. Lists modules by name. See [[Users & Profiles|Users-and-Profiles]] |
| **`hub`** | The canonical primary username; the default profile maps to it; the persona switcher account |
| **persona / switching** | `hub` adopting another user's environment live via `change-user`/`swap-user`/`exit-user`. See [[User Switching|User-Switching]] |
| **`userSwitching`** | The option enabling persona switching (auto-on when `users_list` ≥ 2) |
| **`personas` group** | Shared Unix group + `homeMode=770` that lets hub and personas read each other's homes |
| **`mkSystem`** | The `flake.nix` helper that builds a host. See [[Flake & Inputs|Flake-and-Inputs]] |
| **`specialArgs`** | Module arguments injected at the flake level: `inputs`, `cala-m-os`, `initialInstallMode` |
| **`initialInstallMode`** | Boolean from `INITIAL_INSTALL_MODE` env var; selects the minimal first-pass install config. See [[ISO & Installer|ISO-Installer]] |
| **`calamoose.enableSecrets`** | Per-host option (in the `calamoose.*` namespace) selecting the secrets backend: `"offline"` / `true` = agenix (the default), `"online"` = Proton Pass (broadcast, ai, tci-cloud), `false` = no secrets (for example cala-web and broadcast-proxy). See [[Secrets & Security|Secrets-and-Security]] |
| **agenix** | Age-based secret manager, the offline (default) secret backend; secrets encrypted to Yubikey recipients. See [[Secrets & Security|Secrets-and-Security]] |
| **`/run/agenix`** | Where decrypted secrets land on an agenix host |
| **online backend** | Secrets fetched from Proton Pass at run time by antlers' `services.proton-secrets`: a retrying unit at boot (`proton-secrets-fetch.service`), the activation at every switch, optionally a sealed cache restored before services start. See [[Secrets & Security|Secrets-and-Security]] |
| **`/run/proton-secrets`** | Where fetched secrets land on an online host (a ramfs generation; `/run/proton-secrets.status` says how the last fetch went) |
| **PAT** | Proton Pass Personal Access Token. On an online host, `/var/lib/proton-pass-cli/pat` is what the fetch logs in from; it expires (one year at most). On install media it fetches the GitHub token. See [[ISO & Installer|ISO-Installer]] |
| **`proton-secrets`** | The CLI on online hosts: `doctor` (diagnose), `repair` (re-create the session from the PAT), `refresh` (fetch now), `login`, `status`, `resolve` |
| **`/run/hostsecrets`** | Where a MicroVM guest sees the host's `/run/agenix` (read-only virtiofs) |
| **broadcast proxy** | The host `broadcast-proxy`: the public sign-in gateway (`https://stream.thecompany.inc/`) in front of `broadcast`'s mailroom dashboard. Caddy and `mailroom-proxyd`; accounts exist only through `sudo mailroom-proxy user …` on that box, and an account is a full operator of the stream (managing plugins and the OBS desktop take an admin account). See [[Hosts|Hosts]] and [[Networking|Networking]] |
| **broadcast tunnel** | The WireGuard link `wg-mailroom` (`10.3.10.0/30`) between the broadcast proxy and `broadcast`, which `broadcast` dials; fenced so that only tcp 8740 and remote feeds (`8890/udp`, `1936/tcp`) cross it (`modules/mailroom-tunnel`). See [[Networking|Networking]] |
| **proxy token / upstream token** | The one credential mailroomd takes from the broadcast proxy: generated on `broadcast` (`sudo mailroom-ctl proxy-token` prints it) and copied once to the proxy (`sudo mailroom-proxy upstream-token` stores it). In no vault. See [[Secrets & Security|Secrets-and-Security]] |
| **mailroom plugin** | A small server beside mailroom on `broadcast` that is installed, configured, started and updated on the dashboard, with no rebuild (Multichat, Chat Cards, Cobblemon Overlay; the list is the `mailroomPlugins` output of antlers). `calamoose.mailroom.plugins.replaceStatic` moves a static service to its plugin. See [[Common Tasks|Common-Tasks]] |
| **MicroVM** | The only VM type used (microvm.nix/QEMU). See [[MicroVMs|MicroVMs]] |
| **`cala-vm-manager`** | The service that turns a declarative `vms` set into MicroVM guests |
| **`hostOverride`** | A guest field: build the VM from a different host config than its name |
| **macvtap** | The bridged interface type guests use to appear on the LAN |
| **disko** | Declarative disk partitioning; layout lives in each machine's `disko.nix` |
| **stylix** | System-wide theming module |
| **`flash-iso`** | Dev-shell helper: build the ISO and `dd` it to a USB stick |
| **`build-pat-iso`** | Dev-shell helper: build the ISO as a file with a Proton PAT at `/calapat/pat` (cloud custom ISOs) |
| **`non-vm.nix`** | Workstation-only settings (unfree, store auto-optimise, `/etc/nixos` perms, NetworkManager) |
