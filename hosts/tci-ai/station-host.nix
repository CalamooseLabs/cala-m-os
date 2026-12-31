# The host's half: keep its drivers off the card, check the addresses before each start.
name: {...}: let
  station = (import ./stations.nix).${name};
in {
  services.cala-vfio.guests.${name} = {inherit (station) gpu usb;};
}
