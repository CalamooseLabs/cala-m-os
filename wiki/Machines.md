# Machines (Hardware Layer)

The `machines/` tree owns everything hardware-specific so that [[Hosts|Hosts]] can stay hardware-agnostic. A host names a `machine_uuid` and `machine_type`; `_core` resolves it to a directory:

```nix
isVM = machine_type == "VM" || machine_type == "vm";
machine_root = ../../machines + (if isVM then "/vms" else "/workstations");
machine_path = machine_root + "/${machine_uuid}";
```

Each machine directory contributes a **system layer** (`configuration.nix`, imported into the host) and a **home layer** (`home.nix`, injected as a home-manager shared module for every user).

```mermaid
flowchart TD
  H["host: machine_type + machine_uuid"] --> R{"VM?"}
  R -->|no| W["machines/workstations/&lt;UUID&gt;"]
  R -->|yes| V["machines/vms/&lt;size&gt;"]
  W --> WC["configuration.nix → host imports"]
  W --> WH["home.nix → HM sharedModule"]
  W --> HW["machines/modules/* (GPU, CPU)"]
  V --> VC["microvm cores/mem preset"]
```

---

## Workstations

`machines/workstations/<UUID>/` — physical hardware. Every directory carries: `configuration.nix`, `disko.nix`, `hardware-configuration.nix`, `home.nix`. Some add a per-machine `modules/hyprland/` override.

| UUID          | Hardware                                                          | GPU module | CPU module | nixos-hardware                          | hyprland override |
| ------------- | ----------------------------------------------------------------- | ---------- | ---------- | --------------------------------------- | ----------------- |
| `A520M-ITX`   | ASRock A520M-ITX, Ryzen 5 5600, RTX 4070 Ti                       | —          | —          | —                                       | no                |
| `B760-PLUS`   | RTX 5090 FE box (used by `lanstation`)                            | nvidia-gpu | —          | —                                       | no                |
| `B760-BROADCAST` | ASUS Prime B760-PLUS + RTX PRO 4000 Blackwell SFF, the old homelab server (`broadcast`); the console is on the board's own video output | nvidia-gpu | — | — | no |
| `B850-MAX`    | MSI B850, Ryzen 9800X3D, RTX 5090                                 | nvidia-gpu | amd-cpu    | —                                       | **yes**           |
| `FW13-11XXP`  | Framework 13, 11th-gen Intel                                      | —          | —          | `framework-11th-gen-intel`              | **yes**           |
| `FW13-12XXP`  | Framework 13, 12th-gen Intel                                      | —          | —          | `framework-12th-gen-intel`              | **yes**           |
| `FW16-AMD-AI` | Framework 16 AMD + NVIDIA 5070                                    | nvidia-gpu | —          | `framework-16-amd-ai-300-series-nvidia` | **yes**           |
| `HETZNER-CPX` | Hetzner Cloud CPX (AMD EPYC KVM guest, x86_64; `cala-web`, on a CPX02) | —          | —          | — (hetzner-cloud module)                | no                |
| `HETZNER-CLOUD` | Hetzner Cloud CCX (AMD KVM guest, x86; `tci-cloud`)             | —          | —          | — (hetzner-cloud module)                | no                |
| `MS-01`       | Minisforum MS-01                                                  | —          | —          | —                                       | no                |
| `MS-02`       | Minisforum MS-02 + RTX Pro 4000                                   | nvidia-gpu | —          | —                                       | no                |
| `SURFACE-GO-3` | Microsoft Surface Go 3 (`camera-monitor`): 10.5" touch, UHD 615 | —     | —          | — (its Surface modules compile a whole kernel) | no                |
| `TCI-LOCAL`   | The Cobblemon Initiative LAN box (`tci-private`)                   | —          | —          | —                                       | no                |
| `TRX50-AI`    | ASUS Pro WS TRX50-Sage, Threadripper 7960X, RTX 5090 + RX 9060 XT + W7600 PRO (`tci-ai`; the board of `TRX50-SAGE` with other drives and cards) | nvidia-gpu | — | — | no                |
| `TRX50-SAGE`  | ASUS Pro WS TRX50-Sage, Threadripper 7960X, RTX PRO 4000 Blackwell + RX 9060 (`broadcast` until it moved to `B760-BROADCAST`; no host uses it now) | nvidia-gpu, amd-gpu | — | —                         | no                |
| `ZIMA`        | Zima Board 2, root in RAM (`ai`, `ephemeral`)                     | —          | —          | —                                       | no                |
| `ZIMA-PROXY`  | Zima Board 2 1664 with an ext4 root that stays (`broadcast-proxy`) | —          | —          | —                                       | no                |

Most pin `boot.kernelPackages = pkgs.linuxPackages_latest` (the two FW13 Intel laptops rely on their nixos-hardware modules instead).

### Example: PRIME offload (`B850-MAX`)

```nix
imports = [ ./hardware-configuration.nix ./disko.nix
            ../../modules/nvidia-gpu/configuration.nix
            ../../modules/amd-cpu/configuration.nix ];
hardware.nvidia.prime = {
  offload.enable = true;
  nvidiaBusId = "PCI:001:0:0";
  amdgpuBusId  = "PCI:014:0:0";
};
```

The reusable `nvidia-gpu` module installs the driver; the **bus IDs stay in the machine file** because they're hardware-specific. This is the project's recurring pattern: generic module + hardware-local override.

