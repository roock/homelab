# USB print/scan services. Commissioning: docs/servers/tintifax.md.
{ pkgs, ... }:

{
  services.printing = {
    enable = true;
    startWhenNeeded = false;
    # Bind even when the LAN address is not available yet at boot.
    listenAddresses = [ "0.0.0.0:631" ];
    allowFrom = [ "localhost" "10.25.1.0/24" ];
    browsing = true;
    defaultShared = true;
    webInterface = true;
    openFirewall = false;
  };

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    allowInterfaces = [ "end0" "lo" ];
    openFirewall = false;
    reflector = false;
    publish = {
      enable = true;
      addresses = true;
      userServices = true;
    };
  };

  services.ipp-usb.enable = true;
  # Keep the USB proxy local; only CUPS and scanservjs are shared.
  environment.etc."ipp-usb/ipp-usb.conf".text = ''
    [network]
    interface = loopback
  '';

  hardware.sane = {
    enable = true;
    # ipp-usb's NixOS module adds the sane-airscan backend.
    openFirewall = false;
  };
  services.saned.enable = false;

  services.scanservjs = {
    enable = true;
    settings = {
      host = "10.25.1.252";
      port = 8080;
    };
  };

  networking.firewall.interfaces.end0 = {
    allowedTCPPorts = [ 631 8080 ];
    allowedUDPPorts = [ 5353 ];
  };

  environment.systemPackages = with pkgs; [
    avahi
    cups
    ipp-usb
    sane-backends
    usbutils
  ];
}
