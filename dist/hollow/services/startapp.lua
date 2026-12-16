
local p=hollow.profile
if p and p.startApp and hollow.open then
sleep(0.2)
pcall(hollow.open,p.startApp)
end
