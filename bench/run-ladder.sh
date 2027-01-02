#!/usr/bin/env bash
# run-ladder.sh: run the latency ladder from Part 1 and keep everything needed to check it.
#
# Usage: sudo bench/run-ladder.sh [-r RUNS] [-n ITERATIONS] [-l LABEL] [-s RUNGS]
#   -r  runs per rung (default 3); runs are interleaved, so drift hits every rung alike
#   -n  round trips per eflatency run, and the target for sfnt-pingpong (default 1000000)
#   -l  label added to the results folder name, e.g. "tuned" or "turbo-on"
#   -s  comma list of rungs (default: all of them)
#       kernel-sleep, kernel-spin, onload, efvi-alt, efvi-pio, efvi-dma, noise
#
# Before running: boot the lab entry and run setup/lab-up.sh, with the cable from port 0 to port 1.
# Every server is one-shot. It is started for one run, exits by itself when its client finishes,
# and is stopped by its PID if it hasn't. Nothing is left running when the script ends.
set -uo pipefail

RUNS=3 ITER=1000000 LABEL="" RUNGS="kernel-sleep,kernel-spin,onload,efvi-alt,efvi-pio,efvi-dma,noise"
usage() { sed -n '2,14p' "$0"; exit 1; }
while getopts "r:n:l:s:h" o; do
  case $o in
    r) RUNS=$OPTARG ;; n) ITER=$OPTARG ;; l) LABEL=$OPTARG ;; s) RUNGS=$OPTARG ;; *) usage ;;
  esac
