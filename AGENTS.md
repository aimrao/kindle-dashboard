# AGENTS.md: guide for AI coding agents

Read this first. It's everything you need to understand, change, test, deploy and debug this project without looking anywhere else. Deeper detail is in `docs/`.

## What this is

A **self-contained e-ink dashboard for a jailbroken Kindle**, written as a **KOReader plugin** in Lua.
- **Runs on the Kindle:** no server and no companion computer.
- **Layout:** landscape, with a tab rail on the left: **Today, Calendar, Tasks, Stocks, Weather, Notes**.
- **Network:** fetches over HTTPS on a battery-friendly schedule:
  - weather from Open-Meteo;
  - stocks from Yahoo Finance;
  - Indian holidays from Google's public calendar ICS.
- **Hindu calendar (panchang):** computed offline on the device.

The reference device is a Kindle Paperwhite 10th gen (PW4) on firmware 5.18.1.1.1 (SpiderCat jailbreak). It runs KOReader v2026.07.1 on LuaJIT 2.1 (armv7) with an 8-bit grayscale 1072 × 1448 screen; the dashboard rotates it to landscape (1448 × 1072).

## Golden rules

1. **Never commit secrets or personal data.**
   - Git-ignored: `.env` (Kindle IP), `plugin/kindledash.koplugin/defaults.lua` (personal location and symbols), SSH keys, `test-output/`, `screenshots/`.
   - The repo is public: keep personal locations, IPs, names and emails out of code, docs, fixtures and screenshots.
