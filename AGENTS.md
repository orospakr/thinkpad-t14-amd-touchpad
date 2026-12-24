# AGENTS.md

Working notes for anyone, human or coding agent, changing this repo. The
[README](README.md) is the user-facing truth: hardware reports, known issues
and workarounds, install, and the status of each patch. This file covers how
to work here, and where the stability investigations stand.

## What this is

A DKMS package that rebuilds three in-tree modules (`i2c-piix4`,
`rmi_smbus`, `psmouse`) from pristine kernel sources plus the patches in
`patches/`. `rmi_core` stays the distribution's own. It is a temporary
carry: every patch is meant to go upstream, and none has been posted yet.

| Path | Contents |
|---|---|
| `drivers/`, `KERNEL_SOURCE` | Unmodified files from that stable tag. **Never edit by hand**; only `tools/refresh-sources.sh <tag>` changes them. |
| `patches/` | Our patches, in `git format-patch` style, listed in order in `PATCH[]` in `dkms.conf`. |
| `patches/backports/` | Mainline commits a distribution kernel carries in these files. None at present, so the directory is absent. |
| `tools/` | `try-patches.sh` (apply and build), `refresh-sources.sh`, `check` (installed as `thinkpad-t14-amd-touchpad-check`), `ci/`. |
| `research/` | Captures, harnesses and dated notes. Evidence, not part of the package. |
| `docs/` | Plan and upstreaming research from September 2026. Good for maintainers and list history; patch counts, paths and versions in there are out of date. |

## Changing something

```sh
tools/try-patches.sh build                  # apply and compile for the running kernel
KDIR=/usr/lib/modules/<version>/build tools/try-patches.sh build
tools/ci/check-kernel.sh arch|omarchy       # what CI runs for a packaged kernel
```

These need no root and install nothing.

