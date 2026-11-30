<p align="center">
  <img src="docs/assets/icon.png" width="128" height="128" alt="Orbi icon">
</p>

<h1 align="center">Orbi</h1>

<p align="center">
  <b>The menu bar companion for people who work with AI agents.</b>
</p>

<p align="center">
  Hand Claude Code a task and switch away: when it needs permission or finishes, a bubble drops from the menu bar
  so you can approve or send the next instruction without going back to the terminal.
  The menu bar orbit shows when an agent is working and when it's your turn, and the panel keeps a log of everything your agent did today.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-black">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-orange">
  <img alt="MCP" src="https://img.shields.io/badge/MCP-ready-8A2BE2">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue">
  <a href="https://m8ven.ai/mcp/clerancebae-orbi-1ybv1e?s=readme"><img alt="M8ven Score" src="https://m8ven.ai/badge/mcp/clerancebae-orbi-1ybv1e?v=045bc6b5ec4524a89d2c0b7ac504a11f"></a>
</p>

<table>
  <tr>
    <td rowspan="2" valign="top"><img src="docs/assets/panel.png" width="340" alt="Orbi panel: the Agents list with running sessions and today's summary, today's tasks, water and read later"></td>
    <td valign="top"><img src="docs/assets/permission.png" width="300" alt="Permission bubble: Claude wants to use Bash, git push origin main, with Allow, Deny and Terminal buttons"></td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/assets/reply.png" width="300" alt="Reply bubble: Claude finished, shows its last message, a reply field and one-tap replies (the step Claude suggests first)"></td>
  </tr>
</table>

## Why

Working with agents means a lot of waiting and a lot of window switching. You start a run, switch to something else, and either keep checking the terminal or forget about it for 20 minutes. Orbi sits in the menu bar and fixes both:

1. **It tells you when the agent is done**, so you can stop watching the terminal.
2. **It fills the wait with what matters**: your next task, a glass of water, that article you saved.
3. **Your agent can see your day too.** Ask it to plan your tasks, log water or tell you what you read this week. Orbi speaks MCP.

## Features

### For your AI agents
- **Approve from the menu bar.** When Claude Code asks "may I run this?", a bubble shows the exact command with **Allow / Deny**, plus **Always** when Claude offers a "don't ask again" rule. No more switching windows to press Enter.
- **Reply from the menu bar, in any terminal.** When a long turn ends, the bubble shows what Claude said. Type your next instruction right there (or hit **Continue**) and Claude picks it up. It works with Terminal, iTerm2, VS Code, Cursor and more, no tmux needed, because it uses Claude Code's own hooks.
- **The orbit is the status.** Orbi's menu bar icon is a little orbit: **dashed** while an agent works, **blue** when it's your turn (Claude finished or asks you something), faint otherwise. Blue stays until you answer, start the next prompt or open Orbi, so you never miss a finished turn. Colour-blind safe: shape plus one colour.
- **Jump back in one click.** Every bubble and Agents row has a ↗ button that brings the agent's terminal or IDE to the front (Terminal, iTerm2, VS Code, Cursor, Ghostty, …).
- **Quick replies.** No time to type? The bubble offers one-tap answers: **Yes / No** (or **1 / 2 / 3** when Claude lists options) when it ends with a question, plus your own presets (Settings → AI agents). If Claude spells out a reply (*say “push it”*), that one comes first. The buttons are in Orbi's language (Settings → General → Language: English or Türkçe); Claude understands either.
- **Queue the next message.** While Claude works, type your next instruction on its row in the panel. It's sent the moment the turn ends, so you don't have to wait for it.
- **Keyboard shortcuts.** While a bubble is open: **⌥⌘Y** allows, **⌥⌘N** denies, **⌥⌘R** jumps into the reply field. They work from any app, and the keys are only taken while a bubble is open.
- **Plan limit warnings that plan for you.** A bubble when your Claude 5-hour or weekly limit passes 80% and 95%, with the reset time and your shortest tasks that don't need Claude, one tap to start.
- **Use the wait.** When an agent turn runs for a couple of minutes and you're not on a task, Orbi suggests a short one from your list. **Start** it, or **Give to Claude**: when the turn ends, Claude hands it to a subagent and reports back. Any task's right-click menu has **Give to Claude** too.
- **Standup in one click.** **Report** next to the daily summary copies today as a note: agent time and the gist of the last turn per project, tasks done, what's next.
- **Codex and OpenCode.** One-click connect for running and finished turns, next to Claude Code and Gemini CLI.
- **Daily summary.** "Today: 2h 10m across 3 projects · 14 turns · 12 approved · 3 replies", at the top of the Agents list and in `get_status`.
- **See what your agent did.** The **Agents** list at the top of Orbi's panel keeps every finished turn (with Claude's last message), every permission request (with your answer) and your replies. Click a row to read it in full, or ask your agent "what did you do today?" over MCP.
- **"Agent finished" bubble.** A small bubble under the menu bar icon when Claude Code, Gemini CLI, Codex or OpenCode finishes a turn longer than a minute: *"Claude finished ✓ · my-project · 7 min"*. Short replies stay quiet.
- **MCP server.** Claude (Desktop and Code), Gemini CLI, Cursor, VS Code and any other MCP client can read your day and act on it: "plan my day: API docs 45m, review PR 20m", "start the next task", "save this link for later".
- **Pings without hooks too.** In clients that have no hooks (Claude Desktop, VS Code…), the MCP server tells the agent to call `notify` when it finishes real work or needs you, so you get the same bubble without asking. Quick chat replies stay quiet. Hook-based clients (Claude Code, Codex…) don't get this rule, so there are never two bubbles.
- **Zero-setup server.** One Python file, standard library only, runs on the macOS system Python. It starts only when the agent needs it.

