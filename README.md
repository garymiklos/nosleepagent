![NoSleepAgent on macOS. Lid closed. Agents running. The menu shows recent agent activity, live sleep status and manual controls.](docs/nosleepagent.png)

<p align="center">
  <strong>Keep your Mac awake while Claude Code or Codex works. Let it sleep when the work goes quiet.</strong>
</p>
<p align="center">
  <a href="#install"><strong>Install</strong></a> &nbsp;·&nbsp;
  <a href="#run-overnight">Run overnight</a> &nbsp;·&nbsp;
  <a href="docs/menu.png">View the menu</a> &nbsp;·&nbsp;
  <a href="#how-it-works">How it works</a> &nbsp;·&nbsp;
  <a href="LICENSE">MIT license</a>
</p>

Start a refactor, close the lid, and come back to the results. **NoSleepAgent** lives in the macOS menu bar. It watches for prompts and tool calls, keeps the Mac awake, then restores normal sleep after ten quiet minutes.

Running a long build that might go silent? Pick **Keep Awake** for the night or leave it on until you switch it off. Manual controls work with any agent, script, or terminal job.

## Install

On a Mac with the Xcode Command Line Tools installed, run these commands in Terminal.

```bash
git clone https://github.com/garymiklos/nosleepagent.git
cd nosleepagent
./install.sh
```

The installer builds the menu bar app and asks for administrator access to install the sleep daemon. You'll see a bolt or moon in your menu bar.

- **Claude Code** — Restart open sessions to load the activity hooks and the `/nosleep` command.
- **Codex** — Run `/hooks` and review the new hooks before trusting them.

## Run overnight

1. **Plug in your Mac** and leave it on a hard, ventilated surface.
2. **Click the menu bar icon** and choose **Keep Awake For → 8 Hours**. Choose **Keep Awake** for a run with no time limit.
3. **Wait for “System sleep disabled”** before closing the lid. The display can turn off while the job runs.

A timer returns to **Automatic**. If your agent is still calling tools when the timer ends, the Mac stays awake. Choose **Pause** if you want to allow sleep immediately.

> Keep Awake also works on battery and can drain it. Pause allows normal sleep without stopping your agents. Switch to Pause before putting your Mac in a bag.

## Pick a mode

| Menu choice | Best for | Terminal |
| --- | --- | --- |
| **Automatic** | Everyday sessions with regular agent activity | `./ctl.sh auto` |
| **Keep Awake** | Long or silent jobs with no fixed end time | `./ctl.sh awake` |
| **Keep Awake For** | An overnight build or test suite | `./ctl.sh awake 8h` |
| **Pause** | Letting macOS sleep even if agents are active | `./ctl.sh pause` |
| **Pause For** | Taking a break and resuming automatically | `./ctl.sh pause 30m` |

Check the current mode and the actual macOS setting with `./ctl.sh status`. In Claude Code, use the same commands with `/nosleep`, for example `/nosleep awake 2h`.

The menu offers timers from 15 minutes to 24 hours. Terminal commands accept seconds, minutes, hours, or days (`90s`, `45m`, `2h`, `1d`). A new choice replaces the previous timer. Modes and deadlines survive restarts. A pause timer won't wake a sleeping Mac.

## How it works

**Local by design.** Claude Code and Codex hooks update a timestamp in `~/.nosleepagent/activity` on prompts and tool calls. NoSleepAgent doesn't collect prompts, source code, or tool output. It needs no account or network connection.

**Live status.** A system daemon checks for mode changes every two seconds and reconciles the system-wide `pmset` setting every 30 seconds. The menu reads that setting directly. A bolt means sleep is disabled. A moon or pause icon means sleep is allowed. A clock marks a pending change.

**One limit worth knowing.** Automatic sees tool activity. A single command running silently for more than ten minutes can outlast the activity window. Choose Keep Awake before starting that job.

<details>
<summary><strong>Setup, upgrades, and troubleshooting</strong></summary>

The installer uses Swift and Python 3. It backs up existing hook files before modifying `~/.claude/settings.json` or `~/.codex/hooks.json`. The daemon runs from a root-owned copy in `/Library/Application Support/NoSleepAgent`. Keep the checkout in place for the menu and CLI.

- **Upgrade** — Run `git pull --ff-only` and `./install.sh` from the checkout. Your selected mode is preserved. The original `on` and `off` commands still select Automatic and Pause.
- **Missing menu icon** — Run `./ctl.sh menu`. Quitting the menu leaves the daemon running.
- **A change hasn’t applied** — Check `./ctl.sh status` and `/Library/Application Support/NoSleepAgent/nosleep.log`. Other apps may still prevent idle sleep while NoSleepAgent is paused.
- **Test** — Run `./tests/modes.sh` on macOS. It uses a simulated power setting and an isolated home directory.
- **Uninstall** — Run `./uninstall.sh`. This removes both services and restores normal sleep. Activity hooks and local state are left in place.

</details>
