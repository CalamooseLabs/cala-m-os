{isDefaultUser, ...}: let
  uuid = baseNameOf (toString ./.);

  # A machine that shows one thing. Which thing is the host's choice, added there with
  # `extra_user_modules = {kiosk = ["<module>"];}`. No yubikey module (it brings a
  # desktop app) and no rebuild-config/restore-config: the box is updated from devbox.
  modules = [
    # Needed even with secrets off: modules/secrets (always imported by _core)
    # defines age.* under a false mkIf, and that still requires the options to
    # exist. Nothing is installed when the backend is "none".
    "agenix"
    "bash"
    "btop"
    "neovim"
    "nh"
    "openssh"
  ];
in {
  inherit modules;
  module = {cala-m-os, ...}: let
    username =
      if isDefaultUser
      then cala-m-os.globals.defaultUser
      else uuid;
  in {
    imports = [
      (import ../_core {
        username = username;
        import_modules = modules;
        uuid = uuid;
      })
    ];
  };
}
