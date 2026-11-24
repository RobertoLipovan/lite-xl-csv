-- mod-version:3

local core = require "core"
local command = require "core.command"
local DocView = require "core.docview"
local StatusView = require "core.statusview"
local keymap = require "core.keymap"
local style = require "core.style"
local View = require "core.view"
local csv = require "plugins.csv_table.csv"

local TableView = View:extend()
local separator_names = { [","] = "Comma", [";"] = "Semicolon", ["\t"] = "Tab" }
local models = setmetatable({}, { __mode = "k" })
local separators = setmetatable({}, { __mode = "k" })

local dark_palette = {
  {119, 211, 232}, {253, 185, 108}, {152, 215, 139}, {222, 169, 249},
  {249, 151, 171}, {232, 214, 109}, {155, 180, 254}, {117, 218, 182}
}
local light_palette = {
  {0, 99, 123}, {149, 66, 0}, {38, 111, 42}, {112, 55, 154},
  {157, 37, 79}, {112, 92, 4}, {53, 79, 158}, {0, 110, 82}
}

local function column_palette()
  local r, g, b = table.unpack(style.background)
  return (r * 0.2126 + g * 0.7152 + b * 0.0722) < 150 and dark_palette or light_palette
end

local function preferred_separator(doc)
  local name = (doc.filename or ""):lower()
  if name:match("%.tsv$") then return "\t" end
  if name:match("%.csv$") then return "," end
end

