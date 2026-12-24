# Base system and services
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  boot.loader = {
    efi.canTouchEfiVariables = true;
    grub = {
      enable = true;
      efiSupport = true;
      device = "nodev";
      useOSProber = true; # detect Windows
      configurationLimit = 5;
    };
  };

  networking.networkmanager = {
    enable = true;
    settings.connection."ethernet.wake-on-lan" = "64";
  };
  networking.firewall = {
    allowedUDPPorts = [ 4242 ]; # lan-mouse
    allowedTCPPorts = [ 8010 ]; # gnome-network-displays chromecast stream
  };
  services.avahi.enable = true; # gnome-network-displays finds chromecasts

  systemd.network.links."50-wol" = {
    matchConfig.Type = "ether";
    linkConfig.WakeOnLan = "magic";
  };

  nix = {
    settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    optimise.automatic = true;
  };
  nixpkgs = {
    config.allowUnfree = true;
    overlays = [
      inputs.niri.overlays.niri
      inputs.rust-overlay.overlays.default
      inputs.nix-vscode-extensions.overlays.default
      (final: prev: {
        # show webp in Nautilus
        # sushi wrapper pins GDK_PIXBUF_MODULE_FILE to the librsvg cache only
        sushi = prev.sushi.overrideAttrs (old: {
          preFixup = (old.preFixup or "") + ''
            gappsWrapperArgs+=(--set GDK_PIXBUF_MODULE_FILE "${
              final.gnome._gdkPixbufCacheBuilder_DO_NOT_USE {
                extraLoaders = [
                  final.librsvg
                  final.webp-pixbuf-loader
                ];
              }
            }")
          '';
        });
        # chromecast casting: fixed stream port for the firewall, and niri's dmabuf-only screencasts
        gnome-network-displays = prev.gnome-network-displays.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ ../pkgs/gnome-network-displays-cast.patch ];
        });
        # TODO: nixpkgs still pins the old hash
        pureref = prev.pureref.override {
          runCommand =
            name: env:
            final.runCommand name (
              env // { outputHash = "sha256-KV/QougrdvdPloulhzmkchPtMPOvkuiwvob3vQDX/4Y="; }
            );
        };
        term = final.callPackage ../pkgs/term.nix {
          src = inputs.term;
          craneLib = (inputs.crane.mkLib final).overrideToolchain (
            final.rust-bin.fromRustupToolchainFile "${inputs.term}/rust-toolchain.toml"
          );
        };
      })
      # goxel's Makefile hardcodes -Werror and the newer gcc trips on its code
      (_final: prev: {
        goxel = prev.goxel.overrideAttrs (old: {
          NIX_CFLAGS_COMPILE = (old.NIX_CFLAGS_COMPILE or "") + " -Wno-error";
        });
      })
      # TODO: remove once flake updated https://github.com/sodiboo/niri-flake/issues/1851
      # niri-unstable asserts libdisplay-info 0.2.0, which nixpkgs has dropped
      (final: prev: {
        libdisplay-info_0_2 = prev.libdisplay-info.overrideAttrs {
          version = "0.2.0";
          src = final.fetchFromGitLab {
            domain = "gitlab.freedesktop.org";
            owner = "emersion";
            repo = "libdisplay-info";
            tag = "0.2.0";
            hash = "sha256-6xmWBrPHghjok43eIDGeshpUEQTuwWLXNHg7CnBUt3Q=";
          };
        };
      })
    ];
  };

  time.timeZone = "Europe/Amsterdam";
  i18n.defaultLocale = "en_GB.UTF-8";

  console = {
    useXkbConfig = true;
    earlySetup = true;
    packages = [ pkgs.terminus_font ];
    font = lib.mkDefault "ter-v32n"; # Better for 4k
  };

  services = {
    xserver.xkb = {
      layout = "us";
      variant = "altgr-intl";
    };
    libinput.enable = true;
    openssh = {
      enable = true;
      authorizedKeysFiles = [ ".ssh/id_ed25519.pub" ]; # your own key can log in
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };
    udev.packages = [
      pkgs.platformio-core.udev # non-root usb with dialout
      pkgs.brightnessctl # brightness settings with video
      (pkgs.writeTextDir "lib/udev/rules.d/70-tabletdriver.rules" ''
        SUBSYSTEM=="usb", ATTR{idVendor}=="28bd", ATTR{idProduct}=="091b", TAG+="uaccess"
      '') # xp-pen artist 22r pro usb access
    ];
    fwupd.enable = true; # firmware updates
    gvfs.enable = true; # nautilus virtual fs for trash, mtp and network
    gnome.sushi.enable = true; # nautilus space preview
    udisks2.enable = true; # mounting
    syncthing = {
      enable = true;
      user = config.user.name;
      dataDir = config.users.users.${config.user.name}.home;
      configDir = "${config.users.users.${config.user.name}.home}/.local/state/syncthing";
      openDefaultPorts = true;
    };
    blueman.enable = true; # bluetooth applet
    gnome.gnome-keyring.enable = true; # secret storage for libsecret apps
    hardware.openrgb.enable = true;
    pipewire = {
      enable = true;
      alsa = {
        enable = true;
        support32Bit = true; # wine
      };
      pulse.enable = true;
      # The bridge exposes PipeWire-System and PipeWire-RT-Event as ALSA seq
      # ports that Wine lists as MIDI inputs but can't open, which makes FL
      # Studio report "failed to open device" on startup. Hardware MIDI is
      # kernel seq and is unaffected.
      wireplumber.extraConfig."51-no-alsa-midi-bridge"."wireplumber.profiles".main."monitor.alsa-midi" =
        "disabled";
    };
  };

  programs = {
    niri = {
      enable = true;
      package = pkgs.niri-unstable;
    };
    steam = {
      enable = true;
      extraCompatPackages = [ pkgs.proton-ge-bin ];
      protontricks.enable = true;
      extest.enable = true; # steam input on wayland
      remotePlay.openFirewall = true;
      localNetworkGameTransfers.openFirewall = true;
    };
    gamemode.enable = true; # gamemoderun %command%
    gamescope.enable = true;
    ssh.knownHosts = {
      github = {
        hostNames = [ "github.com" ];
        publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
      };
      forgejo = {
        hostNames = [ "[git.blahajresidence.nl]:2222" ];
        publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEbzDrnHR2L3eqZzdVNE2cv2oWilnY3/7G+HGHUVOVqZ";
      };
    };
    dconf.enable = true; # settings backend for GTK apps
    virt-manager.enable = true;
    wireshark = {
      enable = true;
      package = pkgs.wireshark;
    };
    nix-ld.enable = true; # allows prebuilt binaries (steam etc)
    appimage = {
      enable = true;
      binfmt = true;
    };
  };

  environment = {
    # niri leaks VRAM on nvidia unless the driver stops holding freed buffers
    etc."nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json".text =
      builtins.toJSON {
        rules = [
          {
            pattern = {
              feature = "procname";
              matches = "niri";
            };
            profile = "Limit Free Buffer Pool On Wayland Compositors";
          }
        ];
        profiles = [
          {
            name = "Limit Free Buffer Pool On Wayland Compositors";
            settings = [
              {
                key = "GLVidHeapReuseRatio";
                value = 0;
              }
            ];
          }
        ];
      };

    sessionVariables = {
      NIXOS_OZONE_WL = "1"; # electron and chromium apps use wayland
      _JAVA_AWT_WM_NONREPARENTING = "1"; # so java swing apps don't draw blank
      WINEDLLOVERRIDES = "winemenubuilder.exe=d"; # no wine .desktop files in the app menu
    };

    # the Mixxx wrapper in hardware.ddj-flx10.package points --resource-path here
    pathsToLink = [ "/share/mixxx" ];
  };

  security = {
    polkit = {
      enable = true; # no mount privilege prompt
      extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (action.id == "org.freedesktop.udisks2.filesystem-mount-system" && subject.local && subject.active) {
            return polkit.Result.YES;
          }
        });
      '';
    };
    rtkit.enable = true; # no audio stuttering
    # WineASIO locks its memory, the default 8 MiB memlock limit makes FL
    # Studio's own allocations fail once the driver loads
    pam.loginLimits = [
      {
        domain = "@audio";
        type = "-";
        item = "memlock";
        value = "unlimited";
      }
      {
        domain = "@audio";
        type = "-";
        item = "rtprio";
        value = "95";
      }
      {
        domain = "@audio";
        type = "-";
        item = "nice";
        value = "-19";
      }
    ];
    pam.services.greetd.enableGnomeKeyring = true; # unlock keyring at login
  };

  zramSwap.enable = true; # compressed swap in RAM

  documentation.nixos.enable = false;

  hardware = {
    bluetooth.enable = true;
    keyboard.qmk.enable = true; # udev rules for flashing qmk keyboards
    uinput.enable = true; # virtual input devices for tabletdriver
    ddj-flx10.enable = true; # Mixxx fork, udev rules, settings/unlock on plug-in
    # give Mixxx controller mappings absolute path, and PipeWire's libjack like pw-jack
    ddj-flx10.package =
      let
        mixxx = inputs.mixxx-flx10.packages.${pkgs.stdenv.hostPlatform.system}.mixxx-flx10;
      in
      pkgs.symlinkJoin {
        name = "mixxx-flx10-wrapped";
        paths = [ mixxx ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/mixxx \
            --add-flags "--resource-path /run/current-system/sw/share/mixxx/" \
            --prefix LD_LIBRARY_PATH : ${pkgs.pipewire.jack}/lib
        '';
      };
  };

  systemd.tmpfiles.rules = [
    "d /home/${config.user.name}/source 0755 ${config.user.name} users -"
  ];

  virtualisation.libvirtd.enable = true;

  users.users.${config.user.name} = {
    isNormalUser = true;
    extraGroups = [
      "wheel" # sudo access
      "networkmanager" # manage network connections without root
      "dialout" # serial ports for microcontrollers
      "video" # backlight and devices
      "audio" # direct audio
      "render" # GPU compute
      "kvm" # hardware virtualisation
      "libvirtd" # libvirt virtual machine management
      "wireshark" # packet capture without root
    ];
  };

  system.stateVersion = "26.05";
}
