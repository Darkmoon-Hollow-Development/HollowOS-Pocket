-- HollowOS Pocket: HollowOS for the Advanced Ender Pocket Computer.
-- Built from the HollowOS repo by pocket/make_pocket.py; this file decides what's in it.
return {
  name = "HollowOS Pocket",
  version = "1.16.1",
  repo = "Darkmoon-Hollow-Development/HollowOS-Pocket",
  startApp = "base",
  apps = { "base", "quests", "calendar", "alerts", "messages", "network", "turtles", "map", "cameras", "announce", "chat", "todo", "notes", "images", "hollywood", "timers", "calculator", "files", "editor", "terminal", "whatsnew", "store", "trash", "settings" },
  services = { "Share", "Network", "Calendar", "Timers", "Sounds", "Map", "Cameras", "Announce", "Updater" },
  extraServices = { "Startapp" },
  defaults = {
    share = { receive = true },   -- show alerts from your base computers once a share code is set
    splash = false,
  },
}
