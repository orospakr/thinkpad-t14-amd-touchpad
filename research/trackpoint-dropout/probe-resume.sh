#!/bin/bash
# Turn on F03/psmouse/libps2 logging, wait for the user to suspend and resume,
# test the TrackPoint, then restore the logging and save the kernel log.
set -u
D=/home/andrew/Work/tries/2026-08-20-thinkpad-t14-trackpad-piix4-asf-amd-cezanne/research/trackpoint-dropout
OUT=$D/probe-resume-$(date +%Y%m%d-%H%M%S).log
TP=/dev/input/event15; PAD=/dev/input/event14
DDC=/sys/kernel/debug/dynamic_debug/control
RMI=/sys/module/rmi_core/parameters/debug_flags
irq7() { awk '/^ *7:/{s=0; for(i=2;i<=17;i++) s+=$i; print s}' /proc/interrupts; }
toast() { sudo -u andrew env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
    /usr/share/omarchy/bin/omarchy-notification-send -u critical -t 9000 "$@" >/dev/null 2>&1; }
count() { timeout "$1" cat "$2" | wc -c; }

old_flags=$(cat $RMI)
restore() {
  echo "$old_flags" > $RMI
  echo 'module psmouse -p' > $DDC; echo 'file drivers/input/serio/libps2.c -p' > $DDC
  echo "logging restored (debug_flags=$(cat $RMI))"
}
trap restore EXIT

MARK=$(date '+%Y-%m-%d %H:%M:%S')
echo "mark=$MARK old_flags=$old_flags" | tee "$OUT"
echo 5 > $RMI
echo 'module psmouse +p' > $DDC
echo 'file drivers/input/serio/libps2.c +p' > $DDC
echo "logging ON. Waiting for suspend + resume..." | tee -a "$OUT"
toast "Logging on" "Suspend the laptop now, wait ~15 s, then wake it."

until journalctl -k --no-pager --since "$MARK" | grep -q 'PM: suspend exit'; do sleep 1; done
echo "resumed at $(date '+%H:%M:%S')" | tee -a "$OUT"
sleep 8   # let resume settle (0002 waits 300 ms, psmouse reconnect follows)

ls -l --time-style=full-iso $TP | tee -a "$OUT"
toast "NOW: TRACKPOINT ONLY - push it around" "10 seconds"
echo ">>> TRACKPOINT ONLY: GO 10s"
i0=$(irq7)
count 10 "$TP" > /tmp/.tp.$$ & count 10 "$PAD" > /tmp/.pad.$$ & wait
i1=$(irq7)
echo "after resume, TP push: irq7_delta=$((i1-i0)) trackpoint_events=$(( $(cat /tmp/.tp.$$)/24 )) touchpad_events=$(( $(cat /tmp/.pad.$$)/24 ))" | tee -a "$OUT"
rm -f /tmp/.tp.$$ /tmp/.pad.$$
toast "stop" "probe done"

restore; trap - EXIT
{ echo "--- kernel log since mark"; journalctl -k --no-pager -o short-monotonic --since "$MARK" | grep -v 'UFW BLOCK'; } >> "$OUT"
chmod 644 "$OUT"; echo "done -> $OUT"
