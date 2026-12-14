// DELTARUNE Multiplayer - story battles happen once (GitHub issues #1 and #2).
//
// A boss or other story battle is started by a story controller of the room (Chapter 1 `obj_*event`
// objects and K. Round's obj_checker_animtest, Chapter 2+ objects that run a cutscene master), and
// every player's game has its own copy of that controller. The story value that says "this fight is
// over" (usually `plot`) is only written at the very end of the scene after the battle, in the game
// of the player who started it (the leader). Until then, any other copy of the controller - one that
// kept running under a battle someone was pulled into, or a fresh one in a room the mod entered
// again (rebuilt after the battle, refreshed, F8) - starts the same battle again, and its battle
// pull drags everyone into it again.
//
// So every story battle is recorded and shared (message 37): room, encounter, story progress, leader,
// state (1 running, 2 won, 3 settled = the leader's story after it has finished and its changes
// went out). While a record is not settled:
//  * a second battle never starts in a game that was pulled into one (mp_encounter_start),
//  * the same encounter is not started again in that room (also for 10 s after settling),
//  * battle pulls for it are ignored,
//  * players other than the leader have the room's story-battle controllers removed when they are
//    in that room (mp_sb_tick), and a pulled player watches the leader's post-battle story,
//  * the room is not rebuilt after the battle until it has settled (mp_postbattle_tick).
// Records go when the story is rewound past them, a save is loaded, the battle is lost (Game Over),
// or the leader leaves the session.

function mp_sb_init()
{
    global.mp_sb = [];            // records: {rm, enc, plot, lead, st, t, rogue}
    global.mp_sb_hist = [];       // won story battles: [rm, enc, plot] (until a save is loaded)
    global.mp_enc_story = 0;      // the last encounter that started here was a story battle
    global.mp_enc_src = "";
    global.mp_b_story = 0;        // the battle on screen is a story battle
    global.mp_b_pulled = 0;       // ... that I was pulled into
    global.mp_b_lead = -1;        // ... started by this player
    global.mp_b_room = -1;        // ... in this room
    global.mp_sb_settle = 0;
    global.mp_sb_cleanup = 0;
    global.mp_sb_endwait = 0;     // when the leader's story battle ended while mine still runs
    global.mp_sb_names = mp_sb_trigger_objects();
}

// Story-battle controllers that do not follow the `obj_*event*` / `obj_*scene*` naming or that run
// without a cutscene master, per chapter (see TODO.md "Story battles"). They are removed together
// with cutscenes when a player is pulled into a battle, and kept from restarting a won fight.
function mp_sb_trigger_objects()
{
    var n = [];
    switch (global.mp_chapter)
    {
        case 1:
            n = ["obj_checker_animtest", "obj_darkcastle_event", "obj_hathyfightevent", "obj_jokerbattleevent", "obj_kingcutscene", "obj_lancerbattle2_event", "obj_rurus_checker_event", "obj_scarelancerevent", "obj_susieandlancer_event", "obj_tutorialbattleevent"];
            break;
        case 2:
            n = ["obj_berdly_encounter_setup", "obj_ch2_city05", "obj_ch2_city_berdly", "obj_ch2_cyber01", "obj_ch2_room_mansion_kitchen", "obj_ch2_scene21_loop", "obj_ch2_scene25", "obj_ch2_scene26", "obj_ch2_scene9", "obj_ch2_sceneex2", "obj_fountainkris_ch2_sideb"];
            break;
        case 3:
            n = ["obj_ch3_BTB06", "obj_ch3_GSD01", "obj_ch3_PTB02", "obj_room_green_room", "obj_room_teevie_chef"];
            break;
        case 4:
            n = ["obj_ch4_DCA08D", "obj_dw_church_arena", "obj_dw_church_darkmaze", "obj_dw_churchb_gallery", "obj_dw_churchb_nongerson", "obj_dw_churchb_prophecyencounter", "obj_dw_churchc_titanclimb1_post", "obj_dw_churchc_titanclimb2_post"];
            break;
        case 5:
            n = ["obj_ch5_DW29", "obj_ch5_DWCL03", "obj_ch5_DWCR03", "obj_dw_cliff_sethaqua_battle", "obj_dw_garden_aqua", "obj_dw_pink_encounter", "obj_dw_post_fountain_close", "obj_dw_fcastle_seth_encounter", "obj_dw_fcastle_ultradash", "obj_dw_fcastle_sandtrap_shihat"];
            break;
    }
    var o = [];
    for (var i = 0; i < array_length(n); i++)
    {
        var a = asset_get_index(n[i]);
        if (a >= 0 && object_exists(a))
            array_push(o, a);
    }
    return o;
}

