# One guest per entry of ./stations.nix.
{
  lib,
  pkgs,
  ...
}: let
  stations = import ./stations.nix;

  vms =
    lib.mapAttrs (name: station: {
      autostart = false; # ./control.nix starts them
      hostOverride = station.host or null;
      devices = [name];
      storage = 200; # GBs, sparse
      # Its own store on disk, not the server's shared in: what the 2025 stations ran with.
      shareStore = false;
      storeOnDisk = true;
      shares = [
        {
          # A folder of its own per station: two Steams must not write one library.
          proto = "virtiofs";
          tag = "games";
          source = "/games/${name}";
          mountPoint = "/mnt/games";
        }
      ];
    })
    stations;

  # Stopping a station: press its power button, then wait until it has shut down.
  # microvm.nix's own stop types Ctrl+Alt+Del, which a desktop on the screen swallows, and
  # doesn't wait: systemd would cut the station's power half a second later, mid-game.
  powerButton = name:
    pkgs.writeShellScript "station-stop-${name}" ''
      export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.socat]}
      if [ -S ${name}.sock ]; then
        printf '%s\n' '{"execute":"qmp_capabilities"}' '{"execute":"system_powerdown"}' |
          socat -t 2 STDIO UNIX:${name}.sock,shut-none >/dev/null
      fi
      while [ -n "$MAINPID" ] && [ -e "/proc/$MAINPID" ]; do sleep 0.5; done
    '';
in {
  imports =
    [
      ./control.nix
      ../../services/vm-manager
      ../../services/vfio-reserve
    ]
    ++ (import ../../services/vm-manager/host-imports.nix {
      devicePath = ./devices;
      inherit vms;
    });

  services.cala-vm-manager = {
    enable = true;
    devicePath = ./devices;
    networkInterface = "eno2";
    inherit vms;
  };

  systemd.services =
    {
      # Made after /games is mounted (or on the OS drive when the games drive is missing:
      # the station still starts, with an empty library).
      station-games = {
        description = "Games folder of each station";
        after = ["games.mount"];
        before = map (name: "microvm-virtiofsd@${name}.service") (lib.attrNames stations);
        requiredBy = map (name: "microvm-virtiofsd@${name}.service") (lib.attrNames stations);
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = lib.concatMapStrings (name: ''
          mkdir -p /games/${name}
          # hub (uid 1000) in the guest owns its library.
          chown 1000:100 /games/${name}
        '') (lib.attrNames stations);
      };
    }
    // lib.mapAttrs' (name: _:
      lib.nameValuePair "microvm@${name}" {
        overrideStrategy = "asDropin";
        serviceConfig = {
          # Shut down from Steam's own menu is off, too: not back up after five seconds.
          Restart = lib.mkForce "on-failure";
          # The empty one takes microvm.nix's own stop out.
          ExecStop = lib.mkForce ["" (powerButton name)];
          TimeoutStopSec = 120;
        };
      })
    stations;
}
