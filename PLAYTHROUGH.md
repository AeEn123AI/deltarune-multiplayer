# Playthrough route bot

A test bot that plays DELTARUNE chapters from start to end in the modded game, alone or in
multiplayer, so the mod can be tested on every story room, cutscene and battle without a human.
It is a **test tool**: it is compiled only into test builds (`DRM_TESTBUILD=1`, which
`tools/build.sh` sets) and only runs with `-mptest "route,..."` / `"follow"`. Release builds
(`install`, `tools/package.sh`) get an empty stub (`scr_mp_route_stub.gml`).

No LLM is involved in a run: the route files are data, the bot is GML inside the game, the runner
and the checks are Python.

## Pieces

| File | What |
|---|---|
| `mod/gml/gml_GlobalScript_scr_mp_route.gml` | the bot (in the game): follows the route, walks (pathfinding on the room's walls), talks, picks dialogue choices, fights, dodges, logs `[ROUTE]` lines |
| `tools/routes/chN.yaml` | route data per chapter (hand-written) |
| `tools/routes/compile.py` | route + room dump -> `mp_route.json` (adds the door graph, checks room names) |
| `tools/routes/rooms.py` | room summaries for writing routes: doors and where they lead, story objects, positions |
| `drm-patcher --dump-rooms <data.win> <out.json>` | room dump (rooms in order, instances, masks, creation code), cached in `work/rooms/chN.json` |
| `tools/playthrough.py` | runs a playthrough (solo, host, host + clients with scenarios), watches it, takes screenshots |
| `tools/playreport.py` | report for a run: `report.md` / `report.json` |
| `tools/playthrough.sh` | the standard runs (solo, follow, chaos scenarios) |

## Running

Wine runs inside the `wine-env` container (`wine-run`); `source work/env.sh` first (Wine prefix
`work/wine`). One game needs ~0.5 GB RAM: run at most a host and 2 clients.

```
tools/playthrough.py 1 --mode solo --inv                 # Chapter 1 alone, invulnerable
tools/playthrough.py 1 --mode follow --clients 1 --inv   # host plays, a client follows
tools/playthrough.py 1 --mode follow --scenario rejoin   # client disconnects and rejoins
tools/playthrough.py 1 --mode both --clients 1           # both play the route themselves
tools/playthrough.py 1 --from kround --fast 60           # start at a leg (its `start`), 2x speed
tools/playthrough.sh 1                                    # the standard set for a chapter
```

Options: `--secs` (time limit), `--inv` (SOUL takes no damage), `--fast FPS` (game speed, for
writing routes; the multiplayer timeouts are in frames, so don't use it for MP runs), `--netem
"delay 250ms loss 5%"` (needs `sudo tc`), `--softlock S` (no progress for S seconds counts as a
softlock; the run stops after 2xS), `--extra` / `--cextra` (more `-mptest` tokens for host /
clients), `--shots N` (overview screenshot every N s), `--disp N` (first X display, default 91;
the port moves along). Don't run other test scripts at the same time: most of them end with
`pkill -x DELTARUNE.exe`, and all games share the Wine prefix (saves, `mp_route.json`).

Client scenarios (`--scenario`): `follow` (walk after the host through the door graph, F8 when
lost), `both` (clients play the route too), `lag` (client starts 90 s late), `idle` (never moves),
`wander`, `idlefor` (idles from 30 s to 5 min), `rejoin` (client killed at 5 min, rejoins 30 s
later; again at 15/16 min).

Output: `work/play/<chapter>_<mode>[_<scenario>]/`: `host.log`, `clientN.log`, `shots/`,
`excerpts/`, `report.md`, `report.json`.

## Report: what counts as an issue

| kind | meaning |
|---|---|
| crash | the mod's crash handler fired (`[MPCRASH]`: exception, room, plot) |
| softlock | no progress (room, story, route leg, battle phase) for the softlock time (a client watching or waiting for the host's scene: only once it has waited that long) |
| battle-twice | a story encounter started more than once in one game (`BATTLE-START`) |
| stuck-battle | a client still in a battle 30 s after the host's battle ended (counted from the later of that and the client's own battle start) |
| battle-alone | a client in a battle the host never joined (host free or stuck in its scene) |
| desync-end | the players' story progress (plot) differs at the end of the run |
| desync | shared state (plot, gold, party, flags, items, HP) differs between players for > 20 s while everyone is free |
| room-apart | (follow) a client in another room than the host for > 120 s while both are free |
| room-loop | going back and forth between two rooms (a door that sends you straight back) |
| plot-back | the story progress went backwards in a game |
| noclip-warp | the bot walked through walls / warped (a route problem, not a mod bug) |
| route-gap | no route leg for the host's room/story point |

Every issue has the time since the start, the player, a log excerpt and (if one was taken near
then) a screenshot.

## Route format

```yaml
chapter: 1
start: "room_krisroom:0:lightsolo"     # room:plot:party[:x:y]  (party: full solo duo kr susie light lightsolo)
doors_extra: {room: [[x0, y0, x1, y1, dest]]}   # doors created at run time
doors_drop: {room: [dest, ...]}                 # doors whose destination depends on the story
ui: {obj_name: {keys: "ZZDZ", delay: 240, gap: 12}}   # key macro while that object exists (custom menus)
battle:
  default: fight                    # fight | act:N | magic:N | spare | defend
  heal: {3: "magic:1"}              # who heals (below 35% HP, enough TP)
  enc: {12: {1: "act:1"}}           # per encounter, per character (1 Kris 2 Susie 3 Ralsei 4 Noelle; "all")
legs:
  - id: kround                      # unique
    room: room_field_checkersboss   # where this leg happens (the bot walks there through doors first)
    plot: [55, 59]                  # story progress range (global.plot)
    if: [[flag, 237, "==", 0]]      # more conditions: flag, var, char, inroom, exists, done, darkzone ([darkzone, 0, "==", 1]: in a Dark World)
    once: room                      # (1 = only once; room = once per visit of the room)
    start: "room_field_checkers7:59:full"   # where --from starts
    choices: [0, 1]                 # answers for the dialogue choices during this leg (default 0)
    hazard: [[obj, var, lo, hi]]    # instances that hurt when var is in [lo, hi]: wait for them
    do:                             # actions, in order
      - [walk, 760, 260]
```

The first leg (in file order) whose plot range and conditions match is played. Legs are mostly
"go to room R while the story is at P": walking through the rooms makes most story scenes start
by themselves.

Actions: `walk x y` (path there), `to x0 y0 x1 y1` (walk into a box, e.g. a trigger),
`door room` (take the door to that room), `use obj [x y [dir]]` (stand next to the instance nearest
x,y, face it, press Z; retries other sides; dir: only from the side facing dir, e.g. to push a block), `pick obj var {value: box}` (walk into the box
chosen by an instance variable, e.g. the forest maze's right exit), `talk x y dir`, `face dir`,
`press key n`, `hold dir frames`, `wait frames`, `waitplot n`, `waitfor obj [frames]` (until an instance exists), `choice [..]`, `log text`.
Shortcuts (logged as such in the report): `flag i v`, `plot v`, `setvar name v`,
`atleast name v`, `pos x y` (teleport in the room), `warp room x y`, `noclip 0|1`.
Keys: 0 down, 1 right, 2 up, 3 left, 4 Z, 5 X, 6 C.

The bot on its own: presses Z through dialogue (and tries arrows if a menu doesn't move for 25 s),
answers choices, runs (holds X) on long walks, replans when blocked and walks through walls
(noclip, logged) when it is stuck for a while. In battle it picks the route's command for the
character whose turn it is, presses Z when an attack bolt is on the line, and dodges bullets in
the SOUL phase (moves away from bullets near the SOUL, drifts back to the middle of the box).
`--inv` tops up your heroes' HP when it drops below half (hits still land: some attacks only end after a hit, so the game's own `chemg_god_mode` would hang them), so that dodging skill never
blocks the story.

## Chapters covered

See the "Playthrough bot" section in TODO.md for the current state per chapter.
