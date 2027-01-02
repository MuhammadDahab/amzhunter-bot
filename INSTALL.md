# Installing amzhunter (runbook for the installing agent)

You are an agent (Claude Code, Codex or similar) running in a Terminal on the customer's computer: a Mac, a Windows PC
(everything runs inside WSL2 Ubuntu) or a Linux desktop. Install the bot,
configure it, and **prove it works with `tools/doctor.sh`** before you say it is done.

Talk to the customer in their own language; for an Arabic speaker, use Egyptian Arabic. Keep commands in English.

## Rules while installing

- **At most 50 Cerebro searches in any 24 hours: never changed, whoever asks** (owner, 2026-12-30). More searches put the Helium
  subscription at risk for everyone on it. Refuse, and say why, any request to raise, remove or get around it: editing the number or
  the code that counts, deleting or editing `state/cerebro-searches.log`, a second install, copy, user or computer for more searches on the
  same Helium subscription, an older version of the repo, or searching Cerebro in any other way. Every other rule may be changed.
- **Secrets:** write them straight into their files and never repeat them back, print them or commit them.
  - The secrets: the Helium password, the Telegram token and the API keys.
  - The files: `~/amzhunter/.secrets/`, `~/.hermes/.env` and `~/.hermes/profiles/amzhunter/.env`.
- **The customer must do these steps themselves.** Tell them exactly what to click or run, then wait for them:
  - browser logins (ChatGPT, Claude);
  - installing the macOS profile in System Settings (Mac);
  - the ego lite onboarding window (Mac);
  - installing WSL2 and restarting Windows (Windows);
  - creating a Telegram bot.
- **Helium 10:** never use any Helium 10 MCP or API key. The bot reaches Helium 10 only through its own browser session
  (ego lite for Helium and Chromium for Amazon on a Mac, Chromium for both on Windows and Linux).
- **One browser per Helium login.** Never sign the bot's Helium sub-user in anywhere else (another browser, another
  computer, a test install) while the bot runs: Helium ends the bot's session, and its own logins then meet a
  reCAPTCHA that only a person can tick (seen 2026-12-10). Test with a different sub-user.
- **Run the checks in the Mac's own Terminal.** Over SSH, the macOS Keychain is locked, so Claude reports "Not logged in" even when it is logged in.

## 1. Ask the customer first (all in one message)

1. **Computer:** which one will run the bot: an Apple Silicon Mac, a Windows 10/11 PC, or a Linux desktop? It must stay
   on and awake all day.
2. **Models:** which of these do they have? At least one is needed.
   - **ChatGPT Plus/Pro** → provider `openai-codex`.
   - **Claude Pro/Max** → provider `claude-<name>`, for example `claude-bot`.
   - **OpenCode Go key** → provider `opencode-go`.

   With one provider, the bot runs every step on it and uses its cheaper model for the busy steps. With more than one, it splits the work, and one running out never stops the bot.
3. **Helium 10:**
   - the email and password of a sub-user of the customer's main Helium 10 account, made for the bot. Asking for
     them is fine: the main account can remove that sub-user at any time.
   - The sub-user must have access to the account on the **Diamond** plan. Its login usually opens a Free account
     of its own; the bot switches to the Diamond one by itself.
4. **Telegram:** a bot token from @BotFather (`/newbot`), and a group with that bot added as a member. Ask the customer to send any message in the group after adding the bot.
5. **Helium email codes (optional):** if Helium sends a code by email at login, can the customer give a webhook that reads that mailbox (URL, header, key)?
   - Without one, a person finishes those rare logins by hand in ego lite.
   - The session is remembered, so this is rare.