done
die() { echo "run-ladder: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root"

REPO=$(cd "$(dirname "$0")/.." && pwd)
SFNT=${SFNT:-$(command -v sfnt-pingpong || ls "$HOME"/cns-sfnettest/src/sfnt-pingpong 2>/dev/null)}
EFL=${EFL:-$(command -v eflatency || ls /home/*/Downloads/onload-*/build/gnu_x86_64/tests/ef_vi/eflatency 2>/dev/null | head -n1)}
JITTER=${JITTER:-$REPO/bench/jitter}
NS=${NS:-sf2} PEER=${PEER:-10.10.20.2}
IF_CLIENT=${IF_CLIENT:-ens1f0} IF_SERVER=${IF_SERVER:-ens1f1}
CPU_CLIENT=${CPU_CLIENT:-3} CPU_SERVER=${CPU_SERVER:-2} SIZE=${SIZE:-32}
CLIENT_TIMEOUT=${CLIENT_TIMEOUT:-180}

# ---- checks before anything runs
[[ -n $SFNT && -x $SFNT ]] || die "sfnt-pingpong not found: set SFNT=/path/to/sfnt-pingpong"
[[ -n $EFL && -x $EFL ]] || die "eflatency not found: set EFL=/path/to/eflatency"
command -v onload >/dev/null || die "onload not installed"
ip link show "$IF_CLIENT" &>/dev/null || die "$IF_CLIENT missing: run setup/lab-up.sh first"
ip netns exec "$NS" ip link show "$IF_SERVER" &>/dev/null || die "$IF_SERVER is not in netns $NS: run setup/lab-up.sh first"
ping -c1 -W1 "$PEER" &>/dev/null || die "$PEER does not answer: is the cable from port 0 to port 1?"
ISOLATED=$(cat /sys/devices/system/cpu/isolated)
[[ -n $ISOLATED ]] || echo "warning: no isolated CPUs, so this is not the lab boot entry" >&2

# Ask sfnt-pingpong for about ITER round trips, using whichever of these options this build has.
SFNT_HELP=$("$SFNT" --help 2>&1)
SFNT_EXTRA=()
grep -q -- '--maxms' <<<"$SFNT_HELP" && SFNT_EXTRA+=("--maxms=60000")
grep -q -- '--miniter' <<<"$SFNT_HELP" && SFNT_EXTRA+=("--miniter=$ITER")
grep -q -- '--maxiter' <<<"$SFNT_HELP" && SFNT_EXTRA+=("--maxiter=$ITER")

OUT=$REPO/results/$(date +%Y-%m-%d_%H%M)${LABEL:+-$LABEL}
mkdir -p "$OUT" || die "cannot create $OUT"

# ---- the system state each result ran under (no MAC addresses, serials or disk ids)
state() {
  echo "date:          $(date -Is)"
  echo "repo commit:   $(git -c safe.directory="$REPO" -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "system:        $(dmidecode -s system-version 2>/dev/null) ($(dmidecode -s system-product-name 2>/dev/null))"
  echo "bios:          $(dmidecode -s bios-version 2>/dev/null), $(dmidecode -s bios-release-date 2>/dev/null)"
  echo "cpu:           $(awk -F': ' '/model name/ {print $2; exit}' /proc/cpuinfo)"
  echo "kernel:        $(uname -r)"
  echo "cmdline:       $(sed -E 's/root=UUID=[^ ]+/root=UUID=<removed>/' /proc/cmdline)"
  echo "online cpus:   $(cat /sys/devices/system/cpu/online)"
  echo "isolated:      $ISOLATED"
  echo "nohz_full:     $(cat /sys/devices/system/cpu/nohz_full 2>/dev/null)"
  echo "governor:      $(cat /sys/devices/system/cpu/cpu"$CPU_CLIENT"/cpufreq/scaling_governor 2>/dev/null)"
  echo "no_turbo:      $(cat /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null)"
  echo "huge pages:    $(cat /proc/sys/vm/nr_hugepages)"
  echo "irqbalance:    $(systemctl is-active irqbalance 2>/dev/null)"
  echo "onload:        $(onload --version 2>/dev/null | head -n1)"
  echo "sfnt-pingpong: $SFNT ${SFNT_EXTRA[*]:-(default run length)}"
  echo "eflatency:     $EFL"
  echo "layout:        client $IF_CLIENT on CPU $CPU_CLIENT, server $IF_SERVER in netns $NS on CPU $CPU_SERVER"
  echo "message:       $SIZE-byte UDP payload, $ITER round trips per eflatency run, $RUNS runs per rung"
  echo
  echo "== NICs"
  ethtool -i "$IF_CLIENT" 2>/dev/null | grep -E '^(driver|version|firmware-version|bus-info):'
  ip netns exec "$NS" ethtool -i "$IF_SERVER" 2>/dev/null | grep -E '^(driver|version|firmware-version|bus-info):'
  echo
  echo "== PCIe links"
  local d
  for d in $(lspci -D -d 1924: | cut -d' ' -f1) $(lspci -D -d 15b3: | cut -d' ' -f1); do
    lspci -s "$d"
    lspci -vvs "$d" | grep -E 'LnkSta:|LnkCtl:'
  done
}
state >"$OUT/system.txt"

# ---- one-shot server + client
SERVER_PID="" BG_PID="" CLIENT_PID=""
stop_server() {
  [[ -n $SERVER_PID ]] || return 0
  kill -0 "$SERVER_PID" 2>/dev/null && kill "$SERVER_PID" 2>/dev/null
  wait "$SERVER_PID" 2>/dev/null
  SERVER_PID=""
}
cleanup() {
  if [[ -n $CLIENT_PID ]]; then kill "$CLIENT_PID" 2>/dev/null; wait "$CLIENT_PID" 2>/dev/null; fi
  stop_server
  if [[ -n $BG_PID ]]; then kill "$BG_PID" 2>/dev/null; wait "$BG_PID" 2>/dev/null; fi
}
trap cleanup EXIT
trap 'echo "interrupted, stopping"; exit 130' INT TERM

# run_pair NAME SERVER-COMMAND... -- CLIENT-COMMAND...
run_pair() {
  local name=$1 srv=() rc i
  shift
  while [[ $# -gt 0 && $1 != -- ]]; do srv+=("$1"); shift; done
  shift
  printf '  %-18s' "$name"
  "${srv[@]}" >"$OUT/$name.server.txt" 2>&1 &
  SERVER_PID=$!
  sleep 1
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "server exited early, see $name.server.txt"
    SERVER_PID=""
    return 1
  fi
  # run in the background and wait for it, so Ctrl-C stops the run at once
  timeout "$CLIENT_TIMEOUT" "$@" >"$OUT/$name.txt" 2>&1 &
  CLIENT_PID=$!
  wait "$CLIENT_PID"
  rc=$?
  CLIENT_PID=""
  for i in 1 2 3 4 5; do kill -0 "$SERVER_PID" 2>/dev/null || break; sleep 1; done
  stop_server
  if [[ $rc -eq 0 ]]; then echo "done"; else echo "failed ($rc), see $name.txt"; fi
  sleep 1
  return $rc
}

sfnt_pair() { # name, "" or "onload", client flags...
  local name=$1 wrap=$2
  shift 2
  local pre=()
  [[ -n $wrap ]] && pre=(onload -p latency)
  run_pair "$name" ip netns exec "$NS" "${pre[@]}" "$SFNT" -- \
    "${pre[@]}" "$SFNT" --affinity "$CPU_CLIENT;$CPU_SERVER" --sizes="$SIZE" "${SFNT_EXTRA[@]}" "$@" udp "$PEER"
}

efvi_pair() { # name, send mode (a, p or d)
  local name=$1 m=$2
  run_pair "$name" ip netns exec "$NS" taskset -c "$CPU_SERVER" "$EFL" -n "$ITER" -s "$SIZE" -m "$m" pong "$IF_SERVER" -- \
    taskset -c "$CPU_CLIENT" "$EFL" -n "$ITER" -s "$SIZE" -m "$m" \
    -o "$OUT/$name.raw.txt" -y "$OUT/$name.yaml" ping "$IF_CLIENT"
}

noise() {
  echo "  noise: interrupts per second during a long ef_vi run, then stalls on CPU $CPU_CLIENT"
  ip netns exec "$NS" taskset -c "$CPU_SERVER" "$EFL" -n 10000000 -s "$SIZE" pong "$IF_SERVER" >"$OUT/noise-efvi.server.txt" 2>&1 &
  SERVER_PID=$!
  sleep 1
  taskset -c "$CPU_CLIENT" "$EFL" -n 10000000 -s "$SIZE" ping "$IF_CLIENT" >"$OUT/noise-efvi.txt" 2>&1 &
  BG_PID=$!
  sleep 3
  taskset -c 0 python3 "$REPO/bench/irq_rates.py" --seconds 10 >"$OUT/irq_rates.txt" 2>&1
  wait "$BG_PID" 2>/dev/null
  BG_PID=""
  stop_server
  if [[ -x $JITTER ]]; then
    local s0="" s1=""
    if command -v rdmsr >/dev/null && modprobe msr 2>/dev/null; then s0=$(rdmsr -d -p "$CPU_CLIENT" 0x34 2>/dev/null); fi
    taskset -c "$CPU_CLIENT" "$JITTER" 10 >"$OUT/jitter.txt" 2>&1
    [[ -n $s0 ]] && s1=$(rdmsr -d -p "$CPU_CLIENT" 0x34 2>/dev/null)
    if [[ -n $s0 && -n $s1 ]]; then echo "SMIs during the run: $((s1 - s0))" >>"$OUT/jitter.txt"; fi
  else
    echo "  (bench/jitter not built: run make -C bench to include the stall test)"
  fi
}

echo "results: $OUT"
for run in $(seq 1 "$RUNS"); do
  echo "run $run of $RUNS"
  for rung in ${RUNGS//,/ }; do
    case $rung in
      kernel-sleep) sfnt_pair "kernel-sleep.$run" "" ;;
      kernel-spin) sfnt_pair "kernel-spin.$run" "" --spin ;;
      onload) sfnt_pair "onload.$run" onload ;;
      efvi-alt) efvi_pair "efvi-alt.$run" a ;;
      efvi-pio) efvi_pair "efvi-pio.$run" p ;;
      efvi-dma) efvi_pair "efvi-dma.$run" d ;;
      noise) ;; # once, after the runs
      *) echo "  unknown rung: $rung" ;;
    esac
  done
done
[[ ",$RUNGS," == *,noise,* ]] && noise

gzip -9 -f "$OUT"/*.raw.txt 2>/dev/null
# sfnt-pingpong prints the host name and every interface on the machine. USB network
# adapters are named after their MAC address (wlx..., enx...), so scrub those before publishing.
sed -i -E -e "s/$(hostname)/<host>/g" -e 's/(wlx|enx)[0-9a-f]{12}/\1<removed>/g' \
  -e 's/([0-9a-f]{2}:){5}[0-9a-f]{2}/<mac>/g' "$OUT"/*.txt
python3 "$REPO/bench/summarise.py" "$OUT" >"$OUT/summary.md"
[[ -n ${SUDO_USER:-} ]] && chown -R "$SUDO_USER": "$OUT"
echo
cat "$OUT/summary.md"
