-- @noindex
-- Plugin Manager -- the panel.
--
-- Two pages, and the numpad drives both. Each is a 3x3 grid laid out like the
-- numpad itself -- 7 8 9 on top, 1 2 3 at the bottom -- so the cell you want is
-- where your fingers already are:
--
--   categories   nine named boxes.                numpad 1-9 opens one
--   plugins      the nine plugins in one box.     numpad 1-9 inserts one,
--                                                 numpad 0   goes back
--
-- Inserting returns to the categories page: the next plugin is usually in a
-- different category, and the page you are on is then always the same one.
-- Two more keys work on either page and act on FX chain windows:
-- numpad * opens or closes the chain of the selected tracks, numpad / closes
-- every chain window there is. Every key that acts ignores its own repeat for a
-- moment (pm/gate.lua): one push sometimes arrives twice, and a doubled * undoes
-- itself while a doubled digit lands on the page the first one just opened.
--
-- EDIT is a mode, not a third page. Off, the panel is a launcher and the number
-- keys can only ever insert. On, the plugins page splits in two -- the nine
-- slots on the left, every installed plugin with a search box on the right --
-- and the slots become drop targets. Number keys stop inserting while it is on,
-- so a stray press while arranging cannot put a plugin on a track.
--
-- WHY THE DRAG SOURCE IS INSIDE THE PANEL. ReaImGui receives OS file drops and
-- its own payloads; REAPER's Add FX browser and FX chain drag with an internal
-- mechanism neither of those can see. So the panel carries its own list of
-- everything installed, and the drag runs from it to the slots. Click-then-click
-- does the same job for anyone who prefers it. (test/drop_spike.lua asks whether
-- a drag from REAPER itself ever arrives.)
--
-- Keys only arrive while this window has focus, same as Track Manager, and for
-- the same reason: ReaImGui gets keys for its own window and nothing else. A new
-- window takes focus by itself, so numpad + then 2 then 3 works without a
-- click. Getting it BACK after something else takes it is pm/window.lua's job,
-- and needs js_ReaScriptAPI: ImGui's own request just flashes the title bar.

local Config  = require "pm.config"
local Apply   = require "pm.apply"
local Fxlist  = require "pm.fxlist"
local Instance = require "pm.instance"
local Focus   = require "pm.focus"
local Window  = require "pm.window"
local Gate    = require "pm.gate"
local Palette = require "pm.palette"
local Tile    = require "pm.tile"

local M = {}

local ImGui, ctx, script_dir
local cfg = Config.new()

local TITLE = "Plugin Manager"     -- also how pm/window.lua finds the window
local PAYLOAD = "PM_FX"
local LIST_LIMIT = 150         -- rows drawn from the installed list at once

-- Numpad order, top row first. The keys are the slot numbers, so nothing else
-- in the panel needs to know the grid is not 1..9 reading order.
local GRID = { { 7, 8, 9 }, { 4, 5, 6 }, { 1, 2, 3 } }
local GAP = 4

-- Window sizes. Edit mode is two columns and wants the room; both are applied
-- on the toggle only, so a window the user has resized is not fought every frame.
local SIZE_PLAIN = { 330, 335 }
local SIZE_EDIT  = { 680, 420 }
local FOOTER_H   = 88          -- what the edit columns leave for the footer

local focus = Focus.new()
local gate_chain, gate_shut = Gate.new(), Gate.new()
local gate_slot = {}            -- one per digit, built in _init

local function new_gates()
  gate_chain, gate_shut = Gate.new(), Gate.new()
  gate_slot = {}
  for i = 1, Config.NSLOTS do gate_slot[i] = Gate.new(Gate.DIGIT_GAP) end
end

local ST = {
  page = "cats", cat = 1,
  edit = false,
  picked = nil,                -- a plugin chosen in the list, waiting for a slot
  query = "",
  installed = nil,             -- loaded the first time Edit is switched on
  status = "", status_bad = false, status_until = 0,
  resize = nil,                -- { w, h } to apply on the next frame
  close = false,
  err = nil,
}

