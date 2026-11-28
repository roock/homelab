# Trusted LAN TLS. Secret entry and deployment: docs/servers/tinifax-tls.md.
{ config, lib, pkgs, ... }:

let
  cupsHost = "tintifax.pertl.cloud";
  scanHost = "scan.pertl.cloud";
  cupsCert = config.security.acme.certs.${cupsHost}.directory;
in
{
  sops = {
    defaultSopsFile = ../../../secrets/tintifax.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    # Decrypt using only the host's age recipient, not SSH-derived PGP keys.
    gnupg.sshKeyPaths = [ ];
    secrets.cloudflare_dns_api_token = {
      mode = "0400";
      restartUnits = [
        "acme-order-renew-${cupsHost}.service"
        "acme-order-renew-${scanHost}.service"
      ];
    };
  };

  security.acme = {
    acceptTerms = true;
    defaults = {
      email = "roman@pertl.org";
      dnsProvider = "cloudflare";
      # Public challenge lookups must not use a split-horizon LAN DNS zone.
      dnsResolver = "1.1.1.1:53";
      enableDebugLogs = false;
      credentialFiles.CF_DNS_API_TOKEN_FILE =
        config.sops.secrets.cloudflare_dns_api_token.path;
    };
    certs = {
      ${cupsHost}.reloadServices = [ "cups.service" ];
      ${scanHost}.group = "nginx";
    };
  };

  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;
    virtualHosts.${scanHost} = {
      onlySSL = true;
      useACMEHost = scanHost;
      listen = [ { addr = "0.0.0.0"; port = 443; ssl = true; } ];
      extraConfig = ''
        allow 127.0.0.1;
        allow 10.25.1.0/24;
        deny all;
        client_max_body_size 100m;
      '';
      locations."/" = {
        proxyPass = "http://127.0.0.1:8080";
        extraConfig = ''
          proxy_read_timeout 600s;
          proxy_send_timeout 600s;
          # Stream downloads; do not spool scanned documents into proxy temp files.
          proxy_buffering off;
          proxy_max_temp_file_size 0;
        '';
      };
    };
  };

  services.printing.extraFilesConf = ''
    ServerKeychain /var/lib/cups/ssl
    CreateSelfSignedCerts No
  '';

  # CUPS 2.4's GnuTLS backend reads <ServerName>.crt and <ServerName>.key.
  # Use stable ACME paths so renewals need no private-key copy in the Nix store.
  systemd.services.cups = {
    requires = [ "acme-${cupsHost}.service" ];
    after = [ "acme-${cupsHost}.service" ];
    preStart = lib.mkAfter ''
      ${pkgs.coreutils}/bin/ln -sfn ${cupsCert}/fullchain.pem /var/lib/cups/ssl/${cupsHost}.crt
      ${pkgs.coreutils}/bin/ln -sfn ${cupsCert}/key.pem /var/lib/cups/ssl/${cupsHost}.key
    '';
  };
}
