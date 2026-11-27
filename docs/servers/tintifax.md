# tintifax: USB print and scan server

## Scope and status

Target: share an **Epson EcoTank ET-2925 connected by USB** using native NixOS
services: CUPS for printing, Avahi for discovery, SANE for scanner access, and
scanservjs for browser-based scanning. Kubernetes is not involved.

The driverless service configuration is implemented in
[`nix/servers/tintifax/print-scan.nix`](../../nix/servers/tintifax/print-scan.nix)
and imported by tintifax's host configuration. USB IPP/eSCL discovery and HTTPS
access to both the CUPS and scanservjs UIs have been confirmed on tintifax. Full
IPPS printing and scan/download acceptance, certificate-chain/renewal checks, and
the remaining network/reboot checks are not yet recorded here.

The configuration evaluates to a tintifax system derivation at the pinned
revision without failed NixOS assertions. The classic fallback's print drivers
are declared available for ARM64, but that fallback is not enabled. The
end-to-end hardware acceptance items still pending are listed below.

| Item | Value |
| --- | --- |
| Host | `tintifax.pertl.cloud` |
| IPv4 / interface | `10.25.1.252/24` / `end0` |
| mDNS name | `tintifax.local` (same multicast network only) |
| Evaluated host platform | `aarch64-linux` |
| Shared print queue | `Epson_ET_2925` |
| Client print URI | `ipps://tintifax.pertl.cloud:631/printers/Epson_ET_2925` |
| CUPS web UI | `https://tintifax.pertl.cloud:631` |
| Scan UI | `https://scan.pertl.cloud` |

LAN DNS must resolve both TLS hostnames to the address above. Use the certified
hostnames, not the IP or `.local`, for TLS connections. Avahi does not create
records in the `pertl.cloud` DNS zone. Cloudflare service records must be DNS-only.

## Compatibility gate: choose the USB transport

Do not infer USB support from Wi-Fi/AirPrint support or a similar Epson model.
Record the actual USB product ID, detected model, and successful backend here
after commissioning.

1. **Try driverless USB first.** If the device exposes IPP-over-USB (USB interface
   class/subclass/protocol `7/1/4`), `ipp-usb` can proxy it to loopback IPP. If it
   also exposes eSCL scanning through that transport, `sane-airscan` can scan it.
   This avoids Epson binary drivers and works with ARM64-capable packages.
2. **If either function is missing, test classic USB mode** as described below.
   CUPS needs a matching Epson PPD/filter; SANE needs a backend that actually
   supports this model/USB ID. Printing and scanning are separate acceptance tests.
3. **ARM64 limitation:** in the repository's pinned nixpkgs revision
   `0dc498bfe49baeb18b0f9891e800b53bb2603193`, `pkgs.epsonscan2` declares only
   `x86_64-linux` support. Do not add it to tintifax or bypass the platform check
   with `allowUnsupportedSystem`. If neither driverless scanning nor an existing
   ARM64 SANE backend works, USB scanning is blocked pending a tested ARM64 driver
   integration or an explicit hardware/architecture decision. A working CUPS
   queue alone does not complete this setup.

## Network and security policy

The configuration assumes `end0` is a **trusted LAN**. TCP 443/631 firewall rules
require both `end0` and source subnet `10.25.1.0/24`; Nginx and CUPS also enforce
LAN ACLs. Keep router/VLAN anti-spoofing protections and do not port-forward these
services. SSH remains unchanged; mDNS remains interface-scoped.

| Port | Exposure | Purpose |
| --- | --- | --- |
| TCP 22 | Existing SSH rule | Administration; unchanged |
| TCP 631 | `10.25.1.0/24` on `end0` | CUPS HTTPS/IPPS queue |
| UDP 5353 | `end0` | Avahi mDNS/DNS-SD |
| TCP 443 | `10.25.1.0/24` on `end0` | Nginx HTTPS scan UI/API |
| TCP 8080 | Loopback only | scanservjs backend |
| ipp-usb allocated port(s) | Loopback only | Internal IPP/eSCL proxy; do not open to LAN |
| TCP 6566 | Closed | No `saned` network service required |

ipp-usb 0.9.33 may show `*:60000` in `ss` even with `interface = loopback`:
it creates a wildcard IPv4/IPv6 listener and filters accepted connections to
loopback. Check `/etc/ipp-usb/ipp-usb.conf` for `interface = loopback`; do not
interpret the wildcard display alone as proof that remote clients can use it.
Keep its allocated ports out of firewall openings and verify from a LAN client
that the USB proxy is not reachable directly.

