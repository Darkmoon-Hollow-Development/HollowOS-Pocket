-- HollowOS Pocket changelog, newest first.
return {
  {
    version = "1.16.1",
    summary = "HollowOS Pocket takes up about a quarter less space, so updates fit again.",
    added = {},
    changed = {
      { "Smaller install", "The pocket now installs a compact copy of HollowOS: the same code without comments, indentation or spare spaces. It works exactly the same." },
      { "Updates", "Updates download the compact copies too, so they need less room." },
    },
    removed = {},
  },
  {
    version = "1.16.0",
    summary = "Base announcements over speakers, monitors, chat and the network.",
    added = {
      { "Announce", "A new app for base announcements: type one, or pick a ready-made one (offworld activation, SG team to the gate room, all clear...). It plays a PA chime on every speaker, puts a banner across every monitor board, posts it in Minecraft chat and sends it to your other HollowOS computers. Where chooses where they go." },
      { "Automatic announcements", "An incoming wormhole (\"Unscheduled offworld activation\"), a lockdown and its all clear, a meltdown warning and a colony raid are announced by themselves. Automatic turns each one on or off." },
      { "From your pocket", "Make an announcement from anywhere: it plays and shows at the base. Announcements from the base pop up on your pocket." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.15.0",
    summary = "Camera Screens: show a camera's real in-game picture, not pixels, on the Hollow Cameras mod's screen blocks, and choose what each screen shows from your pocket.",
    added = {
      { "Camera Screens", "Screens lists every Camera Screen from the Hollow Cameras mod (here and on your other computers) and picks which camera each one shows, or turns it off. The screen draws the camera's real in-game view." },
      { "Show on a screen", "Watching a camera, Screen puts it on a Camera Screen (the last button on the bar)." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.14.0",
    summary = "Security cameras: watch, turn and zoom the cameras from the Hollow Cameras mod, get an alert when someone walks into view, and save snapshots.",
    added = {
      { "Cameras app", "Watch security cameras from the Hollow Cameras mod. Every camera shows in a grid; tap one to watch it big. Tap the edges of the picture (or use the arrow keys) to turn it, scroll or use + and - to zoom, and Name renames it." },
      { "Sharp pictures", "Pictures use ComputerCraft's block characters for six times the detail. Sharp switches to Fast (one dot per character) for slow servers." },
      { "Who", "Lists everyone and everything the camera can see, nearest first: players, hostile mobs, animals and items." },
      { "Snap", "Saves what the camera sees as a picture in Images." },
      { "Motion alerts", "A player walking into view pops up an alert and goes in the Security log. Mobs only go in the camera log, like the radar. Alerts sets what alerts, and can lock the base down when a stranger is seen." },
      { "Motion log", "Log shows everyone the cameras have seen, with the time, camera and distance." },
      { "Watch your base", "Your pocket shows the cameras on your base computers when they have the same share code (Network), and camera alerts reach it." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.13.0",
    summary = "The Map can show everything you've explored: import your Xaero's World Map or JourneyMap map and the land fills in like your minimap.",
    added = {
      { "Import your minimap", "Land > Import a map file reads a .hmap file made from Xaero's World Map (tools/xaero.py) or JourneyMap (tools/journeymap.py) on your PC. Drag it onto the pocket's screen while the Map is open, or put it in the pocket's folder. Water, grass, autumn trees, sand, stone, roads and buildings show in colour under the players and waypoints, as far as you've explored." },
      { "Land menu", "The Land button now opens a menu: turn the land on or off, import a map, remove the imported map, or forget scanned chunks." },
    },
    changed = {
      { "Map zoom", "The Map starts zoomed in when it has land to show, and Me zooms in on you, so the ground is easy to read on the small screen." },
      { "Land status", "When there's no land, the bottom line says why: no position set, a scanner problem, or nothing scanned or imported yet." },
      { "Maple leaves", "Maple leaves are red on the Map, like they are in game." },
      { "Map buttons", "On the pocket the Map's Land button was cut off the toolbar. It fits now, and turning names on and off moved into the Land menu." },
    },
    removed = {},
  },
  {
    version = "1.12.0",
    summary = "The Map shows the land from above, like a minimap, and HollowOS Pocket now looks and works like a phone.",
    added = {
      { "Map terrain", "When your HollowOS computers have an Advanced Peripherals Geo Scanner, the pocket's Map fills in the ground around it: grass, water, sand, trees, stone, snow and buildings, in colour, under the players and waypoints. It scans every 20 seconds and keeps up to 400 chunks." },
      { "Shared terrain", "Every HollowOS computer shares what it has scanned over rednet, so maps on other computers and pockets show it too. A turtle with a scanner and GPS maps the ground as it travels." },
      { "Land button", "The Map's Land button turns the terrain on and off. The Map monitor board shows it too." },
      { "Phone layout", "Pocket computers now look and work like a phone (it's the new default; Settings > Layout switches back): a status bar on top (tap it for the notification shade with quick settings and the latest alerts), a home screen with a search bar, pages of app icons and a dock, and back, home and recent-apps buttons at the bottom. Back closes the app you're in." },
    },
    changed = {
      { "Pop-ups on phones", "In the Phone layout, pop-ups come down from the top as a banner." },
    },
    removed = {},
  },
  {
    version = "1.11.0",
    summary = "Start searches everything, a new Calendar app with reminders, a richer lock screen, and two more games in the App Store.",
    added = {
      { "Search everything", "Typing in Start now finds settings, your files and folders (on the computer and disks) and quests, as well as apps. Files open in the right app: text in the Editor, pictures in Images, anything else in Files." },
      { "Calendar", "Plan events on Minecraft days and times, once, daily or weekly. A pop-up and chime tell you when one starts, and optionally an hour or 3 (game time) before. The next two weeks show at the top; tap a day to see just that day." },
      { "App Store games", "2048 and Minesweeper." },
      { "Lock screen", "The lock screen shows the time and day above the card, and new messages and ready quests along the bottom." },
    },
    changed = {
      { "Start search", "Enter opens the first result of any kind, and an empty search says \"Nothing matches\"." },
    },
    removed = {},
  },
  {
    version = "1.10.1",
    summary = "The Widgets button shows on pocket-sized screens too.",
    added = {},
    changed = {
      { "Widgets on small screens", "The Widgets button (a sun next to Start) now fits on pocket computers and small monitors." },
    },
    removed = {},
  },
  {
    version = "1.10.0",
    summary = "A Widgets panel, a Recycle Bin, and screenshots.",
    added = {
      { "Widgets", "A Widgets button next to Start opens a panel of live cards: power, storage, quests, the Stargate, security, the colony, radar, the next timer, the network, new messages, alerts and disk space. Click one to open its app. Only what's connected shows." },
      { "Recycle Bin", "Files deleted in Files or Images go to the Recycle Bin first (on the same drive, so it takes no extra room) and can be put back where they were. Empty it, or delete things for good, from the Recycle Bin app." },
      { "Room for updates", "When the computer runs short of room (an update, a picture, an App Store app), the Recycle Bin is emptied oldest-first before anything else. Settings > Disk space > Clean up empties it too." },
      { "Screenshots", "Press F2, or Screenshot in the quick panel, to save the whole screen as a .bimg picture in Images (on a disk if the computer's short of room)." },
    },
    changed = {
      { "Deleting files", "Files and Images ask to move things to the Recycle Bin instead of deleting them for good." },
    },
    removed = {},
  },
  {
    version = "1.9.1",
    summary = "Behind-the-scenes changes to match HollowOS 1.31.0 (disk drives as storage on computers).",
    added = {},
    changed = {
      { "Shared code", "Images, the App Store and Settings > Disk space share code with the main edition. A pocket can't have disk drives attached, so on a pocket everything still saves to the pocket itself." },
    },
    removed = {},
  },
  {
    version = "1.9.0",
    summary = "Quests gets pins, search, and Settings shows your disk space with a clean-up.",
    added = {
      { "Pinned quests", "Pin a quest from its page. Pinned quests get their own list at the top of Quests, with a * next to them everywhere." },
      { "Search", "Quests > Search finds quests by words in their title or description, or by an item they need (like iron or omnitrix), across every chapter." },
      { "Disk space", "Settings > Disk space shows how much room is left (in orange when it's low), clears an old update backup and leftovers, and lists the biggest files so you can delete pictures, programs and store apps you don't need. HollowOS's own files are kept." },
    },
    changed = {
      { "Quest pages", "\"Needs\" names the earlier quests even when they're in another chapter." },
    },
    removed = {},
  },
  {
    version = "1.8.2",
    summary = "The Base overview board (in Base) shows your quests.",
    added = {
      { "Quests tile", "Base overview gets a QUESTS tile once you've used Quests on that computer: quests done out of the whole book, and the chapter you're on. It turns yellow when quests in that chapter are ready to hand in (storage has everything). Tap it to open the Quests board." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.8.1",
    summary = "Quests can import the progress you already have in game.",
    added = {
      { "Import", "Quests > Import reads a copy of your world's data/embersquesting_progress.dat and ticks every quest you've finished in game (and shares them with your network). Drag the file onto the computer's screen while Quests is open, or put it in the computer's folder, then press Import. If the file has more than one player or team, you pick whose." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.8.0",
    summary = "A Quests app for your modpack's Ember's Questing quest book, starting with Chevron Ten.",
    added = {
      { "Quests", "Every chapter and quest from the Chevron Ten quest book: descriptions, tasks, rewards and which quests unlock which. Quests show as done, ready, to do or locked." },
      { "Storage checks", "Item tasks show how many you have in storage, and a quest is marked ready when storage has everything. Advancements, places and kills can't be seen from a computer, so you tick those with Done." },
      { "Shared progress", "Ticking a quest tells every computer on your network that uses the same book, so a team shares one quest log." },
      { "Next quest", "Jumps to the next quest you can do in the chapter (ready ones first)." },
      { "Other books", "Quests > Book can point at any quest book made with HollowOS's tools/questbook.py." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.7.1",
    summary = "Updates need much less disk space.",
    added = {},
    changed = {
      { "Smaller updates", "Updates used to need room for every changed file twice over (a download copy, then a backup), and the last update's backup was still taking up space while the next one checked. Now the old backup is cleared first, downloads are held in memory instead of on disk, and only the extra size of the new files has to fit. A backup is only kept when there's room for it." },
      { "Clearer message", "If there still isn't room, the message says how much is needed and how much is free." },
      { "Installer", "Running the installer again also clears an old update backup." },
    },
    removed = {},
  },
  {
    version = "1.7.0",
    summary = "Your HollowOS network in one place: see every computer, update or restart them, copy your look to all of them, and message other users. Plus the App Store.",
    added = {
      { "Network", "A new app listing every HollowOS computer, pocket and display with your network code (the same as the Share code): who's signed in, the version, and whether it's online. Update, restart, message or copy your colours and layout to one computer, or to all of them at once." },
      { "Messages", "Send messages to other HollowOS users on your network (or everyone). Sent messages show one tick when they arrive and two when they've been read; new ones pop up." },
      { "App Store", "Install extra apps from the Darkmoon Hollow repo: Snake, Big Clock and Dice to start with. They appear on the desktop and in Start, and can be updated or removed." },
      { "Remote control setting", "Network > More > Remote control: turn it off and other computers can only ask this one to check for updates." },
    },
    changed = {
      { "Colour schemes", "Changing the colours now also recolours apps that are already open." },
    },
    removed = {},
  },
  {
    version = "1.6.0",
    summary = "A fix for pop-ups.",
    added = {},
    changed = {
      { "Pop-up fix", "After a pop-up closed by itself, taps on that corner of the screen still opened Alerts. Fixed." },
      { "Starred addresses", "Stargate addresses starred on the main computer show at the top of the Stargate board in Base." },
    },
    removed = {},
  },
  {
    version = "1.5.0",
    summary = "More Windows touches: minimise and close buttons on title bars, Alt+Tab, new colour schemes (including Windows blue and Light), wallpapers, and a right-click menu on the desktop.",
    added = {
      { "Title bar buttons", "In the Windows layout, apps show _ (minimise to the desktop) and x (close) at the right of their title bar." },
      { "Alt+Tab", "Hold Alt and press Tab to switch to the next open app." },
      { "Colour schemes", "Darkmoon Hollow, Windows blue, Dark and Light. Pick one in Settings > Colours or from the desktop's right-click menu; apps and monitors switch straight away." },
      { "Wallpapers", "Stars, Moon, Plain or Gradient, or any PNG: pick it in Images and press Wallpaper. Picture wallpapers use the screen's own colours, so apps and icons keep theirs." },
      { "Desktop menu", "Right-click an empty spot on the desktop: Refresh, Wallpaper, Picture wallpaper, Colours, Layout, Settings and Unhide apps." },
    },
    changed = {
      { "Taskbar buttons", "Clicking the app you're already in minimises it, like Windows." },
      { "Images buttons", "Smooth and Colours show when no picture is picked; click an empty spot to un-pick one. A picked PNG gets a Wallpaper button." },
    },
    removed = {},
  },
  {
    version = "1.4.0",
    summary = "HollowOS now looks like Windows: a taskbar with a Start button along the bottom, a Start menu that opens upwards, desktop icons down the left, and pop-ups in the bottom-right corner.",
    added = {
      { "Taskbar", "The bar moved to the bottom of the screen, like Windows: Start on the left, a button for each open app (click it to switch, x to close it), and the alert badge and clock on the right." },
      { "Start menu", "Start opens a menu upwards from the taskbar, with your name at the top. Type to search it, and press Enter to open the first match. Desktop, Lock, Restart and Shut down are on the right." },
      { "Pop-up notifications", "Alerts appear as a box in the bottom-right corner, above the taskbar, instead of in the bar. Click the box to open Alerts, or its x to close it." },
      { "Layout setting", "Settings > Layout switches between Windows (the new default) and Classic (the Hollow bar at the top). It changes straight away, without a restart." },
    },
    changed = {
      { "Desktop icons", "In the Windows layout, icons run down the left in columns, like a Windows desktop." },
      { "Quick panel", "Clicking the clock opens the quick panel upwards from the taskbar." },
    },
    removed = {},
  },
  {
    version = "1.3.0",
    summary = "A new desktop layout: live status chips along the bottom, a quick panel on the clock, and a desktop you can arrange yourself.",
    added = {
      { "Status chips", "The bottom of the desktop shows what's connected at a glance: LOCKDOWN, the Stargate (idle, dialing, open, incoming), power %, storage (OK or how many items are low), the colony (or RAID) and running timers. They update every second; click one to open its app." },
      { "Quick panel", "Click the clock: sounds on or off, Quiet mode, the accent colour, Alerts, Settings, Lock, Restart and Shut down, all in one place." },
      { "Quiet mode", "Alerts still go in the list (and the badge still counts them), but they don't pop up over the bar or chime." },
      { "Arrange the desktop", "Right-click an app's tile to open it, move it left or right, move it to the front, or hide it. Hidden apps stay in the Hollow menu, and the menu gets an Unhide entry to bring them back." },
    },
    changed = {
      { "Desktop bottom row", "The page arrows and your name moved to the right, to make room for the status chips." },
      { "Clock", "Clicking the clock while a pop-up is showing closes the pop-up and opens the quick panel." },
    },
    removed = {
      { "Signed in as", "The bottom row shows just your name now." },
    },
  },
  {
    version = "1.2.2",
    summary = "Hollywood stops flashing on monitors.",
    added = {},
    changed = {
      { "Hollywood flashing", "Hollywood no longer flashes. When it rearranged its panes or a pane switched to something new, the pane sat blank for a moment before filling in. New panes now appear already full." },
    },
    removed = {},
  },
  {
    version = "1.2.1",
    summary = "No more flickering screens.",
    added = {},
    changed = {
      { "Screen flicker", "The screen no longer flickers. Everything is drawn off-screen first and shown in one go, so you never see an app half-way through redrawing (blank for a moment, then filled in)." },
    },
    removed = {},
  },
  {
    version = "1.2.0",
    summary = "Hollywood: movie-style hacker technobabble for your screens, like the hollywood program for Linux terminals.",
    added = {
      { "Hollywood", "Split panes of busy nonsense on a black terminal: scrolling code (HollowOS's own), hex dumps, htop, the Matrix, a system log, a network graph, a file tree and a radar. Panes swap what they show every few seconds and the whole layout rearranges itself, with a byobu-style status bar. Tap or press a key to shuffle it." },
      { "On monitors", "Monitors > An app... > Hollywood fills a big monitor with more panes." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.1.1",
    summary = "Better-looking pictures in Images: smoother gradients, better colours, and all 16 colours on the computer too.",
    added = {
      { "Smooth (dithering)", "Mixes neighbouring colours in tiny patterns so skies, shading and photos look smooth instead of striped. Auto turns it on for photos and off for drawings and pixel art; the Smooth button sets it on or off yourself." },
      { "Colours button", "Colours: 16 gives the picture every colour (the top bar changes colour while you look); Colours: 12 keeps the top bar's own colours." },
    },
    changed = {
      { "Colour picking", "Each picture's 16 colours are fine-tuned to match it more closely." },
      { "Default", "Pictures now use all 16 colours on the computer by default." },
    },
    removed = {},
  },
  {
    version = "1.1.0",
    summary = "Images on the pocket, plus every fix from HollowOS 1.21.0.",
    added = {
      { "Images", "Import pictures (drag a PNG onto the screen, or paste a picture's web address) and view them in colour." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.0.0",
    summary = "HollowOS for the Advanced Ender Pocket Computer: your whole base in your pocket.",
    added = {
      { "Base", "Opens when the pocket starts. Connects to your main HollowOS computer with its display code and shows any of its boards (overview, Stargate, security, power, storage, colony, world...) or any of its apps, live. Tap to use them, from any distance or dimension." },
      { "Alerts", "Alerts from your base computers pop up on the pocket (set the same share code in Alerts > Share), with a chime or alarm if it has a speaker." },
      { "Turtles", "See and drive every turtle running HollowOS with your share code." },
      { "Map and Chat", "The map with GPS and your base's beacons, and chat with your other HollowOS computers." },
      { "Pocket tools", "To-do, Notes, Timers, Calculator, Files and Terminal." },
      { "Updates", "Updates itself from the HollowOS-Pocket repo." },
    },
    changed = {},
    removed = {},
  },
}
