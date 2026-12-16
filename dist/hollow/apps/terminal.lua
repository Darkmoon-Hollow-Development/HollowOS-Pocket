
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1,1)
term.setTextColor(hollow.theme.accent)
print((hollow.name or"HollowOS").." "..hollow.version.." terminal")
term.setTextColor(hollow.theme.dim)
print("Type 'exit' to close this tab.")
term.setTextColor(colors.white)

os.run({shell=shell},"/rom/programs/shell.lua")
