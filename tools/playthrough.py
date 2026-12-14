#!/usr/bin/env python3
"""Playthrough route bot runner: plays a chapter with the route bot (scr_mp_route.gml) and checks
the run for bugs. See PLAYTHROUGH.md.

The host plays tools/routes/chN.yaml (compiled to mp_route.json in the save folder). Clients either
follow the host or run a scenario. While it runs, each game's log is watched; afterwards a report
(report.md / report.json) lists rooms reached, story progress, battles and issues with times,
screenshots and log excerpts.

Usage: playthrough.py <chapter> [options]
  --mode solo|host|follow|both     solo: one game, no multiplayer. host: host only (hosting).
                                   follow: clients stay with the host. both: clients play the route too.
  --clients N                      number of clients (1-2; RAM!)
  --scenario NAME                  client scenario (see SCENARIOS)
  --secs S                         stop after S seconds (default 3600)
  --from LEG                       start at that leg (uses the leg's `start`, or --start)
  --start "room:plot[:party]"      start room/plot (party: full|solo|duo|kr|susie|light|lightsolo)
  --inv                            invulnerable test mode (the SOUL takes no damage)
  --fast FPS                       game speed (solo route authoring only)
  --netem "delay 250ms loss 5%"    bad network on loopback (needs sudo tc)
  --out DIR                        output (default work/play/<chapter>_<mode>_<scenario>)
  --softlock S                     no progress for S seconds = softlock (default 240); stop after 2x
"""
import argparse, json, os, re, shutil, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PREFIX = os.environ.get("WINEPREFIX") or os.path.join(ROOT, "work/wine")
SAVEDIR = os.path.join(PREFIX, "drive_c/users/ai/AppData/Local/DELTARUNE")
PORT = 26510

# Client scenarios: extra client tokens, and harness actions (time in seconds -> action).
SCENARIOS = {
    "follow": {"tokens": "follow", "doc": "clients walk after the host (door graph), F8 when lost"},
    "both": {"tokens": "route", "doc": "clients play the same route themselves"},
    "lag": {"tokens": "follow,routelag:2700", "doc": "the client does nothing for the first 90 s, then follows"},
    "idle": {"tokens": "", "doc": "the client never moves (only gets pulled into scenes/battles)"},
    "wander": {"tokens": "wander,mash", "doc": "the client wanders around randomly (separate route)"},
    "idlefor": {"tokens": "follow,idlefor:900:9000", "doc": "client follows, idles from 30 s to 5 min, then follows again"},
    "rejoin": {"tokens": "follow", "actions": {"300": "kill1", "330": "start1", "900": "kill1", "960": "start1"},
               "doc": "client 1 disconnects (killed) at 5 min, rejoins 30 s later; again at 15/16 min"},
}

PARTY = {"full": "party", "solo": "party,solo", "duo": "party,duo", "kr": "party,kr", "susie": "party,susie",
         "light": "party,lightworld", "lightsolo": "party,solo,lightworld"}


def sh(cmd, **kw):
    return subprocess.run(cmd, **kw)


def a_port(a):
    return PORT + (a.disp - 91)


class Game:
    def __init__(self, idx, a, tokens, out, join):
        self.idx, self.a, self.tokens, self.out, self.join = idx, a, tokens, out, join
        self.disp = a.disp + idx
        self.name = "host" if idx == 0 else "client%d" % idx
        self.log = os.path.join(out, self.name + ".log")
        self.proc = None
        self.starts = 0

    def start(self):
        # (dspN: an unused test token that names this game's display, so kill() only hits this game)
        args = ["-mptest", self.tokens + ",dsp%d" % self.disp]
        if self.idx == 0:
            if self.a.mode != "solo":
                args = ["-mphost", "-mpname", "Host", "-mpchar", "1", "-mpport", str(a_port(self.a))] + args
        else:
            args = ["-mpjoin", "127.0.0.1:%d" % a_port(self.a), "-mpname", "P%d" % (self.idx + 1), "-mpchar", str(self.idx + 1)] + args
        mode = "a" if self.starts else "w"
        self.starts += 1
        self.proc = subprocess.Popen([os.path.join(ROOT, "tools/run_game.sh"), str(self.disp), os.path.join(ROOT, "build/game"),
                                      str(self.a.chapter)] + args, stdout=open(self.log, mode), stderr=subprocess.STDOUT,
                                     env=dict(os.environ, WINEPREFIX=PREFIX))  # the prefix the route file went to

    def kill(self):
        # Only this game: its command line names its display's Xvfb? No - match its log-less args.
        pat = "DELTARUNE.exe.*,dsp%d" % self.disp
        sh(["pkill", "-f", pat])
        if self.proc:
            try:
                self.proc.wait(10)
            except subprocess.TimeoutExpired:
                sh(["pkill", "-9", "-f", pat])

    def shot(self, tag):
        p = os.path.join(self.out, "shots", "%s_%s.png" % (tag, self.name))
        os.makedirs(os.path.dirname(p), exist_ok=True)
        sh(["scrot", "-o", p], env=dict(os.environ, DISPLAY=":%d" % self.disp), capture_output=True)
        return os.path.relpath(p, self.out)


