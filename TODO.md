# DELTARUNE Multiplayer — known issues and planned fixes

Sorted by priority. Effort: S = small, M = medium, L = large.
Port forwarding (UDP 26510) stays the way to play online; no relay server.

* F7 / "Stop all music and sounds" (F9 menu): `audio_stop_all()`, for when the music desyncs; rooms start their song again on the next room entry (2026-10-11).

## Playthrough bot (route bot), 2026-12-13

A test bot that plays the chapters by itself in the modded game (`scr_mp_route`, test builds only), alone
or in multiplayer, with route files per chapter (`tools/routes/chN.yaml`), a runner and a report
(`tools/playthrough.py`, `tools/playreport.py`, `tools/playthrough.sh`). How it works and how to run it:
PLAYTHROUGH.md.

### How far the bot gets

| Chapter | Solo | Multiplayer (host + followers) |
|---|---|---|
| 1 | Whole chapter, in segments (`--from <leg>`): bedroom (test start) to the chapter end (`room_myroom_dark`, credits). All story battles; K. Round won with ACT; the castle's block puzzles, the suits puzzle, the forest maze and the Thrash Machine done properly. Shortcuts: the glow-tile puzzle, the box puzzle, the checkerboard rooms and the area-5 bake-sale gate (flag / teleport, logged as such). The new-game intro (name entry) isn't played: runs start with `-mptest` in Kris's room. Most battles with `--inv` (HP top-up); K. Round rematch won without it, K. Round 1 and King lost without it (dodging is basic). | Whole chapter, in 6 runs (host + 1 follower, `--inv`): start to the castle front (bug #1, fixed), castle front to the shop, the shop to the forest maze (bug #2, fixed), the forest to the prison (bug #3, fixed), castle 2F to after King (kills branch), King to the chapter end (no-kills branch: talks, fountain, Light World, `room_myroom_dark`). Both players end in the same room at the same plot in every run since the fixes. See "MP runs". |
| 2 | Light World morning to the closet (plot 0-7, earlier runs), then the castle town arrival to the Cyber Field entrance (plot 7-50: the classroom trip back to the Light World, the transformation, Ralsei's castle, Susie's room, the town scene, the school project, the library, into `room_dw_cyber_intro_1`), no issues. The Cyber Field and everything after it: not routed. | Host + 1 follower, arrival to the Cyber Field: OK, both at plot 50, no issues (`2_follow1`). Other scenarios: see "MP runs". |
| 3-5 | not started (room dumps and door graphs exist) | not yet |

### Bugs found

| # | Bug | Status |
|---|---|---|
| 1 | **Chapter 1 castle front (Lancer, enc 2): the cutscene leader is left in its scene for good, story desynced.** Both players run the same cutscene (the leader in state 1, the other "following" in state 2, playing its own copy). If the follower's copy reaches the fight first, it starts the battle, the story-battle record (GitHub #1/#2 guard) makes the leader's game remove its own copy of the scene as a repeat, but battle pulls were only sent from states 0 and 1, so the leader was never pulled in: the follower fought alone ("host left the battle; continuing alone"), the leader stood in the removed scene (interact 1, state 1) forever, plot 21 vs 30. Same family as user report 4 #1/#5 (one player's battle starts, the other softlocks). Found by the route bot in the first MP run (host + 1 follower, `work/play/1_follow1`). | **Fixed** (`mp_sync_tick`: a battle started in my game also pulls the others when I'm following a cutscene). Repro `tools/bossonce.sh 1 c1_castle_clientfirst` (both play the scene, the host reads slowly with `mashevery:20`): before FAIL (host never fought, host plot 21 / client 30), after PASS (client sends the pull from state 2, host joins, both fight once, the host watches the rest of the client's scene, both plot 30). Regression: `SLOW=200 tools/bossonce.sh 1 c1_castle c1_kround c1_susie c2_queen` all PASS (`SLOW`: two games run at ~15 fps on this VM, the old time limits were too short). |
| 2 | **Chapter 1 forest maze: crash after a pulled battle when a scissor dancer's bullet hits** (`MPCRASH ... obj_overworldbulletparent User Defined 5 ... Unable to find instance ... scr_damage_all_overworld`, host, `room_forest_maze2`, plot 100). Overworld bullets that hit the whole party draw each hero's damage at `global.charinstance[i]`; the room's bullet makers set those to the overworld party when created, a battle replaces them with its hero instances and never puts them back, and followers can be rebuilt by the mod's pulls/rebuilds. The client touched a chase enemy, the host was pulled into the battle, and the next scissor hit after it crashed the host. Found by the route bot (`work/play/1_follow1c`, host + 1 follower). | **Fixed** (`mp_owdamage_fix`, prepended to `scr_damage_all_overworld` in every chapter, multiplayer only: a slot whose instance is gone is drawn at the player; the HP damage is unchanged). New test token `owhit:<n>` (Chapter 1: n frames after each battle, an overworld bullet hits the whole party). Repro `tools/mptest.sh 1 150 "party,kr,room:room_forest_maze2,plot:100,bot,weak,owhit:90,log,check" "party,kr,room:room_forest_maze2,plot:100,battle:18,bot,weak,log,check" 1`: before the fix the host crashes exactly as in the playthrough; after it the hit lands (HP 90/110/70 -> 30/50/10), no crash. (A first fix that only reset `charinstance` at the end of each battle still crashed on a missing follower.) |
| 3 | **Chapter 1 prison (Susie & Lancer vs the guards, enc 20): a pulled player who is behind in the story never leaves the battle.** The client was watching the host's prison-cell cutscene (state 4), and shared-variable updates are queued until a player is free again (`mp_vars_can_sync`), so the host's plot changes in that scene (130 -> 152) hadn't been applied when the host's story battle pulled the client straight from watching into the battle. The host's story battle pulled it in, but with plot 130 the battle's story record (GitHub #1/#2 guard) was dropped as "story rewound", so when the host's scene ended the battle (this fight is closed by a cutscene, not won) the client's copy never ended: client in battle at plot 130 for good, host back in the overworld at 156. Found by the route bot (`work/play/1_follow1d`, host + 1 follower). | **Fixed** (`mp_sync_recv` / `mp_sync_try_pull`: a story battle pull takes the leader's plot when mine is behind, as cutscene pulls already did). Repro `SLOW=200 tools/bossonce.sh 1 c1_prison_behind` (client starts in `room_cc_5f` with a stale plot 130, `staleplot:153:130`): before FAIL (record dropped, client ends at plot 130 still in battle, host 156), after PASS ("story battle pull: plot 130 -> 153", both fight once and end at 156). Regression: `SLOW=200 tools/bossonce.sh 1 c1_prison c1_castle_clientfirst c1_kround c1_susie` and `2 c2_queen` (3 players) all PASS. |
| 4 | **Chapter 1 King: crash when a pulled player's story battle is ended for them mid-turn** (`MPCRASH ... obj_collidebullet User Defined 5 ... Unable to find instance ... scr_damage`, client, `room_cc_kingbattle`). When the leader's story battle is over but a pulled player's copy is still running, the mod ends it after 5 s (`mp_sb_pulled_battle_tick`, from the bug #3 family). Done mid-turn, that turn's bullets stay; the next one to touch the SOUL calls `scr_damage`, which uses the heroes' battle instances, already gone. Found by the route bot in `1_king_rejoin` (the client was killed and rejoined during the King fight, so its battle ran behind the host's; it crashed 10 frames after its battle was ended). | **Fixed** (`mp_sb_pulled_battle_tick`: the forced end also removes `obj_collidebullet`s and sets the game's own invulnerability, `global.inv`, to 90 frames; `scr_damage` does nothing while it is >= 0 in every chapter, and the overworld counts it down). Not the bug #2 approach (pointing the instances at the player): Chapters 3-5 read `charinstance[target].myheight` there. Repro `SLOW=200 tools/bossonce.sh 1 c1_king_forceend` (host `weak` wins King at once, the pulled client fights for real): before FAIL (client crashes right after "ending it", host 240 / client 239), after PASS (same forced end mid-turn, no crash, both 240). Regression: `SLOW=200 tools/bossonce.sh 1 c1_prison c1_prison_behind c1_king` and `2 c2_queen` (3 players) all PASS. |
| 5 | **"Both play": a client-started random battle can split into two battles, and the client's next battle can hang** (Chapter 1 castle 1F/3F, `1_forest_both`). (a) The client touched an enemy in `room_cc_1f` while the host was still in the prison elevator scene. The host's pull was honoured ~10 s later, but the client's fallback (`mp_client_gate_fallback`: the host isn't in battle for 5 s = "host left the battle") had already fired after 5 s, so both fought their own copy of enc 28 (both got the reward; the client's battle then never logged its end: logging fixed). (b) The next battle, enc 30 in `room_cc_3f`, also started by the client, ran in sync for turn 0; from turn 1 the client was no longer waiting at the turn gate (`tgo ... waiting=0/0`) and its monsters never died (`mine=111` while the host's state had them dead). The host won and left; the client stayed in that battle to the end of the run (8 min, pulls ignored), so the shared variables never reached it: gold 349 vs 216, different flag hashes. Whether (a) causes (b) is unclear: each battle resets the MP battle state, and client-started random battles work in the other tests (`owhit` repro, `work/late_host`). | **Open** (battle sync core; not a small fix). Repro (timing-dependent): `python3 tools/playthrough.py 1 --from torelax --mode both --clients 1 --inv` (it happened ~40 min in, at castle 1F after the prison). Tried a deterministic repro of (a) with `tools/mptest.sh` (host warped into `room_cc_prisonelevator`, client `battle:28`): no repro, because the warp doesn't replay the elevator scene, so the host comes at once. Ideas: count "host left" only after the host was seen in this battle (or wait ~30 s for a host that never arrived); log why the client leaves the turn gate. |

