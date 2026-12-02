# TrackPoint dropout: plan for catching the trigger

Status: **planned, not set up.** The evidence so far is in [NOTES.md](NOTES.md).

## The problem in one paragraph
During normal use, the TrackPoint and its buttons suddenly stop. Nothing is logged in the kernel, and the touchpad carries on working.

When it's in this state:
- Pushing the TrackPoint raises no IRQ 7 at all.
- Commands sent to it through the pad's F03 pass-through get no reply: no ACK, and no timeout-flagged byte either.

A suspend/resume fixes it. On resume the TrackPoint answers its first command at once, without being reset itself. So the part that gets stuck is most likely the pad firmware's F03 PS/2 guest port.

What's missing is the trigger. Since nothing is logged, we need a record of the seconds before it dies.

## Tier 1: kprobe flight recorder (no rebuild)
Set up a dedicated ftrace instance (`/sys/kernel/tracing/instances/tpwatch`) with an overwriting ring buffer and `trace_clock=mono`, so timestamps line up with `journalctl -o short-monotonic`.
- It's runtime only and changes no driver behaviour.
- It's lost on reboot, so it needs a script to re-arm it each boot.
- When the TrackPoint dies: stop the instance (`tracing_on=0`), then dump `trace`.
  TrackPoint traffic stops at death, so the end of the buffer is the moment before it.

Probes (all present in `/proc/kallsyms` on 7.2.15-1-omarchy):

| Probe | Captures | Question it answers |
|---|---|---|
| `rmi_dbg`, filtered to `rmi_f03_attention` / `rmi_f03_pt_write` callers | every F03 RX byte with T/P flags, every TX byte | Last packets before death: mid-packet? a flagged byte? right after a command? |
| `rmi_f03_attention` entry + `%return` | F03 attention count and result | Does the pad stop raising F03 attention, or keep raising it with empty buffers? |
| `rmi_f01_attention`, `rmi_driver_reset_handler` | pad status/reset events | **Did the pad firmware reset itself**, and did the driver recover without re-initialising the pass-through? |
| `rmi_process_interrupt_requests%return` (errors only) | IRQ status read failures | A lost or failed attention at the moment of death? |
| `rmi_smb_read_block%return`, `rmi_smb_write_block%return` (errors only) | SMBus transfer errors | Bus error or collision during an F03 transfer? |
| `piix4_transaction%return` (errors only), `piix4_asf_irq_handler` | ASF/SMBus controller errors, Host Notify | Did our ASF Host Notify path misbehave around the death? |

Design rules:
- **No high-rate touchpad events** (F12 attentions, every IRQ). Otherwise the moment of death gets overwritten before anyone notices. With only TrackPoint traffic, resets and errors recorded, a few MB per CPU covers hours.
- **Never probe the shared serio/i8042 byte path** (`serio_interrupt`, `ps2_interrupt`): it would record keystrokes. TrackPoint bytes are taken at the F03 layer instead.
- `rmi_dbg` is always called whether or not `rmi_core.debug_flags` is set, because the check is inside it. That makes it a cheap tap for F03 bytes: args are `%di` flags, `%dx` fmt, `%cx` `__func__`, and `%r8` the byte.

Before leaving it running:
- Confirm the struct offsets used in any fetchargs with `pahole` against `/sys/kernel/btf/rmi_core`.
- Push the TrackPoint and check the bytes appear.
- Check the buffer fill rate.

## Tier 2: driver instrumentation (after Tier 1 points somewhere)
Add permanent, rate-limited warnings and counters at whatever Tier 1 implicates. For example:
- an F03 attention with no valid output buffer data;
- a pad-reported reset;
- F03 commands timing out while the pad itself is healthy.

This could go upstream with the eventual fix. Note that `rmi_core` is currently the stock module, not one of our DKMS modules, so patching it means carrying a fourth module.

## Fix directions, depending on what we find
1. **Avoid the trigger,** if it's specific: a bus collision, a pad reset, or a doze interaction (0003 changed the doze interval).
2. **Detect and recover automatically:** reset the pad or F03 when pass-through commands time out. The catch is that a silent TrackPoint looks idle, so detection needs an active probe or a hook somewhere.
3. **Cheaper manual recovery** than a full suspend, if one exists that respects the safety rules (no reconnect of serio1, no F4 to the pad).

## Recovery today
Suspend and resume. A `psmouse` + `rmi_smbus` reload also worked on 2026-10-16.
