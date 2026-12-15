# Health checks for the homelab status dashboard (hosts/monitor).
#
# Each machine (the homelab host and its guests) runs its own checks, because most of
# them need root or local state that nothing else can see: the VPN leak check inside the
# torrent guest's network namespace, Plex's own remote-access state, the NFS mounts, the
# backups on the NAS, failed units. The monitor guest's Gatus polls the results.
#
#   cala-health.timer (every minute) -> cala-health.service (root) runs every check
#     from ./checks/<machine>.nix, each under a timeout, and writes
#     /run/cala-health/status.json.
#   cala-health-http.socket (tcp healthPort, monitor's address only) -> cala-health-http@
#     (an unprivileged one-shot per connection) answers:
#       GET /                -> every check, with its age
#       GET /check/<name>    -> one check; HTTP 200 when it passed and is fresh, else 503
#     A result older than `staleAfter` reads as failed ("stale"), so a hung or dead
#     timer can never leave a green light on the dashboard.
#
# On the box: `sudo cala-health` runs the checks now and prints them.
{
  config,
  lib,
  pkgs,
  cala-m-os,
  ...
}: let
  cfg = config.services.cala-health;
  status = cala-m-os.homelabStatus;
  monitorIp = cala-m-os.ip.lab.monitor;

  checks = import (./checks + "/${cfg.machine}.nix") {inherit config lib pkgs cala-m-os;};
  names = lib.attrNames checks;

  toolPath = lib.makeBinPath (with pkgs; [
    coreutils
    gnugrep
    gnused
    gawk
    findutils
    jq
    curl
    iproute2
    iptables
    util-linux
    procps
    wireguard-tools
    sqlite
    openssl
    getent
    config.systemd.package
  ]);

  checkScript = name: check:
    pkgs.writeShellScript "cala-health-check-${name}" ''
      export PATH=${toolPath}
      set -uo pipefail
      ${check.script}
    '';

  runner = pkgs.writeShellScriptBin "cala-health" ''
    export PATH=${toolPath}
    set -u
    out=/run/cala-health
    install -d -m 0755 "$out"
    tmp="$(mktemp "$out/.status.XXXXXX")"
    : > "$tmp.lines"
    ${lib.concatMapStrings (name: ''
        started=$(date +%s)
        msg="$(timeout ${toString cfg.checkTimeout} ${checkScript name checks.${name}} 2>&1)"
        rc=$?
        [ "$rc" -eq 124 ] && msg="timed out after ${toString cfg.checkTimeout}s''${msg:+: $msg}"
        # The last line a check prints is its message (why it failed, or a detail).
        msg="$(printf '%s\n' "$msg" | sed '/^[[:space:]]*$/d' | tail -n 1 | cut -c1-300)"
        jq -cn --arg name ${lib.escapeShellArg name} \
          --arg description ${lib.escapeShellArg checks.${name}.description} \
          --argjson ok "$([ "$rc" -eq 0 ] && echo true || echo false)" \
          --arg message "$msg" --argjson checked "$started" \
          '{($name): {description: $description, ok: $ok, message: $message, checked: $checked}}' >> "$tmp.lines"
      '')
      names}
    jq -s --arg machine ${lib.escapeShellArg cfg.machine} --argjson generated "$(date +%s)" \
      '{machine: $machine, generated: $generated, checks: (add // {})}' "$tmp.lines" > "$tmp"
    rm -f "$tmp.lines"
    chmod 0644 "$tmp"
    mv -f "$tmp" "$out/status.json"
    if [ -t 1 ]; then
      jq -r '.checks | to_entries[] | "\(if .value.ok then "  ok " else "FAIL " end) \(.key): \(.value.message)"' "$out/status.json"
    fi
  '';

  responder = pkgs.writeShellScript "cala-health-http" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.jq]}
    set -u
    read -r -t 5 method target _ || exit 0
    target="''${target%$'\r'}"
    # Drain the request headers, so closing the socket does not reset the reply.
    while read -r -t 2 line; do
      line="''${line%$'\r'}"
      [ -z "$line" ] && break
    done
    reply() {
      printf 'HTTP/1.0 %s\r\nContent-Type: application/json\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n%s\n' "$1" "$2"
      exit 0
    }
    [ "$method" = GET ] || reply "405 Method Not Allowed" '{"error":"GET only"}'
    file=/run/cala-health/status.json
    [ -r "$file" ] || reply "503 Service Unavailable" '{"result":"no results yet (cala-health has not run)"}'
    now=$(date +%s)
    # Annotate every check with its age; a stale one is a failure.
    view='.checks | with_entries(.value += {age: ($now - .value.checked)}
            | .value.fresh = (.value.age <= $stale)
            | .value.result = (if (.value.fresh | not) then "stale: last checked \(.value.age)s ago"
                               elif .value.ok then "OK" else .value.message end))'
    case "$target" in
      /|/status)
        body="$(jq -c --argjson now "$now" --argjson stale ${toString cfg.staleAfter} \
          "{machine, generated, checks: ($view)} | .ok = ([.checks[] | .ok and .fresh] | all)" "$file")"
        if [ "$(jq -r .ok <<<"$body")" = true ]; then reply "200 OK" "$body"; else reply "503 Service Unavailable" "$body"; fi
        ;;
      /check/*)
        name="''${target#/check/}"
        [[ "$name" =~ ^[a-z0-9-]+$ ]] || reply "404 Not Found" '{"result":"no such check"}'
        body="$(jq -c --argjson now "$now" --argjson stale ${toString cfg.staleAfter} --arg name "$name" \
          "($view)[\$name] // empty | {name: \$name} + ." "$file")"
        [ -n "$body" ] || reply "404 Not Found" '{"result":"no such check"}'
        if [ "$(jq -r '.ok and .fresh' <<<"$body")" = true ]; then reply "200 OK" "$body"; else reply "503 Service Unavailable" "$body"; fi
        ;;
      *) reply "404 Not Found" '{"result":"try /status or /check/<name>"}' ;;
    esac
  '';
in {
  options.services.cala-health = {
    enable = lib.mkEnableOption "the homelab dashboard's health checks on this machine";

    machine = lib.mkOption {
      type = lib.types.enum (map (lib.removeSuffix ".nix") (lib.attrNames (builtins.readDir ./checks)));
      description = "Which check set (./checks/<machine>.nix) this machine runs.";
    };

    checkTimeout = lib.mkOption {
      type = lib.types.ints.positive;
      default = 40;
      description = "Seconds one check may take before it counts as failed.";
    };

    staleAfter = lib.mkOption {
      type = lib.types.ints.positive;
      default = 300;
      description = "Seconds after which a result is reported as stale (failed).";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [runner];

    systemd.services.cala-health = {
      description = "Homelab dashboard health checks";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${runner}/bin/cala-health";
        # Never let a stuck check pile up runs; each check has its own timeout.
        TimeoutStartSec = (lib.length names) * cfg.checkTimeout + 30;
      };
    };

    systemd.timers.cala-health = {
      description = "Run the homelab dashboard health checks every minute";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitInactiveSec = "1min";
        AccuracySec = "10s";
      };
    };

    # Accept=yes: each connection runs <socket name>@<n>.service, so the socket's name
    # must match the template's (cala-health-http@).
    systemd.sockets.cala-health-http = {
      description = "Homelab dashboard health endpoint";
      wantedBy = ["sockets.target"];
      socketConfig = {
        ListenStream = status.healthPort;
        Accept = true;
        MaxConnections = 16;
        MaxConnectionsPerSource = 8;
      };
    };

    systemd.services."cala-health-http@" = {
      description = "Homelab dashboard health endpoint (one request)";
      serviceConfig = {
        ExecStart = responder;
        StandardInput = "socket";
        StandardOutput = "socket";
        StandardError = "journal";
        RuntimeMaxSec = 15;
        DynamicUser = true;
        PrivateNetwork = false;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        RestrictAddressFamilies = ["AF_UNIX"];
      };
    };

    # Only the monitor guest may ask. (iptables backend: _core does not use nftables.)
    networking.firewall.extraCommands = ''
      iptables -A nixos-fw -p tcp -s ${monitorIp} --dport ${toString status.healthPort} -j nixos-fw-accept
    '';
    networking.firewall.extraStopCommands = ''
      iptables -D nixos-fw -p tcp -s ${monitorIp} --dport ${toString status.healthPort} -j nixos-fw-accept 2>/dev/null || true
    '';
  };
}
