#!/bin/bash
# "A boss fight happens exactly once on every client" (GitHub issues #1, #2).
# The host walks into (or enters) a story battle's scene; the other players are elsewhere and get
# pulled in. Bots play through the scene and the fight; tools/bosscheck.py checks that every
# player fought it exactly once, nobody crashed and everyone ends at the same story point.
# Usage: bossonce.sh [nclients] [scenario...]       (default: all, 1 client)
# Env: NETEM="delay 250ms loss 5%" (bad network on loopback, needs sudo tc), SHOTS="60 120",
#      LATE=<seconds>: the last client joins that late (a player joining during the story/fight),
#      SLOW=<percent>: scale every scenario's time (e.g. 200 when the games run at half speed).
ROOT=$(cd "$(dirname "$0")/.." && pwd)
[ -f "$ROOT/work/env.sh" ] && . "$ROOT/work/env.sh"
NC=${1:-1}; shift
B="mash,bot,botrand,watchplot,log,check"
# name -> chapter | seconds | host tokens | client tokens | story progress at the end (at least)
declare -A S=(
  [c1_castle]="1|430|party,solo,room:room_castle_front,plot:10,$B,weak|party,solo,room:room_castle_front,plot:10,$B,weak|30"
  # Both play the same scene and the client's copy reaches the fight first (the host reads slowly):
  # the host must be pulled into the client's battle (found by the route bot, 2026-12-13).
  [c1_castle_clientfirst]="1|700|party,solo,room:room_castle_front,plot:10,$B,weak,mashevery:20|party,solo,room:room_castle_front,plot:10,$B,weak|30"
  [c1_tutorial]="1|300|party,room:room_castle_tutorial,plot:30,walk:r:100:300,$B,weak|party,room:room_castle_front,plot:30,$B,weak|31"
  [c1_hathy]="1|300|party,room:room_field_maze,plot:35,pos:1250:1000,walk:r:100:40,$B,weak|party,room:room_field1,plot:35,$B,weak|36"
  [c1_lancer]="1|330|party,room:room_field3,plot:44,pos:700:250,$B,weak|party,room:room_field1,plot:44,$B,weak|45"
  [c1_kround]="1|330|party,room:room_field_checkers7,plot:59,pos:560:240,walk:r:100:80,$B,crown:90,botact|party,room:room_field_checkers7,plot:59,$B,crown:90|60"
  [c1_kround_weak]="1|330|party,room:room_field_checkers7,plot:59,pos:560:240,walk:r:100:80,$B,weak|party,room:room_field_checkers6,plot:59,$B,weak|60"
  [c1_susie]="1|360|party,room:room_forest_fightsusie,plot:129,$B,weak|party,room:room_forest_savepoint1,plot:129,$B,weak|130"
  [c1_prison]="1|540|party,susie,room:room_cc_prisonlancer,plot:153,$B|party,susie,room:room_cc_5f,plot:153,$B|154"
  # The client is behind in the story (it watched the leader's prison scenes without the story
  # changes reaching it): pulled into Susie vs Lancer, its battle must still end with the leader's.
  [c1_prison_behind]="1|540|party,susie,room:room_cc_prisonlancer,plot:153,$B|party,susie,room:room_cc_5f,plot:150,$B,staleplot:153:130|154"
  [c1_rouxls]="1|300|party,room:room_cc_6f,plot:174,pos:400:200,walk:r:150:100,$B,weak|party,room:room_cc_6f,plot:174,pos:200:200,$B,weak,wander|175"
  # The client enters the boss room again 3 s after the fight, while the host's story after it still runs.
  [c1_kround_rebuild]="1|330|party,room:room_field_checkers7,plot:59,pos:560:240,walk:r:100:80,$B,crown:90,botact|party,room:room_field_checkers7,plot:59,$B,crown:90,rebuildafter:90|60"
  [c1_rouxls_rebuild]="1|300|party,room:room_cc_6f,plot:174,pos:400:200,walk:r:150:100,$B,weak|party,room:room_cc_6f,plot:174,pos:200:200,$B,weak,rebuildafter:60|175"
  [c1_king]="1|480|party,room:room_cc_kingbattle,plot:239,$B,weak|party,room:room_cc_6f,plot:239,$B,weak|240"
  [c1_king_forceend]="1|600|party,room:room_cc_kingbattle,plot:239,$B,weak|party,room:room_cc_6f,plot:239,$B|240"
  # (c2_berdly: teleporting into the room crashes the game itself on the first frame, route flags not set)
  [c2_berdly]="2|330|party,room:room_dw_city_berdly,plot:78,$B,weak|party,room:room_dw_cyber_intro_1,plot:78,$B,weak|79"
  [c2_spamton]="2|330|party,room:room_dw_city_spamton_alley,plot:84,walk:r:100:60,$B,weak|party,room:room_dw_cyber_intro_1,plot:84,$B,weak|85"
  # (c2_cakes: the room expects the music puzzle first; teleporting there never reaches the fight)
  [c2_cakes]="2|360|party,room:room_dw_cyber_music_final,plot:59,walk:r:100:120,$B,weak|party,room:room_dw_cyber_intro_1,plot:59,$B,weak|60"
  [c2_queen]="2|300|party,room:room_dw_cyber_intro_1,plot:50,$B,weak,away:room_dw_cyber_intro_2:900:560:240|party,room:room_dw_cyber_intro_1,plot:50,$B,weak,away:room_dw_cyber_intro_connector:300|51"
)
LIST=${@:-c1_castle c1_tutorial c1_hathy c1_lancer c1_kround c1_susie c1_prison c1_rouxls c1_king c2_spamton c2_queen}
if [ -n "$NETEM" ]; then
  sudo -n /sbin/tc qdisc add dev lo root netem $NETEM && echo "netem on: $NETEM"
  trap 'sudo -n /sbin/tc qdisc del dev lo root 2>/dev/null; echo "netem off"' EXIT
