##################################
#                                #
#         Camera Monitor         #
#      Microsoft Surface Go 3    #
#                                #
##################################
# A tablet that shows and plays the UniFi cameras you tick at boot. What it does, and
# what it needs from the homelab, is in modules/camera-monitor/configuration.nix.
#
# ── Install (all of it wipes the tablet) ─────────────────────────────────────────────
# Needs a USB-C hub (the tablet has one port), a keyboard and the installer stick.
#   1. Hold volume up and press power for the firmware menu. Security → Secure Boot:
#      off. Boot configuration: allow booting from USB.
#   2. With the tablet off and the stick in, hold volume down and press power.
#   3. In the installer join the Wi-Fi (nmtui), pick `camera-monitor`, and type `yes`
#      when disko names the disk (/dev/nvme0n1; see the machine's disko.nix for 64 GB).
#   4. After the reboot the checklist says there is no Wi-Fi yet: press Ctrl+Alt+F2, log
#      in as hub, run `nmtui`, join the Wi-Fi, press Ctrl+Alt+F1. It is remembered on the
#      tablet; no Wi-Fi password is in this repository. The keyboard can go.
#
# ── Check on the tablet, once ────────────────────────────────────────────────────────
#   - Every camera is on the checklist. If it says that the camera server isn't
#     answering, let the tablet's network reach the `security` guest on tcp 8460.
#   - Press power: dark, and the sound goes on. Press again: the picture is back.
#   - Hold power for a second: it asks. If a quick press asks too, once, and later ones
#     only switch the screen, the firmware doesn't say when the button is let go: then
#     only presses work, and the Power button on the screen asks about turning off.
#     `sudo evtest` on "Intel HID 5 button array" shows it (no value 0 when you let go).
#   - Switch the Wi-Fi access point or a camera off: within half a minute it sounds.
# Holding power for about 20 seconds is the firmware's own forced shutdown. No software
# can ask first or stop it.
#
# ── Update ───────────────────────────────────────────────────────────────────────────
# From devbox: `nixos-rebuild boot --flake .#camera-monitor --target-host hub@<ip> --sudo`
# and restart the tablet. `boot` rather than `switch`: a switch can restart the session.
{
  lib,
  initialInstallMode,
  ...
}: let
  import_users = ["kiosk"];

  machine_type = "Workstation";
  machine_uuid = "SURFACE-GO-3";
in {
  calamoose.version = "0.1.0-alpha";

  # Holds no secret: the UniFi key stays on the homelab, the Wi-Fi password on the tablet.
  calamoose.enableSecrets = false;

  imports =
    [
      # Common Core Config
      (import ../_core/default.nix {
        users_list = import_users;
        machine_type = machine_type;
        machine_uuid = machine_uuid;
        extra_user_modules = {kiosk = ["camera-monitor"];};
      })
    ]
    ++ lib.optional (!initialInstallMode) {
      # 1920x1280 on 10.5 inches.
      calamoose.cameraMonitor.scale = 1.5;
    };

  networking.hostName = "camera-monitor";
}
