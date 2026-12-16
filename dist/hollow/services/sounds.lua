



local cfg=hollow.config
local snd={}
hollow.sounds=snd

local function speakers()
local list={}
for _,n in ipairs(peripheral.getNames())do
if peripheral.getType(n)=="speaker"then list[#list+1]=peripheral.wrap(n)end
end
return list
end


local ALARM={{"bit",18,0.15},{"bit",12,0.15},{"bit",18,0.15},{"bit",12,0.15},{"bit",18,0.15},{"bit",12,0}}
local CHIME={{"chime",12,0.2},{"chime",19,0}}

local PA={{"bell",16,0.35},{"bell",12,0.35},{"bell",9,0.6},{"bell",16,0}}

local queue={}
local function play(tune)
if cfg.sounds==false then return end
if cfg.quiet and tune==CHIME then return end
if#speakers()==0 then return end
for _,n in ipairs(tune)do queue[#queue+1]=n end
os.queueEvent("hollow_sound")
end

function snd.test()play(CHIME)end
function snd.alarm()play(ALARM)end
function snd.chime()play(CHIME)end
function snd.pa()queue={};play(PA)end

local lastAlarm=-10
local timer=nil
local function step()
if timer or#queue==0 then return end
local n=table.remove(queue,1)
for _,sp in ipairs(speakers())do pcall(sp.playNote,n[1],2,n[2])end
if n[3]>0 then timer=os.startTimer(n[3])else step()end
end

while true do
local e,a,b=os.pullEvent()
if e=="hollow_log"and b=="alert"then
lastAlarm=os.clock()

local siren=hollow.security and hollow.security.locked and not(cfg.security and cfg.security.siren==false)
if not siren and os.clock()-(snd.lastAlarmPlayed or-10)>2 then
snd.lastAlarmPlayed=os.clock()
queue={}
play(ALARM)
end
elseif e=="hollow_notices"then

local n=hollow.notices and hollow.notices.list[1]
if n and n.important and os.clock()-lastAlarm>1 and#queue==0 then play(CHIME)end
elseif e=="hollow_sound"then
step()
elseif e=="timer"and a==timer then
timer=nil
step()
end
end
