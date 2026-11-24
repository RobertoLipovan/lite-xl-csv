local csv = {}
local separators = { ",", ";", "\t" }

-- Field offsets are one-based byte positions with an exclusive end.
function csv.parse(text, separator, limit)
  local rows, position = {}, 1
  if text:sub(1, 3) == "\239\187\191" then position = 4 end
  local boundary = "[" .. separator .. "\r\n]"
  while position <= #text do
    local row = {}
    while true do
      local first = position
      local quoted = text:sub(position, position) == '"'
      local value
      if quoted then
        position = position + 1
        while true do
          local quote = text:find('"', position, true)
          if not quote then return nil, "Unclosed quote in record " .. (#rows + 1) end
          position = quote + 1
          if text:sub(position, position) ~= '"' then break end
          position = position + 1
        end
        value = text:sub(first + 1, position - 2):gsub('""', '"'):gsub("\r\n", "\n")
      else
        position = text:find(boundary, position) or (#text + 1)
        value = text:sub(first, position - 1)
      end
      row[#row + 1] = { value = value, first = first, after = position, quoted = quoted }

      local next_byte = text:sub(position, position)
      if next_byte ~= separator then
        if next_byte ~= "" and next_byte ~= "\r" and next_byte ~= "\n" then
          return nil, "Unexpected text after a quote in record " .. (#rows + 1)
        end
        if text:sub(position, position + 1) == "\r\n" then position = position + 1 end
        position = position + 1
        break
      end
      position = position + 1
    end
    rows[#rows + 1] = row
    if limit and #rows >= limit then break end
  end
  return rows
end

function csv.detect(text, preferred)
  local best, best_matches, best_width = preferred or ",", 0, 0
  for _, separator in ipairs(separators) do
    local rows = csv.parse(text, separator, 24)
    local counts = {}
    for _, row in ipairs(rows or {}) do
      local width = #row
      if width > 1 then
        local matches = (counts[width] or 0) + 1
        counts[width] = matches
        if matches > best_matches or (matches == best_matches and (width > best_width
            or (width == best_width and separator == preferred))) then
          best, best_matches, best_width = separator, matches, width
        end
      end
    end
  end
  return best
end

-- A physical line can intersect a field whose quoted value spans several lines.
function csv.line_fields(rows, first, after)
  local low, high = 1, #rows + 1
  while low < high do
    local middle = (low + high) // 2
    local row = rows[middle]
    if row[#row].after <= first then
      low = middle + 1
    else
      high = middle
    end
  end

  local row = rows[low] or {}
  local column = 0
  return function()
    while true do
      column = column + 1
      local field = row[column]
      if not field or field.first >= after then return end
      local start, stop = math.max(first, field.first), math.min(after, field.after)
      if start < stop then return column, start, stop end
    end
  end
end

function csv.encode(value, separator, quoted)
  if quoted or value:find(separator, 1, true) or value:find('["\r\n]') then
    return '"' .. value:gsub('"', '""') .. '"'
  end
  return value
end

local escape = { ["\\"] = "\\\\", ["\n"] = "\\n", ["\t"] = "\\t", ["\r"] = "\\r" }
local unescape = { ["\\"] = "\\", n = "\n", t = "\t", r = "\r" }

function csv.prompt_text(value)
  return (value:gsub("[\\\n\t\r]", escape))
end

function csv.prompt_value(text)
  return (text:gsub("\\(.)", unescape))
end

return csv
