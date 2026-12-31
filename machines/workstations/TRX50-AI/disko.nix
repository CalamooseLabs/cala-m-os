{
  # By-id (model+serial), never /dev/nvmeXn1: see TRX50-SAGE/disko.nix for why. While
  # broadcast lives in this box, this drive is half of its /recordings RAID0, and the
  # Sabrent (the games drive, ./configuration.nix) is the other half: installing tci-ai
  # ends that array. Broadcast's own boot SSD (990 EVO Plus) is not named here, so an
  # install can't touch it.
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/nvme-Samsung_SSD_9100_PRO_1TB_S7YENJ0Y305813L";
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
            mountOptions = ["defaults" "noatime"];
          };
        };
      };
    };
  };
}
