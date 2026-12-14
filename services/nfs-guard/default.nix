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
#   - WantsMountsFor= the paths: ordered after the mounts, without failing with them,
#     and StopPropagatedFrom= their mount units (an explicit stop of a mount still
#     stops the service, as Requires= did);
#   - a root ExecStartPre (first in line, before the unit's own preStart) that mounts
#     whatever is not mounted yet and waits up to ~70 s for all of them (inside the
#     default 90 s start timeout), then fails if a path is still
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
  utils,
  ...
}: let
  cfg = config.services.cala-nfs-guard;

  mountUnit = p: "${utils.escapeSystemdPath p}.mount";

  guardScript = name: paths:
    pkgs.writeShellScript "nfs-guard-${name}" ''
      set -u
      PATH=${lib.makeBinPath [pkgs.coreutils pkgs.util-linux config.systemd.package]}
      paths=(${lib.escapeShellArgs paths})
      # One deadline for all paths, well inside the default 90 s start timeout.
      deadline=$((SECONDS + 70))
      while :; do
        missing=()
        for p in "''${paths[@]}"; do
          mountpoint -q "$p" && continue
          missing+=("$p")
          # Ask for the fstab mount's own unit (systemd has the right mount helpers);
          # --no-block: a NAS that is down only fails this attempt, it never hangs it.
          systemctl start --no-block "$(systemd-escape -p --suffix=mount "$p")" 2>/dev/null || true
        done
        [ "''${#missing[@]}" -eq 0 ] && exit 0
        [ "$SECONDS" -ge "$deadline" ] && break
        sleep 5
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
      unitConfig = {
        WantsMountsFor = paths;
        # Keep what Requires= gave: stopping or restarting a mount unit stops the
        # service too, so it never keeps running on an emptied mountpoint.
        StopPropagatedFrom = map mountUnit paths;
      };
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
