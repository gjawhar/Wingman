# Mac setup for the firmware simulator (for tomorrow)

One time, about 10 minutes. After this, QA can run the simulator on the Mac through a Remote Control session
(only when Gihad says go), and Gihad can run it himself with one command.

## 1. Check Node (1 minute)

Open Terminal and run `node --version`. Version 18 or newer is fine. If it says "command not found":
install the LTS version from https://nodejs.org (the macOS installer), then open a new Terminal window.

## 2. Get FrSky's tools (2 minutes)

```
cd ~/Developer
git clone https://github.com/FrSkyRC/ethos-tools.git
```

## 3. First run (5 minutes, most of it the download)

```
cd ~/Developer/FlightCount
git fetch origin && git checkout claude/project-thread-3fdygo
qa/sim/run_sim.sh ~/Developer/ethos-tools X20RS
```

The first run downloads the X20RS simulator from FrSky's release page into `~/Library/Caches/ethos-tools`.
Screenshots and the log land in `qa-sim-out/X20RS/` (not committed). `summary.txt` there says what happened.

## 4. Optional: FrSky's Claude Code plugin

In a Claude Code session on the Mac: `/plugin marketplace add FrSkyRC/ethos-tools`, then
`/plugin install ethos@ethos-tools`. Claude can then open any radio's simulator, take screenshots and press keys.

## What stays on the Mac

- A copy of the radio's `scripts/FlightCountData` for the upgrade test (QA copies it into a simulator folder,
  never onto the radio and never into git).
- The SD logs in `FlightCount/harness/logs/` for the Skywing replay (already git-ignored).

## Not tonight

No Remote Control session tonight (Gihad, 2026-12-21). This page is ready for when he says go.
