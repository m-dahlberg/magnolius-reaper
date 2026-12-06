-- @noindex
-- Plugin Manager -- the project edge.
--
-- The only file that touches the project. insert() adds a plugin to the end of
-- the FX chain of every selected track; toggle_chains() and close_chains() open
-- and shut FX chain windows. installed() only reads.

local M = {}

-- Every installed plugin as { name = "VST3: Pro-Q 3 (FabFilter)", ident = ... }.
-- EnumInstalledFX is the list REAPER's own Add FX browser is built from, so it
-- includes formats and plugins that are on no track. Called with -1 first it
-- would re-scan JSFX; that is a user action in REAPER and not ours to trigger.
function M.installed()
  local out = {}
  if not reaper or not reaper.EnumInstalledFX then return out end
  local i = 0
  while true do
    local ok, name, ident = reaper.EnumInstalledFX(i)
    if not ok then break end
    if name and name ~= "" then out[#out + 1] = { name = name, ident = ident } end
    i = i + 1
  end
  return out
end

-- Appends `name` to every selected track. Returns the number of tracks it
-- reached and, when it stopped early or never started, a reason:
--
--   "empty"     the slot is blank
--   "no track"  nothing is selected
--   "missing"   REAPER does not know the plugin -- uninstalled, or renamed by
--               an update. The first track is the probe: if it fails nothing
--               has been changed and the rest are never tried. If a LATER
--               track fails the run stops there and returns the count done
--               WITH the reason, so the caller can say it was partial.
--
-- instantiate = -1 always makes a NEW instance at the end of the chain. 1
-- would reuse an existing one, which is the wrong answer for "add a second
-- compressor".
function M.insert(name)
  if not name or name == "" then return 0, "empty" end
  if not reaper then return 0, "no track" end
  local n = reaper.CountSelectedTracks(0)
  if n == 0 then return 0, "no track" end

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  local done, reason = 0, nil
  for i = 0, n - 1 do
    local tr = reaper.GetSelectedTrack(0, i)
    local fx = reaper.TrackFX_AddByName(tr, name, false, -1)
    if fx < 0 then
      reason = "missing"
      break
    end
    done = done + 1
  end
  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock("Insert FX: " .. name, -1)
  reaper.UpdateArrange()

  return done, reason
end

------------------------------------------------------------------ FX chains
-- TrackFX_GetChainVisible answers -1 for a hidden chain, the index of the FX
-- showing for a visible one, and -2 for a visible chain with nothing selected in
-- it. Anything but -1 is open. TrackFX_Show's flag 1 opens the chain window and
-- 0 hides it; the index is only read for flags 2 and 3 (the floating windows),
-- which is why 0 is passed here.

local INPUT_FX = 0x1000000      -- the index space TrackFX_Show uses for input FX

local function selected_tracks()
  local out = {}
  if not reaper then return out end
  for i = 0, reaper.CountSelectedTracks(0) - 1 do
    out[#out + 1] = reaper.GetSelectedTrack(0, i)
  end
  return out
end

-- One key to open or close the FX chain of the selected tracks. If ANY of them
-- has its chain open the press closes them all, otherwise it opens them all --
-- so with a mixed selection the first press levels it and the second flips it,
-- rather than swapping which tracks are open.
--
-- Returns "shown" or "hidden" and the number of tracks it acted on; or nil and
-- "no track".
function M.toggle_chains()
  local sel = selected_tracks()
  if #sel == 0 then return nil, "no track" end
  local any = false
  for _, tr in ipairs(sel) do
    if reaper.TrackFX_GetChainVisible(tr) ~= -1 then any = true break end
  end
  for _, tr in ipairs(sel) do
    reaper.TrackFX_Show(tr, 0, any and 0 or 1)
  end
  return any and "hidden" or "shown", #sel
end

-- Shuts every FX chain window in the project: every track's chain and input-FX
-- chain, the master's, and every take's. Floating plugin windows are not
-- chains and are left alone. Returns how many it closed.
function M.close_chains()
  if not reaper then return 0 end
  local n = 0

  local function track(tr)
    if reaper.TrackFX_GetChainVisible(tr) ~= -1 then
      reaper.TrackFX_Show(tr, 0, 0)
      n = n + 1
    end
    if reaper.TrackFX_GetRecChainVisible(tr) ~= -1 then
      reaper.TrackFX_Show(tr, INPUT_FX, 0)
      n = n + 1
    end
  end

  local master = reaper.GetMasterTrack(0)
  if master then track(master) end
  for i = 0, reaper.CountTracks(0) - 1 do track(reaper.GetTrack(0, i)) end

  for i = 0, reaper.CountMediaItems(0) - 1 do
    local item = reaper.GetMediaItem(0, i)
    for t = 0, reaper.CountTakes(item) - 1 do
      local take = reaper.GetTake(item, t)
      if take and reaper.TakeFX_GetChainVisible(take) ~= -1 then
        reaper.TakeFX_Show(take, 0, 0)
        n = n + 1
      end
    end
  end
  return n
end

return M
