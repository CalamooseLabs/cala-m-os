##################################
#                                #
#        Home Theater PC         #
#                                #
##################################
# A guest of tci-ai (hosts/tci-ai/stations.nix gives it its card and USB ports). It opens
# in Steam Big Picture, with Plex beside it: modules/big-picture.
{
  lib,
  pkgs,
  ...
}: let
  import_users = ["gamer"];

  machine_type = "VM";
  machine_uuid = "Large";
in {
  calamoose.version = "0.1.0-alpha";
  # Keyless guest: it has no YubiKey to decrypt with, and needs no secret.
  calamoose.enableSecrets = false;

  imports = [
    # Common Core Config
    (import ../_core/default.nix {
      users_list = import_users;
      machine_type = machine_type;
      machine_uuid = machine_uuid;
      extra_user_modules = {gamer = ["big-picture"];};
    })
  ];

  # Audio Control
  security.rtkit.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };

  microvm = {
    optimize.enable = false;
    balloon = lib.mkForce false;

    # Use VM's own store disk as base
    storeOnDisk = true;

    # Enable writable overlay for building (its volume: `storeOnDisk` in the parent's vms.nix)
    writableStoreOverlay = "/nix/.rw-store";
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;
}
