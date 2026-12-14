##################################
#                                #
#         Homelab Server         #
#                                #
#     Used for the Following:    #
#     - Plex Server              #
#     - Torrent Manager          #
#     - *arr Suite               #
#                                #
##################################
{
  lib,
  initialInstallMode,
  cala-m-os,
  ...
}: let
  users = ["server"];

  machine_type = "Workstation";
  machine_uuid = "MS-02";
in {
  calamoose.version = "2.1.0-beta";

  imports =
    [
      (import ../_core/default.nix {
        users_list = users;
        machine_type = machine_type;
        machine_uuid = machine_uuid;
        extra_user_modules = {};
      })
    ]
    ++ lib.optionals (!initialInstallMode) [
      ./vms.nix
      # The host's half of the status dashboard (health checks, traffic stats)
      ./monitoring.nix
    ];

  networking.hostName = "homelab";

  # Keep the boot menu reachable over the KVM: after a reinstall or a bad
  # generation this is the only way to pick an older generation without a
  # trip to the box (core defaults to 0 = boot straight through).
  boot.loader.timeout = 3;

  networking.networkmanager.enable = lib.mkForce false;

  networking = {
    # Host management traffic lives on the 2.5GbE port (eno2), shared with the
    # torrent VM. eno1 (10GbE) is reserved for the media VM's macvtap bridge.
    interfaces.eno2 = {
      ipv4.addresses = [
        {
          address = cala-m-os.ip.lab.homelab;
          prefixLength = cala-m-os.ip.lab.prefixLength;
        }
      ];
    };
    # eno1 carries no host IP; bring the link up but suppress DHCP so the host
    # doesn't grab a stray lease on 10.10.10.0/26 that would collide with eno2.
    # The media VM's macvtap parent needs this interface up.
    interfaces.eno1.useDHCP = false;
    # No DHCP client at all: every host address is static, and with the
    # hardware default (useDHCP = true) dhcpcd would also solicit leases on the
    # guests' vm-* macvtap links using their MACs.
    useDHCP = false;
    defaultGateway = {
      address = cala-m-os.ip.lab.gateway;
      interface = "eno2";
    };
    nameservers = [cala-m-os.ip.lab.gateway];
  };

  # eno1 is up on the same LAN as eno2 but carries no host address. With Linux's
  # default arp_ignore=0 it would still answer ARP for 10.10.10.15 with ITS MAC
  # ("ARP flux"); a client that learns that MAC sends to eno1, where the reverse-
  # path filter drops it (the route back is eno2). Only answer ARP for addresses
  # on the interface asked: eno1 then never answers. Guests on eno1 are unaffected.
  boot.kernel.sysctl."net.ipv4.conf.eno1.arp_ignore" = 1;

  boot.kernelModules = [
    "vfio"
    "vfio_iommu_type1"
    "vfio_pci"
  ];

  # Enable Intel VT-d explicitly so VFIO can map the B50 into the guest.
  # Passthrough already works on this platform without it, but make it
  # deterministic. Merges with _core's quiet/splash kernelParams.
  boot.kernelParams = ["intel_iommu=on" "iommu=pt"];

  # Only blacklist Intel ARC B50 GPU drivers
  boot.blacklistedKernelModules = [
    "xe"
  ];

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };
}
