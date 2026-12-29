# Media guest: Plex, its remote access, hardware transcoding, the library on the NAS.
{lib, ...} @ args: let
  common = import ../common.nix args;
  prefs = "/var/lib/plex/Plex Media Server/Preferences.xml";
  db = "/var/lib/plex/Plex Media Server/Plug-in Support/Databases/com.plexapp.plugins.library.db";

  # The server's own token, read locally (never passed on a command line).
  withToken = body: ''
    token="$(sed -n 's/.*PlexOnlineToken="\([^"]*\)".*/\1/p' ${lib.escapeShellArg prefs} 2>/dev/null | head -n1)"
    [ -n "$token" ] || { echo "Plex is not claimed (no PlexOnlineToken)"; exit 1; }
    plex() { printf 'X-Plex-Token: %s\nAccept: application/json\n' "$token" | curl -fsS --max-time 15 -H @- "http://127.0.0.1:32400$1"; }
    ${body}
  '';
in {
  plex = {
    description = "Plex is running and answers";
    script = ''
      systemctl is-active -q plex.service || { echo "plex.service: $(systemctl is-active plex.service)"; exit 1; }
      curl -fsS --max-time 10 http://127.0.0.1:32400/identity | grep -q machineIdentifier \
        || { echo "Plex does not answer on :32400"; exit 1; }
      echo "running"
    '';
  };

  plex-library = {
    description = "Plex is claimed and has its libraries (not a blank server)";
    script = withToken ''
      sections="$(sqlite3 -readonly ${lib.escapeShellArg db} 'select count(*) from library_sections;' 2>/dev/null || echo 0)"
      [ "''${sections:-0}" -gt 0 ] || { echo "claimed, but no libraries (restore missing?)"; exit 1; }
      echo "claimed, $sections libraries"
    '';
  };

  plex-remote-access = {
    description = "Plex remote access: signed in and mapped (Plex's own reachability test)";
    script = withToken ''
      acct="$(plex /myplex/account)" || { echo "Plex did not answer /myplex/account"; exit 1; }
      sign="$(jq -r '.MyPlex.signInState // ""' <<<"$acct")"
      map="$(jq -r '.MyPlex.mappingState // ""' <<<"$acct")"
      err="$(jq -r '.MyPlex.mappingError // ""' <<<"$acct")"
      pub="$(jq -r '"\(.MyPlex.publicAddress // "?"):\(.MyPlex.publicPort // "?")"' <<<"$acct")"
      [ "$sign" = ok ] || { echo "not signed in to plex.tv (signInState=$sign)"; exit 1; }
      if [ "$map" != mapped ] || [ -n "$err" ]; then
        echo "remote access not working: mappingState=$map''${err:+, error=$err} (public $pub)"; exit 1
      fi
      echo "mapped, public $pub"
    '';
  };

  hw-transcode = {
    description = "The Arc B50 is passed through (render node present)";
    script = ''
      node="$(ls /dev/dri/renderD* 2>/dev/null | head -n1)"
      [ -n "$node" ] || { echo "no /dev/dri/renderD* (GPU passthrough missing)"; exit 1; }
      echo "$node present"
    '';
  };

  nas-mounts = {
    description = "Movie, TV and music libraries and the Plex backup share are mounted";
    script = common.mountsCheck ["/media/movies" "/media/tv-shows" "/media/music" "/mnt/backup"];
  };

  backups = {
    description = "The daily Plex backup on the NAS is recent";
    script = common.freshFileCheck {
      dir = "/mnt/backup/automated";
      pattern = "*";
      maxHours = 36;
      what = "Plex";
    };
  };

  failed-units = common.failedUnits;
}
