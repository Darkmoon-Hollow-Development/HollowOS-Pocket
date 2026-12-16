




local cfg=hollow.config
cfg.update=cfg.update or{}
local uc=cfg.update


if cfg.seenVersion~=hollow.version then
local updated=cfg.seenVersion~=nil
cfg.seenVersion=hollow.version
hollow.saveConfig()
if updated and hollow.open then pcall(hollow.open,"whatsnew")end
end

local defaultRepo=(hollow.profile and hollow.profile.repo)or"Darkmoon-Hollow-Development/HollowOS"
if not uc.repo or(hollow.profile and hollow.profile.repo and uc.repo~=defaultRepo)then uc.repo=defaultRepo end
uc.branch=uc.branch or"main"
uc.mode=uc.mode or"auto"
local FIRST_CHECK=20
local EVERY=6*3600*1000
local STAGE=hollow.root.."/.update"
local BACKUP=hollow.root.."/.backup"
cfg.updateBackup=cfg.updateBackup or BACKUP

if cfg.updateBackup~=BACKUP and fs.exists(cfg.updateBackup)then BACKUP=cfg.updateBackup end

local up={
current=hollow.version,
latest=nil,
manifest=nil,
state="idle",
message=nil,
progress=nil,
ready=false,
}
hollow.updater=up



local ref=nil
local function raw(path)
return"https://raw.githubusercontent.com/"..uc.repo.."/"..(ref or uc.branch).."/"..path
end

local function say(state,message)
up.state,up.message=state,message
os.queueEvent("hollow_update")
end