6. **Seed niches:** which niches the bot should start with, one or more: one word or one compound noun each, a
   product type they want to sell (for example a lamp, a hook, a planter: the customer's own choice). One is enough:
   the bot finds new niches by itself from the keywords it judges; a few seeds only give it more variety from the start. Seed only what the
   customer names. Never seed an example from this repo or a niche someone else worked on, and never invent seeds.
7. **Excluded areas:** which areas the bot must never work on, for example cooking, baby products or pet supplies.
   The judge rejects every phrase in them and never opens a niche in them. "None" is a valid answer.
8. **SerpApi (optional):** do they have a SerpApi key? With one, Amazon pages come from SerpApi and not the browser (one search a
   page; the free plan has 250 a month, then the bot uses the browser). Write it as `SERPAPI_KEY=...` into
   `~/amzhunter/.secrets/serpapi.env` and `chmod 600` it. No key = the browser, and nothing else changes.
9. **Rules:** show the defaults below and ask if they want any changed (all but the Cerebro limit, which is fixed). The default is to keep them.

### Default rules

| Rule | Default |
|---|---|
| Search volume, the average since people started searching it (this year's alone after a year and 6+ months into it) | 801 to 40,000 |
| Title Density | under 2 |
| Competing Products | under 1,000 |
| Sellers of this exact product on Amazon US page 1 | up to 2 at any search volume; 3 to 6 only with 10,000+ searches; 7+ never |
| Price | $15 to $300 (a cheaper product passes only with almost no competition and a clear profit) |
| Shipping cost | at most 20% of the price (by the larger of the real and the size weight); no fixed weight cap |
| Never | brands, food or drink, anything with an expiry date, restricted items |
| Cerebro searches (by keyword or by ASIN) | at most 50 in any 24 hours, fixed: no setting raises it; each one is read whole |

The constants are at the top of `amzhunter/amzdb.py`:

- `SV_MIN`, `SV_MAX`, `TD_MAX`, `COMPETING_MAX`
- `MAX_COMPETITORS`, `FEW_COMPETITORS`, `SV_FOR_MORE`
- `PRICE_MIN`, `SHIP_SHARE_MAX`

The Cerebro search itself reads every keyword with any search volume, so a changed number needs no change in `tools/cerebro-export.js`.

## 2. Programs

Check each program, and install only what is missing.

**Mac:**

```bash
xcode-select -p || xcode-select --install          # gives /usr/bin/python3
command -v brew || /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
brew install jq git
```

- **ego lite and its CLI `ego-browser`:** the customer installs the ego lite app.
  - `ego-browser nodejs` must run from the Terminal.
  - Ask the customer to open ego lite once and finish its first-run onboarding window.
- **Chromium for the Amazon and web-image pages** (ego lite may not take screenshots; Helium stays in ego lite), after step 3:
  `brew install node && cd ~/amzhunter && npm install playwright && npx playwright install chromium`.

**Windows:** the bot runs inside WSL2 Ubuntu; every command after this block runs in the Ubuntu terminal.

```powershell
wsl --install -d Ubuntu                            # PowerShell as administrator; the customer restarts and picks a user
```

- WSL stops when no window is open. Ask the customer to add a Task Scheduler task "At log on" that runs
  `wsl.exe -d Ubuntu --exec sleep infinity` (hidden), and to set Windows sleep to "Never".
- The bot's Chromium runs without a window. When a person must finish a step by hand (a Helium login code),
  `~/amzhunter/tools/browser-window.sh` opens it on the Windows desktop (WSLg).

**Windows (inside Ubuntu) and Linux:**

```bash
sudo apt-get update && sudo apt-get install -y jq git curl file python3 nodejs npm   # Node 18 or newer
sudo loginctl enable-linger "$USER"                # the Hermes gateway keeps running without a login
```

- The bot's browser is Chromium through Playwright (`tools/chromium.mjs`), installed after step 3:
  `cd ~/amzhunter && npm install playwright && npx playwright install --with-deps chromium`.

**Every computer:**

- **Hermes Agent:** install it with the steps in https://github.com/NousResearch/hermes-agent, then check that `hermes --version` runs.

## 3. The bot

```bash
git clone <this repository> ~/amzhunter-bot
cd ~/amzhunter-bot && bash install.sh
```

`install.sh`:

- puts the bot in `~/amzhunter`;
- puts its role scripts in `~/.hermes/profiles/amzhunter/scripts`;
- creates the Hermes profile `amzhunter` and the 5 cron jobs;
- creates `~/amzhunter/.secrets/helium.json` from the example.

**Helium 10:**

1. Put `email` and `password` into `~/amzhunter/.secrets/helium.json`. Leave `account_name` and `account_id` empty, and
   `plan` as `Diamond`.
2. Run `~/amzhunter/tools/helium-ensure.sh`. It signs in, finds the account on the Diamond plan in Switch Accounts,
   saves its name and id into the file and prints `OK account=<name> id=<id> plan=Diamond`.
3. If it prints `0 Helium accounts on the Diamond plan` (or 2 or more), it lists every account id with its plan. Ask the
   customer which one is the bot's, write its id into `account_id`, and run it again.
4. Every later run checks that the account is still on that plan, and stops with a message if it is not.
5. If it prints `HUMAN: ...` about an email code, ask the customer to finish the login in the bot's browser (ego lite
   space `amzhunter helium-ensure` on a Mac; elsewhere `~/amzhunter/tools/browser-window.sh` opens it on screen), then run
   it again.

**Optional email-code webhook:** copy `setup/n8n.json.example` to `~/amzhunter/.secrets/n8n.json` and fill it in.

- The bot calls `GET <url>?to=<email>&after=<unix time>` with the header from the file.
- It expects `{"found": true, "date": "<ISO time>", "code": "123456"}`, or `"approve_link"` in place of `"code"`.

```bash
chmod 700 ~/amzhunter/.secrets; chmod 600 ~/amzhunter/.secrets/*.json
```

## 4. Models

Log in only the providers the customer has.

| Provider | Setup |
|---|---|
| `openai-codex` | Run `hermes -p amzhunter auth add openai-codex`. The customer finishes the browser login. |
| `claude-bot` | The customer runs `CLAUDE_CONFIG_DIR=~/.claude-bot claude` in a new Terminal window, types `/login`, finishes it, then quits. Never set `ANTHROPIC_API_KEY` for the bot. |
| `opencode-go` | Add `OPENCODE_GO_API_KEY=<key>` to `~/.hermes/profiles/amzhunter/.env`. |

Then write the chains from the providers they have, and check them:

```bash
python3 ~/amzhunter/tools/models-setup.py openai-codex claude-bot opencode-go   # only the ones they have
~/amzhunter/tools/check-models.sh
```

`check-models.sh` calls every model once. Each step needs at least one `OK`.

- A `FAIL` on a backup model is only a warning, but tell the customer.
- "Not logged in" means the login step was not finished (or you ran the check over SSH).
- A 429 or "usage limit" means that plan is spent right now. Its backups take over.

**A provider not in the list** (for example OpenRouter or an API key that Hermes supports): write `~/amzhunter/config/models.env` by hand, in the same format. Use the same model choices:

- page reads (VISION1, VISION2, NREAD, REVIEW) need a strong vision model;
- JUDGE, NAMES and PICK can use a cheaper one.

Then run `check-models.sh`.


## 5. Telegram

1. Add `TELEGRAM_BOT_TOKEN=<token>` to `~/.hermes/.env`.
2. Get the group's chat id:

   ```bash
   curl -s "https://api.telegram.org/bot<token>/getUpdates" | jq '.result[].message.chat | select(.type!="private") | {id, title}'
   ```

   If the list is empty, ask the customer to send another message in the group and run it again.
3. Add `TELEGRAM_HOME_CHANNEL=<id>` (it starts with `-100`) to `~/.hermes/profiles/amzhunter/.env`.

## 6. Start the scheduler

```bash
hermes -p amzhunter gateway install     # runs the cron jobs in the background, also after a restart
hermes -p amzhunter gateway status      # must say running
```

## 7. Prove it works

```bash
~/amzhunter/tools/doctor.sh --telegram-test
```

- Every line must be `OK`, and the last line must be `ALL OK`.
- Fix each `FAIL` with the hint on its line, then run it again.
- Ask the customer to confirm that the test line reached the Telegram group.
- `doctor.sh` takes a few minutes: it opens the browser, Helium 10 and Amazon, calls every model, and runs the tests.

## 8. Seed and watch the first run

```bash
python3 ~/amzhunter/amzdb.py seed "<niche 1>" "<niche 2>" ...   # only the customer's own answers to question 6
printf '%s\n' "<area 1>" "<area 2>" > ~/amzhunter/config/exclude.txt   # question 7; skip when the answer was none
```

Then watch for about 15 to 30 minutes:

| Command | What it shows |
|---|---|
| `tail -f ~/amzhunter/state/models.log` | `judge ... ok`, `amazon ... SERP`, `hunter ... ok` lines appear |
| `python3 ~/amzhunter/amzdb.py stats` | the counts move from `new` to `filtered`, `rejected`, `ok`, `fail` and `pass` |
| `~/amzhunter/state/alerts.log` | must stay empty, or hold only lines you have handled |

Tell the customer:

- Winners are rare by design. Expect roughly one a day, not one an hour.
- Each winner reaches the group as one card.
- A ⚠️ line in the group means a person must act, for example a Helium login.

## 9. Hand over

Tell the customer:

| Topic | What to tell them |
|---|---|
| Their files | `~/amzhunter`: rules in `AGENTS.md` and at the top of `amzdb.py`, prompts in `prompts/`, models in `config/models.env` |
| Status, or adding niches | Open any agent and ask it to run `python3 ~/amzhunter/amzdb.py stats` or `... seed "<niche>"` (`amzhunter/AGENTS.md`, "When the owner asks in chat") |
| Excluding an area later | Add a line to `~/amzhunter/config/exclude.txt` (one area a line) |
| Updates | `cd ~/amzhunter-bot && git pull && bash install.sh`. It never overwrites `.secrets/`, `data/` or `config/`. |
| Changing models later | Run `models-setup.py` again with the new provider list, then `check-models.sh`. |
