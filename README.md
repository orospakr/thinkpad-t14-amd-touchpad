# thinkpad-t14-amd-touchpad

Runs the Synaptics touchpad in the ThinkPad T14 Gen 2a and P14s Gen 2 AMD,
the T14 and P14s Gen 1 AMD, the E495 and the E595 over RMI4/SMBus
(InterTouch) instead of the PS/2 fallback the stock kernel leaves it on.
Three in-tree kernel modules are rebuilt by DKMS from pristine kernel
sources plus the patches in `patches/`, and installed under `/updates` so
they shadow the stock ones:

| Module | Patch | What it fixes |
|---|---|---|
| `i2c-piix4` | 0001 | The AMD FCH SMBus controller gains SMBus Host Notify through its ASF target block (ACPI `SMB0001`). Without it psmouse cannot use the SMBus path at all. |
| `rmi_smbus` | 0002 | After suspend the pad was reconfigured too soon after the PS/2 reset psmouse sends at resume, leaving it at 80 Hz or with a jump on the first touch. A 300 ms settle fixes both. |
| `rmi_smbus` | 0008 to 0012 | Reject malformed block lengths, refresh mappings after a read NAK or length mismatch, and let system suspend proceed if recovery from a NAK fails. |
| `psmouse` | 0003 to 0007 | Sets the F01 doze interval Lenovo's Windows driver uses (short taps and two-finger touches were missed at the default), and adds `LEN2073` (Gen 2 AMD), `LEN2064` (Gen 1 AMD), `LEN205d` (E495) and `LEN205c` (E595) to the SMBus allowlist. |

On PS/2 the pad reports at 80 Hz single-finger and about 40 Hz with two
fingers; over SMBus it reports every 15 ms with two-finger gestures intact
and the TrackPoint still on its PS/2 pass-through.

