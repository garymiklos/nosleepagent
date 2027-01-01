![NoSleepAgent on macOS. Lid closed. Agents running. The menu shows Keep Awake enabled until changed.](docs/nosleepagent.png)

<p align="center">
  <strong>Keep your Mac awake while your agents work. Let it sleep when the work goes quiet.</strong>
</p>
<p align="center">
  <a href="#install"><strong>Install</strong></a> &nbsp;·&nbsp;
  <a href="#supported-apps">Supported apps</a> &nbsp;·&nbsp;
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

Already using NoSleepAgent? After updating the checkout or installing a new agent, run `python3 install-hooks.py` to refresh activity hooks without rebuilding or changing your sleep mode.

## Supported apps

**Automatic** follows local sessions that send activity to this Mac. Open a new session after installing the hooks.

| App | How to enable Automatic |
| --- | --- |
| [Claude Code](https://code.claude.com/docs/en/settings) · CLI and local Code sessions in Claude Desktop | Open a trusted workspace. Both read `~/.claude/settings.json`. |
| [Codex](https://developers.openai.com/codex/hooks/) · CLI and local desktop sessions | Review and trust the NoSleepAgent commands in `/hooks` or **Settings → Hooks** on desktop. |
| [Google Antigravity](https://antigravity.google/docs/hooks/?tab=cli) · `agy` | Check `/hooks` for `nosleepagent`. It runs before and after model calls and tool runs. |
| [Gemini CLI](https://geminicli.com/docs/hooks/) · `gemini` | Check `/hooks` for the prompt and tool hooks. This CLI uses a different config from `agy`. |

For regular Claude chat, Cowork, or a remote session, use **Keep Awake** if you need the Mac running. These sessions may never trigger a local Claude Code or Codex hook. Manual controls work across all apps.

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

**Local by design.** Agent hooks update a timestamp in `~/.nosleepagent/activity`. NoSleepAgent doesn't collect prompts, source code, or tool output. It needs no account or network connection.

**Live status.** A system daemon checks for mode changes every two seconds and reconciles the system-wide `pmset` setting every 30 seconds. The menu reads that setting directly. A bolt means sleep is disabled. A moon or pause icon means sleep is allowed. A clock marks a pending change.

**One limit worth knowing.** Automatic sees tool activity. A single command running silently for more than ten minutes can outlast the activity window. Choose Keep Awake before starting that job.

<details>
<summary><strong>Setup, upgrades, and troubleshooting</strong></summary>

The installer uses Swift and Python 3. It backs up existing files before modifying `~/.claude/settings.json`, `~/.codex/hooks.json`, and, for detected Google tools, `~/.gemini/config/hooks.json` (Antigravity) or `~/.gemini/settings.json` (Gemini CLI). The daemon runs from a root-owned copy in `/Library/Application Support/NoSleepAgent`. Keep the checkout in place for the menu and CLI.

- **Upgrade** — Run `git pull --ff-only` and `./install.sh` from the checkout. Your selected mode is preserved. The original `on` and `off` commands still select Automatic and Pause.
- **Missing menu icon** — Run `./ctl.sh menu`. Quitting the menu leaves the daemon running.
- **A change hasn’t applied** — Check `./ctl.sh status` and `/Library/Application Support/NoSleepAgent/nosleep.log`. Other apps may still prevent idle sleep while NoSleepAgent is paused.
- **Test** — Run `python3 tests/hooks.py` and `./tests/modes.sh` on macOS. Tests use isolated home directories and a simulated power setting.
- **Uninstall** — Run `./uninstall.sh`. This removes both services and restores normal sleep. Activity hooks and local state are left in place.

</details>
