# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{
  self,
  inputs,
  ...
}:
{
  flake.nixosModules.default =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;
    in
    {
      imports = [
        self.nixosModules.common
      ];

      nixpkgs.overlays = [
        self.overlays.alacritty
        self.overlays.kitty
        self.overlays.neovim
      ];

      boot.binfmt.emulatedSystems = builtins.filter (x: x != system) [
        "aarch64-linux"
        "x86_64-linux"
      ];

      hardware.acpilight.enable = true;

      services.fwupd.enable = true;
      services.fwupd.extraRemotes = [ "lvfs-testing" ];

      services.gpm.enable = true;

      # Bootloader.
      boot.supportedFilesystems = [ "ntfs" ];
      boot.loader.systemd-boot.enable = lib.mkDefault true;
      boot.loader.systemd-boot.consoleMode = lib.mkDefault "auto";
      boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;

      services.power-profiles-daemon.enable = lib.mkDefault true;

      powerManagement.enable = true;

      networking.firewall.enable = lib.mkDefault true;
      networking.firewall = {
        allowedUDPPorts = [ ]; # For device discovery
      };

      services.resolved = {
        enable = true;
        settings.Resolve.LLMNR = true;
        settings.Resolve.MulticastDNS = "resolve";
      };

      services.avahi.settings = {
        publish.publish-domain = true;
        publish.publish-workstation = true;
        publish.publish-hinfo = true;
        publish.publish-addresses = true;
      };

      networking = {
        networkmanager = {
          enable = lib.mkDefault true;
          dns = "systemd-resolved";
          connectionConfig = {
            "connection.mdns" = 1;
          };
          wifi.backend = "iwd";
          wifi.powersave = false;
        };
      };
      systemd.network.wait-online.enable = lib.mkDefault (!config.networking.networkmanager.enable);
      # Configure network proxy if necessary
      # networking.proxy.default = "http://user:password@proxy:port/";
      # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

      # Set your time zone.
      # time.hardwareClockInLocalTime = lib.mkDefault true;
      # services.automatic-timezoned.enable = lib.mkDefault false;

      # Select internationalisation properties.
      i18n.inputMethod = {
        type = "ibus";
        enable = true;
        # enableGtk2 = true;
        enableGtk3 = true;
        ibus.engines = with pkgs.ibus-engines; [
          chewing
        ];
        ibus.waylandFrontend = true;
      };

      # Enable the X11 windowing system.
      # services.xserver.enable = true;

      # Configure keymap in X11
      services.xserver.xkb = {
        layout = "us,tw";
      };

      # Enable bluetooth
      hardware.bluetooth = {
        enable = true;
        powerOnBoot = true;
        settings = {
          General = {
            # Enable = "Source,Sink,Media,Socket";
            ControllerMode = "dual";
            Experimental = true;
            KernelExperimental = true; # Enables ISO sockets required for LE Audio / LC3
          };
        };
      };
      hardware.bluetooth.package = pkgs.bluez.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/device.c \
            --replace-fail \
              'if (device->auto_connect && !device->trusted) {' \
              'if (device->auto_connect &&
                  (!device->trusted ||
                  (btd_device_has_uuid(device,
                      "0000184e-0000-1000-8000-00805f9b34fb") &&
                   btd_device_has_uuid(device,
                      "00001850-0000-1000-8000-00805f9b34fb")))) {'
        '';
      });
      services.blueman.enable = true;

      security.rtkit.enable = true;

      # security.tpm2.enable = true;
      # security.tpm2.abrmd.enable = true;
      # security.tpm2.pkcs11.enable = true;
      # security.tpm2.tctiEnvironment.enable = true;

      # hardware.pulseaudio.enable = false;
      # services.pipewire.socketActivation = true;
      # services.pipewire.systemWide = true;
      services.pipewire = {
        enable = true;
        audio.enable = true;
        alsa.enable = true;
        alsa.support32Bit = true;
        pulse.enable = true;
        wireplumber.enable = true;
        # jack.enable = true;
      };

      # Enable touchpad support (enabled default in most desktopManager).
      services.libinput = {
        enable = true;
        mouse.additionalOptions = "Option \"HighResolutionWheelScrolling\" \"false\"\n";
      };

      fonts = {
        enableDefaultPackages = true;
        packages = with pkgs; [
          nerd-fonts.hack
          corefonts
          noto-fonts-cjk-sans
          noto-fonts-cjk-serif
          noto-fonts-color-emoji
          wqy_zenhei
          wqy_microhei
          # vista-fonts-cht
          font-awesome
          cantarell-fonts
          liberation_ttf
        ];

        fontconfig = {
          enable = true;
          defaultFonts = {
            serif = [
              "Noto Serif CJK TC"
              "Ubuntu"
            ];
            sansSerif = [
              "Noto Sans CJK TC"
              "Ubuntu"
            ];
            monospace = [
              "Noto Sans Mono CJK TC"
              "Ubuntu"
            ];
            emoji = [ "Noto Color Emoji" ];
          };
        };
      };

      # Define a user account. Don't forget to set a password with ‘passwd’.

      services.usbmuxd.enable = true;

      # Allow unfree packages
      # List packages installed in system profile. To search, run:
      # $ nix search wget
      environment.systemPackages = with pkgs; [
        # firefox
        kitty
        alacritty
        socat
        gparted
        adwaita-icon-theme
        git-filter-repo
        inputs.agenix.packages.${system}.default
        gcc
        conntrack-tools
        man-pages
        man-pages-posix
      ];

      # environment.variables.KITTY_CONFIG_DIRECTORY = "/etc/kitty";
      # environment.etc."kitty/kitty.conf" = {
      #   enable = true;
      #   source = ../programs/kitty/kitty.conf;
      # };

      documentation.enable = true;
      documentation.man.enable = true;
      documentation.man.cache.enable = true;
      documentation.man.cache.generateAtRuntime = true;
      documentation.dev.enable = true;
      documentation.doc.enable = true;
      documentation.info.enable = true;
      documentation.nixos.enable = true;
      documentation.nixos.checkRedirects = true;

      programs.localsend.enable = true;
      programs.localsend.openFirewall = true;

      environment.variables = {
        # QT_IM_MODULE = "ibus";
        # GTK_IM_MODULE = "ibus";
        # XMODIFIERS = "@im=ibus";
      };

      # Some programs need SUID wrappers, can be configured further or are
      # started in user sessions.
      programs.mtr.enable = true;

      # Enable the Locate
      services.locate = {
        enable = true;
        package = pkgs.plocate;
        interval = "hourly";
        # prunePaths = [ "/media/alex800121" ];
      };

      qt.enable = true;
    };
}
