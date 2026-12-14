##################################
#                                #
#   Torrent Management Server    #
#                                #
##################################
{
  cala-m-os,
  lib,
  config,
  ...
}: let
  import_users = ["server"];

  machine_type = "VM";
  machine_uuid = "X-Small";

  # Media storage layout — see calamoose.hardlinkLayout. true: downloads and the
  # library share one NFS mount so *arr imports hardlink instead of copying.
  hardlink = config.calamoose.hardlinkLayout;
  dataRoot = "/data";
in {
  calamoose.version = "0.9.0-beta";
  # Keyless guest: secrets are decrypted on the homelab host and shared in at
  # /run/hostsecrets (services/vm-manager). Without this the server profile's
  # agenix module would try (and fail) to decrypt admin_password.age with
  # YubiKey identities the guest cannot reach, on every boot.
  calamoose.enableSecrets = false;

  imports = [
    # Common Core Config
    (import ../_core/default.nix {
      users_list = import_users;
      machine_type = machine_type;
      machine_uuid = machine_uuid;
      extra_user_modules = {server = ["radarr" "sonarr" "prowlarr" "qbittorrent" "qbittorrent-scheduler"];};
    })

    # Caddy SSL
    ../../services/caddy

    # Start a service only with its NAS paths mounted, retrying until they are
    ../../services/nfs-guard

    # Health checks for the homelab dashboard (VPN leak check, qBittorrent, *arr, NFS)
    ../../services/cala-health
  ];

  services.cala-health = {
    enable = true;
    machine = "torrent";
  };

  services.cala-caddy = {
    enable = true;
    reverseProxies = {
      "radarr.${cala-m-os.fqdn}" = "localhost:7878";
      "sonarr.${cala-m-os.fqdn}" = "localhost:8989";
      "prowlarr.${cala-m-os.fqdn}" = "localhost:9696";
      "qbit.${cala-m-os.fqdn}" = "10.200.200.2:8080";
    };
  };

  boot.supportedFilesystems = ["nfs"];

  # Media/download NFS shares for the *arr suite. (Per-service backup shares are
  # mounted by the radarr/sonarr/prowlarr modules.)
  fileSystems =
    (
      if hardlink
      then {
        # One mount of the library root → downloads and library share a
        # filesystem, so *arr imports are instant hardlinks (zero data copied).
        # nofail so a not-yet-ready NAS can't wedge boot; qBittorrent/*arr wait
        # for the mount via services/nfs-guard below.
        "${dataRoot}" = {
          device = "${cala-m-os.nfs.server}:${cala-m-os.nfs.media.root}";
          fsType = "nfs";
          options = ["nofail"];
        };
      }
      else {
        # Library mounted per folder for *arr to import into; downloads are local,
        # so a completed import copies across filesystems (the egressRateLimit on
        # this VM keeps that copy from saturating the NAS).
        "/media/movies" = {
          device = "${cala-m-os.nfs.server}:${cala-m-os.nfs.media.movies}";
          fsType = "nfs";
        };
        "/media/tv-shows" = {
          device = "${cala-m-os.nfs.server}:${cala-m-os.nfs.media.tv-shows}";
          fsType = "nfs";
        };
      }
    )
    // {
      # qBittorrent torrent-state backups (services.qbittorrent-vpn.backup).
      # nofail: a missing NAS must not wedge the guest's boot; the backup timer
      # and the first-boot restore wait for the mount via RequiresMountsFor.
      "/mnt/backups/qbittorrent" = {
        device = "${cala-m-os.nfs.server}:${cala-m-os.nfs.backup.qbittorrent}";
        fsType = "nfs";
        options = ["nofail"];
      };
    };

  # Local download dirs are only needed in copy mode; in hardlink mode they live
  # on the NFS share (pre-created on the NAS / by qBittorrent's preStart).
  systemd.tmpfiles.rules = lib.optionals (!hardlink) [
    "d /data/qbit 0755 qbittorrent qbittorrent -"
    "d /data/qbit/downloads 0755 qbittorrent qbittorrent -"
    "d /data/qbit/incomplete 0755 qbittorrent qbittorrent -"
  ];

  # In hardlink mode, anything that touches the shared mount must start after it.
  # Without this, qBittorrent's preStart `mkdir -p` would create the download dir
  # on the local root and mask the NFS mount. The guard runs before that preStart,
  # never starts the app without the mount, and retries until the NAS is back (a
  # NAS that booted after this guest used to leave all three "dependency failed").
  services.cala-nfs-guard.services = lib.mkIf hardlink {
    qbittorrent = [dataRoot];
    radarr = [dataRoot];
    sonarr = [dataRoot];
  };

  services.qbittorrent-vpn = {
    enable = true;

    # Daily tarball of BT_backup (.torrent + .fastresume), categories/tags and
    # RSS state to the NAS, plus the qbittorrent-restore command used below.
    backup.enable = true;

    wireguardConfigFile = "/run/hostsecrets/proton-vpn.conf";
    qbittorrentPasswordFile = "/run/hostsecrets/qbit-password";

    webUI = {
      port = 8080;
      username = "admin";
      # Caddy forwards the public name as the Host header. qBittorrent accepts
      # any Host by default; restricting it to the proxied name is DNS-rebinding
      # hardening, not a requirement.
      serverDomains = ["qbit.${cala-m-os.fqdn}"];
      # No login from home: any private (LAN/VLAN) address uses the WebUI directly.
      # Anything else would get the login page.
      noLoginNetworks = ["10.0.0.0/8" "172.16.0.0/12" "192.168.0.0/16"];
    };

    downloads =
      if hardlink
      then {
        # On the shared NFS mount so completed files hardlink into the library.
        # Incomplete is on the same fs → completion is an instant move, not a copy.
        path = "${dataRoot}/Downloads";
        incompletePath = "${dataRoot}/Downloads/incomplete";
      }
      else {
        path = "/data/qbit/downloads";
        incompletePath = "/data/qbit/incomplete";
      };

    seedingLimits = {
      maxRatio = 2.0;
      maxSeedingDays = 45;
      # When ratio/time is hit, drop qBittorrent's own copy of the file. With
      # the hardlink layout the library keeps its own name for the same bytes,
      # so the show survives in the library while qBit stops seeding and tidies
      # up its Downloads/ entry.
      actionOnLimit = "remove-with-files";
      enableAutoDelete = false;
    };

    speedLimits = {
      globalUpload = 102400; # 100 MB/s
      globalDownload = 1024000; # 1000 MB/s
    };
  };

  # Media import layout (hardlink, staged ON). Requires the NAS to export the
  # library root (nfs.media.root) with a Downloads/ dir writable by the torrent
  # VM (set Mapall on the NFS share), and the *arr root folders pointed at
  # /data. With this on, *arr imports are instant hardlinks and the import copy
  # disappears. Set false to fall back to local downloads + per-folder mounts.
  calamoose.hardlinkLayout = true;

  # Imported (via the server profile) but off. Flip enable to true to throttle
  # qBittorrent to the alternative limits during prime streaming hours, so peer
  # traffic backs off and *arr imports are less likely to contend with Plex at
  # the NAS. Tune the window/limits as needed (times are America/Denver).
  services.qbittorrent-scheduler = {
    enable = false;
    from = "17:00";
    to = "23:00";
    download = 10240; # 10 MB/s during the window
    upload = 5120; # 5 MB/s during the window
  };

  # First-boot recovery after a teardown + full install (this guest's root image
  # is recreated blank, so each app loses /var/lib/<app>). Each <app>-restore
  # pulls the newest backup the app (or its backup timer) wrote to its NAS
  # share. Runs once only — the stamp lives on the wiped root, so an ordinary
  # rebuild skips it. Each <app>-restore stops/starts its own service, so order
  # AFTER it, not Before. qbittorrent-restore puts the .torrent/.fastresume
  # state back so every torrent resumes against the data that survived on NFS;
  # it works even while qbittorrent.service is down (e.g. secrets not yet
  # shared in), since it only needs the profile directory, and a share with no
  # archive yet (a first install) counts as "nothing to restore", so the unit
  # stamps itself done instead of restoring a later archive over live state.
  calamoose.install.firstBootCommands = {
    radarr-restore = {
      run = "radarr-restore";
      requiresMounts = ["/mnt/backups/radarr"];
      after = ["radarr.service"];
    };
    sonarr-restore = {
      run = "sonarr-restore";
      requiresMounts = ["/mnt/backups/sonarr"];
      after = ["sonarr.service"];
    };
    prowlarr-restore = {
      run = "prowlarr-restore";
      requiresMounts = ["/mnt/backups/prowlarr"];
      # After the Radarr/Sonarr restores too (ordering only): Prowlarr's
      # restored DB holds their real API keys, so its first application sync
      # should meet the restored apps, not their throw-away first-start keys.
      after = ["prowlarr.service" "cala-firstboot-radarr-restore.service" "cala-firstboot-sonarr-restore.service"];
    };
    qbittorrent-restore = {
      run = "qbittorrent-restore";
      requiresMounts = ["/mnt/backups/qbittorrent"];
      after = ["qbittorrent.service"];
    };
  };
}
