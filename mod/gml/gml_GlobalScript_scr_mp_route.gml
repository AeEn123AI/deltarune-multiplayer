// @testonly
// DELTARUNE Multiplayer - playthrough route bot (test automation only).
//
// Test builds only (DRM_TESTBUILD=1, tools/build.sh; release builds get scr_mp_route_stub instead),
// and then only with -mptest "route,..." / "follow".
// The route file is tools/routes/chN.json compiled by tools/routes/compile.py and copied by
// tools/playthrough.sh to the save folder as mp_route.json. See PLAYTHROUGH.md for the format.
//
// Tokens (with "route"):
//   route            play the route (host, or a client playing the story itself)
//   follow           client: don't play the route, stay with the host (walk to them, F8 if far)
//   inv              invulnerable test mode (the SOUL takes no damage)
//   routefrom:<id>   skip the route's legs before leg <id> (start mid-chapter, with party/room/plot)
//   routelag:<n>     do nothing for n frames after the start (a client lagging behind)
//   fast:<fps>       run the game at <fps> instead of 30 (route authoring; solo runs only)
//   idlefor:<a>:<b>  from frame a to b stand still (an idle player), then go on
//
// Log lines "[ROUTE] ..." (show_debug_message) are read by tools/playthrough.py.

function mp_rt_log(s)
{
    var r = room_get_name(room);
    var p = variable_global_exists("plot") ? string(global.plot) : "-";
    show_debug_message("[ROUTE] f=" + string(global.mp_frame) + " t=" + string(current_time) + " room=" + r + " plot=" + p + " " + s);
}

function mp_rt_init()
{
    global.mp_rt = -1;
    global.mp_rt_ok = 0;
    global.mp_rt_leg = -1;
    global.mp_rt_act = 0;
    global.mp_rt_actf = 0;
    global.mp_rt_done = array_create(0);
    global.mp_rt_rdone = array_create(0);
    global.mp_rt_choices = array_create(0);
    global.mp_rt_room = -1;
    global.mp_rt_plot = -999;
    global.mp_rt_prog = 0;
    global.mp_rt_lastlog = 0;
    global.mp_rt_grid = -1;
    global.mp_rt_gridroom = -1;
    global.mp_rt_path = -1;
    global.mp_rt_pathi = 0;
    global.mp_rt_goal = [0, 0];
    global.mp_rt_stuck = 0;
    global.mp_rt_lastxy = [0, 0];
    global.mp_rt_replans = 0;
    global.mp_rt_noclip = 0;
    global.mp_rt_inbattle = 0;
    global.mp_rt_bpress = 0;
    global.mp_rt_bstate = "";
    global.mp_rt_bsame = 0;
    global.mp_rt_navroom = -1;
    global.mp_rt_navbox = -1;
    global.mp_rt_navfail = 0;
    global.mp_rt_wait = 0;
    global.mp_rt_from = "";
    global.mp_rt_ended = 0;
    global.mp_rt_enc = -1;
    global.mp_rt_hint = 0;
    global.mp_rt_sawia = 0;
    global.mp_rt_usetry = 0;
    global.mp_rt_heldf = 0;
    global.mp_rt_best = 999999;
    global.mp_rt_bestf = 0;
    var fn = "mp_route.json";
    if (!file_exists(fn))
    {
        mp_rt_log("ERROR no route file " + fn);
        return;
    }
    var f = file_text_open_read(fn);
    var s = "";
    while (!file_text_eof(f))
    {
        s += file_text_read_string(f);
        file_text_readln(f);
    }
    file_text_close(f);
    global.mp_rt = json_parse(s);
    global.mp_rt_ok = 1;
    if (mp_test_arg("routefrom") != "")
        global.mp_rt_from = mp_test_arg("routefrom");
    mp_rt_log("loaded route chapter " + string(global.mp_rt.chapter) + ", " + string(array_length(global.mp_rt.legs)) + " legs" + (global.mp_rt_from != "" ? ", from " + global.mp_rt_from : ""));
    if (mp_test_arg("fast") != "")
        game_set_speed(real(mp_test_arg("fast")), gamespeed_fps);
}

// ---------------------------------------------------------------- conditions

function mp_rt_copy(a)
{
    var r = array_create(0);
    if (is_array(a))
    {
        for (var i = 0; i < array_length(a); i++)
            array_push(r, a[i]);
    }
    return r;
}

function mp_rt_rest(a)
{
    var r = array_create(0);
    for (var i = 1; i < array_length(a); i++)
        array_push(r, a[i]);
    return r;
}

function mp_rt_get(s, k, d)
{
    if (is_struct(s) && variable_struct_exists(s, k))
        return variable_struct_get(s, k);
    return d;
}

function mp_rt_in(arr, v)
{
    for (var i = 0; i < array_length(arr); i++)
    {
        if (arr[i] == v)
            return true;
    }
    return false;
}

function mp_rt_leg_done(id0)
{
    for (var i = 0; i < array_length(global.mp_rt_done); i++)
    {
        if (global.mp_rt_done[i] == id0)
            return true;
    }
    return false;
}

// cond: [kind, a, op, b]  kind "flag" (global.flag[a]), "var" (global.<a>), "item"/"keyitem" (have item id a: op/b ignored)
function mp_rt_cond(c)
{
    var kind = c[0];
    var v = 0;
    if (kind == "flag")
        v = global.flag[c[1]];
    else if (kind == "var")
        v = variable_global_get(c[1]);
    else if (kind == "inroom")
        v = room_get_name(room) == c[1];
    else if (kind == "darkzone")
        v = mp_dz();
    else if (kind == "char")
    {
        // ["char", n, "==", 1]: party member n is in the party
        v = global.char[0] == c[1] || global.char[1] == c[1] || global.char[2] == c[1];
    }
    else if (kind == "done")
        return mp_rt_leg_done(c[1]) == (array_length(c) < 3 || c[2] != "not");
    else if (kind == "exists")
    {
        var o = asset_get_index(c[1]);
        v = o >= 0 && instance_exists(o);
    }
    var op = c[2];
    var b = c[3];
    switch (op)
    {
        case "==": return v == b;
        case "!=": return v != b;
        case ">=": return v >= b;
        case "<=": return v <= b;
        case ">": return v > b;
        case "<": return v < b;
    }
    return false;
}

// Index of the first leg that applies now (room/plot/conditions), or -1.
function mp_rt_find_leg()
{
    var legs = global.mp_rt.legs;
    var n = array_length(legs);
    var start = 0;
    if (global.mp_rt_from != "")
    {
        for (var j = 0; j < n; j++)
        {
            if (legs[j].id == global.mp_rt_from)
                start = j;
        }
    }
    for (var i = start; i < n; i++)
    {
        var L = legs[i];
        var pr = mp_rt_get(L, "plot", -1);
        if (is_array(pr) && (global.plot < pr[0] || global.plot > pr[1]))
            continue;
        var once = mp_rt_get(L, "once", 0);
        if (once == "room" && mp_rt_in(global.mp_rt_rdone, L.id))
            continue;
        if (once == 1 && mp_rt_leg_done(L.id))
            continue;
        var cs = mp_rt_get(L, "if", -1);
        var ok = true;
        if (is_array(cs))
        {
            for (var k = 0; k < array_length(cs); k++)
            {
                if (!mp_rt_cond(cs[k]))
                {
                    ok = false;
                    break;
                }
            }
        }
        if (ok)
            return i;
    }
    return -1;
}