function mp_sb_is_trigger(obj)
{
    for (var i = 0; i < array_length(global.mp_sb_names); i++)
    {
        if (obj == global.mp_sb_names[i])
            return true;
    }
    return false;
}

// Story controllers by name (what mp_kill_scenes and Chapter 1's event scan look for).
function mp_story_obj_name(nm)
{
    if (string_pos("obj_", nm) != 1 || string_pos("obj_mp_", nm) == 1)
        return false;
    return string_pos("scene", nm) > 0 || string_pos("event", nm) > 0 || mp_sb_is_trigger(asset_get_index(nm));
}

function mp_sb_find(rm, enc)
{
    for (var i = 0; i < array_length(global.mp_sb); i++)
    {
        var r = global.mp_sb[i];
        if (r.rm == rm && r.enc == enc)
            return r;
    }
    return -1;
}

// Adds or updates a record (a state only ever goes up, except through mp_sb_drop).
function mp_sb_set(rm, enc, plot, lead, st)
{
    var r = mp_sb_find(rm, enc);
    if (!is_struct(r))
    {
        r = { rm: rm, enc: enc, plot: plot, lead: lead, st: 0, t: current_time, rogue: 0 };
        array_push(global.mp_sb, r);
        if (array_length(global.mp_sb) > 16)
            array_delete(global.mp_sb, 0, 1);
    }
    if (st > r.st)
    {
        r.st = st;
        r.t = current_time;
        mp_log("story battle enc=" + string(enc) + " in " + room_get_name(rm) + " plot=" + string(plot) + " leader=" + string(lead) + " state=" + string(st));
    }
    if (st >= 2)
        mp_sb_hist_add(rm, enc, plot);
    return r;
}

function mp_sb_hist_add(rm, enc, plot)
{
    for (var i = 0; i < array_length(global.mp_sb_hist); i++)
    {
        var h = global.mp_sb_hist[i];
        if (h[0] == rm && h[1] == enc)
        {
            h[@ 2] = max(h[2], plot);
            return;
        }
    }
    array_push(global.mp_sb_hist, [rm, enc, plot]);
    if (array_length(global.mp_sb_hist) > 64)
        array_delete(global.mp_sb_hist, 0, 1);
}

function mp_sb_drop(r, why)
{
    for (var i = array_length(global.mp_sb) - 1; i >= 0; i--)
    {
        if (global.mp_sb[i] == r)
        {
            mp_log("story battle record enc=" + string(r.enc) + " in " + room_get_name(r.rm) + " dropped: " + why);
            array_delete(global.mp_sb, i, 1);
        }
    }
}

function mp_sb_clear(why)
{
    if (!variable_global_exists("mp_sb"))
        return;
    if (array_length(global.mp_sb) > 0)
        mp_log("story battle records cleared: " + why);
    global.mp_sb = [];
    if (why == "save loaded")
        global.mp_sb_hist = [];
}

function mp_sb_send(r)
{
    if (!mp_on())
        return;
    mp_begin(37);
    mp_wu16(r.rm);
    mp_ws16(r.enc);
    mp_wval(r.plot);
    mp_wu8(r.lead);
    mp_wu8(r.st);
    mp_send();
}

// Joining: the host tells the newcomer about the story battles that are still going on.
function mp_sb_send_all(p)
{
    for (var i = 0; i < array_length(global.mp_sb); i++)
    {
        var r = global.mp_sb[i];
        mp_begin(37);
        mp_wu16(r.rm);
        mp_ws16(r.enc);
        mp_wval(r.plot);
        mp_wu8(r.lead);
        mp_wu8(r.st);
        mp_send_to(p);
    }
}

