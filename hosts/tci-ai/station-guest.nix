# A station's half of the passthrough: its card's driver and the devices themselves.
name: {lib, ...}: let
  station = (import ./stations.nix).${name};
in {
  imports = [(../../machines/modules + "/${station.card}-gpu/configuration.nix")];

  # Early KMS, as in lanstation's W7600 guest: the display is up before switch-root.
  boot.initrd.kernelModules = lib.optional (station.card == "amd") "amdgpu";

  # The power button that ./vms.nix presses to stop the station: logind shuts it down.
  # Named here so that a stop never depends on them having loaded by themselves.
  boot.kernelModules = ["button" "evdev"];

  microvm.devices =
    map (path: {
      bus = "pci";
      inherit path;
    })
    # .1 is the card's HDMI/DisplayPort sound.
    (["${station.gpu}.0" "${station.gpu}.1"] ++ station.usb);
}
