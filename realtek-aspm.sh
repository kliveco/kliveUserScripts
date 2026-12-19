#!/bin/bash
#description=v1.0, At array start: enables ASPM L1 on the Realtek NIC, saves ~3 W
# Realtek RTL8111H: enable ASPM L1 (r8169 leaves it off), saves ~3 W
# Change the PCI address to your NIC's (lspci | grep -i realtek).
DEV=/sys/bus/pci/devices/0000:03:00.0/link/l1_aspm

if echo 1 > "$DEV" 2>/dev/null && [ "$(cat "$DEV")" = "1" ]; then
  echo "Realtek-ASPM: L1 tweak applied"
  logger -t realtek-aspm "L1 tweak applied"
else
  echo "Realtek-ASPM: FAILED to apply L1 tweak"
  logger -t realtek-aspm "FAILED to apply L1 tweak"
fi