- Treat scanservjs as unauthenticated: LAN users can operate the scanner and may
  access retained documents. HTTPS encrypts transport but does not authenticate
  users. Proxy authentication is not configured.
- For recovery, use `ssh -L 8080:127.0.0.1:8080 roock@tintifax.pertl.cloud` and
  open `http://localhost:8080` locally; traffic crosses the network inside SSH.
- The CUPS web UI is enabled at `https://tintifax.pertl.cloud:631`, restricted by
  the LAN/CUPS ACLs. Administrative changes require a CUPS-authorized system
  account (for example, a member of `wheel` or `lpadmin`); local `sudo lpadmin`
  remains available via the Unix socket. Clients print using TLS without individual
  authentication. The loopback IPP connection from CUPS to ipp-usb is unchanged.
- CUPS listens on all IPv4 addresses (`0.0.0.0:631`) so it can start before
  Ethernet has its LAN address. LAN access is restricted by source/interface firewall
  rules and CUPS ACL for `10.25.1.0/24`; review exposure if other interfaces or
  firewall rules are added. This does not enable an IPv6 listener.
- Avahi reflection between networks is disabled. mDNS discovery is link-local;
  routed clients should use the explicit print URI and scan URL.
- Avahi advertises the CUPS printer. It does **not** make a raw SANE USB scanner
  into an AirScan server; remote scanning here is through scanservjs.

## NixOS module

[`print-scan.nix`](../../nix/servers/tintifax/print-scan.nix) is the source of truth
for these services. It is already imported in
`nix/servers/tintifax/configuration.nix`; no manual configuration copy is needed.
The active configuration uses the driverless USB transport. No printer queue is
declared in Nix; the shared Epson queue is created imperatively after confirming
the USB/IPP endpoint, as described below.

[`tls.nix`](../../nix/servers/tintifax/tls.nix) configures sops-nix runtime
credentials, Cloudflare DNS-01 ACME, native CUPS certificate integration, and
the Nginx HTTPS proxy. These NixOS modules are the source of truth; refer to them
rather than maintaining a second configuration copy in this guide.

The scanservjs NixOS module creates its service account, adds it to `scanner` and
`lp`, supplies the SANE environment, and uses `/var/lib/scanservjs` as its working
directory. No root-run scan service, manual group changes, or privileged USB
container is needed. A successful root-only scan is not sufficient verification.

### Build and apply

Run from the repository root on tintifax (or use an ARM64 builder for the build).
Review changes first; rebuilding switches the whole host configuration, not just
these services. Keep an existing SSH session open.

```bash
git add nix/flake.nix nix/flake.lock nix/servers/tintifax nix/tests/tintifax-tls.nix \
  .sops.yaml secrets/tintifax.yaml docs/servers/tintifax.md
nix flake check ./nix
nix build ./nix#nixosConfigurations.tintifax.config.system.build.toplevel
sudo nixos-rebuild test --flake ./nix#tintifax
```

New module files must be git-tracked for flake evaluation. `test` activates the
configuration without making it the boot default. After passing the tests below:

```bash
sudo nixos-rebuild switch --flake ./nix#tintifax
```

### TLS secrets, certificates, and recovery

HTTPS access is confirmed. Before declaring TLS fully commissioned, verify that
the served certificates are the intended production ACME certificates, confirm
renewal/reload works, and complete the IPPS, LAN restriction, and reboot checks
below. HTTPS provides transport encryption, not scanservjs authentication.

#### Secret and host-key prerequisites

- The Cloudflare token belongs only in encrypted `secrets/tintifax.yaml`, never
  in chat, plaintext Git files, or the Nix store. Create a token scoped to the
  `pertl.cloud` zone with **Zone / DNS / Edit** and **Zone / Zone / Read**.
- The SOPS recipients are the administrator PGP key
  `D8A7177D498A7FFB5BD89F01DA13AB53FDB20838` and the tintifax age recipient
  `age1w0wtm3c96xnqd766hxu8z6aca647l5zvg2nch6ex3vjt3scu09rq8mjgfj`, in the
  same key group. The age recipient was derived from the host public key in
  `.sops.yaml`; verify it matches tintifax before relying on host decryption:

  ```text
  ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOGjsuYzVah6HgZaeTadse7XjvNnxpjk0/1gBU3uWdWj root@nixos
  ```

  ```bash
  sudo ssh-keygen -y -f /etc/ssh/ssh_host_ed25519_key
  gpg --list-keys D8A7177D498A7FFB5BD89F01DA13AB53FDB20838
  gpg --card-status
  ```

  Compare the SSH key type and base64 payload (the comment may differ). Keep a
  secure backup of the host private key. If it changes, update `.sops.yaml` and
  re-encrypt with `sops updatekeys` while the administrator key is available.