// ---------------------------------------------------------------- walking

function mp_rt_mask_off()
{
    // Player origin -> centre of the feet collision box.
    var r = [10, 32];
    with (obj_mainchara)
        r = [((bbox_left + bbox_right) / 2) - x, ((bbox_top + bbox_bottom) / 2) - y];
    return r;
}

function mp_rt_cell()
{
    return (room_width * room_height) > 1500000 ? 16 : 8;
}

// Grid of the cells where the player (its origin) can stand, from the game's own walls.
function mp_rt_build_grid()
{
    if (global.mp_rt_grid >= 0)
        mp_grid_destroy(global.mp_rt_grid);
    var cs = mp_rt_cell();
    var w = ceil(room_width / cs) + 1;
    var h = ceil(room_height / cs) + 1;
    global.mp_rt_grid = mp_grid_create(0, 0, w, h, cs, cs);
    global.mp_rt_gridroom = room;
    var g = global.mp_rt_grid;
    // Slope blocks (the player slides along them) count as free.
    var slopes = ["obj_sul", "obj_sur", "obj_sdl", "obj_sdr", "obj_solidblock_slope"];
    for (var s = 0; s < array_length(slopes); s++)
    {
        if (asset_get_index(slopes[s]) >= 0)
            instance_deactivate_object(asset_get_index(slopes[s]));
    }
    with (obj_mainchara)
    {
        var ox = x;
        var oy = y;
        for (var i = 0; i < w; i++)
        {
            for (var j = 0; j < h; j++)
            {
                // Free if the player fits somewhere in the cell (centre or a corner): narrow
                // corridors (the dark world's 2x hitbox in 40 px gaps) stay open. Path points are cell centres.
                var cx0 = i * cs;
                var cy0 = j * cs;
                if (place_meeting(cx0 + (cs / 2), cy0 + (cs / 2), obj_solidblock) && place_meeting(cx0, cy0, obj_solidblock) && place_meeting(cx0 + cs - 1, cy0, obj_solidblock) && place_meeting(cx0, cy0 + cs - 1, obj_solidblock) && place_meeting(cx0 + cs - 1, cy0 + cs - 1, obj_solidblock))
                    mp_grid_add_cell(g, i, j);
            }
        }
        x = ox;
        y = oy;
    }
    // dumpgrid (debug): log the grid once per build ('#' blocked)
    if (mp_test_has("dumpgrid"))
    {
        for (var rj = 0; rj < h; rj++)
        {
            var row = "";
            for (var ri = 0; ri < w; ri++)
                row += mp_grid_get_cell(g, ri, rj) == 0 ? "." : "#";
            mp_rt_log("grid " + string(rj) + " " + row);
        }
    }
    for (var s2 = 0; s2 < array_length(slopes); s2++)
    {
        if (asset_get_index(slopes[s2]) >= 0)
            instance_activate_object(asset_get_index(slopes[s2]));
    }
}

function mp_rt_free(px, py)
{
    var r = true;
    with (obj_mainchara)
        r = !place_meeting(px, py, obj_solidblock);
    // (and not a grid cell blocked for this plan, e.g. another door)
    if (r && global.mp_rt_grid >= 0 && global.mp_rt_gridroom == room)
    {
        var cs = mp_rt_cell();
        r = mp_grid_get_cell(global.mp_rt_grid, floor(px / cs), floor(py / cs)) == 0;
    }
    return r;
}

// Nearest free spot to (px, py) (spiral search on the grid), or the point itself.
function mp_rt_nearest_free(px, py)
{
    var cs = mp_rt_cell();
    if (mp_rt_free(px, py))
        return [px, py];
    for (var r = 1; r < 12; r++)
    {
        for (var a = -r; a <= r; a++)
        {
            var cand = [[px + a * cs, py - r * cs], [px + a * cs, py + r * cs], [px - r * cs, py + a * cs], [px + r * cs, py + a * cs]];
            for (var k = 0; k < 4; k++)
            {
                if (mp_rt_free(cand[k][0], cand[k][1]))
                    return cand[k];
            }
        }
    }
    return [px, py];
}

function mp_rt_plan(tx, ty)
{
    if (global.mp_rt_gridroom != room || global.mp_rt_grid < 0)
        mp_rt_build_grid();
    if (global.mp_rt_path < 0)
        global.mp_rt_path = path_add();
    // (Doors on the room's edge put the target outside it: plan to the edge, then push on.)
    var g = mp_rt_nearest_free(clamp(tx, 0, room_width - 1), clamp(ty, 0, room_height - 1));
    global.mp_rt_goal = [tx, ty];
    var ok = false;
    // Keep away from the room's other doors (a path through the elevator door on the way to the
    // stairs is a trip to the elevator): block them for this plan, unless the goal is in one. (Arriving
    // next to a door, the plan starts at the nearest free spot outside it.)
    var added = [];
    var ds = mp_rt_get(global.mp_rt.doors, room_get_name(room), -1);
    if (is_array(ds) && instance_exists(obj_mainchara))
    {
        var cs = mp_rt_cell();
        var bl = obj_mainchara.bbox_left - obj_mainchara.x;
        var br = obj_mainchara.bbox_right - obj_mainchara.x;
        var bt = obj_mainchara.bbox_top - obj_mainchara.y;
        var bb = obj_mainchara.bbox_bottom - obj_mainchara.y;
        for (var di = 0; di < array_length(ds); di++)
        {
            var d = ds[di];
            // origins whose feet box touches the door
            var x0 = d[0] - br - 2, x1 = d[2] - bl + 2, y0 = d[1] - bb - 2, y1 = d[3] - bt + 2;
            if (tx >= x0 && tx <= x1 && ty >= y0 && ty <= y1)
                continue;
            for (var ci = max(0, floor(x0 / cs)); ci <= floor(x1 / cs); ci++)
                for (var cj = max(0, floor(y0 / cs)); cj <= floor(y1 / cs); cj++)
                    if (mp_grid_get_cell(global.mp_rt_grid, ci, cj) == 0)
                    {
                        mp_grid_add_cell(global.mp_rt_grid, ci, cj);
                        array_push(added, [ci, cj]);
                    }
        }
    }
    with (obj_mainchara)
    {
        // The start cell may count as blocked when standing against a wall: plan from the nearest free spot.
        var st = mp_rt_nearest_free(x, y);
        ok = mp_grid_path(global.mp_rt_grid, global.mp_rt_path, st[0], st[1], g[0], g[1], 1);
    }
    for (var ai = 0; ai < array_length(added); ai++)
        mp_grid_clear_cell(global.mp_rt_grid, added[ai][0], added[ai][1]);
    if (!ok && array_length(added) > 0)
    {
        if (mp_test_has("logpos"))
            mp_rt_log("no path around the doors, from " + string(obj_mainchara.x) + "," + string(obj_mainchara.y) + " free " + string(mp_rt_nearest_free(obj_mainchara.x, obj_mainchara.y)) + " goal " + string(g));
        with (obj_mainchara)
        {
            var st2 = mp_rt_nearest_free(x, y);
            ok = mp_grid_path(global.mp_rt_grid, global.mp_rt_path, st2[0], st2[1], g[0], g[1], 1);
        }
    }
    global.mp_rt_pathi = 1;
    global.mp_rt_haspath = ok;
    if (mp_test_has("logpos"))
    {
        var ps = "";
        for (var pk = 0; pk < min(8, path_get_number(global.mp_rt_path)); pk++)
            ps += " " + string(path_get_point_x(global.mp_rt_path, pk)) + "," + string(path_get_point_y(global.mp_rt_path, pk));
        mp_rt_log("plan to " + string(tx) + "," + string(ty) + " ok=" + string(ok) + " blocked=" + string(array_length(added)) + " cells:" + ps);
    }
    if (!ok)
    {
        // (once per goal area: a follower replans every few frames towards a moving player)
        if (!variable_global_exists("mp_rt_nopath") || point_distance(global.mp_rt_nopath[0], global.mp_rt_nopath[1], tx, ty) > 200 || global.mp_rt_nopath[2] != room)
        {
            global.mp_rt_nopath = [tx, ty, room];
            mp_rt_log("no path to " + string(tx) + "," + string(ty) + " (free spot " + string(g[0]) + "," + string(g[1]) + ") from " + string(round(obj_mainchara.x)) + "," + string(round(obj_mainchara.y)));
        }
        path_clear_points(global.mp_rt_path);
        path_add_point(global.mp_rt_path, tx, ty, 100);
        global.mp_rt_pathi = 0;
    }
    return ok;
}

