#!/usr/bin/env python3
"""Checks a boss-fight test run (tools/bossonce.sh, tools/kround.sh): every story battle happens
exactly once in every player's game (GitHub issues #1 and #2).

Reads host.log / client*.log (needs the `log` and `watchplot` test tokens) and checks:
  once     no player starts the same encounter twice (BATTLE-START lines per encounter)
  everyone every story battle that started (ENCOUNTER ... story=1) was fought by every player
  crash    nobody crashed ([MPCRASH]); a crash on the Game Over screen of a test install without
           save files means the bots lost: INCONCLUSIVE, not a pass
  plot     everyone ends at the same story progress (and at least --plot N if given)
  scene    no cutscene ran inside a battle someone was pulled into (SCENE-IN-BATTLE)

Usage: bosscheck.py <dir> [--plot N] [--min-battles N]   exit 0 = PASS, 1 = FAIL, 2 = INCONCLUSIVE
"""
import collections, glob, os, re, sys


def main():
    d = sys.argv[1]
    want_plot = int(sys.argv[sys.argv.index("--plot") + 1]) if "--plot" in sys.argv else None
    min_battles = int(sys.argv[sys.argv.index("--min-battles") + 1]) if "--min-battles" in sys.argv else 1
    logs = [os.path.join(d, "host.log")] + sorted(glob.glob(os.path.join(d, "client*.log")))
    fails, notes = [], []
    inconclusive = False
    story_encs = set()
    per = {}
    for path in logs:
        name = os.path.basename(path)[:-4]
        starts = collections.Counter()
        blocked, crash, plot = [], [], None
        scene = False
        for line in open(path, errors="ignore"):
            if line.startswith("@"):
                line = line.split(" ", 1)[1] if " " in line else line
            m = re.search(r"BATTLE-START enc=(-?\d+)", line)
            if m:
                starts[int(m.group(1))] += 1
            m = re.search(r"ENCOUNTER enc=(-?\d+) by (\S+) story=1", line)
            if m:
                story_encs.add(int(m.group(1)))
            if "BATTLE-BLOCKED" in line:
                blocked.append(line.split("] ", 1)[-1].strip())
            if "[MPCRASH]" in line:
                crash.append(line.split("[MPCRASH]", 1)[1].strip()[:400])
            if "SCENE-IN-BATTLE" in line:
                scene = True
            m = re.search(r"\[watch\] (\S+) plot=(\d+)", line)
            if m:
                plot = (m.group(1), int(m.group(2)))
        per[name] = dict(starts=starts, blocked=blocked, crash=crash, plot=plot, scene=scene)
        summary = ", ".join(f"enc {e} x{n}" for e, n in sorted(starts.items())) or "no battle"
        notes.append(f"  {name}: {summary}; blocked {len(blocked)}; end {plot[0] + ' plot ' + str(plot[1]) if plot else '?'}")
        for b in blocked:
            notes.append(f"      {b}")
        for e, n in starts.items():
            if n > 1:
                fails.append(f"once: {name} started encounter {e} {n} times")
        for c in crash:
            if "room_gameover" in c and "not opened for reading" in c:
                inconclusive = True
                notes.append(f"      Game Over (bots lost; no save file to continue from): {c[:100]}")
            else:
                fails.append(f"crash: {name}: {c[:220]}")
        if scene:
            fails.append(f"scene: {name}: a cutscene ran inside a pulled battle")
    total = sum(sum(p["starts"].values()) for p in per.values())
    for e in sorted(story_encs):
        missing = [n for n, p in per.items() if p["starts"][e] == 0]
        if missing:
            fails.append(f"everyone: story encounter {e} never started for {', '.join(missing)}")
    if max((sum(p["starts"].values()) for p in per.values()), default=0) < min_battles:
        inconclusive = True
        notes.append(f"  (fewer than {min_battles} battle(s): the scene did not reach its fight)")
    plots = {n: p["plot"][1] for n, p in per.items() if p["plot"]}
    if len(set(plots.values())) > 1:
        fails.append("plot: players end at different story points: " + ", ".join(f"{n}={v}" for n, v in plots.items()))
    if want_plot is not None and plots and min(plots.values()) < want_plot:
        if inconclusive:
            notes.append(f"  (story did not reach plot {want_plot})")
        else:
            fails.append(f"plot: expected at least {want_plot}, got " + ", ".join(f"{n}={v}" for n, v in plots.items()))
    status = "FAIL" if fails else ("INCONCLUSIVE" if inconclusive else "PASS")
    print(f"{status} ({total} battle starts in {len(per)} games, story encounters {sorted(story_encs) or '-'})")
    for f in fails:
        print("  FAIL " + f)
    print("\n".join(notes))
    sys.exit(1 if fails else (2 if inconclusive else 0))


if __name__ == "__main__":
    main()
