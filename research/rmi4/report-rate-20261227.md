# F12 report rate on the L15 Gen 2 AMD, 2026-12-27

[Issue #5](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/5#issuecomment-8114252548),
LEN0418, Synaptics TM3471-040, firmware 3972352, Fedora
`7.3.9-300.fc45.x86_64`, SMBus with patches 0008–0010.

## One and two fingers

A and G used Fedora's `rmi_core`. In B, F01 control 0 bit 6 read back
set before and after motion. H used [this diff](f12-data1.diff) alone.

```text
2026-12-27T03:06:40+08:00 saved=c0 read=40 status=00
2026-12-27T03:06:59+08:00 saved=c0 read=40 status=00

phase fingers IRQ_Hz SYN_Hz moving_Hz median_ms p95_ms max_ms
A-stock 1 67.9 67.7 66.5 14.738 15.489 44.245
A-stock 2 67.9 67.9 67.9 14.735 15.265 15.512
B-bit6 1 67.68 67.68 66.28 14.7785 15.493 44.236
B-bit6 2 67.69 67.69 67.69 14.779 15.267 15.734
G-full 1 68.42 68.42 65.02 14.5055 15.43 44.017
G-full 2 66.73 66.73 64.53 15.0 15.514 44.506
H-data1 1 136.82 134.82 127.43 7.491 7.564 51.028
H-data1 2 132.32 132.32 127.12 7.502 8.023 45.001
```

Each row covers five seconds of continuous motion with unchanged tracking
IDs, starting at least 350 ms after contact. `IRQ_Hz` is F12 source 3 in
`/proc/interrupts`. `SYN_Hz` counts evdev `SYN_REPORT` frames. The last
four columns use only frames with `ABS_MT_POSITION_X` or `Y` changes,
counting each frame once. Rates use the first and last timestamps of the
respective frames.

## What changed

The [attention handler](https://github.com/gregkh/linux/blob/v7.3.9/drivers/input/rmi4/rmi_f12.c#L256-L287)
reads the full 79 bytes but processes only Data1. On this pad that is
four 8-byte objects at offset zero. Reading 32 bytes instead takes one
SMBus block rather than three (32 + 32 + 15). The diff checks the transport
and layout at probe, not the laptop model. It leaves the buffer allocation,
F01 settings and interrupt status read alone.

Excerpts from a separate layout probe, then the G and H traces respectively:

```text
rmi4_f12 rmi4-00.fn12: L15 prefix trial data1 offset=0 size=32 objects=4 read=32

@frames: 801
@packet_bytes[2]: 3
@packet_bytes[79]: 805

@frames: 2203
@packet_bytes[2]: 6
@packet_bytes[32]: 2210
```

`@packet_bytes` counts logical `rmi_smb_read_block` requests from F12
entry until IRQ return, not individual bus transactions. Timing covers
`rmi_irq_fn` entry to return for calls that reached `rmi_f12_attention`.

```text
trace IRQ_samples median_IRQ_ms p95_IRQ_ms max_IRQ_ms IRQ_ge_8ms F12_entry_to_IRQ_return_median_ms
timing-G-full.rhEHI37n 801 11.5862 11.841 15.6831 801 10.5421
timing-H-data1.zSKgGIRe 2203 5.1664 5.3897 6.2374 0 4.0862
```

H also reported all four slots and 41 TrackPoint relative events. During
normal use I saw missed taps and occasional unintended zoom while scrolling.
Some traces show a finger changing to a palm just before lift-off. I could
reproduce a missed subsequent tap in libinput replay at both 15 and 7.5 ms.

## Reproducing the build

Use a clean Linux v7.3.9 tree and matching kernel headers, not this
repository's older `research/rmi4/src`. From the Linux tree root:

```sh
patch -p1 --fuzz=0 < "$repo/research/rmi4/f12-data1.diff"
make -C "/lib/modules/$(uname -r)/build" M="$PWD/drivers/input/rmi4" W=1 rmi_core.ko
```

Here `repo` is the path to this repository. The diff is outside DKMS.
For another pad, the useful comparisons are the Data1 offset, size and
object count, and whether interrupts keep arriving with the shorter read.
