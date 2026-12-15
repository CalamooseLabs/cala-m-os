# Security guest: the UniFi Protect camera wall.
{config, ...} @ args: let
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
    description = "Every camera is connected (asked of the Protect console itself)";
    # Straight to the console's integration API: the camera wall's own /api/cameras
    # keeps serving its last good list when the console is unreachable, so it would
    # stay green while the console is down.
    script = ''
      console=${config.services.unifi-protect-monitor.consoleIP}
      key="$(cat /run/hostsecrets/protect-api-key 2>/dev/null)"
      [ -n "$key" ] || { echo "no Protect API key (/run/hostsecrets/protect-api-key)"; exit 1; }
      body="$(printf 'X-API-KEY: %s\n' "$key" | curl -fsSk --max-time 20 -H @- "https://$console/proxy/protect/integration/v1/cameras")" \
        || { echo "the Protect console ($console) does not answer"; exit 1; }
      total="$(jq 'length' <<<"$body")"
      [ "$total" -gt 0 ] || { echo "the console reports no cameras"; exit 1; }
      down="$(jq -r '[.[] | select(.state != "CONNECTED") | "\(.name // .id) (\(.state))"] | join(", ")' <<<"$body")"
      [ -z "$down" ] || { echo "not connected: $down"; exit 1; }
      echo "$total/$total connected"
    '';
  };

  failed-units = common.failedUnits;
}