local COL_GREY = 0x808080FF
local COL_RED  = 0xE05050FF
local COL_OK   = 0x50C878FF

local WIN_FLAGS, BORDER, KEY_SLOT
local KEY_CLOSE, KEY_BACK, KEY_CHAIN, KEY_SHUT
local HAVE_HINT, HAVE_JS

-- An optional ImGui symbol has to be ASKED for, not assumed: the ReaImGui shim
-- raises on an unknown field rather than returning nil, so `ImGui.A or ImGui.B`
-- never gets a chance to run.
local function opt(name)
  local ok, v = pcall(function() return ImGui[name] end)
  if ok then return v end
  return nil
end

local function now()
  if reaper and reaper.time_precise then return reaper.time_precise() end
  return os.clock()
end

--------------------------------------------------------------- counted stacks
-- BeginDisabled/EndDisabled through a counted pair, so an error thrown
-- mid-frame cannot leave the stack unbalanced. Unbalanced, ImGui.End raises its
-- own error over the top of the real one -- outside the pcall -- and the panel
-- dies reporting the symptom while hiding the cause.

local depth = { dis = 0, style = 0 }

local function begin_disabled(cond)
  ImGui.BeginDisabled(ctx, cond)
  depth.dis = depth.dis + 1
end

local function end_disabled()
  if depth.dis < 1 then return end
  depth.dis = depth.dis - 1
  ImGui.EndDisabled(ctx)
end

local function unwind()
  while depth.dis > 0 do end_disabled() end
  if depth.style > 0 then
    ImGui.PopStyleColor(ctx, depth.style)
    depth.style = 0
  end
end

-- Style colours through a counted pair, for the same reason as the disabled stack.
local function push_style(which, col)
  ImGui.PushStyleColor(ctx, which, col)
  depth.style = depth.style + 1
end

local function pop_style(n)
  n = math.min(n or 1, depth.style)
  if n < 1 then return end
  depth.style = depth.style - n
  ImGui.PopStyleColor(ctx, n)
end

-- Everything drawn between push_tint(c) and pop_tint() is a button of category
-- c's colour. Three styles go on, so three come off.
local function push_tint(c)
  local rest, hover, active = Palette.states(c)
  push_style(ImGui.Col_Button, rest)
  push_style(ImGui.Col_ButtonHovered, hover)
  push_style(ImGui.Col_ButtonActive, active)
end

local function pop_tint() pop_style(3) end

local function help(text) ImGui.TextColored(ctx, COL_GREY, text) end

local function say(text, bad)
  ST.status, ST.status_bad, ST.status_until = text, bad and true or false, now() + 4
end

local function plural(n, word) return string.format("%d %s%s", n, word, n == 1 and "" or "s") end

--------------------------------------------------------------------- actions

local function slots() return cfg.cats[ST.cat].slots end

local function open_cat(c)
  ST.cat, ST.page, ST.picked = c, "plugs", nil
end

local function back()
  ST.page, ST.picked = "cats", nil
end

-- Edit mode is where the list lives, so it is filled the first time edit is
-- switched on and not before: enumerating a few thousand plugins is not
-- something to do at launch for a panel that is usually just used.
local function set_edit(on)
  ST.edit, ST.picked = on, nil
  ST.resize = on and SIZE_EDIT or SIZE_PLAIN
  if on and not ST.installed then ST.installed = Apply.installed() end
end

local function assign(s, name)
  slots()[s] = name or ""
  ST.picked = nil
  Config.save(cfg)
end

-- Insert and report. A failure stays on the page it happened on: a "no track
-- selected" that threw you back to the categories would read as the key having
-- done something.
local function press_slot(s)
  if ST.edit then return end
  local name = slots()[s]
  if not name or name == "" then return end
  local n, why = Apply.insert(name)
  if n > 0 and why then
    -- Partial: some tracks have it and some do not. Worth saying out loud,
    -- because the panel is about to look exactly as it does after a success.
    say(string.format("%s reached only %s", Fxlist.short(name), plural(n, "track")), true)
    back()
  elseif n > 0 then
    say(string.format("Inserted %s on %s", Fxlist.short(name), plural(n, "track")))
    back()
  elseif why == "no track" then
    say("Select a track first", true)
  elseif why == "missing" then
    say(Fxlist.short(name) .. " is not installed", true)
  end
