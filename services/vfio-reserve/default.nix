# Keeps the PCI devices that belong to microVM guests away from the host, and refuses to
# start a guest on a wrong address. For a host that uses a graphics card itself while it
# passes others through (hosts/tci-ai); microvm.nix does the passthrough.
#
#   1. At boot, before any driver module can load, every reserved graphics card is marked
#      for vfio-pci (driver_override). The host's NVIDIA/AMD driver never touches it, not
#      even a card of the same model as the host's own. No PCI IDs, no kernel parameters.
#   2. Before a guest starts, its addresses are checked: the GPU has to be a display
#      controller, the USB entries USB controllers, and nothing else may share their IOMMU
#      groups. PCI addresses move when a card changes slots, and without the check a stale
#      one could hand the guest the host's network card or a disk.
#   3. `cala-passthrough` lists what there is to pass through, with addresses.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.cala-vfio;
  gpus = lib.mapAttrsToList (_: g: g.gpu) cfg.guests;
  addresses = lib.concatLists (lib.mapAttrsToList (_: g: [g.gpu] ++ g.usb) cfg.guests);

  reserve = pkgs.writeShellScript "cala-vfio-reserve" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils]}
    for slot in ${lib.escapeShellArgs gpus}; do
      gpu=/sys/bus/pci/devices/$slot.0
      case "$(cat "$gpu/class" 2>/dev/null)" in
        0x03*) ;;
        *)
          echo "$slot: no graphics card there, nothing reserved (sudo cala-passthrough lists them)"
          continue
          ;;
      esac
      # The card and its other functions (the HDMI/DisplayPort sound device).
      for fn in /sys/bus/pci/devices/"$slot".*; do
        echo vfio-pci > "$fn/driver_override"
        echo "reserved $(basename "$fn")"
      done
    done
  '';

  check = name: g:
    pkgs.writeShellScript "cala-vfio-check-${name}" ''
      export PATH=${lib.makeBinPath [pkgs.coreutils]}
      devices=/sys/bus/pci/devices
      bad() {
        echo "${name}: $1. Not starting. 'sudo cala-passthrough' lists the addresses." >&2
        exit 1
      }
      mine=" "
      expect() { # address, class prefix, what it should be
        [ -e "$devices/$1" ] || bad "nothing at $1, expected $3"
        case "$(cat "$devices/$1/class")" in
          "$2"*) ;;
          *) bad "$1 is not $3" ;;
        esac
      }

      expect ${g.gpu}.0 0x03 "a graphics card"
      for fn in "$devices"/${g.gpu}.*; do mine="$mine$(basename "$fn") "; done
      ${lib.concatMapStrings (u: ''
          expect ${u} 0x0c03 "a USB controller"
          mine="''${mine}${u} "
        '')
        g.usb}
      for dev in $mine; do
        [ -e "$devices/$dev/iommu_group" ] || bad "$dev has no IOMMU group (turn IOMMU on in the BIOS)"
        for peer in "$devices/$dev"/iommu_group/devices/*; do
          peer=$(basename "$peer")
          case "$mine" in *" $peer "*) continue ;; esac
          case "$(cat "$devices/$peer/class")" in
            0x0604*) ;; # a PCI bridge stays with the host
            *) bad "$dev can't be passed on alone, it shares an IOMMU group with $peer" ;;
          esac
        done
      done
    '';

  list = pkgs.writeShellApplication {
    name = "cala-passthrough";
    runtimeInputs = [pkgs.coreutils pkgs.pciutils];
    text = ''
      devices=/sys/bus/pci/devices
      for path in "$devices"/*; do
        dev=$(basename "$path")
        case "$(cat "$path/class")" in
          0x03*) kind="graphics" ;;
          0x0c03*) kind="usb     " ;;
          *) continue ;;
        esac
        driver="no driver"
        if [ -e "$path/driver" ]; then driver=$(basename "$(readlink "$path/driver")"); fi
        others=""
        if [ -e "$path/iommu_group" ]; then
          for peer in "$path"/iommu_group/devices/*; do
            peer=$(basename "$peer")
            # Its own other functions and PCI bridges don't count.
            if [ "''${peer%.*}" = "''${dev%.*}" ] && [ "$kind" = graphics ]; then continue; fi
            if [ "$peer" = "$dev" ]; then continue; fi
            case "$(cat "$devices/$peer/class")" in 0x0604*) continue ;; esac
            others="$others $peer"
          done
          share="can be passed on"
          if [ -n "$others" ]; then share="NO: shares its IOMMU group with$others"; fi
        else
          share="NO: IOMMU is off"
        fi
        echo "$kind  $dev  $(lspci -s "$dev" | cut -d' ' -f2- | cut -d: -f2- | sed 's/^ *//')"
        echo "          $share  [$driver]"
      done
    '';
  };
in {
  options.services.cala-vfio.guests = lib.mkOption {
    default = {};
    description = "Host PCI devices that belong to microVM guests, by guest name.";
    type = lib.types.attrsOf (lib.types.submodule {
      options = {
        gpu = lib.mkOption {
          type = lib.types.strMatching "[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}";
          example = "0000:85:00";
          description = "The graphics card's address without the function (all functions go along).";
        };
        usb = lib.mkOption {
          type = lib.types.listOf (lib.types.strMatching "[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\\.[0-7]");
          default = [];
          example = ["0000:46:00.0"];
          description = "USB controllers, full addresses. Everything plugged into them is the guest's.";
        };
      };
    });
  };

  config = lib.mkIf (cfg.guests != {}) {
    assertions = [
      {
        assertion = lib.allUnique addresses;
        message = "services.cala-vfio: one device is given to two guests (${lib.concatStringsSep ", " addresses}).";
      }
    ];

    environment.systemPackages = [list];

    # The card's driver module loads either from systemd-modules-load (boot.kernelModules)
    # or from udev's coldplug; this has to be done before both.
    systemd.services =
      {
        cala-vfio-reserve = {
          description = "Keep the guests' graphics cards away from the host's drivers";
          wantedBy = ["sysinit.target"];
          before = ["systemd-modules-load.service" "systemd-udev-trigger.service" "sysinit.target" "shutdown.target"];
          conflicts = ["shutdown.target"];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = reserve;
          };
        };
      }
      // lib.mapAttrs' (name: g:
        lib.nameValuePair "microvm-pci-devices@${name}" {
          serviceConfig.ExecStartPre = check name g;
        })
      cfg.guests;
  };
}