// Leg "hazard": [[object, var, lo, hi], ...]: instances whose var is in [lo, hi] hurt / push back.
// True if stepping (dx, dy) would touch one.
function mp_rt_hazard(dx, dy)
{
    if (global.mp_rt_leg < 0)
        return false;
    var hz = mp_rt_get(global.mp_rt.legs[global.mp_rt_leg], "hazard", -1);
    if (!is_array(hz))
        return false;
    var l = obj_mainchara.bbox_left + dx - 4;
    var r = obj_mainchara.bbox_right + dx + 4;
    var t = obj_mainchara.bbox_top + dy - 4;
    var b = obj_mainchara.bbox_bottom + dy + 4;
    for (var k = 0; k < array_length(hz); k++)
    {
        var h = hz[k];
        var o = asset_get_index(h[0]);
        if (o < 0)
            continue;
        var bad = false;
        with (o)
        {
            var v = variable_instance_exists(id, h[1]) ? variable_instance_get(id, h[1]) : 0;
            if (v >= h[2] && v <= h[3] && bbox_right >= l && bbox_left <= r && bbox_bottom >= t && bbox_top <= b)
                bad = true;
        }
        if (bad)
            return true;
    }
    return false;
}

function mp_rt_hold_toward(tx, ty, tol)
{
    global.mp_rt_heldf = global.mp_frame;
    var hdx = tx > obj_mainchara.x + tol ? 1 : (tx < obj_mainchara.x - tol ? -1 : 0);
    var hdy = ty > obj_mainchara.y + tol ? 1 : (ty < obj_mainchara.y - tol ? -1 : 0);
    if ((hdx != 0 || hdy != 0) && mp_rt_hazard(hdx * 20, hdy * 20))
    {
        // Wait for it to pass (don't count as stuck).
        global.mp_rt_bestf = global.mp_frame;
        if (!mp_rt_hazard(0, 0))
            return;
        // Standing in one: step back.
        tx = obj_mainchara.x - hdx * 40;
        ty = obj_mainchara.y - hdy * 40;
    }
    var mx = obj_mainchara.x;
    var my = obj_mainchara.y;
    if (tx > mx + tol)
        global.input_held[1] = 1;
    else if (tx < mx - tol)
        global.input_held[3] = 1;
    if (ty > my + tol)
        global.input_held[0] = 1;
    else if (ty < my - tol)
        global.input_held[2] = 1;
}

// Walk toward (tx, ty) along a planned path. Returns true when there.
function mp_rt_walk(tx, ty, tol)
{
    if (!instance_exists(obj_mainchara))
        return false;
    var mx = obj_mainchara.x;
    var my = obj_mainchara.y;
    if (abs(mx - tx) <= tol && abs(my - ty) <= tol)
    {
        if (global.mp_rt_noclip)
        {
            global.mp_rt_noclip = 0;
            global.mp_noclip = 0;
        }
        return true;
    }
    if (global.mp_rt_goal[0] != tx || global.mp_rt_goal[1] != ty || global.mp_rt_path < 0 || global.mp_rt_gridroom != room)
    {
        mp_rt_plan(tx, ty);
        global.mp_rt_replans = 0;
        global.mp_rt_best = 999999;
        global.mp_rt_bestf = global.mp_frame;
    }
    var n = path_get_number(global.mp_rt_path);
    // Skip the path points I'm already close to (running moves several pixels a frame).
    while (global.mp_rt_pathi < n - 1 && point_distance(mx, my, path_get_point_x(global.mp_rt_path, global.mp_rt_pathi), path_get_point_y(global.mp_rt_path, global.mp_rt_pathi)) < 10)
        global.mp_rt_pathi += 1;
    var i = min(global.mp_rt_pathi, n - 1);
    var px = path_get_point_x(global.mp_rt_path, i);
    var py = path_get_point_y(global.mp_rt_path, i);
    if (i == n - 1)
    {
        px = tx;
        py = ty;
    }
    var near_end = point_distance(mx, my, tx, ty) < 40;
    mp_rt_hold_toward(px, py, near_end ? 1 : 3);
    // Run (hold X) except near the end.
    if (!near_end && !mp_test_has("norun"))
        global.input_held[5] = 1;
    // Stuck: the distance left along the path doesn't shrink for 1.5 s.
    var left = point_distance(mx, my, px, py) + (n - 1 - i) * mp_rt_cell();
    if (left < global.mp_rt_best - 3)
    {
        global.mp_rt_best = left;
        global.mp_rt_bestf = global.mp_frame;
    }
    if ((global.mp_frame - global.mp_rt_bestf) > 45)
    {
        global.mp_rt_bestf = global.mp_frame;
        global.mp_rt_best = 999999;
        global.mp_rt_replans += 1;
        // Blocked right next to the target (an NPC, a corner): close enough.
        if (point_distance(mx, my, tx, ty) < 16)
            return true;
        if (global.mp_rt_replans >= 3 && !global.mp_rt_noclip && !mp_test_has("nonoclip"))
        {
            // Walls the grid didn't see (moving blockers, slopes, cliffs): walk through them.
            mp_rt_log("stuck at " + string(round(mx)) + "," + string(round(my)) + " going to " + string(tx) + "," + string(ty) + ": noclip");
            global.mp_rt_noclip = 1;
            global.mp_noclip = 1;
        }
        else
        {
            mp_rt_build_grid();
            mp_rt_plan(tx, ty);
            // Skip ahead a bit: the point I couldn't reach may be a corner.
            global.mp_rt_pathi += global.mp_rt_replans;
        }
    }
    return false;
}