function mp_sb_recv(from, b)
{
    var rm = buffer_read(b, buffer_u16);
    var enc = buffer_read(b, buffer_s16);
    var plot = mp_rval(b);
    var lead = buffer_read(b, buffer_u8);
    var st = buffer_read(b, buffer_u8);
    if (st == 255)
    {
        mp_sb_clear("story tool");
        return;
    }
    if (!room_exists(rm))
        return;
    if (st == 0)
    {
        var r0 = mp_sb_find(rm, enc);
        if (is_struct(r0))
            mp_sb_drop(r0, "lost (Game Over)");
        return;
    }
    mp_sb_set(rm, enc, plot, lead, st);
}

// Not settled yet, or settled less than 10 s ago: the same encounter in this room is a repeat.
function mp_sb_blocks(r)
{
    return r.st == 1 || r.st == 2 || (r.st == 3 && (current_time - r.t) < 10000);
}

// A record for my room whose leader's story is still going on.
function mp_sb_unsettled_here()
{
    for (var i = 0; i < array_length(global.mp_sb); i++)
    {
        var r = global.mp_sb[i];
        if (r.rm == room && r.st >= 1 && r.st <= 2)
            return true;
    }
    return false;
}

// The object whose code is creating obj_encounterbasic right now (from the call stack: `other` is not
// the creator in a Create event in these games), or -1.
function mp_enc_creator()
{
    var cs = debug_get_callstack(16);
    for (var i = 0; i < array_length(cs); i++)
    {
        var s = cs[i];
        if (!is_string(s) || string_pos("gml_Object_", s) != 1)
            continue;
        s = string_delete(s, 1, 11);
        var cut = string_pos(" ", s);
        if (cut > 0)
            s = string_copy(s, 1, cut - 1);
        cut = string_pos(":", s);
        if (cut > 0)
            s = string_copy(s, 1, cut - 1);
        // "obj_name_Step_0" -> the longest prefix that is an object
        var o = -1;
        var t = s;
        while (string_pos("_", t) > 0)
        {
            var k = string_last_pos("_", t);
            t = string_copy(t, 1, k - 1);
            var a = asset_get_index(t);
            if (a >= 0 && asset_get_type(t) == asset_object)
            {
                o = a;
                break;
            }
        }
        if (o >= 0 && o != obj_encounterbasic && o != obj_battlecontroller)
            return o;
        if (o == obj_encounterbasic && object_index == obj_battlecontroller)
            return o;
    }
    return -1;
}

function mp_obj_is(obj, nm)
{
    var a = asset_get_index(nm);
    return a >= 0 && (obj == a || object_is_ancestor(obj, a));
}

// Prepended to obj_battlecontroller's Create: most battles come from obj_encounterbasic (already
// checked there), but some story controllers create the battle controller directly (Chapter 1
// Lancer in the prison and Susie & Lancer, Chapter 2 Berdly and Rouxls).
function mp_battlectl_start()
{
    if (!variable_global_exists("mp_inited"))
        return false;
    var obj = mp_enc_creator();
    if (obj == obj_encounterbasic)
        return false;
    return mp_encounter_check(obj);
}

// Prepended to obj_encounterbasic's Create (most battles in every chapter start with one).
// Returns true when this battle must not start.
function mp_encounter_start()
{
    if (!variable_global_exists("mp_inited"))
        return false;
    return mp_encounter_check(mp_enc_creator());
}

