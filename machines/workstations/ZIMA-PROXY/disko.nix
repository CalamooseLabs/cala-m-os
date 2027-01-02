# The Zima Board 2's own 64 GB eMMC: an ESP and an ext4 root that stays.
# /dev/mmcblk0 is the soldered eMMC (the board has no SD slot), so the name is
# stable. Anything on the SATA or PCIe ports is not touched.
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/mmcblk0";
    # The disk may come from a host that held secrets (`ai`: a Proton token, a
    # checkout, sign-ins). Formatting only writes new tables over them, so the
    # whole device is discarded first. The controller decides when the old
    # cells are really erased: revoke those secrets as well
    # (hosts/broadcast-proxy, "First install").
    preCreateHook = ''
      blkdiscard -f "$device" || echo "blkdiscard is not supported here: the old data stays readable until it is overwritten" >&2
    '';
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = ["umask=0077"];
          };
        };
        root = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
            mountOptions = ["noatime"];
          };
        };
      };
    };
  };
}