// Walk until the feet box overlaps [x0, y0, x1, y1] (a door or trigger), pushing into it.
function mp_rt_walk_box(b)
{
    if (!instance_exists(obj_mainchara))
        return false;
    var o = mp_rt_mask_off();
    var cx = (b[0] + b[2]) / 2 - o[0];
    var cy = (b[1] + b[3]) / 2 - o[1];
    var inb = false;
    with (obj_mainchara)
        inb = bbox_right >= b[0] && bbox_left <= b[2] && bbox_bottom >= b[1] && bbox_top <= b[3];
    if (mp_test_has("logpos") && global.mp_room_frames < 30)
        mp_rt_log("walkbox " + string(b) + " inb=" + string(inb) + " goal=" + string(global.mp_rt_goal) + " gridroom=" + string(global.mp_rt_gridroom) + " room=" + string(room));
    if (inb)
    {
        mp_rt_hold_toward(cx, cy, 1);
        return true;
    }
    mp_rt_walk(round(cx), round(cy), 2);
    return false;
}

// ---------------------------------------------------------------- doors / navigation

// Rooms reachable by doors: BFS over route.doors {room: [[x0, y0, x1, y1, dest], ...]}.
// Returns the door box to take in this room toward `goal`, or -1.
function mp_rt_nav(goal)
{
    var here = room_get_name(room);
    if (global.mp_rt_navroom == room && global.mp_rt_navgoal == goal)
        return global.mp_rt_navbox;
    global.mp_rt_navroom = room;
    global.mp_rt_navgoal = goal;
    global.mp_rt_navbox = -1;
    var doors = global.mp_rt.doors;
    var q = [here];
    var first = [-1];
    var seen = ds_map_create();
    ds_map_set(seen, here, 1);
    var qi = 0;
    while (qi < array_length(q))
    {
        var r = q[qi];
        var fb = first[qi];
        qi += 1;
        if (r == goal && qi > 1)
        {
            global.mp_rt_navbox = fb;
            break;
        }
        var ds = mp_rt_get(doors, r, -1);
        if (!is_array(ds))
            continue;
        for (var i = 0; i < array_length(ds); i++)
        {
            var d = ds[i];
            var dest = d[4];
            if (ds_map_exists(seen, dest))
                continue;
            ds_map_set(seen, dest, 1);
            array_push(q, dest);
            array_push(first, fb == -1 ? d : fb);
        }
    }
    ds_map_destroy(seen);
    return global.mp_rt_navbox;
}

// Warp (shortcut / no door path). In multiplayer the mod's own warp; alone, its placing code
// doesn't run (mp_world_tick), so place the player here on arrival.
function mp_rt_warp(rm, xx, yy)
{
    if (mp_on())
    {
        mp_warp(rm, xx, yy, 0);
        return;
    }
    global.mp_rt_warpto = [rm, xx, yy];
    global.entrance = 0;
    global.interact = 3;
    room_goto(rm);
}

// ---------------------------------------------------------------- per-frame entry

function mp_route_input()
{
    if (!variable_global_exists("mp_rt"))
        mp_rt_init();
    if (!global.mp_rt_ok || !variable_global_exists("plot"))
        return;
    var f = global.mp_frame;
    mp_rt_watch();
    if (mp_test_has("routeoff"))
        return;
    if (mp_test_arg("routelag") != "" && f < real(mp_test_arg("routelag")))
        return;
    if (mp_test_arg("idlefor") != "")
    {
        var ia = mp_test_arg("idlefor");
        var ic = string_pos(":", ia);
        if (f >= real(string_copy(ia, 1, ic - 1)) && f < real(string_delete(ia, 1, ic)))
            return;
    }
    if (global.mp_ui_open)
        return;
    // Invulnerable test mode: hits land as usual (some attacks only end after a hit, so the game's
    // own god mode can hang them), but my heroes' HP is topped up before it gets low: no Game Over.
    if (mp_test_has("inv") && variable_global_exists("hp"))
    {
        for (var hs = 0; hs < 3; hs++)
        {
            var hc = global.char[hs];
            var mine = !mp_on() || !mp_battle_on() || global.mp_owner[hs] == global.mp_myid;
            if (hc != 0 && mine && global.hp[hc] < global.maxhp[hc] * 0.5)
                global.hp[hc] = global.maxhp[hc];
        }
    }
    if (instance_exists(obj_battlecontroller))
    {
        mp_rt_battle();
        return;
    }
    if (instance_exists(obj_choicer_neo))
    {
        mp_rt_choice();
        return;
    }
    if (mp_rt_ui())
        return;
    if (!instance_exists(obj_mainchara) || global.interact != 0 || instance_exists(obj_dialoguer))
    {
        global.mp_rt_sawia = 1;
        // A menu that Z alone doesn't get through (no progress for 25 s): try arrows too.
        if ((current_time - global.mp_rt_prog) > 25000 && (f mod 10) == 0)
        {
            var fz = floor(f / 10) mod 6;
            if (fz == 1)
                global.input_pressed[0] = 1;
            else if (fz == 3)
                global.input_pressed[1] = 1;
            else
                global.input_pressed[4] = 1;
            return;
        }
        // Dialogue / cutscene / title: press Z.
        if ((f mod 5) == 0)
            global.input_pressed[4] = 1;
        return;
    }
    if (mp_test_has("follow"))
    {
        mp_rt_follow();
        return;
    }
    mp_rt_roam();
}

