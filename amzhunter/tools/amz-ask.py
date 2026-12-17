"""One model call, no agent and no tools: amz-ask.py <provider> <model> <prompt file> [image ...]
Prints the JSON in the reply (exit 2 when there is none; exit 1 when the call failed: a usage window, 429, network).
provider claude-<account> = a Claude subscription through Claude Code itself (`claude -p`, config dir ~/.claude-<account>;
owner 2026-12-06), stripped to one bare model turn: no tools, no CLAUDE.md/skills/MCP, a one-line system prompt.
amz-step uses it for every model step (judge, vision, pick, review): an agent in between only copied the task
into delegate_task calls and garbled them (538 tasks in one call, 2026-12-05). Run through amz-ask.sh."""
import base64, datetime, json, mimetypes, os, re, subprocess, sys, time

provider, model, prompt = sys.argv[1], sys.argv[2], open(sys.argv[3]).read()
effort = os.environ.get("AMZ_EFFORT")   # reasoning effort for this call (amz-step sets it), else the model's default
images = [(mimetypes.guess_type(p)[0] or "image/png", base64.b64encode(open(p, "rb").read()).decode())
          for p in sys.argv[4:] if os.path.isfile(p)]


def claude_reset_seconds(text):
    """Seconds until a Claude usage limit resets, from Claude Code's message: 'limit reached|<epoch>' or
    'resets 10pm' / 'resets 10:30pm (Africa/Cairo)' / 'resets Dec 9, 3am' / 'resets Dec 19 at 12am' (the weekly limit,
    2026-12-17: unread, it was tried again every hour for two days); 3600 when it names no time."""
    m = re.search(r"\|(\d{10})", text)
    if m:
        return max(60, int(m.group(1)) - int(time.time()))
    m = re.search(r"resets\s+(?:([A-Z][a-z]{2}) (\d{1,2}),?\s+(?:at\s+)?)?(\d{1,2})(?::(\d{2}))?\s*([ap]m)", text, re.I)
    if not m:
        return 3600
    now = datetime.datetime.now()
    hour = int(m.group(3)) % 12 + (12 if m.group(5).lower() == "pm" else 0)
    at = now.replace(hour=hour, minute=int(m.group(4) or 0), second=0, microsecond=0)
    if m.group(1):
        at = at.replace(month=datetime.datetime.strptime(m.group(1), "%b").month, day=int(m.group(2)))
        if at < now:
            at = at.replace(year=at.year + 1)
    elif at <= now:
        at += datetime.timedelta(days=1)
    return int((at - now).total_seconds()) + 60


def ask_claude(account):
    content = [{"type": "image", "source": {"type": "base64", "media_type": m, "data": d}} for m, d in images]
    content.append({"type": "text", "text": prompt})
    cmd = [os.environ.get("AMZ_CLAUDE_BIN") or os.path.expanduser("~/.local/bin/claude"), "-p", "--model", model,
           "--tools", "", "--safe-mode", "--strict-mcp-config", "--disable-slash-commands", "--no-session-persistence",
           "--system-prompt", "Do the task in the message. Reply with only the JSON it asks for.",
           "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"]
    if effort:
        cmd += ["--effort", effort]
    env = {k: v for k, v in os.environ.items() if k not in ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL")}
    env["CLAUDE_CONFIG_DIR"] = os.path.expanduser("~/.claude-" + account)
    env["DISABLE_AUTOUPDATER"] = "1"   # one bare call: no update check or background traffic on every page read
    env["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
    line = json.dumps({"type": "user", "message": {"role": "user", "content": content}})
    try:
        out = subprocess.run(cmd, input=line + "\n", capture_output=True, text=True, timeout=600, cwd="/tmp", env=env)
    except subprocess.TimeoutExpired:
        sys.exit("ERROR: %s %s: timed out after 600 s" % (provider, model))
    res = next((r for r in (json.loads(l) for l in out.stdout.splitlines() if l.startswith("{"))
                if r.get("type") == "result"), None)
    text = (res or {}).get("result") or ""
    if not res or res.get("is_error") or res.get("subtype") != "success":
        why = (text or out.stderr or out.stdout)[-400:].replace("\n", " ")
        if re.search(r"limit|429|rate|overloaded|credit|resets", why, re.I):   # the window's reset, in the 429 shape amz-step reads
            sys.exit("ERROR: %s %s: 429 usage limit {'resets_in_seconds': %d} %s" % (provider, model, claude_reset_seconds(why), why))
        sys.exit("ERROR: %s %s: %s" % (provider, model, why))
    u = res.get("usage") or {}
    print("usage %s in=%s cache_read=%s cache_write=%s out=%s" % (model, u.get("input_tokens"), u.get("cache_read_input_tokens"),
          u.get("cache_creation_input_tokens"), u.get("output_tokens")), file=sys.stderr)
    return text


def ask_hermes():
    """Every other provider through Hermes' own call_llm with the profile's keys."""
    os.environ.setdefault("HERMES_HOME", os.path.expanduser("~/.hermes/profiles/amzhunter"))
    from agent.auxiliary_client import call_llm, extract_content_or_reasoning
    parts = [{"type": "text", "text": prompt}] + [
        {"type": "image_url", "image_url": {"url": "data:%s;base64,%s" % (m, d)}} for m, d in images]
    try:
        # streamed: a long non-streamed GLM reply hung for 15 min (2026-12-05) while streamed ones finish in minutes.
        # openai-codex answers with the whole reply even when asked to stream.
        r = call_llm(provider=provider, model=model, timeout=300, stream=True, messages=[{"role": "user", "content": parts}],
                     reasoning_config={"enabled": True, "effort": effort} if effort else None)
        if hasattr(r, "choices") or not hasattr(r, "__iter__"):
            return extract_content_or_reasoning(r) or ""
        return "".join((c.choices[0].delta.content or "") for c in r if getattr(c, "choices", None))
    except Exception as e:
        # "usage limit reached (monthly, resets in 16d 12h)": give amz-step the wait, or it retries every 15 min for weeks
        m = re.search(r"resets in ((?:\d+\s*[dhms]\b\s*)+)", str(e))
        if m:
            s = sum(int(n) * {"d": 86400, "h": 3600, "m": 60, "s": 1}[u] for n, u in re.findall(r"(\d+)\s*([dhms])", m.group(1)))
            sys.exit("ERROR: %s %s: 429 usage limit {'resets_in_seconds': %d} %s" % (provider, model, s, str(e)[:400]))
        sys.exit("ERROR: %s %s: %s" % (provider, model, str(e)[:500]))


text = ask_claude(provider[len("claude-"):]) if provider.startswith("claude-") else ask_hermes()
m = re.search(r"[\[{].*[\]}]", text, re.S)   # the answer without code fences or chatter around it
try:
    print(json.dumps(json.loads(m.group(0)), ensure_ascii=False))
except Exception:
    print("ERROR: no JSON in the reply: " + text[:300], file=sys.stderr)
    sys.exit(2)
