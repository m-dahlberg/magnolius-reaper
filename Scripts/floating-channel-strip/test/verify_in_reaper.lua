-- Floating Channel Strip -- the controller against a real project.
--
-- headless.lua proves the rules through a fake `reaper`. This is the other half:
-- that REAPER really answers the calls the way the fake does -- that
-- TrackFX_Show(..., 3) makes a window TrackFX_GetFloatingWindow can see, that
-- flag 2 really closes it, that GetSelectedTrack2 orders by track and not by the
-- order tracks were clicked, and that JS_Window_Move really puts the window where
-- it was told.
--
-- Fixture: three tracks added at the END of the open project and deleted
-- afterwards, whether or not the body raised. Never a throwaway project tab (an
-- undo block dirties a tab for good, and closing it raises a modal prompt),
-- never the user's own tracks. The track selection is captured first and put
-- back. Floating windows open and close on screen for a second while it runs.

local src = debug.getinfo(1, "S").source:match("^@(.+)$")
local dir = src:match("^(.*[/\\])") or "./"
local root = dir:gsub("test[/\\]$", "")
package.path = root .. "?.lua;" .. package.path

local Strip = require "fcs.strip"

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1 else
    fail = fail + 1
    print(string.format("FAIL  %s%s", name, extra and ("  -- " .. extra) or ""))
  end
end
local function bail(msg)
  fail = fail + 1
  print("FAIL  " .. msg .. "  -- nothing below was checked")
  print(string.format("%d passed, %d failed", pass, fail))
  if os.exit then os.exit(1) end
end

local FX = "JS: Volume Adjustment"
local NEEDLE = "volume adjustment"

local function has_window(tr, i) return reaper.TrackFX_GetFloatingWindow(tr, i) ~= nil end

local function select_only(...)
  reaper.Main_OnCommand(40297, 0)                      -- unselect all tracks
  for _, t in ipairs({ ... }) do reaper.SetTrackSelected(t, true) end
end

local function body(a, b, c)
  -- a: [Volume Adjustment, Volume Adjustment]   b: [Volume Adjustment]   c: [nothing]
  ok(reaper.TrackFX_AddByName(a, FX, false, -1) == 0, "fixture a: first copy added")
  ok(reaper.TrackFX_AddByName(a, FX, false, -1) == 1, "fixture a: second copy added")
  ok(reaper.TrackFX_AddByName(b, FX, false, -1) == 0, "fixture b: copy added")
  if fail > 0 then return bail("the fixture would not build; is '" .. FX .. "' installed?") end

  ok(Strip.find_fx(reaper, a, NEEDLE) == 0, "find_fx: first of two real copies")
  ok(Strip.find_fx(reaper, c, NEEDLE) == nil, "find_fx: an empty real chain")

  local target = { x = 120, y = 140 }
  local have_js = reaper.JS_Window_Move ~= nil
  local ctl = Strip.new(reaper, { plugin = NEEDLE, x = have_js and target.x or nil,
                                  y = have_js and target.y or nil })

  -- GetSelectedTrack2 orders by position: selecting b first, then a, still gives a.
  reaper.Main_OnCommand(40297, 0)
  reaper.SetTrackSelected(b, true)
  reaper.SetTrackSelected(a, true)
  ok(reaper.GetSelectedTrack2(0, 0, true) == a, "first selected means first in track order")

  ctl.tick()
  ok(has_window(a, 0), "selected track: the first copy is floating")
  ok(not has_window(a, 1), "selected track: the second copy is not")
  ok(not has_window(b, 0), "a second selected track is left alone")

  if have_js then
    local hwnd = reaper.TrackFX_GetFloatingWindow(a, 0)
    -- REAPER applies a move a moment after JS_Window_Move returns (measured on
    -- 7.75 / GNOME Wayland: GetRect still reports the old position at once and
    -- the new one within 0.5 s), so tick as the defer loop would, then wait.
    for _ = 1, Strip.PLACE_FRAMES do ctl.tick() end
    local t0 = reaper.time_precise()
    while reaper.time_precise() - t0 < 0.6 do end
    local _, l, t = reaper.JS_Window_GetRect(hwnd)
    ok(math.abs(l - target.x) <= Strip.PLACE_TOLERANCE
       and math.abs(t - target.y) <= Strip.PLACE_TOLERANCE,
       "the window lands at the configured position",
       string.format("wanted %d,%d got %s,%s", target.x, target.y, tostring(l), tostring(t)))
  else
    print("skip  position check: js_ReaScriptAPI is not installed")
  end

  select_only(b)
  ctl.tick()
  ok(not has_window(a, 0), "changing selection closes the old window")
  ok(has_window(b, 0), "changing selection floats the new track's plugin")

  select_only(c)
  ctl.tick()
  ok(not has_window(b, 0), "a track without the plugin: the window closes")

  select_only(a)
  ctl.tick()
  ok(has_window(a, 0), "and coming back to a track brings its window back")

  select_only()
  ctl.tick()
  ok(not has_window(a, 0), "no selection: no window")

  select_only(b)
  ctl.tick()
  ctl.close()
  ok(not has_window(b, 0), "close() leaves nothing floating")
end

-- ----------------------------------------------------------- fixture + unwind

local tracks0 = reaper.CountTracks(0)
local selected = {}
for i = 0, reaper.CountSelectedTracks2(0, true) - 1 do
  selected[#selected + 1] = reaper.GetSelectedTrack2(0, i, true)
end

for i = 0, 2 do reaper.InsertTrackAtIndex(tracks0 + i, true) end
local a, b, c = reaper.GetTrack(0, tracks0), reaper.GetTrack(0, tracks0 + 1),
                reaper.GetTrack(0, tracks0 + 2)

local good, err = pcall(body, a, b, c)
if not good then fail = fail + 1; print("FAIL  raised: " .. tostring(err)) end

for _, t in ipairs({ c, b, a }) do pcall(reaper.DeleteTrack, t) end
reaper.Main_OnCommand(40297, 0)
for _, t in ipairs(selected) do
  if reaper.ValidatePtr2(0, t, "MediaTrack*") then reaper.SetTrackSelected(t, true) end
end
reaper.UpdateArrange()

ok(reaper.CountTracks(0) == tracks0, "the project has its original track count again")
local same = reaper.CountSelectedTracks2(0, true) == #selected
for i, t in ipairs(selected) do
  if reaper.GetSelectedTrack2(0, i - 1, true) ~= t then same = false end
end
ok(same, "and its original track selection")

print(string.format("%d passed, %d failed", pass, fail))
if os.exit then os.exit(fail == 0 and 0 or 1) end