function mp_encounter_check(obj)
{
    var nm = obj >= 0 ? object_get_name(obj) : "?";
    // Overworld enemies (and the mod's own invisible one that starts a pulled battle) are not story.
    var enemy = obj >= 0 && (mp_obj_is(obj, "obj_testoverworldenemy") || mp_obj_is(obj, "obj_chaseenemy") || mp_obj_is(obj, "obj_overworldenemy_parent"));
    global.mp_enc_story = !enemy;
    global.mp_enc_src = nm;
    if (!mp_on())
        return false;
    var why = "";
    if (global.mp_battle_pulled && ((obj >= 0 && obj != obj_testoverworldenemy) || (obj < 0 && mp_in_battle_scene_other())))
    {
        // I was pulled into someone's battle: that is the battle. A copy of the story that is still
        // running here (or anything else) must not start another one on top of it.
        why = "I was pulled into a battle";
    }
    else if (!enemy && !global.mp_battle_pulled)
    {
        var r = mp_sb_find(room, global.encounterno);
        if (is_struct(r) && r.st >= 2 && mp_sb_blocks(r))
        {
            why = "already won (leader " + string(r.lead) + ")";
            r.rogue = 1;
        }
    }
    if (why == "")
    {
        mp_log("ENCOUNTER enc=" + string(global.encounterno) + " by " + nm + " story=" + string(global.mp_enc_story) + " room=" + room_get_name(room) + " plot=" + string(global.plot));
        if (!enemy && !global.mp_battle_pulled)
        {
            var r2 = mp_sb_set(room, global.encounterno, global.plot, global.mp_myid, 1);
            mp_sb_send(r2);
        }
        return false;
    }
    mp_log("BATTLE-BLOCKED enc=" + string(global.encounterno) + " by " + nm + ": " + why);
    // The story controller that tried it goes (it would carry on with its scene over the battle).
    if (obj >= 0 && !enemy && string_pos("obj_mp_", nm) != 1)
    {
        with (obj)
        {
            if (variable_instance_exists(id, "cutscene_master") && cutscene_master != noone && instance_exists(cutscene_master))
            {
                with (cutscene_master)
                    instance_destroy();
            }
            instance_destroy();
        }
    }
    // Outside a battle: the scene may have hidden the party and left battle backdrops and markers.
    if (!mp_in_battle_scene_other())
    {
        global.mp_sb_cleanup = 3;
        global.mp_postbattle = 45;
    }
    return true;
}

// A battle already on screen, other than the one being created right now (runs as that instance).
function mp_in_battle_scene_other()
{
    var bc = instance_number(obj_battlecontroller) - (object_index == obj_battlecontroller ? 1 : 0);
    var eb = instance_number(obj_encounterbasic) - (object_index == obj_encounterbasic ? 1 : 0);
    return bc > 0 || eb > 0;
}

// obj_battlecontroller Create (from mp_battle_created).
function mp_sb_battle_created()
{
    global.mp_b_room = room;
    global.mp_b_pulled = global.mp_battle_pulled;
    if (!global.mp_battle_pulled)
    {
        global.mp_b_story = global.mp_enc_story;
        global.mp_b_lead = global.mp_myid;
    }
    // Chapter 1 Susie vs Lancer (castle prison): the scene adds a hidden Kris next to the battle,
    // which Lancer's attacks use. A player pulled into it never runs that scene, so add it here.
    var hk = asset_get_index("obj_herokris");
    if (global.mp_battle_pulled && global.mp_chapter == 1 && global.encounterno == 20 && hk >= 0 && !instance_exists(hk))
    {
        with (instance_create(camera_get_view_x(view_camera[0]) + 640, camera_get_view_y(view_camera[0]) - 20, hk))
            visible = 0;
        mp_log("added the hidden Kris of the Susie vs Lancer battle");
    }
}

// End of a battle in my game (from mp_battle_ended).
function mp_sb_battle_ended()
{
    var story = global.mp_b_story;
    var pulled = global.mp_b_pulled;
    var lead = global.mp_b_lead;
    var brm = global.mp_b_room >= 0 ? global.mp_b_room : room;
    global.mp_b_room = -1;
    global.mp_b_story = 0;
    global.mp_b_pulled = 0;
    global.mp_b_lead = -1;
    if (!story)
        return;
    var r = mp_sb_find(brm, global.mp_bid);
    if (global.mp_gameover)
    {
        // Lost: the fight is played again after Continue.
        if (is_struct(r))
        {
            mp_sb_drop(r, "lost (Game Over)");
            if (lead == global.mp_myid)
            {
                mp_begin(37);
                mp_wu16(brm);
                mp_ws16(global.mp_bid);
                mp_wval(global.plot);
                mp_wu8(lead);
                mp_wu8(0);
                mp_send();
            }
        }
        return;
    }
    if (!is_struct(r))
        r = mp_sb_set(brm, global.mp_bid, global.plot, lead, 2);
    else
        mp_sb_set(r.rm, r.enc, r.plot, r.lead, 2);
    if (r.lead == global.mp_myid)
    {
        mp_sb_send(r);
        global.mp_sb_settle = 0;
        return;
    }
    // Pulled into someone's story battle: their story carries on after it in their game (mine was cut
    // short). Watch it like a cutscene, and go where it ends, instead of walking around in a room
    // whose story still says "before the fight".
    var L = r.lead;
    if (pulled && L >= 0 && L < 8 && L != global.mp_myid && global.mp_pconn[L] && (global.mp_pstate[L] & 7) != 0 && global.mp_sstate == 0)
    {
        mp_log("watching " + global.mp_pname[L] + "'s story after the battle");
        global.mp_slead = L;
        global.mp_sstate = 4;
        global.mp_lead_free = 0;
        global.mp_watch_text = "";
        global.mp_wait = -1;
    }
}