end

-- Opening a chain window moves keyboard focus to it; Keep focus (pm/focus.lua)
-- is what gets the numpad back, so * then 2 then 3 is a sequence you can type.
local function press_chain()
  local what, n = Apply.toggle_chains()
  if not what then
    say("Select a track first", true)
  else
    say(string.format("FX chain %s on %s", what == "shown" and "opened" or "closed",
                      plural(n, "track")))
  end
end

local function press_shut()
  local n = Apply.close_chains()
  say(n == 0 and "No FX chain windows open" or ("Closed " .. plural(n, "FX chain window")))
end

------------------------------------------------------------------------ keys

local function keys()
  -- Skipped entirely while a text field owns the keyboard, or typing "1" into a
  -- name fires slot 1.
  if ImGui.IsAnyItemActive(ctx) then return end
  local function pressed(k) return k and ImGui.IsKeyPressed(ctx, k, false) end

  if pressed(KEY_CLOSE) then ST.close = true return end
  if pressed(KEY_CHAIN) then
    if Gate.pass(gate_chain, now()) then press_chain() end
    return
  end
  if pressed(KEY_SHUT) then
    if Gate.pass(gate_shut, now()) then press_shut() end
    return
  end
  if ST.page == "plugs" and pressed(KEY_BACK) then back() return end

  for i = 1, Config.NSLOTS do
    -- A press the gate drops falls through to the next digit rather than ending
    -- the scan: only the repeat of the SAME key is discarded.
    if pressed(KEY_SLOT[i]) and Gate.pass(gate_slot[i], now()) then
      if ST.page == "cats" then open_cat(i) else press_slot(i) end
      return                      -- one key, one action: the page just changed
    end
  end
end

------------------------------------------------------------------------ grid

-- Calls draw(n, w, h) for the nine cells in numpad order, each `h` tall and a
-- third of `avail` wide less the gaps. Cells are laid on a line with SameLine,
-- so each draw() must submit exactly one item (a group counts as one).
local function grid(avail, h, draw)
  local w = math.max(40, math.floor((avail - 2 * GAP) / 3))
  for _, row in ipairs(GRID) do
    for col, n in ipairs(row) do
      if col > 1 then ImGui.SameLine(ctx, 0, GAP) end
      draw(n, w, h)
    end
  end
end

local function draw_edit_toggle()
  local rv, v = ImGui.Checkbox(ctx, "Edit", ST.edit)
  if rv then set_edit(v) end
end

------------------------------------------------------------------- categories

local TILE_TEXT = 0xFFFFFFFF   -- the palette is tuned for white text
local TILE_DIM  = 0xFFFFFFA0   -- empty slots and format tags: present, not loud
local TILE_PAD  = { 7, 5 }     -- inset from the tile's edge

