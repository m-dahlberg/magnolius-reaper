-- @noindex
-- Plugin Manager -- names and the search over them. No `reaper` anywhere.
--
-- REAPER spells a plugin "VST3: Pro-Q 3 (FabFilter)": a format tag, the name,
-- and for most formats the vendor in brackets. That whole string is what gets
-- stored and handed back to TrackFX_AddByName, because it is the one spelling
-- that picks a specific format when the same plugin is installed as VST and
-- VST3. Everything here is about showing it and finding it, never about
-- changing it.

local M = {}

-- "VST3i: Serum (Xfer Records)" -> "VST3i", "Serum (Xfer Records)".
-- The tag is letters and digits only and only the FIRST ": " counts, so
-- "JS: utility/volume" splits, and "VST: Re: Verb (X)" keeps "Re: Verb (X)"
-- whole.
function M.split(full)
  local tag, rest = (full or ""):match("^(%w+): (.*)$")
  if tag then return tag, rest end
  return "", full or ""
end

-- The name with the vendor bracket removed, for the narrow panel. A trailing
-- bracket group is dropped only when something precedes it, so a plugin whose
-- whole name is "(Dry)" keeps it.
function M.short(full)
  local _, rest = M.split(full)
  local base = rest:match("^(.-)%s+%b()$")
  if base and base ~= "" then return base end
  return rest
end

-- What a slot row reads: the short name, plus the format tag in front when it
-- is not the ordinary kind, so VST and VST3 twins are told apart on screen.
function M.label(full)
  if not full or full == "" then return "" end
  local tag = M.split(full)
  return M.short(full) .. (tag ~= "" and ("  [" .. tag .. "]") or "")
end

-- Every whitespace-separated term must appear, in any order, case-blind:
-- "fab eq" finds "VST3: Pro-Q 3 (FabFilter)" only if both are in it. Plain
-- find, not a pattern, so a "(" or "+" typed into the box cannot raise.
-- `limit` caps the result so a blank query on a 3000-plugin machine does not
-- hand the panel 3000 rows to draw; the count of what was cut comes back too.
function M.filter(rows, query, limit)
  local terms = {}
  for w in (query or ""):lower():gmatch("%S+") do terms[#terms + 1] = w end
  local out, total = {}, 0
  for _, row in ipairs(rows) do
    local hay, hit = row.name:lower(), true
    for _, t in ipairs(terms) do
      if not hay:find(t, 1, true) then hit = false break end
    end
    if hit then
      total = total + 1
      if not limit or #out < limit then out[#out + 1] = row end
    end
  end
  return out, total
end

return M
