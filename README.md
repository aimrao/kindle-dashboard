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
| **Edit from your phone** | **Sleeping all night** (optional mode) |
| ![Edit from your phone](docs/img/phone.png) | ![Sleeping until 6 AM](docs/img/sleeping.png) |
| **Tab bar (revealed)** | **Always shown** (optional) |
| ![Tab bar overlay](docs/img/tab-bar.png) | ![Always-shown tab bar](docs/img/tab-bar-always.png) |

The tab bar is **Hidden** by default so content uses the extra width. Tap the **›** handle or swipe right from the left edge to reveal it over the page. Selecting a tab, tapping outside, or waiting 10 seconds closes it. Swipe left/right elsewhere to switch to the next/previous tab (wrapping at the ends); Calendar's arrows still change months. Gear → **Tab bar** switches between **Hidden** and **Always shown**, the original fixed-rail layout.

The tabs switch screens:

| Tab | Shows |
| --- | --- |
| **Today** | Big clock and today's tithi; weather with Indian AQI, humidity, wind, sunrise and sunset; the next public holiday; a daily quote; tasks, a notes preview and stocks |
| **Calendar** | Month view with Indian public holidays and festivals, plus the Hindu calendar: tithi for every day (Hindi or English), Amavasya / Purnima / Ekadashi marked, Hindu month and Vikram Samvat. Tap a day for details |
| **Tasks** | Tap to tick, hold to delete, add with the on-screen keyboard |
| **Stocks** | Up to 5 symbols, including indices and currency pairs such as USD/INR: price, day change, day and 52-week ranges, intraday line against the previous close |
| **Weather** | Now, with air quality, plus a 5-day forecast |
| **Notes** | Free text |

## Data and battery

- **Tasks and notes** are stored on the Kindle (`koreader/settings/kindledash.lua`); no network needed.
- **Hindu calendar (panchang)** is calculated on the Kindle, offline, from Sun and Moon positions:
  - tithi at sunrise for the weather location;
  - Purnimanta (North Indian / Hindi) months, including adhik months;
  - Vikram Samvat year.

  Checked against PyEphem for every day from 2026 to 2030 (`tests/validate_panchang.py`).
