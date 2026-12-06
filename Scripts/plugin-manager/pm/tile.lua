-- @noindex
-- Plugin Manager -- laying a name out on a tile. No `reaper` anywhere.
--
-- Plugin names run longer than category names ("Pro-Q 3", "ReaComp", "Valhalla
-- Supermassive") and a tile is about a hundred pixels wide, so one line is
-- often not enough. Two lines is: a name wraps at spaces onto a second line
-- before it is clipped. The measuring is handed in, which is what keeps this
-- testable without a window.

local M = {}

-- Splits `text` at spaces into at most `maxlines` lines, each no wider than
-- `maxw` where it can be. `measure(s)` returns the pixel width of s.
--
-- A single word wider than the tile cannot be broken at a space, so it stays
-- whole on its line and the caller clips it. When the text wants more lines
-- than are allowed, the rest is gathered onto the last one (which then clips) --
-- the tail of a name is the part least worth losing the front of it for.
function M.wrap(text, maxw, measure, maxlines)
  maxlines = maxlines or 2
  if text == "" or measure(text) <= maxw then return { text } end

  local words = {}
  for w in text:gmatch("%S+") do words[#words + 1] = w end
  if #words <= 1 then return { text } end

  local lines, line = {}, words[1]
  for i = 2, #words do
    local try = line .. " " .. words[i]
    if #lines + 1 < maxlines and measure(try) > maxw then
      lines[#lines + 1] = line
      line = words[i]
    else
      line = try
    end
  end
  lines[#lines + 1] = line
  return lines
end

return M