### Example: two GPUs, one job each (`TRX50-SAGE`)

```nix
imports = [ ./hardware-configuration.nix ./disko.nix
            ../../modules/nvidia-gpu/configuration.nix   # RTX PRO 4000 Blackwell
            ../../modules/amd-gpu/configuration.nix ];   # RX 9060: the console (the KVM is plugged into it)
calamoose.install.wipeAllDisks = true;                   # NixOS owns all three NVMe drives
boot.kernelPackages = pkgs.linuxPackages_latest;
```

The machine file only imports the shared GPU modules. What `broadcast` needs of the NVIDIA card beyond them — `nvidiaPersistenced`, no `videoAcceleration`, no `nvidiaSettings`, no 32-bit GL, as mailroom's GPU guide asks — is set in the **host** file, so the shared module stays as the other NVIDIA machines use it.

### disko layouts

- **B850-MAX / FW16-AMD-AI** — single NVMe, GPT: 500M ESP (vfat `/boot`) · ext4 `/` (`end = "-70G"`) · 10M random-encrypted swap · remaining swap (hibernation `resumeDevice = true`).
- **B760-BROADCAST** — three disks, each pinned by `/dev/disk/by-id`, in the layout of TRX50-SAGE: a 500 GB boot drive, and two 1 TB drives as the RAID 0 xfs `recordings` array.
- **TRX50-SAGE** — three disks, each pinned by `/dev/disk/by-id`: the boot drive (1G ESP + ext4 `/`); two more, each an mdraid member → **RAID 0 xfs `recordings`** at `/recordings` (`noatime,nodiratime,nofail`, 30 s device timeout), the scratch array for mailroom's ISO recordings while `broadcast` ran there. `nofail` keeps a missing member from blocking the boot.

### Per-machine module overrides

Four workstations carry `modules/hyprland/` to target hardware-specific displays the generic [[hyprland module|Modules]] can't know:

- `B850-MAX` — single 4K@119.88 monitor + audio keybinds.
- `FW16-AMD-AI` — internal `eDP-2 2560x1600@165`, external MSI OLED, brightness keys, lid-switch lock/disable. Its `home.nix` also sets `geforceNow.gpuType = "nvidia"`.

The machine's `home.nix` imports the override (`./modules/hyprland/home.nix`).

---

## Hardware modules (`machines/modules/`)

Imported by **workstation `configuration.nix` files**, not by hosts. All of them are system-only (`home.nix` is an empty stub).

| Module       | Enables                                                                                                                                                                                                                                    |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `nvidia-gpu` | `hardware.graphics` (+32-bit), `hardware.nvidia` (open kernel module, modesetting, stable driver, `nvidiaSettings`), `videoDrivers=["nvidia"]`, nvidia kernel modules, `nvidia-drm.modeset=1`. **PRIME is _not_ here** — it's per-machine. |
| `amd-gpu`    | `hardware.graphics` (+32-bit), `videoDrivers=["amdgpu"]`, redistributable firmware, stable `/dev/dri/amd-card` / `amd-render` udev symlinks. `amdgpu` is deliberately **not** forced into the initrd (no early KMS) |
| `intel-gpu`  | `intel-media-driver`, `intel-compute-runtime`, `intel-gpu-tools`                                                                                                                                                                           |
| `amd-cpu`    | Blacklists `k10temp`, loads `zenpower` for better Zen sensors (only `B850-MAX` uses it)                                                                                                                                                    |
| `hetzner-cloud` | Hetzner Cloud guest: `qemu-guest` profile; systemd-networkd for Hetzner's routed (Layer 3) network — IPv4 over DHCP until `calamoose.hetznerCloud.ipv4Address` pins a static /32 with the on-link gateway `172.31.1.1`; IPv6 only via `ipv6Address` (Hetzner configures IPv6 statically; no router advertisements are documented or observed; gateway `fe80::1`); Hetzner's resolvers + systemd-resolved; QEMU guest agent for the Console's password reset; visible boot menu, no Plymouth (web console). Used by `HETZNER-CLOUD` (`tci-cloud`) and `HETZNER-CPX` (`cala-web`, `broadcast-proxy`); the hosts set the addresses. |

---

## VM presets (`machines/vms/`)

`_core/configuration.nix` is a curried function `{cores, memory}: {…}: {…}` that imports `inputs.microvm.nixosModules.microvm` and sets:

```nix
microvm = {
  vcpu = cores;
  mem  = 1024 * memory;          # memory is in GiB
  balloon = lib.mkDefault true;
  hypervisor = lib.mkDefault "qemu";
  graphics.enable = lib.mkDefault false;     # headless
  writableStoreOverlay = lib.mkDefault "/nix/.rw-store";
};
```

The size variants set `cores`/`memory` and import `_core`:

| Size      | vCPU | RAM    |
| --------- | ---- | ------ |
| `X-Small` | 2    | 4 GiB  |
| `Small`   | 4    | 8 GiB  |
| `Medium`  | 6    | 16 GiB |
| `Large`   | 8    | 16 GiB |

(`Medium` and `Large` share 16 GiB; they differ only in vCPU count.)

A host with `machine_type = "VM"` selects one of these as its `machine_uuid`. The full guest-creation flow — passthrough, volumes, networking, secret sharing — is in [[MicroVMs|MicroVMs]].
