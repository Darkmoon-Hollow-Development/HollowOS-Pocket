-- HollowOS service: opens an edition's main app when the computer starts (HollowOS Pocket: Base).
local p = hollow.profile
if p and p.startApp and hollow.open then
  sleep(0.2) -- let the desktop draw first
  pcall(hollow.open, p.startApp)
end
