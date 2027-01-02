# The dashboard on the web's default ports (calamoose.mailroom.defaultPorts):
#
#     http://<host>/          tcp 80, for every name and address the dashboard
#                             answers to
#     https://<rtmps.host>/   tcp 443, with rtmps.enable: under the name, and
#                             with the certificate, that RTMPS has
#
# mailroomd keeps its own port (8740), which `mailroom-ctl`, multichat and the
# broadcast proxy's tunnel use: nginx stands beside it on this box and passes
# requests on over loopback, in the way mailroom's examples/configuration.nix
# has it. Nothing about who may do what changes:
#   the login   mailroomd's, as on 8740: any user name and the token.
#   the names   mailroomd's too: nginx passes the Host header on, and a name
#               that is not in api.allowedHosts gets its 403 "host not allowed".
#   the client  mailroomd believes the address a proxy on its own box names, so
#               its log and its back-off for wrong passwords see the browser
#               and not 127.0.0.1. nginx writes that address itself; what the
#               browser sends under these headers is dropped.
#   the login proxy   its token counts only from its end of the tunnel
#               (api.trustedProxies). This front arrives from 127.0.0.1, which
#               is not on that list, so the token is a wrong password here. The
#               proxy reaches 8740 alone: the tunnel's fence drops 80 and 443
#               like every other port.
#
# http://<rtmps.host>/ leads to https. An address stays on plain http, because
# no certificate covers it: there the token crosses the LAN in the clear, as it
# does on 8740. Until the certificate has been issued the https page shows
# security.acme's placeholder, and the browser warns.
#
# The certificate is the one modules/mailroom orders ("RTMPS" there), now in
# the group nginx, so that nginx can read it. MediaMTX gets it from systemd,
# which reads it as root. A renewal reloads both, and neither drops a
# connection for it.
{
  config,
  lib,
  ...
}: let
  cfg = config.calamoose.mailroom;
  api = config.services.mailroom.api;
  https = cfg.rtmps.enable;
  name = cfg.rtmps.host;

  dashboard = {
    proxyPass = "http://127.0.0.1:${toString api.port}";
    # The OBS desktop is a WebSocket.
    proxyWebsockets = true;
    # The headers are the ones below and no others.
    recommendedProxySettings = false;
    extraConfig = ''
      proxy_set_header Host $host;
      proxy_set_header X-Forwarded-Host $host;
      proxy_set_header X-Forwarded-Proto $scheme;
      proxy_set_header X-Forwarded-For $remote_addr;
      proxy_set_header X-Real-IP $remote_addr;
      # The login proxy's own headers. mailroomd reads them only beside its
      # token; from a browser they are nothing.
      proxy_set_header X-Mailroom-Proxy-User "";
      proxy_set_header X-Mailroom-Proxy-Home "";
      proxy_set_header X-Mailroom-Proxy-Admin "";
      # A desktop session may stand still for a long time.
      proxy_read_timeout 1h;
      proxy_send_timeout 1h;
      # Scene media goes up and recordings come down as they are, without a
      # copy on this disk first. mailroomd has the size limit (media.maxUploadMB).
      client_max_body_size 0;
      proxy_request_buffering off;
      proxy_buffering off;
    '';
  };
in {
  options.calamoose.mailroom.defaultPorts.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Whether the dashboard also answers on the web's default ports, opened in
      the firewall: http on 80, and with rtmps.enable https on 443 under
      rtmps.host, with the RTMPS certificate. services.mailroom.api.port keeps
      working. The DNS record RTMPS needs is the one https needs.
    '';
  };

  config = lib.mkIf cfg.defaultPorts.enable {
    services.nginx = {
      enable = true;
      # The dashboard asks for its state all the time, and the OBS desktop's
      # one-time ticket is in an address: nothing of it goes to a log file.
      # Errors go to the journal (journalctl -u nginx).
      commonHttpConfig = "access_log off;";
      virtualHosts =
        {
          # Every other name or address: mailroomd decides which it answers to.
          "_" = {
            default = true;
            locations."/" = dashboard;
          };
        }
        // lib.optionalAttrs https {
          ${name} = {
            useACMEHost = name;
            forceSSL = true;
            # Not for good (301): should https ever be taken away again, no
            # browser insists on it.
            redirectCode = 302;
            locations."/" = dashboard;
          };
        };
    };

    security.acme.certs = lib.mkIf https {
      ${name}.group = config.services.nginx.group;
    };

    services.mailroom.api.allowedHosts = lib.mkIf https [name];

    networking.firewall.allowedTCPPorts = [80] ++ lib.optional https 443;
  };
}