class Tail:
    """New lines of a growing log since the last call."""
    def __init__(self, path):
        self.path, self.pos, self.buf = path, 0, ""

    def new(self):
        try:
            with open(self.path, errors="ignore") as f:
                f.seek(self.pos)
                data = f.read()
                self.pos = f.tell()
        except FileNotFoundError:
            return []
        data = self.buf + data
        parts = data.split("\n")
        self.buf = parts.pop()
        res = []
        for l in parts:
            if l.startswith("@"):
                l = l.partition(" ")[2]
            res.append(l)
        return res


def lines(path):
    try:
        with open(path, errors="ignore") as f:
            for l in f:
                ts = None
                if l.startswith("@"):
                    t, _, l = l.partition(" ")
                    try:
                        ts = float(t[1:])
                    except ValueError:
                        pass
                yield ts, l.rstrip("\n")
    except FileNotFoundError:
        return


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("chapter", type=int)
    ap.add_argument("--mode", default="solo", choices=["solo", "host", "follow", "both"])
    ap.add_argument("--clients", type=int, default=1)
    ap.add_argument("--scenario", default="")
    ap.add_argument("--secs", type=int, default=3600)
    ap.add_argument("--from", dest="leg", default="")
    ap.add_argument("--start", default="")
    ap.add_argument("--inv", action="store_true")
    ap.add_argument("--fast", type=int, default=0)
    ap.add_argument("--netem", default="")
    ap.add_argument("--out", default="")
    ap.add_argument("--softlock", type=int, default=240)
    ap.add_argument("--extra", default="", help="extra host tokens")
    ap.add_argument("--cextra", default="", help="extra client tokens")
    ap.add_argument("--nobuild", action="store_true")
    ap.add_argument("--disp", type=int, default=91, help="first X display (host); clients use the next ones; the port moves along")
    ap.add_argument("--shots", type=int, default=300, help="overview screenshot every N seconds (default 300)")
    a = ap.parse_args()
    ch = a.chapter
    if a.mode in ("solo", "host"):
        a.clients = 0
    scen = a.scenario or ("both" if a.mode == "both" else "follow")
    if a.mode == "both":
        scen = "both"
    tag = "%d_%s%s" % (ch, a.mode, "" if a.mode in ("solo", "host") else "_" + scen)
    out = a.out or os.path.join(ROOT, "work/play", tag)
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)

    # Route: compile, put in the save folder.
    if not os.path.exists(os.path.join(ROOT, "work/rooms/ch%d.json" % ch)):
        os.makedirs(os.path.join(ROOT, "work/rooms"), exist_ok=True)
        sh([os.path.join(ROOT, "patcher/bin/out/drm-patcher"), "--dump-rooms", os.path.join(ROOT, "DELTARUNE/chapter%d_windows/data.win" % ch),
            os.path.join(ROOT, "work/rooms/ch%d.json" % ch)], check=True)
    sh([sys.executable, os.path.join(ROOT, "tools/routes/compile.py"), str(ch), os.path.join(out, "mp_route.json")], check=True)
    os.makedirs(SAVEDIR, exist_ok=True)
    shutil.copy(os.path.join(out, "mp_route.json"), os.path.join(SAVEDIR, "mp_route.json"))
    for f in ("multiplayer.ini", "multiplayer_crash.txt"):
        try:
            os.remove(os.path.join(SAVEDIR, f))
        except FileNotFoundError:
            pass
    if not a.nobuild:
        sh([os.path.join(ROOT, "tools/build.sh"), str(ch)], check=True)
    sh([os.path.join(ROOT, "tools/mkgamedir.sh"), os.path.join(ROOT, "build/game"), str(ch), os.path.join(ROOT, "build/ch%d.win" % ch)], check=True)

    # Start point.
    route = json.load(open(os.path.join(out, "mp_route.json")))
    start = a.start
    if a.leg:
        for L in route["legs"]:
            if L["id"] == a.leg and "start" in L and not start:
                start = L["start"]
    if not start:
        start = route.get("start", "")
    st = ""
    if start:
        p = start.split(":")
        st = PARTY.get(p[2] if len(p) > 2 else "full") + ",room:%s,plot:%s" % (p[0], p[1])
        if len(p) > 3:
            st += ",pos:%s:%s" % (p[3], p[4])
    common = "log,check,watchplot" + (",inv" if a.inv else "") + (",fast:%d" % a.fast if a.fast else "")
    ht = ",".join(x for x in ["route", st, common, ("routefrom:" + a.leg) if a.leg else "", a.extra] if x)
    sc = SCENARIOS[scen]
    ct = ",".join(x for x in [sc["tokens"], st, common, ("routefrom:" + a.leg) if a.leg and scen == "both" else "", a.cextra] if x)
    meta = {"chapter": ch, "mode": a.mode, "scenario": scen, "clients": a.clients, "host_tokens": ht, "client_tokens": ct,
            "inv": a.inv, "netem": a.netem, "from": a.leg, "start_time": time.time()}
    json.dump(meta, open(os.path.join(out, "meta.json"), "w"), indent=1)
    print("[play] %s: host %s | clients %s" % (tag, ht, ct if a.clients else "-"), flush=True)

    games = [Game(0, a, ht, out, False)]
    for i in range(1, a.clients + 1):
        games.append(Game(i, a, ct, out, True))
    # (only games left over on our displays: other tests may run on other displays)
    for g in games:
        sh(["pkill", "-f", "DELTARUNE.exe.*,dsp%d" % g.disp])
    time.sleep(1)
    if a.netem:
        sh(["sudo", "-n", "/sbin/tc", "qdisc", "add", "dev", "lo", "root", "netem"] + a.netem.split(), check=True)
    t0 = time.time()
    try:
        games[0].start()
        time.sleep(4)
        for g in games[1:]:
            g.start()
            time.sleep(1)
        watch(a, games, out, t0, sc)
    finally:
        for g in games:
            g.shot("end")
        for g in games:
            g.kill()
        if a.netem:
            sh(["sudo", "-n", "/sbin/tc", "qdisc", "del", "dev", "lo", "root"])
    rep = subprocess.run([sys.executable, os.path.join(ROOT, "tools/playreport.py"), out], capture_output=True, text=True)
    print(rep.stdout[-3000:], rep.stderr[-2000:], flush=True)


