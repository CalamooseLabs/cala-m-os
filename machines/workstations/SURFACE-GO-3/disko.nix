{
  disko.devices = {
    disk = {
      main = {
        # The 128 GB and larger models have an NVMe SSD. The 64 GB model has eMMC:
        # there this is /dev/mmcblk0. `lsblk` in the installer shows which.
        device = "/dev/nvme0n1";
        type = "disk";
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
              end = "-8G";
              content = {
                type = "filesystem";
                format = "ext4";
                mountpoint = "/";
              };
            };
            # Not for hibernation, which doesn't work on a Surface Go 3.
            swap = {
              size = "100%";
              content = {
                type = "swap";
                randomEncryption = true;
              };
            };
          };
        };
      };
    };
  };
}