- Edit the encrypted token locally with SOPS using pinned tools. Disable editor
  swap/backup files and keep temporary data in a private runtime directory:

  ```bash
  nix shell github:NixOS/nixpkgs/0dc498bfe49baeb18b0f9891e800b53bb2603193#sops
  EDITOR='vim -n -i NONE -c "set nobackup nowritebackup"' sops secrets/tintifax.yaml
  sops --decrypt secrets/tintifax.yaml >/dev/null
  betterleaks git --pre-commit --staged --redact --no-banner
  ```

  Replace only the `cloudflare_dns_api_token` value. Never pass the token as a
  command-line argument or print decrypted YAML. The runtime secret should be
  root-owned mode `0400` at `/run/secrets/cloudflare_dns_api_token`.
- Ensure `scan.pertl.cloud` and `tintifax.pertl.cloud` resolve on the LAN to
  `10.25.1.252`. Public Cloudflare service records must be DNS-only. DNS-01
  requires outbound access to Cloudflare/ACME and public DNS, not inbound
  Internet ports or router forwarding. Certificate names appear in public
  Certificate Transparency logs. The configured ACME contact is
  `roman@pertl.org`.

#### Build and certificate issuance

Keep an SSH session open. Build the ARM64 host on tintifax or a suitable builder.
For new issuance or a deliberate certificate reconfiguration, test against
Let's Encrypt staging first by temporarily setting
`security.acme.defaults.server` in `nix/servers/tintifax/tls.nix` to:

```nix
"https://acme-staging-v02.api.letsencrypt.org/directory"
```

Then run `nix flake check ./nix`, build the host, activate with `nixos-rebuild
test`, and start the two `acme-order-renew-*.service` units. Inspect their
journals without printing secrets. Staging and local fallback certificates are
not browser-trusted. Remove the staging override, rebuild/test, and verify
production issuer and hostname before switching the configuration permanently.
The ACME module keeps separate state per CA URL; do not delete certificate state
to switch between staging and production.

Before changing the CUPS configuration, back up `/var/lib/cups`. Inspect
`/var/lib/cups/cupsd.conf` and `cups-files.conf`: if either is an imperative
regular file, review it and move it to the backup while CUPS is stopped so the
declarative configuration can take effect. Preserve `printers.conf`, PPDs,
spool files, scanservjs state, and any existing CUPS TLS files. CUPS queue state
is persistent and is not recreated by a rebuild.

#### TLS and network checks

Run server-side checks on tintifax and client-side requests from a trusted LAN
machine. Do not use `curl -k` for production trust checks.

```bash
systemctl status cups nginx scanservjs
sudo cupsd -t
sudo nginx -t
sudo ss -lntup
sudo iptables -S nixos-fw
systemctl list-timers 'acme-*'
curl --resolve scan.pertl.cloud:443:10.25.1.252 https://scan.pertl.cloud/
curl --resolve tintifax.pertl.cloud:631:10.25.1.252 https://tintifax.pertl.cloud:631/
openssl s_client -connect 10.25.1.252:631 -servername tintifax.pertl.cloud \
  -verify_hostname tintifax.pertl.cloud -verify_return_error </dev/null
avahi-browse -rt _ipps._tcp
```

Verify both served certificate chains and expiry, LAN DNS, and the DNS-SD SRV
target `tintifax.pertl.cloud`. The certificate does not cover the raw IP,
`localhost`, or `tintifax.local`; if client discovery cannot validate that
hostname, use the explicit IPPS URI rather than relaxing certificate checks.
Remote CUPS requests require TLS; local administration remains available on
`/run/cups/cups.sock`. The CUPS listener stays `0.0.0.0:631` for boot-time
Ethernet availability, while firewall and CUPS ACLs limit LAN access. Nginx
serves HTTPS on port 443 without an HTTP port 80 listener. Port 8080 is
loopback-only and must not be reachable from LAN clients.

Confirm that guest/untrusted networks cannot reach ports 443/631 and that ipp-usb
ports are not open. From a separate LAN client, print using
`ipps://tintifax.pertl.cloud:631/printers/Epson_ET_2925`; test scan preview,
full scan, and image/PDF downloads via HTTPS. Confirm service operation after
reboot.

