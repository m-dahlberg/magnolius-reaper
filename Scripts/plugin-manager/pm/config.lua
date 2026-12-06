-- @noindex
-- Plugin Manager -- the nine categories, each holding nine plugins.
--
-- Pure enough to load headlessly: every function that talks to REAPER guards on
-- `reaper` and hands back the defaults when there is none.
--
-- One store, and it is GLOBAL. Track Manager's slots belong to a session
-- because a track called "drums" only exists in that project; a plugin is
-- installed on the machine, so its slot is the same whichever project is open.
-- That also means nothing here is written into the .RPP.
--
-- A slot holds the string TrackFX_AddByName takes -- "VST3: Pro-Q 3
-- (FabFilter)" -- which is exactly what TrackFX_GetFXName and EnumInstalledFX
-- return, so assigning a plugin is a copy and inserting it is the same string
-- going back. Nothing is parsed on the way through; display labels are derived
-- from it (pm/fxlist.lua) and never stored.
--
-- One ExtState key per field (cat.3.name, slot.3.7) rather than one key
-- holding joined strings: a joined value needs an escape, and an escape is a
-- bug waiting for the first plugin with the delimiter in its name.

local M = {}

M.EXT_SECTION = "plugin_manager"
M.NCATS  = 9
M.NSLOTS = 9

-- Something in the nine boxes on first run beats nine blanks. They are only
-- names; every one is editable.
M.DEFAULT_NAMES = { "EQ", "Compressors", "Reverb", "Delay", "Saturation",
                    "Modulation", "Utility", "Mastering", "Misc" }

function M.new()
  -- keep_focus: take keyboard focus back whenever the panel loses it (see
  -- pm/focus.lua). On by default, because a panel whose number keys stop working
  -- after the first insert reads as broken; off is for typing into REAPER
  -- itself while the panel is open.
  local cfg = { cats = {}, keep_focus = true }
  for c = 1, M.NCATS do
    local slots = {}
    for s = 1, M.NSLOTS do slots[s] = "" end
    cfg.cats[c] = { name = M.DEFAULT_NAMES[c] or ("Category " .. c),
                    slots = slots }
  end
  return cfg
end

local function name_key(c) return "cat." .. c .. ".name" end
local function slot_key(c, s) return "slot." .. c .. "." .. s end

-- An unnamed category is not an error -- the user may clear a box to hide it --
-- so "" is stored and loaded as ""; only a MISSING key falls back to the
-- default. HasExtState is what tells the two apart.
function M.load()
  local cfg = M.new()
  if not reaper then return cfg end
  if reaper.HasExtState(M.EXT_SECTION, "keep_focus") then
    cfg.keep_focus = reaper.GetExtState(M.EXT_SECTION, "keep_focus") == "true"
  end
  for c = 1, M.NCATS do
    if reaper.HasExtState(M.EXT_SECTION, name_key(c)) then
      cfg.cats[c].name = reaper.GetExtState(M.EXT_SECTION, name_key(c))
    end
    for s = 1, M.NSLOTS do
      cfg.cats[c].slots[s] = reaper.GetExtState(M.EXT_SECTION, slot_key(c, s))
    end
  end
  return cfg
end

-- The single write entry point. Everything the panel edits goes through here,
-- which is also the one function a stub-driven test has to replace to keep a
-- frame from writing over the user's real settings.
function M.save(cfg)
  if not reaper then return end
  reaper.SetExtState(M.EXT_SECTION, "keep_focus", tostring(cfg.keep_focus), true)
  for c = 1, M.NCATS do
    reaper.SetExtState(M.EXT_SECTION, name_key(c), cfg.cats[c].name or "", true)
    for s = 1, M.NSLOTS do
      reaper.SetExtState(M.EXT_SECTION, slot_key(c, s),
                         cfg.cats[c].slots[s] or "", true)
    end
  end
end

-- What a category shows in the list: its name, or its number when blank, so an
-- emptied name still reads as a row rather than a gap.
function M.cat_label(cfg, c)
  local n = cfg.cats[c] and cfg.cats[c].name or ""
  if n == "" then return "Category " .. c end
  return n
end

return M