// Route "ui": {object: {"keys": "ZZDZ...", "delay": frames, "gap": frames}}: while that object exists,
// press these keys (Z X C, D R U L) instead of mashing Z (custom menus, e.g. the Thrash Machine designer).
function mp_rt_ui()
{
    var ui = mp_rt_get(global.mp_rt, "ui", -1);
    if (!is_struct(ui))
        return false;
    var names = variable_struct_get_names(ui);
    for (var i = 0; i < array_length(names); i++)
    {
        var o = asset_get_index(names[i]);
        if (o < 0 || !instance_exists(o))
            continue;
        var u = variable_struct_get(ui, names[i]);
        var inst = instance_find(o, 0);
        if (!variable_global_exists("mp_rt_uiinst") || global.mp_rt_uiinst != inst)
        {
            global.mp_rt_uiinst = inst;
            global.mp_rt_uif = 0;
            mp_rt_log("ui " + names[i]);
        }
        global.mp_rt_uif += 1;
        var keys = mp_rt_get(u, "keys", "");
        var t = global.mp_rt_uif - mp_rt_get(u, "delay", 30);
        var gap = mp_rt_get(u, "gap", 10);
        if (t < 0)
            return true;
        var k = floor(t / gap);
        if (k >= string_length(keys))
            return false;
        if ((t mod gap) == 0)
        {
            var ch = string_char_at(keys, k + 1);
            var ki = string_pos(ch, "DRULZXC") - 1;
            if (ki >= 0)
                global.input_pressed[ki] = 1;
        }
        return true;
    }
    return false;
}

// Progress tracking: room / plot / leg changes, idle warnings.
function mp_rt_watch()
{
    // logobj:<object>:<var>: log that variable of every instance once a second (route debugging)
    if (mp_test_arg("logobj") != "" && (global.mp_frame mod 30) == 0)
    {
        var lo = mp_test_arg("logobj");
        var lc = string_pos(":", lo);
        var oo = asset_get_index(string_copy(lo, 1, lc - 1));
        var vn = string_delete(lo, 1, lc);
        if (oo >= 0)
        {
            with (oo)
                mp_rt_log("logobj " + object_get_name(object_index) + " " + vn + "=" + (variable_instance_exists(id, vn) ? string(variable_instance_get(id, vn)) : "unset"));
        }
    }
    // logpos (debug): the player's position and inputs for the first 30 frames in each room
    if (mp_test_has("logpos") && global.mp_room_frames < 30 && instance_exists(obj_mainchara))
        mp_rt_log("pos rf=" + string(global.mp_room_frames) + " " + string(obj_mainchara.x) + "," + string(obj_mainchara.y) + " held=" + string(global.input_held[0]) + string(global.input_held[1]) + string(global.input_held[2]) + string(global.input_held[3]) + string(global.input_held[5]) + " ia=" + string(global.interact) + " bbox=" + string(obj_mainchara.bbox_left) + "," + string(obj_mainchara.bbox_top) + "," + string(obj_mainchara.bbox_right) + "," + string(obj_mainchara.bbox_bottom));
    if (room != global.mp_rt_room)
    {
        global.mp_rt_room = room;
        // Only a room not seen since the last story step counts as progress (a door loop is not).
        if (!variable_global_exists("mp_rt_seen"))
            global.mp_rt_seen = array_create(0);
        var rnm = room_get_name(room);
        if (!mp_rt_in(global.mp_rt_seen, rnm))
        {
            array_push(global.mp_rt_seen, rnm);
            global.mp_rt_prog = current_time;
        }
        mp_rt_log("enter");
        // Route "end_rooms": reaching one of these is the end of the chapter (credits etc.).
        var er = mp_rt_get(global.mp_rt, "end_rooms", -1);
        if (is_array(er) && mp_rt_in(er, room_get_name(room)) && !global.mp_rt_ended)
        {
            global.mp_rt_ended = 1;
            mp_rt_log("ROUTE END (end room)");
        }
        if (variable_global_exists("mp_rt_warpto") && is_array(global.mp_rt_warpto) && global.mp_rt_warpto[0] == room)
        {
            if (global.mp_rt_warpto[1] != -99999 && instance_exists(obj_mainchara))
            {
                obj_mainchara.x = global.mp_rt_warpto[1];
                obj_mainchara.y = global.mp_rt_warpto[2];
            }
            if (global.interact == 3)
                global.interact = 0;
            global.mp_rt_warpto = -1;
        }
        global.mp_rt_rdone = array_create(0);
        global.mp_rt_noclip = 0;
        global.mp_noclip = 0;
    }
    if (global.plot != global.mp_rt_plot)
    {
        mp_rt_log("plot " + string(global.mp_rt_plot) + " -> " + string(global.plot));
        global.mp_rt_plot = global.plot;
        global.mp_rt_prog = current_time;
        global.mp_rt_seen = [room_get_name(room)];
    }
    // A new dialogue box (cutscenes can run for minutes without a story step) counts as progress.
    var wid = instance_exists(obj_writer) ? obj_writer.id : -1;
    if (!variable_global_exists("mp_rt_wid"))
        global.mp_rt_wid = -1;
    if (wid != global.mp_rt_wid)
    {
        global.mp_rt_wid = wid;
        if (wid != -1)
            global.mp_rt_prog = current_time;
    }
    var inb = instance_exists(obj_battlecontroller);
    if (inb != global.mp_rt_inbattle)
    {
        global.mp_rt_inbattle = inb;
        global.mp_rt_prog = current_time;
        mp_rt_log(inb ? "battle start enc=" + string(global.encounterno) : "battle end");
        global.mp_rt_bpress = 0;
    }
    // In battle, every change of phase (menu / attack / enemy turn) counts as progress.
    if (inb && (global.mnfight * 10 + global.myfight) != global.mp_rt_hint)
    {
        global.mp_rt_hint = global.mnfight * 10 + global.myfight;
        global.mp_rt_prog = current_time;
    }
    if ((current_time - global.mp_rt_prog) > 60000 && (current_time - global.mp_rt_lastlog) > 60000)
    {
        global.mp_rt_lastlog = current_time;
        mp_rt_log("idle " + string(round((current_time - global.mp_rt_prog) / 1000)) + "s leg=" + (global.mp_rt_leg >= 0 ? global.mp_rt.legs[global.mp_rt_leg].id : "-") + " act=" + string(global.mp_rt_act) + " interact=" + string(global.interact) + " sst=" + string(global.mp_sstate) + " battle=" + string(inb) + " xy=" + (instance_exists(obj_mainchara) ? string(round(obj_mainchara.x)) + "," + string(round(obj_mainchara.y)) : "-") + " goal=" + string(global.mp_rt_goal[0]) + "," + string(global.mp_rt_goal[1]) + " path=" + string(global.mp_rt_pathi) + "/" + (global.mp_rt_path >= 0 ? string(path_get_number(global.mp_rt_path)) : "-") + " heldago=" + string(global.mp_frame - global.mp_rt_heldf) + " ui=" + string(global.mp_ui_open) + " rf=" + string(global.mp_room_frames));
    }
}

function mp_rt_choice()
{
    var f = global.mp_frame;
    with (obj_choicer_neo)
    {
        if (canchoose != 1 || choiced != 0)
            break;
        var want = 0;
        if (array_length(global.mp_rt_choices) > 0)
            want = global.mp_rt_choices[0];
        want = min(want, choicetotal);
        var dk = 3;
        if (want == 1)
            dk = 1;
        if (want == 2)
            dk = 2;
        if (want == 3)
            dk = 0;
        if (mychoice != want)
            global.input_held[dk] = 1;
        else if ((f mod 4) == 0)
        {
            global.input_pressed[4] = 1;
            if (array_length(global.mp_rt_choices) > 0)
                global.mp_rt_choices = mp_rt_rest(global.mp_rt_choices);
            mp_rt_log("choice " + string(want));
        }
    }
}

