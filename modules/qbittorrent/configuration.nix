{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  cfg = config.services.qbittorrent-vpn;
in {
  # Scheduled backups of the torrent state + the qbittorrent-restore command
  # (services.qbittorrent-vpn.backup.*).
  imports = [./backup.nix];

  options.services.qbittorrent-vpn = {
    enable = mkEnableOption "qBittorrent with WireGuard VPN";

    wireguardConfigFile = mkOption {
      type = types.path;
      description = "Path to WireGuard configuration file (complete wg-quick format with Address, PrivateKey, etc.)";
    };

    qbittorrentPasswordFile = mkOption {
      type = types.path;
      description = "Path to file containing qBittorrent WebUI PBKDF2 password hash";
    };

    webUI = {
      port = mkOption {
        type = types.port;
        default = 8080;
        description = "WebUI port";
      };

      username = mkOption {
        type = types.str;
        default = "admin";
        description = "WebUI username";
      };

      noLoginNetworks = mkOption {
        type = types.listOf types.str;
        default = [];
        example = ["10.0.0.0/8" "172.16.0.0/12" "192.168.0.0/16"];
        description = ''
          Client networks that use the WebUI without logging in, besides the guest's own
          side of the veth (10.200.200.1: the *arr apps, the backup, the health checks),
          which always may. Requests through the reverse proxy are judged by the
          browser's address (X-Forwarded-For from the trusted proxy), not the proxy's.
          Empty: everybody else gets the login page.
        '';
      };

      serverDomains = mkOption {
        type = types.listOf types.str;
        default = [];
        example = ["qbit.example.com"];
        description = ''
          Host names the WebUI accepts in the Host header. qBittorrent accepts
          any name by default; listing the names a reverse proxy forwards for
          this instance turns host-header validation into DNS-rebinding
          protection. Empty keeps the default.
        '';
      };
    };

    downloads = {
      path = mkOption {
        type = types.path;
        default = "/var/lib/qbittorrent/downloads";
        description = "Download directory";
      };

      incompletePath = mkOption {
        type = types.path;
        default = "/var/lib/qbittorrent/incomplete";
        description = "Incomplete downloads directory";
      };
    };

    torrentPort = mkOption {
      type = types.port;
      default = 6881;
      description = "BitTorrent port";
    };

    speedLimits = {
      globalDownload = mkOption {
        type = types.nullOr types.int;
        default = null;
        description = "Global download speed limit in KB/s (null for unlimited)";
        example = 10240;
      };

      globalUpload = mkOption {
        type = types.nullOr types.int;
        default = null;
        description = "Global upload speed limit in KB/s (null for unlimited)";
        example = 5120;
      };

      alternativeDownload = mkOption {
        type = types.nullOr types.int;
        default = null;
        description = "Alternative download speed limit in KB/s for scheduled times";
      };

      alternativeUpload = mkOption {
        type = types.nullOr types.int;
        default = null;
        description = "Alternative upload speed limit in KB/s for scheduled times";
      };

      enableScheduler = mkOption {
        type = types.bool;
        default = false;
        description = "Enable alternative speed limits scheduler";
      };

      scheduleFrom = mkOption {
        type = types.str;
        default = "20:00";
        description = "Start time for alternative speed limits (HH:MM format)";
      };

      scheduleTo = mkOption {
        type = types.str;
        default = "08:00";
        description = "End time for alternative speed limits (HH:MM format)";
      };
    };

    seedingLimits = {
      maxRatio = mkOption {
        type = types.nullOr types.float;
        default = null;
        description = "Maximum share ratio (null for unlimited)";
        example = 2.0;
      };

      maxSeedingDays = mkOption {
        type = types.nullOr types.int;
        default = null;
        description = "Maximum seeding time in days (null for unlimited)";
        example = 7;
      };

      maxInactiveSeedingDays = mkOption {
        type = types.nullOr types.int;
        default = null;
        description = "Maximum inactive seeding time in days (null for unlimited)";
        example = 30;
      };

      actionOnLimit = mkOption {
        type = types.enum ["pause" "remove" "remove-with-files"];
        default = "pause";
        description = "Action when seeding limits are reached";
      };

      enableAutoDelete = mkOption {
        type = types.bool;
        default = false;
        description = "Enable automatic torrent deletion when limits are reached";
      };
    };
  };

  config = mkIf cfg.enable {
    # **System configuration for namespace support**
    boot.kernel.sysctl = {
      "net.ipv4.ip_forward" = 1;
      "net.ipv6.conf.all.forwarding" = 1;
    };

    # **Create qBittorrent user and group**
    users.users.qbittorrent = {
      group = "qbittorrent";
      home = "/var/lib/qbittorrent";
      createHome = true;
      isSystemUser = true;
    };

    users.groups.qbittorrent = {};

    # **Ensure required packages are available**
    environment.systemPackages = with pkgs; [
      wireguard-tools
      iproute2
      iptables
    ];

    # Both units below read a file the host shares in (/run/hostsecrets/*).
    # If it is not there yet (host booted without its YubiKey), wait for it —
    # bounded — instead of failing straight into the start-rate limit and
    # staying dead until someone restarts the unit by hand.
    systemd.services.wireguard-namespace = {
      description = "WireGuard VPN Network Namespace";
      after = ["network-online.target"];
      # Wants qbittorrent back: if the namespace failed at boot (secret file
      # late) qbittorrent's start job was cancelled with it; a later successful
      # (re)start of the namespace re-queues qbittorrent instead of leaving it
      # "inactive (dead)" until someone starts it by hand.
      wants = ["network-online.target" "qbittorrent.service"];
      wantedBy = ["multi-user.target"];

      preStart = ''
        for _ in $(seq 1 120); do
          [ -s ${cfg.wireguardConfigFile} ] && exit 0
          sleep 5
        done
        echo "wireguard-namespace: ${cfg.wireguardConfigFile} still missing after 10 minutes (host secrets not shared in?)" >&2
        exit 1
      '';

      # The namespace FAILS CLOSED. Nothing in it can reach anything but the
      # VPN endpoint unless wg0 is up and carries the default route:
      #   - an `unreachable` default (IPv4 and IPv6, metric 4096) exists from the
      #     first moment, so a missing or deleted wg0 never falls back to veth;
      #   - the only route through veth is the endpoint /32 (the tunnel's own UDP);
      #   - the guest forwards and masquerades only that UDP flow (chain
      #     qbt-vpn-fwd), so even a wrong route in the namespace cannot reach the
      #     LAN or the Internet in the clear;
      #   - cleanup runs as ExecStopPost, which systemd also runs after a FAILED
      #     start (ExecStop runs only after a successful one), so a half-built
      #     namespace never lingers.
      # On top of that qbittorrent.service Requires+BindsTo this unit and binds
      # libtorrent to wg0 (Session\Interface), and cala-health checks all of it.
      serviceConfig = let
        cleanup = pkgs.writeShellScript "wireguard-namespace-cleanup" ''
          ${pkgs.iproute2}/bin/ip netns exec vpn-qbt ${pkgs.wireguard-tools}/bin/wg-quick down wg0 2>/dev/null || true
          ${pkgs.iproute2}/bin/ip link del veth-host 2>/dev/null || true
          ${pkgs.iproute2}/bin/ip netns del vpn-qbt 2>/dev/null || true
          # Current rules (qbt-vpn-fwd chain + endpoint-only MASQUERADE).
          ${pkgs.iptables}/bin/iptables -D FORWARD -i veth-host -j qbt-vpn-fwd 2>/dev/null || true
          ${pkgs.iptables}/bin/iptables -D FORWARD -o veth-host -j qbt-vpn-fwd 2>/dev/null || true
          ${pkgs.iptables}/bin/iptables -F qbt-vpn-fwd 2>/dev/null || true
          ${pkgs.iptables}/bin/iptables -X qbt-vpn-fwd 2>/dev/null || true
          while ${pkgs.iptables}/bin/iptables -t nat -S POSTROUTING | ${pkgs.gnugrep}/bin/grep -q -- '--comment qbt-vpn'; do
            rule="$(${pkgs.iptables}/bin/iptables -t nat -S POSTROUTING | ${pkgs.gnugrep}/bin/grep -m1 -- '--comment qbt-vpn' | ${pkgs.gnused}/bin/sed 's/^-A /-D /')"
            eval "${pkgs.iptables}/bin/iptables -t nat $rule" || break
          done
          # Rules of the earlier, permissive version of this unit (an upgrade without
          # a reboot would otherwise leave them in place).
          ${pkgs.iptables}/bin/iptables -t nat -D POSTROUTING -s 10.200.200.0/24 -j MASQUERADE 2>/dev/null || true
          ${pkgs.iptables}/bin/iptables -D FORWARD -i veth-host -j ACCEPT 2>/dev/null || true
          ${pkgs.iptables}/bin/iptables -D FORWARD -o veth-host -j ACCEPT 2>/dev/null || true
          rm -f /tmp/wg0.conf
          rm -rf /run/qbt-vpn/wg.* /run/qbt-vpn/source.conf
        '';
      in {
        Type = "oneshot";
        RemainAfterExit = true;
        # /run/qbt-vpn: the namespace's resolv.conf (bound into qbittorrent.service)
        # and the private temp copy of the WireGuard config.
        RuntimeDirectory = "qbt-vpn";
        RuntimeDirectoryMode = "0755";
        ExecStart = pkgs.writeScript "wireguard-namespace-start" ''
          #!${pkgs.bash}/bin/bash
          set -euo pipefail
          # The temp config holds the PrivateKey: never world-readable.
          umask 077
          IP=${pkgs.iproute2}/bin/ip
          IPT=${pkgs.iptables}/bin/iptables

          echo "=== Starting WireGuard namespace setup (fail-closed) ==="
          ${cleanup}

          # A copy without carriage returns (a config saved with Windows line
          # endings must not fail the parsing below; wg-quick itself tolerates it).
          # Made after the cleanup above, which removes leftovers of a failed run.
          CONF=/run/qbt-vpn/source.conf
          ${pkgs.coreutils}/bin/tr -d '\r' < ${cfg.wireguardConfigFile} > "$CONF"

          # **Read the endpoint and the in-tunnel DNS from the config**
          ENDPOINT_LINE="$(${pkgs.gnugrep}/bin/grep -m1 '^[[:space:]]*Endpoint' "$CONF" || true)"
          ENDPOINT="$(echo "''${ENDPOINT_LINE#*=}" | ${pkgs.findutils}/bin/xargs)"
          ENDPOINT_IP="''${ENDPOINT%:*}"
          ENDPOINT_PORT="''${ENDPOINT##*:}"
          if ! [[ "$ENDPOINT_IP" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ && "$ENDPOINT_PORT" =~ ^[0-9]+$ ]]; then
            echo "wireguard-namespace: Endpoint must be IPv4:port, got '$ENDPOINT' -- refusing to start" >&2
            exit 1
          fi
          echo "VPN endpoint: $ENDPOINT_IP:$ENDPOINT_PORT"
          # ProtonVPN's resolver inside the tunnel (10.2.0.1 in every Proton
          # WireGuard config); the first IPv4 of the DNS line, else that default.
          DNS_IP="$(${pkgs.gnugrep}/bin/grep -m1 '^[[:space:]]*DNS' "$CONF" | ${pkgs.gnugrep}/bin/grep -oE '[0-9]{1,3}(\.[0-9]{1,3}){3}' | ${pkgs.coreutils}/bin/head -n1 || true)"
          DNS_IP="''${DNS_IP:-10.2.0.1}"
          printf 'nameserver %s\noptions edns0\n' "$DNS_IP" > /run/qbt-vpn/resolv.conf
          chmod 0644 /run/qbt-vpn/resolv.conf
          echo "In-tunnel DNS: $DNS_IP"

          # **Namespace, closed from the start**
          $IP netns add vpn-qbt
          $IP -n vpn-qbt link set lo up
          $IP -n vpn-qbt route add unreachable default metric 4096
          # (With IPv6 off in the kernel there is no IPv6 path to close.)
          $IP -n vpn-qbt -6 route add unreachable default metric 4096 2>/dev/null \
            || echo "IPv6 unavailable in the namespace: nothing to close"

          # **veth pair connecting namespace to guest**
          $IP link add veth-host type veth peer name veth-vpn
          $IP link set veth-vpn netns vpn-qbt
          $IP addr add 10.200.200.1/24 dev veth-host
          $IP link set veth-host up
          $IP -n vpn-qbt addr add 10.200.200.2/24 dev veth-vpn
          $IP -n vpn-qbt link set veth-vpn up

          # Only the tunnel's own UDP goes through veth.
          $IP -n vpn-qbt route add "$ENDPOINT_IP/32" via 10.200.200.1 dev veth-vpn

          # **Guest side: forward + NAT that one flow, drop everything else**
          ${pkgs.procps}/bin/sysctl -q -w net.ipv4.ip_forward=1
          $IPT -N qbt-vpn-fwd
          $IPT -A qbt-vpn-fwd -i veth-host -s 10.200.200.2 -d "$ENDPOINT_IP" -p udp --dport "$ENDPOINT_PORT" -j ACCEPT
          $IPT -A qbt-vpn-fwd -o veth-host -s "$ENDPOINT_IP" -d 10.200.200.2 -p udp --sport "$ENDPOINT_PORT" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
          $IPT -A qbt-vpn-fwd -j DROP
          $IPT -I FORWARD 1 -i veth-host -j qbt-vpn-fwd
          $IPT -I FORWARD 1 -o veth-host -j qbt-vpn-fwd
          $IPT -t nat -A POSTROUTING -s 10.200.200.2 -d "$ENDPOINT_IP" -p udp --dport "$ENDPOINT_PORT" -m comment --comment qbt-vpn -j MASQUERADE

          # **WireGuard config for the namespace**: DNS lines dropped (wg-quick
          # would rewrite the guest's resolver), Table = off (routes are ours).
          TEMP_DIR="$(${pkgs.coreutils}/bin/mktemp -d /run/qbt-vpn/wg.XXXXXX)"
          trap 'rm -rf "$TEMP_DIR"' EXIT
          TEMP_CONFIG="$TEMP_DIR/wg0.conf"  # wg-quick names the interface after the file
          {
            ${pkgs.gnused}/bin/sed -n '1,/^\[Peer\]/p' "$CONF" | ${pkgs.coreutils}/bin/head -n -1 | ${pkgs.gnugrep}/bin/grep -v '^[[:space:]]*DNS' || true
            echo "Table = off"
            echo ""
            ${pkgs.gnused}/bin/sed -n '/^\[Peer\]/,$p' "$CONF"
          } > "$TEMP_CONFIG"
          rm -f "$CONF"

          echo "Starting WireGuard with wg-quick..."
          $IP netns exec vpn-qbt ${pkgs.wireguard-tools}/bin/wg-quick up "$TEMP_CONFIG"

          # **Default route through the tunnel** (the unreachable one stays as the
          # fallback underneath it).
          $IP -n vpn-qbt route add default dev wg0

          echo ""
          echo "=== Routing table in namespace ==="
          $IP -n vpn-qbt route show
          $IP -n vpn-qbt -6 route show
          echo ""
          echo "=== WireGuard status ==="
          $IP netns exec vpn-qbt ${pkgs.wireguard-tools}/bin/wg show
          echo "=== Setup complete ==="
          echo "Leak check: sudo cala-health run && cat /run/cala-health/status.json"
        '';

        ExecStopPost = "${cleanup}";

        # Restart policy
        Restart = "on-failure";
        RestartSec = "10s";
        StartLimitBurst = 3;
        StartLimitIntervalSec = 60;
      };
    };

    # `ip netns exec vpn-qbt <cmd>` reads this resolv.conf, but glibc still asks nscd
    # first (its socket is not network-namespaced), i.e. the guest's resolver: such
    # diagnostics' CONNECTIONS use wg0, their name lookups do not. To resolve exactly
    # like qBittorrent: nsenter -t $(systemctl show -p MainPID --value qbittorrent) -m -n <cmd>
    environment.etc."netns/vpn-qbt/resolv.conf".source = "/run/qbt-vpn/resolv.conf";

    # **Password setup service**
    systemd.services.qbittorrent-setup-password = {
      description = "Setup qBittorrent password file";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      wantedBy = ["qbittorrent.service"];
      before = ["qbittorrent.service"];

      preStart = ''
        for _ in $(seq 1 120); do
          [ -s ${cfg.qbittorrentPasswordFile} ] && exit 0
          sleep 5
        done
        echo "qbittorrent-setup-password: ${cfg.qbittorrentPasswordFile} still missing after 10 minutes (host secrets not shared in?)" >&2
        exit 1
      '';

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeScript "setup-qbt-pass" ''
          #!${pkgs.bash}/bin/bash
          set -e
          PASS_FILE="/var/lib/qbittorrent/password_hash"
          cp ${cfg.qbittorrentPasswordFile} "$PASS_FILE"
          chown qbittorrent:qbittorrent "$PASS_FILE"
          chmod 600 "$PASS_FILE"
        '';
      };
    };

    # **qBittorrent service**
    systemd.services.qbittorrent = {
      description = "qBittorrent BitTorrent Client in VPN";
      after = ["network-online.target" "wireguard-namespace.service" "qbittorrent-setup-password.service"];
      wants = ["network-online.target"];
      requires = ["wireguard-namespace.service" "qbittorrent-setup-password.service"];
      bindsTo = ["wireguard-namespace.service"];
      wantedBy = ["multi-user.target"];

      preStart = let
        # Convert action to numeric value
        actionValue =
          if cfg.seedingLimits.actionOnLimit == "pause"
          then "0"
          else if cfg.seedingLimits.actionOnLimit == "remove"
          then "1"
          else "2";

        # Convert days to minutes
        maxSeedingMinutes =
          if cfg.seedingLimits.maxSeedingDays != null
          then toString (cfg.seedingLimits.maxSeedingDays * 24 * 60)
          else "-1";
        maxInactiveSeedingMinutes =
          if cfg.seedingLimits.maxInactiveSeedingDays != null
          then toString (cfg.seedingLimits.maxInactiveSeedingDays * 24 * 60)
          else "-1";
      in ''
        # **Create necessary directories**
        mkdir -p /var/lib/qbittorrent/qBittorrent/{config,downloads,incomplete,logs}
        mkdir -p ${cfg.downloads.path} ${cfg.downloads.incompletePath}

        # **Read password from file**
        PASSWORD_HASH=$(cat /var/lib/qbittorrent/password_hash)

        # **Generate qBittorrent configuration**
        # WebUI auth: the guest's own side of the veth (10.200.200.1: the *arr
        # apps, qbittorrent-backup, cala-health) and webUI.noLoginNetworks skip the
        # login. Caddy also connects from 10.200.200.1, so it is a TRUSTED REVERSE
        # PROXY: qBittorrent judges a proxied request by Caddy's X-Forwarded-For
        # (the browser's address, which Caddy sets and a client cannot spoof), not
        # by Caddy's own address -- so the whitelist means what it says. CSRF
        # protection is on even where no login is asked: a web page a LAN browser
        # opens cannot drive the WebUI behind its back. The browser's Origin
        # matches the proxied Host, and the direct API callers send no Origin.
        cat > /var/lib/qbittorrent/qBittorrent/config/qBittorrent.conf <<EOF
        [Application]
        FileLogger\Enabled=true
        FileLogger\Path=/var/lib/qbittorrent/logs
        FileLogger\MaxSizeBytes=10000000

        [BitTorrent]
        Session\BTProtocol=TCP
        Session\DefaultSavePath=${cfg.downloads.path}
        Session\TempPath=${cfg.downloads.incompletePath}
        Session\TempPathEnabled=true
        Session\Port=${toString cfg.torrentPort}
        Session\Interface=wg0
        Session\InterfaceName=wg0
        ${optionalString (cfg.speedLimits.globalDownload != null) ''
          Session\GlobalDLSpeedLimit=${toString cfg.speedLimits.globalDownload}
        ''}
        ${optionalString (cfg.speedLimits.globalUpload != null) ''
          Session\GlobalUPSpeedLimit=${toString cfg.speedLimits.globalUpload}
        ''}
        ${optionalString (cfg.speedLimits.alternativeDownload != null) ''
          Session\AlternativeGlobalDLSpeedLimit=${toString cfg.speedLimits.alternativeDownload}
        ''}
        ${optionalString (cfg.speedLimits.alternativeUpload != null) ''
          Session\AlternativeGlobalUPSpeedLimit=${toString cfg.speedLimits.alternativeUpload}
        ''}
        ${optionalString (cfg.seedingLimits.maxRatio != null) ''
          Session\GlobalMaxRatio=${toString cfg.seedingLimits.maxRatio}
          Session\MaxRatioEnabled=true
        ''}
        Session\MaxRatioAction=${actionValue}
        ${optionalString (cfg.seedingLimits.maxSeedingDays != null) ''
          Session\GlobalMaxSeedingMinutes=${maxSeedingMinutes}
        ''}
        ${optionalString (cfg.seedingLimits.maxInactiveSeedingDays != null) ''
          Session\GlobalMaxInactiveSeedingMinutes=${maxInactiveSeedingMinutes}
        ''}
        ${optionalString cfg.seedingLimits.enableAutoDelete ''
          Session\DeleteTorrentsFilesAsDefault=true
        ''}

        [Preferences]
        WebUI\Enabled=true
        WebUI\Port=${toString cfg.webUI.port}
        WebUI\Username=${cfg.webUI.username}
        WebUI\Password_PBKDF2=$PASSWORD_HASH
        WebUI\LocalHostAuth=false
        WebUI\Address=10.200.200.2
        WebUI\AuthSubnetWhitelistEnabled=true
        WebUI\AuthSubnetWhitelist=${concatStringsSep "," (["10.200.200.1/32"] ++ cfg.webUI.noLoginNetworks)}
        WebUI\ReverseProxySupportEnabled=true
        WebUI\TrustedReverseProxiesList=10.200.200.1
        WebUI\CSRFProtection=true
        ${optionalString (cfg.webUI.serverDomains != []) ''
          WebUI\ServerDomains=${concatStringsSep ";" cfg.webUI.serverDomains}
        ''}
        Downloads\SavePath=${cfg.downloads.path}
        Downloads\TempPath=${cfg.downloads.incompletePath}
        Downloads\TempPathEnabled=true
        Connection\PortRangeMin=${toString cfg.torrentPort}
        ${optionalString cfg.speedLimits.enableScheduler ''
          Scheduler\Enabled=true
          Scheduler\start_time=@Time(${cfg.speedLimits.scheduleFrom}:00)
          Scheduler\end_time=@Time(${cfg.speedLimits.scheduleTo}:00)
          Scheduler\days=EveryDay
        ''}
        EOF

        # **Set proper ownership**
        chown -R qbittorrent:qbittorrent /var/lib/qbittorrent
        chown -R qbittorrent:qbittorrent ${cfg.downloads.path} ${cfg.downloads.incompletePath} || true
        chmod 600 /var/lib/qbittorrent/qBittorrent/config/qBittorrent.conf
      '';

      serviceConfig = {
        Type = "simple";
        User = "qbittorrent";
        Group = "qbittorrent";

        # **Run in the VPN namespace**
        NetworkNamespacePath = "/var/run/netns/vpn-qbt";
        PrivateNetwork = false;

        # **DNS through the tunnel, never through the guest's resolver.**
        # NetworkNamespacePath moves only the network: name lookups would still
        # reach nsncd (/run/nscd/socket) and systemd-resolved over Unix sockets,
        # which are not network-namespaced, and those forward to the gateway on
        # the clear LAN -- every tracker/DHT/RSS hostname leaked to the home
        # resolver. Hide both, and put the tunnel's resolver (written by
        # wireguard-namespace from the config's DNS line, normally 10.2.0.1)
        # where /etc/resolv.conf points (the resolved stub path). glibc then falls
        # through to its built-in `dns` source, which queries it via wg0.
        InaccessiblePaths = ["-/run/nscd"];
        TemporaryFileSystem = ["/run/systemd/resolve:ro"];
        BindReadOnlyPaths = [
          "/run/qbt-vpn/resolv.conf:/run/systemd/resolve/stub-resolv.conf"
          "/run/qbt-vpn/resolv.conf:/run/systemd/resolve/resolv.conf"
        ];

        ExecStart = ''
          ${pkgs.qbittorrent-nox}/bin/qbittorrent-nox \
            --webui-port=${toString cfg.webUI.port} \
            --profile=/var/lib/qbittorrent
        '';

        Restart = "on-failure";
        RestartSec = "10s";

        # **Security hardening**
        # NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        # "-": the download dirs live on the NAS mount and are created by preStart;
        # a path that does not exist yet must not fail the sandbox setup.
        ReadWritePaths = [
          "/var/lib/qbittorrent"
          "-${cfg.downloads.path}"
          "-${cfg.downloads.incompletePath}"
        ];

        # Restart limits
        StartLimitBurst = 5;
        StartLimitIntervalSec = 30;
      };
    };
  };
}
