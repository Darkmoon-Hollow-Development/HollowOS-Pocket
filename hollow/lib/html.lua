-- HollowOS HTML renderer: turns a web page into lines of coloured text with clickable links.
-- No CSS, no JavaScript, no images: headings, paragraphs, lists, links, tables (as rows),
-- preformatted text and the common inline styles.

local html = {}

-- URLs ------------------------------------------------------------------------

function html.parseURL(u)
  local scheme, rest = u:match("^(%a[%w+.-]*)://(.*)$")
  if not scheme then return nil end
  local host, path = rest:match("^([^/?#]*)(.*)$")
  if path == "" then path = "/" end
  return { scheme = scheme:lower(), host = host, path = path }
end

local function normalisePath(path)
  local query = path:match("[?#].*$") or ""
  local p = path:sub(1, #path - #query)
  local out = {}
  for seg in (p .. "/"):gmatch("([^/]*)/") do
    if seg == ".." then if #out > 0 then table.remove(out) end
    elseif seg ~= "." and seg ~= "" then out[#out + 1] = seg end
  end
  local s = "/" .. table.concat(out, "/")
  if p:sub(-1) == "/" and s ~= "/" then s = s .. "/" end
  return s .. query
end

-- Resolves a link against the page it's on. Returns nil for links we can't follow.
function html.resolve(base, href)
  href = href:gsub("^%s+", ""):gsub("%s+$", "")
  if href == "" then return base end
  if href:match("^%a[%w+.-]*:") then
    local scheme = href:match("^(%a[%w+.-]*):"):lower()
    if scheme == "http" or scheme == "https" or scheme == "hollow" then return href end
    return nil -- mailto:, javascript: and friends
  end
  local b = html.parseURL(base)
  if not b then return nil end
  if href:sub(1, 2) == "//" then return b.scheme .. ":" .. href end
  local origin = b.scheme .. "://" .. b.host
  if href:sub(1, 1) == "/" then return origin .. normalisePath(href) end
  if href:sub(1, 1) == "#" then return (base:gsub("#.*$", "")) .. href end
  local basePath = b.path:gsub("[?#].*$", "")
  if href:sub(1, 1) == "?" then return origin .. basePath .. href end
  local dir = basePath:match("^(.*/)") or "/"
  return origin .. normalisePath(dir .. href)
end

function html.urlencode(s)
  return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

function html.urldecode(s)
  return (s:gsub("%+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- Text ------------------------------------------------------------------------

local NAMED = {
  amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", copy = "(c)", reg = "(R)",
  trade = "TM", hellip = "...", mdash = "-", ndash = "-", lsquo = "'", rsquo = "'", ldquo = '"',
  rdquo = '"', bull = "\7", middot = "\183", laquo = "\171", raquo = "\187", times = "x",
  deg = "\176", euro = "EUR", pound = "\163", larr = "<-", rarr = "->", uarr = "^", darr = "v",
}

-- A Unicode code point as something the ComputerCraft font can show.
local WIDE = {
  [8216] = "'", [8217] = "'", [8218] = ",", [8220] = '"', [8221] = '"', [8211] = "-", [8212] = "-",
  [8226] = "\7", [8230] = "...", [8364] = "EUR", [8482] = "TM", [8592] = "<-", [8594] = "->",
  [8593] = "^", [8595] = "v", [9654] = "\16", [9664] = "\17", [10003] = "v", [10007] = "x",
  [160] = " ", [8203] = "", [65279] = "",
}
local function cpChar(cp)
  if cp < 32 then return " " end
  if cp < 127 then return string.char(cp) end
  if cp < 256 then return string.char(cp) end
  return WIDE[cp] or "?"
end

local function decodeUTF8(s)
  return (s:gsub("[\192-\247][\128-\191]+", function(seq)
    local c = seq:byte(1)
    local n = c >= 240 and 4 or c >= 224 and 3 or 2
    if #seq < n then return "?" end
    local cp = c % (2 ^ (7 - n))
    for i = 2, n do cp = cp * 64 + seq:byte(i) % 64 end
    return cpChar(cp) .. seq:sub(n + 1)
  end))
end

function html.entities(s)
  return (s:gsub("&(#?[%w]+);?", function(e)
    if e:sub(1, 1) == "#" then
      local n = e:sub(2, 2):lower() == "x" and tonumber(e:sub(3), 16) or tonumber(e:sub(2))
      if n then return cpChar(n) end
      return "&" .. e
    end
    return NAMED[e:lower()] or ("&" .. e)
  end))
end

-- Layout ----------------------------------------------------------------------

local SKIP = { script = true, style = true, head = true, noscript = true, svg = true, template = true,
  iframe = true, canvas = true, select = true, textarea = true, object = true, video = true, audio = true }
local BLOCK = { p = 1, div = 0, section = 0, article = 0, main = 0, header = 0, footer = 0, nav = 0,
  aside = 0, form = 0, ul = 1, ol = 1, dl = 1, table = 1, tr = 0, blockquote = 1, figure = 1,
  figcaption = 0, details = 0, summary = 0, dt = 0, dd = 0, center = 0, address = 1, fieldset = 1 }
local VOID = { br = true, hr = true, img = true, input = true, meta = true, link = true, wbr = true,
  source = true, area = true, base = true, col = true, embed = true, param = true, track = true }

-- colours: theme roles passed in so pages match the HollowOS palette
-- returns doc = { title = ..., lines = { { runs = { {text, fg, link} } , indent } }, links = { url, ... } }
function html.render(src, baseURL, width, theme, yield)
  local doc = { title = nil, lines = {}, links = {}, base = baseURL }
  local line, lineLen = {}, 0
  local indent = 0
  local skip, pre, bold, ital, heading = 0, 0, 0, 0, 0
  local link = nil
  local listStack = {}
  local pendingSpace = false
  local blankWanted = false
  local tokens = 0

  local function pushLine()
    doc.lines[#doc.lines + 1] = { runs = line, indent = indent }
    line, lineLen = {}, 0
    pendingSpace = false
  end
  local function lineEmpty() return lineLen == 0 end
  local function breakLine()
    if not lineEmpty() then pushLine() end
    pendingSpace = false
  end
  local function blankLine()
    breakLine()
    local last = doc.lines[#doc.lines]
    if last and #last.runs > 0 then doc.lines[#doc.lines + 1] = { runs = {}, indent = 0 } end
  end

  local function style()
    if link then return theme.link, link end
    if heading > 0 then return theme.heading end
    if bold > 0 then return theme.strong end
    if ital > 0 then return theme.em end
    if pre > 0 then return theme.code end
    return theme.text
  end

  local avail = function() return width - indent end

  local function addRun(text, fg, lnk)
    local last = line[#line]
    if last and last.fg == fg and last.link == lnk then last.text = last.text .. text
    else line[#line + 1] = { text = text, fg = fg, link = lnk } end
    lineLen = lineLen + #text
  end

  local function addWord(word)
    local fg, lnk = style()
    local need = #word + ((pendingSpace and not lineEmpty()) and 1 or 0)
    if lineLen + need > avail() and not lineEmpty() then pushLine() end
    if pendingSpace and not lineEmpty() then addRun(" ", lnk and fg or theme.text, lnk) end
    pendingSpace = false
    while #word > avail() do
      addRun(word:sub(1, avail() - lineLen), fg, lnk)
      word = word:sub(avail() - lineLen + 1)
      pushLine()
    end
    addRun(word, fg, lnk)
  end

  local function addText(t)
    if skip > 0 then return end
    t = decodeUTF8(html.entities(t))
    if pre > 0 then
      local first = true
      for part in (t .. "\n"):gmatch("([^\n]*)\n") do
        if not first then pushLine() end
        first = false
        part = part:gsub("\t", "    ")
        local fg = style()
        while #part > 0 do
          local room = avail() - lineLen
          if room <= 0 then pushLine(); room = avail() end
          addRun(part:sub(1, room), fg, link)
          part = part:sub(room + 1)
        end
      end
      return
    end
    if t:match("^%s") then pendingSpace = true end
    for word in t:gmatch("%S+") do
      addWord(word)
      pendingSpace = true
    end
    if not t:match("%s$") then pendingSpace = false end
  end

  local function attr(tag, name)
    return tag:match(name .. '%s*=%s*"([^"]*)"') or tag:match(name .. "%s*=%s*'([^']*)'")
      or tag:match(name .. "%s*=%s*([^%s>\"']+)")
  end

  local pos, n = 1, #src
  local titleText = nil
  while pos <= n do
    tokens = tokens + 1
    if yield and tokens % 1500 == 0 then yield() end
    local lt = src:find("<", pos, true)
    if not lt then addText(src:sub(pos)); break end
    if lt > pos then addText(src:sub(pos, lt - 1)) end
    if src:sub(lt, lt + 3) == "<!--" then
      local e = src:find("-->", lt + 4, true)
      pos = e and e + 3 or n + 1
    elseif src:sub(lt + 1, lt + 1) == "!" or src:sub(lt + 1, lt + 1) == "?" then
      local e = src:find(">", lt, true)
      pos = e and e + 1 or n + 1
    else
      -- find the end of the tag, stepping over quoted attribute values
      local i, q = lt + 1, nil
      while i <= n do
        local c = src:sub(i, i)
        if q then if c == q then q = nil end
        elseif c == '"' or c == "'" then q = c
        elseif c == ">" then break end
        i = i + 1
      end
      local tag = src:sub(lt + 1, i - 1)
      pos = i + 1
      local closing = tag:sub(1, 1) == "/"
      local name = (closing and tag:sub(2) or tag):match("^%s*([%w%-]+)")
      if not name then
        addText("<")
        pos = lt + 1
      else
        name = name:lower()
        if not closing and (name == "script" or name == "style" or name == "title" or name == "textarea") then
          -- raw text: jump straight to the closing tag
          local e1, e2 = src:lower():find("</" .. name .. "%s*>", pos)
          local body = e1 and src:sub(pos, e1 - 1) or ""
          pos = e2 and e2 + 1 or n + 1
          if name == "title" and not titleText then titleText = decodeUTF8(html.entities(body)):gsub("%s+", " ") end
        elseif SKIP[name] then
          if closing then skip = math.max(0, skip - 1) elseif not tag:match("/%s*$") then skip = skip + 1 end
        elseif skip == 0 then
          if name == "br" then
            if lineEmpty() then doc.lines[#doc.lines + 1] = { runs = {}, indent = indent } else pushLine() end
          elseif name == "hr" then
            breakLine()
            line[1] = { text = string.rep("\140", avail()), fg = theme.rule }
            lineLen = avail()
            pushLine()
          elseif name:match("^h[1-6]$") then
            if closing then heading = math.max(0, heading - 1); blankLine()
            else blankLine(); heading = heading + 1
              if name == "h1" or name == "h2" then addRun(name == "h1" and "\4 " or "\7 ", theme.heading) end
            end
          elseif name == "a" then
            if closing then link = nil
            else
              local href = attr(tag, "href")
              if href then
                local url = html.resolve(baseURL, html.entities(href))
                -- DuckDuckGo wraps results in a redirect: go straight to the real page
                if url and url:find("duckduckgo.com/l/", 1, true) then
                  local real = url:match("[?&]uddg=([^&]+)")
                  if real then url = html.urldecode(real) end
                end
                if url then
                  doc.links[#doc.links + 1] = url
                  link = #doc.links
                end
              end
            end
          elseif name == "b" or name == "strong" then bold = math.max(0, bold + (closing and -1 or 1))
          elseif name == "i" or name == "em" or name == "cite" or name == "q" then ital = math.max(0, ital + (closing and -1 or 1))
          elseif name == "pre" then
            breakLine()
            pre = math.max(0, pre + (closing and -1 or 1))
            if closing then blankLine() end
          elseif name == "code" or name == "kbd" or name == "samp" or name == "tt" then
            -- inline code: just a colour
            if pre == 0 then ital = math.max(0, ital + (closing and -1 or 1)) end
          elseif name == "li" then
            if not closing then
              breakLine()
              local top = listStack[#listStack]
              if top and top.ordered then
                top.n = top.n + 1
                addRun(top.n .. ". ", theme.bullet)
              else
                addRun("\7 ", theme.bullet)
              end
              pendingSpace = false
            end
          elseif name == "ul" or name == "ol" then
            if closing then
              breakLine() -- finish the last item while it still has the list's indent
              table.remove(listStack)
              indent = math.max(0, indent - 2)
              if #listStack == 0 then blankLine() end
            else
              if #listStack == 0 then blankLine() else breakLine() end
              listStack[#listStack + 1] = { ordered = name == "ol", n = tonumber(attr(tag, "start") or "") and tonumber(attr(tag, "start")) - 1 or 0 }
              indent = math.min(indent + 2, math.floor(width / 3))
            end
          elseif name == "td" or name == "th" then
            if not closing and not lineEmpty() then addRun("  ", theme.text) end
            if name == "th" then bold = math.max(0, bold + (closing and -1 or 1)) end
          elseif name == "img" then
            local alt = attr(tag, "alt")
            if alt and alt ~= "" then addWord("[" .. decodeUTF8(html.entities(alt)) .. "]") end
          elseif name == "input" then
            local ty = (attr(tag, "type") or "text"):lower()
            local v = attr(tag, "value") or attr(tag, "placeholder")
            if (ty == "submit" or ty == "button") and v then addWord("[" .. v .. "]") end
          elseif name == "button" then
            addRun(closing and "]" or "[", theme.rule)
          elseif BLOCK[name] then
            if BLOCK[name] == 1 then blankLine() else breakLine() end
          end
        end
      end
    end
  end
  breakLine()
  -- trim blank lines at the ends
  while doc.lines[1] and #doc.lines[1].runs == 0 do table.remove(doc.lines, 1) end
  while doc.lines[#doc.lines] and #doc.lines[#doc.lines].runs == 0 do table.remove(doc.lines) end
  doc.title = titleText and titleText:gsub("^%s+", ""):gsub("%s+$", "") or nil
  return doc
end

-- Plain text (and Lua files, markdown, JSON...) shown as-is, wrapped.
function html.renderText(src, width, theme)
  local doc = { lines = {}, links = {} }
  src = decodeUTF8(src):gsub("\r\n", "\n"):gsub("\t", "    ")
  for l in (src .. "\n"):gmatch("([^\n]*)\n") do
    repeat
      doc.lines[#doc.lines + 1] = { runs = { { text = l:sub(1, width), fg = theme.code } }, indent = 0 }
      l = l:sub(width + 1)
    until #l == 0
  end
  return doc
end

return html