// Every frame (mp_sync_tick).
// A story battle I was pulled into whose leader won it, but mine is still running: some bosses end
// through their scene (Chapter 1 Susie vs Lancer: Lancer tells the castle prison scene, which closes
// the battle), and a pulled player has no scene, so their battle would never end. Give it a few
// seconds to end on its own (victory screen, lag), then end it the game's way; what follows is the
// leader's scene, watched like after any story battle (mp_sb_battle_ended).
function mp_sb_pulled_battle_tick()
{
    var r = -1;
    if (global.mp_b_active && global.mp_b_pulled && global.mp_b_story && instance_exists(obj_battlecontroller))
        r = mp_sb_find(global.mp_b_room, global.encounterno);
    if (!is_struct(r) || r.st < 2 || r.lead == global.mp_myid || obj_battlecontroller.victoried == 1)
    {
        global.mp_sb_endwait = 0;
        return;
    }
    if (global.mp_sb_endwait == 0)
    {
        global.mp_sb_endwait = current_time;
        return;
    }
    if (current_time - global.mp_sb_endwait < 5000)
        return;
    global.mp_sb_endwait = 0;
    mp_log("story battle enc=" + string(global.encounterno) + " ended in the leader's game but not here: ending it");
    if (global.specialbattle == 1)
        global.specialbattle = 0;
    with (obj_battlecontroller)
        scr_endcombat();
    with (obj_battlecontroller)
        instance_destroy();
    // Ending it mid-turn leaves that turn's bullets: one hitting the SOUL after this crashed in
    // scr_damage on the heroes' battle instances, already gone (Chapter 1 King, a client that
    // rejoined during the fight). Remove them, and a few seconds of the game's own invulnerability
    // (scr_damage does nothing while global.inv >= 0; counted down in the overworld too) for any the
    // turn's bullet makers still make.
    var cb = asset_get_index("obj_collidebullet");
    if (cb >= 0)
        with (cb)
            instance_destroy();
    if (variable_global_exists("inv"))
        global.inv = max(global.inv, 90);
}

function mp_sb_tick()
{
    mp_sb_pulled_battle_tick();
    if (global.mp_sb_cleanup > 0)
    {
        global.mp_sb_cleanup -= 1;
        if (global.mp_sb_cleanup == 0 && !mp_in_battle_scene())
        {
            // (What a removed controller started is not a cutscene of mine.)
            global.mp_classify = 0;
            with (obj_battleback)
                instance_destroy();
            if (global.interact != 0 && global.mp_sstate == 0 && !global.mp_warp_pending && !instance_exists(obj_writer) && !instance_exists(obj_dialoguer) && !mp_cutscene_running())
                global.interact = 0;
            with (obj_mainchara)
                visible = 1;
            with (obj_caterpillarchara)
                visible = 1;
        }
    }
    var battle = mp_in_battle_scene();
    for (var i = array_length(global.mp_sb) - 1; i >= 0; i--)
    {
        var r = global.mp_sb[i];
        if (variable_global_exists("plot") && global.plot < r.plot)
        {
            mp_sb_drop(r, "story rewound");
            continue;
        }
        if (r.lead != global.mp_myid && (r.lead >= 8 || !global.mp_pconn[r.lead]))
        {
            mp_sb_drop(r, "leader left");
            continue;
        }
        if (r.st == 3 && (current_time - r.t) > 10000)
        {
            mp_sb_drop(r, "settled");
            continue;
        }
        if ((current_time - r.t) > 900000)
        {
            mp_sb_drop(r, "too old");
            continue;
        }
        // Leader: the story after the battle has finished once I am walking around freely again
        // (no cutscene, no story event of this room still moving) for 2 s, and the story moved on
        // (plot), or I left the room, or the room's story-battle controller is gone. Everyone else
        // then has the story state that says the fight is over. (A controller that is still there
        // with the plot unchanged may be stuck halfway: then the fight stays guarded.)
        if (r.lead == global.mp_myid && r.st == 2)
        {
            var moved_on = (variable_global_exists("plot") && global.plot > r.plot) || room != r.rm || !mp_sb_trigger_here();
            var calm = moved_on && !battle && global.interact == 0 && global.mp_sstate == 0 && !global.mp_warp_pending && global.mp_warp_delay <= 0 && !mp_room_event_active();
            if (calm)
                global.mp_sb_settle += 1;
            else
                global.mp_sb_settle = 0;
            if (global.mp_sb_settle > 60)
            {
                global.mp_sb_settle = 0;
                mp_vars_send_changes(true);
                mp_sb_set(r.rm, r.enc, r.plot, r.lead, 3);
                mp_sb_send(r);
            }
        }
        // Not the leader, in that room, its story still going on (or a repeat was just stopped here):
        // the room's own story-battle controllers must not start the fight again.
        if (!battle && mp_sb_guarded_here(r))
            mp_sb_kill_triggers();
    }
}

