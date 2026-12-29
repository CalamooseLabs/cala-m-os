# Torrent guest: qBittorrent in the ProtonVPN namespace (vpn-qbt), the *arr apps, NFS.
# The vpn-* checks answer "is qBittorrent working, and is it NOT exposing the home IP".
{
  lib,
  cala-m-os,
  ...
} @ args: let
  common = import ../common.nix args;
  qbt = "http://10.200.200.2:8080"; # from this guest's side of the veth: whitelisted
  ipv4 = "^[0-9]{1,3}(\\.[0-9]{1,3}){3}$";

  # Public IPv4 as seen by an echo service; run in the guest or, prefixed with
  # `ip netns exec vpn-qbt`, inside the tunnel.
  echoIp = prefix: ''
    ${prefix} curl -4 -fsS --max-time 10 https://ipv4.icanhazip.com 2>/dev/null \
      || ${prefix} curl -4 -fsS --max-time 10 https://api.ipify.org 2>/dev/null \
      || true
  '';

  arrCheck = {
    name,
    port,
    configXml,
    apiVersion,
  }: {
    description = "${name}: answers and reports no health errors";
    script = ''
      curl -fsS --max-time 10 http://127.0.0.1:${toString port}/ping | jq -e '.status == "OK"' >/dev/null \
        || { echo "${name} does not answer on :${toString port}"; exit 1; }
      key="$(sed -n 's:.*<ApiKey>\(.*\)</ApiKey>.*:\1:p' ${configXml} 2>/dev/null | head -n1)"
      if [ -z "$key" ]; then echo "${name} up (no API key found to read its health)"; exit 0; fi
      health="$(printf 'X-Api-Key: %s\n' "$key" | curl -fsS --max-time 15 -H @- http://127.0.0.1:${toString port}/api/${apiVersion}/health)" \
        || { echo "${name} up, but its health API did not answer"; exit 1; }
      errors="$(jq -r '[.[] | select(.type == "error") | .message] | join("; ")' <<<"$health")"
      warnings="$(jq -r '[.[] | select(.type == "warning")] | length' <<<"$health")"
      if [ -n "$errors" ]; then echo "$errors"; exit 1; fi
      echo "${name} healthy ($warnings warning(s))"
    '';
  };
