-- Floating Channel Strip -- the controller against a fake `reaper`.
--
-- Covers the rules the feature is made of: first selected track, first matching
-- instance, follows the selection, closes what it opened, places the window,
-- and does not fight a user who closed it. Cannot cover that REAPER answers the
-- calls the way the fake does -- verify_in_reaper.lua is that half.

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

-- ---------------------------------------------------------------- the fake

local function fake()
  local R = { tracks = {}, selected = {}, calls = {}, rects = {}, windows = {},
              moves = 0, js = true }
  -- a track is { fx = { {name=, own=, guid=}, ... }, valid = true }
  function R.track(fxs)
    local t = { fx = {}, valid = true }
    for i, f in ipairs(fxs) do
      t.fx[i] = { name = f[1], own = f[2] or f[1], guid = tostring(t) .. "#" .. i .. f[1] }
    end
    R.tracks[#R.tracks + 1] = t
    return t
  end
  function R.GetSelectedTrack2(_, i) return R.selected[i + 1] end
  function R.ValidatePtr2(_, t) return t ~= nil and t.valid end
  function R.TrackFX_GetCount(t) return #t.fx end
  function R.TrackFX_GetFXName(t, i) return true, t.fx[i + 1].name end
  function R.TrackFX_GetNamedConfigParm(t, i, key)
    if key == "fx_name" then return true, t.fx[i + 1].own end
    return false, ""
  end
  function R.TrackFX_GetFXGUID(t, i) return t.fx[i + 1] and t.fx[i + 1].guid end
  function R.TrackFX_Show(t, i, flag)
    local f = t.fx[i + 1]
    R.calls[#R.calls + 1] = { t, f.name, flag }
    if flag == 3 then
      R.windows[f.guid] = R.windows[f.guid] or { l = 400, t = 400 }
    elseif flag == 2 then R.windows[f.guid] = nil end
  end
  function R.TrackFX_GetFloatingWindow(t, i)
    return R.windows[t.fx[i + 1].guid]
  end
  function R.JS_Window_Move(w, x, y) w.l, w.t = x, y; R.moves = R.moves + 1 end
  function R.JS_Window_GetRect(w) return true, w.l, w.t, w.l + 300, w.t + 200 end
  return R
end

local function shown_count(R)
  local n = 0
  for _ in pairs(R.windows) do n = n + 1 end
  return n
end

local CS = "JS: Channel EQ (Magnolius)"

-- ---------------------------------------------------------------- matching

ok(Strip.matches(CS, "Channel EQ"), "substring matches")
ok(Strip.matches(CS, "channel eq"), "case does not matter")
ok(Strip.matches(CS, "  Channel EQ  "), "surrounding spaces are ignored")
ok(Strip.matches(CS, "(Magnolius)"), "parentheses are plain text, not a pattern")
ok(Strip.matches("VST3: Pro-Q 3 (FabFilter)", "Pro-Q 3"), "a hyphen is plain text")
ok(Strip.matches("a.b", "a.b") and not Strip.matches("axb", "a.b"), "a dot is not a wildcard")
ok(not Strip.matches(CS, ""), "an empty name matches nothing")
ok(not Strip.matches(CS, "   "), "a blank name matches nothing")
ok(not Strip.matches(CS, nil), "a nil name matches nothing")
ok(not Strip.matches(CS, "Compressor"), "a different plugin does not match")

-- ---------------------------------------------------------------- find_fx

do
  local R = fake()
  local t = R.track { {"JS: Volume"}, {CS}, {"JS: Other"}, {CS} }
  ok(Strip.find_fx(R, t, "Channel EQ") == 1, "first of two copies is taken")
  ok(Strip.find_fx(R, t, "Nothing") == nil, "no such plugin is nil")
  ok(Strip.find_fx(R, R.track {}, "Channel EQ") == nil, "an empty chain is nil")
  local renamed = R.track { {"My strip", CS} }
  ok(Strip.find_fx(R, renamed, "Channel EQ") == 0, "a renamed instance is found by its own name")
  local both = R.track { {"Channel EQ copy", "JS: Other"}, {CS} }
  ok(Strip.find_fx(R, both, "Channel EQ") == 0, "a shown-name hit counts")
end

-- ---------------------------------------------------------------- selection

do
  local R = fake()
  local a = R.track { {"JS: Volume"}, {CS} }
  local b = R.track { {CS} }
  local c = R.track { {CS}, {CS} }
  local ctl = Strip.new(R, { plugin = "Channel EQ", x = 50, y = 60 })

  ctl.tick()
  ok(shown_count(R) == 0 and #R.calls == 0, "nothing selected shows nothing")

  R.selected = { a, b }
  local tr, fx = ctl.tick()
  ok(tr == a and fx == 1, "first selected track is used, at the FX index of its plugin")
  ok(#R.calls == 1 and R.calls[1][1] == a and R.calls[1][3] == 3, "it was floated, once")
  ok(shown_count(R) == 1, "one window is open")

  local n = #R.calls
  for _ = 1, 20 do ctl.tick() end
  ok(#R.calls == n, "an unchanged selection makes no further calls")

  R.selected = { b }
  ctl.tick()
  ok(R.calls[#R.calls][1] == b and R.calls[#R.calls][3] == 3, "selection change floats the new track's plugin")
  ok(shown_count(R) == 1, "and only one window is open afterwards")
  local hid = false
  for _, call in ipairs(R.calls) do if call[1] == a and call[3] == 2 then hid = true end end
  ok(hid, "the previous track's window was closed")

  R.selected = { c, a }
  local _, fxc = ctl.tick()
  ok(fxc == 0, "with two copies the first insert is chosen")
  ok(R.windows[c.fx[1].guid] and not R.windows[c.fx[2].guid], "and it is that copy that floats")

  R.selected = {}
  ctl.tick()
  ok(shown_count(R) == 0, "deselecting everything closes the window")

  local plain = R.track { {"JS: Volume"} }
  R.selected = { plain }
  ctl.tick()
  ok(shown_count(R) == 0, "a track without the plugin shows nothing")
  R.selected = { a }
  ctl.tick()
  ok(shown_count(R) == 1, "and the next track with it shows it again")

  ctl.close()
  ok(shown_count(R) == 0, "close() takes the window with it")
  ctl.close()
  ok(true, "close() twice is harmless")
end

-- ---------------------------------------------------------------- placement

do
  local R = fake()
  local a = R.track { {CS} }
  local b = R.track { {CS} }
  local ctl = Strip.new(R, { plugin = "Channel EQ", x = 50, y = 60 })
  R.selected = { a }
  ctl.tick()
  local w = R.windows[a.fx[1].guid]
  ok(w.l == 50 and w.t == 60, "window lands at the configured position")
  local moves = R.moves
  for _ = 1, 30 do ctl.tick() end
  ok(R.moves == moves, "once it has landed it is left alone")

  R.selected = { b }
  ctl.tick()
  local wb = R.windows[b.fx[1].guid]
  ok(wb.l == 50 and wb.t == 60, "the next track's window lands in the same place")

  -- REAPER restores its remembered position a frame after creating the window
  wb.l, wb.t = 900, 700
  ctl.tick()
  ok(wb.l == 50 and wb.t == 60, "a position REAPER restores late is overridden")

  -- the user drags it after placement has finished
  for _ = 1, 30 do ctl.tick() end
  wb.l, wb.t = 900, 700
  for _ = 1, 30 do ctl.tick() end
  ok(wb.l == 900 and wb.t == 700, "a window the user has dragged is not pulled back")

  -- the user closes it: stays closed
  R.windows[b.fx[1].guid] = nil
  local calls = #R.calls
  for _ = 1, 30 do ctl.tick() end
  ok(#R.calls == calls and shown_count(R) == 0, "a window the user closed is not reopened")
  R.selected = {}
  ctl.tick()
  R.selected = { b }
  ctl.tick()
  ok(shown_count(R) == 1, "but reselecting the track brings it back")
end

do
  local R = fake()
  local a = R.track { {CS} }
  R.selected = { a }
  local ctl = Strip.new(R, { plugin = "Channel EQ", x = nil, y = nil })
  ctl.tick()
  ok(R.moves == 0 and shown_count(R) == 1, "nil position floats it without moving it")

  local R2 = fake()
  R2.JS_Window_Move, R2.JS_Window_GetRect = nil, nil
  local a2 = R2.track { {CS} }
  R2.selected = { a2 }
  local ctl2 = Strip.new(R2, { plugin = "Channel EQ", x = 10, y = 10 })
  local okc = pcall(ctl2.tick)
  ok(okc and shown_count(R2) == 1, "without js_ReaScriptAPI it still floats, unplaced")
end

-- ---------------------------------------------------------------- robustness

do
  local R = fake()
  local a = R.track { {CS} }
  local b = R.track { {CS} }
  local ctl = Strip.new(R, { plugin = "Channel EQ" })
  R.selected = { a }
  ctl.tick()
  a.valid = false                       -- the track is deleted under it
  R.windows[a.fx[1].guid] = nil         -- and REAPER took its windows with it
  R.selected = { b }
  local okc = pcall(ctl.tick)
  ok(okc, "a deleted previous track does not raise")
  ok(R.calls[#R.calls][1] == b, "the new track is still shown")

  -- the chain is reordered while shown: the old window must be closed by GUID
  local c = R.track { {"JS: Volume"}, {CS} }
  R.selected = { c }
  ctl.tick()
  local f1, f2 = c.fx[1], c.fx[2]
  c.fx = { f2, f1 }                     -- plugin moves to the front
  R.selected = {}
  ctl.tick()
  ok(shown_count(R) == 0, "a window is closed correctly after its chain was reordered")
end

print(string.format("%d passed, %d failed", pass, fail))
if os.exit then os.exit(fail == 0 and 0 or 1) end
