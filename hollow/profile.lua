-- HollowOS Pocket: HollowOS for the Advanced Ender Pocket Computer.
-- Built from the HollowOS repo by pocket/make_pocket.py; this file decides what's in it.
return {
  name = "HollowOS Pocket",
  version = "1.5.0",
  repo = "Darkmoon-Hollow-Development/HollowOS-Pocket",
  startApp = "base",
  apps = { "base", "alerts", "turtles", "map", "chat", "todo", "notes", "images", "hollywood", "timers", "calculator", "files", "editor", "terminal", "whatsnew", "settings" },
  services = { "Share", "Timers", "Sounds", "Map", "Updater" },
  extraServices = { "Startapp" },
  defaults = {
    share = { receive = true },   -- show alerts from your base computers once a share code is set
    splash = false,
  },
}
