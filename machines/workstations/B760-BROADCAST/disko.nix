{
  # Three drives, each pinned by /dev/disk/by-id (model+serial) and never by
  # /dev/nvmeXn1, whose order is not stable across boots.
  #
  # The layout is the Threadripper's (TRX50-SAGE): the names `boot` and
  # `recordings` make the partlabels and the array's name, which is how the file
  # systems are found.
  disko.devices = {
    disk = {
      # Boot drive: WD_BLACK SN770, 500 GB.
      boot = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-WD_BLACK_SN770_500GB_23512U807751";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              # 1G (was 512M): NVIDIA initrds are large and broadcast keeps a few
              # generations — 512M ESPs are a classic "No space left on /boot".
              size = "1G";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = ["defaults"];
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

      # RAID0 "recordings" member: Sabrent Rocket 5, 1 TB.
      recordings0 = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-Sabrent_SB-RKT5-1TB_48836385500245";
        content = {
          type = "gpt";
          partitions = {
            mdadm = {
              size = "100%";
              type = "FD00"; # Linux RAID — so out-of-band tools flag the member
              content = {
                type = "mdraid";
                name = "recordings";
              };
            };
          };
        };
      };

      # RAID0 "recordings" member: Sabrent Rocket 4, 1 TB.
      recordings1 = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-Sabrent_SB-ROCKET-NVMe4-1TB_48790459514513";
        content = {
          type = "gpt";
          partitions = {
            mdadm = {
              size = "100%";
              type = "FD00"; # Linux RAID — so out-of-band tools flag the member
              content = {
                type = "mdraid";
                name = "recordings";
              };
            };
          };
        };
      };
    };

    # mdadm RAID 0 Array Configuration
    mdadm = {
      recordings = {
        type = "mdadm";
        level = 0; # RAID 0 (striping)
        content = {
          type = "filesystem";
          format = "xfs"; # XFS for best performance
          mountpoint = "/recordings";
          mountOptions = [
            "defaults"
            "noatime"
            "nodiratime"
            # RAID0 has zero redundancy and disko emits this as a REQUIRED mount;
            # nofail keeps a missing/late/failed member from wedging boot at
            # emergency.target (this data array must never block reaching login).
            "nofail"
            "x-systemd.device-timeout=30s"
          ];
        };
      };
    };
  };
}