-- A tile's text, drawn over the button that was just submitted: the number in
-- the upper-left corner, the name centred on the tile, and -- on a plugin
-- tile -- the format tag in the upper-right corner. A button label can only
-- centre one block of text, so the button gets no visible label and this draws
-- everything.
--
-- A long name wraps onto a second line at a space (pm/tile.lua) and past that is
-- clipped to the tile, never spilled into the next one; the tooltip carries the
-- whole name. opts: tag = "VST3", col = colour for the name.
local function draw_tile_text(num, name, opts)
  opts = opts or {}
  local x1, y1 = ImGui.GetItemRectMin(ctx)
  local x2, y2 = ImGui.GetItemRectMax(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)
  local pad_x, pad_y = TILE_PAD[1], TILE_PAD[2]

  local function measure(s) return (ImGui.CalcTextSize(ctx, s)) end
  local _, th = ImGui.CalcTextSize(ctx, "Ag")
  local lines = Tile.wrap(name, (x2 - x1) - 2 * pad_x, measure, 2)

  ImGui.DrawList_PushClipRect(dl, x1, y1, x2, y2, true)
  ImGui.DrawList_AddText(dl, x1 + pad_x, y1 + pad_y, TILE_TEXT, tostring(num))
  if opts.tag and opts.tag ~= "" then
    ImGui.DrawList_AddText(dl, x2 - pad_x - measure(opts.tag), y1 + pad_y,
                           TILE_DIM, opts.tag)
  end

  -- The block of lines is centred on the tile; two lines are kept clear of the
  -- number and tag row above them.
  local y0 = y1 + (y2 - y1 - #lines * th) / 2
  if #lines > 1 then y0 = math.max(y0, y1 + pad_y + th - 2) end
  for i, line in ipairs(lines) do
    -- Centred, but never left of the edge: a line wider than the tile starts at
    -- its left side and is clipped on the right.
    local lx = math.max(x1 + pad_x, x1 + (x2 - x1 - measure(line)) / 2)
    ImGui.DrawList_AddText(dl, lx, y0 + (i - 1) * th, opts.col or TILE_TEXT, line)
  end
  ImGui.DrawList_PopClipRect(dl)
end

local function draw_cats()
  ImGui.Text(ctx, "Categories")
  ImGui.SameLine(ctx)
  draw_edit_toggle()
  ImGui.Separator(ctx)

  local avail = ImGui.GetContentRegionAvail(ctx)
  if ST.edit then
    -- A cell is its number, which opens the category, over a text box for the
    -- name. A button cannot hold a text field, so this cell is a group.
    grid(avail, 0, function(c, w)
      ImGui.BeginGroup(ctx)
      push_tint(c)
      if ImGui.SmallButton(ctx, string.format("%d##open%d", c, c)) then open_cat(c) end
      pop_tint()
      ImGui.SetNextItemWidth(ctx, w)
      local rv, v = ImGui.InputText(ctx, "##catname" .. c, cfg.cats[c].name)
      if rv then cfg.cats[c].name = v end
      if ImGui.IsItemDeactivatedAfterEdit(ctx) then Config.save(cfg) end
      ImGui.EndGroup(ctx)
    end)
    return
  end

  grid(avail, 62, function(c, w, h)
    push_tint(c)
    if ImGui.Button(ctx, "##cat" .. c, w, h) then open_cat(c) end
    pop_tint()
    draw_tile_text(c, Config.cat_label(cfg, c))
    if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, Config.cat_label(cfg, c)) end
  end)
end

------------------------------------------------------------------------ slots

-- One slot as a button: its number, its short name, its format. Empty slots are
-- disabled outside edit mode -- a dead square reads as dead -- and in edit mode
-- are the drop target they exist to be.
-- What a slot tile writes on itself: its name and format, or a dim "(empty)".
local function draw_slot_text(s, name)
  if name == "" then
    draw_tile_text(s, "(empty)", { col = TILE_DIM })
  else
    draw_tile_text(s, Fxlist.short(name), { tag = (Fxlist.split(name)) })
  end
end

local function draw_slot_plain(s, w, h)
  local name = slots()[s] or ""
  begin_disabled(name == "")
  push_tint(ST.cat)
  if ImGui.Button(ctx, "##slot" .. s, w, h) then press_slot(s) end
  pop_tint()
  end_disabled()
  draw_slot_text(s, name)
  if name ~= "" and ImGui.IsItemHovered(ctx) then
    ImGui.SetTooltip(ctx, Fxlist.label(name))
  end
end

-- The edit-mode slot: the same button, now accepting a drop or a click when a
-- plugin is picked, with a narrow clear button on its right edge.
local CLEAR_W = 20
local function draw_slot_edit(s, w, h)
  local name = slots()[s] or ""
  push_tint(ST.cat)
  local clicked = ImGui.Button(ctx, "##slot" .. s, w - CLEAR_W - 2, h)
  pop_tint()
  draw_slot_text(s, name)
  if clicked and ST.picked then assign(s, ST.picked) end
  -- Straight after the item it belongs to, or it targets the wrong widget.
  if ImGui.BeginDragDropTarget(ctx) then
    local dropped, payload = ImGui.AcceptDragDropPayload(ctx, PAYLOAD)
    if dropped and payload and payload ~= "" then assign(s, payload) end
    ImGui.EndDragDropTarget(ctx)
  end
  ImGui.SameLine(ctx, 0, 2)
  begin_disabled(name == "")
  if ImGui.Button(ctx, "x##clear" .. s, CLEAR_W, h) then assign(s, "") end
  end_disabled()
