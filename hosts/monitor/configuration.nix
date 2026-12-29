##################################
#                                #
#    Homelab Status Dashboard    #
#                                #
##################################
# A microVM guest on homelab (declared in hosts/homelab/vms.nix), on eno1: from there it
# reaches the homelab host and every guest through the switch (the host itself cannot
# reach the guests on its own NIC, eno2, through macvtap).
#
#   https://status.<fqdn>  Gatus: every health check, with uptime history.
#   https://home.<fqdn>    Homepage: the one-page view (status summary, live traffic per
#                          interface, traffic totals, links to the apps), plus the
#                          traffic graphs at /traffic/.
#
# What Gatus checks:
#   - directly from here: gateway, Internet, LAN DNS, the NAS (ping + NFS port), each VM,
#     the apps through their HTTPS names (and the certificate), qBittorrent's login
#     being REQUIRED through Caddy, the camera wall;
#   - each machine's own checks (services/cala-health), polled from its health endpoint:
#     the VPN leak checks, Plex remote access, NFS mounts, backups, failed units...
#     A machine whose checks stopped running shows them as "stale" (failed).
# Needs: LAN DNS records status.<fqdn> and home.<fqdn> -> ip.lab.monitor. No secrets:
# nothing here holds an API key or a password.
{
  config,
  lib,
  pkgs,
  cala-m-os,
  ...
}: let
  import_users = ["server"];

  machine_type = "VM";
  machine_uuid = "X-Small";

  fqdn = cala-m-os.fqdn;
  ip = cala-m-os.ip.lab;
  status = cala-m-os.homelabStatus;
  statusName = "${status.statusHost}.${fqdn}";
  homeName = "${status.homeHost}.${fqdn}";
  gatusPort = 8090;
  homepagePort = 8082;
  hostTraffic = "http://${ip.homelab}:${toString status.trafficPort}";

  # The machines running services/cala-health, and the check names each one serves.
  # Only the names and descriptions are read here (no config of those machines).
  machines = [
    {
      key = "host";
      address = ip.homelab;
      group = "Homelab host";
    }
    {
      key = "media";
      address = ip.media;
      group = "Plex (media VM)";
    }
    {
      key = "torrent";
      address = ip.torrent;
      group = "Torrent VM: qBittorrent, VPN, *arr";
    }
    {
      key = "security";
      address = ip.security;
      group = "Cameras (security VM)";
    }
  ];
  checksOf = key:
    import ../../services/cala-health/checks/${key}.nix {
      inherit lib pkgs cala-m-os;
      config = throw "hosts/monitor reads only the check names and descriptions";
    };

  pulled = lib.concatMap (m:
    lib.mapAttrsToList (name: check: {
      name = check.description;
      group = m.group;
      url = "http://${m.address}:${toString status.healthPort}/check/${name}";
      interval = "1m";
      # The last condition always holds; it is there so Gatus shows the check's
      # message (exit IP, mapping state, ...) next to a passing result too.
      conditions = ["[STATUS] == 200" "[BODY].result == OK" "[BODY].message == pat(*)"];
      ui.resolve-successful-conditions = true;
    }) (checksOf m.key))
  machines;

  ping = name: group: host: {
    inherit name group;
    url = "icmp://${host}";
    interval = "30s";
    conditions = ["[CONNECTED] == true"];
  };
  https = name: group: url: extra: {
    inherit name group url;
    interval = "1m";
    conditions = ["[STATUS] == 200" "[CERTIFICATE_EXPIRATION] > 504h"] ++ extra;
  };

  direct = [
    (ping "Gateway" "Network" cala-m-os.ip.lab.gateway)
    (ping "Internet (1.1.1.1)" "Network" "1.1.1.1")
    {
      name = "LAN DNS answers for plex.${fqdn}";
      group = "Network";
      url = cala-m-os.ip.lab.gateway;
      dns = {
        query-name = "plex.${fqdn}";
        query-type = "A";
      };
      interval = "5m";
      conditions = ["[DNS_RCODE] == NOERROR"];
    }
    (ping "NAS" "Network" cala-m-os.nfs.server)
    {
      name = "NAS NFS port";
      group = "Network";
      url = "tcp://${cala-m-os.nfs.server}:2049";
      interval = "1m";
      conditions = ["[CONNECTED] == true"];
    }

    (ping "Homelab host" "Machines" ip.homelab)
    (ping "Plex VM" "Machines" ip.media)
    (ping "Torrent VM" "Machines" ip.torrent)
    (ping "Cameras VM" "Machines" ip.security)

    (https "Plex web (plex.${fqdn})" "Plex (media VM)" "https://plex.${fqdn}/identity" [])
    (https "Plex web (plex.${cala-m-os.familyDomain})" "Plex (media VM)" "https://plex.${cala-m-os.familyDomain}/identity" [])

    (https "qBittorrent web (qbit.${fqdn})" "Torrent VM: qBittorrent, VPN, *arr" "https://qbit.${fqdn}/" [])
    {
      # The API answers through Caddy for a LAN client (no login from home, by choice:
      # services.qbittorrent-vpn.webUI.noLoginNetworks in hosts/torrent).
      name = "qBittorrent API answers";
      group = "Torrent VM: qBittorrent, VPN, *arr";
      url = "https://qbit.${fqdn}/api/v2/app/version";
      interval = "5m";
      conditions = ["[STATUS] == 200"];
    }
    (https "Radarr (radarr.${fqdn})" "Torrent VM: qBittorrent, VPN, *arr" "https://radarr.${fqdn}/ping" ["[BODY].status == OK"])
    (https "Sonarr (sonarr.${fqdn})" "Torrent VM: qBittorrent, VPN, *arr" "https://sonarr.${fqdn}/ping" ["[BODY].status == OK"])
    (https "Prowlarr (prowlarr.${fqdn})" "Torrent VM: qBittorrent, VPN, *arr" "https://prowlarr.${fqdn}/ping" ["[BODY].status == OK"])

    {
      name = "Camera wall web (:8460)";
      group = "Cameras (security VM)";
      url = "http://${ip.security}:8460/healthz";
      interval = "1m";
      conditions = ["[STATUS] == 200"];
    }

    {
      name = "Traffic statistics (vnStat)";
      group = "Homelab host";
      url = "${hostTraffic}/traffic/summary.json";
      interval = "5m";
      conditions = ["[STATUS] == 200" "has([BODY].eno1) == true"];
    }
  ];

  # Homepage widgets
  glances = metric: {
    type = "glances";
    url = "${hostTraffic}/glances";
    version = 4;
    inherit metric;
  };
  netTile = title: iface: {
    ${title}.widget = glances "network:${iface}";
  };
  bytes = field: label: {
    inherit field label;
    format = "bytes";
  };
  app = title: href: monitor: description: {
    ${title} = {
      inherit href description;
      siteMonitor = monitor;
    };
  };
