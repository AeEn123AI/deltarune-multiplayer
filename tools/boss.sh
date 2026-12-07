#!/bin/bash
# Generic boss repro. Usage: boss.sh <outdir> <secs> <nclients> "<host tokens>" "<client tokens>"
cd "$(dirname "$0")/.."; [ -f work/env.sh ] && . work/env.sh
OUT=$1; SECS=$2; NC=$3
MPTEST_OUT=$OUT NOBUILD=1 MPCHARS="2 3" SHOTS="${SHOTS:-}" tools/mptest.sh 1 $SECS "$4" "$5" $NC > $OUT.out 2>&1
for f in $OUT/host.log $OUT/client*.log; do echo "== $f"; grep -a "BATTLE-\|MPCRASH\|send pull\|got pull\|pull dropped\|room refresh\|rebuilding\|\[watch\]" $f | sed 's/^@[0-9.]* //' | cut -c1-230 | uniq -c -f3 | head -${LINES_MAX:-80}; done
