# HollowOS Pocket

**Your whole base in your pocket.** HollowOS Pocket is HollowOS made for the **Advanced Ender
Pocket Computer** in CC: Tweaked (Minecraft 1.20.1), by Darkmoon Hollow Development.

![Base on a pocket computer](docs/preview-pocket.png)

## Install

You need an **Advanced Pocket Computer** crafted with an **ender modem** (the Advanced Ender Pocket
Computer). A wireless modem also works, at short range. Hold it, right-click, and type:

```
wget run https://raw.githubusercontent.com/Darkmoon-Hollow-Development/HollowOS-Pocket/main/installer.lua
```

It updates itself from this repo after that.

## Connect to your base

Your main computer runs [HollowOS](https://github.com/Darkmoon-Hollow-Development/HollowOS).

1. **On the main computer:** give it a wireless or ender modem, then **Monitors > Set display
   code**.
2. **On the pocket:** **Base** opens when it starts. Enter the same code. It finds your main
   computer (and asks which one if you have several).
3. Tap the **top-right** of the pocket screen to choose what to show: any board (Base overview,
   Stargate, Security, Power, Storage, Colony, World...) or **any app** on the main computer. Tap
   the picture to use it. Tap the **top-left** to change the code or the computer.

Ender modems reach any distance and other dimensions, as long as the main computer's chunk is
loaded.

## What's on it

| App | What it does |
|---|---|
| Base | Everything on your main computer: its boards and its apps, live, by touch. |
| Alerts | Alerts from your base computers. Set the same share code in **Alerts > Share** here and on them (and turn on *Send* there). A speaker upgrade adds a chime or alarm. |
| Turtles | See and drive every turtle running HollowOS with your share code. |
| Map | Your position (with GPS) and your base's beacons. |
| Chat | Chat with your other HollowOS computers. |
| To-do, Notes, Timers, Calc | Pocket tools. |
| Files, Terminal | The usual. |
| Changes | What's new in each version. |
| Settings | Password, accounts, auto-lock, updates. |

## Built from HollowOS

This repo is generated from the HollowOS repo (`pocket/make_pocket.py`), so the pocket gets the same
fixes. Changes go into HollowOS; see [CHANGELOG.md](CHANGELOG.md) for the pocket's own versions.
