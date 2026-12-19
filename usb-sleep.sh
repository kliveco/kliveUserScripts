#!/bin/bash
#description=v1.0, At array start: enables USB autosuspend so the USB drive can sleep
# Let the USB controller and Unraid boot stick sleep when idle (Unraid disables this by default)
DISK=$(basename "$(readlink -f /dev/disk/by-label/UNRAID)" | sed 's/[0-9]*$//')
USBDEV=$(readlink -f /sys/block/$DISK/device | grep -oE '/[0-9]+-[0-9.]+/' | tail -1 | tr -d /)

ok=1
[ -n "$DISK" ] && [ -n "$USBDEV" ] || ok=0
for d in usb1 usb2 "$USBDEV"; do echo 2000 > /sys/bus/usb/devices/$d/power/autosuspend_delay_ms 2>/dev/null || ok=0; done
echo 2000 > /sys/block/$DISK/device/power/autosuspend_delay_ms 2>/dev/null || ok=0
echo 0 > /sys/block/$DISK/events_poll_msecs 2>/dev/null || ok=0

if [ $ok = 1 ]; then msg="USB sleep tweaks applied (boot stick $DISK on $USBDEV)"; else msg="FAILED to apply some USB sleep tweaks"; fi
echo "usb-sleep: $msg"
logger -t usb-sleep "$msg"
