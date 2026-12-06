-- Plugin Manager -- the pure stages, the project edge against a fake REAPER,
-- and panel frames against a stub ImGui.
--
-- No project, no ImGui, no audio. Name handling and the search are functions of
-- strings; Config and Apply are driven through a fake `reaper` table swapped in
-- for the duration, so nothing here reads or writes the user's settings and no
-- plugin lands on a real track. Apply against the REAL project is
-- verify_in_reaper.lua.
--
-- There is no system lua on this machine, so this runs inside the already
-- running REAPER via tools/run_tests.py. That is why the os.exit call is
-- guarded: REAPER's embedded Lua has no os.exit, and unguarded this file would
-- die on its own reporting line when run from the Actions list.

local src = debug.getinfo(1, "S").source:match("^@(.+)$")
local dir = src:match("^(.*[/\\])") or "./"
local root = dir:gsub("test[/\\]$", "")
package.path = root .. "?.lua;" .. root .. "test/?.lua;" .. package.path

local Config   = require "pm.config"
local Fxlist   = require "pm.fxlist"
local Apply    = require "pm.apply"
local Instance = require "pm.instance"
local Focus    = require "pm.focus"
local Window   = require "pm.window"
local Gate     = require "pm.gate"
local Palette  = require "pm.palette"
local Tile     = require "pm.tile"
local UI       = require "pm.ui"
local Frame    = require "ui_frame"

local pass, fail = 0, 0

local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
  else
    fail = fail + 1
    print(string.format("FAIL  %s%s", name, extra and ("  -- " .. extra) or ""))
  end
end

-- Anything that stops the run counts as a failure, not as "nothing to check".
local function bail(msg)
  fail = fail + 1
  print("FAIL  " .. msg)
end

-- Runs fn with `reaper` replaced, and puts the real one back whether or not fn
-- raised -- a test that left a fake behind would break every suite after it.
local REAL = reaper
local function with_reaper(fake, fn)
  _G.reaper = fake
  local good, err = pcall(fn)
  _G.reaper = REAL
  if not good then bail("raised: " .. tostring(err)) end
end

-------------------------------------------------------------------- fxlist

local function same(a, b) return a == b end

do
  local tag, rest = Fxlist.split("VST3: Pro-Q 3 (FabFilter)")
  ok(tag == "VST3" and rest == "Pro-Q 3 (FabFilter)", "split: tag and the rest")
  tag, rest = Fxlist.split("JS: utility/volume")
  ok(tag == "JS" and rest == "utility/volume", "split: JS has no vendor bracket")
  tag, rest = Fxlist.split("ReaEQ")
  ok(tag == "" and rest == "ReaEQ", "split: no tag leaves the name whole")
  tag, rest = Fxlist.split("VST: Re: Verb (X)")
  ok(tag == "VST" and rest == "Re: Verb (X)", "split: only the first colon counts")
  tag, rest = Fxlist.split("")
  ok(tag == "" and rest == "", "split: empty")

  ok(same(Fxlist.short("VST3: Pro-Q 3 (FabFilter)"), "Pro-Q 3"),
     "short drops the vendor")
  ok(same(Fxlist.short("VST: ReaComp (Cockos)"), "ReaComp"), "short: ReaComp")
  ok(same(Fxlist.short("JS: utility/volume"), "utility/volume"),
     "short keeps a JS path")
  ok(same(Fxlist.short("VST: (Dry)"), "(Dry)"),
     "short keeps a name that is only a bracket")
  ok(same(Fxlist.short("VST3: Comp (Mono) (Vendor)"), "Comp (Mono)"),
     "short drops only the LAST bracket")
  ok(same(Fxlist.short("CLAP: Surge XT (Surge Synth Team)"), "Surge XT"),
     "short: CLAP")

  ok(same(Fxlist.label("VST3: Pro-Q 3 (FabFilter)"), "Pro-Q 3  [VST3]"),
     "label carries the format")
  ok(same(Fxlist.label(""), ""), "label of nothing is nothing")
  ok(Fxlist.label("VST: ReaEQ (Cockos)") ~= Fxlist.label("VST3: ReaEQ (Cockos)"),
     "VST and VST3 twins read differently")
end

