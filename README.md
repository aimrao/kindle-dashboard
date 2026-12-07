# Kindle Dashboard

A self-contained landscape e-ink dashboard for a jailbroken Kindle, built as a KOReader plugin. Everything runs on the Kindle itself: no server, no computer, no TRMNL licence.

This repository has everything: the jailbreak and setup guide, the plugin, deploy, screenshot and SSH scripts, a headless emulator test, and a guide plus skill for AI coding agents.

**New here?** Follow **[docs/setup.md](docs/setup.md)**, from a stock Kindle to the dashboard in about 30–60 minutes.

| Today | Stocks |
| --- | --- |
| ![Today](docs/img/today.png) | ![Stocks](docs/img/stocks.png) |
| **Calendar** (Hindi) | **Calendar** (English option) |
| ![Calendar](docs/img/calendar.png) | ![Calendar in English](docs/img/calendar-english.png) |
| **Weather** | **Day details** |
| ![Weather](docs/img/weather.png) | ![Day details](docs/img/day-details.png) |

The tabs on the left edge switch screens:

| Tab | Shows |
| --- | --- |
| **Today** | Big clock, today's tithi and festival, current weather, tasks, stock summary, daily quote |
| **Calendar** | Month view with Indian public holidays and festivals, plus the Hindu calendar: tithi for every day (Hindi or English), Amavasya / Purnima / Ekadashi marked, Hindu month and Vikram Samvat. Tap a day for details |
| **Tasks** | Tap to tick, hold to delete, add with the on-screen keyboard |
| **Stocks** | Up to 5 symbols: price, day change, intraday line against the previous close |
| **Weather** | Now, plus a 5-day forecast |
| **Notes** | Free text |

## Data and battery

- **Tasks and notes** are stored on the Kindle (`koreader/settings/kindledash.lua`); no network needed.
- **Hindu calendar (panchang)** is calculated on the Kindle, offline, from Sun and Moon positions:
  - tithi at sunrise for the weather location;
  - Purnimanta (North Indian / Hindi) months, including adhik months;
  - Vikram Samvat year.

  Checked against PyEphem for every day from 2026 to 2030 (`tests/validate_panchang.py`).