- **Holidays and festivals** come from Google's public "Holidays in India" calendar. Public holidays are shaded and bold; observances are gray. A copy covering 2021–2031 ships with the plugin, so it works offline. The Kindle refreshes it monthly during a normal update.
- **Weather:** [Open-Meteo](https://open-meteo.com), no key. Hourly, paused 12–6 AM (11 PM–6 AM with sleep mode on).
- **Air quality:** Open-Meteo's air-quality model, converted to India's National AQI (CPCB): 24-hour averages of PM2.5, PM10, NO₂ and SO₂, 8-hour averages of O₃ and CO; the AQI is the highest sub-index. Fetched with the weather.
- **Stocks:** Yahoo Finance's public chart endpoint, no key; it's unofficial and may change.
  - Every 15 min while the US market is open (8:00 PM–2:30 AM IST in winter, 7:00 PM–1:30 AM in summer); not 11 PM–6 AM with sleep mode on.
  - Once more after the close for closing prices.
  - Otherwise every 6 h, nothing more.
- **Wi-Fi off between updates** (default): Wi-Fi is switched on only for each update, then off again. It stays on while KOReader's SSH server is running, so remote access keeps working.
- All requests use certificate-verified HTTPS. The screen only refreshes the clock each minute, with a full refresh twice an hour to clear ghosting.
- **Battery:** without sleep mode the dashboard keeps the Kindle awake, which costs the most battery: expect a few days per charge. [Sleep mode](#sleep-mode) lets it sleep between clock updates.

## Sleep mode

Gear → **Sleep**, or the KOReader menu → Dashboard → **Sleep**:

| Mode | What it does |
| --- | --- |
| **Off** (default) | Always awake. Best on a charger |
| **Between clock updates** | Sleeps between the minute ticks, so the clock stays live day and night (a bedside clock). From 11 PM to 6 AM only the clock updates |
| **Between clock updates, and all night** | The same by day; from 11 PM it shows "Sleeping until 6:00 AM" and sleeps straight through, with the clock stopped |

- Press the power button to use it. It stays awake for 2 minutes after you last touch it, then sleeps again.
- It never sleeps while charging, while the SSH server or phone editing is running, while a dialog or transient tab bar is open, or during an update. A permanently shown tab bar does not block sleep. Taps and swipes restart the 2-minute awake window; whether a touch wakes a suspended Kindle depends on the device (not verified on the PW4); it wakes at its next scheduled alarm (normally the next minute; 06:00 at night in deep mode) or with the power button.
- How it works: the same approach as TRMNL's Kindle client. It sets the Kindle's real-time-clock alarm and suspends to RAM; the e-ink keeps the dashboard on screen. `/tmp/kindledash-naps.log` on the Kindle records each nap.

## Edit from your phone

Gear → **Edit from phone** shows a QR code. Scan it with a phone on the **same Wi-Fi** and a web page opens: add, tick and delete tasks, edit notes, change stocks or the weather location. Changes appear on the Kindle straight away. No app, account or cloud.

- The address holds a random code that changes each time; 20 wrong codes stop the server.
- The Kindle opens port 8686 in its firewall only while editing, and closes it again when you tap **Stop editing** or after 15 minutes without changes.
- Wi-Fi stays on and the Kindle doesn't sleep while editing.

## Versions and updates

The version shows in the gear menu's title and in the KOReader menu (Dashboard → Version).

```bash
scripts/deploy.sh              # deploy your working copy
scripts/deploy.sh v1.1.0       # deploy a released version (any git tag or commit)
scripts/rollback.sh            # switch back to the previous deploy (run again to switch forward)
```

Each deploy keeps the version it replaces in `koreader/kindledash-backup/` on the Kindle. Restart KOReader after either command.

Every tag `vX.Y.Z` becomes a [GitHub Release](../../releases) with `kindledash-vX.Y.Z.zip`. To install one without these scripts, unzip it (it contains `kindledash.koplugin/`) into `koreader/plugins/` on the Kindle (USB or `scp`) and restart KOReader. GitHub Actions also checks every push: Lua syntax, no stray globals, shell syntax, the panchang maths against PyEphem, and the full emulator test.

## Using it on the Kindle

It opens automatically when KOReader starts, turning the screen to landscape, and restores the previous orientation when closed.

| To do this | Do this |
| --- | --- |
| Switch screens | Swipe left/right, or tap **›** (or swipe right from the left edge), then tap a tab |
| Options | Tap the gear (top right): Refresh now, Edit from phone, Tab bar, Edit stocks, Weather location, Wi-Fi mode, Sleep, Flip screen, Close |
| Close | Gear → **Close dashboard**, or hold any empty area |
| Reopen | KOReader top menu → tools (wrench) → **Dashboard → Open dashboard** |
| Change stocks | Gear → **Edit stocks**, e.g. `IBM, AAPL, RELIANCE.NS, ^GSPC, USD/INR` (any Yahoo Finance symbol; `USD/INR`-style currency pairs too) |
| Edit from your phone | Gear → **Edit from phone**, then scan the QR code |

The **Dashboard** menu in KOReader also has:
- Edit from phone
- Version
- Tab bar: Hidden / Always shown
- Open when KOReader starts
- Stocks
- Weather location
- Sleep
- Turn Wi-Fi off between updates
- Hindu calendar in English
- 24-hour clock
- Flip landscape direction

### Troubleshooting

| Problem | Fix |
| --- | --- |
| The clock is a minute off | The Kindle has a made-up time zone such as `GMT+05:29`, from setting the time by hand. Run `scripts/set-timezone.sh` (uses your computer's UTC offset, or pass one: `+05:30`), then restart KOReader |
| The Kindle's own clock appears sideways in a corner | Its firmware 5.16+ status bar draws over KOReader. The dashboard pauses it while open; restart KOReader if you still see it |
| Nothing changed after a deploy | Restart KOReader: it loads plugins only at start-up |
| No AQI or new stock yet | It arrives with the next update; gear → **Refresh now** fetches everything at once |

More in the [debugging playbook](.github/skills/kindle-dashboard/SKILL.md#playbook-c-debug-on-the-device).

## Repository layout

| Path | What it is |
| --- | --- |
| `docs/setup.md` | **Start here:** identify the Kindle, jailbreak (SpiderCat), install KOReader, SSH, install the dashboard |
| `plugin/kindledash.koplugin/` | The KOReader plugin: `main.lua` (UI, data, sleep), `phone.lua` (phone editing page), `panchang.lua` (Hindu calendar maths), `holidays.lua` (bundled holidays), `quotes.lua`, `_meta.lua` (name, version), `defaults.example.lua` (personal defaults template) |
| `scripts/setup-ssh.sh` | First-time SSH key setup with the Kindle; `--verify` confirms password-less login is off |
| `scripts/update-holidays.py` | Regenerate the bundled `holidays.lua` from Google's calendar |
| `scripts/deploy.sh` | Copy the plugin (working copy or a git tag) to the Kindle over SSH, keep the previous one, verify checksums |
| `scripts/rollback.sh` | Swap the Kindle back to the previously deployed version |
| `scripts/release.sh` | Tag a release from the version in `_meta.lua` |
| `scripts/set-timezone.sh` | Give the Kindle an exact UTC offset (fixes a clock that's a minute off) |
| `scripts/screenshot.sh` | Save what the Kindle is showing as a PNG |
| `scripts/kindle-ssh.sh` | Shell on the Kindle, or run one command |
| `scripts/test-emulator.sh` | Headless test in KOReader's desktop build (Podman/Docker): screenshots of every tab + pass/fail |
| `tests/` | Test harness plugin, sample data, container runner, `validate_panchang.py` (PyEphem check) |
| `.github/workflows/` | CI on every push (`ci.yml`) and GitHub Releases from tags (`release.yml`) |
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

- [usetrmnl/trmnl-kindle](https://github.com/usetrmnl/trmnl-kindle) (MIT): jailbreak and TRMNL-on-Kindle guide, and the real-time-clock sleep approach.
- [kairothq/kindle-trmnl](https://github.com/kairothq/kindle-trmnl): the sideways layout with a tab rail and tappable widgets. This project runs everything on the Kindle instead of a server.
- [usetrmnl/trmnl-koreader](https://github.com/usetrmnl/trmnl-koreader) (MIT): the keep-awake and Kindle Wi-Fi handling patterns.
- [KOReader](https://github.com/koreader/koreader): its bundled Nerd Font (Font Awesome and Weather Icons) provides the icons.
- [KindleModding](https://kindlemodding.org): SpiderCat jailbreak, KPM.
- Jean Meeus, *Astronomical Algorithms*: the Sun and Moon formulas behind the panchang.
- India's Central Pollution Control Board: the National AQI breakpoints.

Jailbreaking is at your own risk. Stock prices are for information only and may be delayed.

## License

[MIT](LICENSE). `holidays.lua` holds public holiday dates and names from Google's public "Holidays in India" calendar.
