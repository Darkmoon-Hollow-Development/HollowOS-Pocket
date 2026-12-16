
return{
{
version="1.16.1",
summary="HollowOS Pocket takes up about a quarter less space, so updates fit again.",
added={},
changed={
{"Smaller install","The pocket now installs a compact copy of HollowOS: the same code without comments, indentation or spare spaces. It works exactly the same."},
{"Updates","Updates download the compact copies too, so they need less room."},
},
removed={},
},
{
version="1.16.0",
summary="Base announcements over speakers, monitors, chat and the network.",
added={
{"Announce","A new app for base announcements: type one, or pick a ready-made one (offworld activation, SG team to the gate room, all clear...). It plays a PA chime on every speaker, puts a banner across every monitor board, posts it in Minecraft chat and sends it to your other HollowOS computers. Where chooses where they go."},
{"Automatic announcements","An incoming wormhole (\"Unscheduled offworld activation\"), a lockdown and its all clear, a meltdown warning and a colony raid are announced by themselves. Automatic turns each one on or off."},
{"From your pocket","Make an announcement from anywhere: it plays and shows at the base. Announcements from the base pop up on your pocket."},
},
changed={},
removed={},
},
{
version="1.15.0",
summary="Camera Screens: show a camera's real in-game picture, not pixels, on the Hollow Cameras mod's screen blocks, and choose what each screen shows from your pocket.",
added={
{"Camera Screens","Screens lists every Camera Screen from the Hollow Cameras mod (here and on your other computers) and picks which camera each one shows, or turns it off. The screen draws the camera's real in-game view."},
{"Show on a screen","Watching a camera, Screen puts it on a Camera Screen (the last button on the bar)."},
},
changed={},
removed={},
},
{
version="1.14.0",
summary="Security cameras: watch, turn and zoom the cameras from the Hollow Cameras mod, get an alert when someone walks into view, and save snapshots.",
added={
{"Cameras app","Watch security cameras from the Hollow Cameras mod. Every camera shows in a grid; tap one to watch it big. Tap the edges of the picture (or use the arrow keys) to turn it, scroll or use + and - to zoom, and Name renames it."},
{"Sharp pictures","Pictures use ComputerCraft's block characters for six times the detail. Sharp switches to Fast (one dot per character) for slow servers."},
{"Who","Lists everyone and everything the camera can see, nearest first: players, hostile mobs, animals and items."},
{"Snap","Saves what the camera sees as a picture in Images."},
{"Motion alerts","A player walking into view pops up an alert and goes in the Security log. Mobs only go in the camera log, like the radar. Alerts sets what alerts, and can lock the base down when a stranger is seen."},
{"Motion log","Log shows everyone the cameras have seen, with the time, camera and distance."},
{"Watch your base","Your pocket shows the cameras on your base computers when they have the same share code (Network), and camera alerts reach it."},
},
changed={},
removed={},
},
{
version="1.13.0",
summary="The Map can show everything you've explored: import your Xaero's World Map or JourneyMap map and the land fills in like your minimap.",
added={
{"Import your minimap","Land > Import a map file reads a .hmap file made from Xaero's World Map (tools/xaero.py) or JourneyMap (tools/journeymap.py) on your PC. Drag it onto the pocket's screen while the Map is open, or put it in the pocket's folder. Water, grass, autumn trees, sand, stone, roads and buildings show in colour under the players and waypoints, as far as you've explored."},
{"Land menu","The Land button now opens a menu: turn the land on or off, import a map, remove the imported map, or forget scanned chunks."},
},
changed={
{"Map zoom","The Map starts zoomed in when it has land to show, and Me zooms in on you, so the ground is easy to read on the small screen."},
{"Land status","When there's no land, the bottom line says why: no position set, a scanner problem, or nothing scanned or imported yet."},
{"Maple leaves","Maple leaves are red on the Map, like they are in game."},
{"Map buttons","On the pocket the Map's Land button was cut off the toolbar. It fits now, and turning names on and off moved into the Land menu."},
},
removed={},
},
{
version="1.12.0",
summary="The Map shows the land from above, like a minimap, and HollowOS Pocket now looks and works like a phone.",
added={
{"Map terrain","When your HollowOS computers have an Advanced Peripherals Geo Scanner, the pocket's Map fills in the ground around it: grass, water, sand, trees, stone, snow and buildings, in colour, under the players and waypoints. It scans every 20 seconds and keeps up to 400 chunks."},
{"Shared terrain","Every HollowOS computer shares what it has scanned over rednet, so maps on other computers and pockets show it too. A turtle with a scanner and GPS maps the ground as it travels."},
{"Land button","The Map's Land button turns the terrain on and off. The Map monitor board shows it too."},
{"Phone layout","Pocket computers now look and work like a phone (it's the new default; Settings > Layout switches back): a status bar on top (tap it for the notification shade with quick settings and the latest alerts), a home screen with a search bar, pages of app icons and a dock, and back, home and recent-apps buttons at the bottom. Back closes the app you're in."},
},
changed={
{"Pop-ups on phones","In the Phone layout, pop-ups come down from the top as a banner."},
},
removed={},
},
{
version="1.11.0",
summary="Start searches everything, a new Calendar app with reminders, a richer lock screen, and two more games in the App Store.",
added={
{"Search everything","Typing in Start now finds settings, your files and folders (on the computer and disks) and quests, as well as apps. Files open in the right app: text in the Editor, pictures in Images, anything else in Files."},
{"Calendar","Plan events on Minecraft days and times, once, daily or weekly. A pop-up and chime tell you when one starts, and optionally an hour or 3 (game time) before. The next two weeks show at the top; tap a day to see just that day."},
{"App Store games","2048 and Minesweeper."},
{"Lock screen","The lock screen shows the time and day above the card, and new messages and ready quests along the bottom."},
},
changed={
{"Start search","Enter opens the first result of any kind, and an empty search says \"Nothing matches\"."},
},
removed={},
},
{
version="1.10.1",
summary="The Widgets button shows on pocket-sized screens too.",
added={},
changed={
{"Widgets on small screens","The Widgets button (a sun next to Start) now fits on pocket computers and small monitors."},
},
removed={},
},
{
version="1.10.0",
summary="A Widgets panel, a Recycle Bin, and screenshots.",
added={
{"Widgets","A Widgets button next to Start opens a panel of live cards: power, storage, quests, the Stargate, security, the colony, radar, the next timer, the network, new messages, alerts and disk space. Click one to open its app. Only what's connected shows."},
{"Recycle Bin","Files deleted in Files or Images go to the Recycle Bin first (on the same drive, so it takes no extra room) and can be put back where they were. Empty it, or delete things for good, from the Recycle Bin app."},
{"Room for updates","When the computer runs short of room (an update, a picture, an App Store app), the Recycle Bin is emptied oldest-first before anything else. Settings > Disk space > Clean up empties it too."},
{"Screenshots","Press F2, or Screenshot in the quick panel, to save the whole screen as a .bimg picture in Images (on a disk if the computer's short of room)."},
},
changed={
{"Deleting files","Files and Images ask to move things to the Recycle Bin instead of deleting them for good."},
},
removed={},
},
{
version="1.9.1",
summary="Behind-the-scenes changes to match HollowOS 1.31.0 (disk drives as storage on computers).",
added={},
changed={
{"Shared code","Images, the App Store and Settings > Disk space share code with the main edition. A pocket can't have disk drives attached, so on a pocket everything still saves to the pocket itself."},
},
removed={},
},
{
version="1.9.0",
summary="Quests gets pins, search, and Settings shows your disk space with a clean-up.",
added={
{"Pinned quests","Pin a quest from its page. Pinned quests get their own list at the top of Quests, with a * next to them everywhere."},
{"Search","Quests > Search finds quests by words in their title or description, or by an item they need (like iron or omnitrix), across every chapter."},
{"Disk space","Settings > Disk space shows how much room is left (in orange when it's low), clears an old update backup and leftovers, and lists the biggest files so you can delete pictures, programs and store apps you don't need. HollowOS's own files are kept."},
},
changed={
{"Quest pages","\"Needs\" names the earlier quests even when they're in another chapter."},
},
removed={},
},
{
version="1.8.2",
summary="The Base overview board (in Base) shows your quests.",
added={
{"Quests tile","Base overview gets a QUESTS tile once you've used Quests on that computer: quests done out of the whole book, and the chapter you're on. It turns yellow when quests in that chapter are ready to hand in (storage has everything). Tap it to open the Quests board."},
},
changed={},
removed={},
},
{
version="1.8.1",
summary="Quests can import the progress you already have in game.",
added={
{"Import","Quests > Import reads a copy of your world's data/embersquesting_progress.dat and ticks every quest you've finished in game (and shares them with your network). Drag the file onto the computer's screen while Quests is open, or put it in the computer's folder, then press Import. If the file has more than one player or team, you pick whose."},
},
changed={},
removed={},
},
{
version="1.8.0",
summary="A Quests app for your modpack's Ember's Questing quest book, starting with Chevron Ten.",
added={
{"Quests","Every chapter and quest from the Chevron Ten quest book: descriptions, tasks, rewards and which quests unlock which. Quests show as done, ready, to do or locked."},
{"Storage checks","Item tasks show how many you have in storage, and a quest is marked ready when storage has everything. Advancements, places and kills can't be seen from a computer, so you tick those with Done."},
{"Shared progress","Ticking a quest tells every computer on your network that uses the same book, so a team shares one quest log."},
{"Next quest","Jumps to the next quest you can do in the chapter (ready ones first)."},
{"Other books","Quests > Book can point at any quest book made with HollowOS's tools/questbook.py."},
},
changed={},
removed={},
},
{
version="1.7.1",
summary="Updates need much less disk space.",
added={},
changed={
{"Smaller updates","Updates used to need room for every changed file twice over (a download copy, then a backup), and the last update's backup was still taking up space while the next one checked. Now the old backup is cleared first, downloads are held in memory instead of on disk, and only the extra size of the new files has to fit. A backup is only kept when there's room for it."},
{"Clearer message","If there still isn't room, the message says how much is needed and how much is free."},
{"Installer","Running the installer again also clears an old update backup."},
},
removed={},
},
}