function up.newer(a,b)
local function parts(v)local t={};for n in tostring(v):gmatch("%d+")do t[#t+1]=tonumber(n)end;return t end
local x,y=parts(a),parts(b)
for i=1,math.max(#x,#y)do
local p,q=x[i]or 0,y[i]or 0
if p~=q then return p>q end
end
return false
end

local function get(url)
if not http then return nil,"the internet is turned off for computers on this server"end
local ok,res,err=pcall(http.get,{url=url,binary=true,
headers={["User-Agent"]="HollowOS/"..hollow.version}})
if not ok then return nil,tostring(res)end
if not res then return nil,tostring(err)end
local body=res.readAll()or""
res.close()
return body
end

local function localHash(path)
if not fs.exists(path)or fs.isDir(path)then return nil end
local f=fs.open(path,"rb")
local s=f.readAll()or""
f.close()
return hollow.sha256(s)
end


local function latestCommit()
if not http then return nil end
local ok,res=pcall(http.get,{url="https://api.github.com/repos/"..uc.repo.."/commits/"..uc.branch,
headers={["Accept"]="application/vnd.github.sha",["User-Agent"]="HollowOS/"..hollow.version}})
if not ok or not res then return nil end
local sha=(res.readAll()or""):match("^%x+$")
res.close()
return sha and#sha>=7 and sha or nil
end


function up.fetchManifest()
ref=latestCommit()
local body,err=get(raw("manifest.lua"))
if not body then return nil,"Couldn't reach GitHub: "..tostring(err)end
local m=textutils.unserialize(body)
if type(m)~="table"or not m.version or type(m.files)~="table"then
return nil,"The repo's manifest.lua is missing or broken"
end
return m
end


function up.check(install)
if up.state=="checking"or up.state=="downloading"or up.state=="installing"then return end
say("checking","Checking "..uc.repo.."...")
local m,err=up.fetchManifest()
uc.lastCheck=os.epoch("utc")
hollow.saveConfig()
if not m then say("error",err);return end
up.manifest,up.latest=m,m.version
if up.ready then say("ready",(hollow.name or"HollowOS").." "..up.installed.." is installed. Restart to finish.");return end
if not up.newer(m.version,up.current)then
say("idle",(hollow.name or"HollowOS").." "..up.current.." is up to date.")
return
end
if install or uc.mode=="auto"then
up.install()
else
say("available",(hollow.name or"HollowOS").." "..m.version.." is available.")
hollow.notify("Update available: HollowOS "..m.version,6)
end
end

local function fileOK(path,data,want)
return hollow.sha256(data)==want
end


function up.install()
local m=up.manifest
if not m then return end

local todo={}
for _,f in ipairs(m.files)do
if type(f.path)=="string"and f.path:match("^[%w_%-/%.]+$")and not f.path:find("..",1,true)
and(f.path:sub(1,7)=="hollow/"or f.path=="startup.lua")and f.path:sub(1,12)~="hollow/data/"then

if f.dpath~="dist/"..f.path or type(f.dsha256)~="string"then f.dpath,f.dsha256,f.dsize=nil,nil,nil end
if localHash("/"..f.path)~=(f.dsha256 or f.sha256)then todo[#todo+1]=f end
end
end

if fs.exists(STAGE)then fs.delete(STAGE)end
if fs.exists(BACKUP)then fs.delete(BACKUP)end
if cfg.updateBackup and fs.exists(cfg.updateBackup)then fs.delete(cfg.updateBackup)end
BACKUP=hollow.root.."/.backup"

local need,old=0,0
for _,f in ipairs(todo)do
local cur=fs.exists("/"..f.path)and fs.getSize("/"..f.path)or 0
old=old+cur
need=need+(f.dsize or f.size or 0)-cur
end

if need>fs.getFreeSpace("/")-2048 then pcall(function()dofile("/hollow/lib/trash.lua").makeRoom(need+4096)end)end
local free=fs.getFreeSpace("/")
if need>free-2048 then
say("error","Not enough disk space for the update ("..math.ceil(need/1024).."K more needed, "
..math.floor(free/1024).."K free). Delete big files you don't need (old pictures in /images, "
.."programs in the root folder), then press Check now.")
return
end

say("downloading","Downloading "..(hollow.name or"HollowOS").." "..m.version.."...")
local got={}
for i,f in ipairs(todo)do
up.progress={done=i-1,total=#todo}
os.queueEvent("hollow_update")

local data,err=get(raw(f.dpath or f.path))
if not data then say("error","Download failed ("..f.path.."): "..tostring(err));return end
if not fileOK(f.path,data,f.dsha256 or f.sha256)then
say("error","Download of "..f.path.." didn't match its checksum. Nothing was changed.")
return
end
got[i]=data
end
up.progress=nil


say("installing","Installing "..(hollow.name or"HollowOS").." "..m.version.."...")
local backup=fs.getFreeSpace("/")-math.max(0,need)>old+8192

if not backup then
local dir=dofile("/hollow/lib/disks.lua").place("backup",old+8192)
if dir and dir:match("^/disk")then BACKUP=dir;backup=true end
end
cfg.updateBackup=BACKUP
hollow.saveConfig()
for i,f in ipairs(todo)do
local dest="/"..f.path
if fs.exists(dest)then
if backup then fs.copy(dest,BACKUP.."/"..f.path)end
fs.delete(dest)
end
local h=fs.open(dest,"wb")
h.write(got[i])
h.close()
got[i]=nil
end

local keep={}
for _,f in ipairs(m.files)do keep["/"..f.path]=true end
for _,dir in ipairs({"/hollow/apps","/hollow/lib","/hollow/services"})do
if fs.isDir(dir)then
for _,name in ipairs(fs.list(dir))do
local p=dir.."/"..name
if not keep[p]and not fs.isDir(p)then
if backup then fs.move(p,BACKUP..p)else fs.delete(p)end
end
end
end
end
up.ready,up.installed=true,m.version
if hollow.security then hollow.security.addLog("HollowOS updated to "..m.version,"ok")end
say("ready",(hollow.name or"HollowOS").." "..m.version.." is installed. Restart to finish.")
hollow.notify((hollow.name or"HollowOS").." "..m.version.." installed: restart to finish",8)
os.queueEvent("hollow_redraw")
end


function up.rollback()
if not fs.exists(BACKUP)then return false end
local function walk(dir)
for _,name in ipairs(fs.list(BACKUP..dir))do
local p=dir.."/"..name
if fs.isDir(BACKUP..p)then walk(p)
else
if fs.exists(p)then fs.delete(p)end
fs.copy(BACKUP..p,p)
end
end
end
walk("")
return true
end

function up.setMode(mode)uc.mode=mode;hollow.saveConfig()end



local timer=os.startTimer(FIRST_CHECK)
while true do
local e,a=os.pullEvent()
if e=="timer"and a==timer then
local due=not uc.lastCheck or os.epoch("utc")-uc.lastCheck>=EVERY
if uc.mode~="manual"and due and not up.ready then up.check(false)end
timer=os.startTimer(600)
elseif e=="hollow_update_check"then
up.check(a=="install")
elseif e=="hollow_update_install"then
up.install()
end
end
