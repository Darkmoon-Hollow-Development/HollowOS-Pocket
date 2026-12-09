-- HollowOS Files
local ui, theme = hollow.ui, hollow.theme
local startDir = ...

local dir = (startDir and fs.isDir(startDir)) and fs.combine(startDir, "") or ""
local entries, sel, scroll = {}, nil, 0
local topBtns, botBtns = {}, {}
local listY

local function path(name) return fs.combine(dir, name) end

local function refresh()
  local names = fs.list(dir)
  local dirs, files = {}, {}
  for _, n in ipairs(names) do
    if fs.isDir(path(n)) then dirs[#dirs + 1] = n else files[#files + 1] = n end
  end
  table.sort(dirs); table.sort(files)
  entries = {}
  for _, n in ipairs(dirs) do entries[#entries + 1] = { name = n, dir = true } end
  for _, n in ipairs(files) do entries[#entries + 1] = { name = n, size = fs.getSize(path(n)) } end
  sel, scroll = nil, 0
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Files", "/" .. dir)
  topBtns = ui.buttonRow(2, 2, {
    { id = "up", label = "\24 Up", bg = theme.bar, fg = theme.text },
    { id = "newfile", label = "+ File", bg = theme.bar, fg = theme.text },
    { id = "newdir", label = "+ Folder", bg = theme.bar, fg = theme.text },
    { id = "home", label = "/", bg = theme.bar, fg = theme.text },
  }, w - 1)
  listY = 4
  local rows = h - listY
  for i = 1, rows - 1 do
    local idx = i + scroll
    local en = entries[idx]
    local y = listY + i - 1
    if en then
      local isSel = (idx == sel)
      local bg = isSel and theme.accent or theme.bg
      local fg = isSel and theme.onAccent or theme.text
      ui.fill(1, y, w, 1, bg)
      local full = path(en.name)
      local icon, iconCol
      if en.dir then icon, iconCol = "\16", isSel and fg or theme.moon
      elseif en.name:match("%.lua$") then icon, iconCol = "\7", isSel and fg or colors.lime
      else icon, iconCol = "\7", isSel and fg or theme.dim end
      ui.text(2, y, icon, iconCol, bg)
      local nameFg = fg
      if not isSel and fs.isReadOnly(full) then nameFg = theme.dim end
      local sizeTxt = en.dir and "" or ui.formatBytes(en.size)
      ui.text(4, y, ui.trunc(en.name, w - 6 - #sizeTxt), nameFg, bg)
      ui.text(w - #sizeTxt, y, sizeTxt, isSel and fg or theme.dim, bg)
    end
  end
  if #entries == 0 then ui.text(4, listY, "(empty folder)", theme.dim, theme.bg) end

  -- bottom action bar
  ui.fill(1, h, w, 1, theme.panel)
  local en = sel and entries[sel]
  if en then
    local ro = fs.isReadOnly(path(en.name))
    local items = {}
    if en.dir then items[#items + 1] = { id = "open", label = "Open" }
    else
      items[#items + 1] = { id = "edit", label = ro and "View" or "Edit" }
      items[#items + 1] = { id = "run", label = "Run", bg = theme.bg, fg = colors.lime }
    end
    if not ro then
      items[#items + 1] = { id = "rename", label = "Rename", bg = theme.bg, fg = theme.text }
      items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bg, fg = theme.err }
    end
    botBtns = ui.buttonRow(2, h, items, w)
  else
    botBtns = {}
    local free = ui.formatBytes(fs.getFreeSpace("/" .. dir)) .. " free"
    ui.text(2, h, #entries .. " items", theme.dim, theme.panel)
    ui.text(w - #free, h, free, theme.dim, theme.panel)
  end
end

local function editFile(full)
  hollow.launch(fs.getName(full), function()
    shell.run("/rom/programs/edit.lua", "/" .. full)
  end)
end

local function runFile(full)
  hollow.launch(fs.getName(full), function()
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(1, 1)
    shell.run("/" .. full)
    term.setTextColor(theme.dim)
    print()
    write("Finished. Press any key to close.")
    os.pullEvent("key")
  end)
end

local function validName(n) return n and n ~= "" and not n:find("[/\\:%*%?\"<>|]") end

local function act(id)
  local en = sel and entries[sel]
  if id == "up" then
    if dir ~= "" then dir = fs.getDir(dir); refresh() end
  elseif id == "home" then dir = ""; refresh()
  elseif id == "newfile" or id == "newdir" then
    if fs.isReadOnly("/" .. dir) then ui.alert("Read only", "You can't create files here."); return end
    local name = ui.prompt(id == "newfile" and "New file" or "New folder", "Name:")
    if validName(name) then
      local full = path(name)
      if fs.exists(full) then ui.alert("Already exists", name .. " already exists.")
      elseif id == "newdir" then fs.makeDir(full)
      else
        local f = fs.open(full, "w"); f.close()
        refresh(); draw()
        editFile(full)
      end
      refresh()
    end
  elseif not en then return
  elseif id == "open" then dir = path(en.name); refresh()
  elseif id == "edit" then editFile(path(en.name))
  elseif id == "run" then runFile(path(en.name))
  elseif id == "rename" then
    local name = ui.prompt("Rename", "New name for " .. en.name .. ":", en.name)
    if validName(name) and name ~= en.name then
      if fs.exists(path(name)) then ui.alert("Already exists", name .. " already exists.")
      else fs.move(path(en.name), path(name)); refresh() end
    end
  elseif id == "delete" then
    local what = en.dir and "folder and everything in it" or "file"
    if ui.confirm("Delete", "Move " .. en.name .. " to the Recycle Bin? (This " .. what .. " can be put back from there.)", "Delete", true) then
      local ok, err = dofile("/hollow/lib/trash.lua").put(path(en.name))
      if not ok then ui.alert("Delete", err) end
      refresh()
      if ok then hollow.notify("Moved " .. en.name .. " to the Recycle Bin") end
    end
  end
end

refresh()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "mouse_click" then
    local id = ui.hitAny(topBtns, x, y) or ui.hitAny(botBtns, x, y)
    if id then act(id)
    elseif y >= listY and y < h then
      local idx = y - listY + 1 + scroll
      if entries[idx] then
        if sel == idx then act(entries[idx].dir and "open" or "edit")
        else sel = idx end
      else sel = nil end
    end
    draw()
  elseif e == "mouse_scroll" then
    local maxScroll = math.max(0, #entries - (h - listY - 1))
    scroll = math.max(0, math.min(maxScroll, scroll + a))
    draw()
  elseif e == "key" then
    if a == keys.down then sel = math.min(#entries, (sel or 0) + 1)
    elseif a == keys.up then sel = math.max(1, (sel or 2) - 1)
    elseif a == keys.enter and sel then act(entries[sel].dir and "open" or "edit")
    elseif a == keys.backspace then act("up")
    elseif a == keys.delete and sel then act("delete") end
    if sel then
      local rows = h - listY - 1
      if sel <= scroll then scroll = sel - 1 elseif sel > scroll + rows then scroll = sel - rows end
    end
    draw()
  elseif e == "term_resize" then draw()
  end
end