do
  local rows = {
    { name = "VST3: Pro-Q 3 (FabFilter)" },
    { name = "VST3: Pro-C 2 (FabFilter)" },
    { name = "VST: ReaComp (Cockos)" },
    { name = "JS: utility/volume" },
    { name = "VST: Comp+ (Odd)" },
  }
  local function names(list)
    local t = {}
    for i, r in ipairs(list) do t[i] = r.name end
    return table.concat(t, "|")
  end
  local out, total = Fxlist.filter(rows, "", nil)
  ok(#out == 5 and total == 5, "filter: blank query keeps everything")
  out = Fxlist.filter(rows, "fab", nil)
  ok(#out == 2, "filter: matches the vendor too")
  out = Fxlist.filter(rows, "FAB Q", nil)
  ok(names(out) == "VST3: Pro-Q 3 (FabFilter)", "filter: every term, any order, case-blind")
  out = Fxlist.filter(rows, "q fab", nil)
  ok(#out == 1, "filter: term order does not matter")
  out = Fxlist.filter(rows, "comp+", nil)
  ok(names(out) == "VST: Comp+ (Odd)", "filter: + is not a pattern")
  out = Fxlist.filter(rows, "(", nil)
  ok(#out == 4, "filter: ( is not a pattern")
  out = Fxlist.filter(rows, "zzz", nil)
  ok(#out == 0, "filter: no match")
  out, total = Fxlist.filter(rows, "", 2)
  ok(#out == 2 and total == 5, "filter: limit caps the rows, total says how many")
  out = Fxlist.filter(rows, "vst3", nil)
  ok(#out == 2, "filter: the format tag is searchable")
end

------------------------------------------------------------------- config

do
  local cfg = Config.new()
  ok(#cfg.cats == 9, "nine categories")
  ok(#cfg.cats[1].slots == 9 and #cfg.cats[9].slots == 9, "nine slots each")
  ok(cfg.cats[1].name ~= "", "categories start with names")
  ok(cfg.keep_focus == true, "keep focus is on by default")
  cfg.cats[3].name = ""
  ok(Config.cat_label(cfg, 3) == "Category 3", "a blank name still reads as a row")
  ok(Config.cat_label(cfg, 2) == cfg.cats[2].name, "a named category reads as its name")
end

do
  -- A fake ExtState with the three calls Config makes. Two instances of Config
  -- sharing one store is the round trip: save from one, load into the other.
  local store = {}
  local fake = {
    SetExtState = function(sec, k, v) store[sec .. "/" .. k] = v end,
    GetExtState = function(sec, k) return store[sec .. "/" .. k] or "" end,
    HasExtState = function(sec, k) return store[sec .. "/" .. k] ~= nil end,
  }
  with_reaper(fake, function()
    local a = Config.new()
    a.cats[1].name = "My EQs"
    a.cats[4].name = ""                       -- deliberately blank
    a.cats[1].slots[1] = "VST3: Pro-Q 3 (FabFilter)"
    a.cats[9].slots[9] = "JS: utility/volume"
    Config.save(a)
    local b = Config.load()
    ok(b.cats[1].name == "My EQs", "round trip: a renamed category")
    ok(b.cats[4].name == "", "round trip: a blank name stays blank, not the default")
    ok(b.cats[2].name == Config.DEFAULT_NAMES[2], "round trip: untouched names")
    ok(b.cats[1].slots[1] == "VST3: Pro-Q 3 (FabFilter)", "round trip: first slot")
    ok(b.cats[9].slots[9] == "JS: utility/volume", "round trip: last slot")
    ok(b.cats[5].slots[5] == "", "round trip: an empty slot is empty")
    ok(store["plugin_manager/slot.1.1"] ~= nil, "the section and key spelling")
    ok(b.keep_focus == true, "round trip: keep focus, on")
    a.keep_focus = false
    Config.save(a)
    ok(Config.load().keep_focus == false, "round trip: keep focus, off stays off")
  end)

  with_reaper(fake, function()
    local empty = setmetatable({}, { __index = {
      HasExtState = function() return false end,
      GetExtState = function() return "" end,
    } })
    _G.reaper = empty
    local c = Config.load()
    ok(c.cats[1].name == Config.DEFAULT_NAMES[1], "first run: default names")
    ok(c.keep_focus == true, "first run: keep focus on")
    ok(c.cats[1].slots[1] == "", "first run: no plugins")
  end)
end

------------------------------------------------------------------- insert

local function fake_project(selected, known)
  local P = { calls = {}, ui = 0, blocks = 0, ended = 0, added = {} }
  P.api = {
    CountSelectedTracks = function() return #selected end,
    GetSelectedTrack    = function(_, i) return selected[i + 1] end,
    TrackFX_AddByName   = function(tr, name, rec, inst)
      P.calls[#P.calls + 1] = { tr = tr, name = name, rec = rec, inst = inst }
      if known[name] then
        P.added[tr] = (P.added[tr] or 0) + 1
        return P.added[tr] - 1
      end
      return -1
    end,
    PreventUIRefresh = function(n) P.ui = P.ui + n end,
    Undo_BeginBlock  = function() P.blocks = P.blocks + 1 end,
    Undo_EndBlock    = function() P.ended = P.ended + 1 end,
    UpdateArrange    = function() end,
  }
  return P
end

do
  local EQ = "VST: ReaEQ (Cockos)"

  local P = fake_project({ "T1", "T2" }, { [EQ] = true })
  with_reaper(P.api, function()
    local n, why = Apply.insert(EQ)
    ok(n == 2 and why == nil, "insert reaches every selected track")
    ok(P.calls[1].tr == "T1" and P.calls[2].tr == "T2", "in selection order")
    ok(P.calls[1].inst == -1, "instantiate -1: always a new instance, at the end")
    ok(P.calls[1].rec == false, "track FX, not the record chain")
    ok(P.calls[1].name == EQ, "the stored name goes back unchanged")
    ok(P.ui == 0, "PreventUIRefresh is balanced")
    ok(P.blocks == 1 and P.ended == 1, "one undo block")
  end)

  P = fake_project({}, { [EQ] = true })
  with_reaper(P.api, function()
    local n, why = Apply.insert(EQ)
    ok(n == 0 and why == "no track", "nothing selected is reported, not silent")
    ok(#P.calls == 0, "and nothing is touched")
    ok(P.blocks == 0, "and no undo point is made")
  end)

  P = fake_project({ "T1", "T2" }, {})
  with_reaper(P.api, function()
    local n, why = Apply.insert("VST: Gone (Nobody)")
    ok(n == 0 and why == "missing", "an unknown plugin is reported as missing")
    ok(#P.calls == 1, "the first track is the probe; the rest are never tried")
    ok(P.ui == 0 and P.blocks == P.ended, "and the stacks still balance")
  end)

  P = fake_project({ "T1" }, { [EQ] = true })
  with_reaper(P.api, function()
    local n, why = Apply.insert("")
    ok(n == 0 and why == "empty", "an empty slot is refused")
    ok(#P.calls == 0, "and touches nothing")
    n, why = Apply.insert(nil)
    ok(n == 0 and why == "empty", "nil too")
  end)

  -- A selection of three where the plugin vanishes after the first: the one
  -- case where a partial result is possible, and it must be reported as the
  -- count actually done rather than as a total failure or a total success.
  local count = 0
  P = fake_project({ "T1", "T2", "T3" }, {})
  P.api.TrackFX_AddByName = function()
    count = count + 1
    return count == 1 and 0 or -1
  end
  with_reaper(P.api, function()
    local n, why = Apply.insert(EQ)
    ok(n == 1 and why == "missing", "a partial run reports how many it reached, and why it stopped")
  end)
end

------------------------------------------------------------------- focus

do
  local f = Focus.new()
  ok(Focus.step(f, true, true, 0) == false, "focused: nothing to do")
  ok(Focus.step(f, false, true, 1.0) == false, "just lost: wait, a click may be in progress")
  ok(Focus.step(f, false, true, 1.0 + Focus.DELAY - 0.01) == false, "still inside the delay")
  ok(Focus.step(f, false, true, 1.0 + Focus.DELAY + 0.001) == true, "after the delay: ask for it back")
  ok(Focus.step(f, false, true, 1.0 + Focus.DELAY + 0.1) == false,
     "and do not ask again straight away")
  ok(Focus.step(f, false, true, 1.0 + Focus.DELAY + 0.001 + Focus.RETRY - 0.05) == false,
     "still inside the retry gap")
  ok(Focus.step(f, false, true, 1.0 + Focus.DELAY + 0.001 + Focus.RETRY + 0.001) == true,
     "if the window manager said no, ask again after RETRY")

  f = Focus.new()
  Focus.step(f, false, true, 5.0)
  ok(Focus.step(f, true, true, 5.1) == false, "focus returning resets the wait")
  ok(Focus.step(f, false, true, 5.2) == false, "and losing it again starts a fresh wait")
  ok(Focus.step(f, false, true, 5.2 + Focus.DELAY + 0.001) == true, "which ends on its own clock")

  f = Focus.new()
  Focus.step(f, false, false, 0)
  ok(Focus.step(f, false, false, 100) == false, "switched off: never asks")
  Focus.step(f, false, true, 200)
  Focus.step(f, false, false, 200.1)
  ok(Focus.step(f, false, true, 200.2) == false, "switching off mid-wait forgets the wait")
end

-------------------------------------------------------------------- tile

do
  local function m(s) return 8 * #s end            -- 8 px a character
  local function wrap(text, w, n) return table.concat(Tile.wrap(text, w, m, n), "|") end

  ok(wrap("ReaComp", 80, 2) == "ReaComp", "a short name is one line")
  ok(wrap("", 80, 2) == "", "an empty name is one empty line")
  ok(wrap("Pro Q 3 Plus", 80, 2) == "Pro Q 3|Plus", "a long name wraps at a space")
  ok(wrap("aaaa bbbb cccc dddd eeee", 80, 2) == "aaaa bbbb|cccc dddd eeee",
     "more than two lines of text gather onto the second")
  ok(wrap("Supermassive", 40, 2) == "Supermassive", "one word wider than the tile is not broken")
  ok(wrap("Pro Q 3 Plus", 80, 1) == "Pro Q 3 Plus", "one line allowed: the whole name")
  ok(#Tile.wrap("aaaa bbbb cccc dddd", 80, m, 2) <= 2, "never more lines than allowed")
  ok(wrap("a  b", 8, 2) == "a|b", "runs of spaces do not produce empty lines")
  ok(wrap("Valhalla Supermassive Delay", 86, 2) == "Valhalla|Supermassive Delay",
     "a long real name: first word, then the rest")
end

----------------------------------------------------------------- palette

do
  ok(#Palette.COLORS == 9, "nine colours, one per category")
  local seen, distinct = {}, 0
  for _, c in ipairs(Palette.COLORS) do
    if not seen[c] then seen[c] = true distinct = distinct + 1 end
  end
  ok(distinct == 9, "all nine are different")

  -- Relative luminance, WCAG: white text on the tile must stay readable.
  local function lin(v)
    v = v / 255
    return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4
  end
  local function lum(col)
    return 0.2126 * lin((col >> 24) & 0xFF) + 0.7152 * lin((col >> 16) & 0xFF)
         + 0.0722 * lin((col >> 8) & 0xFF)
  end
  for c, col in ipairs(Palette.COLORS) do
    local ratio = 1.05 / (lum(col) + 0.05)
    ok(ratio >= 3.0, "white text on colour " .. c .. " has contrast 3:1 or better",
       string.format("%.2f", ratio))
    ok((col & 0xFF) == 0xFF, "colour " .. c .. " is opaque")
  end

  ok(Palette.base(1) == Palette.COLORS[1] and Palette.base(9) == Palette.COLORS[9],
     "base reads the table")
  ok(Palette.base(10) == Palette.COLORS[1] and Palette.base(0) == Palette.COLORS[9],
     "an out-of-range category wraps instead of raising")

  local rest, hover, active = Palette.states(4)
  ok(rest == Palette.COLORS[4], "resting is the base colour")
  ok(hover ~= rest and active ~= hover, "hovered and pressed differ from it")
  ok((hover >> 24) >= (rest >> 24) and (active >> 24) >= (hover >> 24),
     "and are lighter, step by step")
  ok((hover & 0xFF) == 0xFF and (active & 0xFF) == 0xFF, "alpha is untouched")
  ok(Palette.shade(0xF0F0F0FF, 2.0) == 0xFFFFFFFF, "shade clamps at white")
  ok(Palette.shade(0x102030FF, 1.0) == 0x102030FF, "shade by 1 is the identity")
end

-------------------------------------------------------------------- gate

do
  local g = Gate.new()
  ok(Gate.pass(g, 10.0) == true, "the first press passes")
  ok(Gate.pass(g, 10.2) == false, "a repeat 0.2 s later is ignored")
  ok(Gate.pass(g, 10.0 + Gate.GAP - 0.01) == false, "still ignored just inside the gap")
  ok(Gate.pass(g, 10.0 + Gate.GAP + 0.01) == true, "passes again once the gap is over")
  ok(Gate.pass(g, 10.0 + Gate.GAP + 0.1) == false, "and the gap restarts from that press")
  local g2 = Gate.new()
  ok(Gate.pass(g2, 10.1) == true, "gates are independent")

  local gd = Gate.new(Gate.DIGIT_GAP)
  ok(Gate.pass(gd, 1.0) == true, "a digit gate: first press passes")
  ok(Gate.pass(gd, 1.0 + Gate.DIGIT_GAP - 0.01) == false, "its repeat is ignored")
  ok(Gate.pass(gd, 1.0 + Gate.DIGIT_GAP + 0.01) == true, "a deliberate second tap clears it")
  ok(Gate.DIGIT_GAP < Gate.GAP, "digits use the shorter gap, so 3-then-3 stays usable")
  ok(Gate.DIGIT_GAP >= 0.15, "but long enough to swallow a repeat")
end

------------------------------------------------------------------ window

do
  local calls = {}
  local live = { W1 = true }
  local fake = {
    JS_Window_Find = function(title, exact)
      calls[#calls + 1] = "find:" .. title .. ":" .. tostring(exact)
      return live.W1 and "W1" or (live.W2 and "W2" or nil)
    end,
    JS_Window_IsWindow = function(h) return live[h] == true end,
    JS_Window_SetForeground = function(h) calls[#calls + 1] = "fg:" .. h end,
  }
  with_reaper(fake, function()
    Window.forget()
    ok(Window.available(), "available when the extension is there")
    ok(Window.raise("Plugin Manager") == true, "raise finds the window and raises it")
    ok(calls[1] == "find:Plugin Manager:true", "by exact title", calls[1])
    ok(calls[2] == "fg:W1", "with SetForeground", tostring(calls[2]))
    calls = {}
    Window.raise("Plugin Manager")
    ok(#calls == 1 and calls[1] == "fg:W1", "the handle is cached, not searched for again")
    live.W1, live.W2 = nil, true            -- the panel was closed and run again
    calls = {}
    Window.raise("Plugin Manager")
    ok(calls[1] and calls[1]:find("^find:") and calls[2] == "fg:W2",
       "a dead handle is looked up again", table.concat(calls, ","))
    live.W2 = nil
    Window.forget()
    ok(Window.raise("Plugin Manager") == false, "no such window: reports false, raises nothing")
  end)
  with_reaper({}, function()
    ok(Window.available() == false, "unavailable without the extension")
    ok(Window.raise("x") == false, "and raise is a quiet no-op")
  end)
end

------------------------------------------------------------------- chains

-- A fake project of tracks, a master, and takes, each with a chain flag. Every
-- TrackFX_Show call is recorded so the test can say exactly what was touched.
local function fake_chains(o)
  local C = { shown = {}, sel = o.sel or {} }
  local function vis(map, k) return map[k] and 0 or -1 end
  C.api = {
    CountSelectedTracks = function() return #C.sel end,
    GetSelectedTrack    = function(_, i) return C.sel[i + 1] end,
    CountTracks         = function() return #o.tracks end,
    GetTrack            = function(_, i) return o.tracks[i + 1] end,
    GetMasterTrack      = function() return "MASTER" end,
    TrackFX_GetChainVisible    = function(tr) return vis(o.open, tr) end,
    TrackFX_GetRecChainVisible = function(tr) return vis(o.rec or {}, tr) end,
    TrackFX_Show = function(tr, idx, flag)
      C.shown[#C.shown + 1] = { tr = tr, idx = idx, flag = flag }
      local map = (idx == 0x1000000) and (o.rec or {}) or o.open
      map[tr] = (flag == 1) or nil
    end,
    CountMediaItems = function() return #(o.items or {}) end,
    GetMediaItem    = function(_, i) return o.items[i + 1] end,
    CountTakes      = function(item) return #item end,
    GetTake         = function(item, t) return item[t + 1] end,
    TakeFX_GetChainVisible = function(take) return vis(o.takes or {}, take) end,
    TakeFX_Show     = function(take, _, flag)
      C.shown[#C.shown + 1] = { take = take, flag = flag }
      o.takes[take] = (flag == 1) or nil
    end,
  }
  return C
end

do
  local C = fake_chains({ tracks = { "A", "B", "C" }, open = {}, sel = { "A", "B" } })
  with_reaper(C.api, function()
    local what, n = Apply.toggle_chains()
    ok(what == "shown" and n == 2, "toggle: none open opens every selected chain")
    ok(#C.shown == 2 and C.shown[1].flag == 1 and C.shown[1].idx == 0, "with Show flag 1")
    what = Apply.toggle_chains()
    ok(what == "hidden", "toggle: all open closes them")
    ok(C.shown[#C.shown].flag == 0, "with Show flag 0")
  end)

  C = fake_chains({ tracks = { "A", "B" }, open = { A = true }, sel = { "A", "B" } })
  with_reaper(C.api, function()
    local what = Apply.toggle_chains()
    ok(what == "hidden", "toggle: ANY open closes the lot")
    ok(#C.shown == 2 and C.shown[2].flag == 0, "including the one that was already closed")
  end)

  C = fake_chains({ tracks = { "A" }, open = {}, sel = {} })
  with_reaper(C.api, function()
    local what, why = Apply.toggle_chains()
    ok(what == nil and why == "no track" and #C.shown == 0, "toggle: nothing selected touches nothing")
  end)

  local take1, take2 = {}, {}
  local item = { take1, take2 }
  C = fake_chains({
    tracks = { "A", "B", "C" }, sel = { "A" },
    open = { A = true, MASTER = true },
    rec = { B = true },
    items = { item }, takes = { [take2] = true },
  })
  with_reaper(C.api, function()
    local n = Apply.close_chains()
    ok(n == 4, "close_chains counts track, master, input and take chains", tostring(n))
    local saw = {}
    for _, c in ipairs(C.shown) do
      ok(c.flag == 0, "every Show call is a hide")
      saw[tostring(c.tr or c.take) .. ":" .. tostring(c.idx)] = true
    end
    ok(saw["A:0"] and saw["MASTER:0"], "tracks and the master are closed")
    ok(saw["B:" .. 0x1000000], "the input-FX chain is closed through its own index")
    ok(not saw["C:0"], "a closed chain is not touched")
    ok(Apply.close_chains() == 0, "a second call finds nothing open")
  end)
end

------------------------------------------------------------------ instance

do
  local store, clock = {}, 100.0
  local fake = {
    time_precise = function() return clock end,
    SetExtState  = function(sec, k, v) store[sec .. "/" .. k] = v end,
    GetExtState  = function(sec, k) return store[sec .. "/" .. k] or "" end,
    DeleteExtState = function(sec, k) store[sec .. "/" .. k] = nil end,
  }
  with_reaper(fake, function()
    ok(not Instance.alive(), "no panel: not alive")
    ok(Instance.claim() == true, "first launch opens the panel")
    ok(Instance.alive(), "and the panel is then alive")

    clock = clock + 0.2
    ok(Instance.claim() == false, "a launch while it is alive does not open another")
    ok(Instance.close_requested() == true, "it asks the live panel to close")
    ok(Instance.close_requested() == false, "and the request is delivered once")

    -- The panel keeps beating; a request that arrives afterwards is a new one.
    Instance.beat()
    clock = clock + Instance.STALE - 0.1
    ok(Instance.alive(), "a beat inside the window keeps it alive")
    clock = clock + 0.2
    ok(not Instance.alive(), "no beat for longer than STALE: the panel is gone")
    ok(Instance.STALE >= 3, "STALE outlasts a REAPER stall, or a stalled panel gets a twin")
    ok(Instance.claim() == true, "so the next launch takes over")

    store["plugin_manager_run/close"] = "1"
    Instance.release()
    ok(not Instance.alive(), "release clears the heartbeat")
    ok(Instance.close_requested() == false, "and a pending close request")

    -- A close flag left over from a crash must not shut the NEXT panel.
    store["plugin_manager_run/close"] = "1"
    ok(Instance.claim() == true, "a stale close flag does not stop a launch")
    ok(Instance.close_requested() == false, "claim cleared it")
  end)
end

----------------------------------------------------------------------- panel

local D, K = Frame.digit, Frame.KEY
local function frame(prepare, o) return Frame.run(UI, root, prepare, o) end

local function to_plugs(c, fill)
  return function(ST, cfg)
    ST.page, ST.cat = "plugs", c
    if fill then
      for s, name in pairs(fill) do cfg.cats[c].slots[s] = name end
    end
  end
end

do
  -- Every state, quiet and with everything moved.
  local states = {
    { "categories", nil },
    { "categories, edit", function(ST) ST.edit = true ST.installed = {} end },
    { "plugins, empty", to_plugs(2) },
    { "plugins, full", to_plugs(2, { "VST: ReaEQ (Cockos)", "JS: utility/volume",
                                     "VST3: Pro-Q 3 (FabFilter)" }) },
    { "plugins, edit", function(ST, cfg)
        to_plugs(2, { [1] = "VST: ReaEQ (Cockos)" })(ST, cfg)
        ST.edit, ST.installed = true, { { name = "VST: ReaComp (Cockos)" } }
      end },
    { "plugins, edit, one picked", function(ST, cfg)
        to_plugs(2)(ST, cfg)
        ST.edit, ST.picked = true, "VST: ReaComp (Cockos)"
      end },
  }
  for _, st in ipairs(states) do
    for _, changed in ipairs({ false, true }) do
      local good, err, log = frame(st[2], { changed = changed })
      local label = st[1] .. (changed and " (moved)" or "")
      ok(good, "renders: " .. label, tostring(err))
      ok(log.dis == 0 and log.push == 0, "stacks balance: " .. label,
         string.format("dis=%d push=%d", log.dis, log.push))
    end
  end

  -- Edit on, the panel loads the installed list itself, once.
  local _, _, _, ST = frame(nil, { clicks = { Edit = true } })
  ok(ST.edit == true, "the Edit checkbox turns edit on")
  ok(ST.installed and #ST.installed == 3, "and fills the installed list")
  ok(ST.resize and ST.resize[1] > 500, "and asks for the wider window")
  local _, _, _, ST2 = frame(function(st) st.edit, st.installed = true, {} end,
                             { clicks = { Edit = true } })
  ok(ST2.edit == false and ST2.resize and ST2.resize[1] < 500,
     "switching edit off asks for the narrow window again")
end

do
  local _, _, log, ST, cfg = frame(nil, { clicks = {} })
  ok(cfg.keep_focus == true, "the panel starts with keep focus on")
  local good = frame(nil, { have_js = false, changed = true })
  ok(good, "without js_ReaScriptAPI the panel still renders")
  _, _, log, ST, cfg = frame(nil, { have_js = false, clicks = { ["Keep focus"] = true } })
  ok(cfg.keep_focus == true, "and there is no checkbox to change it")
  good = frame(nil, { changed = true })
  ok(good, "the keep-focus checkbox renders and handles a change")
  _, _, log, ST, cfg = frame(nil, { clicks = { ["Keep focus"] = true } })
  ok(cfg.keep_focus == false and log.saves > 0, "ticking it off is stored")
end

do
  -- Colours. The first-page tile of category c and every plugin tile on c's own
  -- page must be the same colour; this is the whole point of the feature.
  local function pushed(log, which)
    local out = {}
    for _, p in ipairs(log.colors) do
      if p.which == which then out[#out + 1] = p.col end
    end
    return out
  end
  local BTN = 21

  local _, _, log = frame(nil, {})
  local cols = pushed(log, BTN)
  ok(#cols == 9, "categories page: nine tinted tiles", #cols)
  local order = { 7, 8, 9, 4, 5, 6, 1, 2, 3 }          -- numpad order, top row first
  local right = true
  for i, c in ipairs(order) do
    if cols[i] ~= Palette.COLORS[c] then right = false end
  end
  ok(right, "each tile has its own category's colour, in numpad order")

  for _, c in ipairs({ 1, 4, 9 }) do
    _, _, log = frame(to_plugs(c, { [1] = "VST: ReaEQ (Cockos)" }), {})
    cols = pushed(log, BTN)
    local all_same = #cols == 9
    for _, col in ipairs(cols) do
      if col ~= Palette.COLORS[c] then all_same = false end
    end
    ok(all_same, "plugins page of category " .. c .. ": nine tiles in category " .. c .. "'s colour")
    ok(log.push == 0, "and the style stack balances")
  end

  -- Renaming must not recolour.
  _, _, log = frame(function(st, cfg)
    cfg.cats[4].name = "Something else entirely"
  end, {})
  cols = pushed(log, BTN)
  right = true
  for i, c in ipairs(order) do
    if cols[i] ~= Palette.COLORS[c] then right = false end
  end
  ok(right, "renaming a category does not change its colour")

  -- Edit mode tints the slot tiles, and not the clear buttons.
  _, _, log = frame(function(st, cfg)
    to_plugs(5)(st, cfg)
    st.edit, st.installed = true, {}
  end, {})
  cols = pushed(log, BTN)
  local tinted = 0
  for _, col in ipairs(cols) do if col == Palette.COLORS[5] then tinted = tinted + 1 end end
  ok(tinted == 9, "edit mode: nine slot tiles tinted", tinted)
  ok(#cols == 9, "edit mode: the clear buttons keep the neutral colour", #cols)
end

do
  -- Category tile layout. The stub's tile is the rectangle (10,20)-(110,80), so
  -- 100 wide and 60 tall; text is 8 px a character and 14 tall.
  local _, _, _, _, cfg0 = frame(nil, {})
  local _, _, log = frame(nil, {})
  local nums, names = {}, {}
  for _, t in ipairs(log.text) do
    if t.text:match("^%d$") then nums[#nums + 1] = t else names[#names + 1] = t end
  end
  ok(#nums == 9 and #names == 9, "each tile draws a number and a name", #nums .. "/" .. #names)

  local order = { 7, 8, 9, 4, 5, 6, 1, 2, 3 }
  local numbers_ok, corner_ok = true, true
  for i, c in ipairs(order) do
    if nums[i].text ~= tostring(c) then numbers_ok = false end
    -- upper-left: inset from the tile's own corner, nothing like the middle
    if nums[i].x ~= 10 + 7 or nums[i].y ~= 20 + 5 then corner_ok = false end
  end
  ok(numbers_ok, "the numbers are in numpad order")
  ok(corner_ok, "each number sits in the tile's upper-left corner")

  -- "Reverb" is 6 characters, so 48 wide: centred in 100 it starts at 10+26.
  local reverb
  for _, t in ipairs(names) do if t.text == cfg0.cats[3].name then reverb = t end end
  ok(reverb and reverb.x == 10 + (100 - 8 * #reverb.text) / 2, "the name is centred across the tile",
     reverb and tostring(reverb.x))
  ok(reverb and reverb.y == 20 + (60 - 14) / 2, "and down it", reverb and tostring(reverb.y))
  ok(reverb and reverb.col == 0xFFFFFFFF, "in white")
  ok((log.clip or 0) == 0, "every clip rectangle is popped")
  ok(log.clips and log.clips[1][1] == 10 and log.clips[1][3] == 110,
     "text is clipped to its own tile")

  -- A name wider than the tile starts at the left edge and is clipped, not
  -- pushed out to the left.
  _, _, log = frame(function(st, cfg) cfg.cats[1].name = string.rep("W", 30) end, {})
  local wide
  for _, t in ipairs(log.text) do if t.text == string.rep("W", 30) then wide = t end end
  ok(wide and wide.x == 10 + 7, "a name wider than the tile starts at its left edge",
     wide and tostring(wide.x))

  -- A blank name still shows something.
  _, _, log = frame(function(st, cfg) cfg.cats[2].name = "" end, {})
  local blank
  for _, t in ipairs(log.text) do if t.text == "Category 2" then blank = t end end
  ok(blank ~= nil, "a blank name shows Category 2")

  -- Edit mode has no tile text: the cell is a button and a text box.
  _, _, log = frame(function(st) st.edit, st.installed = true, {} end, {})
  ok(#log.text == 0, "edit mode draws no tile text")
end

do
  -- Plugin tile layout, same stub tile: (10,20)-(110,80), 8 px a character.
  local fill = { [1] = "VST3: Pro-Q 3 (FabFilter)", [3] = "JS: utility/volume",
                 [5] = "VST3: Valhalla Supermassive Delay (Valhalla DSP)" }
  local _, _, log = frame(to_plugs(2, fill), {})
  local function find(text)
    local out = {}
    for _, t in ipairs(log.text) do if t.text == text then out[#out + 1] = t end end
    return out
  end

  local nums = {}
  for _, t in ipairs(log.text) do if t.text:match("^%d$") then nums[#nums + 1] = t end end
  ok(#nums == 9, "plugins page: nine numbers", #nums)
  local order, right, corner = { 7, 8, 9, 4, 5, 6, 1, 2, 3 }, true, true
  for i, c in ipairs(order) do
    if nums[i].text ~= tostring(c) then right = false end
    if nums[i].x ~= 17 or nums[i].y ~= 25 then corner = false end
  end
  ok(right, "in numpad order")
  ok(corner, "each in the tile's upper-left corner")

  local name = find("Pro-Q 3")[1]
  ok(name and name.x == 10 + (100 - 56) / 2, "the short name is centred across the tile", name and tostring(name.x))
  ok(name and name.y == 20 + (60 - 14) / 2, "and down it", name and tostring(name.y))
  ok(name and name.col == 0xFFFFFFFF, "in white")

  local tag = find("VST3")[1]
  ok(tag and tag.x == 110 - 7 - 32 and tag.y == 25, "the format tag is in the upper-right corner",
     tag and (tag.x .. "," .. tag.y))
  ok(tag and tag.col ~= 0xFFFFFFFF, "and dimmer than the name")
  ok(#find("JS") == 1, "a JSFX shows its tag too")
  ok(#find("(FabFilter)") == 0 and #find("Pro-Q 3 (FabFilter)") == 0, "the vendor is not on the tile")

  local empty = find("(empty)")
  ok(#empty == 6, "the six empty slots say so", #empty)
  ok(empty[1] and empty[1].col ~= 0xFFFFFFFF, "dimly")

  local l1, l2 = find("Valhalla")[1], find("Supermassive Delay")[1]
  ok(l1 and l2, "a long name wraps onto two lines")
  ok(l1 and l2 and l2.y == l1.y + 14, "one line height apart", l1 and l2 and (l1.y .. "/" .. l2.y))
  ok(l1 and l1.y >= 25 + 14 - 2, "the pair starts below the number row", l1 and tostring(l1.y))

  -- Edit mode: the same tiles, the same text.
  _, _, log = frame(function(st, cfg)
    to_plugs(2, fill)(st, cfg)
    st.edit, st.installed = true, {}
  end, {})
  nums = {}
  for _, t in ipairs(log.text) do if t.text:match("^%d$") then nums[#nums + 1] = t end end
  ok(#nums == 9, "edit mode: the slot tiles carry their numbers too", #nums)
  ok(#find("Pro-Q 3") == 1, "edit mode: and their names")
  ok((log.clip or 0) == 0, "every clip rectangle is popped")
end

do
  -- Numpad on the categories page.
  local good, err, _, ST = frame(nil, { pressed = { [D(3)] = true } })
  ok(good, "key frame renders", tostring(err))
  ok(ST.page == "plugs" and ST.cat == 3, "numpad 3 opens category 3")

  _, _, _, ST = frame(nil, { pressed = { [D(9)] = true } })
  ok(ST.page == "plugs" and ST.cat == 9, "numpad 9 opens category 9")

  _, _, _, ST = frame(nil, { pressed = { [K.back] = true } })
  ok(ST.page == "cats", "0 does nothing on the categories page")

  _, _, _, ST = frame(nil, { pressed = { [D(2)] = true }, active = true })
  ok(ST.page == "cats", "keys are ignored while a text field is active")

  _, _, _, ST = frame(nil, { pressed = { [K.close] = true } })
  ok(ST.close == true, "numpad + closes from the categories page")

  _, _, _, ST = frame(nil, { pressed = { [D(0)] = true } })
  ok(ST.page == "cats" and not ST.close, "numpad 0 on the categories page does nothing")
end

do
  local EQ, VOL = "VST: ReaEQ (Cockos)", "JS: utility/volume"
  local fill = { [2] = EQ, [5] = VOL }

  -- Numpad on the plugins page.
  local good, err, log, ST = frame(to_plugs(4, fill), { pressed = { [D(2)] = true } })
  ok(good, "plugin key frame renders", tostring(err))
  ok(#log.inserts == 1 and log.inserts[1] == EQ, "numpad 2 inserts slot 2")
  ok(ST.page == "cats", "and returns to the categories page")
  ok(ST.status:find("ReaEQ", 1, true) ~= nil and ST.status_bad == false,
     "and says what it did", ST.status)

  _, _, log, ST = frame(to_plugs(4, fill), { pressed = { [D(5)] = true } })
  ok(log.inserts[1] == VOL, "numpad 5 inserts slot 5")

  _, _, log, ST = frame(to_plugs(4, fill), { pressed = { [D(3)] = true } })
  ok(#log.inserts == 0 and ST.page == "plugs", "an empty slot does nothing and stays")

  _, _, log, ST = frame(to_plugs(4, fill), { pressed = { [K.back] = true } })
  ok(ST.page == "cats" and #log.inserts == 0, "0 goes back without inserting")

  _, _, _, ST = frame(to_plugs(4, fill), { pressed = { [K.close] = true } })
  ok(ST.close == true, "numpad + closes from the plugins page")

  _, _, log, ST = frame(to_plugs(4, fill), {
    pressed = { [D(2)] = true }, insert = function() return 0, "no track" end })
  ok(ST.page == "plugs", "no track selected: stays on the page")
  ok(ST.status_bad and ST.status:find("track", 1, true) ~= nil,
     "and says why", ST.status)

  _, _, log, ST = frame(to_plugs(4, fill), {
    pressed = { [D(2)] = true }, insert = function() return 0, "missing" end })
  ok(ST.page == "plugs" and ST.status_bad
     and ST.status:find("not installed", 1, true) ~= nil,
     "a missing plugin is named as not installed", ST.status)

  _, _, log, ST = frame(to_plugs(4, fill), {
    pressed = { [D(2)] = true }, insert = function() return 1, "missing" end })
  ok(ST.status_bad and ST.status:find("only 1 track", 1, true) ~= nil,
     "a partial insert is flagged", ST.status)

  _, _, log, ST = frame(to_plugs(4, fill), {
    pressed = { [D(2)] = true }, insert = function() return 3, nil end })
  ok(ST.status:find("3 tracks", 1, true) ~= nil, "the status counts tracks", ST.status)

  -- Mouse parity: a click on a row is the same as its key.
  _, _, log, ST = frame(to_plugs(4, fill), { clicks = { ["##slot2"] = true } })
  ok(log.inserts[1] == EQ, "clicking a row inserts it", tostring(log.inserts[1]))

  -- Edit mode never inserts.
  _, _, log, ST = frame(function(st, cfg)
    to_plugs(4, fill)(st, cfg)
    st.edit, st.installed = true, {}
  end, { pressed = { [D(2)] = true } })
  ok(#log.inserts == 0 and ST.page == "plugs", "edit mode: a number key inserts nothing")

  _, _, log, ST = frame(function(st, cfg)
    to_plugs(4, fill)(st, cfg)
    st.edit, st.installed = true, {}
  end, { pressed = { [K.back] = true } })
  ok(ST.page == "cats", "edit mode: 0 still goes back")

  _, _, log, ST = frame(function(st) st.edit, st.installed = true, {} end,
                        { pressed = { [D(6)] = true } })
  ok(ST.page == "plugs" and ST.cat == 6, "edit mode: numpad still opens categories")
end

do
  -- The two FX chain keys, on either page and in edit mode.
  for _, where in ipairs({ { "categories", nil }, { "plugins", to_plugs(4) },
                           { "edit mode", function(st) st.edit, st.installed = true, {} end } }) do
    local label = where[1]
    local prep = where[2]
    local _, _, log, ST = frame(prep, { pressed = { [K.chain] = true } })
    ok(log.chain == 1 and (log.inserts[1] == nil), "* toggles the chain: " .. label)
    ok(ST.status:find("opened", 1, true) ~= nil and ST.status:find("2 tracks", 1, true) ~= nil
       and not ST.status_bad, "* says it opened, and where: " .. label, ST.status)

    _, _, log, ST = frame(prep, { pressed = { [K.shut] = true } })
    ok(log.shut == 1, "/ closes every chain: " .. label)
    ok(ST.status:find("Closed 3 FX chain windows", 1, true) ~= nil,
       "/ counts them: " .. label, ST.status)
  end

  -- The bug this guards: one push reaching the panel twice. Two frames with the
  -- key down must toggle once -- and the digits, which a double-tap needs, must
  -- not be gated.
  local _, _, log = frame(nil, { pressed = { [K.chain] = true }, frames = 2 })
  ok(log.chain == 1, "* arriving twice in a row toggles once", tostring(log.chain))
  _, _, log = frame(nil, { pressed = { [K.shut] = true }, frames = 2 })
  ok(log.shut == 1, "/ arriving twice in a row closes once", tostring(log.shut))

  -- The bug: insert returns to the categories, and the same press arriving again
  -- reopened the category with that number.
  local fill2 = { [2] = "VST: ReaEQ (Cockos)" }
  _, _, log, ST = frame(to_plugs(4, fill2), { pressed = { [D(2)] = true }, frames = 2 })
  ok(#log.inserts == 1 and ST.page == "cats",
     "insert, then the repeat: back on the categories, not reopened", ST.page)

  -- The other direction: open a category, and the repeat must not insert.
  _, _, log, ST = frame(function(st, cfg) cfg.cats[3].slots[3] = "VST: ReaEQ (Cockos)" end,
                        { pressed = { [D(3)] = true }, frames = 2 })
  ok(ST.page == "plugs" and ST.cat == 3 and #log.inserts == 0,
     "open a category, then the repeat: nothing is inserted", #log.inserts)

  -- Only the SAME key is dropped. Frame 1 opens category 3 (key 3); in frame 2
  -- key 3 is the blocked repeat but key 5 is a fresh press on the plugins page,
  -- so it inserts slot 5 -- and slot 3's plugin is NOT inserted.
  _, _, log, ST = frame(function(st, cfg)
    cfg.cats[3].slots[3] = "VST: ReaEQ (Cockos)"
    cfg.cats[3].slots[5] = "VST: ReaComp (Cockos)"
  end, { pressed = { [D(3)] = true, [D(5)] = true }, frames = 2 })
  ok(#log.inserts == 1 and log.inserts[1] == "VST: ReaComp (Cockos)",
     "a different digit is not held up by the gate; the repeated one is dropped",
     table.concat(log.inserts, ","))
  ok(ST.page == "cats", "and the insert returned to the categories")
end

do
  -- Filling slots.
  local DROP = "VST3: Pro-Q 3 (FabFilter)"
  local function edit(st, cfg)
    to_plugs(7)(st, cfg)
    st.edit, st.installed = true, {}
  end

  local good, err, log, ST, cfg = frame(edit, { drop = DROP })
  ok(good, "drop frame renders", tostring(err))
  ok(cfg.cats[7].slots[1] == DROP, "a drop assigns the slot it lands on")
  ok(log.saves > 0, "and saves it")
  ok(cfg.cats[6].slots[1] == "", "and only that category's slots")

  local picked = "VST: ReaComp (Cockos)"
  good, err, log, ST, cfg = frame(function(st, c)
    edit(st, c)
    st.picked = picked
  end, { clicks = { ["##slot3"] = true } })
  ok(good, "click-assign frame renders", tostring(err))
  ok(cfg.cats[7].slots[3] == picked, "click a plugin, then a slot, assigns it")
  ok(ST.picked == nil, "and the pick is spent")

  good, err, log, ST, cfg = frame(function(st, c)
    edit(st, c)
    c.cats[7].slots[3] = "VST: ReaEQ (Cockos)"
  end, { clicks = { ["##slot3"] = true } })
  ok(cfg.cats[7].slots[3] == "VST: ReaEQ (Cockos)",
     "clicking a filled slot with nothing picked leaves it alone")

  good, err, log, ST, cfg = frame(function(st, c)
    edit(st, c)
    c.cats[7].slots[4] = "VST: ReaEQ (Cockos)"
  end, { clicks = { ["##clear4"] = true } })
  ok(cfg.cats[7].slots[4] == "", "x clears a slot")

  good, err, log, ST, cfg = frame(function(st, c)
    st.edit, st.installed = true, {}
  end, { changed = true })
  ok(good, "renaming runs", tostring(err))
  ok(log.saves > 0, "and saves")
end

do
  -- Source scan: every field the panel reads off the config exists on it, and
  -- every state field it writes is one _init resets.
  local f = io.open(root .. "pm/ui.lua", "r")
  if not f then
    bail("cannot read pm/ui.lua for the source scan")
  else
    local text = f:read("a")
    f:close()
    ok(not text:find("cfg%.slots") and not text:find("cfg%.presets"),
       "the panel reads no Track Manager config fields")
    for key in text:gmatch("Config%.([%w_]+)") do
      ok(Config[key] ~= nil, "Config." .. key .. " exists")
    end
    for key in text:gmatch("Apply%.([%w_]+)") do
      ok(Apply[key] ~= nil, "Apply." .. key .. " exists")
    end
    for key in text:gmatch("Fxlist%.([%w_]+)") do
      ok(Fxlist[key] ~= nil, "Fxlist." .. key .. " exists")
    end
    for key in text:gmatch("Instance%.([%w_]+)") do
      ok(Instance[key] ~= nil, "Instance." .. key .. " exists")
    end
  end
end

print(string.format("\nheadless: %d passed, %d failed", pass, fail))
-- The tally has to reach the exit code, or a CI job or an && chain reads a
-- suite that printed FAIL as green. Run from the Actions list this is a no-op:
-- REAPER's Lua has no os.exit, so the call is simply absent.
if os.exit then os.exit(fail == 0 and 0 or 1) end