**Stability.** Several machines, including ours, occasionally lose the
touchpad or the TrackPoint in the middle of a session, or boot with a delay
at the start of every touch. None of this is fixed yet. There is a
workaround for each case; see [Known issues](#known-issues).

Patches 0001 to 0012 are written for upstream and carried here until they
land; see [Carried patches](#carried-patches) for where each one stands and
when it goes away. The maintainer research is in `docs/`.

## Hardware

Tested on seven ThinkPad T14 Gen 2a AMD units (Synaptics TM3471-030, PnP
`LEN2073`), with different pad firmware and BIOS:

| Machine | CPU | BIOS | Pad firmware | Kernels | Suspend | Reported by |
|---|---|---|---|---|---|---|
| 20XLS08R00 | Ryzen 7 PRO 5850U | R1MET61W (1.31) | id 3942087 | 7.2.3-arch1, 7.2.5-omarchy | S3 | this repo |
| 20XLS08R00 | Ryzen 7 PRO 5850U | R1MET65W (1.35) | id 3418235 | linux-omarchy 7.2.5 to 7.3.10 | s2idle | this repo |
| 20XLS0A300 | not reported | R1MET64W (1.34) | id 3942087 | 7.2.5-omarchy | S3 | [@echennells](https://github.com/omacom/omarchy/pull/12055#issuecomment-5988598947) |
| 20XLS0910Q | Ryzen 5 5650U | R1MET65W (1.35) | id 3942087 (X1 Carbon glass pad, FRU 01LX660) | linux-cachyos-lts 6.18.55, linux-cachyos 7.3.1 | S3 | [#3](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/3) |
| 20XK006BUS | Ryzen 7 PRO 5850U | R1MET65W (1.35) | id 3942087 | Fedora 44, 7.3.4-200.fc44 | works, mode not reported | [#4](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/4) |
| 20XLS2DC00 | Ryzen 7 PRO 5850U | R1MET65W (1.35) | not reported | Arch, 7.3.5.arch1-1 | not reported | [#6](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/6) |
| 20XLS0BP00 | not reported | not reported | id 3418235 | NixOS, 7.3.5 (0001 to 0004 ported into the system config) | works | [@kriive in #3](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/3#issuecomment-7043586493) |

The firmware id is `rmi4-00/firmware_id` in sysfs once the pad is on RMI4
(the first three log the same PS/2 string, 10.32, before the switch, so it
does not distinguish pads). The third and fourth units carry the same pad
firmware as the first. Our two pads report bootloader V8.5, package id 2559.0001. On the second unit the same package
(0.2.2) attached over RMI4 at first boot and survived s2idle suspend/resume
with no change to the configuration. The third row is an independent report
against 0.2.2 built from omacom/omarchy-pkgs#472: RMI4 attach, TrackPoint on
the pass-through, clean S3 resume, and 15.0 ms one- and two-finger report
intervals against 13.0 and 25.0 ms on PS/2. The fourth row is CachyOS on
0.2.3, the first run on a 6.18 or a 7.3 kernel: RMI4 attached on both. Its
pad is a glass replacement from an X1 Carbon, which reports the same part
and firmware as the stock pads. Some of its boots come up with a
[delay at the start of every touch](#every-touch-starts-with-a-delay-after-some-boots).
The fifth row is the first 20XK (the 20XL's sibling machine type), on
Fedora with `psmouse.synaptics_intertouch=1` because psmouse is built in
there (see below). The sixth is Arch with the 0.2.4-1 package; the owner reports
that the random pad freezes they had on PS/2 are gone. The seventh runs the
patches ported into a NixOS configuration, and shows the same delay.

Anything with the same shape should work: an AMD FCH SMBus controller
(`1022:790b`) whose ACPI `SMB0001` device describes the second port with an
IO base and IRQ, and a Synaptics pad that supports RMI4 over SMBus. The
allowlist matches the PnP ID in the laptop's ACPI tables, not anything the
pad reports, so a replacement pad is matched by the machine it sits in.
Reports from other machines are welcome.

Other machines reported working:

| Machine | CPU | BIOS | Touchpad | Distribution, kernel | Reported by |
|---|---|---|---|---|---|
| T14 Gen 1 AMD (20UD001AMH) | Ryzen 7 PRO 4750U | R1BET87W (1.56) | Synaptics TM3471-020, `LEN2064`, firmware id 3972349 | Fedora 44, 7.2.9-201.fc44 | [#1](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/1) |
| E495 | Ryzen 5 3500U | not reported | Synaptics TM3471-020 (replacement part), `LEN205d`, firmware id 3972349 | AnduinOS 2.0.4, 7.0.0-38-generic and 7.0.0-42-generic | [#2](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/2) |
| L14 Gen 1 AMD | not reported | not reported | Synaptics TM3471-020, `LEN0411`, firmware id 3972349 | Ubuntu, 7.0.0-42-generic | [#5](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/5) |
| E595 (20NFCTO1WW) | Ryzen 7 3700U | R11ET51W (1.31) | Synaptics TM3471-020, `LEN205c`, firmware id 3972349 | Fedora 45, 7.3.6-300.fc45 | [#7](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/7) |
| L15 Gen 2 AMD (20X7CTO1WW) | Ryzen 7 PRO 5850U | R1KET51W (1.36) | Synaptics TM3471-040, `LEN0418`, firmware id 3972352 | Bluefin 45.20261218.1 and 45.20261222, 7.3.9-300.fc45 | [#8](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8) |

The T14 Gen 1 AMD run was on 0.2.2, before `LEN2064` was on the allowlist (0005, from
0.2.3), and Fedora builds psmouse into the kernel, so it used only 0001 and
0002 with `psmouse.synaptics_intertouch=1` on the kernel command line. RMI4 attached
once the patched `i2c-piix4` loaded, with 15 ms one- and two-finger
reports, working taps, three suspend cycles, and the TrackPoint on the
pass-through reporting every 7 to 8 ms instead of 23 to 40 ms.

The E495 run was 0.2.3 plus the `LEN205d` entry that 0.2.4 carries as
0006, with all three modules from DKMS. It is the first run of 0001 on a
Picasso (Zen+) FCH; the other machines here are Renoir and Cezanne. RMI4
attached without `psmouse.synaptics_intertouch=1`, two-finger scrolls
reported every 15 ms against about 25 ms on PS/2, the TrackPoint stayed on
the pass-through, and S3 suspend/resume worked. `LEN205d` is not on 0003's
doze list and does not need to be: at the firmware's default doze settings
20 of 20 quick taps registered and 446 scroll events produced no pinch. The
pad is a replacement part; its board and firmware ids match an
[earlier E495 report](https://lore.kernel.org/linux-input/be58d0e5-feb0-46e1-b43e-e873de461802@carsten-raddatz.de/) on linux-input, which stopped at `SMbus
companion is not ready yet` for want of Host Notify.

`LEN0411` (L14 Gen 1 AMD) has been on mainline's SMBus allowlist all
along, so on that machine only 0001 is missing; the report shows psmouse
giving up with `SMbus companion is not ready yet` until the patched
`i2c-piix4` loads, then attaching on its retry. Two-finger reports came at
about 70 Hz against 40 Hz on PS/2, and the TrackPoint at 100 Hz. Building
against a 7.0 kernel tree (`tools/refresh-sources.sh v7.0`) needs
`drivers/input/mouse/hgpk.h` added to `tools/sources.list`, since 7.0's
`psmouse-base.c` still includes it.

The E595 is the same pad and firmware as the E495 under a different PnP ID,
`LEN205c`. The reporter added it to the allowlist as 0007
([#9](https://github.com/orospakr/thinkpad-t14-amd-touchpad/pull/9), on master but not in a
release yet). It was tested with `psmouse.synaptics_intertouch=1` instead,
since psmouse is built in on Fedora; both take the same path.
Two-finger reports came every 14.5 ms against 24.9 ms on PS/2, the
TrackPoint worked on the pass-through, and S3 worked. Some two-finger
scrolls turned into pointer motion. The reporter first blamed the firmware's
palm flag, but [replaying recordings through libinput](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/7#issuecomment-7513772450)
showed that the lower finger lands in libinput's bottom software button area.
This happens just as often on PS/2, and goes away with the clickfinger click
method. It is not caused by the RMI4 driver.

The L15 used local builds of `i2c-piix4` and `rmi_smbus`, not DKMS.
`LEN0418` is not on the allowlist. A one-shot systemd service loads
the modules at `graphical.target`, writes `1` to
`/sys/module/psmouse/parameters/synaptics_intertouch` and writes `rescan`
to `/sys/bus/serio/devices/serio1/drvctl`. The kernel command line is
unchanged. With 0001 and 0002 the pad stopped once with the lid closed.
With 0008 to 0010 added, the L15 completed five S3 cycles. In a separate
build that simulated one refused interrupt read, F01 reported `0x00`, the
retry succeeded and both devices continued reporting motion.

Switching back from that test build exposed a probe failure: the first
PDT entry at `0x00e9` returned four bytes instead of six. Patch 0008
rejected the short read and neither input device appeared. Probing the
RMI device again failed the same way. Switching to PS/2 and back to
SMBus restored both inputs without changing the modules. The cause is
unknown.

In a second test build, the F01 sleep write and the recovery status
read were both forced to fail. The L15 still entered S3, and both the
pad and the TrackPoint reported motion after resume.

A commanded F01 reset then exposed a separate malformed-response case:
a one-byte F01 status read returned `06 00 01 00`, a mapping-table entry.
With 0008 to 0010 this could be truncated to status `0x06`; 0011 rejects
the mismatched length with `-EIO` before copying data. On the L15 test
module, the IRQ read and two later status reads were rejected this way.
The first mismatch occurred 63 ms after the reset command was logged.
With the original 0012, three commanded resets recovered in the interrupt handler.
Each time F01 went from `0x81` to `0x00` with interrupt mask `c8 00`
and the original interrupt read succeeded on retry. Both devices reported
motion during the third test. In a separate test through 0011, a failed
sleep write triggered recovery before S3 and both devices reported motion
after wake. See the [timestamped test logs](research/rmi4/followup-20261226-length-mismatch.md).

On a kernel with psmouse built in (Fedora), the DKMS copy of psmouse is
unused: 0003 to 0007 do not take effect. For pads outside the built-in
allowlist, set `psmouse.synaptics_intertouch=1` on the kernel command line
or use the runtime method above. Fedora's DKMS also installs into `/extra`
rather than `/updates`; both work.

## Known issues

As of 2026-12-22, four problems are open. Most are intermittent and leave
nothing in the kernel log when they start.

| What you see | Seen on | Workaround | Fix |
|---|---|---|---|
| [TrackPoint stops, pad keeps working](#the-trackpoint-stops-the-pad-keeps-working) | T14 Gen 2a | suspend and resume | none yet, trigger unknown |
| [Pad and TrackPoint both stop, and suspend fails](#the-pad-and-trackpoint-stop-together-and-suspend-fails) | E595, L15 Gen 2 AMD, T14 Gen 2a | rebind `rmi4_smbus`, or reboot | 0009 and 0010 handle read and suspend NAKs ([#10](https://github.com/orospakr/thinkpad-t14-amd-touchpad/pull/10)). 0011 and 0012 reject wrong lengths and try a delayed refresh ([#11](https://github.com/orospakr/thinkpad-t14-amd-touchpad/pull/11)). The reset trigger remains unknown. |
| [Pad and TrackPoint stop after fast three-finger swipes](#a-burst-of-three-finger-swipes-stops-the-pad-and-trackpoint) | T14 Gen 1 AMD | rebind psmouse | retry suggested in [#8](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8), untested |
| [Every touch starts with a delay after some boots](#every-touch-starts-with-a-delay-after-some-boots) | T14 Gen 2a (three units) | suspend and resume once | candidate in [#3](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/3), untested |

We don't know yet whether these share a cause. What makes the first two hard
to handle is that the pad has only one way to get the driver's attention
over SMBus, the Host Notify message. A pad that has stopped sending it looks
the same as a pad nobody is touching, so the driver has nothing to react to.

**If it happens to you**, please collect this before you suspend, reboot or
rebind anything, because those clear the evidence:

1. The time it stopped, and the time of the last resume or boot.
2. `journalctl -k -b -o short-monotonic | grep -E 'rmi4|psmouse|piix4'`
3. `grep -E 'piix4-asf|rmi4' /proc/interrupts`, once before and once after
   touching the pad (or pushing the TrackPoint) for a few seconds.

Then try the workaround, and add the result to the matching issue, or open
a new one for the TrackPoint.

### The TrackPoint stops, the pad keeps working

Seen on the T14 Gen 2a on 2026-11-11, 2026-12-01 and 2026-12-07, and
probably 2026-10-16. During normal use, the TrackPoint and its buttons stop
with no kernel message. The pad's PS/2 pass-through (RMI4 F03) stops
forwarding in both directions: commands to the TrackPoint get no reply.

**Workaround: suspend and resume.** Because that also hides the problem, you
may have had it without noticing. This lists suspends that found the
TrackPoint already dead (or, if suspend also failed, the whole pad):

```
journalctl _TRANSPORT=kernel -g 'Failed to disable mouse on rmi4'
```

The trigger is not known; both deaths we could date came within 45 minutes
of a resume. See [research/trackpoint-dropout](research/trackpoint-dropout/NOTES.md)
and the [plan for catching it](research/trackpoint-dropout/TRACKPOINT-DROP-FLIGHT-RECORDER-PLAN.md).

### The pad and TrackPoint stop together, and suspend fails

Reported on an E595 (pad firmware 3972349) and an L15 Gen 2 AMD (`LEN0418`,
TM3471-040, firmware 3972352) in
[#8](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8), and
seen once on our T14 Gen 2a (firmware 3418235) on 2026-12-22. They stop
during normal use, often with no kernel message. Every suspend attempt then
aborts with `rmi4_f01 rmi4-00.fn01: Failed to write sleep mode: -6`, so
**closing the lid leaves the machine awake**.

On the L15, reactivating SMBus and clearing the cached mappings let the
driver read F01 status `0x81`: the pad had reset and lost its configuration.
[Reconfiguring it by hand](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8#issuecomment-7869571962)
restored the interrupt mask from `00 00` to `c8 00`. No register state was
read on the other two machines, so we don't know if they reset too.

After probe, 0009 responds to a read NAK by refreshing the mappings and
checking F01 before retrying once. If the original read or the F01
status read returns the wrong length, 0011 discards that block. With
0012, a read NAK or initial length mismatch starts a 500 ms wait before
the first SMBus version read. This also delays an occasional healthy NAK.
Outside flash mode, the driver reconfigures if F01 reports an unconfigured
pad or any requested interrupt is masked. A mask read error fails recovery.
Each attempt waits another 300 ms. If configuration gets a
NAK, the driver refreshes the mappings, checks for flash mode and tries
once more. F01 can already report configured when a later write fails.
The driver verifies the final status and interrupt mask.

A silent pad can stay dead until the first sleep-mode write. If that
gets a NAK, 0010 tries recovery and retries suspend once if recovery
succeeds. If either step fails, the driver warns and lets system suspend
proceed so resume can set the pad up again. The trigger for spontaneous
resets remains unknown.

**Workaround: rebind `rmi4_smbus`**, which sets the pad up again. It works
on the E595. It has not been tried on a dead T14 Gen 2a pad, where we
rebooted; reloading `rmi_smbus` on a working one left the TrackPoint dead
until psmouse was reloaded, so rebind psmouse as well (next section) if the
pad comes back without it:

```
dev=$(basename /sys/bus/i2c/drivers/rmi4_smbus/*-002c)
sudo sh -c "echo $dev > /sys/bus/i2c/drivers/rmi4_smbus/unbind"
sudo sh -c "echo $dev > /sys/bus/i2c/drivers/rmi4_smbus/bind"
```

### A burst of three-finger swipes stops the pad and TrackPoint

Reported on a T14 Gen 1 AMD with pad firmware 2867793
([#8](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8)),
reproducible there every time. One read from the pad right after a Host
Notify fails (`rmi4_physical rmi4-00: Failed to read irqs, code=-6`) and the
pad never notifies again, although it still answers SMBus reads. That error
alone does not mean the pad is dead: the T14 Gen 2a logs one now and then
and carries on.

**Workaround: rebind psmouse to the pad**, which resets it without reloading
any modules:

```
sudo sh -c 'echo serio1 > /sys/bus/serio/drivers/psmouse/unbind'
sudo sh -c 'echo serio1 > /sys/bus/serio/drivers/psmouse/bind'
```

### Every touch starts with a delay after some boots

Reported on two T14 Gen 2a units in
[#3](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/3), and
measured on ours after a boot on 2026-12-22. The pointer reacts late to
every swipe, and scrolls can be read as pinches. The kernel log looks the
same as on a good boot. Reloading psmouse can also cause it.

**Workaround: suspend and resume once.** That has cleared it each time it
was tried.

The likely cause is that rmi4 configures the pad too soon after the PS/2
reset psmouse sends while probing. 0002 fixes the same symptom at resume
with a 300 ms wait. The same wait at probe is the candidate fix, and has not
been tested on hardware.

To check a boot with a number instead of by feel, record half a minute of
one-finger drags, starting each from a resting finger and lifting between
them (needs `evtest`; run it from a clone of this repo):

```sh
n=$(grep -A5 'TM3471' /proc/bus/input/devices | grep -o 'event[0-9]*' | head -1)
sudo timeout 30 stdbuf -oL evtest /dev/input/$n > drags.evtest
python3 research/doze/firstdelta.py drags.evtest
```

A median first-frame jump of 0 is healthy; our bad captures had medians of
57 to 94 units (12 units are 1 mm). The measurements are in
[research/doze/WAKE-JUMP.md](research/doze/WAKE-JUMP.md).

## Install

The latest release is 0.2.4, built from the 7.2.9 sources. It also builds
and runs on 7.3 kernels, with a series warning in the DKMS log. Master has
moved to the 7.3.10 sources and adds the E595 (0007) and the recovery
patches 0008 to 0010. This branch also includes 0011 and 0012. All of
these changes are unreleased.

Install the headers for your kernel first (`linux-omarchy-headers`,
`linux-headers`, ...).

Omarchy has the package in its own repository:

```sh
sudo pacman -S thinkpad-t14-amd-touchpad-dkms
reboot
thinkpad-t14-amd-touchpad-check
```

Omarchy does not install it on these machines by itself yet; that is
proposed in [omacom/omarchy#12055](https://github.com/omacom/omarchy/pull/12055).

Arch Linux:

```sh
git clone https://github.com/orospakr/thinkpad-t14-amd-touchpad
cd thinkpad-t14-amd-touchpad/packaging/arch
makepkg -si
reboot
thinkpad-t14-amd-touchpad-check
```

The PKGBUILD builds the latest release, not the checkout it sits in.

Any distribution with DKMS: copy the tree to
`/usr/src/thinkpad-t14-amd-touchpad-<version>` and run
`dkms install thinkpad-t14-amd-touchpad/<version>`. The version is the
`PACKAGE_VERSION` in `dkms.conf`.

`thinkpad-t14-amd-touchpad-check` reports whether the three modules are
installed, loaded from the DKMS copies, and whether the touchpad is on the RMI4
transport. Run it after every kernel update. If DKMS fails to build, the
stock modules load and the pad silently returns to PS/2; the check makes
that visible.

Two side effects of the DKMS route, both expected. Installing or updating
the package rebuilds the initramfs, because mkinitcpio's install hook
triggers on `usr/src/*/dkms.conf` (on a UKI setup that is a new image). And
the three modules are unsigned, so the kernel sets the `O` and `E` taint
flags; a kernel that enforces module signatures will not load them.

The pad's input device is renamed from `SynPS/2 Synaptics TouchPad` to
`Synaptics TM3471-030` (`synaptics-tm3471-030` in Hyprland), and anything
keyed on the old name has to follow it. Omarchy's `omarchy-hw-touchpad`
used to match on the name alone, so the touchpad toggle, its menu entry
and the `XF86TouchpadOn`/`Off` binds found no device; omacom/omarchy#14431
added a fallback to udev's `ID_INPUT_TOUCHPAD`, which finds the renamed
pad, so they work again on Omarchy releases that include it.

## Remove

```sh
sudo pacman -Rns thinkpad-t14-amd-touchpad-dkms   # or: dkms remove thinkpad-t14-amd-touchpad/<version> --all
reboot
```

DKMS restores the stock modules it replaced.

## Carried patches

This is a carry, not a fork: every patch is aimed at a specific upstream
tree, and the package exists only until the kernels Omarchy and Arch ship
contain the same fixes. This table is the contract.

| Patch | Upstream tree | Status | Goes away when |
|---|---|---|---|
| 0001 `i2c: piix4:` SMBus Host Notify through the ASF target block on `SMB0001` platforms | linux-i2c (Andi Shyti, Jean Delvare) | Not yet posted. Will go out as an RFC that answers the 2024 review which moved AMD ASF support into `i2c-amd-asf-plat`: that driver cannot bind here because `acpi_platform.c` refuses a platform device for `SMB0001` when it has `_CRS`. | The running kernel's `i2c-piix4` (or any driver) offers `I2C_FUNC_SMBUS_HOST_NOTIFY` on the aux port. |
| 0002 `Input: synaptics-rmi4:` let the device settle after the PS/2 reset on SMBus resume | linux-input (Dmitry Torokhov) | Not yet posted. One open measurement first: whether 250 ms at the same position also works, and whether 300 ms through the existing `reset_delay_ms` does not (see `docs/SHIP-PLAN.md`). | Merged and present in the running kernel's `rmi_smbus`. |
| 0003 `Input: synaptics:` set the RMI4 doze interval Lenovo's driver uses on affected pads | linux-input | Not yet posted. | Merged and present in the running kernel's `psmouse`. |
| 0004 `Input: synaptics:` enable InterTouch on the ThinkPad T14/P14s Gen 2 AMD (`LEN2073`) | linux-input | Not yet posted; goes last, after 0001 is in, because `LEN2073` alone was tried in March 2026 and did nothing. | Merged, together with a kernel that satisfies 0001. |
| 0005 `Input: synaptics:` re-enable InterTouch on the ThinkPad T14/P14s Gen 1 AMD (`LEN2064`) | linux-input | Not yet posted; goes with 0004. Mainline added `LEN2064` in 2022 (e4ce4d3a939d) and removed it (2fd003ee8ade) because Host Notify was unavailable, which 0001 supplies. | Merged, together with a kernel that satisfies 0001. |
| 0006 `Input: synaptics:` enable InterTouch on the ThinkPad E495 (`LEN205d`) | linux-input | Not yet posted; goes with 0004 and 0005. An [E495 report on linux-input](https://lore.kernel.org/linux-input/be58d0e5-feb0-46e1-b43e-e873de461802@carsten-raddatz.de/) in August 2026 stopped at "SMbus companion is not ready yet", the missing Host Notify that 0001 supplies. | Merged, together with a kernel that satisfies 0001. |
| 0007 `Input: synaptics:` enable InterTouch on the ThinkPad E595 (`LEN205c`) | linux-input | Not yet posted; goes with 0004 to 0006. Same pad and firmware as the E495; contributed by @sa20001 in [#9](https://github.com/orospakr/thinkpad-t14-amd-touchpad/pull/9). | Merged, together with a kernel that satisfies 0001. |
| 0008 `Input: rmi_smbus` bound SMBus block reads | linux-input | Not yet posted. Limits the copy to the requested length and reports short reads. | Merged and present in the running kernel's `rmi_smbus`. |
| 0009 `Input: synaptics-rmi4` recover SMBus mappings after a NAK | linux-input | Not yet posted. Addresses the failed interrupt read in [#8](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8). | Merged and present in the running kernel's `rmi_smbus`. |
| 0010 `Input: synaptics-rmi4` let system suspend proceed after a NAK | linux-input | Not yet posted. Uses 0009 when the first NAK occurs at suspend. | Merged and present in the running kernel's `rmi_smbus`. |
| 0011 `Input: rmi_smbus` reject SMBus block length mismatches | linux-input | Follow-up to [#10](https://github.com/orospakr/thinkpad-t14-amd-touchpad/pull/10), not yet posted. Rejects oversized replies before they can be interpreted as register data. | The running kernel must reject malformed replies safely. |
| 0012 `Input: rmi_smbus` let the pad settle before read recovery | linux-input | Delayed activation and one configuration retry tested with commanded resets on the L15. The initial IRQ mask check has only been tested in replay. | The running kernel handles this recovery path. |

The whole package is retired once a stock Omarchy or Arch kernel drives the
pad over SMBus on its own: with the package removed,
`grep Phys /proc/bus/input/devices` shows the Synaptics device on an `rmi4-`
path. Each row's status is updated as patches are posted and merged, with
the lore link in the patch file's header.

### Kernel policy

The policy is "the patches apply and the modules build". DKMS applies
`patches/` and compiles on every kernel install; if either step fails, the
DKMS hook reports it and the stock modules load, so the pad silently
returns to PS/2 and `thinkpad-t14-amd-touchpad-check` says so.
`tools/pre-build.sh` adds a warning to the DKMS log when the kernel is from
a different series than the pristine sources, because a driver from another
series can compile and still misbehave. When that warning appears a
refreshed release is due:

```sh
tools/refresh-sources.sh v7.4.1      # replace the pristine files, update KERNEL_SOURCE
tools/try-patches.sh build           # apply patches/ to a scratch copy and compile
```

then bump `PACKAGE_VERSION` and the package version and tag a release.

CI (`.github/workflows/build.yml`) does this check weekly and on every
push against three kernels: the current Arch `linux-headers`, Omarchy's
`linux-omarchy-headers`, and mainline `master`. For the two packaged
kernels it also refreshes the sources to that kernel's own tag and applies
the patches again, so a series bump shows up as a failing job before it
reaches a machine.

### Known gap: patches the distribution kernel carries in these files

The three modules are rebuilt from pristine kernel.org sources, so any
change the distribution kernel carries in the same files is dropped on that
kernel unless this package carries it too. CI lists those patches.

With the 7.3 sources there is nothing to carry. In the CI run of 2026-12-23,
neither `linux-omarchy` 7.3.10-5 nor Arch's `linux` 7.3.9.arch1-1 patched any
of the rebuilt files.

When a distribution kernel does carry a mainline commit in these files, the
commit goes in `patches/backports/` unchanged apart from a `cherry picked
from` line, and is listed in `dkms.conf` after this project's own patches.
It is dropped again at the source refresh that brings it in. The 7.2 sources
carried two this way for `linux-omarchy` 7.2.x (761c2040a7d4, a psmouse
use-after-free during protocol disconnect, and 7f9c8c6716a9, signed
coordinates in `focaltech.c`); both are in the 7.3 files.

The Omarchy and Arch CI jobs list every distribution patch that touches a
rebuilt file, carried or not, so each entry there needs checking against
`patches/backports/`. CI's mainline job leaves that directory out, because
mainline already has those commits.

## How the tree is built

`drivers/` holds unmodified files from the kernel tag named in
`KERNEL_SOURCE`, fetched one file at a time by `tools/refresh-sources.sh`
from the stable tree on git.kernel.org. `patches/` holds this project's
patches in upstream format. DKMS applies them with `patch -p1` at
build time, in the order of `PATCH[]` in `dkms.conf`, so a patch either
applies or fails loudly. They are the same files that go to the mailing
lists.

The kernel-series policy and the refresh procedure are under
[Kernel policy](#kernel-policy) above.

Layout:

- `dkms.conf`, `Makefile`, `KERNEL_SOURCE`, `drivers/`, `patches/`, `tools/`: the DKMS source tree
- `packaging/arch/`: PKGBUILD, modprobe drop-in, install scriptlet
- `docs/`: ship plan, upstreaming notes (both from September 2026)
- `AGENTS.md`: working notes for people and coding agents changing this repo
- `research/`: the investigation that produced the patches, with captures, harnesses and the original write-ups. Not part of the package.

## License

GPL-2.0-only, the same as the kernel files it patches. See `LICENSE`.