local function document_model(doc)
  local lines, revision = doc.lines, doc:get_change_id()
  local latest_change = doc.undo_stack[revision - 1]
  local preferred, chosen = preferred_separator(doc), separators[doc]
  local model = models[doc]
  if model and model.lines == lines and model.revision == revision
      and model.latest_change == latest_change and model.chosen == chosen
      and model.preferred == preferred then
    return model
  end

  local text = table.concat(lines)
  local separator = chosen or csv.detect(text, preferred)
  local rows, parse_error = csv.parse(text, separator)
  local columns = 0
  for _, row in ipairs(rows or {}) do columns = math.max(columns, #row) end

  model = {
    lines = lines, revision = revision, latest_change = latest_change,
    chosen = chosen, preferred = preferred, separator = separator,
    rows = rows or {}, columns = columns, parse_error = parse_error
  }
  models[doc] = model
  return model
end

local draw_line_text = DocView.draw_line_text

function DocView:draw_line_text(line, x, y)
  if not preferred_separator(self.doc) then return draw_line_text(self, line, x, y) end
  local model = document_model(self.doc)
  if model.parse_error then return draw_line_text(self, line, x, y) end

  if not model.line_offsets then
    local offsets, position = {}, 1
    for index, text in ipairs(model.lines) do
      offsets[index] = position
      position = position + #text
    end
    model.line_offsets = offsets
  end

  local text = model.lines[line]
  local first = model.line_offsets[line]
  local after = first + #text - 1
  local font = self:get_font()
  local _, indent_size = self.doc:get_indent_info()
  font:set_tab_size(indent_size)
  local vertical = y + self:get_line_text_y_offset()
  local right = self.position.x + self.size.x
  local palette = column_palette()
  local position = first

  local function draw(until_byte, color)
    if until_byte > position and x < right then
      x = renderer.draw_text(font, text:sub(position - first + 1, until_byte - first),
        x, vertical, color)
      position = until_byte
    end
  end

  for column, field_start, field_end in csv.line_fields(model.rows, first, after) do
    draw(field_start, style.text)
    draw(field_end, palette[(column - 1) % #palette + 1])
    if x >= right then break end
  end
  draw(after, style.text)
  return self:get_line_height()
end

function TableView:new(doc)
  TableView.super.new(self)
  self.doc = doc
  self.scrollable = true
  self.row, self.column = 1, 1
  self:refresh()
end

function TableView:get_name()
  return DocView.get_name(self) .. " [Table]"
end

function TableView:get_filename()
  return DocView.get_filename(self)
end

TableView.try_close = DocView.try_close

function TableView:refresh()
  local model = document_model(self.doc)
  if self.model == model then return end
  self.model = model
  self.rows, self.columns = model.rows, model.columns
  self.separator, self.parse_error = model.separator, model.parse_error
  self.row = math.max(1, math.min(self.row, #self.rows))
  self.column = math.max(1, math.min(self.column, self.columns))
end

function TableView:cell_width()
  return math.ceil(style.code_font:get_width(string.rep("0", 24)) + style.padding.x * 2)
end

function TableView:row_height()
  return math.ceil(style.code_font:get_height() + style.padding.y * 2)
end

function TableView:gutter_width()
  return math.ceil(style.code_font:get_width(tostring(#self.rows)) + style.padding.x * 2)
end

function TableView:get_scrollable_size()
  return (#self.rows + 1) * self:row_height() + style.padding.y
end

function TableView:get_h_scrollable_size()
  return (self.columns + 1) * self:cell_width() + self:gutter_width()
end

function TableView:update()
  self:refresh()
  TableView.super.update(self)
end

local function draw_label(text, x, y, width, height, color)
  local font = style.code_font
  core.push_clip_rect(x + 1, y, width - 2, height)
  renderer.draw_text(font, text, x + style.padding.x, y + (height - font:get_height()) / 2, color)
  core.pop_clip_rect()
end

function TableView:draw()
  self:draw_background(style.background)
  if self.parse_error then
    local y = self.position.y
    draw_label(self.parse_error, self.position.x, y, self.size.x, self:row_height(), style.text)
    draw_label("Use CSV: Set Separator or edit the source file.", self.position.x,
      y + self:row_height(), self.size.x, self:row_height(), style.dim)
    return
  end

  local x, y = self:get_content_offset()
  local cell_width, row_height, gutter = self:cell_width(), self:row_height(), self:gutter_width()
  local scroll_x = self.position.x - x
  local scroll_y = self.position.y - y
  local first_row = math.floor(scroll_y / row_height) + 1
  local last_row = math.min(#self.rows, math.ceil((scroll_y + self.size.y) / row_height))
  local first_column = math.max(1, math.floor((scroll_x - gutter) / cell_width) + 1)
  local last_column = math.min(self.columns, math.ceil((scroll_x + self.size.x - gutter) / cell_width))

  local palette = column_palette()
  for row = first_row, last_row do
    local top = y + (row - 1) * row_height
    local color = row % 2 == 0 and style.background2 or style.background
    renderer.draw_rect(self.position.x, top, self.size.x, row_height, color)
    if scroll_x < gutter - 1 then
      draw_label(tostring(row), x, top, gutter, row_height, style.dim)
    end
    for column = first_column, last_column do
      local left = x + gutter + (column - 1) * cell_width
      local cell = self.rows[row][column]
      if row == self.row and column == self.column then
        renderer.draw_rect(left, top, cell_width, row_height, style.selection)
      end
      renderer.draw_rect(left, top, 1, row_height, style.background3)
      if cell then
        local label = cell.value:gsub("[\r\n\t]", " ")
        draw_label(label, left, top, cell_width, row_height, palette[(column - 1) % #palette + 1])
      end
    end
  end
  self:draw_scrollbar()
end

function TableView:move(row_offset, column_offset)
  self:refresh()
  if #self.rows == 0 then return end
  self.row = math.max(1, math.min(self.row + row_offset, #self.rows))
  self.column = math.max(1, math.min(self.column + column_offset, self.columns))
  local width, height = self:cell_width(), self:row_height()
  local left = self:gutter_width() + (self.column - 1) * width
  local top = (self.row - 1) * height
  self.scroll.to.x = math.min(left, math.max(self.scroll.to.x, left + width - self.size.x))
  self.scroll.to.y = math.min(top, math.max(self.scroll.to.y, top + height - self.size.y))
  core.redraw = true
end

function TableView:on_mouse_pressed(button, x, y, clicks)
  if TableView.super.on_mouse_pressed(self, button, x, y, clicks) then return true end
  if button ~= "left" then return end
  local content_x, content_y = self:get_content_offset()
  local row = math.floor((y - content_y) / self:row_height()) + 1
  local column = math.floor((x - content_x - self:gutter_width()) / self:cell_width()) + 1
  if row < 1 or row > #self.rows or column < 1 or column > self.columns then return end
  self.row, self.column = row, column
  if clicks == 2 then self:edit_cell() end
  core.redraw = true
  return true
end

function TableView:on_mouse_wheel(vertical, horizontal)
  self.scroll.to.y = self.scroll.to.y - vertical * self:row_height() * 3
  self.scroll.to.x = self.scroll.to.x - (horizontal or 0) * self:cell_width()
  return true
end

function TableView:edit_cell()
  self:refresh()
  local row, column = self.row, self.column
  local cell = self.rows[row] and self.rows[row][column]
  if not cell then return end
  local snapshot = self.rows
  core.command_view:enter(("CSV row %d, column %d"):format(row, column), {
    text = csv.prompt_text(cell.value),
    select_text = true,
    submit = function(text)
      self:refresh()
      if self.rows ~= snapshot then
        core.error("The CSV changed while editing. Open the cell again.")
        return
      end
      local value = csv.prompt_value(text)
      if value ~= cell.value then
        local replacement = csv.encode(value, self.separator, cell.quoted)
        local start_line, start_col = self.doc:position_offset(1, 1, cell.first - 1)
        local end_line, end_col = self.doc:position_offset(start_line, start_col, cell.after - cell.first)
        -- Insert first to preserve the original end position across multiline replacements.
        if replacement ~= "" then self.doc:insert(end_line, end_col, replacement) end
        if cell.after > cell.first then self.doc:remove(start_line, start_col, end_line, end_col) end
        self:refresh()
      end
    end
  })
end

function TableView:set_separator()
  local options = { "Auto", "Comma", "Semicolon", "Tab" }
  local choices = { Comma = ",", Semicolon = ";", Tab = "\t" }
  core.command_view:enter("CSV separator (" .. separator_names[self.separator] .. ")", {
    suggest = function(text)
      local matches = {}
      for _, option in ipairs(options) do
        if option:lower():find(text:lower(), 1, true) then matches[#matches + 1] = option end
      end
      return matches
    end,
    submit = function(_, item)
      if not item then return end
      separators[self.doc] = choices[item.text]
      self:refresh()
    end
  })
end

local function is_csv_document()
  local view = core.active_view
  if not view:is(DocView) then return false end
  return preferred_separator(view.doc) ~= nil, view
end

command.add(is_csv_document, {
  ["csv:open-table"] = function(source)
    local node = core.root_view:get_active_node_default()
    for _, view in ipairs(node.views) do
      if view:is(TableView) and view.doc == source.doc then
        node:set_active_view(view)
        return
      end
    end
    node:add_view(TableView(source.doc))
  end
})

command.add(TableView, {
  ["csv:edit-cell"] = function(view) view:edit_cell() end,
  ["csv:set-separator"] = function(view) view:set_separator() end,
  ["csv:move-up"] = function(view) view:move(-1, 0) end,
  ["csv:move-down"] = function(view) view:move(1, 0) end,
  ["csv:move-left"] = function(view) view:move(0, -1) end,
  ["csv:move-right"] = function(view) view:move(0, 1) end,
  ["csv:undo"] = function(view) view.doc:undo() end,
  ["csv:redo"] = function(view) view.doc:redo() end,
  ["csv:save"] = function(view)
    local ok, err = pcall(view.doc.save, view.doc)
    if not ok then core.error("Could not save CSV: %s", tostring(err)) end
  end,
  ["csv:open-source"] = function(table_view)
    local node = core.root_view:get_active_node_default()
    for _, view in ipairs(node.views) do
      if view:is(DocView) and view.doc == table_view.doc then
        node:set_active_view(view)
        return
      end
    end
    node:add_view(DocView(table_view.doc))
  end
})

core.status_view:add_item {
  name = "csv:toggle-view",
  alignment = StatusView.Item.LEFT,
  position = 1,
  predicate = function()
    return core.active_view:is(TableView) or is_csv_document()
  end,
  get_item = function()
    return { style.accent, core.active_view:is(TableView) and "Ver texto" or "Ver tabla" }
  end,
  command = function(button)
    if button ~= "left" then return end
    command.perform(core.active_view:is(TableView) and "csv:open-source" or "csv:open-table")
  end
}

keymap.add {
  ["up"] = "csv:move-up",
  ["down"] = "csv:move-down",
  ["left"] = "csv:move-left",
  ["right"] = "csv:move-right",
  ["return"] = "csv:edit-cell",
  ["f2"] = "csv:edit-cell",
  ["ctrl+s"] = "csv:save",
  ["ctrl+z"] = "csv:undo",
  ["ctrl+y"] = "csv:redo",
  ["ctrl+shift+z"] = "csv:redo"
}