// Free roam: carry out the current leg.
function mp_rt_roam()
{
    var li = mp_rt_find_leg();
    if (li != global.mp_rt_leg)
    {
        global.mp_rt_leg = li;
        global.mp_rt_act = 0;
        global.mp_rt_actf = 0;
        global.mp_rt_prog = current_time;
        global.mp_rt_navfail = 0;
        if (li >= 0)
        {
            var L0 = global.mp_rt.legs[li];
            global.mp_rt_choices = mp_rt_copy(mp_rt_get(L0, "choices", -1));
            mp_rt_log("leg " + L0.id + " -> " + L0.room);
        }
        else
            mp_rt_log("no leg for this room/plot");
    }
    if (li < 0)
        return;
    var L = global.mp_rt.legs[li];
    if (mp_rt_get(L, "end", 0))
    {
        if (!global.mp_rt_ended)
        {
            global.mp_rt_ended = 1;
            mp_rt_log("ROUTE END " + L.id);
        }
        return;
    }
    if (room_get_name(room) != L.room)
    {
        var b = mp_rt_nav(L.room);
        if (is_array(b))
        {
            mp_rt_walk_box(b);
            return;
        }
        global.mp_rt_navfail += 1;
        if (global.mp_rt_navfail == 1)
            mp_rt_log("no door path to " + L.room);
        if (global.mp_rt_navfail == 600)
        {
            mp_rt_log("no door path to " + L.room + ": warping");
            var wp = mp_rt_get(L, "at", [-99999, 0]);
            mp_rt_warp(asset_get_index(L.room), wp[0], wp[1]);
        }
        return;
    }
    if (global.mp_room_frames < 20)
        return;
    var acts = mp_rt_get(L, "do", array_create(0));
    if (global.mp_rt_act >= array_length(acts))
    {
        // Nothing left to do but the story hasn't moved for 30 s: some scenes wait for the player
        // to take a step (the elevator). Step back and forth now and then.
        if ((current_time - global.mp_rt_prog) > 30000 && (global.mp_frame mod 90) < 8)
            global.input_held[(floor(global.mp_frame / 90) mod 2) == 0 ? 0 : 2] = 1;
        if (!mp_rt_leg_done(L.id))
        {
            array_push(global.mp_rt_done, L.id);
            mp_rt_log("leg done " + L.id);
        }
        if (mp_rt_get(L, "once", 0) == "room" && !mp_rt_in(global.mp_rt_rdone, L.id))
            array_push(global.mp_rt_rdone, L.id);
        return;
    }
    var a = acts[global.mp_rt_act];
    global.mp_rt_actf += 1;
    if (mp_rt_action(a, global.mp_rt_actf))
    {
        global.mp_rt_act += 1;
        global.mp_rt_actf = 0;
        global.mp_rt_prog = current_time;
        global.mp_rt_goal = [-1, -1];
    }
}

// One action; returns true when it is finished. t = frames spent on it.
function mp_rt_action(a, t)
{
    var k = a[0];
    switch (k)
    {
        case "walk":
            return mp_rt_walk(a[1], a[2], 3) || t > 900;
        case "to":
            // Walk into a box (trigger); finished once inside for a few frames.
            if (mp_rt_walk_box([a[1], a[2], a[3], a[4]]))
                global.mp_rt_wait += 1;
            if (global.mp_rt_wait > 6 || t > 900)
            {
                global.mp_rt_wait = 0;
                return true;
            }
            return false;
        case "door":
            // ["door", "room_name"]: take the door to that room (then the leg's room check takes over)
            var ds = mp_rt_get(global.mp_rt.doors, room_get_name(room), -1);
            if (is_array(ds))
            {
                for (var i = 0; i < array_length(ds); i++)
                {
                    if (ds[i][4] == a[1])
                    {
                        mp_rt_walk_box(ds[i]);
                        return false;
                    }
                }
            }
            return true;
        case "talk":
            // ["talk", x, y, dir]: walk there, face dir (0 down 1 right 2 up 3 left), press Z
            if (t < 2000 && !mp_rt_walk(a[1], a[2], 3))
                return false;
            if (global.mp_rt_wait < 3)
            {
                global.input_held[a[3]] = 1;
                global.input_pressed[a[3]] = 1;
                global.mp_rt_wait += 1;
                return false;
            }
            global.mp_rt_wait = 0;
            global.input_pressed[4] = 1;
            return true;
        case "waitfor":
            // ["waitfor", "obj"(, max frames)]: wait until an instance of obj exists (a scene creates it)
            var wo = asset_get_index(a[1]);
            if (wo >= 0 && instance_exists(wo))
                return true;
            if (t > (array_length(a) >= 3 ? a[2] : 1800))
            {
                mp_rt_log("waitfor: no " + a[1] + " after " + string(t) + " frames");
                return true;
            }
            return false;
        case "use":
            // ["use", "obj_name"(, x, y)]: the instance (nearest to x, y), from a free side; press Z
            return mp_rt_use(a, t);
        case "pick":
            // ["pick", "obj", "var", {"value": [x0, y0, x1, y1], ...}]: walk into the box for that
            // instance variable's value (e.g. the forest maze's right exit)
            var po = asset_get_index(a[1]);
            if (po < 0 || !instance_exists(po))
                return t > 60;
            var pv = string(variable_instance_get(instance_find(po, 0), a[2]));
            var pb = mp_rt_get(a[3], pv, -1);
            if (!is_array(pb))
            {
                if (t == 1)
                    mp_rt_log("pick: no box for " + a[2] + "=" + pv);
                return t > 60;
            }
            if (t == 1)
                mp_rt_log("pick " + a[2] + "=" + pv);
            mp_rt_walk_box(pb);
            return false;
        case "face":
            global.input_held[a[1]] = 1;
            return t > 2;
        case "press":
            // ["press", key index, times]
            if ((t mod 6) == 0)
                global.input_pressed[a[1]] = 1;
            return t >= (a[2] * 6);
        case "hold":
            // ["hold", dir, frames]
            global.input_held[a[1]] = 1;
            return t >= a[2];
        case "wait":
            return t >= a[1];
        case "waitplot":
            if ((t mod 8) == 0)
                global.input_pressed[4] = 1;
            return global.plot >= a[1] || t > 3000;
        case "flag":
            global.flag[a[1]] = a[2];
            mp_rt_log("set flag " + string(a[1]) + "=" + string(a[2]));
            return true;
        case "plot":
            global.plot = a[1];
            mp_rt_log("set plot " + string(a[1]));
            return true;
        case "atleast":
            // ["atleast", "gold", 40]: a global at least this (test starts that skip earning it)
            if (variable_global_get(a[1]) < a[2])
            {
                mp_rt_log("shortcut: " + a[1] + " " + string(variable_global_get(a[1])) + " -> " + string(a[2]));
                variable_global_set(a[1], a[2]);
            }
            return true;
        case "setvar":
            variable_global_set(a[1], a[2]);
            return true;
        case "warp":
            mp_rt_log("warp " + a[1]);
            mp_rt_warp(asset_get_index(a[1]), a[2], a[3]);
            return true;
        case "noclip":
            global.mp_noclip = a[1];
            return true;
        case "choice":
            global.mp_rt_choices = mp_rt_copy(a[1]);
            return true;
        case "log":
            mp_rt_log("note " + a[1]);
            return true;
        case "pos":
            // ["pos", x, y]: teleport within the room (obstacle rooms; logged as a shortcut)
            mp_rt_log("shortcut: teleport to " + string(a[1]) + "," + string(a[2]));
            with (obj_mainchara)
            {
                x = a[1];
                y = a[2];
            }
            with (obj_caterpillarchara)
            {
                x = a[1];
                y = a[2];
            }
            global.mp_rt_goal = [-1, -1];
            return true;
    }
    mp_rt_log("unknown action " + string(k));
    return true;
}

