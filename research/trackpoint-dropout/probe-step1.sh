#!/bin/bash
# Step 0+1: enable logging, then disable/rewrite/enable the TrackPoint only
# (sensitivity write on serio2; serio2 has no serio->parent, so the pad gets nothing).
set -u
D=/home/andrew/Work/tries/2026-08-20-thinkpad-t14-trackpad-piix4-asf-amd-cezanne/research/trackpoint-dropout
OUT=$D/probe-step1-$(date +%Y%m%d-%H%M%S).log
TP=/dev/input/event15; PAD=/dev/input/event14; S2=/sys/bus/serio/devices/serio2
irq7() { awk '/^ *7:/{s=0; for(i=2;i<=17;i++) s+=$i; print s}' /proc/interrupts; }
toast() { sudo -u andrew env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
    /usr/share/omarchy/bin/omarchy-notification-send -u critical -t 9000 "$@" >/dev/null 2>&1; }
count() { timeout "$1" cat "$2" | wc -c; }
DDC=/sys/kernel/debug/dynamic_debug/control

toast "TrackPoint probe" "Hands off both devices until told."
sleep 3
MARK=$(date '+%Y-%m-%d %H:%M:%S')
{
echo "mark=$MARK"
old_flags=$(cat /sys/module/rmi_core/parameters/debug_flags); echo "rmi debug_flags was $old_flags"
# step 0: logging (runtime only)
echo 5 > /sys/module/rmi_core/parameters/debug_flags          # CORE|FN: F03 tx/rx bytes
echo 'module psmouse +p' > $DDC 2>&1 || echo "dyndbg psmouse failed"
echo 'file drivers/input/serio/libps2.c +p' > $DDC 2>&1 || echo "dyndbg libps2 failed"

# step 1: TrackPoint-only deactivate / write / activate
i0=$(irq7)
val=$(cat $S2/sensitivity)
echo "writing sensitivity=$val to serio2"
if echo "$val" > $S2/sensitivity; then echo "write OK"; else echo "write FAILED rc=$?"; fi
sleep 1
i1=$(irq7); echo "irq7 delta during command exchange (hands off): $((i1-i0))"
} 2>&1 | tee "$OUT"

sleep 2
toast "NOW: TRACKPOINT ONLY - push it around" "10 seconds"
echo ">>> TRACKPOINT ONLY: GO 10s"
i0=$(irq7)
count 10 "$TP" > /tmp/.tp.$$ & count 10 "$PAD" > /tmp/.pad.$$ & wait
i1=$(irq7)
echo "after probe, TP push: irq7_delta=$((i1-i0)) trackpoint_events=$(( $(cat /tmp/.tp.$$)/24 )) touchpad_events=$(( $(cat /tmp/.pad.$$)/24 ))" | tee -a "$OUT"
rm -f /tmp/.tp.$$ /tmp/.pad.$$
toast "stop" "hands off - probe done"

# restore logging
echo "$old_flags" > /sys/module/rmi_core/parameters/debug_flags
echo 'module psmouse -p' > $DDC; echo 'file drivers/input/serio/libps2.c -p' > $DDC
{ echo "--- kernel log since mark"; journalctl -k --no-pager -o short-monotonic --since "$MARK" | grep -v 'UFW BLOCK'; } >> "$OUT"
chmod 644 "$OUT"; echo "done -> $OUT"
