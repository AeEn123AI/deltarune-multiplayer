#!/usr/bin/env python3
"""Compile a playthrough route (tools/routes/chN.yaml) into the JSON the bot reads (mp_route.json).

Adds the chapter's door graph from the room dump (work/rooms/chN.json, made by
`drm-patcher --dump-rooms`): for every room, the doors as [x0, y0, x1, y1, destination room].
Chapter 1 doors go to rooms by room order (obj_doorA = next room, ...); obj_doorX / obj_doorW
(and the _musfade ones) pick the room in their Alarm 2 code (`if (room == A) room_goto(B)`),
read from the decompiled code in work/chN/CodeEntries; obj_doorAny has `doorRoom` in its
pre-create code. The route can add (`doors_extra`) or drop (`doors_drop`) doors.

Usage: compile.py <chapter> [out.json]      (checks the route: rooms exist, leg ids unique)
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import rooms as R  # noqa: E402
import yaml  # noqa: E402


def door_code_maps(ch):
    """{door object: {room: dest}} from the doors' Alarm 2 code."""
    out = {}
    d = os.path.join(ROOT, "work/ch%d/CodeEntries" % ch)
    if not os.path.isdir(d):
        return out
    for fn in os.listdir(d):
        m = re.match(r"gml_Object_(obj_door\w*?)_Alarm_2\.gml$", fn)
        if not m:
            continue
        code = open(os.path.join(d, fn), errors="ignore").read()
        mp = {}
        # Top-level "if (room == A)" blocks: [(conditions, B)] for each room_goto(B) inside. Doors that
        # share a room are told apart by the door's position: "if (x > 240 && x < 340)" before the
        # room_goto (Chapter 2 castle 2F); a room_goto after an "else" is the fallback.
        for blk in re.split(r"\n(?=if \(room == )", "\n" + code):
            h = re.match(r"if \(room == (\w+)\)", blk)
            if not h:
                continue
            ents, prev = [], h.end()
            for g in re.finditer(r"room_goto\((room_\w+)\)", blk):
                seg = blk[prev:g.start()]
                prev = g.end()
                conds = None
                ifs = list(re.finditer(r"if \(([^\n]*)\)\s*\n", seg))
                if ifs and "else" not in seg[ifs[-1].end():]:
                    conds = re.findall(r"\b([xy]) (<=|>=|<|>) (-?\d+)", ifs[-1].group(1))
                ents.append((conds or [], g.group(1)))
            if ents:
                mp[h.group(1)] = ents
        out[m.group(1)] = mp
    return out


def pick_dest(ents, inst):
    """The destination for a door instance at inst's x/y: the first entry whose conditions hold."""
    ops = {"<": lambda a, b: a < b, ">": lambda a, b: a > b, "<=": lambda a, b: a <= b, ">=": lambda a, b: a >= b}
    for conds, dest in ents:
        if conds and all(ops[o](inst.get(v, 0), int(n)) for v, o, n in conds):
            return dest
    for conds, dest in ents:
        if not conds:
            return dest
    return ents[0][1]


def doors(ch, d, route):
    maps = door_code_maps(ch)
    res = {}
    for r in d["rooms"]:
        lst = []
        for i in r["inst"]:
            if not R.is_door(d, i):
                continue
            dest = R.door_dest(d, r["name"], i)
            if dest is None and r["name"] in maps.get(i["obj"], {}):
                dest = pick_dest(maps[i["obj"]][r["name"]], i)
            if dest is None:
                # obj_doorw_musfade is the musfade version of obj_doorW, etc.
                for k, mp in maps.items():
                    if k.lower() == i["obj"].lower().replace("_musfade", "") and r["name"] in mp:
                        dest = pick_dest(mp[r["name"]], i)
            b = R.box(d, i)
            if dest and b and dest in d["order"]:
                lst.append(b + [dest])
        drop = (route.get("doors_drop") or {}).get(r["name"], [])
        lst = [x for x in lst if x[4] not in drop]
        for e in (route.get("doors_extra") or {}).get(r["name"], []):
            lst.append(list(e))
        if lst:
            res[r["name"]] = lst
    return res


def main():
    ch = int(sys.argv[1])
    src = os.path.join(HERE, "ch%d.yaml" % ch)
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "work/routes/ch%d.json" % ch)
    route = yaml.safe_load(open(src))
    d = R.load(ch)
    names = set(d["order"])
    errs = []
    ids = set()
    legs = []
    for L in route["legs"]:
        if L["id"] in ids:
            errs.append("duplicate leg id " + L["id"])
        ids.add(L["id"])
        if L.get("room") not in names:
            errs.append("leg %s: unknown room %s" % (L["id"], L.get("room")))
        for a in L.get("do") or []:
            if a[0] == "warp" and a[1] not in names:
                errs.append("leg %s: unknown room %s" % (L["id"], a[1]))
        legs.append(L)
    battle = route.get("battle") or {}
    if "enc" in battle:
        battle["enc"] = {str(k): ({str(a): b for a, b in v.items()} if isinstance(v, dict) else v) for k, v in battle["enc"].items()}
    js = {"chapter": ch, "start": route.get("start", ""), "end_rooms": route.get("end_rooms", []), "ui": route.get("ui", {}), "legs": legs, "battle": battle, "doors": doors(ch, d, route)}
    if errs:
        print("\n".join(errs))
        sys.exit(1)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    json.dump(js, open(out, "w"), separators=(",", ":"))
    print("chapter %d: %d legs, %d rooms with doors -> %s" % (ch, len(legs), len(js["doors"]), out))


if __name__ == "__main__":
    main()
