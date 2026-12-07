#!/bin/bash
# K. Round repro: host walks from room_field_checkers7 into room_field_checkersboss (plot 59),
# client(s) stay in checkers7 and are pulled. Usage: kround.sh <outdir> <secs> [nclients] [extra host] [extra client]
cd "$(dirname "$0")/.."; [ -f work/env.sh ] && . work/env.sh
OUT=$1; SECS=${2:-360}; NC=${3:-1}; XH=$4; XC=$5
MPTEST_OUT=$OUT NOBUILD=1 MPCHARS="2 3" SHOTS="${SHOTS:-}" tools/mptest.sh 1 $SECS \
  "party,room:room_field_checkers7,plot:59,pos:560:240,walk:r:100:80,mash,bot,botrand,watchplot,log,check$XH" \
  "party,room:room_field_checkers7,plot:59,mash,bot,botrand,watchplot,log,check$XC" $NC > $OUT.out 2>&1
for f in $OUT/host.log $OUT/client*.log; do echo "== $f"; grep -a "BATTLE-\|MPCRASH\|send pull\|got pull\|room refresh\|rebuilding\|\[watch\]" $f | sed 's/^@[0-9.]* //' | cut -c1-260; done
