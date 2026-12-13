#!/usr/bin/env python3
"""Room layout helper for authoring playthrough routes (tools/routes/chN.json).

Reads the room dump made by `drm-patcher --dump-rooms <data.win> work/rooms/chN.json`
(tools/playthrough.sh makes it if missing) and prints, per room: size, doors with the room
they lead to, story objects (events, triggers, markers, NPCs, save points) with positions.

Usage: rooms.py <chapter> [room ...]          summary of these rooms (default: all)
       rooms.py <chapter> --graph             door graph (room -> rooms reachable by a door)
       rooms.py <chapter> --find <object>     rooms with that object
"""
import json, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DOOR_STEP = {"obj_doorA": 1, "obj_doorB": -1, "obj_doorC": 2, "obj_doorD": -2, "obj_doorE": 3, "obj_doorF": -3,
             "obj_doorA_musfade": 1, "obj_doorB_musfade": -1, "obj_doorC_musfade": 2, "obj_doorD_musfade": -2}
BORING = ("obj_solid", "obj_marker", "obj_tile", "obj_bg", "obj_light", "obj_depth", "obj_parallax", "obj_glow",
          "obj_ow_", "obj_backgrounder", "obj_tree", "obj_dark_tree", "obj_grass", "obj_border", "obj_effect")


def load(ch):
    p = os.path.join(ROOT, "work/rooms/ch%d.json" % ch)
    return json.load(open(p))


def door_dest(d, room, inst):
    """Room a door instance leads to (None if unknown)."""
    o = inst["obj"]
    order = d["order"]
    if o in DOOR_STEP and room in order:
        i = order.index(room) + DOOR_STEP[o]
        return order[i] if 0 <= i < len(order) else None
    for code in (inst.get("cc") or "", inst.get("pc") or ""):
        for line in code.splitlines():
            if "doorRoom" in line and "=" in line:
                return line.split("=", 1)[1].strip().rstrip(";")
    return None


def is_door(d, inst):
    o = inst["obj"]
    obj = d["objects"].get(o, {})
    return o.startswith("obj_door") or "obj_doorparent" in obj.get("parents", [])


def box(d, inst):
    obj = d["objects"].get(inst["obj"], {})
    b = obj.get("box")
    if not b:
        return None
    sx, sy = inst.get("sx", 1), inst.get("sy", 1)
    x0, x1 = sorted((inst["x"] + b[0] * sx, inst["x"] + b[2] * sx))
    y0, y1 = sorted((inst["y"] + b[1] * sy, inst["y"] + b[3] * sy))
    return [round(x0), round(y0), round(x1), round(y1)]


def summary(d, r):
    print("== %s (#%d) %dx%d" % (r["name"], r["order"], r["w"], r["h"]))
    if r.get("cc"):
        print("   room cc: " + r["cc"].replace("\n", " ")[:300])
    nsolid = 0
    for i in r["inst"]:
        o = i["obj"]
        par = d["objects"].get(o, {}).get("parents", [])
        if o.startswith("obj_solid") or o in ("obj_sul", "obj_sur", "obj_sdl", "obj_sdr") or (par and par[0] == "obj_solidblock"):
            nsolid += 1
            continue
        if is_door(d, i):
            print("   DOOR %-22s box=%s -> %s" % (o, box(d, i), door_dest(d, r["name"], i)))
            continue
        if any(o.startswith(b) for b in BORING):
            continue
        extra = ""
        if i.get("cc"):
            extra = " cc: " + i["cc"].replace("\n", " ")[:160]
        print("   %-30s %5d,%-5d box=%s%s" % (o, i["x"], i["y"], box(d, i), extra))
    print("   (%d solids)" % nsolid)


def main():
    ch = int(sys.argv[1])
    d = load(ch)
    rooms = {r["name"]: r for r in d["rooms"]}
    args = sys.argv[2:]
    if args and args[0] == "--graph":
        for name in d["order"]:
            r = rooms[name]
            dests = sorted({str(door_dest(d, name, i)) for i in r["inst"] if is_door(d, i)})
            print(name, "->", " ".join(dests))
        return
    if args and args[0] == "--find":
        for r in d["rooms"]:
            for i in r["inst"]:
                if i["obj"] == args[1]:
                    print(r["name"], i["x"], i["y"], box(d, i))
        return
    for name in (args or d["order"]):
        summary(d, rooms[name])


if __name__ == "__main__":
    main()
