{
  cala-m-os,
  inputs,
  ...
}: {
  imports = [
    inputs.antlers.nixosModules.antlers-scripts
    ../../services/nfs-guard
  ];

  services.radarr = {
    enable = true;
    openFirewall = true;
    settings = {
      update.mechanism = "external";
      server = {
        port = 7878;
        bindaddress = "*";
        # Caddy terminates TLS. Pinned off (env overrides config.xml) because a
        # restored config.xml can bring back EnableSsl with a certificate path
        # that only existed on the old server, and the app then dies at startup.
        enablessl = false;
      };
    };
  };

  boot.supportedFilesystems = ["nfs"];

  # nofail: a missing NAS must not wedge the guest's boot; everything that
  # touches the share waits for it via services/nfs-guard instead.
  fileSystems."/mnt/backups/radarr" = {
    device = "${cala-m-os.nfs.server}:${cala-m-os.nfs.backup.radarr}";
    fsType = "nfs";
    options = ["nofail"];
  };

  # Radarr's scheduled backups (Settings -> General -> Backups) target
  # /mnt/backups/radarr; never let it start with the share unmounted, or it
  # writes them into the empty mountpoint on the local root instead.
  # (services/nfs-guard: retried until the NAS is back, never started without it.)
  services.cala-nfs-guard.services.radarr = ["/mnt/backups/radarr"];

  # radarr-restore — rebuild state from the newest backup zip on the NAS share
  # (Radarr writes its own scheduled backups there). From the antlers scripts
  # collection (the generic arr-restore tool, instantiated for radarr).
  programs.antlers-scripts = {
    enable = true;
    arr-restore.instances.radarr = {
      port = 7878;
      dataDir = "/var/lib/radarr/.config/Radarr";
      backupDir = "/mnt/backups/radarr";
    };
  };
}
