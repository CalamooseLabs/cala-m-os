# homelab's half of the status dashboard (the dashboard itself runs in the `monitor`
# guest, hosts/monitor). The host is the only place that sees every packet: its two NICs
# carry all guest traffic, and each guest's macvtap link (vm-<name>) is a host interface
# whose rx/tx counters are that guest's download/upload.
#
#   - services/cala-health (machine "host"): guests running, secrets decrypted, the
#     wildcard certificate, disk space, link state.
#   - Glances (loopback only): live per-interface rates for Homepage's network widgets.
#   - vnstat: traffic totals and history per interface (5-minute 48 h, hourly 4 days,
#     daily 62 days, monthly 25 months); cala-traffic renders graphs + a JSON summary.
#   - Caddy on http://:<trafficPort> serves both, to the monitor guest's address only
#     (firewall + Caddy). The monitor shows the graphs at https://home.<fqdn>/traffic/.
#
# The monitor runs on eno1 on purpose: the host cannot reach guests that hang off its
# own NIC (eno2: torrent, security) through macvtap, but a guest on eno1 reaches the host
# and every guest through the switch.
{
  config,
  lib,
  pkgs,
  cala-m-os,
  ...
}: let
  status = cala-m-os.homelabStatus;
  monitorIp = cala-m-os.ip.lab.monitor;
  trafficDir = "/var/lib/cala-traffic";
  glancesPort = 61208;

  interfaces = ["eno1" "eno2"] ++ map (vm: "vm-${vm}") (lib.attrNames config.services.cala-vm-manager.vms);
  label = i:
    {
      eno1 = "eno1 (10GbE: Plex, monitor)";
      eno2 = "eno2 (2.5GbE: host, torrent, cameras)";
    }
    .${
      i
    }
    or "${lib.removePrefix "vm-" i} VM (rx = its download, tx = its upload)";

  indexHtml = pkgs.writeText "traffic-index.html" ''
    <!doctype html>
    <html><head><meta charset="utf-8"><meta http-equiv="refresh" content="300">
    <title>homelab traffic</title>
    <style>body{font-family:sans-serif;background:#111;color:#ddd;margin:2em}
    h2{margin-top:2em}img{margin:.3em;max-width:100%;vertical-align:top}</style></head>
    <body><h1>homelab network traffic</h1>
    <p>From vnStat on the homelab host, redrawn every 5 minutes. rx = received, tx = sent.
    <a href="summary.json">summary.json</a></p>
    ${lib.concatMapStrings (i: ''
        <h2>${label i}</h2>
        <img src="${i}-summary.png" alt="${i} summary">
        <img src="${i}-hours.png" alt="${i} last 24 hours">
        <img src="${i}-5min.png" alt="${i} 5-minute graph">
        <img src="${i}-days.png" alt="${i} days">
        <img src="${i}-months.png" alt="${i} months">
      '')
      interfaces}
    </body></html>
  '';

  trafficScript = pkgs.writeShellScript "cala-traffic" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.jq config.services.vnstat.package]}
    set -u
    cd ${trafficDir} || exit 1
    # Totals per interface, keyed by name (Homepage's customapi reads paths like
    # eno1.today.rx; vnstat's own interface order is not stable).
    if vnstat --json d 1 > .days.json 2>/dev/null && vnstat --json m 1 > .months.json 2>/dev/null; then
      jq -n --slurpfile d .days.json --slurpfile m .months.json '
        def pick(t): {rx: (t.rx // 0), tx: (t.tx // 0)};
        ($m[0].interfaces | map({key: .name, value: (.traffic.month[-1] // {})}) | from_entries) as $months
        | [$d[0].interfaces[] | {key: .name, value: {
            today: pick(.traffic.day[-1] // {}),
            month: pick($months[.name] // {}),
            total: pick(.traffic.total // {})
          }}]
        | from_entries
        | .generated = (now | floor)' > .summary.json && mv -f .summary.json summary.json
    fi
    rm -f .days.json .months.json
    for i in ${lib.escapeShellArgs interfaces}; do
      vnstati -s  -i "$i" -o "$i-summary.png" 2>/dev/null || true
      vnstati -hg -i "$i" -o "$i-hours.png"   2>/dev/null || true
      vnstati -5g -i "$i" -o "$i-5min.png"    2>/dev/null || true
      vnstati -d  -i "$i" -o "$i-days.png"    2>/dev/null || true
      vnstati -m  -i "$i" -o "$i-months.png"  2>/dev/null || true
    done
    install -m 0644 ${indexHtml} index.html
  '';
in {
  imports = [../../services/cala-health];

  services.cala-health = {
    enable = true;
    machine = "host";
  };

  # ---- traffic history ----
  services.vnstat.enable = true;
  # The vm-* links exist only while their guest runs (and are recreated on every guest
  # start): add any interface that shows up, not just those present when the
  # database was created.
  environment.etc."vnstat.conf".text = ''
    AlwaysAddNewInterfaces 1
  '';
  systemd.services.vnstat.restartTriggers = [config.environment.etc."vnstat.conf".text];

  systemd.services.cala-traffic = {
    description = "Render the homelab traffic graphs and summary";
    after = ["vnstat.service"];
    wants = ["vnstat.service"];
    serviceConfig = {
      Type = "oneshot";
      User = "vnstatd";
      Group = "vnstatd";
      StateDirectory = "cala-traffic";
      StateDirectoryMode = "0755";
      UMask = "0022";
      ExecStart = trafficScript;
    };
  };
  systemd.timers.cala-traffic = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitInactiveSec = "5min";
    };
  };

  # ---- live rates ----
  services.glances = {
    enable = true;
    port = glancesPort;
    # REST API only, on loopback (it is unauthenticated and lists processes); Caddy
    # below hands it to the monitor guest.
    extraArgs = ["--webserver" "--disable-webui" "--bind" "127.0.0.1"];
  };

  # ---- served to the monitor guest only ----
  # services/certs already runs Caddy on this host (for the certificate's group); this
  # adds one plain-HTTP site. The firewall admits the monitor alone; the matcher is a
  # second gate.
  services.caddy.virtualHosts."http://:${toString status.trafficPort}".extraConfig = ''
    @notmonitor not remote_ip ${monitorIp}
    abort @notmonitor
    handle_path /glances/* {
      reverse_proxy 127.0.0.1:${toString glancesPort}
    }
    handle_path /traffic/* {
      root * ${trafficDir}
      file_server
    }
    handle {
      respond 404
    }
  '';

  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p tcp -s ${monitorIp} --dport ${toString status.trafficPort} -j nixos-fw-accept
  '';
  networking.firewall.extraStopCommands = ''
    iptables -D nixos-fw -p tcp -s ${monitorIp} --dport ${toString status.trafficPort} -j nixos-fw-accept 2>/dev/null || true
  '';
}
