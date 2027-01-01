# Start and stop the stations over HTTP (antlers' LanServer), from a Stream Deck button, a
# phone, Home Assistant or a browser. All of them are plain GET requests:
#
#   http://10.10.10.17:8081/start            every station of ./stations.nix
#   http://10.10.10.17:8081/stop             shuts them down, the memory is the AI's again
#   http://10.10.10.17:8081/status           "lanstation-1: active", "lanstation-2: inactive"
#   http://10.10.10.17:8081/lanstation-1/start   one station: /start, /stop, /status
#
# A start answers once the station is on its way up. "success":false means it isn't: why is
# in `journalctl -u microvm-pci-devices@lanstation-1` on the server. A stop answers at once, the
# station shuts down by itself after it.
#
# The split screen box, over its serial cable (a USB adapter in one of the board's ports):
#
#   http://10.10.10.17:8081/screen/split     side by side; also single, pip, triple, quad
#   http://10.10.10.17:8081/screen/input/1   the input on a single screen, 1 to 4
#   http://10.10.10.17:8081/screen/audio/1   whose sound, 1 to 4; 0 follows the first window
#
# LanServer has no password and pastes what a POST sends into a shell command, so:
#   - every route is a GET with a fixed command. Never add a POST route here: even one
#     without `data` lets the sender rewrite its command.
#   - it runs as a user of its own, which may start and stop these units, write to a serial
#     port, and nothing else.
#   - only the networks below reach the port. Don't forward it on the router.
{
  inputs,
  lib,
  cala-m-os,
  ...
}: let
  port = 8081;
  networks = [cala-m-os.ip.lab.subnet cala-m-os.ip.studio.subnet];

  stations = lib.attrNames (import ./stations.nix);
  unit = name: "microvm@${name}.service";
  units = lib.concatMapStringsSep " " unit;

  status = names:
    map (name: ''echo "${name}: $(systemctl show -P ActiveState ${unit name})"'') names;

  routes = prefix: names: [
    {
      path = "${prefix}/start";
      command = ["systemctl --no-ask-password start ${units names} 2>&1"] ++ status names;
    }
    {
      path = "${prefix}/stop";
      command = ["systemctl --no-ask-password --no-block stop ${units names} 2>&1"] ++ status names;
    }
    {
      path = "${prefix}/status";
      command = status names;
    }
  ];

  # The words of the old LanServer routes (modules/lanserver), which are the serial
  # commands of an OREI UHD-401MV. The numbers of the modes are from its manual.
  serial = "/dev/ttyUSB0";
  screen = path: words: {
    path = "/screen/${path}";
    command = ["stty -F ${serial} 115200 cs8 -cstopb -parenb && echo -n 's ${words}!' > ${serial}"];
  };
  modes = {
    single = 1;
    pip = 2;
    split = 3;
    triple = 4;
    quad = 5;
  };
  screenRoutes =
    lib.mapAttrsToList (name: n: screen name "multiview ${toString n}") modes
    ++ map (n: screen "input/${toString n}" "in source ${toString n}") (lib.range 1 4)
    ++ map (n: screen "audio/${toString n}" "output audio ${toString n}") (lib.range 0 4);
in {
  imports = [inputs.antlers.nixosModules.lanserver];

  services.lanserver = {
    enable = true;
    inherit port;
    runAsRoot = false;
    localNetworkOnly = true;
    localNetworkSubnets = networks;
    routes = routes "" stations ++ lib.concatMap (name: routes "/${name}" [name]) stations ++ screenRoutes;
  };

  # Its serial cable.
  users.users.lanserver.extraGroups = ["dialout"];

  # What the LanServer user may do on this machine, whole.
  security.polkit.enable = true;
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          subject.user == "lanserver" &&
          ${builtins.toJSON (map unit stations)}.indexOf(action.lookup("unit")) >= 0 &&
          ["start", "stop"].indexOf(action.lookup("verb")) >= 0) {
        return polkit.Result.YES;
      }
    });
  '';
}
