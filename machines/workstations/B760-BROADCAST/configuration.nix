##################################
#                                #
#      ASUS PRIME B760-PLUS      #
#   RTX Pro 4000 Blackwell SFF   #
#        (the broadcast box)     #
#                                #
##################################
#
# The old homelab server, which took over from the Threadripper (TRX50-SAGE)
# as `broadcast` with a fresh install. Only its NVIDIA card came across from
# there. Three NVMe drives: one to boot from, two for recordings (disko.nix).
#
# It has a directory of its own beside B760-PLUS, the same board (and most
# likely the same PC), because that one is written for lanstation: another disk
# layout, an unpinned disk and an RTX 5090.
#
# The console (the JetKVM) is on the board's own video output: the CPU has
# integrated graphics (UHD 770), and its driver loads by itself. Don't add a
# second NVIDIA card: mailroom then wants to be told which one is OBS's
# (services.mailroom.obs.gpu.pciBusId).
#
# Two network ports: a 10 Gb ConnectX-3 (the one in use) and the board's own
# 2.5 Gb. Neither is named anywhere: NetworkManager asks for an address on
# whichever has a cable. The router's reservation for broadcast's address
# belongs to the 10 Gb card.
{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
    ../../modules/nvidia-gpu/configuration.nix # RTX PRO 4000 Blackwell
  ];

  # NixOS owns all three drives in disko.nix, each pinned by id, so the
  # installer may wipe them unattended. It touches no other drive.
  calamoose.install.wipeAllDisks = true;

  boot.kernelPackages = pkgs.linuxPackages_latest;
}
