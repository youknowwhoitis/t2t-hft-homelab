#!/usr/bin/env bash
# make-lab-entry.sh: add a "Debian lab" entry to the GRUB menu that boots with
# cores 2 and 3 isolated for benchmarks. The normal entry stays the default.
#
# It copies the first (default) entry from /boot/grub/grub.cfg into
# /etc/grub.d/41_lab, adds the tuning options to its kernel line and runs
# update-grub. Rerun it after a kernel update so the entry follows the new kernel.
#
# Boot the lab entry once:  grub-reboot 'Debian lab (cores 2-3 isolated)' && reboot
# The reboot after that goes back to the normal entry by itself.
#
# What the options do:
#   isolcpus=2-3        the scheduler puts nothing on cores 2 and 3 unless a program is pinned there
#   nohz_full=2-3       no timer tick on those cores while one program runs
#   rcu_nocbs=2-3       kernel RCU callbacks run elsewhere
#   irqaffinity=0-1     every interrupt starts out on cores 0 and 1
#   nosmt               HyperThreading off, so nothing shares a core with the benchmark
#   intel_idle.max_cstate=1 processor.max_cstate=1   no deep sleep states (slow to wake from)
#   nowatchdog          no periodic lockup checks
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run as root." >&2; exit 1; }

TITLE=${TITLE:-Debian lab (cores 2-3 isolated)}
LABARGS=${LABARGS:-isolcpus=2-3 nohz_full=2-3 rcu_nocbs=2-3 irqaffinity=0-1 nosmt intel_idle.max_cstate=1 processor.max_cstate=1 nowatchdog}

{
  printf '#!/bin/sh\nexec tail -n +3 $0\n'
  awk '/^menuentry /{f=1} f{print} f && /^}/{exit}' /boot/grub/grub.cfg |
    sed -e "1s/.*/menuentry '$TITLE' --class debian {/" \
        -e "/^[[:space:]]*linux[[:space:]]/s/\$/ $LABARGS/"
} >/etc/grub.d/41_lab
chmod +x /etc/grub.d/41_lab

echo "== /etc/grub.d/41_lab"
cat /etc/grub.d/41_lab
update-grub
echo
echo "Boot it once with: grub-reboot '$TITLE' && reboot"
