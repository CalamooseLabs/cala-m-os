{
  config,
  cala-m-os,
  ...
}: let
  vms = {
    "security" = {
      # UniFi Protect camera-wall web service (services.unifi-protect-monitor). Streams
      # via ffmpeg (audio-transcode + video-copy) and proxies recorded clips — light CPU,
      # no local storage (footage lives on the console). Shares the eno2 lab bridge to
      # reach the console at 10.10.10.251; its API key + admin password arrive from the
      # host via /run/hostsecrets/* (declared in modules/unifi-protect-monitor/secrets,
      # imported below — the host decrypts them, the guest just reads them).
      devices = [];
      storage = 12; # GBs (OS only)
      # Only the two Protect credentials (see services/vm-manager `secrets`).
      secrets = ["protect-api-key" "protect-admin-password"];
    };
    "monitor" = {
      # The status dashboard (hosts/monitor): Gatus + Homepage behind Caddy. MUST be on
      # eno1: a macvtap guest cannot reach the host's own IP on the same NIC, and the
      # host's IP is on eno2 -- from eno1 it reaches the host and every guest through
      # the switch. Its sqlite history is disposable (nothing to back up or restore).
      devices = [];
      networkInterface = "eno1";
      storage = 12; # GBs (OS + Gatus history)
      secrets = []; # needs none
      shares = [
        {
          proto = "virtiofs";
          tag = "acmecerts";
          source = "/var/lib/acme/${cala-m-os.fqdn}";
          mountPoint = "/mnt/acme";
          readOnly = true;
        }
      ];
    };
    "media" = {
      devices = ["arc-b50"];
      # Plex gets the 10GbE port (eno1) to itself — its NAS reads and client
      # streams no longer share a physical uplink with the torrent VM.
      networkInterface = "eno1";
      storage = 100; # GBs
      # Plex reads no host secret. It is the guest the Internet reaches (remote
      # access), so it gets no /run/hostsecrets share at all.
      secrets = [];
      shares = [
        {
          proto = "virtiofs";
          tag = "acmecerts";
          source = "/var/lib/acme/${cala-m-os.fqdn}";
          mountPoint = "/mnt/acme";
          readOnly = true;
        }
        {
          proto = "virtiofs";
          tag = "acmefamily";
          source = "/var/lib/acme/plex.${cala-m-os.familyDomain}";
          mountPoint = "/mnt/acme-family";
          readOnly = true;
        }
      ];
    };
    "torrent" = {
      devices = [];
      storage = 100;
      # Cap TX so bulk *arr imports (local download dir → NFS library) can't
      # flood the NAS and stall Plex reads. ~1.5 Gbit/s leaves the array
      # headroom; this is a safety net until the hardlink layout removes the
      # import copy entirely, at which point it can be raised or dropped.
      egressRateLimit = "1500M";
      # The VPN config and the WebUI password hash, nothing else.
      secrets = ["proton-vpn.conf" "qbit-password"];
      shares = [
        {
          proto = "virtiofs";
          tag = "acmecerts";
          source = "/var/lib/acme/${cala-m-os.fqdn}";
          mountPoint = "/mnt/acme";
          readOnly = true;
        }
      ];
    };
  };

  # Default uplink for guests (the 2.5GbE port): the torrent VM and any future
  # guests share this with the homelab host. The media VM overrides to eno1.
  bridgeInterface = "eno2";

  tokenPath = config.calamoose.secrets.cloudflare-token.path;
in {
  imports =
    [
      ./secrets
      # UniFi Protect secrets live with the module that consumes them
      # (modules/unifi-protect-monitor); the host decrypts them (agenix) and
      # vm-manager shares them into the `security` guest at /run/hostsecrets/*.
      ../../modules/unifi-protect-monitor/secrets
      ../../services/vm-manager
      ../../services/certs
    ]
    ++ (import ../../services/vm-manager/host-imports.nix {
      devicePath = ./devices;
      inherit vms;
    });

  services.cala-vm-manager = {
    enable = true;
    devicePath = ./devices;
    networkInterface = bridgeInterface;
    inherit vms;
  };

  services.cala-certs = {
    enable = true;
    domain = cala-m-os.fqdn;
    extraCerts = ["plex.${cala-m-os.familyDomain}"];
    inherit tokenPath;
  };
}