in {
  services = {
    description = "VPN namespace, qBittorrent, Radarr, Sonarr and Prowlarr are running";
    script = common.unitsCheck ["wireguard-namespace.service" "qbittorrent.service" "radarr.service" "sonarr.service" "prowlarr.service"];
  };

  vpn-killswitch = {
    description = "VPN namespace routes everything through wg0 and fails closed";
    script = ''
      ns() { ip -n vpn-qbt "$@"; }
      ns link show wg0 >/dev/null 2>&1 || { echo "wg0 is missing in the namespace"; exit 1; }
      ns route show default | grep -q '^default dev wg0' || { echo "default route is not wg0: $(ns route show default | tr '\n' ';')"; exit 1; }
      ns route show default | grep -q '^unreachable default' || { echo "the unreachable fallback route is missing (not fail-closed)"; exit 1; }
      ns route get 1.1.1.1 2>/dev/null | grep -q ' dev wg0 ' || { echo "1.1.1.1 does not route via wg0: $(ns route get 1.1.1.1 2>&1)"; exit 1; }
      via=$(ns route show | grep -c 'via 10.200.200.1' || true)
      [ "$via" -le 1 ] && ! ns route show | grep -q '^default via' || { echo "extra routes leave through veth: $(ns route show | grep veth | tr '\n' ';')"; exit 1; }
      if out="$(ns -6 route get 2606:4700:4700::1111 2>&1)" && ! grep -q ' dev wg0 ' <<<"$out"; then
        echo "IPv6 leaves outside the tunnel: $out"; exit 1
      fi
      iptables -S qbt-vpn-fwd >/dev/null 2>&1 || { echo "guest forward filter (qbt-vpn-fwd) is missing"; exit 1; }
      echo "default via wg0, unreachable fallback, IPv6 closed"
    '';
  };

  vpn-handshake = {
    description = "WireGuard handshake with ProtonVPN is recent";
    script = ''
      last="$(ip netns exec vpn-qbt wg show wg0 latest-handshakes 2>/dev/null | awk '{print $2}' | sort -n | tail -n1)"
      [ -n "$last" ] && [ "$last" -gt 0 ] || { echo "no handshake yet"; exit 1; }
      age=$(( $(date +%s) - last ))
      [ "$age" -lt 300 ] || { echo "last handshake ''${age}s ago"; exit 1; }
      echo "handshake ''${age}s ago"
    '';
  };

  vpn-exit-ip = {
    description = "qBittorrent's traffic leaves from a VPN IP, never the home IP";
    script = ''
      home="$(${echoIp ""})"
      vpn="$(${echoIp "ip netns exec vpn-qbt"})"
      home="$(tr -d '[:space:]' <<<"$home")"; vpn="$(tr -d '[:space:]' <<<"$vpn")"
      [[ "$vpn" =~ ${ipv4} ]] || { echo "no answer through the tunnel (VPN down?)"; exit 1; }
      [[ "$home" =~ ${ipv4} ]] || { echo "could not learn the home IP to compare (tunnel exit $vpn)"; exit 1; }
      if [ "$vpn" = "$home" ]; then
        echo "LEAK: the namespace exits from the home IP $home"; exit 1
      fi
      echo "exits from $vpn (home is $home)"
    '';
  };

  vpn-dns = {
    description = "qBittorrent resolves names through the tunnel only";
    script = ''
      pid="$(systemctl show -p MainPID --value qbittorrent.service)"
      [ -n "$pid" ] && [ "$pid" -gt 0 ] || { echo "qbittorrent is not running"; exit 1; }
      want="$(awk '/^nameserver/ {print $2; exit}' /run/qbt-vpn/resolv.conf 2>/dev/null)"
      [ -n "$want" ] || { echo "/run/qbt-vpn/resolv.conf is missing"; exit 1; }
      have="$(nsenter -t "$pid" -m cat /etc/resolv.conf 2>/dev/null | awk '/^nameserver/ {print $2}' | tr '\n' ' ')"
      [ "$have" = "$want " ] || { echo "qbittorrent resolves via '$have', not the tunnel's $want"; exit 1; }
      if nsenter -t "$pid" -m test -S /run/nscd/socket; then echo "qbittorrent can reach nscd (DNS would bypass the tunnel)"; exit 1; fi
      if nsenter -t "$pid" -m test -S /run/systemd/resolve/io.systemd.Resolve; then echo "qbittorrent can reach systemd-resolved (DNS would bypass the tunnel)"; exit 1; fi
      nsenter -t "$pid" -m -n getent ahostsv4 www.qbittorrent.org >/dev/null 2>&1 \
        || { echo "lookups through the tunnel's resolver $want fail"; exit 1; }
      echo "resolves via $want inside the tunnel"
    '';
  };

  qbittorrent = {
    description = "qBittorrent answers, is bound to wg0 and connected";
    script = ''
      prefs="$(curl -fsS --max-time 10 ${qbt}/api/v2/app/preferences)" || { echo "qBittorrent WebUI/API does not answer"; exit 1; }
      iface="$(jq -r '.current_network_interface' <<<"$prefs")"
      [ "$iface" = wg0 ] || { echo "qBittorrent is bound to '$iface', not wg0"; exit 1; }
      info="$(curl -fsS --max-time 10 ${qbt}/api/v2/transfer/info)" || { echo "transfer info unavailable"; exit 1; }
      state="$(jq -r '.connection_status' <<<"$info")"
      [ "$state" != disconnected ] || { echo "qBittorrent reports: disconnected"; exit 1; }
      jq -r '"\(.connection_status), \(.dht_nodes) DHT nodes, down \(.dl_info_speed / 1048576 | floor) MB/s, up \(.up_info_speed / 1048576 | floor) MB/s"' <<<"$info"
    '';
  };

  plex-from-internet = {
    description = "Plex answers on the home IP from outside (tested through the VPN)";
    script = ''
      home="$(tr -d '[:space:]' <<<"$(${echoIp ""})")"
      [[ "$home" =~ ${ipv4} ]] || { echo "could not learn the home IP"; exit 1; }
      port=${toString cala-m-os.homelabStatus.plexPublicPort}
      for scheme in https http; do
        if ip netns exec vpn-qbt curl -fsSk --max-time 10 "$scheme://$home:$port/identity" 2>/dev/null | grep -q machineIdentifier; then
          echo "reachable at $home:$port from the Internet"; exit 0
        fi
      done
      echo "nothing answers on $home:$port from the Internet (router port forward / Plex remote access)"
      exit 1
    '';
  };

  radarr = arrCheck {
    name = "Radarr";
    port = 7878;
    configXml = "/var/lib/radarr/.config/Radarr/config.xml";
    apiVersion = "v3";
  };
  sonarr = arrCheck {
    name = "Sonarr";
    port = 8989;
    configXml = "/var/lib/sonarr/.config/NzbDrone/config.xml";
    apiVersion = "v3";
  };
  prowlarr = arrCheck {
    name = "Prowlarr";
    port = 9696;
    configXml = "/var/lib/prowlarr/config.xml";
    apiVersion = "v1";
  };

  nas-mounts = {
    description = "NAS shares are mounted (library/downloads + backups)";
    script = common.mountsCheck ["/data" "/mnt/backups/qbittorrent" "/mnt/backups/radarr" "/mnt/backups/sonarr" "/mnt/backups/prowlarr"];
  };

  backups = {
    description = "qBittorrent and *arr backups on the NAS are recent";
    script = common.allOf ([
        # qbittorrent-backup writes nothing while the client holds no torrents (by
        # design: no empty archive over the real ones), which is normal here. The
        # folder itself is always there once qBittorrent has started, so a missing one
        # means that this check and the backup look in the wrong place.
        ''
          bt=/var/lib/qbittorrent/qBittorrent/data/BT_backup
          [ -d "$bt" ] || { echo "qBittorrent: $bt is missing, so its torrents are not backed up"; exit 1; }
          if ! find "$bt" -name '*.fastresume' 2>/dev/null | grep -q .; then
            echo "qBittorrent: no torrents, nothing to back up"; exit 0
          fi
          ${common.freshFileCheck {
            dir = "/mnt/backups/qbittorrent";
            pattern = "qbittorrent-backup-*.tar.gz";
            maxHours = 36;
            what = "qBittorrent";
          }}
        ''
      ]
      ++ map common.freshFileCheck [
        {
          dir = "/mnt/backups/radarr";
          pattern = "*.zip";
          maxHours = 8 * 24;
          what = "Radarr";
        }
        {
          dir = "/mnt/backups/sonarr";
          pattern = "*.zip";
          maxHours = 8 * 24;
          what = "Sonarr";
        }
        {
          dir = "/mnt/backups/prowlarr";
          pattern = "*.zip";
          maxHours = 8 * 24;
          what = "Prowlarr";
        }
      ]);
  };

  failed-units = common.failedUnits;
}
