{username, ...}: {...}: {
  users.users."${username}" = {
    extraGroups = ["wheel" "networkmanager"];

    openssh.authorizedKeys.keyFiles = [
      ./public_keys/id_ed25519_sk.pub
      ./public_keys/backup_id_ed25519_sk.pub
    ];
  };

  # Remote deploys (`nixos-rebuild --target-host … --sudo`) have no terminal to type a
  # password into.
  security.sudo.extraRules = [
    {
      users = ["${username}"];
      commands = [
        {
          command = "ALL";
          options = ["NOPASSWD"];
        }
      ];
    }
  ];
}
