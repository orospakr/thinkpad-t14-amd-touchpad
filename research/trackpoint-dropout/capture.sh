#!/bin/bash
# Read-only capture for the silent TrackPoint dropout. Run as root.
# Does not touch the bus, serio, or psmouse state.
set -u
OUT=${OUT:-/home/andrew/Work/tries/2026-08-20-thinkpad-t14-trackpad-piix4-asf-amd-cezanne/research/trackpoint-dropout/capture-$(date +%Y%m%d-%H%M%S).log}
TP=/dev/input/event15
PAD=/dev/input/event14
irq7() { awk '/^ *7:/{s=0; for(i=2;i<=17;i++) s+=$i; print s}' /proc/interrupts; }

toast() { sudo -u andrew env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
    /usr/share/omarchy/bin/omarchy-notification-send -u critical -t 9000 "$@" >/dev/null 2>&1; }

count() { timeout "$1" cat "$2" | wc -c; }

phase() { # name seconds  -- counts BOTH devices so stray input is visible
  local name=$1 secs=$2
  toast "NOW: $name" "${secs} seconds"
  printf '\a'; echo ">>> $name: GO for ${secs}s"
  local i0=$(irq7)
  count "$secs" "$TP" > /tmp/.tp.$$ & count "$secs" "$PAD" > /tmp/.pad.$$ & wait
  local i1=$(irq7)
  echo "$name: irq7_delta=$((i1-i0)) trackpoint_events=$(( $(cat /tmp/.tp.$$)/24 )) touchpad_events=$(( $(cat /tmp/.pad.$$)/24 ))" | tee -a "$OUT"
  rm -f /tmp/.tp.$$ /tmp/.pad.$$
  toast "stop" "hands off"
}

{
  date; uname -r; uptime
  echo "--- serio"; for s in /sys/bus/serio/devices/serio*; do
    echo "$s: $(cat $s/description) proto=$(cat $s/protocol) drv=$(basename "$(readlink $s/driver)")"; done
  echo "--- serio2 attrs"; for a in rate resolution resetafter resync_time sensitivity press_to_select; do
    echo "$a=$(cat /sys/bus/serio/devices/serio2/$a 2>&1)"; done
  echo "--- power"; for d in /sys/bus/serio/devices/serio2 /sys/bus/rmi4/devices/rmi4-00 /sys/bus/i2c/devices/11-002c; do
    echo "$d: $(cat $d/power/runtime_status 2>&1) wakeup=$(cat $d/power/wakeup 2>&1)"; done
  echo "--- input devices"; grep -A8 -E 'TrackPoint|TM3471' /proc/bus/input/devices
  echo "--- kernel log (input-related, this boot)"
  journalctl -k -b --no-pager -o short-iso | grep -iE 'rmi4|psmouse|serio|piix4|trackpoint|TM3471' | tail -40
} | tee "$OUT"

echo
echo "Hands off both devices. 3 phases follow, each announced by a toast."
toast "TrackPoint capture starting" "Hands off both devices. Follow the toasts."
sleep 6
phase "IDLE - touch nothing"                   6
sleep 4
phase "TRACKPOINT ONLY - push it around"      10
sleep 4
phase "TOUCHPAD ONLY - move a finger"          6
echo "done -> $OUT"
