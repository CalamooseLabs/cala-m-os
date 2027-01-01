##################################
#                                #
#  ASUS Pro WS TRX50-Sage WiFi   #
#  AMD Ryzen Threadripper 7960X  #
#    64GB ECC DDR5 6000 CL32     #
#   RTX 5090 Founders Edition    #
#   RX 9060 XT + PRO W7600       #
#                                #
##################################
# The same board as TRX50-SAGE (broadcast), once broadcast's boot SSD and RTX PRO 4000
# have moved out. A profile of its own, so broadcast's keeps working until then.
#
# This CPU has no graphics and the board has no video port: the 5090 is the host's
# screen (the JetKVM goes on its HDMI). The other two belong to the guests
# (hosts/tci-ai/stations.nix) and never show the host.
{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
    ../../modules/nvidia-gpu/configuration.nix # RTX 5090 FE
  ];

  # Keep the driver loaded between requests: nothing else holds the card open here.
  hardware.nvidia.nvidiaPersistenced = true;

  # disko owns the OS drive alone (pinned by-id), so the installer may wipe it unasked.
  calamoose.install.wipeAllDisks = true;

  # The games drive is kept out of disko: the installer asks before it touches it, and a
  # reinstall keeps the games.
  calamoose.install.dataDisks = [
    {
      device = "/dev/disk/by-id/nvme-Sabrent_SB-RKT5-1TB_48869585500017";
      label = "games";
      fsType = "xfs";
    }
  ];
  fileSystems."/games" = {
    device = "/dev/disk/by-label/games";
    fsType = "xfs";
    options = ["noatime" "nofail" "x-systemd.device-timeout=30s"];
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;
}
