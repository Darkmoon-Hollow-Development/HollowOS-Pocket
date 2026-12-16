



local theme={}

theme.palette={
[colors.black]=0x16142B,
[colors.gray]=0x2A2650,
[colors.blue]=0x3F257C,
[colors.purple]=0x8656F3,
[colors.magenta]=0xC93FB8,
[colors.lightBlue]=0xBFD3FF,
[colors.white]=0xF3F1FA,
[colors.lightGray]=0x9D97BB,
[colors.pink]=0xF0A6DC,
[colors.cyan]=0x6FC9DB,
[colors.green]=0x5CCB8A,
[colors.lime]=0x9BE36A,
[colors.yellow]=0xF4D35E,
[colors.orange]=0xF39A4C,
[colors.red]=0xEF5B6B,
[colors.brown]=0x8A6A4F,
}


theme.bg=colors.black
theme.panel=colors.gray
theme.bar=colors.blue
theme.text=colors.white
theme.dim=colors.lightGray
theme.moon=colors.lightBlue
theme.ok=colors.green
theme.warn=colors.orange
theme.err=colors.red
theme.accent=colors.purple
theme.onAccent=colors.white

theme.accents={
{id="moonfire",label="Moonfire",color=colors.purple,on=colors.white},
{id="magenta",label="Magenta",color=colors.magenta,on=colors.white},
{id="moonlight",label="Moonlight",color=colors.lightBlue,on=colors.black},
}

function theme.setAccent(id)
for _,a in ipairs(theme.accents)do
if a.id==id then
theme.accent,theme.onAccent,theme.accentId=a.color,a.on,a.id
return true
end
end
theme.accent,theme.onAccent,theme.accentId=colors.purple,colors.white,"moonfire"
return false
end


local BASE={}
for c,hex in pairs(theme.palette)do BASE[c]=hex end
theme.schemes={
{id="hollow",label="Darkmoon Hollow"},
{id="windows",label="Windows blue",palette={
[colors.black]=0x0B1A2E,[colors.gray]=0x18324F,[colors.blue]=0x07111F,
[colors.lightGray]=0x9DB2C9,[colors.lightBlue]=0x7CC4FF,[colors.white]=0xF2F6FB,[colors.purple]=0x2F7FE0}},
{id="dark",label="Dark",palette={
[colors.black]=0x191919,[colors.gray]=0x2C2C2C,[colors.blue]=0x101010,
[colors.lightGray]=0x9E9E9E,[colors.lightBlue]=0xCFE3FF,[colors.white]=0xF0F0F0}},
{id="light",label="Light",light=true,palette={
[colors.white]=0xF3F4F6,[colors.black]=0x1B1D22,[colors.gray]=0xDCE1E8,[colors.blue]=0xC3CDDA,
[colors.lightGray]=0x5B6270,[colors.lightBlue]=0x1F5FBF}},
}
theme.schemeId="hollow"

function theme.setScheme(id)
local sc=theme.schemes[1]
for _,s in ipairs(theme.schemes)do if s.id==id then sc=s end end
for c,hex in pairs(BASE)do theme.palette[c]=hex end
for c,hex in pairs(sc.palette or{})do theme.palette[c]=hex end
theme.schemeId=sc.id
theme.light=sc.light or false
if sc.light then

theme.bg,theme.text=colors.white,colors.black
else
theme.bg,theme.text=colors.black,colors.white
end
end

function theme.apply(t)
t=t or theme.screen or term.native()
for c,hex in pairs(theme.palette)do t.setPaletteColour(c,hex)end
end

function theme.reset(t)
t=t or theme.screen or term.native()
for i=0,15 do
local c=2^i
t.setPaletteColour(c,term.nativePaletteColour(c))
end
end

theme.setAccent("moonfire")
return theme
