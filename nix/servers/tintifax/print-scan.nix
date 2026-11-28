# USB print/scan services. Commissioning: docs/servers/tintifax.md.
{ config, lib, pkgs, ... }:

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
    # Keep the upstream default policy, but require TLS on every remote request.
    # The Unix socket remains available for local administration; ipp-usb is an
    # outbound backend connection and is unaffected by this incoming policy.
    extraConf = lib.mkForce ''
      ServerName tintifax.pertl.cloud
      ServerAlias tintifax localhost
      DNSSDHostName tintifax.pertl.cloud
      DefaultEncryption Required
      SSLOptions MinTLS1.2
      DefaultAuthType Basic

      <Location />
        Encryption Required
        Order allow,deny
        ${config.services.printing.allowFrom}
      </Location>
      <Location /admin>
        Encryption Required
        Order allow,deny
        ${config.services.printing.allowFrom}
      </Location>
      <Location /admin/conf>
        Encryption Required
        AuthType Basic
        Require user @SYSTEM
        Order allow,deny
        ${config.services.printing.allowFrom}
      </Location>
      <Policy default>
        <Limit Send-Document Send-URI Hold-Job Release-Job Restart-Job Purge-Jobs Set-Job-Attributes Create-Job-Subscription Renew-Subscription Cancel-Subscription Get-Notifications Reprocess-Job Cancel-Current-Job Suspend-Current-Job Resume-Job CUPS-Move-Job>
          Require user @OWNER @SYSTEM
          Order deny,allow
        </Limit>
        <Limit Pause-Printer Resume-Printer Set-Printer-Attributes Enable-Printer Disable-Printer Pause-Printer-After-Current-Job Hold-New-Jobs Release-Held-New-Jobs Deactivate-Printer Activate-Printer Restart-Printer Shutdown-Printer Startup-Printer Promote-Job Schedule-Job-After CUPS-Add-Printer CUPS-Delete-Printer CUPS-Add-Class CUPS-Delete-Class CUPS-Accept-Jobs CUPS-Reject-Jobs CUPS-Set-Default>
          AuthType Basic
          Require user @SYSTEM
          Order deny,allow
        </Limit>
        <Limit Cancel-Job CUPS-Authenticate-Job>
          Require user @OWNER @SYSTEM
          Order deny,allow
        </Limit>
        <Limit All>
          Order deny,allow
        </Limit>
      </Policy>
    '';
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
      host = "127.0.0.1";
      port = 8080;
    };
  };

  networking.firewall.interfaces.end0 = {
    allowedUDPPorts = [ 5353 ];
  };

  # Unlike interface-wide openings, these reject routed guest/WAN sources too.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -i end0 -s 10.25.1.0/24 -p tcp -m multiport --dports 443,631 -j nixos-fw-accept
  '';
  networking.firewall.extraStopCommands = ''
    iptables -D nixos-fw -i end0 -s 10.25.1.0/24 -p tcp -m multiport --dports 443,631 -j nixos-fw-accept 2>/dev/null || true
  '';

  environment.systemPackages = with pkgs; [
    avahi
    cups
    ipp-usb
    sane-backends
    usbutils
  ];
}
