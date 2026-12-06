-- Plugin Manager -- the project edge, against a real project.
--
-- headless.lua drives Apply through a fake `reaper`, which proves the calls it
-- makes and not that REAPER answers them the way the fake does. This suite is
-- the other half: that TrackFX_AddByName with instantiate -1 really appends, on
-- every selected track, a second copy really is a second FX, an unknown name
-- really returns -1 and leaves the chain alone, and that EnumInstalledFX and
-- TrackFX_GetFXName really produce strings AddByName accepts back -- the
-- property the whole slot design rests on.
--
-- The fixture is TWO tracks added at the END of whatever project is open and
-- deleted afterwards, in an unwind that runs whether or not the body raised.
-- Never a throwaway project tab: an undo block dirties a tab permanently, and
-- closing it then raises a modal "save?" that hangs a headless run. Never the
-- user's own tracks, either. Selection is captured first and put back.
--
-- It leaves the project dirty -- adding and deleting tracks is an edit -- which
-- every script that edits a project does anyway.

local src = debug.getinfo(1, "S").source:match("^@(.+)$")
local dir = src:match("^(.*[/\\])") or "./"
local root = dir:gsub("test[/\\]$", "")
package.path = root .. "?.lua;" .. root .. "test/?.lua;" .. package.path

local Apply  = require "pm.apply"
local Fxlist = require "pm.fxlist"

local pass, fail = 0, 0

local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
  else
    fail = fail + 1
    print(string.format("FAIL  %s%s", name, extra and ("  -- " .. extra) or ""))
  end
end

local function bail(msg)
  fail = fail + 1
  print("FAIL  " .. msg)
end

