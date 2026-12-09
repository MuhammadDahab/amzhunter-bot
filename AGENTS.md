# amzhunter-bot

A macOS bot that finds low-competition Amazon US products. It runs as 5 no-agent Hermes cron jobs.

1. It reads keywords from Helium 10 Cerebro in the ego lite browser.
2. It filters them by numbers and by models, and counts the real sellers on Amazon page 1.
3. It posts every winner to a Telegram group as a card.

## What you are asked to do

| Task | Where to go |
|---|---|
| **Install it** on a Mac | Follow `INSTALL.md` from start to end, including the `tools/doctor.sh` proof. |
| **Change the bot** | Read `amzhunter/AGENTS.md` first: it is the bot's own rule book, with the pipeline, the rules and why each exists. |
| **Answer its owner** (status, add a niche) | See "When the owner asks in chat" in `amzhunter/AGENTS.md`. |

## Layout

The repo:

```
install.sh              copies amzhunter/ to ~/amzhunter and scripts/ to the Hermes profile, adds the cron jobs
INSTALL.md              the install runbook (questions for the customer, steps, checks)
setup/                  example secrets files
docs/guide/             the owner's picture guide: amzhunter-guide.html, one PNG per <section> (how to render: its header)
amzhunter/
  AGENTS.md             the bot's rule book (also read when the owner chats with the bot)
  amzdb.py              database, number rules (constants at the top) and every verdict
  scripts/amz-step.sh   the five roles (cerebro, judge, amazon, hunter, images); wrappers amz-step-<role>.sh
  prompts/              what each model step is told
  tools/                browser tools (*.js run in ego lite through _run.sh), amz-ask.py (one model call),
                        models-setup.py (model chains), check-models.sh, doctor.sh
  test_amzdb.sh, test_step.sh   tests (stub browser and stub models; never touch a real install's data)
```

What one install adds outside the repo:

```
~/amzhunter/.secrets/                      Helium login, optional email-code webhook
~/amzhunter/config/models.env              the model chains
~/amzhunter/config/hooks/, network.env       optional per-install hooks (see amzhunter/AGENTS.md, Tools)
~/amzhunter/data/                          the database
~/amzhunter/state/                         logs and pause files
~/.hermes/.env                             TELEGRAM_BOT_TOKEN
~/.hermes/profiles/amzhunter/.env          TELEGRAM_HOME_CHANNEL, OPENCODE_GO_API_KEY
```

## Changing the bot

1. Change it here, in the repo. Never change it only on one Mac.
2. Run the tests on a Mac:

   ```bash
   cd amzhunter && bash test_amzdb.sh && bash test_step.sh
   ```

   They must print `ALL OK` and `STEP OK`. A new rule or step gets a test there.
3. Update `amzhunter/AGENTS.md` whenever a rule or step changes, and say why it changed.
   If a number or step shown in `docs/guide/` changed, fix it in `amzhunter-guide.html` and re-render its PNGs
   (each `<section>` is one image), so the owner's picture never shows an old rule.
4. Commit, then push. Commit messages are English only, subject and body, with a conventional prefix
   (`docs:`, `fix(names):`); Arabic belongs in comments and docs, never in a commit message.
   `README.md` is all Arabic and right-to-left: no English word inside an Arabic sentence (names in Arabic
   letters, commands, URLs and paths alone in an LTR code block or table cell), and every change to it is
   checked with desktop and mobile screenshots of the real GitHub page.
5. Each install updates with:

   ```bash
   cd ~/amzhunter-bot && git pull && bash install.sh
   ```

   It never touches `.secrets/`, `data/`, `state/` or `config/`.

## Never

- Commit secrets, a database, logs, `config/models.env`, or anything that names a customer.
- Use a Helium 10 MCP or API. Helium is reached only through the ego lite session.
- Send anything to the Telegram group except winner cards and one ⚠️ line when a person must act.

Talk to the user in their own language; for an Arabic speaker, use Egyptian Arabic. Keep code, commands and paths in English.
