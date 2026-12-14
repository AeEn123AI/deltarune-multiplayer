#!/usr/bin/env python3
"""Report for a playthrough run (tools/playthrough.py): <out>/report.md and report.json.

Per player: rooms reached (in order), story progress, battles, route legs, how far the route got.
Issues (with time since the start, the player, a screenshot if one was taken near it, and a log excerpt):
  crash        [MPCRASH] (the mod's crash handler: exception text, room, plot)
  battle-alone a client in a battle the host (free, or stuck in a scene) never joined
  desync-end   the players' story progress differs at the end of the run
  room-loop    the player keeps going back and forth between two rooms (door loop)
  softlock     no progress (room/plot/leg/battle turn) for --softlock seconds ("[ROUTE] ... idle");
               a client watching the host's scene (state 3/4) only after --softlock seconds
  battle-twice the same story encounter started more than once in one game (BATTLE-START), or a
               battle started again in the same room after it was won
  stuck-battle a client still in a battle 30 s after the host's battle ended (pulled battle not left)
  desync       shared story state differs between players for > 20 s while all are free (MPCHK hashes)
  room-apart   (follow scenario) a client in another room than the host for > 120 s while both are free
  noclip-warp  the route bot had to walk through walls / warp (route problem, not a mod bug)
  route-gap    no route leg for the room/plot the host is in
Usage: playreport.py <out dir> [--softlock 240]
"""
import json, os, re, sys
from collections import defaultdict

KEYS = ("plot", "gold", "party", "hfl", "hit", "hhp")


def read(path):
    out = []
    try:
        for l in open(path, errors="ignore"):
            ts = None
            if l.startswith("@"):
                t, _, l = l.partition(" ")
                try:
                    ts = float(t[1:])
                except ValueError:
                    pass
            out.append((ts, l.rstrip("\n")))
    except FileNotFoundError:
        pass
    # Fill missing timestamps with the previous one.
    last = None
    res = []
    for ts, l in out:
        if ts is None:
            ts = last
        last = ts
        res.append((ts, l))
    return res


def excerpt(log, i, n=12):
    lo = max(0, i - n)
    return "\n".join(l[:400] for _, l in log[lo:i + 4])


def kv(line):
    return dict(re.findall(r"(\w+)=(\S*)", line))


