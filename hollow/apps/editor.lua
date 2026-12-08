-- HollowOS Editor: pick a file, then edit it with the built-in editor.
local ui, theme = hollow.ui, hollow.theme
local target = ...

if not target then
  ui.clear(theme.bg)
  ui.header("Editor")
  ui.text(2, 3, "Ctrl opens the editor menu (Save / Exit).", theme.dim, theme.bg)
  target = ui.prompt("Open file", "Path to a new or existing file:", "/")
end
if not target or target == "" or target == "/" then return end
if fs.isDir(target) then ui.alert("That's a folder", "Pick a file instead."); return end

hollow.setTitle(fs.getName(target))
shell.run("/rom/programs/edit.lua", target)