// Prepended to scr_interact (core.hook): the player pressed Z on an interactable.
function mp_route_interacted(inst)
{
    global.mp_rt_sawia = 1;
    if (variable_global_exists("mp_rt") && global.mp_rt_ok && mp_test_has("logobj"))
        mp_rt_log("interacted with " + object_get_name(inst.object_index));
}

// Interact with an object instance: stand next to it (a free side), face it, press Z.
function mp_rt_use(a, t)
{
    var o = asset_get_index(a[1]);
    if (o < 0 || !instance_exists(o))
    {
        mp_rt_log("use: no " + a[1] + " here");
        return true;
    }
    var px = obj_mainchara.x;
    var py = obj_mainchara.y;
    if (array_length(a) >= 4)
    {
        px = a[2];
        py = a[3];
    }
    var inst = instance_nearest(px, py, o);
    if (t == 1 || !variable_global_exists("mp_rt_usespot"))
    {
        // Feet box of the player relative to its origin.
        var m = [0, 0, 0, 0];
        with (obj_mainchara)
            m = [bbox_left - x, bbox_top - y, bbox_right - x, bbox_bottom - y];
        var cx = (inst.bbox_left + inst.bbox_right) / 2;
        var cy = (inst.bbox_top + inst.bbox_bottom) / 2;
        var mcx = (m[0] + m[2]) / 2;
        var mcy = (m[1] + m[3]) / 2;
        var spots = [[cx - mcx, inst.bbox_bottom + 3 - m[1], 2], [cx - mcx, inst.bbox_top - 3 - m[3], 0], [inst.bbox_left - 3 - m[2], cy - mcy, 1], [inst.bbox_right + 3 - m[0], cy - mcy, 3]];
        var tries = variable_global_exists("mp_rt_usetry") ? global.mp_rt_usetry : 0;
        // Rank the sides: reachable (a path exists) first, then nearer; the k-th try uses the k-th.
        if (global.mp_rt_gridroom != room || global.mp_rt_grid < 0)
            mp_rt_build_grid();
        if (global.mp_rt_path < 0)
            global.mp_rt_path = path_add();
        var usc = array_create(4, 0);
        var st = mp_rt_nearest_free(obj_mainchara.x, obj_mainchara.y);
        for (var k = 0; k < 4; k++)
        {
            var sp = spots[k];
            // Not free right next to it (a wall strip in between): back off up to 30 px.
            var bdxs = [0, 0, -1, 1];
            var bdys = [1, -1, 0, 0];
            var bdx = bdxs[k];
            var bdy = bdys[k];
            var st2 = 0;
            while (st2 <= 30 && !mp_rt_free(sp[0] + bdx * st2, sp[1] + bdy * st2))
                st2 += 2;
            if (st2 <= 30)
            {
                sp[0] += bdx * st2;
                sp[1] += bdy * st2;
                spots[k] = sp;
            }
            usc[k] = point_distance(obj_mainchara.x, obj_mainchara.y, sp[0], sp[1]);
            if (!mp_rt_free(sp[0], sp[1]))
                usc[k] += 200000;
            else if (!mp_grid_path(global.mp_rt_grid, global.mp_rt_path, st[0], st[1], sp[0], sp[1], 1))
                usc[k] += 100000;
            // ["use", obj, x, y, dir]: only from the side where I face dir (pushing a block that way)
            if (array_length(a) >= 5 && sp[2] != a[4])
                usc[k] += 500000;
        }
        var order = [0, 1, 2, 3];
        for (var p1 = 0; p1 < 4; p1++)
        {
            for (var p2 = p1 + 1; p2 < 4; p2++)
            {
                if (usc[order[p2]] < usc[order[p1]])
                {
                    var tmp = order[p1];
                    order[p1] = order[p2];
                    order[p2] = tmp;
                }
            }
        }
        var best = spots[order[tries mod 4]];
        global.mp_rt_usespot = [round(best[0]), round(best[1]), best[2]];
        global.mp_rt_sawia = 0;
        mp_rt_log("use " + a[1] + " bbox " + string(inst.bbox_left) + "," + string(inst.bbox_top) + "," + string(inst.bbox_right) + "," + string(inst.bbox_bottom) + " from " + string(global.mp_rt_usespot[0]) + "," + string(global.mp_rt_usespot[1]) + " facing " + string(global.mp_rt_usespot[2]) + " (try " + string(tries) + ")");
        global.mp_rt_usewait = 0;
    }
    var spot = global.mp_rt_usespot;
    if (!mp_rt_walk(spot[0], spot[1], 2) && t < 900)
        return false;
    global.mp_rt_usewait += 1;
    if (global.mp_rt_usewait < 4)
    {
        global.input_held[spot[2]] = 1;
        return false;
    }
    if (global.mp_rt_usewait == 5)
    {
        global.input_pressed[4] = 1;
        global.mp_rt_sawia = 0;
        mp_rt_log("use: Z at " + string(round(obj_mainchara.x)) + "," + string(round(obj_mainchara.y)));
    }
    if ((global.mp_rt_sawia && global.mp_rt_usewait > 5) || global.mp_rt_usewait > 20)
    {
        if (!global.mp_rt_sawia && t < 1500 && global.mp_rt_usetry < 7)
        {
            // Nothing happened: try another side.
            global.mp_rt_usetry = (variable_global_exists("mp_rt_usetry") ? global.mp_rt_usetry : 0) + 1;
            global.mp_rt_usespot = -1;
            global.mp_rt_actf = 0;
            return false;
        }
        if (!global.mp_rt_sawia)
            mp_rt_log("use " + a[1] + ": nothing happened, giving up");
        global.mp_rt_usetry = 0;
        return true;
    }
    return false;
}