- **A new patch** takes the next free number (0008 to 0010 are in use by
  [#10](https://github.com/orospakr/thinkpad-t14-amd-touchpad/pull/10)), goes
  into `PATCH[]`, and gets a row in the README's Carried patches table. It
  needs a `Signed-off-by` from its author and test results in the commit
  message. 0001 and 0004 to 0006 still lack a sign-off, which they need
  before they are posted.
- **An allowlist entry** (`smbus_pnp_ids[]`) needs a report from that machine.
  The PnP ID belongs to the laptop, not to the pad.
- **A source refresh** is its own commit. Afterwards, check that the patches
  apply without fuzz, and whether any backport can be dropped.
- **Building is not testing.** A patch that changes behaviour needs a run on
  a real pad: `thinkpad-t14-amd-touchpad-check`, both pointer devices, and a
  suspend and resume. Say which of these were done, and on what.
- **CI has blind spots.** In `tools/ci/check-kernel.sh`, a failed source
  fetch is hidden by `|| true`, and `refresh-sources.sh` replaces files one
  at a time, so an interrupted refresh leaves a mixed tree. Read the log, not
  just the green mark.

The maintainer's own work goes straight to master; everyone else sends a PR.
These are the maintainer's decision, so ask first: merging PRs, changing
driver code, tags, releases and version bumps, installing anything on a
machine, and anything sent to a kernel mailing list.

## Experimenting on a pad

These have made pads stop responding here:

- Never write `auto` to `/sys/bus/serio/devices/serio1/protocol`.
- Never `drvctl reconnect` serio1. It re-initialises the TrackPoint through
  the pad.
- Never send the pad the PS/2 enable command (F4) while it is on SMBus.
- Never send an F01 device reset without re-initialising the transport
  afterwards: the driver's register mappings are stale from that moment.
- Unloading and reloading `rmi_smbus` alone leaves the TrackPoint dead until
  psmouse is reloaded too.

Before testing a death, have a way to use the machine without the pad. Do
not trace the shared serio/i8042 byte path, which would record keystrokes,
and check captures for personal data before committing them.

## Stability investigations

State on 2026-12-24. Symptoms, affected machines and workarounds are in the
README's [Known issues](README.md#known-issues); this is what an
investigator needs on top. Update both when something changes.

**Working picture (inference, not proven).** The driver configures the pad
once and assumes that it stuck. If the pad resets itself, or takes the
configuration badly, nothing notices: over SMBus the pad's only signal is
Host Notify, and silence looks like an idle pad. The four problems may be one
weakness seen from different sides, or unrelated firmware faults.

| Problem | What is established | Still open | Next step |
|---|---|---|---|
| TrackPoint stops alone | The F03 pass-through is dead in both directions; the pad raises no attention for it; a pad-level resume revives it. Not a lost enable command, and not caused by `-6` errors. | The trigger. | At the next death, before suspending, read the F01 interrupt mask and try an `rmi4_smbus` rebind. A [flight recorder](research/trackpoint-dropout/TRACKPOINT-DROP-FLIGHT-RECORDER-PLAN.md) is planned, not built. |
| Pad and TrackPoint stop, suspend aborts ([#8](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8)) | On the L15 the pad had reset itself (F01 status `0x81`, interrupt mask zero) and the driver's cached mappings were stale. Same log signature on the E595 and once on our T14 Gen 2a. | Why the pad resets. Whether the other two machines are the same failure. | [#10](https://github.com/orospakr/thinkpad-t14-amd-touchpad/pull/10) was revised and rebased on 2026-12-24. On the L15 it recovers from an injected read failure, and suspends when recovery fails. Recovery from a real reset (`0x81`) is still untested; a provoked F01 reset was suggested. Not loaded on our T14 yet. |
| Swipe burst, T14 Gen 1 ([#8](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/8)) | Reproducible on demand there. One read after a Host Notify fails and no notify follows; plain SMBus reads still work. | Whether the unacknowledged interrupt is what stops the notifies. | The reporter was asked to try a short retry in `smb_block_read()`. |
| Delay after boot ([#3](https://github.com/orospakr/thinkpad-t14-amd-touchpad/issues/3)) | The report stream is healthy (15 ms), but the second frame of a touch has already jumped. Good and bad boots have the same log and timing. The resume path, with 0002's settle, clears it. | How often it happens. Whether settling at probe prevents it. | Count bad loads with and without `msleep(RMI_SMB_RESUME_SETTLE_MS)` in `rmi_smb_probe()`, before `rmi_register_transport_device()`. On our machine, capture after the next boot, before any suspend. |

Things worth knowing before starting:

- **A single `-6` (`-ENXIO`) is not a death.** Healthy pads return one
  occasionally. A recovery must check the pad's state before reconfiguring.
- **A failed suspend does damage of its own.** `rmi_driver_suspend()` disables
  the interrupt even when it returns an error, and the PM core then skips
  resume. Register state read after an aborted suspend describes the abort.
- **A recovery is not proven by F01 status alone.** Some config errors are
  ignored on the way, so read the interrupt mask back as well.
- **Silent deaths log nothing.** Retrying failed reads cannot catch them. The
  first sign is usually the failed write at the next suspend.
- **Measure the delay** with `research/doze/firstdelta.py`; the README has the
  recipe.
- **Normal figures** on the T14 Gen 2a: one report every 15 ms, and about
  five `piix4-asf` interrupts per report.

Evidence: [research/trackpoint-dropout/NOTES.md](research/trackpoint-dropout/NOTES.md)
(TrackPoint and whole-pad deaths), [research/doze/WAKE-JUMP.md](research/doze/WAKE-JUMP.md)
(the delay). Add to them with dates, kernel and module versions, what was
measured, and what was only guessed.

## Issues and reports

- Assume reporters work with full AI agents. They have the hardware that
  shows the problem, so give them what is known (code location, hypothesis,
  how to tell the outcomes apart) and invite a PR with measurements, rather
  than promising to write a test patch.
- Keep "tested", "read from the code" and "guessed" apart, and correct
  earlier mistakes openly.
- Comments an agent writes for the maintainer start with
  "(written by Claude on behalf of @orospakr)".
- A new working machine goes in the README's hardware tables, with a link to
  the report. Put "not reported" where the reporter did not say.
