-- mod-version:3

local core = require "core"
local command = require "core.command"
local DocView = require "core.docview"
local keymap = require "core.keymap"
local style = require "core.style"
local View = require "core.view"
local csv = require "plugins.csv_table.csv"

local TableView = View:extend()
local separator_names = { [","] = "Comma", [";"] = "Semicolon", ["\t"] = "Tab" }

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
  local lines = self.doc.lines
  local revision = self.doc:get_change_id()
  local latest_change = self.doc.undo_stack[revision - 1]
  if self.lines == lines and self.revision == revision and self.latest_change == latest_change
      and self.previous_separator == self.chosen_separator then
    return
  end
  self.lines, self.revision, self.latest_change = lines, revision, latest_change
  self.previous_separator = self.chosen_separator
  local text = table.concat(lines)
  local name = (self.doc.filename or ""):lower()
  local preferred = name:match("%.tsv$") and "\t" or ","
  self.separator = self.chosen_separator or csv.detect(text, preferred)
  local rows, parse_error = csv.parse(text, self.separator)
  self.rows, self.parse_error = rows or {}, parse_error

  self.columns = 0
  for _, row in ipairs(self.rows) do self.columns = math.max(self.columns, #row) end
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
        draw_label(label, left, top, cell_width, row_height, style.text)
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
      self.chosen_separator = choices[item.text]
      self:refresh()
    end
  })
end

local function is_csv_document()
  local view = core.active_view
  if not view:is(DocView) then return false end
  local name = view.doc.filename or ""
  name = name:lower()
  return name:match("%.csv$") ~= nil or name:match("%.tsv$") ~= nil, view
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
