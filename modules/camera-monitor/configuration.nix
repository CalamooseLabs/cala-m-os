# camera-monitor — turns a touch-screen machine into a camera monitor and nothing else.
#
# It boots into a checklist of the UniFi Protect cameras, then shows the ticked ones side
# by side and plays all of their sound. A press of the power button turns the screen off
# and leaves the sound on; holding it for a second asks whether to turn the machine off.
#
#   greetd → cage → camera-monitor (./app/camera_monitor.py) → Chromium (./app/index.html)
#                         │                                        │
#          buttons, battery, panel light,            pictures and sound, straight from
#          volume, alarm, power off                  the camera wall service
#
# Cameras come from the camera wall that already runs on the homelab's `security` guest
# (services.unifi-protect-monitor, modules/unifi-protect-monitor). It holds the UniFi API
# key; this machine holds no secret and never talks to the console. So the homelab has to
# be up, and this machine's network has to reach that guest on tcp 8460.
#
# When something fails it says so on the screen AND with a sound, and lights a dark screen
# to do it: a camera without moving pictures or without decoded sound for `alarmAfter`
# seconds, a lost network, server or console, a missing speaker, a page that stopped, a
# battery at 15% and falling. It keeps trying and goes quiet once all is well.
#
# On the machine: `journalctl -t greetd -t camera-monitor -b` for what it did, and
# `sudo evtest` on "Intel HID 5 button array" to see the power button's press and release.
{
  config,
  lib,
  pkgs,
  cala-m-os,
  ...
}: let
  cfg = config.calamoose.cameraMonitor;
  user = cala-m-os.globals.defaultUser;
  package = pkgs.callPackage ./package.nix {};

  session = pkgs.writeShellScript "camera-monitor-session" ''
    export CAMERA_MONITOR_SERVER=${lib.escapeShellArg cfg.server}
    export CAMERA_MONITOR_QUALITY=${cfg.quality}
    export CAMERA_MONITOR_ALARM_AFTER=${toString cfg.alarmAfter}
    export CAMERA_MONITOR_SCALE=${toString cfg.scale}
    # -s: Ctrl+Alt+F2 still reaches a login when a keyboard is attached.
    exec ${lib.getExe pkgs.cage} -s -- ${lib.getExe package} \
      > >(exec ${config.systemd.package}/bin/systemd-cat -t camera-monitor) 2>&1
  '';
in {
  options.calamoose.cameraMonitor = {
    server = lib.mkOption {
      type = lib.types.str;
      default = "http://${cala-m-os.ip.lab.security}:8460";
      defaultText = lib.literalExpression ''"http://''${cala-m-os.ip.lab.security}:8460"'';
      description = "The camera wall service (services.unifi-protect-monitor) to take cameras from.";
    };
    quality = lib.mkOption {
      type = lib.types.enum ["high" "medium" "low"];
      default = "medium";
      description = "Which of each camera's streams to play. Every shown camera is decoded on this machine.";
    };
    alarmAfter = lib.mkOption {
      type = lib.types.ints.between 5 600;
      default = 20;
      description = "Seconds without picture or sound from a camera before the alarm sounds.";
    };
    scale = lib.mkOption {
      type = lib.types.numbers.between 1 4;
      default = 1;
      example = 1.5;
      description = "How much larger to draw everything, for a small screen with many pixels.";
    };
  };

  config = {
    services.greetd.settings.default_session.command = "${session}";
    # However the session ended, bring it back, and never give up on it.
    systemd.services.greetd = {
      startLimitIntervalSec = 0;
      serviceConfig = {
        Restart = lib.mkForce "always";
        RestartSec = 1;
      };
    };

    # The buttons are read from evdev, and the panel's light is a sysfs file.
    users.users.${user}.extraGroups = ["input" "video"];
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="backlight", RUN+="${pkgs.coreutils}/bin/chgrp video /sys$devpath/bl_power", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys$devpath/bl_power"
    '';

    # /run: what is being watched, kept across a crash but asked again after a reboot.
    # /var/lib: which cameras were ticked last time.
    systemd.tmpfiles.settings."10-camera-monitor" = {
      "/run/camera-monitor".d = {
        inherit user;
        group = "users";
        mode = "0700";
      };
      "/var/lib/camera-monitor".d = {
        inherit user;
        group = "users";
        mode = "0700";
      };
    };

    # The program answers the power button itself, and nothing may put this machine to
    # sleep: sleeping is silence.
    services.logind.settings.Login = {
      HandlePowerKey = "ignore";
      HandlePowerKeyLongPress = "ignore";
      HandleSuspendKey = "ignore";
      HandleHibernateKey = "ignore";
      HandleLidSwitch = "ignore";
      HandleLidSwitchExternalPower = "ignore";
      HandleLidSwitchDocked = "ignore";
      IdleAction = "ignore";
    };
    systemd.sleep.settings.Sleep = {
      AllowSuspend = "no";
      AllowHibernation = "no";
      AllowHybridSleep = "no";
      AllowSuspendThenHibernate = "no";
    };

    # Wi-Fi power saving trades away exactly the steadiness a live stream needs.
    networking.networkmanager.wifi.powersave = false;

    # Cameras and alarm through one speaker, mixed by PipeWire.
    services.pulseaudio.enable = false;
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
      wireplumber.enable = true;
    };

    hardware.graphics.enable = true;
    fonts.packages = [pkgs.inter];
    environment.systemPackages = [pkgs.evtest];
  };
}
