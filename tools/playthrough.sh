#!/bin/bash
# Standard playthrough runs for a chapter (tools/playthrough.py, see PLAYTHROUGH.md).
# Usage: playthrough.sh <chapter> [set] [extra playthrough.py options...]
#   set  solo    one game, no multiplayer: the route itself (invulnerable, then dodging for real)
#        follow  host plays, 1 client follows; then 2 clients
#        chaos   host plays; client scenarios: both play, lag, idle, idle for a while, rejoin, wander
#        net     host + 1 follower at 250 ms delay / 5% loss (needs sudo tc)
#        all     all of the above (default)
# Each run writes work/play/<chapter>_<mode>_<scenario>/report.md; a summary line per run is
# appended to work/play/summary.txt.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
[ -f "$ROOT/work/env.sh" ] && . "$ROOT/work/env.sh"
CH=${1:?chapter}; SET=${2:-all}; shift 2 2>/dev/null
SECS=${SECS:-5400}
run() { # out-tag, options...
	local tag=$1; shift
	echo "=== chapter $CH: $tag ($*)"
	python3 "$ROOT/tools/playthrough.py" "$CH" --secs "$SECS" --out "$ROOT/work/play/${CH}_$tag" --nobuild "$@" "${EXTRA[@]}" 2>&1 | tail -2
	echo "$(date '+%F %T') ch$CH $tag: $(python3 -c "
import json,sys
r=json.load(open('$ROOT/work/play/${CH}_$tag/report.json'))
from collections import Counter
h=r['players']['host']
print('host %d rooms, plot %s, end %s; issues: %s' % (h['nrooms'], h['final_plot'], h['route_end'], dict(Counter(e['kind'] for e in r['issues']))))" 2>/dev/null)" >> "$ROOT/work/play/summary.txt"
}
EXTRA=("$@")
mkdir -p "$ROOT/work/play"
"$ROOT/tools/build.sh" "$CH" || exit 1
case $SET in
	solo|all)
		run solo_inv --mode solo --inv
		run solo --mode solo ;;&
	follow|all)
		run follow1 --mode follow --clients 1 --inv
		run follow2 --mode follow --clients 2 --inv ;;&
	chaos|all)
		run both --mode both --clients 1 --inv
		run lag --mode follow --scenario lag --inv
		run idle --mode follow --scenario idle --inv
		run idlefor --mode follow --scenario idlefor --inv
		run rejoin --mode follow --scenario rejoin --inv
		run wander --mode follow --scenario wander --inv ;;&
	net|all)
		run net --mode follow --clients 1 --inv --netem "delay 250ms loss 5%" ;;
esac
pkill -x DELTARUNE.exe
tail -20 "$ROOT/work/play/summary.txt"
