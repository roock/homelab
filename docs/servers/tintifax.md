# tintifax: USB print and scan server

## Scope and status

Target: share an **Epson EcoTank ET-2925 connected by USB** using native NixOS
services: CUPS for printing, Avahi for discovery, SANE for scanner access, and
scanservjs for browser-based scanning. Kubernetes is not involved.

The driverless service configuration is implemented in
[`nix/servers/tintifax/print-scan.nix`](../../nix/servers/tintifax/print-scan.nix)
and imported by tintifax's host configuration. It has **not been deployed**.
The physical printer, its USB protocols, and end-to-end operation still need to
be verified on tintifax.

The configuration evaluates to a tintifax system derivation at the pinned
revision without failed NixOS assertions. The classic fallback's print drivers
are declared available for ARM64, but that fallback is not enabled. Packages
have not been built or deployed as part of this change; hardware compatibility
is not yet confirmed.

| Item | Value |
| --- | --- |
| Host | `tintifax.pertl.dev` |
| IPv4 / interface | `10.25.1.252/24` / `end0` |
| mDNS name | `tintifax.local` (same multicast network only) |
| Evaluated host platform | `aarch64-linux` |
| Shared print queue | `Epson_ET_2925` |
| Client print URI | `ipp://tintifax.pertl.dev:631/printers/Epson_ET_2925` |
| CUPS web UI | `http://tintifax.pertl.dev:631` |
| Scan UI | `http://tintifax.pertl.dev:8080` |

DNS must resolve the hostname to the address above; use `10.25.1.252` if it does
not. Avahi does not create records in the `pertl.dev` DNS zone.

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

The configuration assumes `end0` is a **trusted LAN**. Interface-scoped firewall rules
also admit routed traffic arriving on that interface: enforce source-subnet/VLAN
restrictions at the router if untrusted networks can reach it.

| Port | Exposure | Purpose |
| --- | --- | --- |
| TCP 22 | Existing SSH rule | Administration; unchanged |
| TCP 631 | Trusted LAN on `end0` | CUPS IPP queue |
| UDP 5353 | `end0` | Avahi mDNS/DNS-SD |
| TCP 8080 | Trusted LAN on `end0` | scanservjs HTTP UI/API |
| ipp-usb allocated port(s) | Loopback only | Internal IPP/eSCL proxy; do not open to LAN |
| TCP 6566 | Closed | No `saned` network service required |

- Treat scanservjs as unauthenticated: LAN users can operate the scanner and may
  access retained documents. HTTP is not encrypted. Do not port-forward it or
  CUPS from the Internet, and do not expose either on guest networks.
- For a less trusted network, bind scanservjs to `127.0.0.1`, omit the 8080
  firewall opening, and use `ssh -L 8080:127.0.0.1:8080 roock@tintifax.pertl.dev`.
  Open `http://localhost:8080` locally. An authenticated HTTPS proxy is another
  option, but is not configured by this guide.
- The CUPS web UI is enabled at `http://tintifax.pertl.dev:631`, restricted by
  the LAN/CUPS ACLs. Administrative changes require a CUPS-authorized system
  account (for example, a member of `wheel` or `lpadmin`); local `sudo lpadmin`
  remains available. Clients print without individual authentication.
- CUPS listens on all IPv4 addresses (`0.0.0.0:631`) so it can start before
  Ethernet has its LAN address. LAN access is restricted by the `end0` firewall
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
The initial configuration is for the driverless compatibility test; select the
classic variant below if needed. No printer queue is declared until the actual
USB/IPP endpoint has been discovered and tested.

The configuration is shown below for reference:

```nix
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
```

The scanservjs NixOS module creates its service account, adds it to `scanner` and
`lp`, supplies the SANE environment, and uses `/var/lib/scanservjs` as its working
directory. No root-run scan service, manual group changes, or privileged USB
container is needed. A successful root-only scan is not sufficient verification.

### Build and apply

Run from the repository root on tintifax (or use an ARM64 builder for the build).
Review changes first; rebuilding switches the whole host configuration, not just
these services. Keep an existing SSH session open.

```bash
git add nix/servers/tintifax/print-scan.nix nix/servers/tintifax/configuration.nix
nix flake check ./nix
nix build ./nix#nixosConfigurations.tintifax.config.system.build.toplevel
sudo nixos-rebuild test --flake ./nix#tintifax
```

New module files must be git-tracked for flake evaluation. `test` activates the
configuration without making it the boot default. After passing the tests below:

```bash
sudo nixos-rebuild switch --flake ./nix#tintifax
```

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
port `631`. Until DNS resolves the server hostname, use
`ipp://10.25.1.252:631/printers/Epson_ET_2925` on clients.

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
- [ ] Confirm the shared queue is advertised on `end0` with `avahi-browse -rt _ipp._tcp`.
- [ ] Complete an actual scan as `scanservjs`, then preview/scan/download via UI.
- [ ] Check `sudo ss -lntup`: CUPS listens on `0.0.0.0:631`, scanservjs on
      `10.25.1.252:8080`, ipp-usb
      stays on loopback, and TCP 6566 is not listening.
- [ ] Confirm guest/untrusted networks cannot reach ports 631 or 8080.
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
| Hostname fails but IP works | LAN DNS for `tintifax.pertl.dev`; `.local` requires working client mDNS |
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

To roll back an unsuccessful activation, run `sudo nixos-rebuild switch --rollback`
on tintifax, or reboot to the previous boot configuration after a `test` activation
if it has not subsequently been made permanent. To remove an experimental queue,
use `sudo lpadmin -x Epson_ET_2925` only after confirming it has no needed jobs.
Remove the service module/import through a reviewed change for permanent removal;
do not delete spool/state directories as part of routine rollback.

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
