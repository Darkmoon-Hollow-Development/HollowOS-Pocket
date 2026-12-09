-- HollowOS Quests: your modpack's quest book (Ember's Questing) with progress.
-- Item tasks are checked against your storage; tick the rest when you've done them in game.
-- Progress is shared with the other computers on your network.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local qb = dofile("/hollow/lib/questbook.lua")(hollow)
local qc = cfg.quests

local view = "chapters" -- "chapters", "quests" or "quest"
local special = nil      -- instead of a chapter: { title = ..., list = {...} } (Pinned, or search results)
local chapterId = qc.chapter
local quest = nil
local sel, scroll = 1, 0
local rows, btns = {}, {}
local loading = nil

local MARK = { done = "\251", ready = "!", open = "\7", locked = "-" }
local function markCol(s)
  return ({ done = theme.ok, ready = colors.yellow, open = theme.moon, locked = theme.dim })[s]
end

local function bar(x, y, w, f, col)
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * math.max(0, math.min(1, f)) + 0.5), 1, col or theme.ok)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  rows, btns = {}, {}
  local book = qb.index
  if loading then
    ui.header("Quests")
    ui.text(2, 3, loading, theme.dim, theme.bg)
    return
  end
  if not book then
    ui.header("Quests")
    for i, l in ipairs(ui.wrap(qb.err or "No quest book loaded.", w - 3)) do ui.text(2, 2 + i, l, theme.err, theme.bg) end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "reload", label = "Try again" }, { id = "book", label = "Book", bg = theme.bar, fg = theme.text } }, w)
    return
  end

  if view == "chapters" then
    local done, all = qb.total()
    ui.header(book.title or "Quests", done .. "/" .. all)
    bar(2, 2, w - 2, all > 0 and done / all or 0)
    -- the chapter list, with "Pinned" first when anything is pinned
    local entries = {}
    local nPins = 0
    for _ in pairs((qc.pins or {})[qc.url] or {}) do nPins = nPins + 1 end
    if nPins > 0 then entries[1] = { pinned = true, title = "Pinned quests", count = nPins } end
    for _, c in ipairs(book.chapters) do entries[#entries + 1] = c end
    local per = h - 3
    sel = math.max(1, math.min(sel, #entries))
    if sel <= scroll then scroll = sel - 1 elseif sel > scroll + per then scroll = sel - per end
    for i = 1, per do
      local c = entries[i + scroll]
      if not c then break end
      local y = 2 + i
      local on = sel == i + scroll
      local bg = on and theme.accent or theme.bg
      ui.fill(1, y, w, 1, bg)
      if c.pinned then
        ui.text(2, y, "*", colors.yellow, bg)
        ui.text(4, y, c.title, on and theme.onAccent or colors.yellow, bg)
        local r = tostring(c.count)
        ui.text(w - #r, y, r, on and theme.onAccent or theme.dim, bg)
        rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
      else
      local d = math.min(c.count or 0, qb.doneCount(c.id))
      local right = d .. "/" .. (c.count or 0)
      local full = d >= (c.count or 0) and (c.count or 0) > 0
      ui.text(2, y, full and "\251" or " ", theme.ok, bg)
      ui.text(4, y, ui.trunc(c.title, w - #right - 15), on and theme.onAccent or theme.text, bg)
      -- a little progress bar per chapter
      local bw = 8
      local bx = w - #right - bw - 1
      if bx > 20 then
        ui.fill(bx, y, bw, 1, on and theme.bar or theme.panel)
        ui.fill(bx, y, math.floor(bw * (c.count > 0 and d / c.count or 0) + 0.5), 1, theme.ok)
      end
      ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
      rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
      end
    end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "open", label = "Open" }, { id = "search", label = "Search", bg = theme.bar, fg = theme.text }, { id = "import", label = "Import", bg = theme.bar, fg = theme.text },
      { id = "book", label = "Book", bg = theme.bar, fg = theme.text },
      { id = "reload", label = "Refresh", bg = theme.bar, fg = theme.text } }, w)

  elseif view == "quests" then
    local c = special or qb.chapters[chapterId]
    local list = {}
    for _, q in ipairs(special and special.list or c.quests) do
      if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end
    end
    if special then ui.header(special.title, #special.list .. (#special.list == 1 and " quest" or " quests"))
    else ui.header(c.title, qb.doneCount(chapterId) .. "/" .. #c.quests) end
    local per = h - 2
    sel = math.max(1, math.min(sel, math.max(1, #list)))
    if sel <= scroll then scroll = sel - 1 elseif sel > scroll + per then scroll = sel - per end
    if #list == 0 then ui.text(2, 3, "Every quest here is done.", theme.ok, theme.bg) end
    for i = 1, per do
      local q = list[i + scroll]
      if not q then break end
      local y = 1 + i
      local on = sel == i + scroll
      local bg = on and theme.accent or theme.bg
      local s = qb.status(q)
      ui.fill(1, y, w, 1, bg)
      ui.text(2, y, MARK[s], markCol(s), bg)
      local tag = (s == "ready" and "ready") or (q.optional and "optional") or ""
      if special and qb.index then
        for _, ic in ipairs(qb.index.chapters) do if ic.id == q.chapter then tag = ui.trunc(ic.title, 16) end end
        if s == "ready" then tag = "ready" end
      end
      if qb.isPinned(q) then ui.text(1, y, "*", colors.yellow, bg) end
      ui.text(4, y, ui.trunc(q.title, w - #tag - 6), (s == "locked" or s == "done") and (on and theme.onAccent or theme.dim) or (on and theme.onAccent or theme.text), bg)
      if #tag > 0 then ui.text(w - #tag, y, tag, s == "ready" and colors.yellow or theme.dim, bg) end
      rows[#rows + 1] = { q = q, idx = i + scroll, x = 1, y = y, w = w, h = 1 }
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Chapters" } }
    if not special then items[#items + 1] = { id = "next", label = "Next quest", bg = theme.bar, fg = theme.text } end
    items[#items + 1] = { id = "hide", label = qc.hideDone and "Show done" or "Hide done", bg = theme.bar, fg = theme.text }
    btns = ui.buttonRow(2, h, items, w)

  elseif view == "quest" and quest then
    local q = quest
    local s = qb.status(q)
    ui.header(q.title, ({ done = "done", ready = "ready to hand in", open = "to do", locked = "locked" })[s])
    local y = 3
    local function line(t, col)
      for _, l in ipairs(ui.wrap(t, w - 3)) do
        if y < h - 1 then ui.text(2, y, l, col or theme.text, theme.bg) end
        y = y + 1
      end
    end
    for _, d in ipairs(q.desc or {}) do if d == "" then y = y + 1 else line(d, theme.text) end end
    y = y + 1
    if y < h - 1 then ui.text(2, y, "Tasks", theme.moon, theme.bg) end
    y = y + 1
    for _, t in ipairs(q.tasks or {}) do
      local txt, ok = qb.task(t)
      local m = ok == true and "\251 " or (ok == false and "- " or "  ")
      line(m .. txt, ok == true and theme.ok or theme.text)
    end
    if #(q.rewards or {}) > 0 and y < h - 2 then
      y = y + 1
      local rw = {}
      for _, r in ipairs(q.rewards) do rw[#rw + 1] = qb.reward(r) end
      line("Rewards: " .. table.concat(rw, ", "), colors.yellow)
    end
    if s == "locked" then
      local need = {}
      local byId = (qb.chapters[q.chapter] or {}).byId or {}
      for _, d in ipairs(q.deps or {}) do if not qb.doneAnywhere(d) then need[#need + 1] = (byId[d] or {}).title or d end end
      if #need > 0 and y < h - 1 then line("Needs: " .. table.concat(need, ", "), theme.dim) end
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Back" } }
    if s == "done" then items[#items + 1] = { id = "undo", label = "Not done", bg = theme.bar, fg = theme.text }
    else items[#items + 1] = { id = "done", label = "Done", bg = theme.ok, fg = colors.black } end
    items[#items + 1] = { id = "pin", label = qb.isPinned(q) and "Unpin" or "Pin", bg = theme.bar, fg = colors.yellow }
    btns = ui.buttonRow(2, h, items, w)
  end
end

local function busy(text)
  loading = text
  draw()
end

local function openChapter(id)
  busy("Opening the chapter...")
  local c = qb.chapter(id)
  loading = nil
  if c then
    chapterId = id
    qc.chapter = id
    hollow.saveConfig()
    view, sel, scroll = "quests", 1, 0
    -- start at the first quest that isn't done
    local list = {}
    for _, q in ipairs(c.quests) do if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end end
    for i, q in ipairs(list) do
      local s = qb.status(q)
      if s == "ready" or s == "open" then sel = i; break end
    end
  else
    ui.alert("Quests", qb.err or "Couldn't open that chapter.")
  end
end

-- Bring in what's already done in game, from a copy of the world's embersquesting_progress.dat
local FILE = "embersquesting_progress.dat"
local function importData(data)
  busy("Reading your quest progress...")
  local owners, err = qb.readProgress(data, function() end)
  loading = nil
  if not owners then ui.alert("Import", err); return end
  local pick = owners[1]
  if #owners > 1 then
    local opts = {}
    for i, o in ipairs(owners) do opts[i] = o.owner:sub(1, 8) .. "...  " .. #o.quests .. " quests done" end
    local i = ui.choose("Whose progress? (players and teams, by ID)", opts)
    if not i then return end
    pick = owners[i]
  end
  local new = qb.importDone(pick.quests)
  ui.alert("Import", #pick.quests .. " quests are done in game; " .. new .. " of them were new here. They're shared with your network too.")
end

local function findFile()
  for _, p in ipairs({ "/" .. FILE, "/downloads/" .. FILE, "/hollow/data/" .. FILE }) do
    if fs.exists(p) then return p end
  end
  for _, n in ipairs(fs.list("/")) do
    if n:lower():match("embersquesting.*%.dat$") then return "/" .. n end
  end
end

local function import()
  local p = findFile()
  if p then
    local f = fs.open(p, "rb")
    local data = f.readAll()
    f.close()
    importData(data)
    if ui.confirm("Import", "Delete " .. p .. " now that it's imported? (It's only a copy.)", "Delete") then fs.delete(p) end
    return
  end
  ui.alert("Import", "Copy your world's data/" .. FILE .. " to this computer: drag the file onto this screen while Quests is open, or put it in the computer's folder (world/computercraft/computer/" .. os.getComputerID() .. "/ on the server). Then press Import.")
end

local function act(id)
  if id == "import" then import()
  elseif id == "reload" then busy("Downloading the quest book..."); qb.loadIndex(true); loading = nil
  elseif id == "book" then
    local i = ui.choose("Quest book", { "Chevron Ten (Darkmoon Hollow)", "Another book (web address)" })
    if i == 1 then qb.setBook(qb.DEFAULT)
    elseif i == 2 then
      local u = ui.prompt("Quest book", "The web folder with the book's index.lua (made by HollowOS's tools/questbook.py):", qc.url)
      if not u or u == "" then return end
      qb.setBook(u)
    else return end
    busy("Downloading the quest book..."); qb.loadIndex(true); loading = nil
    view, sel, scroll = "chapters", 1, 0
  elseif id == "open" then
    local nPins = 0
    for _ in pairs((qc.pins or {})[qc.url] or {}) do nPins = nPins + 1 end
    local idx = sel - (nPins > 0 and 1 or 0)
    if nPins > 0 and sel == 1 then
      busy("Opening pinned quests...")
      special = { title = "Pinned quests", list = qb.pinned() }
      loading = nil
      view, sel, scroll = "quests", 1, 0
      return
    end
    special = nil
    local c = qb.index and qb.index.chapters[idx]
    if c then openChapter(c.id) end
  elseif id == "search" then
    local t = ui.prompt("Search quests", "Words in a quest's title or description, or an item (like iron or omnitrix):", "")
    if not t or t == "" then return end
    qb.loadAll(function(i, n) busy("Loading chapters " .. i .. "/" .. n .. "...") end)
    loading = nil
    special = { title = "\"" .. t .. "\"", list = qb.find(t) }
    view, sel, scroll = "quests", 1, 0
    if #special.list == 0 then hollow.notify("No quests mention " .. t, 3) end
  elseif id == "pin" and quest then
    qb.togglePin(quest)
    hollow.notify(qb.isPinned(quest) and "Pinned: you'll get a pop-up when it's ready" or "Unpinned", 3)
  elseif id == "back" then
    if view == "quest" then view = "quests" else view = "chapters"; sel = 1; scroll = 0; special = nil
      for i, c in ipairs(qb.index.chapters) do if c.id == chapterId then sel = i end end
    end
  elseif id == "hide" then qc.hideDone = not qc.hideDone or nil; hollow.saveConfig(); sel = 1; scroll = 0
  elseif id == "next" then
    local nx = qb.next(chapterId, 1)[1]
    if nx then quest = nx; view = "quest" else hollow.notify("Nothing else to do in this chapter right now", 3) end
  elseif id == "done" and quest then
    if qb.status(quest) == "locked" and not ui.confirm("Locked", "This quest's earlier quests aren't ticked yet. Mark it done anyway?", "Done") then return end
    qb.setDone(quest.chapter, quest.id, true)
    hollow.notify("Quest done: " .. quest.title, 3)
    view = "quests"
  elseif id == "undo" and quest then
    qb.setDone(quest.chapter, quest.id, false)
  end
end

busy("Downloading the quest book...")
qb.loadIndex()
loading = nil
draw()
local timer = os.startTimer(10)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_quests" or e == "term_resize" or e == "hollow_storage" then draw()
  elseif e == "file_transfer" then
    -- a file dragged onto the screen
    local ok, files = pcall(function() return a.getFiles() end)
    for _, f in ipairs(ok and files or {}) do
      local data = f.readAll()
      pcall(f.close)
      importData(data)
    end
    draw()
  elseif e == "timer" and a == timer then timer = os.startTimer(10); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, r in ipairs(rows) do
        if ui.hit(r, x, y) then
          if view == "chapters" then
            if sel == r.idx then act("open") else sel = r.idx end
          elseif view == "quests" then
            quest = r.q; view = "quest"
            if not special then chapterId = r.q.chapter end
          end
        end
      end
    end
    draw()
  elseif e == "mouse_scroll" then sel = sel + a; draw()
  elseif e == "key" then
    if a == keys.down then sel = sel + 1
    elseif a == keys.up then sel = math.max(1, sel - 1)
    elseif a == keys.enter then
      if view == "chapters" then act("open")
      elseif view == "quests" then
        local list = {}
        for _, q in ipairs(special and special.list or qb.chapters[chapterId].quests) do if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end end
        if list[sel] then quest = list[sel]; view = "quest" end
      end
    elseif a == keys.backspace then act("back") end
    draw()
  end
end
