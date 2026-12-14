# The homelab host: its guests, the secrets it hands them, the certificate, disks, NICs.
{
  config,
  lib,
  cala-m-os,
  ...
} @ args: let
  common = import ../common.nix args;
  cert = "/var/lib/acme/${cala-m-os.fqdn}/cert.pem";
in {
  vms = {
    description = "Every guest VM is running";
    script = common.unitsCheck (map (vm: "microvm@${vm}.service") (lib.attrNames config.services.cala-vm-manager.vms));
  };

  secrets = {
    description = "The YubiKey secrets were decrypted (agenix) and handed to the guests";
    script = ''
      systemctl is-active -q agenix-rerun.service \
        || { echo "agenix-rerun: $(systemctl is-active agenix-rerun.service) -- booted without the YubiKey? plug it in, then: sudo systemctl restart agenix-rerun"; exit 1; }
      missing=()
      for s in ${lib.escapeShellArgs (lib.attrNames config.age.secrets)}; do
        [ -s "/run/agenix/$s" ] || missing+=("$s")
      done
      [ "''${#missing[@]}" -eq 0 ] || { echo "not decrypted: ''${missing[*]}"; exit 1; }
      echo "${toString (lib.length (lib.attrNames config.age.secrets))} secret(s) decrypted"
    '';
  };

  certificate = {
    description = "The wildcard certificate is real and valid for 21+ days";
    script = ''
      [ -s ${cert} ] || { echo "${cert} is missing"; exit 1; }
      issuer="$(openssl x509 -noout -issuer -in ${cert})"
      if grep -qi minica <<<"$issuer"; then echo "still the self-signed placeholder (ACME has not succeeded yet)"; exit 1; fi
      end="$(openssl x509 -noout -enddate -in ${cert} | cut -d= -f2)"
      days=$(( ($(date -d "$end" +%s) - $(date +%s)) / 86400 ))
      [ "$days" -ge 21 ] || { echo "expires in $days days (renewal failing?)"; exit 1; }
      echo "valid for $days more days"
    '';
  };

  disk = {
    description = "Disk space (root and the VM images) under 85 %";
    script = ''
      bad=(); info=()
      for p in / /var/lib/microvms; do
        [ -d "$p" ] || continue
        use="$(df --output=pcent "$p" | tail -n1 | tr -dc 0-9)"
        info+=("$p $use%")
        [ "$use" -lt 85 ] || bad+=("$p $use%")
      done
      [ "''${#bad[@]}" -eq 0 ] || { echo "almost full: ''${bad[*]}"; exit 1; }
      echo "''${info[*]}"
    '';
  };

  network-links = {
    description = "Both uplinks are up (eno1 10GbE for Plex, eno2 2.5GbE for the rest)";
    script = ''
      bad=(); info=()
      for i in eno1 eno2; do
        state="$(cat /sys/class/net/$i/operstate 2>/dev/null || echo missing)"
        speed="$(cat /sys/class/net/$i/speed 2>/dev/null || echo ?)"
        info+=("$i $state ''${speed}Mb/s")
        [ "$state" = up ] || bad+=("$i $state")
      done
      [ "''${#bad[@]}" -eq 0 ] || { echo "link down: ''${bad[*]}"; exit 1; }
      echo "''${info[*]}"
    '';
  };

  failed-units = common.failedUnits;
}
