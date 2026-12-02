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
