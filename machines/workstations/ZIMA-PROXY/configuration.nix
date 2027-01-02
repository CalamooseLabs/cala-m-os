##################################
#                                #
#        Zima Board 2 1664       #
#   as the broadcast proxy: a    #
#   normal disk, not ZIMA's      #
#   root in RAM                  #
#                                #
##################################
#
# The same board as ZIMA (hosts `ai` and `ephemeral`), with a directory of its
# own because of the disk: ZIMA's root is a tmpfs that forgets everything at a
# reboot, and broadcast-proxy has to keep what it makes (the accounts, the
# sessions and logs, the upstream token, the tunnel key, the certificate).
#
# Two 2.5 Gb network ports. Neither is named anywhere: NetworkManager asks for
# an address on whichever has the cable.
#
# In the firmware's setup, set the board to power on by itself when the power
# comes back: nobody is next to it to press the button.
{pkgs, ...}: {
  imports = [
    # The board is the same, so its kernel modules are ZIMA's file.
    ../ZIMA/hardware-configuration.nix
    ./disko.nix
  ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Headless: no splash over the console, and the boot menu stays for a moment
  # so that a bad generation can be rolled back with a keyboard and a screen.
  boot.plymouth.enable = false;
  boot.loader.timeout = 3;
}
