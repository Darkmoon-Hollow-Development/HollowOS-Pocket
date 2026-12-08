-- HollowOS theme: the Darkmoon Hollow palette.
-- CC: Tweaked lets us remap all 16 terminal colours to any RGB value, so the
-- colour names below are just slots; the hex values are the real brand colours.

local theme = {}

theme.palette = {
  [colors.black]     = 0x16142B, -- hollow-900   deepest background
  [colors.gray]      = 0x2A2650, -- hollow-750   panels, cards
  [colors.blue]      = 0x3F257C, -- moonfire-900 top bar, headers
  [colors.purple]    = 0x8656F3, -- moonfire-500 primary accent
  [colors.magenta]   = 0xC93FB8, -- logo magenta alt accent
  [colors.lightBlue] = 0xBFD3FF, -- moonlight    secondary accent, the moon
  [colors.white]     = 0xF3F1FA, -- hollow-50    main text
  [colors.lightGray] = 0x9D97BB, -- hollow-300   dim text
  [colors.pink]      = 0xF0A6DC,
  [colors.cyan]      = 0x6FC9DB,
  [colors.green]     = 0x5CCB8A,
  [colors.lime]      = 0x9BE36A,
  [colors.yellow]    = 0xF4D35E,
  [colors.orange]    = 0xF39A4C,
  [colors.red]       = 0xEF5B6B,
  [colors.brown]     = 0x8A6A4F,
}

-- Roles used by the UI
theme.bg      = colors.black
theme.panel   = colors.gray
theme.bar     = colors.blue
theme.text    = colors.white
theme.dim     = colors.lightGray
theme.moon    = colors.lightBlue
theme.ok      = colors.green
theme.warn    = colors.orange
theme.err     = colors.red
theme.accent  = colors.purple
theme.onAccent = colors.white

theme.accents = {
  { id = "moonfire",  label = "Moonfire",  color = colors.purple,    on = colors.white },
  { id = "magenta",   label = "Magenta",   color = colors.magenta,   on = colors.white },
  { id = "moonlight", label = "Moonlight", color = colors.lightBlue, on = colors.black },
}

function theme.setAccent(id)
  for _, a in ipairs(theme.accents) do
    if a.id == id then
      theme.accent, theme.onAccent, theme.accentId = a.color, a.on, a.id
      return true
    end
  end
  theme.accent, theme.onAccent, theme.accentId = colors.purple, colors.white, "moonfire"
  return false
end

function theme.apply(t)
  t = t or theme.screen or term.native()
  for c, hex in pairs(theme.palette) do t.setPaletteColour(c, hex) end
end

function theme.reset(t)
  t = t or theme.screen or term.native()
  for i = 0, 15 do
    local c = 2 ^ i
    t.setPaletteColour(c, term.nativePaletteColour(c))
  end
end

theme.setAccent("moonfire")
return theme