### For you, while the agent works
- **Tasks with a timer.** One active task with a countdown in the menu bar. The clock pauses while the Mac sleeps or the screen is locked. Type `Write report 25m` to set an estimate. Tasks can be planned for later days. Add `#api` to link a task to a project: when an agent starts working in that folder and nothing else is running, the task starts by itself.
- **Tasks don't pile up.** When you open your Mac (and every 5 h during work) a bubble lists the tasks you haven't started: start, move to tomorrow or delete each one right there. If today's estimates don't fit in the rest of the workday, Orbi says so ("Planned 9h 35m, only 4h left") and **Fit to today** moves the overflow to tomorrow, with Undo. Or ask Claude to "plan my day": it sees the time left and moves what can wait.
- **Focus.** Optional: while a task runs, water and read-later reminders wait until it's paused or done. Agent bubbles still come through.
- **This week.** "This week: 9h agents · 23 tasks · 6 read · 31 glasses" at the bottom of the panel and in `get_status`.
- **Water and breaks.** Quiet reminders toward a daily goal. They skip calendar meetings.
- **Read later.** Save a link, close the tab, and get one gentle nudge a day to actually read it. Finished items are kept, so you can look back at what you read.
- **Scriptable.** Everything is reachable through `orbi://` URLs (Shortcuts, shell scripts, CI). The current state is written to a `status.json` file.

Only want the agent part? **Settings → Panel** hides Water and Read later (and their reminders).

**Private by design:** a sandboxed SwiftUI + SwiftData app with no network access, no accounts and no analytics. It uses almost nothing while idle.

## Install

Requirements: macOS 14+, Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
git clone https://github.com/clerancebae/orbi.git
cd orbi
# Use your own signing team and bundle prefix:
#   edit DEVELOPMENT_TEAM and bundleIdPrefix / com.berke.* in project.yml
scripts/install.sh   # Release build → /Applications/Orbi.app → launch
```

## Connect your AI agent

Open Orbi's **Settings → AI agents** and click **Connect** next to Claude Code (or Gemini CLI, Codex CLI, OpenCode: these show up once installed). Orbi adds its hooks to the agent's `settings.json` (Codex: `~/.codex/hooks.json` plus `codex_hooks = true` in `config.toml`; OpenCode: a small plugin in `~/.config/opencode/plugins/`); your own hooks and settings stay as they are, and a backup is kept as `settings.json.orbi-backup`. **Disconnect** removes only Orbi's entries. The scripts ship inside Orbi.app, so there's nothing else to download.

To let your agent see your day (MCP), use the **Copy Claude Code command** button in the same section, or **Copy JSON** for Claude Desktop, Cursor, VS Code and other MCP clients. Tools: `get_status`, `add_tasks`, `start_next_task`, `complete_active_task`, `move_tasks_to_tomorrow`, `split_task`, `fit_today`, `log_water`, `undo_water`, `save_for_later`, `open_next_reading`, `notify`.

Manual setup and details for every hook event are in [mcp/README.md](mcp/README.md).

## URL scheme

```sh
open -g "orbi://task/add?title=Review+PR&min=30&date=tomorrow"
open -g "orbi://task/add?title=Fix+login&project=api"   # starts when an agent works in ./api
open -g "orbi://task/start-next"
open -g "orbi://water/add"
open -g "orbi://reading/save?url=https%3A%2F%2Fexample.com"
open -g "orbi://notify?title=Build+done&message=All+green"
```

The full list is in [docs/DECISIONS.md](docs/DECISIONS.md).

## Development

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for build, test and debugging notes, and [docs/DECISIONS.md](docs/DECISIONS.md) for why things are the way they are. The app icon is drawn in code: `swift scripts/make_icon.swift icon.png`.

## License

[MIT](LICENSE)
