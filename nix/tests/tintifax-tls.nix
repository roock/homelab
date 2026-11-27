# Evaluation regressions plus ciphertext-only checks; no host keys are needed.
{ config, pkgs, lib }:

let
  cupsHost = "tintifax.pertl.cloud";
  scanHost = "scan.pertl.cloud";
  tokenPath = config.sops.secrets.cloudflare_dns_api_token.path;
  vhost = config.services.nginx.virtualHosts.${scanHost};
  certs = config.security.acme.certs;
  has = lib.hasInfix;
in
assert config.networking.domain == "pertl.cloud";
assert config.services.printing.listenAddresses == [ "0.0.0.0:631" ];
assert !config.services.printing.stateless;
assert !config.services.printing.openFirewall;
assert has "Encryption Required" config.services.printing.extraConf;
assert has "DNSSDHostName ${cupsHost}" config.services.printing.extraConf;
assert has "Allow 10.25.1.0/24" config.services.printing.extraConf;
assert has "CreateSelfSignedCerts No" config.services.printing.extraFilesConf;
assert has "${certs.${cupsHost}.directory}/fullchain.pem" config.systemd.services.cups.preStart;
assert has "${certs.${cupsHost}.directory}/key.pem" config.systemd.services.cups.preStart;
assert builtins.elem "acme-${cupsHost}.service" config.systemd.services.cups.requires;
assert config.services.scanservjs.settings.host == "127.0.0.1";
assert config.services.scanservjs.settings.port == 8080;
assert config.services.ipp-usb.enable;
assert has "interface = loopback" config.environment.etc."ipp-usb/ipp-usb.conf".text;
assert vhost.onlySSL && vhost.useACMEHost == scanHost;
assert vhost.locations."/".proxyPass == "http://127.0.0.1:8080";
assert has "allow 10.25.1.0/24;" vhost.extraConfig && has "deny all;" vhost.extraConfig;
assert has "proxy_read_timeout 600s;" vhost.locations."/".extraConfig;
assert has "proxy_buffering off;" vhost.locations."/".extraConfig;
assert config.sops.age.sshKeyPaths == [ "/etc/ssh/ssh_host_ed25519_key" ];
assert config.sops.secrets.cloudflare_dns_api_token.mode == "0400";
assert lib.all (cert:
  cert.dnsProvider == "cloudflare"
  && cert.credentialFiles.CF_DNS_API_TOKEN_FILE == tokenPath
  && cert.email == "roman@pertl.org"
  && !cert.enableDebugLogs
) [ certs.${cupsHost} certs.${scanHost} ];
assert builtins.elem "cups.service" certs.${cupsHost}.reloadServices;
assert builtins.elem "nginx.service" certs.${scanHost}.reloadServices;
assert certs.${scanHost}.group == "nginx";
assert config.networking.firewall.enable && !config.networking.nftables.enable;
assert lib.all (port: !(builtins.elem port config.networking.firewall.allowedTCPPorts)) [ 443 631 8080 ];
assert lib.all (port: !(builtins.elem port config.networking.firewall.interfaces.end0.allowedTCPPorts)) [ 443 631 8080 ];
assert has "-i end0 -s 10.25.1.0/24" config.networking.firewall.extraCommands;
assert has "--dports 443,631" config.networking.firewall.extraCommands;
pkgs.runCommand "tintifax-tls-check" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
  grep -q '^cloudflare_dns_api_token: ENC\[AES256_GCM,' ${config.sops.defaultSopsFile}
  grep -q 'fp: D8A7177D498A7FFB5BD89F01DA13AB53FDB20838' ${config.sops.defaultSopsFile}
  grep -q 'recipient: age1w0wtm3c96xnqd766hxu8z6aca647l5zvg2nch6ex3vjt3scu09rq8mjgfj' ${config.sops.defaultSopsFile}
  touch "$out"
''