- **Holidays and festivals** come from Google's public "Holidays in India" calendar. Public holidays are shaded and bold; observances are gray. A copy covering 2021–2031 ships with the plugin, so it works offline. The Kindle refreshes it monthly during a normal update.
- **Weather:** [Open-Meteo](https://open-meteo.com), no key. Hourly, paused 00:00–06:00.
- **Stocks:** Yahoo Finance's public chart endpoint, no key; it's unofficial and may change.
  - Every 15 min while the US market is open (8:00 PM–2:30 AM IST in winter, 7:00 PM–1:30 AM in summer).
  - Once more after the close for closing prices.
  - Otherwise every 6 h, nothing more.
- **Wi-Fi off between updates** (default): Wi-Fi is switched on only for each update, then off again. It stays on while KOReader's SSH server is running, so remote access keeps working.
- All requests use certificate-verified HTTPS. The screen only refreshes the clock each minute, with a full refresh twice an hour to clear ghosting.
- The dashboard keeps the Kindle awake while it's open, which costs the most battery. Expect a few days per charge; keep it on a charger for an always-on display.

## Using it on the Kindle

It opens automatically when KOReader starts, turning the screen to landscape, and restores the previous orientation when closed.

| To do this | Do this |
| --- | --- |
| Switch screens | Tap a tab on the left |
| Options | Tap the gear (top right): Refresh now, Edit stocks, Weather location, Wi-Fi mode, Flip screen, Close |
| Close | Gear → **Close dashboard**, or hold any empty area |
| Reopen | KOReader top menu → tools (wrench) → **Dashboard → Open dashboard** |
| Change stocks | Gear → **Edit stocks**, e.g. `IBM, GTLB, SNDK, AAPL, RELIANCE.NS, ^GSPC` (any Yahoo Finance symbol) |

The **Dashboard** menu in KOReader also has:
- Open when KOReader starts
- Stocks
- Weather location
- Turn Wi-Fi off between updates
- Hindu calendar in English
- 24-hour clock
- Flip landscape direction

## Repository layout

| Path | What it is |
| --- | --- |
| `docs/setup.md` | **Start here:** identify the Kindle, jailbreak (SpiderCat), install KOReader, SSH, install the dashboard |
| `plugin/kindledash.koplugin/` | The KOReader plugin: `main.lua` (UI, data), `panchang.lua` (Hindu calendar maths), `holidays.lua` (bundled holidays), `quotes.lua`, `defaults.example.lua` (personal defaults template) |
| `scripts/setup-ssh.sh` | First-time SSH key setup with the Kindle; `--verify` confirms password-less login is off |
| `scripts/update-holidays.py` | Regenerate the bundled `holidays.lua` from Google's calendar |
| `scripts/deploy.sh` | Copy the plugin to the Kindle over SSH and verify checksums |
| `scripts/screenshot.sh` | Save what the Kindle is showing as a PNG |
| `scripts/kindle-ssh.sh` | Shell on the Kindle, or run one command |
| `scripts/test-emulator.sh` | Headless test in KOReader's desktop build (Podman/Docker): screenshots of every tab + pass/fail |
| `tests/` | Test harness plugin, sample data, container runner, `validate_panchang.py` (PyEphem check) |
| `docs/` | [Setup](docs/setup.md) · [SSH access](docs/ssh.md) · [Development & adding widgets](docs/development.md) |
| `AGENTS.md`, `.github/skills/kindle-dashboard/` | Guide and task playbooks for AI coding agents (Copilot, Claude Code, Codex, Cursor…); `CLAUDE.md` and `.github/copilot-instructions.md` point to them |

## Quick start (development)

```bash
cp .env.example .env              # set KINDLE_HOST (KOReader shows it when you start its SSH server)
scripts/setup-ssh.sh              # once per computer/Kindle (see docs/ssh.md)
cp plugin/kindledash.koplugin/defaults.example.lua plugin/kindledash.koplugin/defaults.lua   # optional: your city, stocks
scripts/test-emulator.sh          # render + exercise every tab locally; screenshots in test-output/
scripts/deploy.sh                 # copy to the Kindle, then restart KOReader on the device
scripts/screenshot.sh             # check the result
```

`.env` and `defaults.lua` are git-ignored, so your IP and location never end up in the repository.

## Working with an AI assistant

Open the repo in any coding agent and describe what you want: "add an air-quality widget", "why didn't stocks update?", "set up my new Kindle". `AGENTS.md` and the `kindle-dashboard` skill give the agent:
- the architecture, rules and KOReader gotchas;
- the commands, and the test and verify loop.

So it can make, test and deploy changes without outside context.

## Credits

Built on top of, and inspired by:

- [usetrmnl/trmnl-kindle](https://github.com/usetrmnl/trmnl-kindle) (MIT): jailbreak and TRMNL-on-Kindle guide.
- [kairothq/kindle-trmnl](https://github.com/kairothq/kindle-trmnl): the sideways layout with a tab rail and tappable widgets. This project runs everything on the Kindle instead of a server.
- [usetrmnl/trmnl-koreader](https://github.com/usetrmnl/trmnl-koreader) (MIT): the keep-awake and Kindle Wi-Fi handling patterns.
- [KOReader](https://github.com/koreader/koreader): its bundled Nerd Font (Font Awesome and Weather Icons) provides the icons.
- [KindleModding](https://kindlemodding.org): SpiderCat jailbreak, KPM.
- Jean Meeus, *Astronomical Algorithms*: the Sun and Moon formulas behind the panchang.

Jailbreaking is at your own risk. Stock prices are for information only and may be delayed.

## License

[MIT](LICENSE). `holidays.lua` holds public holiday dates and names from Google's public "Holidays in India" calendar.
