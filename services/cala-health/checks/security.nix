# Security guest: the UniFi Protect camera wall.
{...} @ args: let
  common = import ../common.nix args;
in {
  camera-wall = {
    description = "The camera-wall service is running and answers";
    script = ''
      systemctl is-active -q unifi-protect-monitor.service \
        || { echo "unifi-protect-monitor: $(systemctl is-active unifi-protect-monitor.service)"; exit 1; }
      curl -fsS --max-time 10 http://127.0.0.1:8460/healthz >/dev/null || { echo "no answer on :8460/healthz"; exit 1; }
      echo "running"
    '';
  };

  cameras = {
    description = "Every camera is connected to the Protect console";
    script = ''
      body="$(curl -sS --max-time 20 http://127.0.0.1:8460/api/cameras)" || { echo "camera list unavailable"; exit 1; }
      err="$(jq -r '.error // ""' <<<"$body")"
      [ -z "$err" ] || { echo "console: $err"; exit 1; }
      total="$(jq '.cameras | length' <<<"$body")"
      [ "$total" -gt 0 ] || { echo "the console reports no cameras"; exit 1; }
      down="$(jq -r '[.cameras[] | select(.state != "CONNECTED") | "\(.name // .id) (\(.state))"] | join(", ")' <<<"$body")"
      [ -z "$down" ] || { echo "not connected: $down"; exit 1; }
      echo "$total/$total connected"
    '';
  };

  failed-units = common.failedUnits;
}
