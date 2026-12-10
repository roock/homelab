{ config, pkgs, unstable, ... }:

{
  users.users.roock = {
    extraGroups = [ "networkmanager" "wheel" "scanner" ];
    packages = with pkgs; [
      anydesk
      brave
      firefox
      unstable.github-copilot-cli
      kdePackages.krdc
      kdePackages.skanlite
      libreoffice-qt6-fresh
      libva-utils # for vlc playback
      microsoft-edge
      mplayer
      obsidian
      opkssh
      pinentry-qt
      rsnapshot
      spotify
      stretchly
      solidtime-desktop
      tailscale
      vlc
      widevine-cdm
    ];
  };

  home-manager.users.roock = { config, pkgs, inputs, ... }:
  {
    programs.vscode = {
      enable = true;
      # https://wiki.nixos.org/wiki/FAQ/Pinning_Nixpkgs
      package = unstable.vscode;
    };
    services.gpg-agent = {
      enable = true;
      enableExtraSocket = true;
      enableSshSupport = true;

    };
  };

  environment.shellInit = ''
    gpg-connect-agent /bye
    export SSH_AUTH_SOCK=$(gpgconf --list-dirs agent-ssh-socket)
  '';

  programs.gnupg.agent.enable = true;
  programs.gnupg.agent.enableSSHSupport = true;
  programs.gnupg.agent.pinentryPackage = pkgs.pinentry-qt;
  #services.gpg-agent = {
  #  enable = true;
  #}

  # Enable printing and scanning of documents.
  hardware.sane.enable = true;
  services.saned.enable = true;
  hardware.sane.extraBackends = [ pkgs.sane-backends  pkgs.hplipWithPlugin];
  services.printing.enable = true;
  services.printing.drivers = [ pkgs.hplipWithPlugin ];

  # Enable the X11 windowing system.
  # You can disable this if you're only using the Wayland session.
  services.xserver.enable = true;

  # Enable the KDE Plasma Desktop Environment.
  services.displayManager.sddm.enable = true;
  services.desktopManager.plasma6.enable = true;

  # Enable touchpad support (enabled default in most desktopManager).
  # services.libinput.enable = true;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "at";
    variant = "";
  };

  # Use same config for linux console
  console.useXkbConfig = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    #jack.enable = true;

    # use the example session manager (no others are packaged yet so this is enabled by default,
    # no need to redefine it in your config for now)
    #media-session.enable = true;
  };

  # for obsidian
  nixpkgs.config.permittedInsecurePackages = [
    "electron-41.10.7"
  ];

  fonts.packages = [
    pkgs.nerd-fonts._0xproto
    pkgs.nerd-fonts.droid-sans-mono
    pkgs.nerd-fonts.hack
    pkgs.nerd-fonts.meslo-lg
    pkgs.nerd-fonts.ubuntu-sans
    pkgs.nerd-fonts.ubuntu-mono
  ];

}