### MP runs (host plays the route, clients follow unless noted, `--inv`)

| Run | From -> to | Result |
|---|---|---|
| `1_follow1` | bedroom -> castle front | bug #1 (castle front pull): host left in the scene at plot 21, client 30 |
| `1_follow1b` | bedroom -> field shop (plot 40) | OK after the #1 fix; route gap at plot 40 found (fixed in the route) |
| `1_follow1c` | shop -> forest maze | bug #2 (crash in `room_forest_maze2` after a pulled battle) |
| `1_follow1d` | forest savepoint 2 -> castle 6F | OK through the maze (after #2), Susie & Lancer fight, the capture; bug #3 in the prison (client stuck in battle at plot 130) |
| `1_follow1e` | castle 2F (plot 165) -> after King (plot 240) | OK: rurus 1 + 2, enc 30, Rouxls (27), King (40), both players same room and plot; stopped in `room_cc_prefountain` (route gap: King's ending after kills) |
| `1_follow1f` | King (plot 175) -> chapter end | OK: King (40), the talks after King, the fountain, the Light World, both reach `room_myroom_dark` at plot 251 (route end in both games) |
| `2_follow1` | Chapter 2 castle town arrival (plot 7) -> Cyber Field (50) | OK: Light World / Dark World trips, transformation, castle; both at plot 50, 0 issues |
| `2_follow2` | same, host + 2 followers | OK: all three at plot 50, 0 issues |
| `2_both` | same, the client plays the route too | OK: both play every scene, both reach the route end at plot 50 |
| `2_lag` | same, the client idles the first 90 s | OK: catches up, plot 50 (one "softlock" = the scripted idle) |
| `2_idlefor` | same, the client idles from 30 s to 5 min | OK: was following the host's scene in its game (state 2) while idle, caught up after, plot 50 |
| `2_rejoin` | same, client killed at 5 min, rejoins 30 s later | OK: plot 50 after rejoining |
| `2_wander` | same, the client walks around randomly and mashes | OK: plot 50 (ended in the next room) |
| `2_net` | same, 250 ms delay / 5% loss on loopback | OK: plot 50, 0 issues |
| `2_idle` | same, the client never presses anything | Host fine (plot 50). The client stays in its own arrival dialogue (the vanilla "walk everywhere so slowly?" text box in `room_dw_castle_area_1`, plot 7) for the whole run: pulls arrive but a player in their own dialogue isn't moved, and the shared story waits until they are free. Expected for an AFK player (see "Decisions"); what happens when they come back after a long time isn't tested. |
| `1_king_both` | Chapter 1 King -> chapter end, the client plays the route too | OK: both reach `room_myroom_dark` at 251, final state hashes equal |
| `1_king_rejoin` | same, client killed at 5 min (during King) and rejoins | bug #4 (crash after its battle was ended for it, fixed); after the crash the harness restarted it and it still reached the end at 251, same state as the host |
| `1_king_net` | same, 250 ms delay / 5% loss | OK: both at 251, final state hashes equal |
| `1_forest_both` | Chapter 1 forest savepoint 2 -> castle 6F, the client plays the route too | bug #5 (open): split battle at 1F, client hung in the 3F battle; host reached Rouxls (plot 165) |
| `1_shop_rejoin` | Chapter 1 shop -> field, client killed / rejoins at 5 and 15 min | both stayed in sync (same state hashes); the host's bot got stuck in the checker pieces' knock-backs in `room_field_checkers4` (plot 50) after going back and forth to checkers3: a bot problem |

Reported softlocks in these runs are almost all the follower waiting for the host's scene or the bot
idling at a route end; the report now ignores a watching / waiting client (state 3/4) until it has
waited the softlock time.

### Bot / route problems (not mod bugs)

* Walking: the dark world's 2x hitbox in narrow spots (stairs, corners next to pushed blocks) still needs noclip now and then (logged `noclip-warp` in reports). The bot never walks through doors it isn't heading for any more (that sent it back down the castle stairs in a loop).
* Route gap found in MP: when enemies were killed in battle (the route's default FIGHT does that to random encounters; flag 40 > 0), King's scene takes the other vanilla branch (`obj_kingcutscene` type 0: flag 248 = 1, Ralsei leaves the party, none of the talks after King) and plot 240 goes straight to the fountain. The route only had the no-kills branch (the solo runs from the King leg start with no kills). Added legs `afterking_kills` / `lw_school_kills`.
* Route gap found in MP: after the field battle at plot 40 the puzzle fan's lecture (plot 42) is skipped when a checker piece was hit in a battle (flag 211 = 3, vanilla), so the route now goes on to field3 from plot 40.
* Minor (not fixed, by design): a client pulled into a random encounter that the host wins on the first turn plays on alone for a few seconds ("host left the battle; continuing alone") and wins its copy too.
* Followers in multiplayer use F8 (go to the host) when the host leaves through a scene rather than a door (the closet fall, the cliff).
* Dodging: moves away from bullets near the SOUL; fine for most fights, not good enough for K. Round 1 or King without `--inv`.
* Losing a battle without `--inv`: Game Over -> Continue loads a stale save in the test prefix; untested further.

### Untested

* Chapter 2 from the Cyber Field on; Chapters 3-5 (not routed: room dumps and door graphs exist).
* MP scenarios in Chapter 1 before King: only "follow 1 client", plus `1_forest_both` and `1_shop_rejoin`; in Chapter 2 they ran on plot 7-50 only, which has no battles.
* Three players in a full chapter run (2 followers ran on the Chapter 2 stretch only).
* Without `--inv` in MP (Game Over / Continue in multiplayer), and an AFK player coming back after a long time.

### Decisions for Alfie

* An AFK player in their own text box isn't pulled or moved, so their story stays behind until they press something (`2_idle`). Fine as is? The other choice would be pulling them out of a vanilla dialogue, which is riskier.
* Two games run at ~15 fps on this VM, so the boss tests need `SLOW=200`. Make it the default in `bossonce.sh`?

## User test report 7 (GitHub #1 and #2: boss fights start twice / again after winning), 2026-12-01

Both by DimonOmel24 on GitHub:

> **#1 K. Round boss fight can trigger twice or cause a softlock (Chapter 1).** During the encounter, one of the following can occur: the boss fight starts twice; the game gets softlocked and players cannot progress. [...] Players should be able to knock off K. Round's crown, complete the encounter, and continue the game normally. (Two players.)
>
> **#2 Boss fights can repeatedly restart after being completed in multiplayer.** After a boss fight is completed, the battle sometimes starts again instead of allowing the game to continue normally. This can happen more than once, resulting in the same boss fight playing two or even three times. Repeated encounters can eventually cause a softlock. [...] does not appear to be limited to a specific boss.

### Reproduced (v0.2.1 code, before the fix)

New test scripts: `tools/kround.sh <out> <secs> <nclients>` (both players at plot 59 in `room_field_checkers7`, the save-point room before K. Round; the host walks right into `room_field_checkersboss`, the others stay behind and are pulled in) and `tools/boss.sh` (any room/tokens). New log lines `BATTLE-START` / `BATTLE-END` (`mp_battle_created` / `mp_battle_ended`, test logging only). Full logs of the runs below: `tools/testdata/report7/`.

**#1, K. Round, 2 players** (`tools/kround.sh work/kr1 360 1`): reproduced on the first try, and the same with 3 players (`kr3`, both clients). The client follows the host's K. Round scene in its own game, the host's battle starts first and pulls it in, and then the client's own scene starts encounter 12 a second time on top of the running battle:

```
client1 [MPD f=1449] BATTLE-START enc=12 room=room_field_checkersboss plot=59 special=0 pulled=1   (the host's battle)
client1 [MPD f=1919] BATTLE-START enc=12 room=room_field_checkersboss plot=59 special=3 pulled=1   (its own copy of the scene)
client1 [MPCRASH] chapter 1, room room_field_checkersboss, plot 59 [...] obj_checkers_enemy: Variable obj_checkers_enemy.rtimer not set before reading it
host: "WAITING FOR P2..." for good (softlock)
```
Screenshot `tools/testdata/report7/kr1_client_two_kround_60s.png`: two K. Rounds and the walking overworld party drawn in the client's battle.

Cause: K. Round's whole sequence (scene, battle at `con` 18, the long scene after it with Susie leaving, `plot = 60` at the very end) is one object, `obj_checker_animtest`. The mod only removes story controllers named `obj_*event*` / `obj_*scene*` (or running a cutscene master) when a player is pulled into a battle, so this one kept running under the battle and started its own fight.

**#2, any boss, 2 players.** Every boss's "the fight is over" state is written only at the end of the scene *after* the battle, in the game of the player who started it (Chapter 1: `plot` 30, 31, 36, 45, 60, 130, 154, 175, 240 for the bosses below). Until then, any fresh copy of the room's event starts the whole thing again. The mod made such copies: a pulled player whose own scene was cut short gets the room rebuilt 2 seconds after the battle (report 4 fix), and rooms are also rebuilt by the plot refresh, F8, or by simply walking back in. Reproduced with the Chapter 1 K. Round rematch (`obj_rurus_checker_event`, enc 27, a name the mod already handled): `tools/boss.sh work/rr1 300 1 "party,room:room_cc_6f,plot:174,pos:400:200,walk:r:150:100,mash,bot,botrand,weak,watchplot,log,check" "party,room:room_cc_6f,plot:174,pos:200:200,mash,bot,botrand,weak,wander,watchplot,log,check"`:

```
host    [f=1196] BATTLE-START enc=27 room=room_cc_6f plot=174 special=3 pulled=0     (the real fight)
client1 [f=1105] BATTLE-START enc=27 plot=174 pulled=1
client1 [f=1547] rebuilding the room after a battle that cut my scene short      (host still in Rouxls' scene, plot 174)
client1 [f=2476] BATTLE-START enc=27 room=room_cc_6f plot=174 special=3          (the rebuilt room's event started it again)
host    [f=2564] got pull kind=1 from=1                                          (host already at plot 175)
host    [f=2609] BATTLE-START enc=27 room=room_cc_6f plot=175 pulled=1           (the boss again for everyone)
```
The two games also ended in different rooms. With more players or a longer scene after the battle this repeats (the next rebuild restarts it again), which matches "two or three times".

### Fix (`gml/scr_mp_story`, protocol v4)

* A battle starts by creating `obj_encounterbasic` (directly or through `scr_battle`), or, for four story controllers (Chapter 1 Lancer in the prison and Susie & Lancer, Chapter 2 Berdly and Rouxls' tunnel), by creating `obj_battlecontroller` directly. Both Creates now ask `mp_encounter_start()` / `mp_battlectl_start()`, which find who created them from the call stack (`other` isn't the creator there). (The second entry point was found by the boss suite: Susie & Lancer and the prison Lancer still repeated after the first version of the fix.)
* **One battle per pulled game:** while I've been pulled into someone's battle, only the mod's own encounter may start (log `BATTLE-BLOCKED ... I was pulled into a battle`); the story controller that tried is removed.
* **Story battle records** (message 37, relayed by the host, sent to joiners): room, encounter, plot, leader; state running, won, settled (the leader has been walking around freely for 2 s after the battle, its story changes sent). Battles started by overworld enemies or by the mod are not story battles. While a won story battle is not settled (and 10 s after): the same encounter in that room isn't started again (`BATTLE-BLOCKED ... already won`, the room is rebuilt cleanly), battle pulls for it are ignored (`battle pull dropped`; also from a player who is behind in the story), and players other than the leader have the room's story-battle controllers removed when they are in that room. Records go when the story is rewound past them, on loading a save, on Game Over (the fight is replayed after Continue), when a story tool is used, or when the leader leaves.
* "Settled" needs more than the leader walking around: the story must also have moved on (plot), or the leader left the room, or the room's story-battle controller is gone. (Found by the suite: in a test with the wrong party the prison Lancer's event got stuck after the fight, the leader counted as settled, the guard expired and the client's rebuilt room restarted the fight, three times each.) A record whose story never finishes keeps the fight guarded until the leader leaves the room or a save is loaded.
* A guarded room's controllers are removed in Room Start, before they run a single Step (removing them a frame later left the party hidden and `interact` stuck, so the shared plot never got applied: found with the `rebuildafter` test).
* **After a pulled story battle** the player watches the leader's post-battle scene (as for cutscenes: the leader's dialogue, frozen, F8 twice frees) and is moved to where it ends. The post-battle room rebuild waits until the battle has settled.
* **Battles that the scene closes:** some bosses don't end through the battle's own victory, the boss tells its scene, which destroys the battle (Chapter 1 Susie vs Lancer in the prison: `obj_lancerboss2` sets `obj_lancerbattle2_event.con = 52`). A pulled player has no scene, so their battle never ended (found by the suite once the test used the real party, Susie alone). Now when the leader's story battle is won and a pulled player's battle hasn't reached victory 5 s later, it is ended with the game's `scr_endcombat` (log `... ended in the leader's game but not here: ending it`) and the player watches the leader's scene. The same fight crashed a pulled player at the first attack (`obj_herokris` missing: the scene adds a hidden Kris that Lancer's attacks use); it's added for pulled players. Both were already broken in v0.2.1 for this fight.
* Story-battle controllers that don't match the old naming are listed per chapter and removed when pulled into a battle; Chapter 1's "story event still running" check includes them too (K. Round).
* New test tokens `crown:<n>` (K. Round's crown meter starts at n) and `botact` (the bot's Kris picks ACT, second action), so a test can win K. Round by knocking the crown off, as a player does; `rebuildafter:<n>` (rebuild the room n frames after a battle, like the old report 4 path / F8), `kr` (Kris and Ralsei) and `susie` (Susie alone).

### Story battles in Chapters 1-5 and how they are guarded

All battle starters were found from the decompiled code (objects that set `global.encounterno`, call `scr_battle` or create `obj_encounterbasic`; `tools/battletable.py`). Generic guards above apply to **every** battle; the table lists the story controllers (also removed when a player is pulled into the fight).

| Ch | Battle (encounter) | Trigger object (room) | v0.2.1: other players' copy when pulled in | Now |
|---|---|---|---|---|
| 1 | 12 (K.Round) | `obj_checker_animtest` (room_field_checkersboss) | **not removed** (runs on under the battle; K. Round: starts it a 2nd time) | removed when pulled in; restart blocked until settled |
| 1 | 2 (Lancer) | `obj_darkcastle_event` (room_castle_front) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 1 | 9 (Hathy) | `obj_hathyfightevent` (room_field_maze) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 1 | 25 (JEVIL) | `obj_jokerbattleevent` (room_cc_joker) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 1 | 40 (King) | `obj_kingcutscene` (room_cc_kingbattle) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 1 | 20 (Lancer) | `obj_lancerbattle2_event` (room_cc_prisonlancer) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 1 | 27 (K.Round) | `obj_rurus_checker_event` (room_cc_6f) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 1 | 8 (Clover); 22 (Jigsawry) | `obj_scarelancerevent` (room_field3) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 1 | 31 (Susie, Lancer) | `obj_susieandlancer_event` (room_forest_fightsusie) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 1 | 3 (Dummy) | `obj_tutorialbattleevent` (room_castle_tutorial) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 2 | 58 (Berdly) | `obj_berdly_encounter_setup` (created by another object) | **not removed** (runs on under the battle; K. Round: starts it a 2nd time) | removed when pulled in; restart blocked until settled |
| 2 | 60 (Spamton) | `obj_ch2_city05` (room_dw_city_spamton_alley) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 2 | 82 (Berdly) | `obj_ch2_city_berdly` (room_dw_city_berdly) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 2 | 52 (Tasque); 62 (Sweet, K_K, Cap'n) | `obj_ch2_cyber01` (room_dw_cyber_music_fight, room_dw_cyber_music_final) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 2 | 83 (Mauswheel) | `obj_ch2_room_mansion_kitchen` (room_dw_mansion_kitchen) | **not removed** (runs on under the battle; K. Round: starts it a 2nd time) | removed when pulled in; restart blocked until settled |
| 2 | 63 (Rouxls) | `obj_ch2_scene21_loop` (room_dw_mansion_acid_tunnel_loop_rouxls) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 2 | 59 (Queen) | `obj_ch2_scene25` (room_dw_mansion_east_4f_d) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 2 | 84 (GIGA Queen) | `obj_ch2_scene26` (room_dw_mansion_top) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 2 | 53 (Werewire) | `obj_ch2_scene9` (room_dw_cyber_intro_2) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 2 | 61 (Spamton NEO) | `obj_ch2_sceneex2` (room_dw_mansion_b_east) | removed (name `*event*`/`*scene*`) | removed when pulled in; restart blocked until settled |
| 2 | 61 (Spamton NEO) | `obj_fountainkris_ch2_sideb` (room_dw_mansion_fountain) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 3 | 121 (Tenna) | `obj_ch3_BTB06` (room_dw_snow_zone_battle) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 3 | 133 (Tenna); 134 (Shadowguy, Tenna); 135 (Zapper, Tenna) | `obj_ch3_GSD01` (room_ch3_gameshowroom) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 3 | 115 (?) | `obj_ch3_PTB02` (room_dw_snow_zone) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 3 | 138 (Zapper) | `obj_room_green_room` (room_dw_green_room) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 3 | 114 (Rouxls) | `obj_room_teevie_chef` (room_dw_teevie_chef) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 4 | 174 (Jackenstein) | `obj_ch4_DCA08D` (room_dw_church_jackenstein) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 4 | 160 (Hammer of Justice) | `obj_dw_church_arena` (room_dw_church_arena) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 4 | 150 (Guei) | `obj_dw_church_darkmaze` (room_dw_church_darkmaze) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 4 | 157 (Wicabel, Organikk) | `obj_dw_churchb_gallery` (room_dw_churchb_gallery) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 4 | 176 (???); 186 (???) | `obj_dw_churchb_nongerson` (room_dw_churchb_nongerson) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 4 | 155 (Winglade) | `obj_dw_churchb_prophecyencounter` (room_dw_churchb_prophecyencounter) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 4 | 177 (Titan Spawn) | `obj_dw_churchc_titanclimb1_post` (room_dw_churchc_titanclimb1_post) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 4 | 175 (Titan) | `obj_dw_churchc_titanclimb2_post` (room_dw_churchc_titanclimb2_post) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 5 | 225 (Flowery) | `obj_ch5_DW29` (created by another object) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 5 | 222 (Blue, Yellow) | `obj_ch5_DWCL03` (room_dw_fcastle_yellowjail) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 5 | 221 (Orange, Green) | `obj_ch5_DWCR03` (room_dw_fcastle_green_orange_battle) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 5 | 223 (Seth, ???) | `obj_dw_cliff_sethaqua_battle` (room_dw_cliff_sethaqua_battle) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 5 | 202 (Shi, Kawkaw) | `obj_dw_fcastle_sandtrap_shihat` (created by another object) | **not removed** (runs on under the battle; K. Round: starts it a 2nd time) | removed when pulled in; restart blocked until settled |
| 5 | 203 (Shinobeetle); 232 (Shinobeetle) | `obj_dw_fcastle_seth_encounter` (room_dw_fcastle_seth_encounter) | **not removed** (runs on under the battle; K. Round: starts it a 2nd time) | removed when pulled in; restart blocked until settled |
| 5 | 233 (Shi) | `obj_dw_fcastle_ultradash` (room_dw_fcastle_ultradash) | **not removed** (runs on under the battle; K. Round: starts it a 2nd time) | removed when pulled in; restart blocked until settled |
| 5 | 220 (???) | `obj_dw_garden_aqua` (room_dw_garden_aqua) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 5 | 224 (Pink) | `obj_dw_pink_encounter` (room_dw_pink_encounter) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |
| 5 | 230 (Floradinn) | `obj_dw_post_fountain_close` (room_dw_post_fountain_close) | removed (runs a cutscene master) | removed when pulled in; restart blocked until settled |

Not story controllers (not listed; covered by the generic guards only): enemy ambushes and puzzle encounters each player triggers in their own game, Z-triggered fights and the dojo:
* Chapter 1: `obj_ponman_appear` (?).
* Chapter 2: `obj_ch2_dojo_allstarsPlaylist` (?), `obj_mazecheese` (54 (Maus); 66 (Maus); 79 (Maus)), `obj_mazepipis` (102 (Pipis)), `obj_npc_tasquemanager` (57 (Tasque, Tasque Manager)), `obj_overworld_poppup` (51 (Poppup); 88 (Poppup, Virovirokun); 101 (Poppup, Maus)), `obj_queenvaseonwheels` (102 (Pipis)).
* Chapter 3: `obj_b2camera` (111 (Shuttah)), `obj_b3bs_watercooler` (139 (Watercooler)), `obj_b3bs_zapper_b` (139 (Watercooler)), `obj_ch2_dojo_allstarsPlaylist` (?), `obj_chaseenemy_zapper` (112 (Zapper)), `obj_dw_b3bs_rabbick_b` (126 (Ribbick)), `obj_dw_teevie_audiencepits` (112 (Zapper)), `obj_dw_teevie_lightmaze` (112 (Zapper)), `obj_dw_teevie_maze_zapperpair` (137 (Zapper, Pippins)), `obj_dw_teevie_shuttahmaze` (112 (Zapper); 118 (Zapper, Shuttah)), `obj_dw_teevie_stealth` (112 (Zapper)), `obj_dw_teevie_susiezilla_ropeenemy` (136 (Shadowguy, Pippins)), `obj_dw_teevie_watercooler` (139 (Watercooler)), `obj_room_ranking_c` (139 (Watercooler)).
* Chapter 4: `obj_ch2_dojo_allstarsPlaylist` (?), `obj_dw_bluebook` (152 (Bibliox)), `obj_dw_bluebook_straight` (161 (Bibliox, Winglade)), `obj_dw_church_holywatercooler` (153 (Mizzle); 183 (HolywaterCooler)), `obj_dw_church_organikchaser` (156 (Organikk); 188 (Organikk, Wicabel)), `obj_dw_church_tallbookcases` (158 (Guei, Balthizard)), `obj_dw_church_watercooler` (153 (Mizzle)), `obj_dw_church_worshiproom` (156 (Organikk)), `obj_encounter_guei` (150 (Guei)), `obj_encounter_guei_alt` (150 (Guei)), `obj_encounter_incenseturtle` (151 (Balthizard)).
* Chapter 5: `obj_ch2_dojo_allstarsPlaylist` (?), `obj_overworld_kawkaw` (204 (Kawkaw); 212 (Shi)), `obj_overworld_scarecrow` (202 (Shi, Kawkaw); 211 (Shi); 212 (Shi)), `obj_ow_shinobeetle` (203 (Shinobeetle)), `obj_treasure_fox` (206 (Netskie)).


### Tests

**Boss once** (`tools/bossonce.sh [nclients] [scenarios]`, checked by `tools/bosscheck.py`; env `NETEM`, `LATE`, `TAG`): the host is teleported in front of a boss scene and walks in, the clients start elsewhere (or in the room before) and get pulled; bots play the scene and the fight. Checks: every game started each story encounter exactly once, no crash, everyone ends at (at least) the boss's done-plot and at the same plot. Exit 0 pass, 1 fail, 2 inconclusive (the scene never reached its fight). Final build, all PASS:

| scenario | battle | 2 players | 3 players | 250 ms + 5% loss | 3rd joins 45 s late |
|---|---|---|---|---|---|
| c1_castle | Lancer (2) | PASS | | | |
| c1_tutorial | Dummy (3) | PASS | | | |
| c1_hathy | Hathy (9) | PASS | | | |
| c1_lancer | Jigsawry ambush (22) | PASS | | | |
| c1_kround | K. Round (12), crown knocked off | PASS | PASS | PASS | PASS |
| c1_susie | Susie & Lancer (31) | PASS | PASS | PASS | |
| c1_prison | Susie vs Lancer (20) | PASS | | PASS | PASS |
| c1_rouxls | K. Round rematch (27) | PASS | PASS | PASS | PASS |
| c1_king | King (40) | PASS | | | |
| c1_kround_rebuild / c1_rouxls_rebuild | client rebuilds the boss room right after the fight (old report 4 path, F8) | PASS / PASS | | | |
| c2_spamton | Spamton (60) | PASS | | | |
| c2_queen | Werewire (53) | PASS | PASS | | |

(3-player, netem and late runs of c1_susie, c1_rouxls, c2_queen were on the build before the last two fixes, which only touch pulled story battles that the scene closes and the prison fight; K. Round and the prison were rerun on the final build.) Before the fix: `kr1` / `kr3` (K. Round, 2 and 3 players) and `rr1` (rematch + rebuild) failed as above; after it they pass.

Not run live: `c2_berdly` (teleporting into the room crashes the game itself on the first frame, the route flags aren't set), `c2_cakes` (needs the music puzzle first), Jevil, Chapter 2's last bosses and Chapters 3-5 bosses (no test setups yet; they get the same generic guards, see the table). The late-joiner run shows a player joining during the fight gets the record and the battle pull on join, fights once and watches the scene after it.

**Regression:** `tools/regress.sh 100 2` (3 players): chapters 1-5 battle state identical every turn (Chapter 5 once came out [3, 0, 0]: the clients reached the garden before the host and its intro cutscene pulled them, a test start-up race; identical on the rerun). `tools/cutscenes.sh`: 9/9 PASS (the two "watched a cutscene" WARNs are expected). Chapter 1 story sweep (`tools/sweep.py 1`): 76/79 PASS; the three fails (`room_cc_prisonlancer 154`, `room_krisroom 1` / `10`: "nobody moved") are the same test artifacts as in the v0.2.1 sweep (75/79).

**Test-setup notes:** the tutorial needs the host to walk through its camera trigger (`walk:r:100:300`); the field Lancer needs `pos:700:250`; the prison fight is Susie alone (`susie`; with the full party the scene didn't finish in the test, with Kris and Ralsei the boss crashes on the missing `obj_herosusie`, as it would single-player). A Game Over in a fresh Wine prefix crashes on the missing save file, so bots win (`crown`, `botact`, `weak`), and such a crash is reported as inconclusive.

**Automated playthrough:** [tobytas](https://github.com/BenLubar/tobytas) is a libTAS movie for the 2021 Chapter 1&2 demo (native Linux build, checked by MD5), driven with the same inputs as an Undertale TAS, and unfinished; frame-exact inputs would not stay in sync with the current Windows build under Wine with the mod (and libTAS isn't installed here). Not used; the bots and teleport tokens above cover it. `aiplay.py` wasn't needed.

## User test report 6 (Chapter 1 battle loop with Rudinn), 2026-10-14

> I'm in a constant battle loop with Rudinn, the enemy isn't despawning after the battle. And I'd need to actively run away from the enemy which isn't like the gameplay that deltarune normally has.

Cause: every player has their own copy of each overworld enemy, and the game removes the touched one only in the toucher's game. The pulled player's copy (rebuilt fresh by the pull, right where they arrive) chased them after the battle, touched them and pulled everyone into the same battle again. Reproduced in room_field1 (`work/enemy.sh` with `noenemysync`): one Rudinn gave 4 battles bouncing between the two players.

**Fixed.** The touch handler (`obj_chaseenemy` user event 0 in Chapter 1, `obj_overworldenemy_parent` in Chapters 2-5) sends the enemy's object and starting point (message 36); every game removes that enemy now and whenever the room is built again (pull, rebuild), until the player leaves the room for another one (then it comes back, as in the game). Tested: Chapter 1 room_field1 and Chapter 2 cyber maze, one battle, enemy gone in both games.

## User test report 5 (Chapter 1 with 3-4 players), 2026-10-14

> Is there a reason you changed it so characters are reserved? [...] it essentially locks the character chooser if there's 3 players or more. [...] Also the health bar UI is still broken [...] some of the time even when I'm playing as a player not in the battle, it still makes me dodge the attacks for a different player. I managed to softlock the story and save file. After the Lancer battle, progressing to the room with Ralsei's training dummy is impossible due to Susie blocking it [...] Reloading the save doesn't help. I suggest looking out for anything which can cause a softlock like this, and adding a noclip feature.

| # | Problem | Cause | Fix / status |
|---|---|---|---|
| 1 | Character lock blocks the F9 picker with 3+ players. | A UX choice (TODO "same character twice"), not a bug fix: duplicates were already safe (the battle slot goes to the lowest-numbered player with that character). | **Removed.** Picker cycles freely, no auto-switch; the row says "(also P2: you watch battles)". Tested: 4 players all Kris, nobody switched. |
| 2 | HP bar drawn nearly empty while the numbers are right. | Numbers read from network buffers are int32; the game divides HP by max HP and int32 / int32 is an integer division (71 / 90 = 0). Logged: `int32/int32 ratio=0`. | **Fixed.** `mp_num()` turns every received number into a real (`mp_rval`, battle HP/QTE reads). Tested: Chapter 1 battle, bars match the numbers on both screens (screenshot). |
| 3 | Players whose character isn't in the battle still dodge. | A watcher got a normal SOUL (hits did nothing, but it flashed). | **Fixed.** A watcher's SOUL is dimmed and labelled WATCHING, no hit flash/sound, status line "Watching: Ralsei is not in this battle. No need to dodge." Tested with 3 players, party Kris+Susie. |
| 4 | Story softlock after the Lancer battle (Susie blocks the way, survives reloading). | `obj_darkcastle_event` (room_castle_front) runs in each player's game: plot 20/21, Lancer battle (22), Ralsei's story, plot 30. The lagging player's copy wrote plot 21 after 22; the host took it, its room was rebuilt during the story (con 100: the old `con < 90` cut-off missed it), the event deleted itself (it does when plot >= 20) and plot stayed 21. Reproduced with `staleplot:22:21` + `nomono`: plot ends at 21. | **Fixed.** (a) Ordinary updates can't move plot backwards (refused; the higher value is sent back); full snapshots still can. (b) A room is not rebuilt (plot refresh, post-battle rebuild) while a Chapter 1 event's `con` changed in the last 10 s. Same test with the fix: both games end at plot 30, party Kris+Ralsei (as in vanilla). (c) `scr_getchar` never adds a party member twice in multiplayer. |
| 5 | Way out of softlocks. | | **Added** (F9): noclip (F6, own game only), "replay this room's story" (host: room-entry checkpoint of the shared state, room re-entered for everyone), "story progress < N >" (host: set plot, re-enter). README has the recipe for this save (castle front door, 19). |

Tests after these changes: story tool on a stuck save (plot 21, Kris+Susie, real F9 key presses, set 19): the castle scene and Lancer battle replay, Susie not added twice, both games end at plot 30 with Kris+Ralsei; rewind (gold/flag/plot back to room entry on both games); noclip (real F6: through Susie's blocker into room_castle_tutorial; without it stuck at x=408). Regressions: `regress.sh` all 5 chapters identical, `cutscenes.sh` 9/9 pass, Chapter 1 story sweep 75/79 (the same 4 test artifacts as before).

## Open — user test report 4 (Chapter 1 Ralsei cutscene into the Lancer battle: softlock), 2026-10-11

Reported by the user after playing it themselves (two screenshots; the window title is "The Beginning", i.e. Chapter 1, the Lancer-on-a-bike fight in the castle prison hall):

> I softlocked it. I skipped ahead on the ralsei story cutscene on one, then not on the other, then the battle only started for one, then the battle started for the other, the HP desynced, I finished the battle and now one of them is softlocked, pressing F8 shows "Can't go there right now"
>
> And the health bar broke for susie
>
> Plus both players had to dodge despite only one player being involved in the battle

What the screenshots show: (1) the two battle screens at the same moment: top says "ALFIE2 IS CHOOSING FOR KRIS..." with Kris 76/90, Susie 96/110 and the ACT text "Lancer is thinking about chips."; bottom says "YOUR TURN: CHOOSE KRIS'S ACTION!" with Kris **90/90** (HP differs between the players) and Susie's text reading 96/110 while her **HP bar is almost empty** (bar and number disagree). (2) afterwards: one player stands in the empty castle room with only Ralsei on screen, the other sees the same room with nobody visible and, after pressing F8 several times, five lines of "CAN'T GO THERE RIGHT NOW." (the softlocked one).

| # | Issue | Status |
|---|---|---|
| 1 | Skipping the cutscene on one player and not the other: the battle starts for one player first and for the other later. | **Cause found, fixed (not reproduced with the exact Chapter 1 scene).** A battle pull used to wait for the receiver's own cutscene ("never cut short a story cutscene"). If that cutscene then led into the same fight, the receiver started it itself from turn 0 while the other player was further on: two different battles for one encounter. A battle pull no longer waits (`mp_sync_try_pull`): the receiver joins at once and its own cutscene is cut short (`mp_kill_scenes`). Checked with the Chapter 2 Queen scene with one fast and one slow player, in both orders: identical battle logs on both sides. |
| 2 | HP of the same hero differs between the two players during the battle (Kris 76/90 vs 90/90). | Probably the same cause (the second player's own battle starting from its own, full HP). Not verified separately. |
| 3 | Susie's HP bar is drawn nearly empty while her HP reads 96/110. | Open: not reproduced; likely a consequence of two battles being set up for one player (the bar is drawn from the second battle's values). Re-check after a play-through. |
| 4 | Both players had to dodge although only one of them was in the battle. | Probably the same cause: the second player's own battle gave them a SOUL and bullets. Not verified separately. |
| 5 | After the battle one player is softlocked (hidden character, only Ralsei marker on screen, F8 says "Can't go there right now"). | **Fixed in two ways.** (a) After a battle in which my own scene was cut short (`mp_scenes_killed`), the room is rebuilt 2 seconds later at the same spot, the character made visible and interact released (`mp_postbattle_tick`, log "rebuilding the room after a battle that cut my scene short"): a scene cut off in the middle left the character hidden, the party replaced by markers and interact stuck. (b) F8 pressed twice within 5 seconds frees any stuck sync state (`mp_unstick`) and goes to the host; the first press says "press F8 again to force". Tested with the `stuck:<n>` token (faked stuck state): second F8 logs "Released a stuck state." and "Going to Host." |

## Open — user test report 3 (Chapter 2 and Chapter 5 platforming), 2026-10-09

Reported by the user after playing it themselves (with screenshots: a Ralsei "Joining Alfie2 for a cutscene..." room with a pile of cards, a Kris in Hometown with a pile of cars and a "Joining Alfie..." banner, a Chapter 2 battle with garbled text, and a Chapter 2 battle where the party's HP bars look wrong):

> I tried in the aqua platforming room you suggested earlier, the sidescrolling parts are basically nonfunctional, just acts exactly like it does singleplayer. Then I decided to play chapter 2, when a player goes ahead of the other and triggers a cutscene, it can result things to break a lot, this was me grabbing the cards from the other room on one client, then on the other client it looked like this when jumping into the dark world, then the music desynced on both clients (one playing castle town, other playing empty town), and lancer was there on one while he wasn't on another. Other than that things were still fine. Also had the same thing when jumping into the library dark world. Then the cutscene introducing Queen broke everything, when i went ahead and left the other client behind, it seemed fine at first, until the battle started, and started playing the cutscene on the other client, even though it already played, while in battle. I saw the dialog appear over the battle and now it started another battle within the battle, leaving the game softlocked. I haven't managed to outright crash the game, but I managed to softlock it, which I feel like is an improvement. Also the health bars are seem broken.

| # | Issue | Status / cause |
|---|---|---|
| 1 | Chapter 5 platforming sections (e.g. `room_dw_garden_aquaplatforming`): players don't see each other, it behaves exactly like single-player. | **Mostly done.** The platformer is the game's own engine (`obj_plat_player`, always Kris's platformer sprites). New `gml/ch5/scr_mp_plat`: your platformer figure is sent (draw position, sprite, frame, direction; state bit 32) and the other players are shown as ghosts in the same room, hidden unless both are in a platforming section. Joiners only change room. Test bots now jump (`wander`), and `mpcheck.py` knows the platformer (looser ghost tolerance: jumps are fast). All 7 platforming rooms pass. **Not done:** each player is still drawn as Kris there (the platformer has no per-character figure), the figures' hits/enemies/pickups are not shared (everyone plays their own copy), and a real human has not tried it. |
| 2 | Chapter 2: a player runs ahead and triggers a cutscene (grabbing the cards, jumping into the dark world / library dark world): the other player sees a broken screen (piles of cars/cards), the music differs (castle town vs empty town) and Lancer is present for one only. | **Fixed (user's exact steps: exit the Dark World on one client, collect the things at the school, go back in; the castle town is built from them).** Three causes: (1) *music*: rooms only start a song when none plays; everyone now announces their song (type 34) and moved players follow it (earlier fix). (2) *Large sprites / piles*: the Light/Dark World state (`global.darkzone`) was never carried: a player in the Dark World pulled into a Light World room kept Dark World followers and sprites (drawn big) and the room's actors copied them. It is now sent with pulls (state from before the cutscene), cutscene ends, joins and the new "go to" action (state bit 64 in position messages, protocol v3); a change re-enters the room so followers/sprites are built for the right world. New `mpcheck.py` check "world" (same room = same world). (3) *Lancer / castle town not matching*: room objects are built from the story progress when the room is entered; when another player moves the story on while you stand in a room, yours was out of date. After the changes settle (90 frames, free roam only) the room is now entered again at the same spot (`mp_room_refresh_tick`, log `room refresh`), also at the end of a cutscene in the same room. Checked with `lightworld` / `setplot:` test tokens and the castle town scenario (`work/cut_town`). |
| 3 | Chapter 2, Queen introduction: one player left the other behind; when the battle started, the other client played the cutscene again over the battle, then started a second battle inside the battle: softlock. | **Fixed.** Reproduced with `tools/cutscenes.sh ch2_queen` (host walks into the scene while the client is in another room). The pulled client arrived at the battle's room and the room's own scene (`obj_ch2_scene9`, triggered by the player's x) started there as well; its dialogue drew over the battle and it started encounter 53 again. This is not specific to Queen: any story cutscene that leads into a battle (the user's point) can do it. So the fix is generic: `mp_kill_scenes()` removes, when joining a battle and every frame until the battle exists, every object that holds a cutscene master (`cutscene_master` variable: that is how every Chapter 2-5 cutscene object works, whatever it is called), the masters themselves, and objects named `obj_*scene*` / `obj_*event*` (Chapter 1 has no cutscene master: its story controllers are `obj_*event` objects). Verified in Chapters 2-5 with a made-up cutscene object (`fakescene` test token, started while being pulled into a battle): the new check fails without the fix (`nokill` token) and passes with it. Chapter 1 is covered by name only (not verified with a test). New check "scene": fails if a cutscene runs in a game that was pulled into a battle (`SCENE-IN-BATTLE` in the log). With the fix both players finish the fight, the story moves on (plot 51) for both, nobody is stuck. (`weak` test token: enemies have 1 HP so a battle ends quickly.) |
| 4 | Chapter 2 battle: party HP bars look broken, battle text garbled/overlapping. | **Fixed (same cause as 3).** With the scene removed the bars and text are normal; with the fix disabled (`nokill` token) the scene's dialogue is drawn over the battle. |

## Sweep status after the report-3 fixes, 2026-10-10 (`work/sweep/ch3_s1`, `ch4_s2`, `ch5_s1`)

Chapter 5 passes (only the credits-room crash, the game's own). Chapters 3-4 still list:
* The game's own crashes (see below), plus **new, unexplained**: Chapter 4 `room_lw_church_main` plot 289 (`obj_ch4_DCB03` Step, "Variable obj_ch4_DCB03.su... not set", 2 players, interact 1). Not looked at yet.
* "nobody moved" in `alphysclass` and Light World rooms (Noelle's house, church, torhouse): probably the bots cannot walk there (test setup), not confirmed.
* Ghost mismatches around doors at the top of a town room: `room_library` plot 3/12 (Ch 3 and 4), `room_diner` 45/49/50, `room_town_church` 100, `room_town_noellehouse` 89, `room_board_dungeon_3` 179. The host stands at y of about -7 (past the top edge, on a door) and the other client sees a stale position (820,180) or no ghost for 2-4 s. Could be a real stale-ghost bug when a player is moved by the mod to a door trigger; not investigated.
* `tools/mpcheck.py` ghost check now ignores samples with a text box open (a game-driven text box flickers `interact` to 0 for 2 frames and the mod hides ghosts during dialogue; this was `room_town_school` 300) and moments within 3 s of the other player changing room.

## Chapter 1 music, fixed 2026-10-11

There was no music sync in Chapter 1: the mod identifies the playing song by the `songname` that Chapter 2+'s `snd_init` records on its `obj_astream`, and Chapter 1's `snd_init` does not, so every song read as "none" and nobody followed anybody. A Chapter 1 hook now sets `songname`. Checked with the new `song:<file>` test token (host plays `field_of_hopes.ogg`, a joining client logs `music follows player 0: field_of_hopes.ogg`). The sweeps could not show this before because the title screen's drone song is still "playing" in test warps. Known small difference: a following player plays the song at full volume (Chapter 1 rooms start some songs at 0.7).

## Chapter 1 two-player crashes, fixed 2026-10-11

`room_castle_town` 30, `room_field_boxpuzzle` 49 and `room_forest_chase2` 150 crashed with two players but not solo (vanilla or mod). Causes, all in the mod: (1) the mod's warp keeps `interact` at 3 for a few frames, so `obj_mainchara` never set `runmove` (it only does so while interact is 0) and Chapter 1's Ralsei run event crashed reading it: `runmove` now gets a default at room start. (2) Chapter 1 has no cutscene master, so the mod did not see its `obj_*event` cutscenes as running and a pull restarted the room in the middle of one (box puzzle): such events (`con` between 1 and 89, interact not 0) now count as a running cutscene and the pull waits. (3) HP is shared: another player's hit could leave a hero at 0 HP here without the game's Game Over having run; the next overworld hit then looked for another hero whose instance does not exist (`charinstance` has one entry in the chase). `scr_damage` outside battles now runs the Game Over when a party hero is at 0 HP (`mp_overworld_all_down`). The crash log line now also shows party, HP and `charcantarget`. Full Chapter 1 sweep: 75 of 79 pass; the rest are test artifacts (bed rooms, prison cell, class scene party).

## Vanilla check and feature tests, 2026-10-11

* **Vanilla comparison** (`tools/buildv.sh` builds `buildv/`: only the test harness, none of the multiplayer gameplay hooks; `SWEEP_BUILD=buildv tools/sweep.py <ch> --solo ...`). These crash on vanilla too, so they are the game's own: Ch3 `snow_zone_battle` 290, enc 141; Ch4 `church_claw` 150/169/170, `churchb_library_alternate` 236/238, enc 93/174/179/180; Ch5 credits rooms (`castle_rooms_susie`, `ralsei_castle_front`) 390, `room_gameover` 279, `room_krisroom` 4, `room_town_school` 100, enc 777. Not reproduced on vanilla: Ch1 `castle_town` 30, `field_boxpuzzle` 49, `forest_chase2` 150 (they crashed in two-player runs, not solo: **still to look at**, could be the mod); Ch4 `lw_noellehouse_dess` 66 (was the test starting the Light World room in the Dark World state, gone with `lightworld`); Ch5 enc 235 (debug enemy `obj_enemy_example`, only crashes with two players: it sets `myattackpriority` only in the "enemytalk" phase, which the two-player battle flow can skip; not reachable in the story).
* **New features, tested for real:** Game Over then Continue (two players, `nododge`): both reach Game Over, the client then logs "Going to Host."; downed SOUL dimmed with a DOWN label (screenshot); barrier names on clients (a third player frozen with SIGSTOP: both others show "WAITING FOR P3..."); F8 with a real key press (xdotool) goes to the host; chapter resume (host and client, via the ini): the Chapter 2 client connected to the Chapter 2 host with no flags; duplicate character resolved (client asked for Kris, became Susie); `gotohost` token.

## Sweep result after the playability batch, 2026-10-11 (`work/sweep/ch*_f`, flow.py, regress.sh)

All five chapters swept again with the new build. Everything passes except: the game's own crashes (Ch1 `room_castle_town` 30 / `room_field_boxpuzzle` 49 / `room_forest_chase2` 150, Ch3 `snow_zone_battle`, Ch4 `church_claw` and `churchb_library_alternate`, Ch5 credits rooms, `room_gameover`, `room_krisroom` 4, `room_town_school` 100; the Ch5 ones were confirmed solo), and test artifacts: `room_krisroom` (both players start in bed, bots cannot move), `room_dw_rhythm` 132, Ch1 `room_alphysclass` 1 (the class scene sets its own party, the test's differs). Flaky ones (`town_shelter` 349, `bellhall_bookroom` 242, `town_mid` 94) pass alone. Real key-press flow (file select, new game, F9, three players, Chapter 4) passes; battle sync (`regress.sh`, 2 and 3 players) passes.

## Done — playability batch, 2026-10-11

* F8 / "Go to <player>" (F9 menu) takes you to the host (host: first other player), with a fade; fixes anyone stuck in a puzzle or a room that is out of step. Warps in general fade in now.
* (Removed 2026-10-14, see report 5) Two players couldn't play the same character.
* After Game Over + Continue, clients are taken to the host once they have reloaded.
* The turn barrier names who it is waiting for on every client (host sends type 35).
* Downed players' SOUL is dimmed and labelled DOWN.
* Chapter change: the session is remembered in `multiplayer.ini` (`[resume]`); the next chapter's start within 15 minutes hosts / joins again by itself (join retries for a few minutes). "Stop hosting" / "Leave" forgets it.
* ACTs: the RNG is re-seeded at the start of each hero's action (all players), not only at phase starts.
* Test tooling: `lightworld`, `setplot:<n>`, `gotohost:<n>` tokens; sweeps start Light World rooms in the Light World; `mpcheck.py` ignores text-box flicker, doorways outside the room, door-crossing delays and freshly built rooms in the ghost check.
* Crash `obj_ch4_DCB03` (Chapter 4 Light World church) was the same world-state bug and is gone.

Not done (decided): gold as deltas (battle rewards are applied by every player locally, so adding deltas would double them; two players buying at the same instant can still overwrite each other), "skip their text" at the barrier (the barrier is what keeps the battles identical), saving for the host, host migration (clients don't know each other's addresses: needs a handover message and a forwarded port on the new host).

## Done — user test report (Chapter 4), 2026-10-08

Reported by the user after playing it themselves:

> I just tested it out myself, it's very buggy, i think more dynamic testing should be done, i started it on chapter 4, and when i got out the cutscene, i saw an NPC kris following me, despite it being kris and susie, and i had one of the clients set to susie, yet it's still controlling kris, then on the synced cutscene thing, none of it actually played. You should ensure your dynamic testing covers all this, ensure that all players are the characters they chose, and they can move independently, and there's no desync.

| Issue | Cause found | Fix |
|---|---|---|
| A client set to Susie still walked as Kris (Chapter 4). | Chapter 4 draws Kris with its own `draw_sprite_ext(..., x + tower_shake_xoffset, ...)` instead of `draw_self()`, so the sprite-swap hook never ran. That also meant your position was never sent as "visible", so nobody saw you and nothing got hidden. | Chapter 4 hook for that call (`mp_draw_mainchara(xoff)`). Swaps now also stay on while talking to people, reading signs, going through doors and during anything that only happens in your own game. Before, you briefly turned back into Kris then. |
| An NPC Kris followed the player. | The follower standing in for your own character is drawn as Kris. It was only hidden while the Kris player was visible in the same room (and with the bug above, never). | A party member any connected player plays is never drawn as an NPC follower, wherever that player is. |
| The shared cutscene didn't play. | Several separate problems: (1) the leader's first story-flag/plot changes were broadcast before the pull arrived, so the cutscene no longer triggered for the others; (2) a player still in their own cutscene dropped the pull; (3) a leader who walked from one cutscene straight into the next never sent a pull for the second; (4) cutscenes that start on entering a room didn't re-trigger for someone already in that room; (5) the pull set `plot` (possibly already advanced). | Shared-state changes are held while a possible cutscene is being classified. The pull carries the plot from before the cutscene and whether it started on room entry (re-enter the room, or `room_restart`). Pulls received during your own cutscene wait until it ends if the other cutscene is still going. Pulls from earlier in the story than you are are ignored. A leader starting another cutscene pulls again. A door handing straight over to a cutscene is detected. A cutscene that changes room early still pulls. |
| (found while testing) Spectators could get stuck, and "you can't go that way" messages pulled everyone. | Any unprompted text box counted as a cutscene. A tiny event repeated by the leader kept spectators frozen. | Pull only if a new cutscene controller appears or the plot changes within 20 frames, or if it lasts more than 4 s. Spectators are released after the leader has been walking around for 3 s. Spectators now see the leader's dialogue text. |
| (found while testing) A battle's "!" intro was taken for a cutscene, and its pull overwrote the pending battle pull. A Game Over then warped the spectator into `room_gameover` (crash). | `interact` rises before the battle objects exist. | Touching an enemy (`obj_testoverworldenemy`) is never a cutscene. A pending battle pull wins over a cutscene pull. Nobody is ever moved into Game Over or menu rooms. |
| (found while testing) Battle menu desync: one player's game ignored a press that the others' replay accepted, so the game deadlocked at the turn barrier. | The battle menu ignores presses for a few frames after the previous one. The replay can only be later, so an ignored "too early" press could be accepted remotely. | The menu owner's presses are kept at least 5 frames apart (an early press is held back, not dropped). |
| (found while testing) Battle party mismatch (Chapter 5): a pulled player fought with a different party. | Each game used its own `global.char`. | The battle pull carries the starting player's party. |
| (found while testing) Special walking sprites (`spr_kris_walk_left_church`, `spr_kris_walkd_hold`, ...) showed Kris for other characters. | The direction wasn't recognised from those names. | Direction detection understands `_walk_left`, `_walkd`, etc. for every character. |

## Testing — what now exists

* `tools/flow.py`: real game flow. N instances, real key presses (xdotool) through the file
  select, new game (name entry) or loading a save, and the F9 menu (pick a character, host,
  join), either at the file select or after starting. The bot (`mash`, `wander`) then plays.
* `tools/mpcheck.py`: checks every player's twice-a-second self-check lines (`-mptest check`).
  Each player is drawn as the character they chose in free roam. No party member played by
  someone is drawn as a follower. Every other player in the room is shown where they really
  are. The shared state hash (plot, gold, party, flags, items, HP) matches. Nobody is left
  frozen/waiting, and nobody crashed or froze. Players moved independently.
* `tools/cutscenes.sh`: scripted real story cutscenes in Chapters 2–5 (on entering a room,
  and by walking into a trigger) with the other players in a different room; checks they are
  pulled in and the cutscene plays in their game.
* `tools/regress.sh`: battle sync in every chapter (unchanged).
* Log lines are wall-clock timestamped (`run_game.sh`) so players' views can be compared.

* `tools/sweepgen.py` + `tools/sweep.py`: about 560 story scenarios (every room with story
  objects at the story points they check) and every battle encounter in Chapters 1-5, with a
  host and a joining client (`--clients 2` for three players, `--solo` to find the game's own
  crashes). All pass except the game's own crashes (listed under the crash reports).
* `tools/aiplay.py` + `tools/llm.py`: AI-driven playthrough. Each player is a vision model
  agent (model and provider from the opencode config; default `commandcode-goat`
  `deepseek/deepseek-v4.1-flash`) that looks at its screen and presses real keys; the result
  is checked by `mpcheck.py`. Includes a notes logbook, stuck/room hints and random
  unsticking. A first Chapter 4 run (new game, 2 players, 45 min) reached the church with no
  crashes or desync, but progress is slow (about 7-25 s per decision). `work/aiall.sh` plays
  every chapter in turn (not started yet). Long runs use API quota: ask before running.

* `tools/cutscenes.sh` custom scenarios (`ch2_queen`, `ch2_library`, ...) use the test tokens
  `away:<room>:<n>[:<x>:<y>]` (walk through to another room n frames after the party setup, like a player
  running ahead or being somewhere else) and `weak` (1-HP enemies). `mpcheck.py` also checks
  that players in the same room hear the same song ("music") and that no cutscene runs in a pulled battle ("scene").

Still not covered automatically: Chapter 1 new game (the vessel creation; Chapter 1 is
tested by loading a save), joining mid-cutscene, cutscenes started with Z (user report 3),
platforming sections (only "stand in the room" is tested), real play-through of whole chapters.

## Other things worth checking (my own list)

- Changing character mid-session through F9 (picking it before joining, at the file select or
  in game, is now covered by `tools/flow.py`).
- Joining while the host is in a cutscene or battle. (Joining from the file select is covered.)
- Rooms where the game hides or repositions followers. (Light World followers in Chapter 4 are covered.)
- Chapter 5 `_weird_mode` draws Kris with `draw_sprite` (not hooked: shows Kris in that mode).
- Light World Ralsei/Noelle have no Light World walk sprites; they fall back to Dark World ones.
- More `interact` cases in later chapters (save points, shops, the C menu are Z-triggered and
  local; unprompted text boxes now only pull after 4 s).

## Done — user crash reports and the Chapter 3 board, 2026-10-08

| Issue | Cause | Fix |
|---|---|---|
| Crash: `obj_mainchara` Create, "Unable to find any instance for object obj_markerC" (Chapter 1). | The mod moves players between rooms with `interact = 3` (like a door) but kept the last door's entrance number, so the game looked for that door's entry marker in a room that doesn't have it. | `mp_warp` clears `global.entrance`; the mod places the player itself. |
| Crash: `obj_ch3_gameshow` Step, "Unable to find any instance for object index 0" (Chapter 3 board). | A player who only watched a cutscene was moved to where it ended (the board) before receiving the story changes from it (Susie/Ralsei joining the party), so their followers didn't exist. | The leader sends all its story changes before "cutscene ended"; spectators apply them before being moved. |
| Chapter 3 board game didn't work in multiplayer. | The board is drawn at a fixed place while the board scrolls underneath (the `BOARD_Tiles` layer moves); the mod only knew about walking characters, and treated the couch party as walking characters. | Board mode (`gml/ch3/scr_mp_board`): everyone plays their own copy of the board, like walking around. Your piece (Kris's) is drawn as your character, pieces other players play are hidden and shown as their name-tagged ghost when on the same board screen (positions sent relative to the whole board). The couch shows the real party. Board events never pull anyone; real battles still do. Joining someone on the board only changes room. |
| Crashes were hard to report. | | Unhandled errors are written to `multiplayer_crash.txt` (next to the saves, with chapter, room, plot, sync state and stack) and the log (`[MPCRASH]`, which the tests check). |
| (sweep) Crash: `obj_floorshadow` Draw, "non-existing sprite" (Chapter 4 ripple puzzle). | A pulled player was put on the cutscene's trigger spot right at Room Start; the cutscene began on frame one, before the new party followers had sprites, and copied empty sprites into its actors. | After moving to another room the mod waits 4 frames (like a door arrival) before stepping onto the spot; Chapter 4 shadows also skip a missing sprite. |
| (sweep) Crash: `obj_ch5_DW10` (Ralsei missing), Chapter 5. | A player busy in their own cutscene joined the other's afterwards without first applying the shared state that arrived meanwhile (party members). | Pulls apply queued shared state first, and carry the leader's party from just before the cutscene; a changed party re-enters the room so followers exist. |
| (sweep) Crash: end credits rooms (Chapter 5). | Each credits room counted as a new cutscene; others were pulled into credits rooms that need the credits' own objects. | No pulls or cutscene-end moves while the credits play. |
| (sweep) Story state could end up swapped between two players (plot, party). | Two players finishing cutscenes at the same time each applied the other's in-flight change. | The host's copy is the shared one: it echoes every change it applies from a client (including ones it queued while busy) to everyone. |
| (sweep) Text boxes that pop up by themselves ("you can't go that way") pulled everyone and could keep them frozen. | Any unprompted `interact` lasting 4 s counted as a cutscene. | A cutscene must do something cutscene-like (new cutscene controller, story progress, new actors, player hidden or moved by the game, party stops following). Spectators are released when the leader is walking around again. |
| (sweep) A pulled player sometimes re-watched a cutscene they had just played, or was put off-screen. | Arrived while the other's copy was still running / position taken on the frame the cutscene moved the player away. | Pulls for a room+story point you just played are ignored; the start position is taken from two frames earlier. |

| (sweep) 3rd player joining during a battle got no turns. | Only the first two players got the battle pull. | The host sends a battle pull to anyone joining while a battle runs. |
| (sweep) Joiner stood outside the doorway; no battle started. | Warp used the draw position +4. | Players send their real position; joiners are warped there. |
| (sweep) Battle menu deadlock / HP desync (Ch 4 enc 151, Ch 5 enc 222). | Presses too close together, input at the turn barrier, stray enemy-owned hits. | 5-frame press spacing, input blocked at the barrier, HP reports tracked (`mp_rhp_known`). |
| Game's own battle crashes (also solo): Ch 3 enc 141, Ch 4 enc 93/174/179/180, Ch 5 enc 235/777. | Missing enemy variables / debug encounters. | None needed. |

### Automated story sweep (tools/sweepgen.py, tools/sweep.py)

Every room with story objects is visited at each story point (`plot`) those objects check:
the host starts there, a client joins from elsewhere and is moved in by the mod, bots play,
`mpcheck.py` checks everything (crashes, characters, followers, ghosts, shared state, sync).
`--battles` does the same for every encounter (3+ turns, battle state compared per turn).
Crashes that also happen single-player (`--solo`) are the game's own / from teleporting
into unreachable rooms, not multiplayer:

* Chapter 3 `room_dw_snow_zone_battle` (plot 290), Chapter 4 `room_dw_church_claw` (its door
  leads to a room that doesn't exist), `room_dw_churchb_library_alternate`, Noelle's house
  "home alone" sequence entered mid-way, Chapter 5 credits rooms entered directly, and the
  Chapter 5 opening in Kris's room with a 3-person test party.

Known, harmless: per-player statistics stored as story flags (Chapter 5 "slashes" count)
keep the last writer's value instead of adding up.

## Priority 1 — quick wins that make things feel right

| Issue | Fix | Effort |
|---|---|---|
| Waiting on slow readers: a player can sit at the turn barrier for a while, and only the host can see who they're waiting on. | Show exactly who everyone is waiting on, for clients too. After ~20 s, offer "Skip their text" to the waiting player. | S |
| Downed players' SOUL still appears and dodges, but nothing happens when hit — feels broken. | Draw it greyed out with a "DOWN" label, or make it a ghost SOUL that can still graze for TP. | S |
| Teleport after watching a cutscene: players who only watched get dropped at the leader's final position abruptly. | Fade out/in around the warp, like a door transition. | S |
| Moving to the next chapter disconnects everyone; the session has to be re-hosted. | Save session details (host address, character) when a chapter ends; the next chapter auto-reconnects on start. | S |
| Game Over: after Continue, each player reloads their own save and can end up in different rooms. | After Continue, pull everyone to the host's position once the host has reloaded. | S |
| Same character twice: the second player silently becomes a battle spectator. | Block picking a character someone else already has in the F9 menu (sharing by alternating turns could come later, M). | S |
| Puzzles and set pieces (Queen's mansion acid, chase sequences, timed puzzles) run separately per player; one player solving it can change the room under another and leave them stuck. | "Teleport to host" hotkey: warps you to the host's room and position (with a fade). Fixes stuck players anywhere, not just in puzzles. | S |
| Random ACT outcomes can briefly differ (some ACTs use randomness after locally-timed text). | Re-seed the RNG right before each ACT resolves, not just at phase starts. | S |

## Priority 2 — protect progress

| Issue | Fix | Effort |
|---|---|---|
| Shop money: gold syncs as "last total wins", so simultaneous purchases can overwrite each other. | Sync gold as changes ("−50") instead of totals; have the host assign item slots so two players can't fill the same one. | M |
| Save points: each player saves their own file, so a client's save goes stale. | Make the host's save the shared one: when a client saves, the host saves too. Joining clients already take the host's state. | S |
| Host leaving ends the session (no relay server, by choice). | Offer the next player "Become host?". If they accept, they start hosting and everyone reconnects to them automatically. If their port isn't forwarded, show a clear message ("P2 can't be reached — they need to forward UDP 26510"). | M |

## Priority 3 — special content

| Issue | Fix | Effort |
|---|---|---|
| Special battle styles (Spamton NEO, Berdly/Queen, Chapter 4/5 gimmick fights) likely only partly sync. | Detect special battles and fall back to "one player drives the battle, everyone else spectates and dodges". Later, hand-sync individual fights people care about. | S–M (fallback); L per fight |

## Priority 4 — cosmetic

| Issue | Fix | Effort |
|---|---|---|
| Party menu (C) always shows the real party (Kris first), not your chosen character. | Keep the menu accurate; add a small "You: Susie" label so it doesn't look wrong. | S |
| Light World: characters without Light World walk sprites (e.g. Ralsei) fall back to showing as Kris. | Better fallback, e.g. a Light World variant if one exists, otherwise the Dark World sprite. | S |

## Untested / low priority

| Issue | Notes |
|---|---|
| Snowgrave route (Chapter 2) | Untested. Branching routes are low priority. Relies on Noelle-specific battle flow and flags, so expect oddities if players disagree. Possible later fix: route choices follow whoever plays Noelle (or the host). |

## Out of scope for now

- Relay server (would remove the need for port forwarding, but needs something hosted 24/7).
