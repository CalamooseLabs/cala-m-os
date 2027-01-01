# A station's half of the passthrough: its card's driver and the devices themselves.
name: {lib, ...}: let
  station = (import ./stations.nix).${name};
in {
  imports = [(../../machines/modules + "/${station.card}-gpu/configuration.nix")];

  # The power button that ./vms.nix presses to stop the station: logind shuts it down.
  # Named here so that a stop never depends on them having loaded by themselves.
  #
  # amdgpu so that the card is there before the login session starts. Not in the initrd:
  # the RX 9060 failed broadcast's boot there, on this kernel (machines/modules/amd-gpu).
  boot.kernelModules = ["button" "evdev"] ++ lib.optional (station.card == "amd") "amdgpu";

  microvm.devices =
    map (path: {
      bus = "pci";
      inherit path;
    })
    # .1 is the card's HDMI/DisplayPort sound.
    (["${station.gpu}.0" "${station.gpu}.1"] ++ station.usb);
}
