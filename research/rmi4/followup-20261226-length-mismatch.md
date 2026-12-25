# SMBus length mismatch after a commanded reset (2026-12-26)

Local evidence for the follow-up to PR #10. This is a test-only result; the
production module was restored after the run.

## Hardware

- ThinkPad L15 Gen 2 AMD, `LEN0418`, Synaptics TM3471-040
- Firmware `3972352`
- Fedora/Bluefin kernel `7.3.9-300.fc45.x86_64`
- Production series 0008 to 0010 was replaced temporarily by a module built
  with 0011 and test-only reset/read hooks.

## Procedure

The test wrote F01 command `0x01`, waited 100 ms, and then performed an
independent F01 status read through the normal transport path. The same
read was repeated twice without another reset. The temporary module was
removed and the machine switched through PS/2 before the production module
was restored.

## Result

```text
L15 test: writing F01 reset command
read 0x04 returned 4 bytes, expected 1 (06 00 01 00)
rmi4_physical rmi4-01: Failed to read irqs, code=-5
L15 test: F01 reset complete after 100 ms
read 0x04 returned 4 bytes, expected 1 (06 00 01 00)
L15 test: forced F01 status read ret=-5 status=0x00
read 0x04 returned 4 bytes, expected 1 (06 00 01 00)
L15 test: forced F01 status read ret=-5 status=0x00
```

The four bytes match a mapping-table entry (`0x0006`, read count 1, flags
0), not an F01 status. 0011 rejected the mismatch with `-EIO` before copying
data; it did not interpret `0x06` as a configured status. The test does not
show automatic recovery from a reset. Both input nodes were present again
after the PS/2 round-trip and production-module restore.

## Other validation

- Userspace replay passed all 1,056 request/reply length pairs.
- Replay covered the oversized F01 status case during IRQ handling, two
  later status reads, and the suspend fallback.
- The two rebuilt modules compiled against the running kernel.
- BTF was skipped because the local `vmlinux` and `pahole` are unavailable.
