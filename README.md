# P25Link for Motorola Quantar and DVM-V24

Connect a Motorola Quantar to MMDVM P25 reflectors through a DVM-V24 adapter and a Raspberry Pi. This fork of [Wodie/P25Link](https://github.com/Wodie/p25link) adds buffered network audio, timed serial output, spoken talkgroup numbers and automatic reflector updates.

> [!IMPORTANT]
> **Using a Motorola Quantar with a DVM-V24 V2?** We recommend flashing our [modified Quantar firmware (v2.2.0-quantar.1)](https://github.com/dph245/dvmv24/releases/tag/v2.2.0-quantar.1) onto the adapter before running P25Link. It keeps HDLC reception active during rapid PTT changes to help prevent missed calls from RF to the network.
>
> Use `dvm-v24-v2.bin` only on V2 boards with an STM32F103C8 and CP2102N. [Back up the original firmware](https://github.com/dph245/dvmv24/tree/main/tools) and verify the download against the release’s [SHA256SUMS](https://github.com/dph245/dvmv24/releases/download/v2.2.0-quantar.1/SHA256SUMS) before flashing.

## Quantar V2 bench results

Tested with the [DVM-V24 V2 Quantar firmware and backup tools](https://github.com/dph245/dvmv24), a CP2102 and an ARM64 Raspberry Pi running Debian 13 (Trixie) with Perl 5.40. On a dummy load the operator confirmed 19 successful calls, including rapid PTT changes. P25Link accepted 2,583 serial voice frames and passed all 2,583 to the UDP socket. This measures local forwarding. It cannot confirm delivery to a remote listener.

With both UBT0 and URST closed, `DVMV2AutoReset = 1` restored normal boot and the HDLC connection during a service restart and a Pi reboot. Leave this option disabled for other adapters. A full power-cycle test and extended operation on real hardware remain open.

**Keep station data private.** Edit the installed copy of `config.ini` under `/opt/p25link-test`. The tracked configuration is a template. DMR and APRS are disabled by default. Supply their credentials only in your private installation if you enable them. Keep overrides, generated reflector tables, logs and backups outside the checkout.


[Install on Raspberry Pi](#install-on-raspberry-pi) · [Manage talkgroups](#manage-talkgroups) · [Check operation](#check-operation) · [Back up and roll back](#back-up-and-roll-back) · [Tests](#tests)

> **Before starting**
> With voice prompts enabled, P25Link can key the transmitter and play an announcement on every start, including automatic restarts. Prepare the station for transmission first. Run only one instance on the serial adapter and UDP port 41020.

## What changed

| Area | Behavior in this fork |
|---|---|
| UDP reception | Reads up to 16 waiting datagrams per pass with a time budget. Polls do not change voice sequence state. |
| Jitter buffer | Keeps consecutive calls separate, handles the 0x73 → 0x62 wrap, rejects duplicates and repairs limited reordering. Unrecoverable gaps end the call without synthesizing voice. |
| V.24 output | Monotonic deadlines target 50 voice records/s. The scheduler accounts for UART transport, HDLC overhead, bit stuffing and estimated FIFO occupancy. It also paces local announcements and courtesy tones. |
| USB serial | Reassembles fragmented frames, separates combined replies, resumes partial writes and handles timeouts. No firmware changes or active FIFO status requests. |
| Voice prompts | Existing named announcements take priority. Other talkgroups use the recorded English digits in `speech.ini`. TG 8000 plays “Eight Zero Zero Zero” in one transmission. |
| Reflectors | A daily timer fetches Pi-Star data. Local overrides, scan priorities, exclusions and other network modes survive updates. The serial-mode service reloads the list between calls. |
| Operations | Optional timing statistics, automatic startup, device and DNS checks, and restart on process exit. |

The changes focus on **serial mode 0**. Upstream features include local talkgroups 1–10, P25Link, P25NX, Cisco STUN, scanning, paging, TMS and RDAC. These other modes have not all been tested with this fork.

## Install on Raspberry Pi

These instructions install the **Perl source from this fork** in `/opt/p25link-test`. The DEBs in `installer/`, the top-level `p25link.service` and the old menu belong to the upstream release. Use the files in [deploy/](deploy/) for this installation.

### 1. Prepare the Pi

Use a regular login with sudo access. The commands below assume Bash, systemd, a 64-bit Debian Trixie installation and a CP2102 at `/dev/ttyUSB0`. The reference station uses USB serial at 115200 baud, 8N1 and a synchronous V.24 link at 9600 bit/s. Check RTRT and external clock settings against your station configuration.

```bash
sudo apt update
sudo apt install git perl python3 curl ca-certificates iproute2 psmisc nano \
  libswitch-perl libconfig-inifiles-perl libdate-calc-perl libcarp-clan-perl \
  libbit-vector-perl libdevice-serialport-perl libdigest-crc-perl \
  libterm-readkey-perl libio-socket-multicast-perl libio-interface-perl
sudo usermod -aG dialout "$(id -un)"
```

Log out and back in for the group change. Check `id -nG` and `ls -l /dev/ttyUSB0`. If your adapter uses a different path, change it in `config.ini`, both launch scripts and the checks below.

### 2. Copy the application

If you already have this checkout, start in its root and skip the clone block.

```bash
git clone https://github.com/dph245/p25link.git "$HOME/p25link-src"
cd "$HOME/p25link-src"
```

Run the following blocks in the same shell from the checkout. The installation block stops if the destination exists. For an existing fork installation, back it up before replacing any code.

```bash
src=$PWD
app=/opt/p25link-test
account=$(id -un)
(
  set -eu
  umask 077
  test -f TalkgroupSpeech.pm
  sudo mkdir -m 0700 "$app"
  sudo chown "$account:$(id -gn)" "$app"
  install -m 0600 ./*.pm p25link.pl LICENSE.txt speech.ini aprs.txt hosts.txt "$app/"
  install -m 0600 deploy/hosts_update.py deploy/check-ready "$app/"
  install -m 0700 deploy/run-test "$app/"
  mkdir -p "$app/web/dashboard" "$app/deps/lib/Ham/APRS"
  git rev-parse HEAD > "$app/REVISION"
)
```

The APRS module is loaded even when APRS is disabled. Install the same pinned `Ham::APRS::IS` module used in the host tests. The other Perl modules come from Debian packages above.

```bash
(
  set -euo pipefail
  cd "$app"
  curl -fsSLO https://cpan.metacpan.org/authors/id/H/HE/HESSU/Ham-APRS-FAP-1.21.tar.gz
  echo 'e01b455d46f44710dbcf21b6fa843f09358ce60eee1c4141bc74e0a204d3a020  Ham-APRS-FAP-1.21.tar.gz' | sha256sum -c -
  tar -xOf Ham-APRS-FAP-1.21.tar.gz Ham-APRS-FAP-1.21/IS.pm > deps/lib/Ham/APRS/IS.pm
  echo 'export PERL5LIB=/opt/p25link-test:/opt/p25link-test/deps/lib' > env.sh
  . ./env.sh
  perl -c ./p25link.pl
)
```

Expect `syntax OK`. Stop and resolve any errors before continuing.

### 3. Configure the station

The following command creates a **new** configuration from the repository template. It redirects data and recording paths into the separate installation, disables terminal hotkeys and selects MMDVM only. TG 925 is an example.

```bash
(
  set -euC
  umask 077
  sed -E 's|/opt/p25link/|/opt/p25link-test/|g
    s|/var/www/html/p25link/|/opt/p25link-test/web/|g
    s/^HotKeys = .*/HotKeys = 0/
    s/^Verbose = .*/Verbose = 0/
    s/^PriorityTG = .*/PriorityTG = 925/
    s/^P25Link_Enabled = .*/P25Link_Enabled = 0/
    s|^Linux_Port = .*|Linux_Port = /dev/ttyUSB0|
    s/^Diagnostics = .*/Diagnostics = 1/' "$src/config.ini" > "$app/config.ini"
)
nano "$app/config.ini"
```

Edit the existing keys in their respective sections. Keep your site configuration and logs outside Git. Startup output can include credentials.

| Section | Settings to review |
|---|---|
| `[Settings]` | **Replace both `SiteName = Default` and `SiteInfo = Default`** or startup fails. Set `PriorityTG`, `HardwareMode = 0`, `HotKeys = 0` and `UseVoicePrompts = 1` for spoken announcements. Review `UseLocalCourtesyTone` and `UseRemoteCourtesyTone`. |
| `[MMDVM]` | Set your own **Callsign** and **RadioID**. Use `MMDVM_Enabled = 1` and `Version2 = 0`. The local UDP port is 41020. |
| `[Serial]` | Confirm `Linux_Port = /dev/ttyUSB0`. Set `DVMV2AutoReset = 1` only for a DVM-V24 V2 with **both UBT0 and URST bridged**. Leave it at 0 for other adapters. |
| `[TalkGroups]` | Confirm `HostsFile = /opt/p25link-test/hosts.txt`. |
| `[HDLC]` | Check `RTRT_Enabled` and `ATAC_Enabled` for your equipment. |

If migrating from the original installation, transfer your site settings now. To preserve custom host entries, copy your old `hosts.txt` into the **new** directory before step 4 and use the unmodified host file from the same original release as the migration reference. The original installation can still run during preparation.

With both jumpers closed, opening the CP2102 can start the STM32 ROM loader.
P25Link selects normal boot on RTS, pulses DTR on its own open port, and
requires a protocol 4 V2 version reply before linking or announcing. A missing
setting defaults to 0. Each enabled service start resets the board. A failed
probe exits and systemd retries after 10 seconds. Check `diagnostics.log`
for a fresh `P25Boot normal mode confirmed`, then `HDLC RX now synced` and
`Connected to HDLC peer`. A successful version probe alone only verifies the
adapter. Never run a second serial tool while the service owns the port.

### 4. Initialize the reflector list

For a fresh installation use the checkout's original `hosts.txt`. For a migration, change `reference` to the pristine file described above. Keep the two files separate. Run initialization only once.

```bash
reference="$src/hosts.txt"
(
  set -eu
  cd "$app"
  python3 -I hosts_update.py --init-from "$reference" --preview
  python3 -I hosts_update.py --init-from "$reference"
  grep -E '^925[[:space:]]' hosts.txt
)
```

Check your chosen priority group in place of 925. Preview reports counts. Initialization creates the local rules and saves the previous list. A missing or blocked network priority group prevents publication.

### 5. Install the systemd units

The supplied units use `p25link` as a placeholder account. This block substitutes your login and makes the read-only mount of the original directory optional on fresh installations.

```bash
(
  set -euo pipefail
  for unit in p25link-test.service p25link-hosts.service p25link-hosts.timer; do
    sed -e "s/^User=p25link$/User=$account/" \
        -e 's|^ReadOnlyPaths=/opt/p25link$|ReadOnlyPaths=-/opt/p25link|' \
        "$src/deploy/$unit" | sudo tee "/etc/systemd/system/$unit" >/dev/null
  done
  sudo systemctl daemon-reload
  bash "$app/check-ready"
)
```

### 6. Switch over and verify

If the original service is installed, wait for an idle channel and run `sudo systemctl disable --now p25link.service`. On a fresh installation skip this command. **Both checks below must show no owner before starting the fork.**

```bash
sudo ss -Huanp 'sport = :41020'
sudo fuser /dev/ttyUSB0
```

When the transmitter is ready, start the fork. The startup announcement is enabled by default.

```bash
sudo systemctl enable --now p25link-test.service
sudo systemctl enable --now p25link-hosts.timer
systemctl status p25link-test.service --no-pager
systemctl list-timers p25link-hosts.timer
```

## Shorter spoken talkgroup numbers

Set `ShortVoicePrompts = 1` under `[Settings]` to shorten the quiet edges
of each stock digit by 360 ms in total. The new template enables this option.
Set it to `0` for full-length digits. Existing configurations without the key
retain the original timing. Restart the service on an idle channel after editing.

| Talkgroup | Full voice duration | Short voice duration |
|---|---:|---:|
| 925 | 3.96 s | 2.88 s |
| 8000 | 4.86 s | 3.42 s |

These times exclude the common headers and EndTx pair. The scheduler still
sends one voice record every 20 ms. Custom digit sets are detected by their
IMBE content and play at full length. Named announcements, the welcome
message, courtesy tones and network audio are unaffected.

## Manage talkgroups

The timer checks the [Pi-Star P25 host file](https://www.pistar.uk/downloads/P25_Hosts.txt) daily between **05:30 and 06:00 UTC**. Missed runs are caught up after boot. The updater retains [DVRef attribution](https://dvref.com/aup/), validates the feed and atomically replaces the table only when content changes. A failed download leaves the working list in place.

| File under `/opt/p25link-test/` | Purpose |
|---|---|
| `hosts.txt` | Generated table. Direct edits may be overwritten. |
| `hosts.local.txt` | Local overrides, scan priorities and fallback entries. |
| `hosts.blacklist.txt` | One excluded talkgroup per line. Exclusions take precedence. |
| `hosts.txt.previous` | Previous published table. |

Example for `hosts.local.txt`. The columns are TG, mode, host, UDP port and scan priority. Edit an existing entry instead of adding a second line for the same TG.

```text
12344 MMDVM primary.example.org 41009 0
fallback 12345 MMDVM reflector.example.org 41000 0
```

A plain entry overrides Pi-Star. A `fallback` entry applies only when the feed lacks that TG. Replace the example hostname with your own. To apply changes immediately, run the **updater** and review its result.

```bash
sudo systemctl start p25link-hosts.service
journalctl -u p25link-hosts.service -n 15 --no-pager
grep 'P25Hosts' /opt/p25link-test/diagnostics.log | tail
```

Reloading waits for idle time. An already connected reflector uses its current socket until the next link. See [host management](docs/HOSTS.md) for merge rules and limits.

## Check operation

With diagnostics enabled, compare `serial_voice`, `routing` and `udp_sent` in each `P25Uplink` row. `rf_gap_ms` and `since_tx_ms` measure serial activity. `P25DVM` records firmware messages, sync events and HDLC counters. For bridged boards check the version handshake after each launch.

```bash
tail -F /opt/p25link-test/diagnostics.log | grep --line-buffered -E '^P25(Boot|Uplink|DVM) '
```


```bash
systemctl show p25link-test -p MainPID -p ActiveState -p NRestarts
sudo ss -Huanp 'sport = :41020'
sudo fuser /dev/ttyUSB0
journalctl -u p25link-test -n 20 --no-pager
tail -f /opt/p25link-test/diagnostics.log
```

The same PID should own the adapter and UDP socket. Check network audio, the RF return path, the startup prompt and a talkgroup change. Stop `tail` with Ctrl+C. The launcher writes application output to `startup.log` and errors and metrics to `diagnostics.log`. Monitor disk use and arrange log rotation for long-running stations.

| MMDVM setting | Default | Meaning |
|---|---:|---|
| `JitterStartMs` | 200 | Ten voice records of initial buffering. A completed short call can start earlier. |
| `JitterMaxMs` | 1000 | Shared limit of 50 records across up to two calls. |
| `Diagnostics` | 0 | The installation example sets this to 1 for cumulative `P25Stats` JSON reports. |

Both buffer durations must be multiples of 20 ms from 20 to 5000 ms, with start ≤ maximum. Treat the defaults as tuning values. Reports are deferred during serial output and rate-limited to one every ten seconds. Check `underrun`, `overflow`, `deadline_miss`, `write_error` and `partial_write`. Timing fields use microseconds. `depth_max` counts voice records. `fifo_bound_bytes` is a model estimate. Passive `vcp_free_units` reports a different buffer.

**Troubleshooting**

- Repeated startup attempts every ten seconds indicate a failed readiness check or process exit. Check device permissions, DNS, paths and required site settings. The adapter path is also used in `check-ready` and `run-test`.
- A hard serial write failure disables TX until the transport is reinitialized. After correcting the cause, restart the service on an idle channel. Automatic restart applies to process exits only.
- An incomplete digit set disables dynamic speech and retains the old “Zero” fallback. Check the warning log and the Zero through Nine sections of `speech.ini`.
- The upstream APRS module can warn about its passcode even when APRS is disabled. Check the service state and the MMDVM socket separately.

## Back up and roll back

Back up the application and all three units before upgrading. Keep the archive private and copy it to a second device. This example excludes changing logs and recordings.

```bash
sudo install -d -m 0700 /opt/p25link-test-backups
sudo bash -ec '
  umask 077
  cd /opt/p25link-test-backups
  file="p25link-$(date -u +%Y%m%dT%H%M%SZ).tar.gz"
  tar --exclude="opt/p25link-test/*.log" --exclude="opt/p25link-test/record.txt" \
      -czf "$file" -C / opt/p25link-test etc/systemd/system/p25link-test.service \
      etc/systemd/system/p25link-hosts.service etc/systemd/system/p25link-hosts.timer
  sha256sum "$file" > "$file.sha256"
  sha256sum -c "$file.sha256"
'
```

To return to a previously installed original service, stop the timer and the updater first. Wait for an idle channel before stopping the radio service.

```bash
sudo systemctl disable --now p25link-hosts.timer
sudo systemctl stop p25link-hosts.service
sudo systemctl disable --now p25link-test.service
sudo ss -Huanp 'sport = :41020'
sudo fuser /dev/ttyUSB0
```

Only after both resources are free, run `sudo systemctl enable --now p25link.service` if that was your original service. To restore a fork backup instead, verify its checksum, restore the application and unit files, run `sudo systemctl daemon-reload` and repeat step 6.

## Tests

From the checkout on the Pi, use the installed dependencies and simulated devices. These commands do not start a radio service.

```bash
cd "$src"
. /opt/p25link-test/env.sh
export PERL5LIB="$PWD:$PERL5LIB"
python3 -B -m unittest discover -s t
prove $(find t -name '*.t' ! -name baseline.t | sort)
```

For the separate Ubuntu 24.04 amd64 test environment, run `bash tools/deps.sh` followed by `bash tools/check.sh`. This also tests the original DEB in isolation. The 100,000-record simulation delivered 50 records/s with no accumulated delay. Replay of both captured arrival patterns showed no jitter-buffer underruns. These measurements do not establish continuous RF output under all conditions.

Further documentation in German includes [architecture](docs/ARCHITECTURE.md) · [timing](docs/TIMING_ANALYSIS.md) · [test plan](docs/TEST_PLAN.md) · [hardware checks](docs/HARDWARE_ACCEPTANCE.md) · [project status](PROJECT_STATUS.md).

## Credits and license

Based on [Wodie/P25Link](https://github.com/Wodie/p25link) at [95af61e](https://github.com/Wodie/p25link/commit/95af61ec766956fbb54d24df51bf394609db14b8). See the [original version history](docs/UPSTREAM_HISTORY.md), [DVM-V24 firmware project](https://github.com/DVMProject/dvmv24) and [GNU GPL v3](LICENSE.txt).
