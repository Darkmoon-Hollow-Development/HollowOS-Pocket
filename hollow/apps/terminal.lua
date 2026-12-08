-- HollowOS Terminal: a CraftOS shell inside a HollowOS tab. Type 'exit' to close.
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
term.setTextColor(hollow.theme.accent)
print((hollow.name or "HollowOS") .. " " .. hollow.version .. " terminal")
term.setTextColor(hollow.theme.dim)
print("Type 'exit' to close this tab.")
term.setTextColor(colors.white)
-- Passing our shell as the parent stops the new shell re-running /startup.
os.run({ shell = shell }, "/rom/programs/shell.lua")
