"""models-setup.py PROVIDER... : write ~/amzhunter/config/models.env, the model chain of every step, from the providers
this install has. PROVIDER is openai-codex (ChatGPT plan through Hermes), opencode-go (OpenCode Go key) or
claude-<name> (a Claude plan through Claude Code, logged in with CLAUDE_CONFIG_DIR=~/.claude-<name>). Two Claude logins
may be given (owner, 2026-12-25): they stand next to each other in every chain, the first one given first.

One provider: every step runs on it, the busy cheap steps on its cheaper model. Several: each step goes first to the
provider that suits it best and the others back it up, so one plan running out never stops the bot.
Each step's choices in order of preference (2026-12-06 tests on saved pages: Sol, Opus and Kimi K3.1 Pro count
sellers right; Sonnet, Haiku and GPT-6 Luna miscount, so they never read pages. 2026-12-08: on 40 judged phrases
Luna agreed with GLM-5.3 on 34, Sol low on 33). A custom chain may be written by hand in the same format."""
import os, sys

VISION = [("openai-codex", "gpt-6.2-sol", "medium"), ("opencode-go", "kimi-k3.1-pro", "-"), ("claude", "opus", "medium")]
READ2 = [("claude", "opus", "medium"), ("openai-codex", "gpt-6.2-sol", "medium"), ("opencode-go", "kimi-k3.1-pro", "-")]
TEXT = [("opencode-go", "glm-5.3", "-"), ("claude", "sonnet", "low"), ("openai-codex", "gpt-6-luna", "low")]
PICK = [("opencode-go", "deepseek-v4.1-flash", "-"), ("claude", "haiku", "low"), ("openai-codex", "gpt-6.2-sol", "low")]
STEPS = {"VISION1": (VISION, "a page's first read (most calls)"), "VISION2": (READ2, "its second, independent read"),
         "NREAD": (READ2, "an other name's page"), "REVIEW": (READ2, "the last look at a niche's cards"),
         "JUDGE": (TEXT, "new phrases, 25 a call (the busiest step)"), "NAMES": (READ2, "a winner's other names (a few calls a day: strong models)"),
         "PICK": (PICK, "the web photo of a product Amazon lacks")}


def chains(providers):
    kinds = {}
    for p in dict.fromkeys(providers):
        kinds.setdefault("claude" if p.startswith("claude-") else p, []).append(p)
    bad = [p for p in providers if not (p in ("openai-codex", "opencode-go") or p.startswith("claude-") and len(p) > 7)]
    if bad or not providers:
        sys.exit("usage: models-setup.py PROVIDER... (openai-codex, opencode-go, claude-<name>); bad: %s" % (bad or "none given"))
    return {step: "; ".join("%s %s %s" % (p, m, e) for k, m, e in prefs for p in kinds.get(k, []))
            for step, (prefs, _) in STEPS.items()}


if __name__ == "__main__":
    c = chains(sys.argv[1:])
    text = "# written by tools/models-setup.py %s; \"provider model effort\" entries, \";\" between them, tried in order\n" \
           % " ".join(sys.argv[1:]) + "".join('%s="%s"   # %s\n' % (s, c[s], STEPS[s][1]) for s in STEPS)
    out = os.path.join(os.path.expanduser(os.environ.get("AMZ_HOME", "~/amzhunter")), "config/models.env")   # AMZ_HOME: tests
    os.makedirs(os.path.dirname(out), exist_ok=True)
    open(out, "w").write(text)
    print(text, end="")
