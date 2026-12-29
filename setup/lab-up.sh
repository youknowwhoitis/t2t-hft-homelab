#!/usr/bin/env bash
# lab-up.sh: rebuild the latency lab after a reboot. Safe to run repeatedly.
# Part of t2t-hft-homelab; see setup/README.md.
#   default ns : Solarflare port 0  10.10.20.1 + 10.10.10.1  (trader)
#   ns sf2     : Solarflare port 1  10.10.20.2               (loop partner)
#   ns exch    : Mellanox port 0    10.10.10.2               (exchange)
set -uo pipefail
[[ $EUID -eq 0 ]] || { echo "Run as root." >&2; exit 1; }
HK=${HK:-0}   # housekeeping CPU(s) that take the lab cards' interrupts

modprobe onload 2>/dev/null
systemctl stop irqbalance 2>/dev/null

# run a command in netns $1 ("" = default namespace)
nsx() { local ns=$1; shift; if [[ -n $ns ]]; then ip netns exec "$ns" "$@"; else "$@"; fi; }
# print the first of the given interface names that exists in netns $1
pick() { local ns=$1 n; shift
  for n in "$@"; do nsx "$ns" ip link show "$n" &>/dev/null && { echo "$n"; return 0; }; done
  return 1; }
# move an interface (any of the given names) into netns $1, print its name
place() { local ns=$1 n; shift
  ip netns list | awk '{print $1}' | grep -qx "$ns" || ip netns add "$ns"
  n=$(pick "$ns" "$@") && { echo "$n"; return 0; }
  n=$(pick "" "$@") || return 1
  ip link set "$n" netns "$ns" && echo "$n"; }
# give an interface its addresses and bring it up
addr() { local ns=$1 dev=$2 a; shift 2
  [[ -n $dev ]] || return 0
  nsx "$ns" ip link set lo up
  for a in "$@"; do nsx "$ns" ip addr replace "$a" dev "$dev"; done
  nsx "$ns" ip link set "$dev" up; }

# Onload's sfc driver names the ports ens1f0/ens1f1, Debian's own driver ens1f0np0/ens1f1np1
SF0=$(pick "" ens1f0 ens1f0np0) || { echo "Solarflare port 0 missing. Is sfc loaded?" >&2; exit 1; }
SF1=$(place sf2 ens1f1 ens1f1np1) || echo "Warning: Solarflare port 1 not found" >&2
MLX=$(place exch ens3f0np0 ens3f0) || echo "Warning: Mellanox port 0 not found" >&2

addr ""   "$SF0" 10.10.20.1/24 10.10.10.1/24
addr sf2  "$SF1" 10.10.20.2/24
addr exch "$MLX" 10.10.10.2/24

# lab cards' interrupts onto the housekeeping CPU(s)
n=0
for irq in $(awk -F: '/0000:0[12]:00\.|ens1f|ens3f/ {gsub(/ /, "", $1); print $1}' /proc/interrupts); do
  echo "$HK" > "/proc/irq/$irq/smp_affinity_list" 2>/dev/null && n=$((n + 1))
done

# full clock speed, no ramping up from idle
for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do echo performance > "$g" 2>/dev/null; done

sysctl -qw vm.nr_hugepages=256
echo 1 > /sys/devices/system/cpu/intel_pstate/no_turbo
sleep 2
echo "== Ports"
echo "  default  $(ip -br addr show "$SF0")"
[[ -n $SF1 ]] && echo "  sf2      $(nsx sf2 ip -br addr show "$SF1")"
[[ -n $MLX ]] && echo "  exch     $(nsx exch ip -br addr show "$MLX")"
echo "== Cable"
for t in 10.10.20.2 10.10.10.2; do
  if ping -c1 -W1 "$t" &>/dev/null; then echo "  $t reachable"; else echo "  $t no reply"; fi
done
echo "== CPU"
echo "  lab IRQs on CPU $HK: $n"
echo "  online: $(cat /sys/devices/system/cpu/online)   isolated: $(cat /sys/devices/system/cpu/isolated)"
echo "  governor: $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null)   turbo off: $(cat /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null)   huge pages: $(cat /proc/sys/vm/nr_hugepages)"
