"""Lists every object in Chapters 1-5 that starts a battle (sets global.encounterno, calls scr_battle or
creates obj_encounterbasic): rooms it is placed in, encounters, whether it runs a cutscene master and
whether its name is caught by the obj_*event* / obj_*scene* rule. Used for TODO.md "Story battles".
Needs work/chN/CodeEntries (decompiled code), work/sweep/roomobj_chN.txt (drm-patcher --room-objects)
and work/objparents_chN.txt (drm-patcher --names <data.win> objects).   Usage: battletable.py > table.tsv
"""
import glob, os, re, sys, collections
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BATTLE = re.compile(r"global\.encounterno\s*=|scr_battle\(|obj_encounterbasic\)")
INTERNAL = re.compile(r"^(obj_battlecontroller|obj_battletester|obj_bullettester|obj_encounterbasic|obj_heroparent|obj_spellphase|obj_spell_|obj_dbulletcontroller|obj_fusionmenu|obj_dojofx|obj_encounter_bullet|obj_tm_quizzler|obj_testoverworldenemy|obj_overworldenemy_parent|obj_chaseenemy$|obj_mp_)")
for ch in range(1, 6):
    parents = {}
    for l in open(f"{ROOT}/work/objparents_ch{ch}.txt"):
        p = l.strip().split(" : ")
        parents[p[0]] = p[1] if len(p) > 1 else None
    rooms = collections.defaultdict(list)
    for l in open(f"{ROOT}/work/sweep/roomobj_ch{ch}.txt"):
        r, o, _ = l.split()
        rooms[o].append(r)
    code = collections.defaultdict(str)
    for f in glob.glob(f"{ROOT}/work/ch{ch}/CodeEntries/gml_Object_*.gml"):
        m = re.match(r"gml_Object_(.+?)_(Create|Step|Other|Alarm|Collision|Draw|Destroy|PreCreate|CleanUp|KeyPress|Mouse)_", os.path.basename(f))
        if m: code[m.group(1)] += open(f, errors="ignore").read()
    for o, t in sorted(code.items()):
        if not BATTLE.search(t) or INTERNAL.search(o): continue
        chain = []; p = parents.get(o)
        while p: chain.append(p); p = parents.get(p)
        enemyish = any(x in ("obj_overworldenemy_parent", "obj_chaseenemy", "obj_monsterparent", "obj_bulletparent") for x in chain) or o.endswith("_enemy") or "bullet" in o
        named = ("scene" in o or "event" in o)
        cm = "scr_cutscene_make" in t
        encs = sorted(set(re.findall(r"encounterno\s*=\s*(\d+)", t)) | set(re.findall(r"scr_battle\((\d+)", t)), key=int)
        plots = sorted(set(int(x) for x in re.findall(r"global\.plot\s*(?:==|<=|>=|<|>|!=)\s*(\d+)", t)))
        setplots = sorted(set(int(x) for x in re.findall(r"global\.plot\s*=\s*(\d+)", t)))
        print(f"ch{ch}\t{o}\tparent={chain[0] if chain else '-'}\trooms={','.join(sorted(set(rooms.get(o, []))))[:120] or '-'}\tencs={','.join(encs) or '?'}\tcm={int(cm)}\tnamed={int(named)}\tenemyish={int(enemyish)}\tplotchk={plots[:6]}\tplotset={setplots[:6]}")
