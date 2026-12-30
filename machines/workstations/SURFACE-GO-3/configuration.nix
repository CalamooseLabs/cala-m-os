##################################
#                                #
#    Microsoft Surface Go 3      #
#                                #
##################################
# 10.5" 1920x1280 touch screen, Intel UHD 615, one USB-C port, charges over USB-C or
# Surface Connect. The stock LTS kernel drives all of it (touch, speakers, Wi-Fi;
# buttons since 5.15, battery since 5.17), so this does not import nixos-hardware's
# microsoft/surface modules: they compile a whole patched kernel, and their Wi-Fi
# firmware option is for the first Surface Go.
#
# Firmware menu (UEFI): hold volume up, press power, let go of volume up at the logo.
# Secure Boot has to be off. Boot from USB: hold volume down, press power.
{
  config,
  pkgs,
  ...
}: {
  imports = [
    # Hardware Config
    ./hardware-configuration.nix
    ./disko.nix
  ];

  # So that holding the power button can be told from pressing it (see the file).
  boot.extraModulePackages = [
    (config.boot.kernelPackages.callPackage ./intel-hid {})
  ];

  # H.264 decoding on the graphics chip.
  hardware.graphics = {
    enable = true;
    extraPackages = [pkgs.intel-media-driver];
  };
  environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";
}