ACME timers check renewal daily with jitter. An order-renew unit checks whether
renewal is due; starting it does not force replacement of a still-valid
certificate. Check the unit journals and certificate expiry after renewal.
Nginx reloads through its ACME integration; CUPS has a renewal reload hook.
Verify the renewed chains are served and the CUPS queues remain intact.

#### Rollback and recovery

If activation fails, use `sudo nixos-rebuild switch --rollback`, or reboot to
the previous boot configuration after a `test` activation. A rollback does not
undo persistent CUPS, ACME, or scanner state. Restore backups only after review
and while the affected service is stopped. For local CUPS recovery use the Unix
socket explicitly, for example `sudo lpstat -h /run/cups/cups.sock -t`. If the
HTTPS proxy is unavailable, scanservjs remains accessible through an SSH tunnel:
`ssh -L 8080:127.0.0.1:8080 roock@tintifax.pertl.cloud`, then open
`http://localhost:8080` locally.

## Commissioning on tintifax

### 1. Confirm USB and driverless discovery

Connect the printer directly with a known-good data cable, power it on, and load
paper. With the configuration active:

```bash
uname -m
lsusb
sudo lsusb -v -d 04b8:
systemctl status cups avahi-daemon ipp-usb scanservjs
sudo journalctl -u ipp-usb -b --no-pager
avahi-browse -rt _ipp._tcp
avahi-browse -rt _uscan._tcp
lpinfo -v
```

`04b8` is Epson's vendor ID; obtain the product ID from `lsusb`, rather than
copying one from another model. The driverless route requires a local IPP URI
and, for scanning, a local eSCL service. Inspect `/var/log/ipp-usb/` if the journal
does not contain device details. Do not guess the proxy port (often allocated
from 60000 upwards); use the discovered endpoint. Lack of `_uscan._tcp` discovery
requires investigation, not an assumption that scanning works.

### 2. Create and test the CUPS queue

For a discovered driverless endpoint, set `DEVICE_URI` to the actual **loopback**
IPP URI from discovery, including its resource path. Do not point the queue back
at tintifax's own CUPS queue; that would create a loop.

```bash
DEVICE_URI='ipp://localhost:REPLACE_PORT/REPLACE_RESOURCE'
sudo lpadmin -p Epson_ET_2925 -E -v "$DEVICE_URI" -m everywhere \
  -D 'Epson ET-2925 on tintifax' -L 'tintifax USB' \
  -o printer-is-shared=true -o media=A4
lpstat -t
lpoptions -p Epson_ET_2925 -l
lp -d Epson_ET_2925 /path/to/test.pdf
```

Replace the placeholder URI and PDF path before running. Check the physical page
for correct size, colour, and margins. `-m everywhere` requires an IPP device; it
is **not** a driver for a classic `usb://` URI. Only select duplex or other
capabilities actually reported by this device.

For the Epson ET-2920 Series USB device observed on tintifax, discovery reported
port `60000` and resource path `ipp/print`. Run this on **tintifax** to create the
shared queue:

```bash
sudo lpadmin \
  -p Epson_ET_2925 \
  -E \
  -v ipp://localhost:60000/ipp/print \
  -m everywhere \
  -o printer-is-shared=true
```

Recheck discovery before reusing this command if the proxy endpoint changes.
Automatically discovered `implicitclass://` queues may have `Shared No`; they
are not a replacement for this explicitly shared queue. The ipp-usb advertisement
on loopback port `60000` is intentionally local; LAN clients use the CUPS queue on
port `631`. Before the TLS deployment, the temporary client URI was
`ipp://10.25.1.252:631/printers/Epson_ET_2925`. After deployment, use the certified
`ipps://tintifax.pertl.cloud:631/printers/Epson_ET_2925` URI and working LAN DNS.

The queue is deliberately created imperatively after discovering the hardware.
CUPS retains it under `/var/lib/cups`; it is not recreated by the service module.
After validation, record its device URI and driver here, or manage the observed
values with `hardware.printers.ensurePrinters` in a follow-up configuration change.

### 3. Test SANE as the scanservjs account

Use the same SANE configuration and library paths as the systemd service:

```bash
sudo -u scanservjs env SANE_CONFIG_DIR=/etc/sane-config \
  LD_LIBRARY_PATH=/etc/sane-libs scanimage -L
```

