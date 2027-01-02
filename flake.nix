{
  description = "Cala-M-OS NixOS Configuration Flake";

  inputs = {
    # Unstable NixOS Branch
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    # DaVinci Resolve Studio 21 without dragging the rest of nixpkgs forward.
    nixpkgs-davinci.url = "github:nixos/nixpkgs/d2f67949798825fe853f7c5d0492b8bf016d3f88";

    # Beta channel — a SECOND nixos-unstable pin that rides AHEAD of the main
    # `nixpkgs`. Update it alone with `nix flake update nixpkgs-beta` (the main
    # pin doesn't move), then cherry-pick per host what should come from it:
    #   calamoose.beta.packages = ["obs-studio"];          # swap single attrs host-wide
    #   calamoose.modules."obs-studio".beta = true;        # flip a beta-aware cala module
    # Lets parts of the system be tested/upgraded incrementally; graduate by
    # bumping the main nixpkgs and clearing the beta lists. Options + the
    # betaPkgsFor module pattern live in hosts/_core/options.nix.
    # NOTE: a bare `nix flake update` moves BOTH pins to the same rev (both
    # track nixos-unstable) — beta silently becomes a no-op until the next
    # `nix flake update nixpkgs-beta`. Update inputs by name.
    nixpkgs-beta.url = "github:nixos/nixpkgs/nixos-unstable";

    # Specific Hardware Fixes
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";

    # Declarative Flatpak
    flatpaks.url = "github:in-a-dil-emma/declarative-flatpak/latest";

    # Preservation
    preservation.url = "github:nix-community/preservation";

    # Theming
    stylix = {
      url = "github:danth/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # MicroVM
    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Hyprland & Plugins
    hyprland = {
      url = "github:hyprwm/Hyprland";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hyprland-plugins = {
      url = "github:hyprwm/hyprland-plugins";
      inputs.hyprland.follows = "hyprland";
    };

    # Disk Partitioning Tool
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Home Manager
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Agenix (Secret management)
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Arion
    arion = {
      url = "github:hercules-ci/arion";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Calamoose Labs
    antlers = {
      url = "github:CalamooseLabs/antlers";
      inputs.nixpkgs.follows = "nixpkgs";
      # antlers has two flake inputs of its own, the apps behind two of its
      # mailroom plugins (flakes/mailroom-plugins). This flake has both already
      # (below, under the names it has always used), so antlers follows them:
      # one multichat and one chat-cards in the lock instead of two of each.
      # These lines only shape what antlers' packages are built from when THIS
      # flake builds them. A plugin that mailroom installs on broadcast is
      # built from github:CalamooseLabs/antlers and antlers' own lock, and the
      # version the dashboard shows for it is from that lock too.
      inputs.multichat.follows = "multichat";
      inputs.chat-cards.follows = "chatcards";
    };

    openreturn = {
      url = "github:CalamooseLabs/OpenReturn";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    quorumcall = {
      url = "github:CalamooseLabs/QuorumCall";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    multichat = {
      url = "github:The-Company-Inc-Nerds/multichat";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    chatcards = {
      url = "github:The-Company-Inc-Nerds/chat-cards";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Mailroom — the stream relay with a real OBS on the server
    # (services.mailroom: MediaMTX ingest, the dashboard, OBS on the NVIDIA
    # card), consumed by broadcast through modules/mailroom. PRIVATE repo — the
    # consuming host enables modules/nix-github-token so Nix can fetch it (same
    # PAT wiring as bookkeeper and cobblemon-initiative below).
    # follows = "nixpkgs" is the house convention and here it carries weight:
    # mailroom's module builds everything that touches the GPU (OBS and its
    # plugin, the unit's X server, the launcher) from the HOST's package set
    # anyway, and takes only mailroomd and srtla from its own flake. Following
    # keeps those two on the same nixpkgs as the NVIDIA driver they sit next
    # to, and keeps a third nixpkgs (mailroom's own lock) out of the closure.
    # The price: mailroomd runs on this pin's Python, not the snapshot it was
    # released with — its build runs its whole unit-test suite, so a pin it
    # does not work on fails the build, never the stream. The one thing this
    # pin is too old for is MediaMTX, and that comes from nixpkgs-beta
    # (modules/mailroom).
    mailroom = {
      url = "github:CalamooseLabs/mailroom";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The Company, Inc. bookkeeping app (books CLI + services.calamoose-books).
    # PRIVATE repo — hosts that consume it (devbox) must hand Nix a
    # GitHub PAT at fetch time (see modules/nix-github-token + each host's wiring).
    bookkeeper = {
      url = "github:The-Company-Inc-Nerds/bookkeeper-app";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The Cobblemon Initiative — dedicated-server fleet module (hub + warden +
    # on-demand per-player instances), consumed by the tci-cloud/tci-private
    # hosts via modules/tci-server. Two things ride this one pin:
    # `nixosModules.tci-server` (nix/tci-server.nix), a plain module built
    # against THIS flake's nixpkgs, and — on tci-cloud — the GAME itself: that
    # box builds its server bundle from this input's source tree
    # (services.tci-server.bundleBuild.source), so a lock bump there ships a new
    # module AND a new game version. tci-private still takes its bundle
    # out-of-band (`nix run .#deploy-server` from the mod repo). PRIVATE repo —
    # the consuming hosts enable modules/nix-github-token so Nix can fetch it
    # (same PAT wiring as bookkeeper). Tracks the default branch (main), where
    # the module lives.
    cobblemon-initiative = {
      url = "github:The-Company-Inc-Nerds/the-cobblemon-initiative";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    ...
  } @ inputs: let
    system = "x86_64-linux";

    pkgsFor = sys:
      import nixpkgs {
        system = sys;
        overlays = import ./overlays;
        config.allowUnfree = true;
      };
    pkgs = pkgsFor system;

    # The live installer's own tools (cala-installer, the token-aware
    # install-cala-m-os shim + backend, cala-nix-token) as one package per
    # architecture: what cala-installer's "Update the installer" menu entry
    # builds from the flake and re-launches from, so an old ISO or stick runs
    # today's TUI without being reflashed (iso/tools.nix).
    installerTools = sys:
      (import ./iso/tools.nix {
        inherit inputs;
        pkgs = pkgsFor sys;
      }).bundle;
    cala-m-os = import ./settings.nix;
    initialInstallMode = builtins.getEnv "INITIAL_INSTALL_MODE" == "1";

    # Persistent per-host machine overrides (see machine-override.nix).
    machineOverrides = import ./machine-override.nix;

    mkSystem = hostname: extraSpecialArgs: let
      # Live override (installer) takes precedence over the persisted file.
      envOverride = builtins.getEnv "MACHINE_OVERRIDE";
      fileOverride = machineOverrides.${hostname} or null;
      machineOverride =
        if envOverride != ""
        then envOverride
        else if fileOverride != null
        then fileOverride
        else "";
    in
      nixpkgs.lib.nixosSystem {
        # Only a fallback: a machine whose hardware-configuration.nix sets
        # nixpkgs.hostPlatform (every workstation does) builds natively for that
        # platform instead (the fallback is x86_64-linux; a machine could set aarch64-linux).
        inherit system;
        specialArgs =
          {
            inherit inputs cala-m-os initialInstallMode machineOverride;
          }
          // extraSpecialArgs;
        modules = [
          ./hosts/${hostname}/configuration.nix
          {nixpkgs.overlays = import ./overlays;}
          # Surgical DaVinci Resolve Studio 21 pin (see nixpkgs-davinci input). Lazy:
          # only forced on the host that actually uses davinci-resolve-studio
          # (battlestation), so other hosts don't evaluate the second nixpkgs.
          {
            nixpkgs.overlays = [
              (_final: _prev: {
                davinci-resolve-studio =
                  (import inputs.nixpkgs-davinci {
                    inherit system;
                    config.allowUnfree = true;
                  })
                  .davinci-resolve-studio;
              })
            ];
          }
        ];
      };

    # The RAM-only installer (iso/kexec.nix) for one architecture, with or
    # without linux-firmware (iso/kexec-vm.nix). See installer-kexec* below.
    mkInstallerKexec = system: vm:
      nixpkgs.lib.nixosSystem {
        specialArgs = {inherit inputs;};
        inherit system;
        modules = [./iso/kexec.nix] ++ nixpkgs.lib.optional vm ./iso/kexec-vm.nix;
      };
  in {
    nixosConfigurations = {
      lanstation = mkSystem "lanstation" {inherit self;};
      devbox = mkSystem "devbox" {};
      ephemeral = mkSystem "ephemeral" {};
      homelab = mkSystem "homelab" {inherit self;};
      simple = mkSystem "simple" {};
      battlestation = mkSystem "battlestation" {};
      broadcast = mkSystem "broadcast" {};
      openreturn = mkSystem "openreturn" {};
      livedata = mkSystem "livedata" {};
      ai = mkSystem "ai" {};
      tci-ai = mkSystem "tci-ai" {};
      camera-monitor = mkSystem "camera-monitor" {};

      # The Cobblemon Initiative dedicated servers.
      # tci-cloud   — Hetzner Cloud (US), the PUBLIC fleet: open hub, solo or co-op.
      # tci-private — local LAN box, internal soul-link (shared-fate) fleet.
      tci-cloud = mkSystem "tci-cloud" {};
      tci-private = mkSystem "tci-private" {};

      # Minimal public web server (Hetzner Cloud CPX02, x86_64): Caddy serves
      # every site under hosts/cala-web/sites. Deploy notes in its configuration.nix.
      cala-web = mkSystem "cala-web" {};

      # The broadcast proxy (Zima Board 2 at the office): the public sign-in
      # gateway in front of broadcast's mailroom dashboard and the way in for
      # remote feeds, both through a WireGuard tunnel. Takes the PRIVATE mailroom input and holds
      # no token for it: built on devbox as root, never on the box. The
      # runbook is the header of its configuration.nix.
      broadcast-proxy = mkSystem "broadcast-proxy" {};

      iso = nixpkgs.lib.nixosSystem {
        specialArgs = {inherit inputs;};
        system = "x86_64-linux";
        modules = [./iso/default.nix];
      };

      # The same installer as a RAM-only kexec image (no USB or ISO): what
      # `cala-reinstall` (modules/cala-reinstall, on every physical host) turns
      # a running host into. One per architecture (no host is aarch64 today; the
      # ARM image stays buildable for one), each in two flavours: the full
      # image carries linux-firmware for bare-metal NICs;
      # `vm` leaves it out, which is what fits a 4 GB cloud VM (cala-reinstall
      # picks it under systemd-detect-virt). `nix build .#installer-kexec` on a
      # host resolves to its own architecture via packages.<system> below.
      installer-kexec = mkInstallerKexec "x86_64-linux" false;
      installer-kexec-vm = mkInstallerKexec "x86_64-linux" true;
      installer-kexec-aarch64 = mkInstallerKexec "aarch64-linux" false;
      installer-kexec-vm-aarch64 = mkInstallerKexec "aarch64-linux" true;
    };

    formatter = {
      x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.alejandra;
    };

    # Per-host evaluation checks (run by `nix flake check`, or individually with
    # `nix build .#checks.x86_64-linux.<host>`). Forcing each host's
    # `toplevel.drvPath` fully evaluates its module tree — options, assertions,
    # removed/renamed-option errors, and infinite recursion — which is the class
    # of bug that is otherwise only found at rebuild time. Discarding the string
    # context means the check itself is just an `echo`, so this evaluates the
    # systems without realising (building) them. The microvm guests (media,
    # torrent) are validated transitively through `homelab`, whose evaluation
    # forces their toplevels via the vm-manager restart triggers. The aarch64
    # configurations (installer-kexec*-aarch64) are evaluated the same
    # way — their drvPath is just a string here, nothing is built for them.
    checks.${system} =
      builtins.mapAttrs (
        name: cfg:
          pkgs.runCommand "eval-${name}" {
            drv = builtins.unsafeDiscardStringContext cfg.config.system.build.toplevel.drvPath;
          } ''
            echo "$drv" > $out
          ''
      )
      self.nixosConfigurations;

    packages.x86_64-linux.default = self.nixosConfigurations.iso.config.system.build.isoImage;
    # The kexec images (bzImage/Image, initrd, cmdline) that cala-reinstall loads,
    # keyed by the architecture they run on, so `<flake>#installer-kexec[-vm]`
    # resolves to the right one on the host that runs it.
    packages.x86_64-linux.installer-kexec = self.nixosConfigurations.installer-kexec.config.system.build.calaKexec;
    packages.x86_64-linux.installer-kexec-vm = self.nixosConfigurations.installer-kexec-vm.config.system.build.calaKexec;
    packages.aarch64-linux.installer-kexec = self.nixosConfigurations.installer-kexec-aarch64.config.system.build.calaKexec;
    packages.aarch64-linux.installer-kexec-vm = self.nixosConfigurations.installer-kexec-vm-aarch64.config.system.build.calaKexec;
    # `nix build github:CalamooseLabs/cala-m-os#installer-tools` on a booted
    # installer = the current TUI + backend for its architecture (see installerTools).
    packages.x86_64-linux.installer-tools = installerTools "x86_64-linux";
    packages.aarch64-linux.installer-tools = installerTools "aarch64-linux";

    templates = import ./templates;

    devShells.${system}.default = import ./shell.nix {
      inherit inputs;
      inherit pkgs;
    };
  };
}