local function fx_names(tr)
  local out = {}
  for i = 0, reaper.TrackFX_GetCount(tr) - 1 do
    local _, n = reaper.TrackFX_GetFXName(tr, i, "")
    out[#out + 1] = n
  end
  return out
end

local function select_only(tracks)
  for i = 0, reaper.CountTracks(0) - 1 do
    reaper.SetMediaTrackInfo_Value(reaper.GetTrack(0, i), "I_SELECTED", 0)
  end
  for _, tr in ipairs(tracks) do
    reaper.SetMediaTrackInfo_Value(tr, "I_SELECTED", 1)
  end
end

local function body(t1, t2)
  -- ReaEQ ships with REAPER on every platform, so the suite does not depend on
  -- what the user has installed.
  local EQ = "ReaEQ"

  select_only({ t1, t2 })
  local n, why = Apply.insert(EQ)
  ok(n == 2 and why == nil, "inserts on both selected tracks", tostring(n) .. "/" .. tostring(why))
  ok(reaper.TrackFX_GetCount(t1) == 1 and reaper.TrackFX_GetCount(t2) == 1,
     "one FX on each")

  -- The name REAPER reports for what it just added is the very string the
  -- slots store, so it has to go straight back in.
  local reported = fx_names(t1)[1] or ""
  ok(reported:find("ReaEQ", 1, true) ~= nil, "REAPER names it ReaEQ", reported)
  n = Apply.insert(reported)
  ok(n == 2, "the name TrackFX_GetFXName returns is accepted back by insert", reported)
  ok(reaper.TrackFX_GetCount(t1) == 2, "a second copy is a second FX, appended")

  -- Order: the chain end, not the front.
  select_only({ t1 })
  local before = fx_names(t1)
  local COMP = "ReaComp"
  n = Apply.insert(COMP)
  local after = fx_names(t1)
  ok(n == 1 and #after == #before + 1, "one selected track: one insert")
  ok((after[#after] or ""):find("ReaComp", 1, true) ~= nil, "it lands at the END of the chain")
  ok(after[1] == before[1], "and the existing FX did not move")
  ok(reaper.TrackFX_GetCount(t2) == 2, "the unselected track was not touched")

  -- A name that does not exist.
  local count = reaper.TrackFX_GetCount(t1)
  n, why = Apply.insert("VST: Definitely Not Installed (Nobody)")
  ok(n == 0 and why == "missing", "an unknown plugin reports missing")
  ok(reaper.TrackFX_GetCount(t1) == count, "and leaves the chain exactly as it was")

  -- No selection.
  select_only({})
  n, why = Apply.insert(EQ)
  ok(n == 0 and why == "no track", "nothing selected is reported")
  ok(reaper.TrackFX_GetCount(t1) == count, "and nothing is added")

  -- FX chain windows. The fixture tracks have FX by now, so there is a chain to
  -- open. (A chain window opens on screen for a moment; that is the feature.)
  select_only({ t1, t2 })
  local function visible(tr) return reaper.TrackFX_GetChainVisible(tr) ~= -1 end
  reaper.TrackFX_Show(t1, 0, 0)
  reaper.TrackFX_Show(t2, 0, 0)

  local what, cnt = Apply.toggle_chains()
  ok(what == "shown" and cnt == 2, "toggle opens the chain of every selected track",
     tostring(what) .. "/" .. tostring(cnt))
  ok(visible(t1) and visible(t2), "and REAPER agrees both are open")
  what, cnt = Apply.toggle_chains()
  ok(what == "hidden" and cnt == 2, "toggling again closes them")
  ok(not visible(t1) and not visible(t2), "and REAPER agrees both are closed")

  reaper.TrackFX_Show(t1, 0, 1)                       -- t1 open, t2 closed
  what = Apply.toggle_chains()
  ok(what == "hidden" and not visible(t1) and not visible(t2),
     "a mixed selection closes everything on the first press")

  select_only({ t1 })
  reaper.TrackFX_Show(t2, 0, 1)
  Apply.toggle_chains()
  ok(visible(t2), "an unselected track's chain is left alone")
  reaper.TrackFX_Show(t2, 0, 0)

  select_only({})
  what, cnt = Apply.toggle_chains()
  ok(what == nil and cnt == "no track", "nothing selected is reported")

  -- close_chains reaches the user's own chains too, so only exercise it when
  -- none are open: the suite must not shut a window someone was working in.
  local someone_elses = 0
  local function count_open()
    local n = 0
    if reaper.TrackFX_GetChainVisible(reaper.GetMasterTrack(0)) ~= -1 then n = n + 1 end
    for i = 0, reaper.CountTracks(0) - 1 do
      if visible(reaper.GetTrack(0, i)) then n = n + 1 end
    end
    return n
  end
  someone_elses = count_open()
  if someone_elses == 0 then
    reaper.TrackFX_Show(t1, 0, 1)
    reaper.TrackFX_Show(t2, 0, 1)
    local closed = Apply.close_chains()
    ok(closed == 2, "close_chains shuts every open chain and counts them", tostring(closed))
    ok(not visible(t1) and not visible(t2), "and REAPER agrees")
    ok(Apply.close_chains() == 0, "with nothing open it closes nothing")
  else
    print(string.format("skip  close_chains: %d chain window(s) open in your session", someone_elses))
  end
end

local function installed_check()
  local list = Apply.installed()
  ok(#list > 0, "EnumInstalledFX finds plugins", tostring(#list))
  local named, tagged, js = 0, 0, 0
  for _, row in ipairs(list) do
    if row.name ~= "" then named = named + 1 end
    if Fxlist.split(row.name) ~= "" then tagged = tagged + 1 end
    if row.name:find("^JS: ") then js = js + 1 end
  end
  ok(named == #list, "every row has a name")
  ok(tagged > #list * 0.9, "nearly every name carries a format tag",
     string.format("%d of %d", tagged, #list))
  ok(js > 0, "JSFX are in the list")

  -- The design rests on this: a name from the browser list is accepted by
  -- AddByName. Check a sample, not all of them -- instantiating a few thousand
  -- plugins is not a unit test.
  local tr_n = reaper.CountTracks(0)
  reaper.InsertTrackAtIndex(tr_n, true)
  local tr = reaper.GetTrack(0, tr_n)
  local tried, accepted = 0, 0
  for _, row in ipairs(list) do
    if row.name:find("^JS: ") and tried < 5 then
      tried = tried + 1
      if reaper.TrackFX_AddByName(tr, row.name, false, -1) >= 0 then
        accepted = accepted + 1
      end
    end
  end
  pcall(reaper.DeleteTrack, tr)
  ok(tried > 0 and accepted == tried,
     "names from EnumInstalledFX are accepted by TrackFX_AddByName",
     string.format("%d of %d", accepted, tried))
end

------------------------------------------------------------------------ run

if not reaper then bail("this suite has to run inside REAPER") end

local tracks0 = reaper.CountTracks(0)
local items0 = reaper.CountMediaItems(0)

-- Selection restore. Captured before anything is touched.
local sel = {}
for i = 0, tracks0 - 1 do
  local tr = reaper.GetTrack(0, i)
  sel[#sel + 1] = { tr, reaper.GetMediaTrackInfo_Value(tr, "I_SELECTED") }
end

reaper.InsertTrackAtIndex(tracks0, true)        -- at the END: no index moves
reaper.InsertTrackAtIndex(tracks0 + 1, true)
local t1, t2 = reaper.GetTrack(0, tracks0), reaper.GetTrack(0, tracks0 + 1)

local good, err = pcall(body, t1, t2)
if not good then bail("body raised: " .. tostring(err)) end

good, err = pcall(installed_check)
if not good then bail("installed check raised: " .. tostring(err)) end

-- Unwind, whatever happened above.
pcall(reaper.DeleteTrack, t2)
pcall(reaper.DeleteTrack, t1)
for _, s in ipairs(sel) do
  if reaper.ValidatePtr(s[1], "MediaTrack*") then
    reaper.SetMediaTrackInfo_Value(s[1], "I_SELECTED", s[2])
  end
end

ok(reaper.CountTracks(0) == tracks0, "the fixture tracks are gone")
ok(reaper.CountMediaItems(0) == items0, "no items were touched")

print(string.format("\nverify: %d passed, %d failed", pass, fail))
if os.exit then os.exit(fail == 0 and 0 or 1) end
