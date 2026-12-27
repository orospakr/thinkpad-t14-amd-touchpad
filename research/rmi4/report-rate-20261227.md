# F12 report rate on the L15 Gen 2 AMD, 2026-12-27

[Issue #5](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/5#issuecomment-8114252548),
LEN0418, Synaptics TM3471-040, firmware 3972352, Fedora
`7.3.9-300.fc45.x86_64`, SMBus with patches 0008–0010.

F01 bit 6 read back set before and after motion in B, but the interval
stayed near 15 ms. G used Fedora's `rmi_core`. H changed only the
[F12 read](f12-data1.diff), keeping stock F01 settings.

```text
2026-12-27T03:06:40+08:00 saved=c0 read=40 status=00
2026-12-27T03:06:59+08:00 saved=c0 read=40 status=00

phase fingers IRQ_Hz SYN_Hz moving_Hz median_ms p95_ms max_ms
B-bit6 1 67.68 67.68 66.28 14.7785 15.493 44.236
B-bit6 2 67.69 67.69 67.69 14.779 15.267 15.734
G-full 1 68.42 68.42 65.02 14.5055 15.43 44.017
G-full 2 66.73 66.73 64.53 15.0 15.514 44.506
H-data1 1 136.82 134.82 127.43 7.491 7.564 51.028
H-data1 2 132.32 132.32 127.12 7.502 8.023 45.001
```

Each row covers five seconds of motion with stable tracking IDs, skipping
the first 350 ms. `IRQ_Hz` counts F12 source 3, `SYN_Hz` all evdev frames.
The last four columns count only frames with position changes, once per
frame. The 51 ms gap included four reports without position changes.

## What changed

The [handler](https://github.com/gregkh/linux/blob/v7.3.9/drivers/input/rmi4/rmi_f12.c#L256-L287)
requests 79 bytes (32 + 32 + 15) but uses only Data1. All four objects
fit in the first block. A separate layout probe logged:

```text
rmi4_f12 rmi4-00.fn12: L15 prefix trial data1 offset=0 size=32 objects=4 read=32
```

Across the G and H traces, the median interval between Host Notify calls
for address 0x2c fell from 14.68 to 7.34 ms. Median time in `rmi_irq_fn`
for calls handling F12 fell from 11.59 ms (801 calls) to 5.17 ms (2,203).
H reported all four slots and 41 TrackPoint relative events.

Fedora's built-in `psmouse` bypasses 0003. The stock driver cached doze
interval 3; a separate trial at 6 still gave ~7.5 ms between tap frames.

On this L15 I missed taps after swipes with the F12 change alone. When a
contact first becomes a palm at lift-off, libinput can miss the release
and ignore the next tap. This reproduced in replay at both 15 and 7.5 ms.
The [libinput 1.32.0 diff](libinput-1.32.0-palm-up.diff) fixed that in
daily use at 130 Hz. It is a separate userspace build, not applied by DKMS.

## Reproducing the build

From a clean Linux v7.3.9 tree with matching headers, set `repo` to this
repository's path. The diff is outside DKMS and matches by SMBus transport
and layout, not model. On v7.0, port the guard to the Data1 block and use
`f12->data1_offset` because `data_offset` has already advanced there.

```sh
patch -p1 --fuzz=0 < "$repo/research/rmi4/f12-data1.diff"
make -C "/lib/modules/$(uname -r)/build" M="$PWD/drivers/input/rmi4" W=1 rmi_core.ko
```
