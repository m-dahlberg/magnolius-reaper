-- @noindex
-- Floating Channel Strip -- the whole behaviour, with `reaper` passed in.
--
-- One fact makes it small: the plugin to show is a pure function of the
-- selection -- the FIRST selected track, and on it the FIRST FX whose name
-- contains the wanted text. Every frame the controller recomputes that pair,
-- compares it with what it last showed, and acts only when it differs. So it
-- never fights the user: close the window by hand and it stays closed until the
-- selection moves on.
--
-- This is the only file that touches the project, and it takes `reaper` as an
-- argument so the headless suite can drive it through a fake.

local M = {}

-- The window is placed again for a few frames after it opens: REAPER restores
-- the window's remembered position as it creates it, which would otherwise
-- undo the move made on the very first frame. Capped, so a window manager
-- that never lands exactly on the target (title-bar offsets) is not chased
-- forever, and a user who drags the window right after it opens is not fought.
M.PLACE_FRAMES = 12
M.PLACE_TOLERANCE = 3        -- pixels

-- Case-insensitive plain substring. Plain on purpose: plugin names are full of
-- magic characters -- "JS: Channel EQ (Magnolius)" has parentheses.
function M.matches(name, needle)
  if type(name) ~= "string" or type(needle) ~= "string" then return false end
  needle = needle:match("^%s*(.-)%s*$")
  if needle == "" then return false end
  return name:lower():find(needle:lower(), 1, true) ~= nil
end

-- Index of the first FX on `track` whose name matches, or nil. Both names are
-- tried: the one shown in the chain (which is the user's rename, if any) and
-- the plugin's own, so a renamed instance is still found by what it is.
function M.find_fx(R, track, needle)
  for i = 0, R.TrackFX_GetCount(track) - 1 do
    local _, shown = R.TrackFX_GetFXName(track, i, "")
    local hit = M.matches(shown, needle)
    if not hit then
      local got, own = R.TrackFX_GetNamedConfigParm(track, i, "fx_name")
      hit = got and M.matches(own, needle)
    end
    if hit then return i end
  end
  return nil
end

-- Where the FX with this GUID sits now. The chain may have been reordered since
-- it was shown, so an index remembered across frames cannot be trusted.
local function locate(R, track, guid)
  for i = 0, R.TrackFX_GetCount(track) - 1 do
    if R.TrackFX_GetFXGUID(track, i) == guid then return i end
  end
  return nil
end

local function first_selected(R)
  return R.GetSelectedTrack2(0, 0, true)     -- true: the master counts
end

-- cfg: { plugin = "name", x = number|nil, y = number|nil }
function M.new(R, cfg)
  local self = { shown = nil, place_left = 0 }

  local function can_place()
    return cfg.x ~= nil and cfg.y ~= nil and R.JS_Window_Move ~= nil
  end

  local function hide_shown()
    local s = self.shown
    self.shown, self.place_left = nil, 0
    if not s or not R.ValidatePtr2(0, s.track, "MediaTrack*") then return end
    local i = locate(R, s.track, s.guid)
    if i then R.TrackFX_Show(s.track, i, 2) end       -- 2: hide floating window
  end

  local function place(track, fx)
    local hwnd = R.TrackFX_GetFloatingWindow(track, fx)
    if not hwnd then return end                        -- not created yet
    if R.JS_Window_GetRect then
      local ok, l, t = R.JS_Window_GetRect(hwnd)
      if ok and math.abs(l - cfg.x) <= M.PLACE_TOLERANCE
            and math.abs(t - cfg.y) <= M.PLACE_TOLERANCE then
        self.place_left = 0                            -- it has landed
        return
      end
    end
    R.JS_Window_Move(hwnd, cfg.x, cfg.y)
  end

  -- One frame. Returns what is on show: track, fx index; or nil.
  function self.tick()
    local track = first_selected(R)
    local fx = track and M.find_fx(R, track, cfg.plugin) or nil
    local guid = fx and R.TrackFX_GetFXGUID(track, fx) or nil

    local s = self.shown
    if not (s and s.track == track and s.guid == guid) then
      hide_shown()
      if fx then
        R.TrackFX_Show(track, fx, 3)                   -- 3: show floating window
        self.shown = { track = track, guid = guid }
        self.place_left = can_place() and M.PLACE_FRAMES or 0
      end
    end

    if self.shown and self.place_left > 0 then
      self.place_left = self.place_left - 1
      place(self.shown.track, fx)
    end
    return self.shown and track, self.shown and fx
  end

  -- Takes the window with it: the script is the toggle, so stopping it leaves
  -- nothing floating behind.
  function self.close() hide_shown() end

  return self
end

return M