Copy the exact device identifier from that output. Place a non-sensitive test
sheet on the flatbed, then inspect supported options and make a real scan:

```bash
SCANNER='REPLACE_WITH_EXACT_SANE_DEVICE_IDENTIFIER'
sudo -u scanservjs env SANE_CONFIG_DIR=/etc/sane-config \
  LD_LIBRARY_PATH=/etc/sane-libs scanimage -d "$SCANNER" --help
sudo -u scanservjs env SANE_CONFIG_DIR=/etc/sane-config \
  LD_LIBRARY_PATH=/etc/sane-libs scanimage -d "$SCANNER" \
  --resolution 150 --format=png > "$HOME/tintifax-scan-test.png"
```

Check that the resulting image is readable. The shell writes this diagnostic
file into your home directory; delete it when finished. Do not run these tests
while scanservjs or another application is already using the scanner.

Open the scan URL from a trusted LAN client. Refresh device discovery (or restart
`scanservjs` after a backend change), select the Epson, preview, scan, and download
both an image and a PDF. Use the supported flatbed source and resolution; do not
assume an ADF or automatic duplex scanning exists.

## Classic USB fallback

If the driverless test fails, **edit the service module**, rather than appending
conflicting definitions:

1. Set `services.ipp-usb.enable = false` and remove its
   `environment.etc."ipp-usb/ipp-usb.conf"` entry. Remove `ipp-usb` from diagnostic
   packages if no longer needed. Rebuild and reconnect/power-cycle the printer
   before testing. Do not let ipp-usb and legacy backends compete for USB access.
2. Add `services.printing.drivers = [ pkgs.epson-escpr pkgs.epson-escpr2 ];`.
   Both packages declare Linux support including ARM64 at this pin, but a
   successful build is not proof of ET-2925 model support.
3. With ipp-usb disabled, keep `hardware.sane.enable = true`. The standard SANE
   backends include `epson2` and `epsonds`; repeat the service-account discovery
   and actual scan tests. No `saned` daemon is necessary.

For printing, discover the actual USB URI and matching PPD:

```bash
lpinfo -v
lpinfo -m | grep -Ei 'ET[-_ ]?292[05]|ET[-_ ]?29[0-9][0-9]'
```

Use the exact supported model entry. A series name is acceptable only if Epson's
driver documentation identifies it as covering this printer; do not substitute a
nearby model just because its name matches the search. If there is no supported
PPD, stop and check Epson's ET-2925 Linux driver listing for a newer driver.

```bash
DEVICE_URI='usb://REPLACE_WITH_DISCOVERED_EPSON_URI'
MODEL='REPLACE_WITH_FIRST_FIELD_OF_MATCHING_LPINFO_MODEL_LINE'
sudo lpadmin -p Epson_ET_2925 -E -v "$DEVICE_URI" -m "$MODEL" \
  -D 'Epson ET-2925 on tintifax' -L 'tintifax USB' \
  -o printer-is-shared=true -o media=A4
```

Repeat the physical print test and SANE/scanservjs tests. If SANE detects nothing,
`sudo sane-find-scanner` can establish whether a USB scanner is visible, but does
not establish backend support. Check the exact USB ID against SANE/Epson support
information. Do not use blanket `chmod 666` USB permissions or run scanservjs as
root to hide a driver/udev issue.

## Client setup and acceptance

- **macOS/iOS:** select the advertised Epson queue in Add Printer/AirPrint. If
  discovery is unavailable, macOS can add the explicit IPP URI. Verify printing
  on the actual client; discovery alone does not prove AirPrint compatibility.
- **Linux:** add the advertised printer or the explicit IPP URI using the desktop
  printer settings. On NixOS clients, enable CUPS and optionally Avahi/mDNS.
- **Windows:** add the explicit IPP URL through the printer settings; use the
  Microsoft IPP Class Driver where supported. Bonjour is not required when using
  the URL.
- **Scanning (all clients):** use the scanservjs browser URL. No client SANE
  installation is needed, and native OS scanner discovery is not provided by
  this design.

Before declaring the server ready:

- [ ] Record USB vendor/product ID, firmware/model report, chosen transport,
      CUPS device URI/driver, and SANE device/backend in this document.
- [ ] Print a PDF from tintifax and from a separate LAN client.
- [ ] Confirm `_ipps._tcp` discovery on `end0` uses `tintifax.pertl.cloud` and
      printing validates the production certificate; also inspect `_ipp._tcp`.
