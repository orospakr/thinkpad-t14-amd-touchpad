# L15 SMBus response lengths after a commanded reset (2026-12-26)

[PR #11 review](https://github.com/orospakr/thinkpad-t14-amd-touchpad/pull/11#issuecomment-8083879158) asked about the timing of the first mismatch and whether it also occurs in normal use.

ThinkPad L15 Gen 2 AMD (`LEN0418`), Synaptics TM3471-040, firmware
3972352, Fedora/Bluefin `7.3.9-300.fc45.x86_64`. The production transport
includes 0008 to 0010. Each experiment used temporary modules and a PS/2
round trip to restore the production modules.

## Original 0011 run

These are monotonic kernel timestamps in seconds from `journalctl -k -o
short-monotonic`. The first log precedes the F01 command write. The 100 ms
sleep was in the test worker. The IRQ was enabled throughout.

```text
[ 5220.343024] L15 test: writing F01 reset command
[ 5220.406024] read 0x04 returned 4 bytes, expected 1 (06 00 01 00)
[ 5220.406413] Failed to read irqs, code=-5
[ 5220.452049] L15 test: F01 reset complete after 100 ms
[ 5220.547021] read 0x04 returned 4 bytes, expected 1 (06 00 01 00)
[ 5220.547349] L15 test: forced F01 status read ret=-5 status=0x00
[ 5220.650026] read 0x04 returned 4 bytes, expected 1 (06 00 01 00)
[ 5220.650580] L15 test: forced F01 status read ret=-5 status=0x00
```

The first mismatch was 63.000 ms after the pre-write log. The two forced
reads encountered the same bytes at +203.997 and +307.002 ms. They match
a mapping entry for address `0x0006` and length 1. Both reads failed, so
`status=0x00` is just the initialized output byte. The logs do not identify
which end of the bus supplied the stale bytes.

## Normal use

Through 23:23 UTC+8 on December 26, the retained kernel journals contained
31 matching length warnings. Nine appeared during module switches or
reprobes on December 24 and 26. The other 22 were in commanded-reset
tests on December 25 and 26. I found none during ordinary use. The warning
is rate-limited and older drivers lacked this diagnostic.

## Timing experiment with an earlier prototype

This prototype tried short retries. It left the IRQ enabled while the test
worker slept 500 ms, then performed one independent read. It differs from
both the quiet interval in test A and the delayed retry in test B.

```text
[ 8435.985019] L15 test: writing F01 reset command
[ 8435.991014] L15 test: recovery entered, suspending=0 enabled=1
[ 8436.048086] read 0x04 returned 4 bytes, expected 1
[ 8436.100037] Unrecognized SMB version 5
[ 8436.100429] Failed to read irqs, code=-19
[ 8436.492023] L15 test: F01 reset complete after 500 ms
[ 8436.495013] read 0x05 returned 4 bytes, expected 1
[ 8436.495290] L15 test: recovery entered, suspending=0 enabled=1
[ 8436.532019] SMBus mapping refreshed after NAK, F01 status 0x81
[ 8436.853121] SMBus recovery status 0x00, IRQ mask c8 00
[ 8436.853639] L15 test: forced F01 status read ret=0 status=0x00
```

The IRQ path failed with `-ENODEV`. The forced read triggered a new refresh
and the reconfiguration succeeded. In another run, a version read at +541 ms
still failed. This evidence establishes that a later refresh can work on
this L15. It does not establish a minimum wait or prove automatic recovery.
Both input nodes were present after restoring production. Motion was not
measured before cleanup in these runs.

## Controlled comparisons

All runs used a real F01 command write. A and C used the series through
0011 plus test hooks. B and D were intermediate prototypes. Each run used
the same production i2c-piix4 module. The motion check counted touchpad
MT position events and TrackPoint relative movement on the two RMI input
nodes before unloading. A zero count alone cannot distinguish a dead
device from an idle one.

### A. Mask the client IRQ and keep the transport quiet for 500 ms

The test worker held the transport mutex for 504 ms after the write, then
called normal recovery once. It got a real status byte but the core's
initial IRQ-mask read failed. Re-enabling the IRQ let a second recovery
finish. Both devices moved. This was a partial success for the first call.

```text
[ 9404.469084] ABC A IRQ masked, write done, 500 ms quiet start
[ 9404.973058] ABC A quiet end
[ 9405.009052] ABC version raw=2
[ 9405.011049] SMBus mapping refreshed after NAK, F01 status 0x81
[ 9405.318051] rmi_driver_reset_handler: Failed to read current IRQ mask.
[ 9405.318892] ABC A worker ret=-6
[ 9405.354037] SMBus mapping refreshed after NAK, F01 status 0x81
[ 9405.677067] SMBus recovery status 0x00, IRQ mask c8 00
[ 9405.679038] ABC retry reg=0x7 len=2 ret=0
```

While restoring production, probe again received 4/4/4 bytes for 6/1/6.
The script fell back to PS/2. A subsequent load of the same production
modules succeeded. Probe recovery remains a separate issue. The unbounded
0001/0002-only transport was excluded because the observed four-byte reply
can overrun the one-byte probe destination.

### B. Early version read followed by one delayed refresh

After the mismatch the driver waited 300 ms, cleared the mapping cache
and tried the version read again. The normal platform delay still applied.
Raw 4 translates to unsupported protocol version 5. The refresh stopped
before another F01 read. No motion was recorded.

```text
[ 9489.599060] ABC B writing F01 reset
[ 9489.662060] ABC version raw=1
[ 9489.662871] ABC mismatch reg=0x6 got=4 expected=1 (06 00 01 00)
[ 9489.995070] ABC version raw=4
[ 9489.995759] Unrecognized SMB version 5
[ 9489.996179] Failed to read irqs, code=-19
```

In a separate experiment (D), a further 300 ms delay still produced a
version read failure (`-ENXIO` at +737 ms). These results favor waiting
before the first version read. They do not prove that the echo persists
indefinitely or that 500 ms is the minimum delay.

### C. Enter S3 from the echo state

The IRQ failed after the echo. There was no forced status read. The sleep
write got a NAK and 0010 recovered the device **before** entry into S3.
The kernel suspend counters went from 5 successes and 0 failures to 6 and
0. After wake, the test counted five pad and four TrackPoint events. This
shows the complete suspend path worked. It cannot isolate resume alone.

```text
[10333.238767] ABC mismatch reg=0x6 got=4 expected=1 (06 00 01 00)
[10333.239679] Failed to read irqs, code=-5
[10336.374029] PM: suspend entry (deep)
[10337.889309] Failed to write sleep mode: -6.
[10337.894852] SMBus mapping refreshed after NAK, F01 status 0x81
[10337.895202] SMBus recovery status 0x00, IRQ mask c8 00
[10337.895750] ACPI: PM: Preparing to enter system sleep state S3
[10337.898732] ACPI: PM: Waking up from system sleep state S3
[10337.920125] PM: suspend exit
```

### E. 0012 with IRQ enabled, no forced reads

The reset worker only wrote the command. On a read NAK or a mismatched
block the IRQ path waits 500 ms under the page mutex before activating
SMBus. Healthy NAKs incur that delay too. The existing 300 ms settle
before configuration remains separate. If configuration returns `-ENXIO`,
the driver refreshes again and retries once only if F01 is still
unconfigured and outside flash mode. A malformed recovery status still
fails closed. Suspend skips the added initial wait.

The same instrumented module completed the original two-byte IRQ read
in all three runs, 868, 869 and 1,215 ms after the pre-write log. The
first two capture windows recorded 0/0 and 2/0 pad/TrackPoint events.
The third run exercised the extra configuration attempt and confirmed
both devices before the PS/2 round trip. Capture stopped at four events
per device.

```text
[11516.008039] ABC E writing F01 reset
[11516.011052] ABC E worker ret=0
[11516.551145] ABC version raw=2
[11516.553049] SMBus mapping refreshed, F01 status 0x81
[11516.862143] rmi_driver_reset_handler: Failed to read current IRQ mask.
[11516.894053] ABC version raw=2
[11516.896039] SMBus mapping refreshed, F01 status 0x81
[11517.221046] SMBus recovery status 0x00, IRQ mask c8 00
[11517.223041] ABC retry reg=0x7 len=2 ret=0
Motion events only: {'pad': 4, 'stick': 4}
```

This tests commanded resets on this firmware. Spontaneous resets and a
real suspend with 0012 remain untested. Fedora has built-in psmouse and
the two modules are loaded manually. The repository checker confirmed
the RMI binding and transport but failed its DKMS installation checks.

## Local verification of 0012

- Applied all 12 patches in DKMS order to the pinned sources. All three
  modules built against the running kernel. BTF generation was skipped
  because the local build lacks `vmlinux` and matching `pahole`.
- `checkpatch.pl --strict` reported zero errors, warnings or checks.
- A userspace replay compiled the patched transport and system PM paths
  with simulated SMBus responses and GCC UBSan trap mode. All 1,056 length
  pairs passed. Cases included a one-off mapping echo during NAK recovery,
  persistent mismatches, invalid version, flash mode, IRQ-mask failures,
  concurrent recovery and suspend fallback.