in {
  calamoose.version = "0.1.0-beta";
  # Keyless guest, and it needs no host secret either (vms.nix: secrets = []).
  calamoose.enableSecrets = false;

  imports = [
    (import ../_core/default.nix {
      users_list = import_users;
      machine_type = machine_type;
      machine_uuid = machine_uuid;
      extra_user_modules = {};
    })

    # Caddy SSL (the wildcard cert shared in at /mnt/acme)
    ../../services/caddy
  ];

  services.gatus = {
    enable = true;
    settings = {
      web = {
        address = "127.0.0.1";
        port = gatusPort;
      };
      storage = {
        type = "sqlite";
        path = "/var/lib/gatus/data.db";
      };
      ui = {
        title = "homelab status";
        header = "homelab";
        dashboard-heading = "homelab status";
        dashboard-subheading = "Plex, torrents + VPN, cameras, the host and the network. Hover a red check for the reason.";
        link = "https://${homeName}";
      };
      endpoints = direct ++ pulled;
    };
  };

  services.homepage-dashboard = {
    enable = true;
    listenPort = homepagePort;
    # Homepage compares the Host header literally; Caddy passes it through.
    allowedHosts = homeName;
    settings = {
      title = "homelab";
      headerStyle = "clean";
      layout = {
        "Status" = {
          style = "row";
          columns = 2;
        };
        "Live traffic" = {
          style = "row";
          columns = 3;
        };
        "Traffic totals" = {
          style = "row";
          columns = 2;
        };
        "Apps" = {
          style = "row";
          columns = 3;
        };
      };
    };
    services = [
      {
        "Status" = [
          {
            "Health checks" = {
              href = "https://${statusName}";
              description = "Every check with its history (click through for details)";
              widget = {
                type = "gatus";
                url = "http://127.0.0.1:${toString gatusPort}";
              };
            };
          }
          {
            "Homelab host" = {
              href = "https://${homeName}/traffic/";
              description = "CPU, memory and load of the MS-02";
              widget = glances "info";
            };
          }
        ];
      }
      {
        "Live traffic" =
          [
            (netTile "eno1 · 10GbE (Plex)" "eno1")
            (netTile "eno2 · 2.5GbE (host, torrent, cameras)" "eno2")
          ]
          ++ map (vm: netTile "${vm} VM" "vm-${vm}") ["media" "torrent" "security"];
      }
      {
        "Traffic totals" = [
          {
            "Today and this month (rx = in, tx = out)" = {
              href = "https://${homeName}/traffic/";
              description = "Graphs: hourly, daily, monthly per interface";
              widget = {
                type = "customapi";
                url = "${hostTraffic}/traffic/summary.json";
                refreshInterval = 60000;
                display = "list";
                mappings = [
                  (bytes "eno1.today.rx" "10GbE in today")
                  (bytes "eno1.today.tx" "10GbE out today")
                  (bytes "eno2.today.rx" "2.5GbE in today")
                  (bytes "eno2.today.tx" "2.5GbE out today")
                  (bytes "eno1.month.tx" "10GbE out this month")
                  (bytes "eno2.month.rx" "2.5GbE in this month")
                ];
              };
            };
          }
          {
            "Per VM this month" = {
              href = "https://${homeName}/traffic/";
              widget = {
                type = "customapi";
                url = "${hostTraffic}/traffic/summary.json";
                refreshInterval = 60000;
                display = "list";
                mappings = [
                  (bytes "vm-media.month.tx" "Plex streamed out")
                  (bytes "vm-torrent.month.rx" "Torrent VM downloaded")
                  (bytes "vm-torrent.month.tx" "Torrent VM uploaded")
                  (bytes "vm-security.month.rx" "Cameras VM in")
                ];
              };
            };
          }
        ];
      }
      {
        "Apps" = [
          (app "Plex" "https://plex.${fqdn}/web" "https://plex.${fqdn}/identity" "Movies and TV")
          (app "Radarr" "https://radarr.${fqdn}" "https://radarr.${fqdn}/ping" "Movies")
          (app "Sonarr" "https://sonarr.${fqdn}" "https://sonarr.${fqdn}/ping" "TV")
          (app "Prowlarr" "https://prowlarr.${fqdn}" "https://prowlarr.${fqdn}/ping" "Indexers")
          (app "qBittorrent" "https://qbit.${fqdn}" "https://qbit.${fqdn}/" "Downloads (through ProtonVPN)")
          (app "Cameras" "http://${ip.security}:8460" "http://${ip.security}:8460/healthz" "UniFi Protect camera wall")
        ];
      }
    ];
  };
  # Bind Homepage to loopback (Caddy fronts it); the Next.js server reads HOSTNAME.
  systemd.services.homepage-dashboard.environment.HOSTNAME = "127.0.0.1";

  services.cala-caddy = {
    enable = true;
    reverseProxies = {
      "${statusName}" = "127.0.0.1:${toString gatusPort}";
    };
  };
  services.caddy.virtualHosts."${homeName}".extraConfig = ''
    tls ${config.services.cala-caddy.tlsCert} ${config.services.cala-caddy.tlsKey}

    redir /traffic /traffic/
    handle /traffic/* {
      reverse_proxy ${ip.homelab}:${toString status.trafficPort}
    }
    handle {
      reverse_proxy 127.0.0.1:${toString homepagePort}
    }
  '';
}