- [ ] Complete an actual scan as `scanservjs`, then preview/scan/download via UI.
- [ ] Check `sudo ss -lntup`: CUPS listens on `0.0.0.0:631`, scanservjs on
      `127.0.0.1:8080`, Nginx on `0.0.0.0:443`, and TCP 6566 is not listening.
      ipp-usb may display a wildcard socket; confirm `interface = loopback` and
      that its allocated port is not reachable remotely.
- [ ] Confirm guest/untrusted networks cannot reach ports 443 or 631, and LAN
      clients cannot reach port 8080.
- [ ] Reboot tintifax and reconnect/power-cycle the printer; repeat print and scan.

## Operations, state, and troubleshooting

```bash
systemctl status cups avahi-daemon scanservjs
sudo journalctl -u cups -u avahi-daemon -u scanservjs -b --no-pager
lpstat -t
lpstat -v Epson_ET_2925
sudo cupsenable Epson_ET_2925
sudo cupsaccept Epson_ET_2925
sudo systemctl restart scanservjs
```

| Symptom | Check |
| --- | --- |
| USB device missing | Cable, power, USB port, `lsusb`, `sudo journalctl -k -b` |
| Classic USB device busy | Disable ipp-usb before using legacy USB backends; stop other scanning jobs |
| Root scans, service account cannot | Repeat with the explicit SANE environment; inspect USB udev permissions and `id scanservjs`; reconnect after changing rules |
| CLI scan works, UI has no device | `journalctl -u scanservjs`, restart for fresh discovery, check selected backend/device |
| Queue visible but job fails | Correct USB/IPP URI, matching driver, CUPS journal and `/var/log/cups/error_log` |
| LAN cannot discover queue | Queue sharing, `browsing`, Avahi publishing, UDP 5353, same multicast network; try explicit URI |
| TLS hostname fails | LAN DNS for `tintifax.pertl.cloud` and `scan.pertl.cloud`; IP/`.local` do not match the certificates |
| Slow scan/OCR | Test 150–300 dpi first; high-resolution colour/OCR consumes RAM/CPU and disk on ARM hardware |

Persistent state:

- `/var/lib/cups`: queue/PPD configuration; back it up if queues remain imperative.
- `/var/spool/cups`: queued jobs, potentially containing sensitive documents; not
  normally needed in backups. `/var/cache/cups` is disposable cache.
- `/var/lib/scanservjs`: application state, previews, and scan output. Download
  documents promptly and delete no-longer-needed output using the UI. No automatic
  retention/cleanup policy is configured here; monitor disk use and verify actual
  retention behaviour before processing sensitive documents. Back up only needed
  state/output with appropriate access controls, not indiscriminately.
- `/var/lib/ipp-usb`: driverless proxy allocations/state, when enabled.

Keep scanservjs state out of world-accessible shares. Protect backup destinations
and preserve ownership on restore. NixOS rebuilds/rollbacks do not roll back these
state directories or undo imperative queue changes.

For activation rollback, see [Rollback and recovery](#rollback-and-recovery).
To remove an experimental queue, use `sudo lpadmin -x Epson_ET_2925` only after
confirming it has no needed jobs. Remove the service module/import through a
reviewed change for permanent removal.

## References

- [NixOS printing](https://wiki.nixos.org/wiki/Printing)
- [NixOS scanners](https://wiki.nixos.org/wiki/Scanners)
- [ipp-usb transport and discovery](https://github.com/OpenPrinting/ipp-usb)
- [SANE supported devices](https://www.sane-project.org/sane-supported-devices.html)
- [Epson Linux driver search](https://download.ebz.epson.net/dsc/search/01/search/)
- [scanservjs documentation](https://github.com/sbs20/scanservjs/tree/master/docs)
- Pinned NixOS modules: [CUPS](https://github.com/NixOS/nixpkgs/blob/0dc498bfe49baeb18b0f9891e800b53bb2603193/nixos/modules/services/printing/cupsd.nix),
  [SANE](https://github.com/NixOS/nixpkgs/blob/0dc498bfe49baeb18b0f9891e800b53bb2603193/nixos/modules/services/hardware/sane.nix),
  [scanservjs](https://github.com/NixOS/nixpkgs/blob/0dc498bfe49baeb18b0f9891e800b53bb2603193/nixos/modules/services/hardware/scanservjs.nix),
  [ipp-usb](https://github.com/NixOS/nixpkgs/blob/0dc498bfe49baeb18b0f9891e800b53bb2603193/nixos/modules/services/printing/ipp-usb.nix).