2. **Test before deploying.**
   - Run `scripts/test-emulator.sh` and look at the PNGs in `test-output/` (open them, don't just read PASS).
   - For changes to `panchang.lua`, also run `tests/validate_panchang.py`.
3. **Respect the device.**
   - E-ink, so avoid needless full refreshes.
   - Battery: don't add frequent network polling; keep Wi-Fi power-save semantics.
   - The UI thread blocks during HTTPS calls: keep requests few and small, and run one per UI tick.
4. **Keep SSH safe.** Never enable or ask for KOReader's "Login without password" except during the first-time setup in `docs/setup.md`, and switch it back off afterwards.
5. **Never suggest factory-resetting or updating the Kindle firmware.** It can make the jailbreak impossible.
6. **Restart after deploying.** KOReader loads plugins only at start-up: after `scripts/deploy.sh`, the user must restart KOReader (☰ → Exit → Restart KOReader).

## Repository map

| Path | Purpose |
| --- | --- |
| `plugin/kindledash.koplugin/main.lua` | The plugin: UI (tabs, widgets), data fetching and scheduling, settings, menus |
| `plugin/kindledash.koplugin/panchang.lua` | Pure-Lua Hindu calendar maths (Meeus Sun/Moon, sunrise, tithi, months, Vikram Samvat) |
| `plugin/kindledash.koplugin/holidays.lua` | Generated: Indian holidays and festivals 2021–2031 (`scripts/update-holidays.py`) |
| `plugin/kindledash.koplugin/quotes.lua` | Bundled daily quotes |
| `plugin/kindledash.koplugin/defaults.example.lua` | Template for personal defaults (`defaults.lua`, git-ignored) |
| `scripts/common.sh` | Shared SSH settings (reads `.env`) |
| `scripts/setup-ssh.sh` | First-time key setup with the Kindle; `--verify` checks password-less login is off |
| `scripts/deploy.sh` | Syntax-check, copy the plugin to the Kindle, verify checksums |
| `scripts/screenshot.sh` | Grab the Kindle's framebuffer as PNG |
| `scripts/kindle-ssh.sh` | Shell / run a command on the Kindle |
| `scripts/test-emulator.sh` | Headless KOReader (desktop build, same version) in Podman/Docker: opens the dashboard, exercises every tab, screenshots, PASS/FAIL |
| `scripts/update-holidays.py` | Regenerate `holidays.lua` from Google's "Holidays in India" ICS |
| `tests/dashtest.koplugin/` | Test-harness plugin driven by `DASHTEST` env vars (only active in the emulator) |
| `tests/run-in-container.sh` | Runs inside the container |
| `tests/fixtures/kindledash.lua` | Sample tasks and notes for screenshots |
| `tests/validate_panchang.py`, `tests/panchang_dump.lua` | Compare `panchang.lua` with PyEphem day by day |
| `docs/setup.md` | Stock Kindle → jailbreak → KOReader → SSH → dashboard, including troubleshooting |
| `docs/ssh.md` | SSH details |
| `docs/development.md` | Architecture, helpers, data flow, how to add tabs and widgets |
| `.github/skills/kindle-dashboard/SKILL.md` | Task playbooks for agents (setup, feature, debug, release) |

## Commands

```bash
cp .env.example .env                       # once: set KINDLE_HOST
scripts/setup-ssh.sh [--verify]            # once per computer / Kindle
scripts/test-emulator.sh                   # full UI test (≈2 min first run, then ≈1 min)
DASHTEST_EMPTY=1 scripts/test-emulator.sh  # first-run state (no tasks/notes)
DASHTEST_MONTH=5 scripts/test-emulator.sh  # calendar 5 months ahead
python3 tests/validate_panchang.py         # needs: pip install ephem; luajit
scripts/update-holidays.py                 # refresh bundled holidays
scripts/deploy.sh                          # then restart KOReader on the Kindle
scripts/screenshot.sh [out.png]
scripts/kindle-ssh.sh 'tail -80 /mnt/us/koreader/crash.log'
luac -p plugin/kindledash.koplugin/*.lua   # quick syntax check (Lua 5.4 luac is fine for LuaJIT code without goto/int division)
```

## Architecture in one page

- **Plugin object:** `Dash` (a `WidgetContainer`, name `kindledash`). It loads once per KOReader run and auto-opens on start (`autostart` setting) via `Dash:show()`.
- **Showing it:** `Dash:show()` saves the current rotation and broadcasts `SetRotationMode` to landscape, so the file browser underneath re-lays itself out too. It then shows a full-screen `InputContainer` (`self.view`).
  - Closing restores the rotation and Wi-Fi state.
  - Holding any empty area closes it, as does gear → Close dashboard.
- **Building pages:**
  - `buildPage()` builds `buildRail` (tabs), `buildHeader` (title, subtitle, time, Wi-Fi, battery, gear → `showControls`) and one `pageX(cw, ch)` builder: `pageToday`, `pageCalendar`, `pageTasks`, `pageStocks`, `pageWeather`, `pageNotes`.
  - `redraw(mode)` rebuilds everything; it's cheap.
- **Timers:**
  - Each minute `onTick` updates only the widgets registered with `self:clock(widget, update)`, refreshing just their rectangle.
  - Every 30 ticks it does a `"full"` refresh to clear ghosting.
  - At midnight it rebuilds everything.
- **Data and scheduling:**
  - `updateIfDue(manual, only)` collects due jobs:
    - `weatherDue`: hourly, paused 00–06;
    - `stocksDue`: every 15 min while the US market is open, per Yahoo's `currentTradingPeriod`; once after the close; otherwise every 6 h;
    - `holidaysDue`: every 30 days.
  - It connects (in power-save mode it switches Wi-Fi on), runs one job per `UIManager:nextTick`, then switches Wi-Fi off (not while KOReader's SSH server runs) and redraws.
  - Failures back off 10 min.
- **Storage:** `self:get/put` → `LuaSettings` in `koreader/settings/kindledash.lua`. Keys: `tasks`, `notes`, `weather`, `stocks`, `symbols`, `location`, `tab`, `autostart`, `clock24`, `wifi_off`, `flip`, `panchang_en`. Holidays are cached separately in `kindledash_holidays.lua`.
- **Panchang:** `Dash:panchangDay(y, m, d)` (memoised) → `panchang.lua` `P.day(...)` returns:
  - `tithi`: 1–30 at sunrise;
  - `paksha`;
  - `month`: Purnimanta, 1 = Chaitra;
  - `adhik`, `samvat`, `special`;
  - Hindi and English names.
- **Icons:** glyphs from KOReader's bundled `fonts/nerdfonts/symbols.ttf` (Font Awesome `U+F0xx`, Weather Icons `U+E3xx`), via `icon(glyph, size)`. Devanagari renders through KOReader's font fallback (Noto Sans Devanagari).

## KOReader / LuaJIT gotchas (learned the hard way)

- **Group size caching:** `VerticalGroup` / `HorizontalGroup` cache their size on the first `getSize()`. If you measure a group and then insert children, call `group:resetLayout()`, or painting crashes (`verticalgroup.lua:51: attempt to index a nil value`).
- **Container alignment:** `LeftContainer` / `CenterContainer` centre content vertically. Use the `topbox(widget, w, h)` helper to pin to the top.
- **`_` is gettext:** never use `_` as a loop variable in a loop body that calls `_()`. Use `_i` instead.
- **No globals:** check with `luac -l -p main.lua | grep SETTABUP`; only standard library globals should appear.
- **Text widths:** `TextWidget` truncates with `max_width`; use `TextBoxWidget` for wrapping. Sizes in this code are pixels at a 1448-wide design, scaled by `px()`; fonts are converted from pixels by `face()`.
- **Working directory:** KOReader runs from its install directory: `data/ca-bundle.crt` is the CA bundle path, and plugin files are found via `PLUGIN_DIR`.
- **Timers:** use `UIManager:scheduleIn` / `nextTick`; never busy-wait. Keep work per tick short.
- **Kindle Wi-Fi:** `lipc-get-prop com.lab126.wifid cmState` == `CONNECTED`. On: `lipc-set-prop com.lab126.cmd wirelessEnable 1; lipc-set-prop com.lab126.wifid enable 1`, then poll. Off: `NetworkMgr:turnOffWifi()`.
- **Staying awake:** set `PluginShare.pause_auto_suspend` and `PluginShare.keepalive`, call `UIManager:preventStandby()`, and run `lipc-set-prop com.lab126.powerd preventScreenSaver 1`.
- **Emulator quirks:** it has no battery or `lipc`, so battery is hidden and Wi-Fi uses `NetworkMgr`. On a fresh profile it can show a "rendered in color" notice; `tests/run-in-container.sh` pre-sets `color_rendering = false`.

## Verification checklist before you say "done"

1. `luac -p` on changed Lua files, `bash -n` on changed shell scripts.
2. `scripts/test-emulator.sh` prints PASS, and you've **looked at** the relevant screenshots. Use `DASHTEST_EMPTY=1` or `DASHTEST_MONTH=…` when relevant.
3. `tests/validate_panchang.py` if `panchang.lua` changed.
4. If a Kindle is reachable: `scripts/deploy.sh`. Ask the user to restart KOReader, then `scripts/screenshot.sh` and check `crash.log`.
5. Docs updated (`README.md`, `docs/development.md`, this file) if behaviour, settings or files changed.
6. `git status` shows no `.env`, `defaults.lua`, keys or test output; run the sensitive-data grep in the skill's release playbook.

## Data sources

| Source | Notes |
| --- | --- |
| **Open-Meteo** (`api.open-meteo.com`, `geocoding-api.open-meteo.com`) | Free, no key |
| **Yahoo Finance chart API** (`query1.finance.yahoo.com/v8/finance/chart/<SYM>?range=1d&interval=15m`) | Unofficial, no key; send a browser-like User-Agent. If it breaks, Finnhub (free key) is the fallback plan |
| **Google public calendar** "Holidays in India" ICS (`en.indian#holiday@group.v.calendar.google.com`) | Public holidays vs observances via `DESCRIPTION: Public holiday` |
| **Panchang** | Computed; no network |

## Credits / provenance

All code here was written for this project. Ideas came from:
- `usetrmnl/trmnl-kindle` (MIT);
- `kairothq/kindle-trmnl` (sideways tab layout);
- `usetrmnl/trmnl-koreader` (MIT; keep-awake and Kindle Wi-Fi handling via the same standard KOReader/`lipc` calls that KOReader's Keep-alive plugin uses).

The jailbreak itself is KindleModding's SpiderCat; its files are downloaded on the Kindle, not shipped here. `holidays.lua` is generated from Google's public holiday calendar (dates and names only).
