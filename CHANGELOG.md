# HollowOS Pocket changelog

The same changelog is in HollowOS Pocket itself: open **Changes** (What's New). It also
opens by itself the first time a computer starts after an update.

The in-game version is `hollow/lib/changelog.lua`; add each release there (newest first) and this
file is regenerated from it by `build.py`.

## 1.3.0

### Summary

A new desktop layout: live status chips along the bottom, a quick panel on the clock, and a desktop you can arrange yourself.

### Added

- **Status chips**
  - The bottom of the desktop shows what's connected at a glance: LOCKDOWN, the Stargate (idle, dialing, open, incoming), power %, storage (OK or how many items are low), the colony (or RAID) and running timers. They update every second; click one to open its app.
- **Quick panel**
  - Click the clock: sounds on or off, Quiet mode, the accent colour, Alerts, Settings, Lock, Restart and Shut down, all in one place.
- **Quiet mode**
  - Alerts still go in the list (and the badge still counts them), but they don't pop up over the bar or chime.
- **Arrange the desktop**
  - Right-click an app's tile to open it, move it left or right, move it to the front, or hide it. Hidden apps stay in the Hollow menu, and the menu gets an Unhide entry to bring them back.

### Changed

- **Desktop bottom row**
  - The page arrows and your name moved to the right, to make room for the status chips.
- **Clock**
  - Clicking the clock while a pop-up is showing closes the pop-up and opens the quick panel.

### Removed

- **Signed in as**
  - The bottom row shows just your name now.

## 1.2.2

### Summary

Hollywood stops flashing on monitors.

### Added

- Nothing.

### Changed

- **Hollywood flashing**
  - Hollywood no longer flashes. When it rearranged its panes or a pane switched to something new, the pane sat blank for a moment before filling in. New panes now appear already full.

### Removed

- Nothing.

## 1.2.1

### Summary

No more flickering screens.

### Added

- Nothing.

### Changed

- **Screen flicker**
  - The screen no longer flickers. Everything is drawn off-screen first and shown in one go, so you never see an app half-way through redrawing (blank for a moment, then filled in).

### Removed

- Nothing.

## 1.2.0

### Summary

Hollywood: movie-style hacker technobabble for your screens, like the hollywood program for Linux terminals.

### Added

- **Hollywood**
  - Split panes of busy nonsense on a black terminal: scrolling code (HollowOS's own), hex dumps, htop, the Matrix, a system log, a network graph, a file tree and a radar. Panes swap what they show every few seconds and the whole layout rearranges itself, with a byobu-style status bar. Tap or press a key to shuffle it.
- **On monitors**
  - Monitors > An app... > Hollywood fills a big monitor with more panes.

### Changed

- Nothing.

### Removed

- Nothing.

## 1.1.1

### Summary

Better-looking pictures in Images: smoother gradients, better colours, and all 16 colours on the computer too.

### Added

- **Smooth (dithering)**
  - Mixes neighbouring colours in tiny patterns so skies, shading and photos look smooth instead of striped. Auto turns it on for photos and off for drawings and pixel art; the Smooth button sets it on or off yourself.
- **Colours button**
  - Colours: 16 gives the picture every colour (the top bar changes colour while you look); Colours: 12 keeps the top bar's own colours.

### Changed

- **Colour picking**
  - Each picture's 16 colours are fine-tuned to match it more closely.
- **Default**
  - Pictures now use all 16 colours on the computer by default.

### Removed

- Nothing.

## 1.1.0

### Summary

Images on the pocket, plus every fix from HollowOS 1.21.0.

### Added

- **Images**
  - Import pictures (drag a PNG onto the screen, or paste a picture's web address) and view them in colour.

### Changed

- Nothing.

### Removed

- Nothing.

## 1.0.0

### Summary

HollowOS for the Advanced Ender Pocket Computer: your whole base in your pocket.

### Added

- **Base**
  - Opens when the pocket starts. Connects to your main HollowOS computer with its display code and shows any of its boards (overview, Stargate, security, power, storage, colony, world...) or any of its apps, live. Tap to use them, from any distance or dimension.
- **Alerts**
  - Alerts from your base computers pop up on the pocket (set the same share code in Alerts > Share), with a chime or alarm if it has a speaker.
- **Turtles**
  - See and drive every turtle running HollowOS with your share code.
- **Map and Chat**
  - The map with GPS and your base's beacons, and chat with your other HollowOS computers.
- **Pocket tools**
  - To-do, Notes, Timers, Calculator, Files and Terminal.
- **Updates**
  - Updates itself from the HollowOS-Pocket repo.

### Changed

- Nothing.

### Removed

- Nothing.