function mp_sb_guarded_here(r)
{
    return r.rm == room && !global.mp_battle_pulled && ((r.lead != global.mp_myid && r.st <= 2) || r.rogue) && mp_sb_blocks(r);
}

// Room Start (before any object of the room has run a Step): a guarded room's story-battle
// controllers go before they hide the party or take control.
function mp_sb_room_start()
{
    if (!variable_global_exists("mp_sb") || !mp_on())
        return;
    for (var i = 0; i < array_length(global.mp_sb); i++)
    {
        if (mp_sb_guarded_here(global.mp_sb[i]))
        {
            mp_sb_kill_triggers();
            return;
        }
    }
}

// One of the listed story-battle controllers is in the room.
function mp_sb_trigger_here()
{
    for (var i = 0; i < array_length(global.mp_sb_names); i++)
    {
        if (instance_exists(global.mp_sb_names[i]))
            return true;
    }
    return false;
}

// Removes this room's story-battle controllers (and their cutscenes). Not while a battle is on.
// (Runs every frame while it applies: only the listed objects, and a full scan only when a
// cutscene master exists.)
function mp_sb_kill_triggers()
{
    global.mp_sb_killed = "";
    for (var i = 0; i < array_length(global.mp_sb_names); i++)
    {
        with (global.mp_sb_names[i])
        {
            if (variable_instance_exists(id, "cutscene_master") && cutscene_master != noone && instance_exists(cutscene_master))
            {
                with (cutscene_master)
                    instance_destroy();
            }
            global.mp_sb_killed += " " + object_get_name(object_index);
            instance_destroy();
        }
    }
    if (mp_cutscene_master_exists())
    {
        with (all)
        {
            if (variable_instance_exists(id, "cutscene_master") && cutscene_master != noone && instance_exists(cutscene_master) && string_pos("obj_mp_", object_get_name(object_index)) != 1)
            {
                with (cutscene_master)
                    instance_destroy();
                global.mp_sb_killed += " " + object_get_name(object_index);
                instance_destroy();
            }
        }
    }
    if (global.mp_sb_killed != "")
    {
        mp_log("story battle not repeated here: removed" + global.mp_sb_killed);
        global.mp_sb_cleanup = 2;
    }
}

// A battle pull for a story battle that has already been won (or that comes from a player who is
// behind in the story) is a repeat: don't join it.
function mp_sb_pull_repeat(rm, enc, plot, story)
{
    if (!story)
        return false;
    var r = mp_sb_find(rm, enc);
    if (is_struct(r) && r.st >= 2 && mp_sb_blocks(r))
        return true;
    if (variable_global_exists("plot") && plot < global.plot)
    {
        for (var i = 0; i < array_length(global.mp_sb_hist); i++)
        {
            var h = global.mp_sb_hist[i];
            if (h[0] == rm && h[1] == enc)
                return true;
        }
    }
    return false;
}
