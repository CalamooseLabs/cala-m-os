# The stations: one microVM each, with a graphics card and USB controllers of its own.
# Adding, removing or changing one is an edit in this file (a new name also needs a
# directory under devices/, a copy of lanstation-1's with the name changed).
#
# They are off until an HTTP request starts them (./control.nix), so the AI has the whole
# server the rest of the time.
#
#   card  "amd", "nvidia" or "intel": which driver the guest loads. The RX 9060 XT and the
#         W7600 PRO are both "amd"; the RTX 4060 would be `card = "nvidia";`. Then the new
#         address below, if it moved.
#   gpu   the slot's PCI address, without the ".0".
#   usb   USB controllers, whole: whatever is plugged into their ports is the station's.
#         The four-port PCIe card has one controller per port.
#   host  the guest's configuration under hosts/, when it isn't the station's name.
#
# The addresses are the last ones of the old Lanstation 1 to 4 setup, which ran the 5090,
# the 9060 XT (then in Lanstation 2), both W7600s and the USB card in this same board
# (hosts/lanstation-multi before commit bd59e80). They follow the slot, and can shift when
# any card is added or taken out: `sudo cala-passthrough` prints today's. A wrong one can't
# do harm, the station just doesn't start (services/vfio-reserve).
{
  lanstation-1 = {
    card = "amd"; # Radeon RX 9060 XT, the faster of the two
    gpu = "0000:43:00";
    usb = ["0000:46:00.0" "0000:47:00.0"];
    host = "lanstation-vm";
  };

  lanstation-2 = {
    card = "amd"; # Radeon PRO W7600
    gpu = "0000:88:00";
    usb = ["0000:48:00.0" "0000:49:00.0"];
    host = "lanstation-vm";
  };
}
