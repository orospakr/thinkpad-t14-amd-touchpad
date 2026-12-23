# TrackPoint silent dropout: 2026-12-01 (gondolin, 0.2.4, 7.2.15-1-omarchy)

Silent: no kernel message at dropout. The touchpad was unaffected. Last resume was at 21:22; reported at ~21:50.
Suspend mode is `s2idle`; the August logs said `deep`.
serio2 / event15 date from boot (Nov 5), so the device survived ~40 suspends without a reconnect or rescan.

## Capture (capture.sh, capture-20261201-220220.log)
| phase | irq7 | TP events | pad events |
|---|---|---|---|
| idle | 0 | 0 | 0 |
| TrackPoint pushed | **0** | **0** | 0 |
| touchpad | 1448 | 0 | 2379 |
-> The pad raises no attention for TrackPoint data, so nothing is lost in the host's byte path.
(The first run, capture-20261201-220013.log, is INVALID: the TrackPoint wasn't pushed.)

## Step 1 (probe-step1.sh): TrackPoint-only deactivate / sensitivity write / activate
serio2 has no serio->parent, so no commands go to the pad.
```
rmi_f03_pt_write: Wrote f5      -> psmouse serio2: f5 - -5 (no ACK in 200ms)
  Failed to deactivate mouse on rmi4-00.fn03/serio0: -5
rmi_f03_pt_write: Wrote e2      -> e2 - -5
rmi_f03_pt_write: Wrote f4      -> f4 - -5
  Failed to enable mouse on rmi4-00.fn03/serio0
```
- The SMBus writes to F03 succeed, but **no byte ever comes back**: no ACK, no F03 "Received" line, no timeout/parity-flagged byte. IRQ 7 moved by only 3.
- The TrackPoint still doesn't stream afterwards.
- So the cause is **not** a lost F4 (enable). The pass-through is unresponsive in both directions.
- A real PS/2 host port would report a timeout if the device stopped answering, and F03 has a TIMEOUT flag for exactly that. Getting nothing at all, not even timeouts, points to the pad's F03 guest port being wedged, rather than (or as well as) the TrackPoint being dead.

## History
- 2026-11-11 22:45, suspend entry: `psmouse serio2: Failed to disable mouse on rmi4-00.fn03/serio0`. This is the same F5-no-ACK signature, so the pass-through was probably already dead before that suspend, and the resume recovered it.
- 2026-10-16: a silent TrackPoint death, fixed by reloading psmouse and rmi_smbus.

## Suspend/resume with logging (probe-resume.sh, probe-resume-20261201-220810.log)
- **At suspend entry**, psmouse cleanup on serio2 sent F5/F6/F4. All got -5 with no reply: still dead.
- serio1 (the pad, over PS/2 via i8042) then gets its normal suspend/resume commands. All OK.
- **On resume**, serio2 reconnect (trackpoint_reconnect) sent E1 (read ID). It got `FA 03 12` straight away, then the full config (E2 81 4A 80, E2 2C, F3 64, E8 03, E6) and F4. Every command was ACKed.
  - No FF reset was sent to the TrackPoint.
  - It was the same input device (event15 from Nov 5), so no rescan happened.
- TrackPoint push afterwards: irq7=2254, trackpoint_events=1644. **Recovered.**

### Conclusions
- The wedge is cleared by the **pad-level** suspend/resume: the pad's PS/2 reset over serio1 and the RMI re-init, plus whatever power state the pad goes through in s2idle. The TrackPoint answered its first command after resume without being reset, which points to the pad's F03 guest port (pad firmware) as the part that was stuck.
- Every resume reconnect since boot has succeeded (no rescan, event15 unchanged). So tonight the TrackPoint was alive after the 21:22 resume and died **during use, between 21:22 and ~21:50, with no kernel log at all**. No -6 errors in that window, so the -6 errors aren't required for this.
- Nov 11 fits the same pattern: it died during use, the F5 at suspend failed, and resume revived it unnoticed.

### Open
- **The trigger is unknown.** We need the time of death to within seconds. Idea: a root user-space watcher that records the last TrackPoint event time and IRQ 7 counts.
- **Fix options:**
  - (a) Find and avoid the trigger.
  - (b) Detect the dead pass-through and reset the pad/F03 automatically. Hard, because a silent TrackPoint looks exactly like an idle one without an active probe.
  - (c) Cheap manual recovery: a pad reset without a full suspend.

## Recurrence 2026-12-07 (kernel 7.3.6-11-omarchy, booted 2026-12-05 00:17)
- Reported dead at ~17:36. The last resume was at 17:06:29 (after a 17.5 h s2idle that began 2026-12-06 23:30:25).
- No `psmouse`/`serio2`/`fn03` kernel message since boot. So every suspend entry this boot (including 23:30:25) disabled the TrackPoint without error, and the 17:06 resume reconnect succeeded. **It was alive at 17:06:29 and died silently within ~30 min.**
- Non-root check: idle 6 s gave irq7 +0. TrackPoint pushed 10 s gave irq7 **+0**. Touchpad 5 s gave irq7 +1457. Same signature as 2026-12-01: the pad raises no attention for TrackPoint data.
- Not caused by -6 errors: 2026-12-06 had `Failed to read irqs, code=-6` (22:20:02) and four F12 `-6` (17:16, 22:38, 23:01, 23:11), and the TrackPoint still answered at the 23:22 and 23:30 suspends.
- Both observed deaths came within ~30 min of a resume (12-01: resume 21:22, dead by ~21:50; 12-07: resume 17:06, dead by ~17:36). With only two samples this may just be when the laptop gets used, but it's worth testing.
- It survives a kernel change (7.2.15 to 7.3.6, same 0.2.4 DKMS modules).
- Andrew suspended at 17:38:05 before a root capture could be done. That suspend logged `psmouse serio2: Failed to disable mouse on rmi4-00.fn03/serio0` (stamped 19:31:06, at resume), and the resume recovered it again.

### A free detector already in the journal
A dead pass-through shows up as `Failed to disable mouse on rmi4-00.fn03` at the next suspend entry. Searching every kernel message in the journal (which only goes back to 2026-11-29) finds 2 deaths in 46 resumes. Both times the TrackPoint died within ~45 min of the previous resume:
```
journalctl _TRANSPORT=kernel -o short-iso -g 'Failed to disable mouse on rmi4|PM: suspend (entry|exit)'
dead at suspend 2026-12-01T22:08:28  previous resume 2026-12-01T21:22:44
dead at suspend 2026-12-07T17:38:05  previous resume 2026-12-07T17:06:29
```
This catches deaths that suspend recovered unnoticed, but it only bounds the time of death to the interval between a resume and the next suspend.

## 2026-12-22: pad and TrackPoint both dead, suspend aborts (kernel 7.3.8-1-omarchy, booted 2026-12-19 16:12)
A different failure from the two above: the whole device stopped, not only the pass-through. It is the signature of issue #8 (L15 Gen 2 AMD, E595), seen on gondolin for the first time.
- Modules loaded: the 0.2.4-1 build from v7.2.9 sources. The refreshed 0.2.4-1.1 build (v7.3.10 sources) was installed on 2026-12-21 but never loaded in this boot.
- Last good resume 22:01:33 (after a 63 s s2idle). Andrew noticed the pad and TrackPoint dead at about 22:45, during use.
- Nothing logged at the time of death. Between 22:01:36 and 22:48:33 the kernel log has one unrelated line (`usb 3-3: reset full-speed USB device` at 22:14:16).
- Lid closed 22:48:33. Suspend entry at 22:48:35 logged, in order: `rmi_f03_pt_write: Failed to write to F03 TX register (-6)`, `psmouse serio2: Failed to disable mouse on rmi4-00.fn03/serio0`, `rmi4_f01: Failed to write sleep mode: -6`, `rmi4_smbus 11-002c: PM: failed to suspend async: error -6`, then `rmi_driver_clear_irq_bits: Failed to change enabled interrupts!`.
- Suspend then failed the same way 52 times, about every 30 s, until 23:01:16. Each attempt also logged `rmi_driver_set_irq_bits: Failed to change enabled interrupts!` and `psmouse serio2: probe with driver psmouse failed with error -1`. The machine stayed awake with the lid closed.
- Every transfer returned -6, so unlike the TrackPoint-only deaths, suspend could not recover it. Recovered by reboot at 23:11 (into 7.3.10-5-omarchy with the refreshed modules). No register state was captured.
- Earlier in the same boot, three isolated `rmi4_f12: Failed to read object data. Code: -6` (2026-12-20 23:48:00, 2026-12-21 00:01:08 and 13:48:43) did not stop the pad. A single -6 is not a death signal here.
- Next time: before suspending or rebooting, read the F01 interrupt mask and try an `rmi4_smbus` rebind from a root shell.
