# Nyan Slime

A cute desktop pet slime that lives on your macOS screen. It crawls along screen edges, hunts your cursor, and reacts to the world around it.

<img src="screenshot.png" alt="Nyan Slime Screenshot" width="400"/>

## What It Does

- **Crawls along screen edges** — floor, walls, ceiling — chasing your cursor
- **Hunts the cursor** — climbs up walls to get above it, then pounces
- **Grabs the cursor** — catches it mid-air and hangs on for a few seconds
- **Has stamina** — gets tired from moving, recovers when touching the cursor
- **Changes color** — blue (healthy) → green → orange → red (exhausted)
- **Falls asleep** — when stamina runs out, hover cursor over it to wake up
- **Reacts emotionally** — happy, sad, excited, sleepy, surprised faces
- **Squash & stretch** — physically deforms on landing and jumping

## Install

### Build from Source

```bash
git clone https://github.com/alexrett/slime-1.0.git
cd slime-1.0
swift build -c release --arch arm64 --arch x86_64
```

### Run

```bash
swift run
```

Or build the app bundle:

```bash
./build.sh app
open NyanSlime.app
```

## How It Works

The slime lives in a fullscreen transparent window. It has its own physics simulation with gravity, surface attachment, and collision detection. The slime can only travel along the 4 edges of the screen — it crawls to the nearest wall, climbs up, and pounces toward the cursor when it's high enough.

**Stamina system:**
- Moving drains stamina (10% per 20% of screen perimeter traveled)
- Falls drain stamina proportional to impact speed
- Grabbing the cursor restores 10%/sec
- Hovering cursor over the slime restores 2%/sec
- Below 10% stamina: slime falls asleep, hover cursor to wake it

## Requirements

- macOS 13.0 (Ventura) or later
- Works on both Apple Silicon and Intel Macs

## License

MIT
