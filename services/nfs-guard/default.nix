# Start a service only once its NFS paths are mounted, and keep trying until they are.
#
# The guests used to bind each service to its NAS mounts with RequiresMountsFor=. That
# stops a service from running against an empty mountpoint (Plex would purge its library,
# the *arr apps would write backups to the local root), but a mount that fails once at
# boot -- the NAS or the router that answers for nas.calamos.family coming up after the
# MS-02 and its guests, the normal case after a power cut -- left the service "dependency
# failed". systemd never retries that and Restart= does not apply, so Plex and the torrent
# stack stayed down until somebody SSHed in.
#
# For each listed service this module replaces that with:
#   - WantsMountsFor= the paths: ordered after the mounts, without failing with them;
#   - a root ExecStartPre (first in line, before the unit's own preStart) that mounts
#     whatever is not mounted yet and waits up to ~75 s (inside the default 90 s start
#     timeout), then fails if a path is still
#     not a mountpoint -- so the service still never runs against an empty directory;
#   - Restart=on-failure (the upstream units already set it) re-runs that check, so the
#     service comes up by itself a minute or two after the NAS does. Each failed attempt
#     takes over a minute, which also keeps it far below any start rate limit.
#
# Usage (from the module that owns the service):
#   imports = [../../services/nfs-guard];
#   services.cala-nfs-guard.services.plex = ["/media/movies" "/media/tv-shows"];
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.cala-nfs-guard;

  guardScript = name: paths:
    pkgs.writeShellScript "nfs-guard-${name}" ''
      set -u
      paths=(${lib.escapeShellArgs paths})
      for attempt in $(${pkgs.coreutils}/bin/seq 1 5); do
        missing=()
        for p in "''${paths[@]}"; do
          if ! ${pkgs.util-linux}/bin/mountpoint -q "$p"; then
            # Start the fstab mount's own unit (systemd has the right mount helpers); a NAS
            # that is down or a name that does not resolve yet just fails this attempt.
            unit="$(${config.systemd.package}/bin/systemd-escape -p --suffix=mount "$p")"
            ${pkgs.coreutils}/bin/timeout 10 ${config.systemd.package}/bin/systemctl start "$unit" 2>/dev/null || true
            ${pkgs.util-linux}/bin/mountpoint -q "$p" || missing+=("$p")
          fi
        done
        if [ "''${#missing[@]}" -eq 0 ]; then
          exit 0
        fi
        [ "$attempt" -lt 5 ] && ${pkgs.coreutils}/bin/sleep 5
      done
      echo "nfs-guard: ${name}: not mounted yet: ''${missing[*]} (NAS down or late?); retrying via Restart=" >&2
      exit 1
    '';
in {
  options.services.cala-nfs-guard.services = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.str);
    default = {};
    example = {plex = ["/media/movies" "/media/tv-shows"];};
    description = ''
      Services (by unit name, without .service) that must only run with these NFS paths
      mounted, and that should start by themselves once the NAS is back.
    '';
  };

  config.systemd.services =
    lib.mapAttrs (name: paths: {
      unitConfig.WantsMountsFor = paths;
      serviceConfig = {
        # "+": runs as root outside the unit's sandbox, so it can mount; mkBefore puts it
        # ahead of the unit's own preStart (qBittorrent's preStart mkdirs the download
        # dirs, which must never land on the local root under an unmounted /data).
        ExecStartPre = lib.mkBefore ["+${guardScript name paths}"];
        Restart = lib.mkDefault "on-failure";
      };
    })
    cfg.services;
}