def watch(a, games, out, t0, sc):
    """Live: stop at the end of the route, a crash, or a long softlock; screenshot stalls."""
    acts = dict(sc.get("actions", {}))
    shots = 0
    last_prog = {g.name: time.time() for g in games}
    seen = {g.name: set() for g in games}
    last_ev = {}
    tails = {g.name: Tail(g.log) for g in games}
    crashed = False
    ended = False
    stalled_shot = {}
    while time.time() - t0 < a.secs:
        time.sleep(3)
        now = time.time()
        el = int(now - t0)
        for k in sorted(acts, key=int):
            if el >= int(k):
                act = acts.pop(k)
                i = int(act[-1])
                if i < len(games):
                    print("[play] %ds: %s" % (el, act), flush=True)
                    with open(os.path.join(out, "events.txt"), "a") as ev:
                        ev.write("%.3f %s\n" % (now, act))
                    (games[i].kill if act.startswith("kill") else games[i].start)()
        for g in games:
            for l in tails[g.name].new():
                if l.startswith("[ROUTE]") and " enter" in l:
                    # a room not seen since the last story step (a door loop is no progress)
                    rm = re.search(r"room=(\S+) plot=(\S+)", l)
                    if rm and rm.groups() not in seen[g.name]:
                        seen[g.name].add(rm.groups())
                        last_prog[g.name] = now
                elif l.startswith("[ROUTE]") and (" plot " in l or "battle " in l or " leg " in l):
                    last_prog[g.name] = now
                if l.startswith("[MPLOG] turn="):
                    last_prog[g.name] = now
                # a story event's state changing ([watch] obj:con list) is progress too (long cutscenes)
                if "[watch]" in l:
                    ev = l.split("flag500=", 1)[-1].split(" ", 1)[-1] if " obj_" in l else ""
                    if ev and ev != last_ev.get(g.name):
                        last_ev[g.name] = ev
                        last_prog[g.name] = now
                if "ROUTE END" in l and g.idx == 0:
                    ended = True
                if "[MPCRASH]" in l:
                    print("[play] %s crashed: %s" % (g.name, l[:300]), flush=True)
                    g.shot("crash_%d" % el)
                    crashed = crashed or g.idx == 0
                if " idle " in l and l.startswith("[ROUTE]"):
                    g.shot("idle_%d" % el)
            stall = now - last_prog[g.name]
            if stall > a.softlock and stalled_shot.get(g.name, 0) < last_prog[g.name]:
                stalled_shot[g.name] = now
                g.shot("stall_%d" % el)
                print("[play] %s: no progress for %ds" % (g.name, stall), flush=True)
        # Periodic overview screenshots.
        if el // a.shots > shots:
            shots = el // a.shots
            for g in games:
                g.shot("t%04d" % el)
        if ended:
            print("[play] route finished after %ds" % el, flush=True)
            time.sleep(20)
            return
        if now - last_prog["host"] > 2 * a.softlock:
            print("[play] host softlocked for %ds: stopping" % (now - last_prog["host"]), flush=True)
            return
        if crashed:
            time.sleep(5)
            return


if __name__ == "__main__":
    main()
