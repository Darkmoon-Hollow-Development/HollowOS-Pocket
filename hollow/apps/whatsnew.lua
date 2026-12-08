-- HollowOS What's New: the changelog, one release at a time.
local ui, theme = hollow.ui, hollow.theme
local ok, log = pcall(dofile, "/hollow/lib/changelog.lua")
if not ok or type(log) ~= "table" then log = {} end

local idx, scroll = 1, 0
for i, r in ipairs(log) do if r.version == hollow.version then idx = i end end
local btns, lines = {}, {}

-- the release as coloured lines, wrapped to the screen
local function build(w)
  lines = {}
  local r = log[idx]
  if not r then return end
  local function add(text, fg, indent)
    for _, l in ipairs(ui.wrap(text, w - 2 - (indent or 0))) do
      lines[#lines + 1] = { text = string.rep(" ", indent or 0) .. l, fg = fg }
    end
  end
  lines[#lines + 1] = { text = (hollow.name or "HollowOS") .. " " .. r.version .. (r.version == hollow.version and "  (this version)" or ""), fg = theme.moon }
  lines[#lines + 1] = { text = "" }
  lines[#lines + 1] = { text = "Summary", fg = theme.text }
  add(r.summary or "", theme.dim, 2)
  local function section(name, list, colour)
    lines[#lines + 1] = { text = "" }
    lines[#lines + 1] = { text = name, fg = colour }
    if not list or #list == 0 then add("- Nothing.", theme.dim, 2); return end
    for _, item in ipairs(list) do
      add("\7 " .. item[1], theme.text, 2)
      add(item[2] or "", theme.dim, 6)
    end
  end
  section("Added", r.added, theme.ok)
  section("Changed", r.changed, colors.yellow)
  section("Removed", r.removed, theme.err)
end

local function draw()
  local w, h = term.getSize()
  build(w)
  ui.clear(theme.bg)
  ui.header("What's New", #log > 0 and (idx .. " of " .. #log) or "")
  local rows = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #lines - rows)))
  for i = 1, rows do
    local l = lines[i + scroll]
    if not l then break end
    ui.text(2, 1 + i, l.text, l.fg or theme.text, theme.bg)
  end
  if #log == 0 then ui.text(2, 3, "No changelog found.", theme.err, theme.bg) end
  if #lines > rows then
    local s = (scroll + rows < #lines) and "\31 more" or ""
    ui.text(w - #s, h - 1, s, theme.dim, theme.bg)
  end
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, {
    { id = "newer", label = "\17 Newer", bg = idx > 1 and theme.accent or theme.bar, fg = idx > 1 and theme.onAccent or theme.dim },
    { id = "older", label = "Older \16", bg = idx < #log and theme.accent or theme.bar, fg = idx < #log and theme.onAccent or theme.dim },
  }, w)
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "newer" and idx > 1 then idx, scroll = idx - 1, 0
    elseif id == "older" and idx < #log then idx, scroll = idx + 1, 0 end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "key" then
    if a == keys.down then scroll = scroll + 1
    elseif a == keys.up then scroll = math.max(0, scroll - 1)
    elseif a == keys.left and idx > 1 then idx, scroll = idx - 1, 0
    elseif a == keys.right and idx < #log then idx, scroll = idx + 1, 0 end
    draw()
  elseif e == "term_resize" then draw()
  end
end