// Client "follow": stay with the host.
function mp_rt_follow()
{
    if (!mp_on())
        return;
    var h = 0;
    if (global.mp_role == 1)
        h = mp_goto_target();
    if (h < 0 || !global.mp_pconn[h])
        return;
    var hr = global.mp_proom[h];
    if (hr != room)
    {
        var b = -1;
        if (hr >= 0 && room_exists(hr))
            b = mp_rt_nav(room_get_name(hr));
        if (is_array(b) && global.mp_rt_navfail < 600)
        {
            global.mp_rt_navfail += 1;
            mp_rt_walk_box(b);
            return;
        }
        global.mp_rt_navfail += 1;
        if ((global.mp_rt_navfail mod 300) == 150)
        {
            mp_rt_log("follow: going to the host (F8)");
            mp_go_to_player(h);
        }
        return;
    }
    global.mp_rt_navfail = 0;
    // (mp_pix/piy: the host's player position; mp_px/py is where its sprite is drawn.)
    if (point_distance(obj_mainchara.x, obj_mainchara.y, global.mp_pix[h], global.mp_piy[h]) > 50)
        mp_rt_walk(round(global.mp_pix[h]), round(global.mp_piy[h]), 30);
}

// ---------------------------------------------------------------- battle

// What this character does this turn: "fight", "act:<n>", "spare", "magic:<n>", "defend".
function mp_rt_cmd(chr)
{
    var pol = mp_rt_get(global.mp_rt, "battle", -1);
    var cmd = "fight";
    if (is_struct(pol))
    {
        cmd = mp_rt_get(pol, "default", "fight");
        var e = mp_rt_get(mp_rt_get(pol, "enc", -1), string(global.encounterno), -1);
        if (is_struct(e))
            cmd = mp_rt_get(e, string(chr), mp_rt_get(e, "all", cmd));
        else if (is_string(e))
            cmd = e;
        // Low HP: the route's healer heals (policy "heal": {char: command}, e.g. Ralsei "magic:0").
        var heal = mp_rt_get(pol, "heal", -1);
        if (is_struct(heal) && is_string(mp_rt_get(heal, string(chr), -1)) && global.tension >= 32 * 2.5)
        {
            for (var i = 0; i < 3; i++)
            {
                var c = global.char[i];
                if (c != 0 && global.hp[c] < global.maxhp[c] * 0.35)
                    return mp_rt_get(heal, string(chr), cmd);
            }
        }
    }
    return cmd;
}

function mp_rt_grid_nav(coord, want)
{
    // 2-column menus (ACT list, spells): index = row * 2 + column.
    if (coord == want)
        return 4;
    if (floor(want / 2) > floor(coord / 2))
        return 0;
    if (floor(want / 2) < floor(coord / 2))
        return 2;
    return (want mod 2) > (coord mod 2) ? 1 : 3;
}

function mp_rt_battle()
{
    var f = global.mp_frame;
    // Bullet phase: dodge.
    if (global.mnfight == 2 && instance_exists(obj_heart))
    {
        mp_rt_dodge();
        return;
    }
    // Attack bars: press when one of my bolts is on the line.
    if (instance_exists(obj_attackpress))
    {
        var hit = false;
        with (obj_attackpress)
        {
            for (var i = 0; i < bolttotal; i++)
            {
                if (boltalive[i] == 1)
                {
                    var c = boltframe[i] - boltx;
                    if (c <= 1 && c >= -2)
                        hit = true;
                }
            }
        }
        if (hit && f >= global.mp_rt_bpress + 2)
        {
            global.input_pressed[4] = 1;
            global.mp_rt_bpress = f;
        }
        return;
    }
    // Menus: one press every 6 frames (the multiplayer replay keeps at least 5 frames between presses).
    if (f < global.mp_rt_bpress + 6)
        return;
    if (global.myfight != 0 || global.mnfight != 0)
    {
        // Enemy dialogue / battle text: Z.
        if ((f mod 6) == 0)
            global.input_pressed[4] = 1;
        return;
    }
    var ct = global.charturn;
    var chr = global.char[ct];
    var bm = global.bmenuno;
    var cmd = mp_rt_cmd(chr);
    var st = string(bm) + ":" + string(ct) + ":" + string(global.bmenucoord[bm][ct]);
    if (st == global.mp_rt_bstate)
        global.mp_rt_bsame += 1;
    else
        global.mp_rt_bsame = 0;
    global.mp_rt_bstate = st;
    var key = 4;
    var cp = string_pos(":", cmd);
    var cname = cp > 0 ? string_copy(cmd, 1, cp - 1) : cmd;
    var carg = cp > 0 ? real(string_delete(cmd, 1, cp)) : 0;
    if (global.mp_rt_bsame > 8)
    {
        // The menu doesn't take it (no TP, nothing to ACT): back out and fight instead.
        key = 5;
        cname = "fight";
        if (global.mp_rt_bsame > 12)
            global.mp_rt_bsame = 0;
    }
    else if (bm == 0)
    {
        var want = 0;
        if (cname == "act" || cname == "magic")
            want = 1;
        if (cname == "item")
            want = 2;
        if (cname == "spare")
            want = 3;
        if (cname == "defend")
            want = 4;
        if (global.bmenucoord[0][ct] != want)
            key = 1;
    }
    else if (bm == 9 || bm == 2)
    {
        key = mp_rt_grid_nav(global.bmenucoord[bm][ct], carg);
    }
    else if (bm == 4)
        key = 5;
    global.input_pressed[key] = 1;
    global.mp_rt_bpress = f;
}

// SOUL: move away from the nearest bullets, drift back to the middle of the box.
function mp_rt_dodge()
{
    if (mp_test_has("nododge"))
        return;
    var h = instance_find(obj_heart, 0);
    var hx = h.x + 10;
    var hy = h.y + 10;
    var fx = 0;
    var fy = 0;
    with (obj_collidebullet)
    {
        if (!visible && image_alpha <= 0)
            continue;
        var bx = (bbox_left + bbox_right) / 2;
        var by = (bbox_top + bbox_bottom) / 2;
        var d = point_distance(hx, hy, bx, by);
        var rad = 60 + max(bbox_right - bbox_left, bbox_bottom - bbox_top) / 2;
        if (d < rad && d > 0.1)
        {
            var w = (rad - d) / rad;
            fx += ((hx - bx) / d) * w * w * 4;
            fy += ((hy - by) / d) * w * w * 4;
        }
    }
    var cx = hx;
    var cy = hy;
    if (instance_exists(obj_growtangle))
    {
        cx = obj_growtangle.x;
        cy = obj_growtangle.y;
    }
    fx += (cx - hx) / 150;
    fy += (cy - hy) / 150;
    if (fx > 0.12)
        global.input_held[1] = 1;
    else if (fx < -0.12)
        global.input_held[3] = 1;
    if (fy > 0.12)
        global.input_held[0] = 1;
    else if (fy < -0.12)
        global.input_held[2] = 1;
}
