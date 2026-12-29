<img src="docs/demo.gif" width="100%" alt="The panel on a macOS desktop in each of its five themes in turn, with lamps grouped and labelled by place: one turns amber and pulses when its Claude needs you, others glow blue while busy, and an offline place shows a dash until it reconnects">

# Claude Tmux Lights

A floating macOS panel with one lamp per Claude Code session running in tmux.

| Lamp | Meaning |
| --- | --- |
| Amber, pulsing | Waiting for you |
| Blue | Busy |
| Blue ring | Only a background shell command is running |
| Dark | Idle |
| Dashed ring | Unknown status |
| Dimmed `–` | Place not connected (see [Troubleshooting](#troubleshooting)) |
| Tiny dot | All places connected, no Claudes running |

The number on a lamp is the tmux window index. Thin lines separate tmux sessions and places. A window with several Claudes in split panes shows the one that most needs you.

Pick a look in Settings: Default, Glass, Jewel, Traffic Light, Frosted or Fishbowl.

## The Fishbowl

Each bowl has its own goldfish, and you can play with it.

| You | The bowl |
| --- | --- |
| Move the pointer nearby | The fish swims over to watch |
| Click the water | A knock on the glass: the fish darts to the far side |
| Click the open top | Food drops in and the fish comes up to eat it |
| Run the pointer along the surface | Waves |
| Drag the panel | The water sloshes. Drag hard and some spills; shake it and the fish gets dizzy |

The fish also shows what its Claude is doing. It swims laps while busy, waits near the top and leaps out of the water when it needs you, rests near the bottom when idle, and is fed after a job of five seconds or more. With Reduce Motion on, the bowls hold still.

## Requirements

- macOS 15 or newer, and Xcode or the command line tools with Swift 6 to build.
- `python3` and `tmux` on the machine where tmux runs.
- For a remote machine, passwordless SSH key login.

## Install

The app is built from source and only ad-hoc signed.

```sh
git clone https://github.com/zion-off/claude-tmux-lights.git
cd claude-tmux-lights
./scripts/bundle.sh
open build/ClaudeTmuxLights.app
```

Claudes in tmux on this Mac show up immediately. The app has no Dock icon. Right-click the panel for Settings and Quit.

## Places

Add places in Settings under Places with Add Place…, and change or remove one with its Details… button. A place is shown only while its switch is on. With more than one place, the right-click menu has a Show submenu to toggle them.

- **This Mac** is there by default. The app runs the backend itself and stops it on quit.
- **Another computer (SSH)** takes an SSH host or `user@host`. The app pipes the backend script to `python3` over SSH, so nothing is installed on the other machine, which needs `python3` and `tmux`. SSH runs with `BatchMode=yes`, so a password prompt fails.
- **A running service** takes `host:port` of a backend you run with `python3 server/claude_traffic.py serve`. It listens on `127.0.0.1:47500` (`--port` to change), so reach it remotely with a port forward. `serve` also sets the tmux window options `@claude_status` and `@claude_color` for use in your status line.

## Settings

Settings has a sidebar with four sections. General has Open at login and Keep the panel above other windows (on by default, and it covers fullscreen apps). Appearance has the theme, Stack the lamps vertically, Show a background behind the lamps (off by default), and options to label each group with its place name and tmux session name. Alerts has the waiting and finish flashes. Places is described above. For Open at login, keep the app in Applications so macOS can find it. Reset everything, including the panel position, with `defaults delete dev.local.ClaudeTmuxLights`.

## Troubleshooting

A place that drops shows a dimmed `–` and reconnects by itself every 3 seconds. Hover a lamp to see its place.

- **This Mac never connects.** The app runs `/usr/bin/python3` and looks for tmux on `PATH` plus `/opt/homebrew/bin`, `/usr/local/bin` and `/opt/local/bin`.
- **SSH never connects.** Check `ssh -o BatchMode=yes <host> 'python3 --version && tmux -V'`.
- **A Claude is missing.** It must run inside tmux and have a file in `~/.claude/sessions`.
- **One lone `–` whose hover text is "No place is turned on".** Tick a place under Places.

## How it works

`server/claude_traffic.py` reads `~/.claude/sessions`, maps each Claude to its tmux window, checks once a second, and prints a JSON line when something changes. The app holds one connection per place and reads those lines:

```json
{"v": 1, "claudes": [{"id": "@4", "group": "work", "label": "1", "status": "waiting"}]}
```

`group` is the tmux session, `label` is the lamp text, and `status` is `busy`, `waiting`, `shell` (Claude has stopped and only a background shell command is running) or `idle`. Any TCP port serving such lines works as **A running service**.

## Limitations

- It depends on the files in `~/.claude/sessions`, which are not a documented Claude Code interface and may change.

## For developers

```
Sources/ClaudeTmuxLights/   the app (SwiftUI and AppKit)
server/claude_traffic.py    the backend, bundled into the app
scripts/bundle.sh           builds build/ClaudeTmuxLights.app
tools/make-icon.sh          regenerates the app icon
tools/make-showcase.sh      renders a video of every theme, or docs/demo.gif with --readme
tools/fake_server.py        replays scripted states for UI testing
```

`python3 tools/fake_server.py 47599 5` serves a test sequence. Add it as **A running service** at `127.0.0.1:47599`.