fi
for n in $LIST; do
  IFS='|' read -r CH SECS HT CT PL <<< "${S[$n]}"
  # SLOW=<percent>: longer runs on a slow machine (two games under Wine here run at ~15 fps)
  [ -n "$CH" ] && SECS=$(( SECS * ${SLOW:-100} / 100 ))
  [ -z "$CH" ] && { echo "unknown scenario $n"; continue; }
  OUT=$ROOT/work/boss/$n${TAG:-}
  [ -f "$ROOT/build/ch$CH.win" ] || "$ROOT/tools/build.sh" $CH
  if [ -n "$LATE" ] && [ "$NC" -gt 1 ]; then
    # The last client joins LATE seconds after the others.
    MPTEST_OUT=$OUT NOBUILD=1 MPCHARS="2 3" SHOTS="${SHOTS:-}" KEEP=1 "$ROOT/tools/mptest.sh" $CH $LATE "$HT" "$CT" $((NC - 1)) >/dev/null 2>&1
    i=$NC; "$ROOT/tools/run_game.sh" $((91+i)) "$ROOT/build/game" "$CH" -mpjoin 127.0.0.1 -mpname P$((i+1)) -mpchar $(echo 2 3 4 | cut -d" " -f$i) -mptest "$CT" > "$OUT/client$i.log" 2>&1 &
    sleep $((SECS - LATE)); pkill -x DELTARUNE.exe; sleep 2
  else
    MPTEST_OUT=$OUT NOBUILD=1 MPCHARS="2 3" SHOTS="${SHOTS:-}" "$ROOT/tools/mptest.sh" $CH $SECS "$HT" "$CT" $NC >/dev/null 2>&1
  fi
  echo "=== $n (chapter $CH, $((NC + 1)) players${NETEM:+, $NETEM}${LATE:+, last joins after ${LATE}s})"
  python3 "$ROOT/tools/bosscheck.py" "$OUT" --plot "$PL" | sed 's/^/  /'
done
pkill -x DELTARUNE.exe
