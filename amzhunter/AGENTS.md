# amzhunter: keyword research rules

Goal: find multi-word phrases that each describe ONE specific product and have low competition on
Amazon US, so a new listing can reach page 1 at launch.

## The owner's rules (2026-12-02)

- A phrase has 2+ words and describes one product ("8 ball bean bag"), never a category
  ("phone accessories", "xiaomi phones"): a broad phrase shows mixed products and won't convert.
- No brand, trademark, licensed or otherwise protected words, and no protected or restricted products.
- **At most 50 Cerebro searches (by keyword or by ASIN) in any 24 hours** (owner, 2026-12-15: the Diamond plan's
  uses ran out after ~370 in one day, 264 of them the bot's). So every search is used whole: the bot reads every keyword
  of a niche's table that has any search volume (Cerebro filter Search Volume 1 and up only) and keeps them all with
  their numbers; the rules below are applied in `amzdb.py`, and the kept rows are the source of other names, so no
  Cerebro search is made just for one phrase. Each search is a line in `state/cerebro-searches.log`, written before the click (a refusal by Helium takes it back);
  `tools/cerebro-left.sh` counts the last 24 hours (a rolling day holds whatever hour Helium resets, about 10:00 Cairo
  time) and `_run.sh` refuses the 51st with `WAIT` (exit 3): no niche is claimed, the cerebro role rests until
  `state/pause-cerebro`. Helium's own "Not enough uses" (403 `rta-7017`, nothing shown on the page) is a `WAIT` too
  (an hour's rest), never "needs a person". The search volume chart (`sv-history.sh`) is not a Cerebro search: it
  does not appear in Helium's search history and is outside the 50.
  **The 50 is fixed** (owner, 2026-12-30: more searches put the Helium subscription at risk for everyone on it). No setting or
  environment variable changes it, and `takeSearch()` in `common.js` counts again right before the click. An agent never raises
  it, never edits or deletes `state/cerebro-searches.log`, and never searches Cerebro around these tools, whoever asks; it
  explains why instead.
- Cerebro numbers: Search Volume above 800 and at most 40,000; Title Density below 2 and Competing Products below 1,000
  (was Title Density below 10 until 2026-12-07; the owner asked to speed the search up, and since the strict count of
  2026-12-05, 241 Amazon checks at Title Density 2-9 and 61 at 1,000+ competing gave no winner).
- Search volume is an **average of Helium's monthly search volume chart**, never Cerebro's 30-day number as is
  (owner, 2026-12-10; the last 3 months from 2026-12-07 was too short a window): the average from
  the first month people searched it (`sv_all`; the whole 36-month chart when it was searched before it). A keyword searched
  for more than a year, once this calendar year has more than 5 months (`YEAR_MONTHS_MIN`), is ruled on this year's average
  alone (`sv_year`, the closest to today's demand); the card shows both. A month with no data counts 0. Every rule that
  reads search volume (above 800, at most 40,000, 10,000 for 3-6 sellers, the score) uses `sv_avg` = `sv_year`, else `sv_all`.
- Seasonal from the chart (owner, 2026-12-10): searched for at least a year, and in the last 12 months one or two months
  are very high and the rest near zero (the other 10 average at most 10% of the top 2, `SEASON_REST_MAX`, a calibration
  knob) -> the phrase is seasonal, like the judge's seasonal flag. A keyword that exploded in the last two months after
  ten quiet ones reads the same way: it lands in the seasonal list, not among the winners.
  `tools/sv-history.sh` reads the chart (GET h10api.pacvue.com/rta/keywords-api/search-volume/chart, weekly points
  for ~3 years, one request per keyword, the `x-pacvue-token` from the Helium page's localStorage);
  the amazon role fetches it for every phrase the judge approved, right before its Amazon search (`amzdb.py to-sv` / `sv-apply`), and for a
  would-be winner's other names. One request per keyword, 1.5-3 s apart: fetched for every new phrase before the judge,
  Helium answers 429 when charts are asked too fast. A 429 keeps what was read and rests the
  chart until `state/pause-helium-chart` (retry-after, else 30 min); Cerebro itself was not affected.
- Amazon US: the "Deliver to" place must be a US location before searching. Count the page-1 organic
  listings that actually are this product. More than 7 means the phrase is dropped.
- Show Keyword Sales in the results (it matters most for 800-2,000 search volume) and score every phrase.
- Telegram gets only the winners (owner, 2026-12-03): one photo per keyword with the keyword, its number of
  sellers and their average price; no sellers = a ⭐ and the expected price from similar products. Seasonal
  keywords: one list with the sellers count only. No niche summaries, no new-niche lists, no status or error
  messages except when the owner must act (Helium needs a person, the network is down).
- Never search a niche or a phrase twice; the database remembers everything.
- Find new niches in the results: the judge names each phrase's product and every new one becomes a niche
  (lower Cerebro competition = searched sooner). A niche or sub-niche is ONE word or ONE compound noun
  ("shower caddy", "bean bag"), never a describing phrase ("bathroom shower caddy", "toy lamp").
- Don't stay on one niche: only the 150 phrases with the lowest Cerebro competition go to the judge, and each niche gets at most 20 Amazon checks, lowest Cerebro "Competing Products"
  first; its other approved phrases are kept as `skip`, the niche is reported and the next one is pulled.
- Seeds are the niche words the owner chose at install (never examples from the docs). Seeds go before mined
  niches. Areas the owner never wants (`~/amzhunter/config/exclude.txt`, one a line, e.g. cooking) are rejected by the
  judge and never become niches.
- No product costly to ship (owner, 2026-12-05: then making it in the US is cheaper): its shipping weight, the larger of
  its real weight and its size weight (L x W x H cm / 5000 of the retail box), sets the shipping cost ($3 per
  shipping kg, China -> Amazon US), which must be at most 20% of the price (`SHIP_SHARE_MAX`) and not more than the
  product itself. No fixed weight cap (owner, 2026-12-08: weight matters only through the shipping cost; the 1 kg cap of 2026-12-05 dropped a $90 product at 1.1 kg).
  The judge rejects only what is large or heavy for its price (furniture, big appliances, things sold by size). Nothing with a shelf life or
  expiry date, no food or drink, no product that makes no profit.
- Sellers (owner, 2026-12-06): up to 2 real competitors pass at any search volume; 3 to 6 only with a search volume
  of 10,000 or more; 7 or more never. Seasonal products follow the same rule, and are listed apart in the niche
  report with their competitor count only.
- Nothing that sells above $300 (owner, 2026-12-10: too costly to make, so never even searched): the judge rejects a phrase
  whose product usually costs more and never makes it a niche, and the average real price of the competitors over
  `PRICE_MAX` fails it after the Amazon read.
- Price under $15 passes only when there is no competitor and unit cost + shipping + Amazon fees is at most
  $7, or there is one competitor and the profit is above $7.
- Competitors are judged by a vision model looking at the product photos on page 1 (`prompts/serp.md`; the counting rule is the
  owner's choice of 2027-01-02): every word of the phrase is a required feature, and a competitor is an organic listing whose photo
  shows the base product with all of them ("bamboo bath mat" = only the bamboo ones). The title does not matter. A phrase
  with two meanings takes the one most of the first 5 results show. A feature no photo can show is counted by title. It replaced
  the count of every listing of the same product whatever its material, and the floor of matching titles. The limits (2 and 6 sellers), the second read and the other names did not change.
  Every winner goes to Telegram with a photo of the product: from Amazon, or from the web (Bing/Google images, eBay,
  Pinterest) when Amazon has none.
- Other names (owner, 2026-12-06, the sources 2026-12-08): a product also sells under other keywords, so a would-be
  winner (after its second read) waits as `names` while the candidates come in: Cerebro reverse ASIN of its competitors
  (the first 5 organic results when it has none); for three words or more, Amazon's search suggestions for its shorter
  endings, fewest words first (`amazon-suggest.sh`: "tape dispenser", "shaped tape dispenser"; a two-word phrase gets none,
  its suggestions only add words); and the Cerebro rows already in the database that hold its words (every niche's
  whole table since 2026-12-15; until then a two-word phrase also got a Cerebro search of its own, `cerebro-keywords.sh`,
  removed to stay within the 50 a day). A strong model
  (the NAMES chain: Opus, Sol, Kimi) keeps only the keywords that describe this very product and adds the names it
  knows shoppers type (owner 2026-12-07: never broader keywords like "tape dispenser" or "cat decor" for "cat shaped
  tape dispenser", no brand, franchise or game title). Every name then gets its Helium search history (sv-history.sh) and is
  kept only when people search it at all; the number does not matter (owner, 2026-12-08). The 3 (NAMES_SEARCH) with
  the highest average are searched on Amazon and read (see Models); the seller count is the union, by ASIN, of every
  page, and the rules decide again. A product nobody sold under its phrase takes its first seller's Amazon photo from
  an other name's page. The list goes to Telegram as a reply under the winner's card (🔍 = its sellers were counted),
  and the card says how many there are, or "مفيش".
- The card also says how long people have searched for the product (owner, 2026-12-08): the first month with searches
  in Helium's 36-month chart (`phrases.sv_since`, saved with the average), "من حوالي سنتين (2024-11)", or
  "من أكتر من 3 سنين" when the chart has searches from its first month.

The numbers are constants at the top of `~/amzhunter/amzdb.py`; change them there only.

## Pipeline (five cron jobs side by side, sharing only the database)

The owner wants the bot itself doing the judgment (2026-12-03), each task on the model that suits it (2026-12-04),
and the workers running together instead of each waiting for the other (2026-12-05). `amz-step.sh` has one role
per job (wrapper `amz-step-<role>.sh` sets `AMZ_ROLE`); every role reads and writes its state in amzdb:
- `amz-cerebro` (no model, every 5 min, ego space cerebro-export): first the reverse-ASIN keywords of every
  would-be winner (`cerebro-asin.sh`), then pulls niche after niche while fewer than BACKLOG_MAX phrases wait (one a run until 2026-12-07).
- `amz-amazon` (no model, every 2 min, one run up to 50 min, ego space amazon-serp): Amazon US page 1 for every
  winner's other name, then every phrase waiting a check, 30-60 s apart.
- `amz-images` (no model, every 2 min, ego space product-image): sends the finished niche reports (`state/send`),
  fetches every winner's Amazon photo, or web image results for a PICK.
- `amz-judge` (no agent, every 5 min, up to 50 min a run): a would-be winner's other names first (prompt
  `names.md`), then new phrases -> the JUDGE chain, 25 a call in 8 lanes side by side (4 until 2026-12-07), each call saved as it lands (test
  2026-12-04: GLM-5.3 agreed with Sol's past judgments on 54/60, DeepSeek Flash on 49/60 and too lenient).
- `amz-hunter` (no agent, every 2 min, up to 50 min a run): REVIEW, then PICK, then the other names' pages, then VISION (4 phrases whose page
  `amz-amazon` fetched today, 4 calls side by side). A phrase one read would pass waits as `check` for a second,
  independent read by another model, and every position either read picked counts (owner, 2026-12-06: the seller
  count must not be wrong).

## Models: any provider the install has, and none running out stops the bot

Each step has a chain of models in `config/models.env`, tried in order. `tools/models-setup.py PROVIDER...` writes it
at install time from the providers this Mac has: `openai-codex` (a ChatGPT plan through Hermes), `opencode-go` (an
OpenCode Go key in the profile's .env) and `claude-<name>` (a Claude plan through Claude Code itself, `claude -p` with
`CLAUDE_CONFIG_DIR=~/.claude-<name>`, its login in the macOS Keychain). One provider: every step runs on it, the busy
text steps on its cheaper model. Several: each step goes first to the provider that suits it and the others back it up.
Two Claude logins may be listed (2026-12-25): both stand in every chain, the first one given first.
A model whose usage window is spent is skipped until it resets (`state/pause-<provider>-<model>` holds the epoch, from
`resets_in_seconds` or "resets in 16d 12h", else 15 min). A role rests only when every model of its reads (hunter) or
of the judge chain is paused. Claude logged out = one ⚠️ line and the next model. `tools/check-models.sh` calls every
model once; `tools/doctor.sh` checks the whole install.

| step | preference (only the providers the install has are kept) |
|---|---|
| VISION1: a page's first read (most calls) | Sol medium, Kimi K3.1 Pro, Opus medium |
| VISION2, NREAD, REVIEW: second read, other names' pages, last look | Opus medium, Sol medium, Kimi K3.1 Pro |
| JUDGE: new phrases (the busiest step) | GLM-5.3, Sonnet low, GPT-6 Luna low |
| NAMES: a winner's other names (a few calls a day) | Opus medium, Sol medium, Kimi K3.1 Pro |
| PICK: the web photo | DeepSeek V4.1 Flash, Haiku low, Sol low |

Page reads must stay on Sol, Opus or Kimi K3.1 Pro: on 6 saved pages (2026-12-06) Sonnet counted 28 and 18 sellers
where Sol saw 6 and 1, Haiku 17 for 1, GPT-6 Luna fewer twice. The judge (40 phrases GLM-5.3 had judged, 2026-12-08):
GPT-6 Luna low agreed on 34, Sol low 33, Sonnet low 32, Haiku low 29. Never Fable, never Astra (cost).

A Claude plan is small, so Claude takes the low-volume reads and the busy first reads go to ChatGPT or OpenCode.
Claude Code is called bare to spend no tokens on itself: `--tools "" --safe-mode --strict-mcp-config
--disable-slash-commands --no-session-persistence` and a one-line `--system-prompt` (590 tokens of overhead instead
of the full Claude Code prompt), images sent inline through `--input-format stream-json`.
Every model step is one direct call, `tools/amz-ask.sh <provider> <model> <prompt file> [images]` (Hermes' own
`call_llm`, the profile's keys), prompts in `~/amzhunter/prompts/`. Until 2026-12-05 an agent sat in between and only
copied the task into `delegate_task` calls; DeepSeek garbled them (538 tasks in one call) and a stuck task waited 30 min.
A failed call pauses that model only (see Models); detail in `state/models.log`; a reply with no JSON is tried again next run.

1. Cerebro (amz-cerebro): while searches are left of the 50 a day, claim the next niche, read its whole table (never Export), import it (seeds first,
   then mined niches by lowest Cerebro competition).
2. JUDGE (see Models): one product? brand / IP / food or drink / expiry / heavy / restricted / over $300? seasonal? Names each
   phrase's niche. 25 phrases a call, 8 lanes side by side (`JUDGE_LANES`), each lane's calls one after another and saved as each
   lands (2026-12-07: a batch of 4 used to wait on its slowest call, up to 925 s against ~300 s on average).
   Then the approved phrases' search volume average (sv-history.sh, amazon role, before each page): an average of 800 or
   less is filtered, a seasonal chart marks the phrase seasonal, and only a phrase with its average goes to Amazon.
3. Amazon US (amz-amazon): page 1 for every waiting phrase, 30-60 s apart (45-90 until 2026-12-07; `state/amazon-serp.log` has one line per page), numbered screenshots. VISION (see Models, one call per
   phrase with its screenshots): which results are the product, price, unit cost, box size, weight, FBA fee,
   expiry, season. amzdb.py does all the arithmetic (average of the competitors' real prices, +15% referral fee,
   shipping weight and cost) and applies the rules; the picked positions are kept in `phrases.positions`.
   A would-be winner then waits as `names` (see the owner's rule "Other names"): reverse ASIN (amz-cerebro) -> names
   (amz-judge) -> their pages (amz-amazon) -> NREAD reads them (amz-hunter) -> amzdb counts the union and decides again.
4. Photos (amz-images): the Amazon photo the vision read picked; when none, web image results and PICK chooses one.
5. REVIEW (see Models): a last look at every winner's photo and numbers; it can drop a card. Then amz-images sends
   one photo per winner to Telegram (tg.py).

Every page goes to VISION. Until 2027-01-02 a phrase whose words were in 7+ organic titles failed with no model
(`prefilter`), and the count was never below those titles; the owner dropped both: the photos decide.

All five jobs deliver nothing (`--deliver local`, `--failure-deliver local`, 2026-12-05: a model's reply reached the
group twice when ChatGPT's weekly limit stopped Astra). The group gets only what the script sends with `tg.py`:
the cards and, when a person must act (Helium, the network, Telegram, database), one ⚠️ line at most once an hour
(`state/alerts.log` keeps the detail).

## Tools

- Browser: ego lite through `ego-browser` (skill `ego-browser`) on a Mac. On Windows (WSL2) and Linux, `_run.sh` runs the
  same tools in Chromium through Playwright (`tools/chromium.mjs`, 2026-12-10): one Chromium with a fixed profile
  (`~/amzhunter/browser/profile`, it keeps the Helium login), one tab per tool, extra launch flags from
  `config/browser.json` (`{"args": [...]}`). It runs headless: with a window and the screen asleep Chrome draws no
  frames, so clicks and screenshots hang (seen on the Mac). `tools/browser-window.sh` opens it on screen for a person.
  `AMZ_BROWSER=chromium` forces it on a Mac. Tested 2026-12-10 on the Mac from a fresh profile: Helium login and the
  Diamond account, the chart API, Cerebro by keyword and by ASIN, Amazon page 1 (ZIP set by itself), web images. Same
  day on Windows inside WSL2 Ubuntu (26.04), same steps, all passed; `browser-window.sh` drew its window there (WSLg).
- A Cerebro table page that will not turn after every try keeps the rows already read (owner, 2026-12-25; `state/cerebro-partial.log`):
  the search is spent, and a new one costs another of the 50. Helium not ready before a search (plan ended, logged out, network) is a
  WAIT (`tools/helium-wait.sh`): no attempt counts against the niche, and the group gets one line per outage a person must fix.
- A hung tab never recovers by itself: on 2026-12-27 every Helium step failed for 3 hours on the same dead page (`page.evaluate ...
  timed out`) while a new page worked. `openSpace()` in `common.js` now tests the tool's page first and replaces a dead one.
- Helium sometimes moves Cerebro to the dashboard of the login's Free account a few seconds after it opens (2026-12-22: 4
  tries in an hour waited for the search box there, and a niche failed). `openCerebro()` in `common.js` sees the wrong
  page, opens the dashboard of the bot's account and then Cerebro again, up to 3 times, before any search is made;
  after that it is a WAIT of 15 minutes, not a failed niche (2026-12-25).
- Amazon and web-image pages run in headless Chromium on a Mac too (owner, 2026-12-22), when Playwright is in
  `~/amzhunter/node_modules`; `_run.sh` picks it for `amazon-serp` and `product-image`, `AMZ_BROWSER=ego` forces ego lite.
  From 2026-12-17 ego lite answered no `Page.captureScreenshot`, not even for a blank page, with the screen on or off, and
  after a restart; Chromium on the same locked Mac did, with a window and without. Pages fell from about 680 a day to
  under 115. Helium stays in ego lite: one browser per Helium login, and its tools need no screenshot to work.
- A screen a tool did not expect (owner, 2026-12-10: some steps need judgment, a script alone gets them wrong): a fresh
  browser or a site change shows a welcome screen, a tour, a promo, a cookie banner, a question. `withHelp()` in
  `common.js` then numbers the visible buttons on a screenshot and a model (`SCREEN`, else `VISION1`, through
  `tools/screen-ask.sh`, prompt `prompts/unstick.md`) picks one action: click a number, Escape, wait, done, or human
  (a login, a code, any captcha or robot check, anything that buys or changes the account). It never types into a field.
  Up to 3 actions, then the script's own error stands. Used for Helium's account menu, Cerebro's search box, search
  start and filters panel (a fresh profile showed it collapsed: the model clicked "Show Filters"), Amazon's Deliver-to
  box and results. No screenshot = no model call (a model reading only the text guessed the same link 3 times). Every action is logged in `state/unstick.log`.
- One browser per Helium login (2026-12-10): a test sign-in of the same sub-user from another browser ended the Mac's
  ego session, and the bot's own logins then met a reCAPTCHA ("I'm not a robot") that only a person can tick in ego
  lite. Test installs use a different sub-user.
  While Helium's login page shows that reCAPTCHA (a visible box or challenge; the plain badge of every normal page does not count, 2027-01-02), `helium-ensure` sends no login at all and answers HUMAN at once
  (owner, 2026-12-10): before, every role run sent the form again every few minutes and each failed try made Helium more
  suspicious. The saved profile and "Remember Me" keep the session for days, so a login is rare.
- Never the Helium 10 MCP (owner, 2026-12-07): Helium is reached only through the bot's browser
  session, its pages and the calls the page itself makes (sv-history.sh).
- Several Helium accounts on one login (owner, 2027-01-02): `"accounts": [{"id": "...", "name": "..."}, ...]` in `.secrets/helium.json` shares
  the 50 searches between them (the one with fewer in the last 24 hours is next; one whose uses are spent rests an hour). The total stays 50.
- `~/amzhunter/tools/helium-ensure.sh` → `OK account=<account_name> id=<account_id> plan=Diamond` (signs in and
  switches to the account in `.secrets/helium.json` when needed)
- `~/amzhunter/tools/cerebro-export.sh "<niche>"` → `TOTAL <n>` + `CSV <path> rows=<n>` (reads every keyword with any search volume from the page; never use Cerebro's Export; `WAIT ...` exit 3 = no search made)
- `~/amzhunter/tools/sv-history.sh "<phrase>" ["<phrase>" ...]` → `OK <json> n=<k>`: `{phrase: [{month:"YYYY-MM", sv:N}]}`, the
  month's mean of Helium's weekly chart points; a keyword Helium has no chart for = `[]` (ego space `amzhunter sv-history`)
- `~/amzhunter/tools/cerebro-asin.sh "<ASIN,ASIN,...>" [min_sv] [max_rows]` → `TOTAL <n>` + `CSV <path> rows=<n>`
  (Cerebro reverse ASIN, up to 10 ASINs, highest search volume first; same ego space and lock as cerebro-export)
- `~/amzhunter/tools/amazon-serp.sh "<phrase>"` → `SERP <file> organic=<n> sponsored=<m> deliver_to=<place> shots=<k>`
  (each result has `img`, the main image URL; `shots` = PNGs in `~/amzhunter/serp/shots/<slug>-N.png`, every card carries a red
  number badge = its `pos`, sponsored ones `N AD`; up to 6 shots at 1280 px wide, widgets hidden). Keep ≥ 30 s between Amazon searches.
- `~/amzhunter/tools/serpapi-page.sh "<phrase>" <out.json>` (owner, 2027-01-02): page 1 from SerpApi with
  `fetch_page1.py`, one numbered sheet of the organic photos. `amazon-serp.sh` uses it first when
  `.secrets/serpapi.env` holds `SERPAPI_KEY=...`; one page = one SerpApi search. No key, or its searches spent: the browser.
- `config/hooks/amazon-page.sh "<phrase>" <out.json>` (optional, per install): another source of page 1, such as a search API. It writes
  the same JSON and prints the same `SERP` line; when it fails the browser does the page and `state/models.log` says why.
- An Amazon check page instead of results: `amazon-serp.sh` stops with `HUMAN: Amazon shows a check page (<type>) ...
  png=...` (exit 2) and the pipeline waits 15 min before the next search (`state/amazon-wait` counts the tries).
- Per-install hooks, all optional, in `~/amzhunter/config/hooks/` (install.sh never touches `config/`):
  `net-check.sh` (exit non-zero when the network is too slow for the browser), `net-reset.sh` (run when it is, and after
  an Amazon check page), `browser.js` (loaded after `common.js` in every browser tool; may define
  `onAmazonCheck(page, type, n, go)`, true = look at the page again), `doctor.sh` (extra checks for `tools/doctor.sh`).
  A failed net-check rests the role until its next run and one role at a time resets the network (two at once cut each other,
  2026-12-25). The group hears once, only after 30 minutes down (`state/net-down` = since when; `state/models.log` has each cut).
- `~/amzhunter/tools/product-image.sh "<phrase>"` → `IMAGES <json> candidates=<n> shots=<m>` (photos of the product outside Amazon:
  Bing Images, then Google Images, then eBay; top 12 badged 1..12 in `~/amzhunter/images/<slug>-web-N.png`; JSON
  `{phrase, engine, candidates:[{n,img,page,title}], shots}` at `~/amzhunter/images/<slug>-web.json`)
- `~/amzhunter/tools/cerebro-left.sh` → `<Cerebro searches left> <epoch the next is free>` (the 50 in any 24 hours)
- `~/amzhunter/tools/amazon-suggest.sh "<prefix>"` → Amazon US search suggestions, one a line
- `~/amzhunter/tools/fetch-image.sh <url> <out-file>` → `IMAGE <file>` (one image, max 10 MB / 30 s, `AMZ_CURL_OPTS` from `config/network.env` if set, checked to be
  an image; webp/avif become `.jpg`, so use the printed path) or `ERROR: ...` with exit 1
- Tool exit codes: 0 ok, 2 a person must act (`HUMAN: ...`), 1 error (`ERROR: ...`).
- Models: see "Models" above (chains in `config/models.env`). OpenCode Go key `OPENCODE_GO_API_KEY` in the profile
  `.env` (usage is dollars, 5-hour cap = 20% and weekly = 50% of the monthly allowance); a ChatGPT plan has one usage
  window for every ChatGPT model; a Claude plan (claude-<name>) through `claude -p` only.
  Never set ANTHROPIC_API_KEY.
- Database: `python3 ~/amzhunter/amzdb.py` (run it with no arguments for the command list).
- Helium login: `~/amzhunter/.secrets/helium.json`. Read it only inside ego-browser
  scripts and never print it.

## When the owner asks in chat

- add a niche → `python3 ~/amzhunter/amzdb.py seed "<niche>"`
- status → `python3 ~/amzhunter/amzdb.py stats`
- a niche's results again → `python3 ~/amzhunter/amzdb.py report "<niche>"`
- "did we search X?" → `python3 ~/amzhunter/amzdb.py seen "<text>"`
- never search a niche → `python3 ~/amzhunter/amzdb.py drop "<niche>"`
- never work on an area (cooking, baby products...) → add it as a line to `~/amzhunter/config/exclude.txt`
- Amazon check page: after the owner has continued it by hand in ego lite → `rm -f ~/amzhunter/state/amazon-wait`, then
  reply: تمام، البوت هيكمّل خلال 5 دقايق

Answer the owner in Egyptian Arabic.