end

----------------------------------------------------------------- plugin list

-- The searchable list of everything installed. Each row drags, and clicking one
-- picks it for the next slot click.
local function draw_plugin_list()
  if ST.picked then
    help("Picked: " .. Fxlist.short(ST.picked) .. " - click a slot")
  else
    help("Drag a plugin onto a slot, or click it, then a slot")
  end

  ImGui.SetNextItemWidth(ctx, -1)
  local rv, q
  if HAVE_HINT then
    rv, q = ImGui.InputTextWithHint(ctx, "##query", "search - several words all must match", ST.query)
  else
    rv, q = ImGui.InputText(ctx, "##query", ST.query)
  end
  if rv then ST.query = q end

  local rows, total = Fxlist.filter(ST.installed or {}, ST.query, LIST_LIMIT)
  -- The list takes what is left below the box, less a line for the count.
  if ImGui.BeginChild(ctx, "##inst", 0, -22, BORDER or 0) then
    for i, row in ipairs(rows) do
      local sel = ST.picked == row.name
      if ImGui.Selectable(ctx, Fxlist.label(row.name) .. "##inst" .. i, sel) then
        ST.picked = (not sel) and row.name or nil
      end
      if ImGui.BeginDragDropSource(ctx) then
        ImGui.SetDragDropPayload(ctx, PAYLOAD, row.name)
        ImGui.Text(ctx, Fxlist.short(row.name))
        ImGui.EndDragDropSource(ctx)
      end
    end
    if #rows == 0 then help("nothing matches") end
    ImGui.EndChild(ctx)
  end
  if total > #rows then
    help(string.format("%d more - narrow the search", total - #rows))
  else
    help(plural(total, "plugin"))
  end
end

------------------------------------------------------------------------ plugs

local function draw_plugs_header()
  if ImGui.Button(ctx, "< Back", 56, 0) then back() end
  ImGui.SameLine(ctx)
  ImGui.TextColored(ctx, Palette.shade(Palette.base(ST.cat), 1.45),
                    Config.cat_label(cfg, ST.cat))
  ImGui.SameLine(ctx)
  draw_edit_toggle()
  ImGui.Separator(ctx)
end

local function draw_plugs()
  draw_plugs_header()

  if not ST.edit then
    grid(ImGui.GetContentRegionAvail(ctx), 62, draw_slot_plain)
    return
  end

  -- Two columns: the slots, and the list that fills them. Left is fixed and
  -- the list takes the rest; both stop above the footer.
  local left = 3 * 96 + 2 * GAP
  if ImGui.BeginChild(ctx, "##slots", left, -FOOTER_H) then
    grid(left, 56, draw_slot_edit)
    ImGui.EndChild(ctx)
  end
  ImGui.SameLine(ctx)
  if ImGui.BeginChild(ctx, "##right", 0, -FOOTER_H) then
    draw_plugin_list()
    ImGui.EndChild(ctx)
  end
end

local function draw_footer()
  ImGui.Dummy(ctx, 1, 2)
  if ST.status ~= "" and now() < ST.status_until then
    ImGui.TextColored(ctx, ST.status_bad and COL_RED or COL_OK, ST.status)
  else
    ImGui.Text(ctx, " ")
  end
  if ST.edit then
    help("Numpad 1-9 open categories only while editing")
  elseif ST.page == "cats" then
    help("Numpad 1-9 open a category")
  else
    help("Numpad 1-9 insert, 0 goes back")
  end
  help("* FX chain of selected   / closes all   + closes")
  if HAVE_JS then
    local rv, v = ImGui.Checkbox(ctx, "Keep focus", cfg.keep_focus)
    if rv then
      cfg.keep_focus = v
      Config.save(cfg)
    end
    if ImGui.IsItemHovered(ctx) then
      ImGui.SetTooltip(ctx, "Take keyboard focus back whenever this panel loses it,\n"
                         .. "so the numpad keeps working after a click in REAPER.\n"
                         .. "Switch off to type into REAPER with the panel open.")
    end
  else
    help("Click this panel to use the keys (no js_ReaScriptAPI)")
  end
end

local function frame()
  keys()
  if ST.page == "cats" then draw_cats() else draw_plugs() end
  draw_footer()
end

------------------------------------------------------------------ test hooks

-- Everything start() does except enter the defer loop. Split out so a test can
-- drive one frame against a stub: the panel is otherwise the only file the
-- suites cannot execute, and it is where a renamed field lands -- as a nil read
-- that errors the frame and takes the whole panel below it with it.
-- have_js: leave nil to detect js_ReaScriptAPI; a test passes true or false.
function M._init(imgui, dir, have_js)
  ImGui, script_dir = imgui, dir
  if have_js == nil then have_js = Window.available() end
  HAVE_JS = have_js and true or false
  Window.forget()

  WIN_FLAGS = (opt("WindowFlags_TopMost") or 0)
            | (opt("WindowFlags_NoDocking") or 0)
  BORDER    = opt("ChildFlags_Border")
  KEY_CLOSE = opt("Key_KeypadAdd")
  KEY_BACK  = opt("Key_Keypad0")
  KEY_CHAIN = opt("Key_KeypadMultiply")
  KEY_SHUT  = opt("Key_KeypadDivide")
  HAVE_HINT = opt("InputTextWithHint") ~= nil
  KEY_SLOT = {}
  for i = 1, Config.NSLOTS do KEY_SLOT[i] = opt("Key_Keypad" .. i) end

  cfg = Config.load()
  ST.page, ST.cat, ST.edit, ST.picked = "cats", 1, false, nil
  ST.query, ST.installed = "", nil
  ST.status, ST.status_until = "", 0
  ST.resize, ST.close, ST.err = nil, false, nil
  focus = Focus.new()
  new_gates()
  depth.dis, depth.style = 0, 0

  ctx = imgui.CreateContext("Plugin Manager")
  return ST, cfg
end

-- Renders one frame and closes anything it left open. Returns ok, err rather
-- than throwing, so no caller has to remember the unwind.
function M._frame()
  depth.dis, depth.style = 0, 0
  local ok, err = pcall(frame)
  if not ok then unwind() end
  return ok, err
end

function M._cfg() return cfg end
function M._state() return ST end
function M._depth() return depth.dis, depth.style end

function M.start(imgui, dir)
  M._init(imgui, dir)

  -- Everything that outlives the panel is cleaned up however it ends: the X,
  -- numpad +, a second launch asking it to close, or the script being
  -- terminated from the Actions list.
  Instance.set_toggle(true)
  reaper.atexit(function()
    Instance.release()
    Instance.set_toggle(false)
  end)

  local function loop()
    Instance.beat()
    if Instance.close_requested() then ST.close = true end

    ImGui.SetNextWindowSize(ctx, SIZE_PLAIN[1], SIZE_PLAIN[2], ImGui.Cond_FirstUseEver)
    if ST.resize then
      ImGui.SetNextWindowSize(ctx, ST.resize[1], ST.resize[2], ImGui.Cond_Always)
      ST.resize = nil
    end
    local visible, open = ImGui.Begin(ctx, TITLE, true, WIN_FLAGS)
    local focused = true            -- a collapsed window is not asked to refocus
    if visible then
      focused = ImGui.IsWindowFocused(ctx, ImGui.FocusedFlags_RootAndChildWindows)
      local ok, err = M._frame()
      if not ok then
        ST.err = tostring(err)
        ImGui.TextColored(ctx, COL_RED, ST.err)
      end
      ImGui.End(ctx)
    end
    if HAVE_JS and Focus.step(focus, focused, cfg.keep_focus, now()) then
      Window.raise(TITLE)
    end
    if open and not ST.close then
      reaper.defer(loop)
    end
  end

  reaper.defer(loop)
end

return M
