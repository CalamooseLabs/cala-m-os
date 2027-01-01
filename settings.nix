{
  # Globals
  globals = {
    defaultUser = "hub";
    userGroup = "users";
    adminGroup = "wheel";
    defaultEmail = "it@calamos.family";
    fullName = "Cole J. Calamos";
    TZ = "America/Denver";
  };

  # Lab Settings
  fqdn = "calamooselabs.com";
  # The personal domain. Plex answers on plex.<familyDomain> next to plex.<fqdn>,
  # with a certificate of its own (hosts/homelab/vms.nix, hosts/media).
  familyDomain = "calamos.family";
  networking = {
    prefixLength = "26";
    network-name = "10-macvtap";
  };

  # IP Address Table
  ip = {
    # Lab subnet — homelab / streaming-services (Plex, qBittorrent, *arrs)
    lab = {
      subnet = "10.10.10.0/26";
      prefixLength = 26;
      gateway = "10.10.10.1";
      media = "10.10.10.10"; # Plex VM (static via vm-manager, MAC 02:00:00:00:00:10 — keep it out of the DHCP pool)
      homelab = "10.10.10.15";
      tci = "10.10.10.16"; # TCI private soul-link fleet (set a matching DHCP reservation)
      tci-ai = "10.10.10.17"; # AI server for TCI 2 (static on the host; keep it out of the DHCP pool)
      security = "10.10.10.20"; # UniFi Protect camera-wall VM (static via vm-manager, MAC 02:00:00:00:00:20 — keep it out of the DHCP pool)
      monitor = "10.10.10.21"; # Status dashboard VM on homelab (static via vm-manager, MAC 02:00:00:00:00:21 — keep it out of the DHCP pool)
      torrent = "10.10.10.35";
      htpc = "10.10.10.40";
      lanstation = "10.10.10.41"; # The lanstation host, not one of the stations below
      lanstation-1 = "10.10.10.42"; # Gaming station, a guest of tci-ai (static via vm-manager; keep it out of the DHCP pool)
      lanstation-2 = "10.10.10.43"; # Gaming station, a guest of tci-ai (same)
    };

    # Studio subnet — live broadcast / OBS + device control (streamdeck, teleprompters)
    studio = {
      subnet = "10.2.10.0/26";
      prefixLength = 26;
      gateway = "10.2.10.1";
      broadcast = "10.2.10.2";
      battlestation = "10.2.10.3";
    };

    # Tunnel subnet — the WireGuard link between the broadcast proxy and broadcast
    # (modules/mailroom-tunnel). A /30: these two addresses and nothing routed behind
    # either. Not a LAN: no gateway, no DHCP, and the only thing that crosses it is the
    # proxy's requests to broadcast's dashboard. Nothing else on either end's network
    # may use these addresses: each end refuses the other's address on every interface
    # but the tunnel.
    tunnel = {
      subnet = "10.3.10.0/30";
      prefixLength = 30;
      proxy = "10.3.10.1";
      broadcast = "10.3.10.2";
    };
  };

  # The broadcast proxy: the public login gateway in front of broadcast's mailroom
  # dashboard (hosts/broadcast-proxy), and the WireGuard tunnel between the two
  # (modules/mailroom-tunnel; its addresses are ip.tunnel above).
  broadcastProxy = {
    # The public name; an A record must point at the server.
    domain = "stream.thecompany.inc";
    # WireGuard, udp, on the proxy (the end that listens; broadcast dials it).
    port = 51820;
    # Filled in after each box's first boot (`sudo mailroom-tunnel-key` prints it), then
    # both hosts are deployed again. null = that side has no peer yet (the interface
    # exists, idle).
    publicKeys = {
      proxy = null;
      broadcast = null;
    };
    # The proxy's public IPv4 (Hetzner Cloud Console), what broadcast dials. The address
    # alone: the port is `port` above. null until known.
    endpoint = null;
  };

  # The homelab status dashboard (hosts/monitor, services/cala-health). The `monitor`
  # guest (ip.lab.monitor) runs Gatus + Homepage and polls a small health endpoint on
  # the homelab host and on each guest; only the monitor's address may reach it.
  homelabStatus = {
    # LAN names served by the monitor's Caddy (wildcard cert). Both need a LAN DNS
    # record pointing at ip.lab.monitor, wherever plex/radarr/... records live today.
    statusHost = "status"; # Gatus: every check, with history
    homeHost = "home"; # Homepage: one page with status, live traffic and links
    # Port of the per-machine health endpoint (plain HTTP, monitor-only).
    healthPort = 9876;
    # Port of the homelab host's traffic endpoint (Glances API + vnstat graphs; monitor-only).
    trafficPort = 9877;
    # The WAN port the router forwards to Plex (media guest, tcp 32400). The torrent
    # guest calls the home IP on this port FROM the VPN, i.e. from the Internet, to
    # prove remote access works end to end. Change it if the forward uses another port.
    plexPublicPort = 32400;
  };

  # NAS NFS Paths
  nfs = {
    server = "nas.calamos.family";
    media = {
      # Shared filesystem root holding both downloads and the library. Mounting
      # this once (instead of per-folder) lets the *arr suite hardlink imports
      # rather than copy across filesystems — see calamoose.hardlinkLayout. The
      # NAS must export this with a Downloads/ dir writable by the qbittorrent uid.
      root = "/mnt/Media Library";
      downloads = "/mnt/Media Library/Downloads";
      movies = "/mnt/Media Library/Movies";
      tv-shows = "/mnt/Media Library/TV-Shows";
      music = "/mnt/Media Library/Music";
      lancache = "/mnt/Media Library/Cache";
    };
    backup = {
      plex = "/mnt/Media Library/Backups/Plex";
      radarr = "/mnt/Media Library/Backups/Radarr";
      sonarr = "/mnt/Media Library/Backups/Sonarr";
      prowlarr = "/mnt/Media Library/Backups/Prowlarr";
      qbittorrent = "/mnt/Media Library/Backups/qbittorrent";
    };
  };
}
