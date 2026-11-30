#!/usr/bin/env python3
"""Orbi MCP server (stdio, Python standard library only).

Lets Claude Desktop / Claude Code read Orbi's state (status.json) and act on it through
the app's orbi:// URL scheme. Claude starts this process when it needs it; it uses no
resources otherwise. Runs on the macOS system Python (3.9), so no 3.10+ syntax.

Env:
  ORBI_STATUS_FILE   override status.json path (tests)
  ORBI_MCP_DRY_RUN=1 don't open URLs, just report them (tests)
"""
import json
import os
import subprocess
import sys
import time
from datetime import datetime, timezone
from urllib.parse import urlencode, quote

SERVER_NAME = "orbi"
SERVER_VERSION = "0.1.0"
SUPPORTED_PROTOCOLS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

# Outside the App Group container on purpose: macOS 15+ blocks other apps from reading it.
STATUS_FILE = os.environ.get(
    "ORBI_STATUS_FILE",
    os.path.expanduser("~/Library/Application Support/Orbi/status.json"),
)
DRY_RUN = os.environ.get("ORBI_MCP_DRY_RUN") == "1"


# ---------------------------------------------------------------- Orbi access

def read_status():
    try:
        with open(STATUS_FILE, "r", encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        raise ToolError("Orbi's status file was not found. Is Orbi installed and has it run once?")
    except (OSError, ValueError) as e:
        raise ToolError("Could not read Orbi's status: %s" % e)


def open_url(url):
    """Sends a orbi:// URL to the app in the background (-g: don't bring anything forward).
    Returns the status after the app has applied it (or None in dry-run)."""
    if DRY_RUN:
        return None
    before = status_stamp()
    result = subprocess.run(["/usr/bin/open", "-g", url], capture_output=True, text=True, timeout=10)
    if result.returncode != 0:
        raise ToolError("Could not reach Orbi: %s" % (result.stderr.strip() or "open failed"))
    # Wait briefly for Orbi to write the new status, so we can confirm the result.
    deadline = time.time() + 2.5
    while time.time() < deadline:
        time.sleep(0.15)
        if status_stamp() != before:
            break
    try:
        return read_status()
    except ToolError:
        return None


def status_stamp():
    try:
        return os.stat(STATUS_FILE).st_mtime_ns
    except OSError:
        return None


def orbi_url(route, **params):
    params = {k: v for k, v in params.items() if v is not None and v != ""}
    query = urlencode(params, quote_via=quote)
    return "orbi://%s%s" % (route, ("?" + query) if query else "")


class ToolError(Exception):
    pass


# ---------------------------------------------------------------- formatting

def minutes_text(m):
    if m is None:
        return ""
    sign = "-" if m < 0 else ""
    m = abs(int(m))
    if m < 60:
        return "%s%dm" % (sign, m)
    return "%s%dh %02dm" % (sign, m // 60, m % 60) if m % 60 else "%s%dh" % (sign, m // 60)


def age_text(iso):
    try:
        then = datetime.strptime(iso, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except (TypeError, ValueError):
        return ""
    seconds = (datetime.now(timezone.utc) - then).total_seconds()
    if seconds < 90:
        return "just now"
    if seconds < 3600:
        return "%d min ago" % (seconds // 60)
    if seconds < 86400:
        return "%d h ago" % (seconds // 3600)
    return "%d days ago" % (seconds // 86400)


def local_time(iso):
    try:
        then = datetime.strptime(iso, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except (TypeError, ValueError):
        return None
    return then.astimezone().strftime("%H:%M")


def parse_utc(iso):
    try:
        return datetime.strptime(iso, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except (TypeError, ValueError):
        return None


def workday_text(s, now=None):
    """'Workday: 4h left (until 18:00), 9h 35m of estimates still open: over by 5h 35m.'"""
    start, end = parse_utc(s.get("workStart")), parse_utc(s.get("workEnd"))
    planned = s.get("plannedMin")
    if not end or planned is None:
        return None
    now = now or datetime.now(timezone.utc)
    if now >= end:
        return "Workday: over for today (ended %s)." % end.astimezone().strftime("%H:%M")
    left = int((end - max(now, start or now)).total_seconds() // 60)
    text = "Workday: %s left (until %s), %s of estimates still open" % (
        minutes_text(left), end.astimezone().strftime("%H:%M"), minutes_text(planned))
    if planned > left:
        return text + ": over by %s." % minutes_text(planned - left)
    return text + "."


def summarize(s):
    lines = []
    if s.get("activeTask"):
        rem = s.get("remainingMin")
        if rem is None:
            timing = "%s elapsed, no estimate" % minutes_text(s.get("elapsedMin") or 0)
        elif rem >= 0:
            timing = "%s left" % minutes_text(rem)
        else:
            timing = "%s over the estimate" % minutes_text(-rem)
        lines.append("Active task: %s (%s)" % (s["activeTask"], timing))
    else:
        lines.append("Active task: none")

    tasks = s.get("tasks") or []
    done = [t for t in tasks if t.get("status") == "done"]
    lines.append("")
    lines.append("Today's tasks (%d done of %d):" % (len(done), len(tasks)))
    if not tasks:
        lines.append("  (none)")
    for t in tasks:
        mark = {"done": "[x]", "active": "[>]"}.get(t.get("status"), "[ ]")
        extra = []
        if t.get("estimateMin"):
            extra.append("est %s" % minutes_text(t["estimateMin"]))
        if t.get("spentMin"):
            extra.append("spent %s" % minutes_text(t["spentMin"]))
        if t.get("project"):
            extra.append("project %s" % t["project"])
        if t.get("agentMin"):
            extra.append("agent worked %s on it today" % minutes_text(t["agentMin"]))
        lines.append("  %s %s%s" % (mark, t.get("title", ""), (" (" + ", ".join(extra) + ")") if extra else ""))

    workday = workday_text(s)
    if workday:
        lines.append(workday)

    upcoming = s.get("upcoming") or []
    if upcoming:
        lines.append("")
        lines.append("Planned for later days:")
        for t in upcoming:
            est = (" (est %s)" % minutes_text(t["estimateMin"])) if t.get("estimateMin") else ""
            lines.append("  %s: %s%s" % (t.get("date", "?"), t.get("title", ""), est))

    lines.append("")
    water = "Water: %s/%s glasses" % (s.get("water", 0), s.get("waterGoal", 0))
    if s.get("waterReminderDue"):
        water += " (reminder waiting)"
    elif s.get("nextWaterReminder"):
        t = local_time(s["nextWaterReminder"])
        if t:
            water += ", next reminder %s" % t
    lines.append(water)
    if s.get("nextEvent"):
        lines.append("Next calendar event: %s" % s["nextEvent"])

    reading = s.get("reading") or []
    lines.append("")
    lines.append("Read later (%d waiting):" % len(reading))
    if not reading:
        lines.append("  (none)")
    for r in reading:
        flags = [age_text(r.get("savedAt"))]
        if r.get("opened"):
            flags.append("opened, not finished")
        if r.get("snoozed"):
            flags.append("snoozed")
        lines.append("  - %s <%s> (%s)" % (r.get("title", ""), r.get("url", ""), ", ".join(f for f in flags if f)))

    read = s.get("read") or []
    if read:
        lines.append("")
        lines.append("Recently read:")
        for r in read[:10]:
            lines.append("  - %s (%s)" % (r.get("title", ""), age_text(r.get("finishedAt"))))

    running = s.get("agentsRunning") or []
    today = s.get("agentsToday") or {}
    if running or today:
        lines.append("")
        for r in running:
            lines.append("Agent working now: %s%s (started %s)" % (
                r.get("agent", "Agent"), (" · " + r["project"]) if r.get("project") else "", age_text(r.get("since"))))
        if today:
            parts = ["%s turns" % today.get("turns", 0)]
            if today.get("seconds", 0) >= 60:
                parts.insert(0, minutes_text(today["seconds"] // 60) + " of agent work")
            if today.get("projects"):
                parts.append("projects: " + ", ".join(today["projects"]))
            if today.get("allowed") or today.get("denied"):
                parts.append("%d approved, %d denied from Orbi" % (today.get("allowed", 0), today.get("denied", 0)))
            if today.get("replies"):
                parts.append("%d replies from Orbi" % today["replies"])
            if (today.get("waitSeconds") or 0) >= 60:
                parts.append("waited %s for the user" % minutes_text(today["waitSeconds"] // 60))
            lines.append("Agents today: " + " · ".join(parts))

    week = s.get("week")
    if week:
        parts = []
        if week.get("agentSeconds", 0) >= 60:
            parts.append("%s of agent work (%d turns)" % (minutes_text(week["agentSeconds"] // 60), week.get("agentTurns", 0)))
        parts.append("%d tasks done" % week.get("tasksDone", 0))
        parts.append("%d read" % week.get("read", 0))
        parts.append("%d glasses of water" % week.get("water", 0))
        lines.append("")
        lines.append("This week (since %s): %s" % (week.get("since", "?"), ", ".join(parts)))

    agents = s.get("agents") or []
    if agents:
        lines.append("")
        lines.append("Recent AI agent activity (newest first):")
        for a in agents:
            parts = [a.get("title", "")]
            if a.get("subtitle"):
                parts.append(a["subtitle"])
            if a.get("outcome"):
                parts.append(a["outcome"])
            parts.append(age_text(a.get("date")) or "")
            line = "  - " + " · ".join(p for p in parts if p)
            if a.get("detail"):
                line += "\n      " + a["detail"].replace("\n", " ")[:200]
            if a.get("reply"):
                line += "\n      user replied: " + a["reply"]
            lines.append(line)

    lines.append("")
    lines.append("(Orbi status updated %s)" % (age_text(s.get("updatedAt")) or "unknown"))
    return "\n".join(lines)


# ---------------------------------------------------------------- tools

def tool_get_status(args):
    return summarize(read_status())


def validate_task(t):
    title = (t.get("title") or "").strip()
    if not title:
        raise ToolError("Each task needs a non-empty title.")
    minutes = t.get("minutes")
    if minutes is not None:
        try:
            minutes = int(minutes)
        except (TypeError, ValueError):
            raise ToolError("minutes must be a whole number (got %r)." % (minutes,))
        if not 1 <= minutes <= 1440:
            raise ToolError("minutes must be between 1 and 1440.")
    date = (t.get("date") or "").strip().lower() or None
    project = (t.get("project") or "").strip()[:120] or None
    return title, minutes, date, project


def tool_add_tasks(args):
    tasks = args.get("tasks")
    if not isinstance(tasks, list) or not tasks:
        raise ToolError("Provide a non-empty list of tasks.")
    if len(tasks) > 30:
        raise ToolError("At most 30 tasks at once.")
    validated = [validate_task(t if isinstance(t, dict) else {}) for t in tasks]
    urls = [orbi_url("task/add", title=title, min=minutes, date=date, project=project)
            for title, minutes, date, project in validated]
    status = None
    for url in urls:
        status = open_url(url)
    if DRY_RUN:
        return "Dry run, would open:\n" + "\n".join(urls)
    added = ", ".join(
        "%s%s%s" % (title, (" (%s)" % minutes_text(minutes)) if minutes else "", (" for %s" % date) if date else "")
        for title, minutes, date, _ in validated)
    return "Added: %s\n\n%s" % (added, summarize(status) if status else "")


def simple_action(route, done_text):
    def run(args):
        status = open_url(orbi_url(route))
        if DRY_RUN:
            return "Dry run, would open: " + orbi_url(route)
        return "%s\n\n%s" % (done_text, summarize(status) if status else "")
    return run


def tool_move_to_tomorrow(args):
    titles = args.get("titles")
    if not isinstance(titles, list) or not titles:
        raise ToolError("Provide a non-empty list of task titles.")
    if len(titles) > 30:
        raise ToolError("At most 30 tasks at once.")
    clean = [str(t).strip() for t in titles if str(t).strip()]
    if not clean:
        raise ToolError("Titles must not be empty.")
    before = read_status()
    today = {t.get("title", "").strip().lower() for t in (before.get("tasks") or []) if t.get("status") == "todo"}
    missing = [t for t in clean if t.lower() not in today]
    urls = [orbi_url("task/tomorrow", title=t) for t in clean if t.lower() in today]
    status = None
    for url in urls:
        status = open_url(url)
    if DRY_RUN:
        return "Dry run, would open:\n" + "\n".join(urls)
    text = "Moved to tomorrow: %s" % (", ".join(t for t in clean if t.lower() in today) or "nothing")
    if missing:
        text += "\nNot found among today's not-started tasks (use the exact title): %s" % ", ".join(missing)
    return "%s\n\n%s" % (text, summarize(status) if status else "")


def tool_split_task(args):
    title = str(args.get("title") or "").strip()
    if not title:
        raise ToolError("Provide the exact title of the task to split.")
    steps = args.get("steps")
    if not isinstance(steps, list) or not 2 <= len(steps) <= 12:
        raise ToolError("Provide 2 to 12 steps.")
    lines = []
    for step in steps:
        name, minutes, _, _ = validate_task(step if isinstance(step, dict) else {})
        name = " ".join(name.replace("|", "/").split())  # one line each, "|" separates the minutes
        lines.append("%s|%s" % (name, minutes) if minutes else name)
    before = read_status()
    todo = [t.get("title", "") for t in (before.get("tasks") or []) if t.get("status") == "todo"]
    if title.lower() not in {t.strip().lower() for t in todo}:
        raise ToolError("No not-started task of today is titled %r. Today's not-started tasks: %s"
                        % (title, ", ".join(todo) or "none"))
    url = orbi_url("task/split", title=title, steps="\n".join(lines))
    status = open_url(url)
    if DRY_RUN:
        return "Dry run, would open: " + url
    return "Split %r into %d steps.\n\n%s" % (title, len(lines), summarize(status) if status else "")


def tool_save_for_later(args):
    url = (args.get("url") or "").strip()
    if not (url.startswith("http://") or url.startswith("https://")):
        raise ToolError("url must start with http:// or https://")
    target = orbi_url("reading/save", url=url, title=(args.get("title") or "").strip() or None)
    status = open_url(target)
    if DRY_RUN:
        return "Dry run, would open: " + target
    return "Saved for later: %s\n\n%s" % (url, summarize(status) if status else "")


def tool_notify(args):
    title = (args.get("title") or "").strip()[:120]
    message = (args.get("message") or "").strip()[:240]
    if not title and not message:
        raise ToolError("title or message is required")
    target = orbi_url("notify", title=title or None, message=message or None)
    if DRY_RUN:
        return "Dry run, would open: " + target
    # No status change to wait for: the bubble isn't part of status.json.
    result = subprocess.run(["/usr/bin/open", "-g", target], capture_output=True, text=True, timeout=10)
    if result.returncode != 0:
        raise ToolError("Could not reach Orbi: %s" % (result.stderr.strip() or "open failed"))
    return "Showed an Orbi bubble: %s" % (title or message)


TASK_ITEM_SCHEMA = {
    "type": "object",
    "properties": {
        "title": {"type": "string", "description": "Task title, short."},
        "minutes": {"type": "integer", "minimum": 1, "maximum": 1440,
                    "description": "Optional time estimate in minutes."},
        "date": {"type": "string",
                 "description": "Optional day: 'today' (default), 'tomorrow', or YYYY-MM-DD. Past dates become today."},
        "project": {"type": "string",
                    "description": "Optional project folder name (e.g. 'api'). When an AI agent starts working in a "
                                   "folder with this name and no task is running, Orbi starts this task's timer."},
    },
    "required": ["title"],
    "additionalProperties": False,
}

TOOLS = [
    {
        "name": "get_status",
        "description": "Read the user's Orbi state: today's tasks (with estimates and time spent), the active "
                       "task and its remaining time, tasks planned for later days, water intake vs goal, next "
                       "calendar event, read-later list, recently read items, AI agent activity and this week's totals. Read-only.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
        "annotations": {"readOnlyHint": True, "title": "Get Orbi status"},
        "handler": tool_get_status,
    },
    {
        "name": "add_tasks",
        "description": "Add one or more tasks to the user's Orbi planner, for today or a later day. Use when the "
                       "user asks to plan, add, or transfer tasks. Keep titles short; put estimates in 'minutes'.",
        "inputSchema": {
            "type": "object",
            "properties": {"tasks": {"type": "array", "items": TASK_ITEM_SCHEMA, "minItems": 1, "maxItems": 30}},
            "required": ["tasks"],
            "additionalProperties": False,
        },
        "annotations": {"title": "Add tasks", "destructiveHint": False},
        "handler": tool_add_tasks,
    },
    {
        "name": "start_next_task",
        "description": "Start the first not-yet-started task of today (pauses any other active task).",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
        "annotations": {"title": "Start next task", "destructiveHint": False},
        "handler": simple_action("task/start-next", "Started the next task."),
    },
    {
        "name": "complete_active_task",
        "description": "Mark the currently active task as done.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
        "annotations": {"title": "Complete active task", "destructiveHint": False},
        "handler": simple_action("task/complete", "Completed the active task."),
    },
    {
        "name": "move_tasks_to_tomorrow",
        "description": "Move some of today's not-started tasks to tomorrow, by exact title. Use when planning "
                       "the user's day: call get_status first (its 'Workday' line says how much time is left vs. "
                       "the open estimates), pick what doesn't fit or can wait, say why, then move them.",
        "inputSchema": {
            "type": "object",
            "properties": {"titles": {"type": "array", "items": {"type": "string"}, "minItems": 1, "maxItems": 30}},
            "required": ["titles"],
            "additionalProperties": False,
        },
        "annotations": {"title": "Move tasks to tomorrow", "destructiveHint": False},
        "handler": tool_move_to_tomorrow,
    },
    {
        "name": "split_task",
        "description": "Replace one of today's not-started tasks with smaller steps, in the same place in the list "
                       "and with the same project. Use when the user asks to split or break down a task (Orbi's "
                       "'Split with Claude' sends that request): 3 to 8 concrete steps of about 25 minutes, in order.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "title": {"type": "string", "description": "Exact title of the task to split (see get_status)."},
                "steps": {"type": "array", "minItems": 2, "maxItems": 12, "items": {
                    "type": "object",
                    "properties": {"title": {"type": "string", "description": "Step title, short."},
                                   "minutes": {"type": "integer", "minimum": 1, "maximum": 1440}},
                    "required": ["title"], "additionalProperties": False}},
            },
            "required": ["title", "steps"],
            "additionalProperties": False,
        },
        "annotations": {"title": "Split a task", "destructiveHint": False},
        "handler": tool_split_task,
    },
    {
        "name": "fit_today",
        "description": "Keep today's tasks in list order while their estimates fit in the rest of the workday "
                       "and move everything after that to tomorrow (the running task stays). The quick version "
                       "of planning; prefer move_tasks_to_tomorrow when you can judge priorities.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
        "annotations": {"title": "Fit today", "destructiveHint": False},
        "handler": simple_action("task/fit", "Moved what doesn't fit today to tomorrow."),
    },
    {
        "name": "log_water",
        "description": "Log one glass of water (also resets the water reminder).",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
        "annotations": {"title": "Log a glass of water", "destructiveHint": False},
        "handler": simple_action("water/add", "Logged a glass of water."),
    },
    {
        "name": "undo_water",
        "description": "Remove the most recent glass of water logged today.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
        "annotations": {"title": "Undo last glass", "destructiveHint": True},
        "handler": simple_action("water/undo", "Removed the last glass."),
    },
    {
        "name": "save_for_later",
        "description": "Save a web link to the user's Orbi read-later list.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "url": {"type": "string", "description": "http(s) URL"},
                "title": {"type": "string", "description": "Optional title"},
            },
            "required": ["url"],
            "additionalProperties": False,
        },
        "annotations": {"title": "Save for later", "destructiveHint": False},
        "handler": tool_save_for_later,
    },
    {
        "name": "open_next_reading",
        "description": "Open the oldest unfinished read-later item in the user's browser.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
        "annotations": {"title": "Open next read-later item", "destructiveHint": False},
        "handler": simple_action("reading/open-next", "Opened the next read-later item."),
    },
    {
        "name": "notify",
        "description": "Show a small bubble under Orbi's menu bar icon (closes itself after 10 s, with a sound). "
                       "Use it when the user asks to be pinged, or as the server instructions describe (end of real work, "
                       "or when you need the user): "
                       "title like 'Claude finished ✓', message a few words about what's done.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "title": {"type": "string", "description": "Short title, max 120 chars."},
                "message": {"type": "string", "description": "Optional detail, max 240 chars."},
            },
            "required": ["title"],
            "additionalProperties": False,
        },
        "annotations": {"title": "Show Orbi bubble", "destructiveHint": False},
        "handler": tool_notify,
    },
]
TOOLS_BY_NAME = {t["name"]: t for t in TOOLS}


# ---------------------------------------------------------------- JSON-RPC over stdio

BASE_INSTRUCTIONS = ("Orbi is the user's macOS menu bar planner (tasks with timers, water, read-later). "
                     "Call get_status before answering questions about their day.")
# Clients where Orbi pings through hooks instead (see agent_hook.py). They don't get the
# auto-notify rule, or the user would see two bubbles per answer.
HOOK_CLIENTS = ("claude-code", "codex", "gemini", "cursor", "opencode", "antigravity")
AUTO_NOTIFY = (" This client has no hooks, so Orbi can't tell when you finish on its own: when you end a "
               "turn after real work (several tool calls, a long task, or a wait the user wouldn't sit "
               "through), or you stop to ask the user something they must answer, call notify as your last "
               "step, title like 'Claude finished ✓' or 'Claude needs you', message a few words. Skip it for "
               "quick chat replies, and never call it more than once per turn.")


def server_instructions(client_info):
    name = str((client_info or {}).get("name") or "").lower()
    if any(h in name for h in HOOK_CLIENTS):
        return BASE_INSTRUCTIONS
    return BASE_INSTRUCTIONS + AUTO_NOTIFY


def respond(msg_id, result=None, error=None):
    msg = {"jsonrpc": "2.0", "id": msg_id}
    if error is not None:
        msg["error"] = error
    else:
        msg["result"] = result
    sys.stdout.write(json.dumps(msg, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def handle(msg):
    method = msg.get("method")
    msg_id = msg.get("id")
    params = msg.get("params") or {}
    is_request = "id" in msg

    if method == "initialize":
        requested = params.get("protocolVersion")
        version = requested if requested in SUPPORTED_PROTOCOLS else SUPPORTED_PROTOCOLS[0]
        respond(msg_id, {
            "protocolVersion": version,
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
            "instructions": server_instructions(params.get("clientInfo")),
        })
    elif method == "ping":
        respond(msg_id, {})
    elif method == "tools/list":
        respond(msg_id, {"tools": [{k: v for k, v in t.items() if k != "handler"} for t in TOOLS]})
    elif method == "tools/call":
        tool = TOOLS_BY_NAME.get(params.get("name"))
        if tool is None:
            respond(msg_id, error={"code": -32602, "message": "Unknown tool: %s" % params.get("name")})
            return
        try:
            text = tool["handler"](params.get("arguments") or {})
            respond(msg_id, {"content": [{"type": "text", "text": text}], "isError": False})
        except ToolError as e:
            respond(msg_id, {"content": [{"type": "text", "text": str(e)}], "isError": True})
        except Exception as e:  # never let one bad call kill the server
            respond(msg_id, {"content": [{"type": "text", "text": "Orbi tool failed: %s" % e}], "isError": True})
    elif method in ("resources/list", "prompts/list"):
        respond(msg_id, {method.split("/")[0]: []})
    elif not is_request:
        pass  # notifications (initialized, cancelled, ...) need no reply
    else:
        respond(msg_id, error={"code": -32601, "message": "Method not found: %s" % method})


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except ValueError:
            respond(None, error={"code": -32700, "message": "Parse error"})
            continue
        if isinstance(msg, list):  # batch (older protocol versions)
            for m in msg:
                handle(m)
        else:
            handle(msg)


if __name__ == "__main__":
    main()
