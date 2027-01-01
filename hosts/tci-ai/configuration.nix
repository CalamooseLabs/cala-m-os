##################################
#                                #
#      TCI 2 AI server + two     #
#          LAN stations          #
#                                #
##################################
# The Threadripper, three jobs in one box:
#
#   the server itself   the RTX 5090 and the language model that decides what TCI 2's
#                       townspeople do and say (./ai.nix)
#   lanstation-1        a microVM with the RX 9060 XT and its own USB ports. It boots
#                       straight into Steam Big Picture
#   lanstation-2        the same with a W7600 PRO. Both pictures into the split screen
#                       box = four players
#
# The two microVMs are off until you want to play:
#   http://10.10.10.17:8081/start                 both on
#   http://10.10.10.17:8081/lanstation-1/start    one
#   http://10.10.10.17:8081/stop                  both off      (./control.nix)
#
# The 5090 is NOT in a microVM on purpose. RTX 50 cards have a firmware fault that can hang
# them when their VM shuts down, and the host with them (the Linux PCI list, April 2026,
# "PCI: Avoid FLR for NVIDIA 5090 GPU"; no confirmed fix when this was written). As the
# host's own card it is never reset, and rebuilding a station never touches the AI.
#
# Who gets what, of 24 cores (48 threads), 64 GB and two 1 TB drives:
#   station   8 threads and 16 GB each (machines/vms/Large), its 200 GB system image on the
#             OS drive, and a folder of its own on the games drive.
#             The threads and the memory only while it runs.
#   AI        the 5090 and everything else: all 48 threads and 64 GB with the stations off,
#             at least 32 and about 32 GB with both on. The model lives in the 5090's own
#             memory, so it keeps answering while you play.
#
# ── Before the install ───────────────────────────────────────────────────────────────
# Broadcast runs in this box until its 990 EVO Plus and its RTX PRO 4000 have moved out and
# a rehearsal in the new box has passed. The install wipes the 9100 PRO, and formats the
# Sabrent when you say so: together those two are broadcast's /recordings.
#   - In the box: the 5090 (top slot), the RX 9060 XT, one W7600, the four-port USB card.
#     The 9060 XT needs an 8-pin power cable of its own. If it is the RX 9060 that broadcast
#     has in here today, it stays, and only the JetKVM's cable moves (below).
#   - BIOS: IOMMU enabled, SVM enabled, Above 4G Decoding on, Secure Boot off.
#   - The 9060 XT's HDMI goes straight to the split screen box. The W7600 has DisplayPort
#     only: it needs a DisplayPort to HDMI adapter.
#   - JetKVM on the 5090's HDMI, not on the 9060 XT: that card is the station's. Keyboard and
#     JetKVM USB in the board's own ports: the USB card's belong to the stations.
#   - On the router keep 10.10.10.17, .42 and .43 out of the DHCP range.
#
# ── Install ──────────────────────────────────────────────────────────────────────────
#   1. Boot the installer stick. Release the old recordings array first:
#        sudo mdadm --stop --scan
#   2. sudo install-cala-m-os tci-ai
#      It asks about the Sabrent ("games"): W to format it, once. A later reinstall keeps
#      it (K). It then builds the model server for the 5090, which takes a while.
#   3. Reboot. The first start of the model server downloads 22 GB:
#        journalctl -fu llama-cpp
#
# ── Check, once ──────────────────────────────────────────────────────────────────────
#   nvidia-smi                       the 5090, with llama-server holding about 25 GB
#   curl localhost:8080/health       {"status":"ok"}
#   sudo cala-passthrough            every graphics card and USB controller with its
#                                    address. Put today's in ./stations.nix if they differ,
#                                    then: sudo nixos-rebuild switch --flake .#tci-ai
#   curl localhost:8081/start        both "active", and Steam on both halves of the TV
#   curl localhost:8081/stop         both "inactive" within a minute (curl .../status)
#   journalctl -u microvm-pci-devices@lanstation-1    says why, when a station doesn't start
#   On each station, once: sign in to Steam. After that it opens in Big Picture by itself.
#   ip link                          the cable is in eno2 (the name below)
# Then start and stop the stations a few times while the model answers a request: an AMD
# card that hangs when its guest stops needs the whole box restarted. Both ran well in the
# old setup, but others report it, for the 9060 XT's generation too.
{
  lib,
  cala-m-os,
  initialInstallMode,
  ...
}: let
  import_users = ["server"];

  machine_type = "Workstation";
  machine_uuid = "TRX50-AI";

  uplink = "eno2";
in {
  calamoose.version = "0.1.0-alpha";
  # Holds no secret: SSH takes the keys of the server profile, the model API has none.
  calamoose.enableSecrets = false;

  imports =
    [
      (import ../_core/default.nix {
        users_list = import_users;
        machine_type = machine_type;
        machine_uuid = machine_uuid;
        extra_user_modules = {};
      })
    ]
    ++ lib.optionals (!initialInstallMode) [
      ./ai.nix
      ./vms.nix
    ];

  networking.hostName = "tci-ai";

  # Headless: the 5090's screen is a console for the JetKVM, with a boot menu to pick an
  # older generation from.
  services.greetd.enable = lib.mkForce false;
  boot.loader.timeout = 3;

  # The stations' passthrough. AMD's IOMMU is on by default, `pt` keeps it out of the way
  # of the host's own devices.
  boot.kernelParams = ["iommu=pt"];

  # One cable for the server and the stations. The server can't reach its own guests over
  # it (macvtap); everything else on the network can.
  networking.networkmanager.enable = lib.mkForce false;
  networking = {
    useDHCP = false;
    interfaces.${uplink}.ipv4.addresses = [
      {
        address = cala-m-os.ip.lab.tci-ai;
        prefixLength = cala-m-os.ip.lab.prefixLength;
      }
    ];
    defaultGateway = {
      address = cala-m-os.ip.lab.gateway;
      interface = uplink;
    };
    nameservers = [cala-m-os.ip.lab.gateway];
  };
}