def main():
    out = sys.argv[1]
    softlock = 240
    if "--softlock" in sys.argv:
        softlock = int(sys.argv[sys.argv.index("--softlock") + 1])
    meta = json.load(open(os.path.join(out, "meta.json")))
    t0 = meta["start_time"]
    names = ["host"] + ["client%d" % i for i in range(1, meta.get("clients", 0) + 1)]
    logs = {n: read(os.path.join(out, n + ".log")) for n in names}
    shots = sorted(os.listdir(os.path.join(out, "shots"))) if os.path.isdir(os.path.join(out, "shots")) else []
    issues = []
    players = {}

    def shot_near(name, ts):
        best = None
        for s in shots:
            m = re.match(r"\w+?_(\d+)_%s\.png$" % name, s) or re.match(r"t(\d+)_%s\.png$" % name, s)
            if m:
                dt = abs(int(m.group(1)) - (ts - t0))
                if dt < 120 and (best is None or dt < best[0]):
                    best = (dt, s)
        return "shots/" + best[1] if best else None

    def issue(kind, name, ts, text, i=None):
        e = {"kind": kind, "player": name, "t": round((ts or t0) - t0), "text": text[:500]}
        if i is not None:
            ex = os.path.join(out, "excerpts")
            os.makedirs(ex, exist_ok=True)
            p = os.path.join(ex, "%s_%s_%d.txt" % (kind, name, e["t"]))
            open(p, "w").write(excerpt(logs[name], i))
            e["log"] = os.path.relpath(p, out)
        s = shot_near(name, ts or t0)
        if s:
            e["shot"] = s
        issues.append(e)

    chk = {}
    for name, log in logs.items():
        rooms, plots, battles, legs = [], [], [], []
        bstarts = defaultdict(list)
        won = {}
        ended = False
        last_route = ""
        recent, looping = [], False
        chk[name] = []
        for i, (ts, l) in enumerate(log):
            if l.startswith("[ROUTE]"):
                d = kv(l)
                last_route = l
                if l.endswith(" enter"):
                    # door loop: 10 room changes between at most 2 rooms, story not moving
                    recent.append((d.get("room"), d.get("plot")))
                    tail = recent[-10:]
                    if len(tail) == 10 and len({r for r, _ in tail}) <= 2 and len({p for _, p in tail}) == 1 and not looping:
                        looping = True
                        issue("room-loop", name, ts, "going back and forth between %s at plot %s" % (" and ".join(sorted({r for r, _ in tail})), tail[-1][1]), i)
                    elif len({r for r, _ in tail}) > 2:
                        looping = False
                    if not rooms or rooms[-1][1] != d.get("room"):
                        rooms.append((round(ts - t0) if ts else 0, d.get("room"), d.get("plot")))
                m = re.search(r" plot (-?\d+) -> (-?\d+)", l)
                if m:
                    plots.append((round(ts - t0) if ts else 0, int(m.group(2))))
                    if int(m.group(2)) < int(m.group(1)) and int(m.group(1)) != -999:
                        issue("plot-back", name, ts, l, i)
                if " leg " in l and "->" in l:
                    legs.append(l.split(" leg ", 1)[1].split(" ->")[0])
                if "ROUTE END" in l:
                    ended = True
                if " idle " in l:
                    # a client watching / waiting for the host's scene (state 3/4) idles by design:
                    # only a softlock once it has waited --softlock seconds
                    m2 = re.search(r" idle (\d+)s", l)
                    if name != "host" and d.get("sst") in ("3", "4") and m2 and int(m2.group(1)) < softlock:
                        pass
                    else:
                        issue("softlock", name, ts, l, i)
                if "noclip" in l or "warping" in l:
                    issue("noclip-warp", name, ts, l, i)
                if "no leg for this room" in l and name == "host":
                    issue("route-gap", name, ts, l, i)
            if "BATTLE-START" in l:
                d = kv(l)
                key = d.get("enc", "?")
                bstarts[key].append(ts)
                battles.append((round(ts - t0) if ts else 0, key, d.get("room", "")))
                if d.get("special", "0") != "0" and len(bstarts[key]) > 1:
                    issue("battle-twice", name, ts, "encounter %s started %d times: %s" % (key, len(bstarts[key]), l), i)
            if "[MPCRASH]" in l:
                issue("crash", name, ts, l.split("[MPCRASH]", 1)[1].strip(), i)
            if l.startswith("[MPCHK] t="):
                d = kv(l)
                chk[name].append((ts, d))
        players[name] = {"rooms": rooms, "nrooms": len({r[1] for r in rooms}), "plots": plots, "battles": battles,
                         "legs": legs, "route_end": ended, "last": last_route[:300],
                         "final_plot": plots[-1][1] if plots else None}

    # Desync: shared state hash differs for > 20 s while all players are free (same second buckets).
    if len(names) > 1:
        buckets = defaultdict(dict)
        for name in names:
            for ts, d in chk[name]:
                if ts:
                    buckets[int(ts) // 2][name] = d
        bad_since = None
        reported = 0
        apart_since = defaultdict(lambda: None)
        for b in sorted(buckets):
            row = buckets[b]
            if len(row) < len(names):
                continue
            free = all(d.get("sst") == "0" and d.get("ia") == "0" and d.get("bat") == "0" for d in row.values())
            diff = [k for k in KEYS if len({d.get(k) for d in row.values()}) > 1]
            if free and diff:
                bad_since = bad_since or b
                if (b - bad_since) * 2 > 20 and reported < 5 and (b * 2 - reported_t if reported else 999) > 120:
                    reported += 1
                    reported_t = b * 2
                    issue("desync", "all", b * 2, "differs for %ds: %s | %s" % ((b - bad_since) * 2, ",".join(diff),
                          " / ".join("%s %s" % (n, " ".join("%s=%s" % (k, row[n].get(k)) for k in diff + ["room"])) for n in names)))
            else:
                bad_since = None
            if meta.get("scenario") == "follow":
                h = row["host"]
                for n in names[1:]:
                    c = row[n]
                    both_free = h.get("sst") == "0" and c.get("sst") == "0" and h.get("bat") == "0" and c.get("bat") == "0"
                    if both_free and h.get("room") != c.get("room"):
                        apart_since[n] = apart_since[n] or b
                        if (b - apart_since[n]) * 2 == 120:
                            issue("room-apart", n, b * 2, "%s in %s, host in %s for 120 s" % (n, c.get("room"), h.get("room")))
                    else:
                        apart_since[n] = None
        # Stuck in battle: client battle flag long after the host left battle.
        for n in names[1:]:
            hb = [(ts, d.get("bat"), d) for ts, d in chk["host"]]
            host_fought = False
            cb = [(ts, d.get("bat")) for ts, d in chk[n]]
            j = 0
            host_free_since = None
            last_rep = 0
            c_since = None  # this player's current battle started at
            for ts, bat in cb:
                c_since = (c_since or ts) if bat != "0" else None
                while j + 1 < len(hb) and hb[j + 1][0] <= ts:
                    j += 1
                if not hb:
                    break
                hfree = hb[j][1] == "0"
                if hfree:
                    host_free_since = host_free_since or hb[j][0]
                else:
                    host_free_since = None
                if not hfree:
                    host_fought = True
                # (from the later of: the host leaving battle, this player's battle starting; a pull
                # arrives a moment after the puller's battle started)
                free_for = ts - max(host_free_since, c_since) if host_free_since and c_since else 0
                if bat != "0" and free_for > 30 and ts - last_rep > 300:
                    last_rep = ts
                    if host_fought:
                        issue("stuck-battle", n, ts, "%s still in a battle %ds after the host's ended" % (n, free_for))
                    else:
                        # (the host was never pulled into this player's battle)
                        issue("battle-alone", n, ts, "%s in a battle that the host (in %s, sst=%s ia=%s) never joined" % (
                            n, hb[j][2].get("room"), hb[j][2].get("sst"), hb[j][2].get("ia")))

    # Final state comparison.
    final = {}
    for name in names:
        if chk[name]:
            d = chk[name][-1][1]
            final[name] = {k: d.get(k) for k in KEYS + ("room",)}
    # At the end, everyone should be at the same story point.
    if len(final) > 1 and len({f.get("plot") for f in final.values()}) > 1:
        last_ts = max(chk[n][-1][0] or 0 for n in final)
        issue("desync-end", "all", last_ts, "story differs at the end: " + ", ".join("%s plot=%s room=%s" % (n, f.get("plot"), f.get("room")) for n, f in final.items()))
    rep = {"meta": meta, "players": players, "issues": sorted(issues, key=lambda e: e["t"]), "final": final}
    json.dump(rep, open(os.path.join(out, "report.json"), "w"), indent=1)
    md = ["# Playthrough report: chapter %d, %s%s" % (meta["chapter"], meta["mode"], (", " + meta["scenario"]) if meta["clients"] else ""),
          "", "host tokens: `%s`" % meta["host_tokens"]]
    if meta["clients"]:
        md.append("client tokens (%d clients): `%s`" % (meta["clients"], meta["client_tokens"]))
    if meta.get("netem"):
        md.append("network: %s" % meta["netem"])
    md.append("")
    for name in names:
        p = players[name]
        md.append("## %s: %d rooms, final plot %s, %d battles, route end: %s" % (name, p["nrooms"], p["final_plot"], len(p["battles"]), p["route_end"]))
        md.append("rooms: " + ", ".join("%s (%ds, plot %s)" % (r[1], r[0], r[2]) for r in p["rooms"]))
        md.append("battles: " + ", ".join("enc %s at %ds" % (b[1], b[0]) for b in p["battles"]))
        md.append("last route line: `%s`" % p["last"])
        md.append("")
    md.append("## Issues (%d)" % len(issues))
    for e in rep["issues"]:
        md.append("* **%s** %s at %ds: %s%s%s" % (e["kind"], e["player"], e["t"], e["text"].replace("|", "\\|")[:300],
                                                  (" [log](%s)" % e["log"]) if "log" in e else "", (" [shot](%s)" % e["shot"]) if "shot" in e else ""))
    md.append("")
    md.append("## Final state")
    for n, f in final.items():
        md.append("* %s: %s" % (n, " ".join("%s=%s" % kv2 for kv2 in f.items())))
    open(os.path.join(out, "report.md"), "w").write("\n".join(md) + "\n")
    counts = defaultdict(int)
    for e in issues:
        counts[e["kind"]] += 1
    print("report: %s/report.md | host: %d rooms, plot %s, route end %s | issues: %s" % (
        out, players["host"]["nrooms"], players["host"]["final_plot"], players["host"]["route_end"],
        ", ".join("%s %d" % kv2 for kv2 in sorted(counts.items())) or "none"))


if __name__ == "__main__":
    main()
