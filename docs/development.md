# Development

## How the plugin works

`plugin/kindledash.koplugin/main.lua` is a KOReader `WidgetContainer` plugin named `kindledash`.

- **Start-up:** it opens itself once per KOReader launch (`autostart`, on by default). The menu entry lives under tools → **Dashboard**. The Dispatcher action `kindledash_show` lets you bind it to a gesture.
- **Landscape:** `Dash:show()` remembers the current rotation, then broadcasts `SetRotationMode` so the file browser underneath re-lays itself out too. It creates a full-screen `InputContainer` (`self.view`). Closing restores the rotation. `flip` switches between clockwise and counter-clockwise.
- **Tabs:** `TABS` lists the tab bar entries (in swipe order). `buildPage()` draws the tab bar (`buildRail`; see **Tab bar** below), the header (`buildHeader`: title, subtitle, time, Wi-Fi, battery, gear) and the active page. Each builder `pageX(cw, ch)` gets the content width and height:

  | Builder | Tab |
  | --- | --- |
  | `pageToday` | clock, weather, details (AQI, humidity, wind, sun, next holiday), quote; tasks, notes preview, stocks |
  | `pageCalendar` | month grid with tithi, holidays, legend; tap → `showDayDetails` |
  | `pageTasks` | tasks list (via `taskList`) |
  | `pageStocks` | price rows + `Sparkline` |
  | `pageWeather` | now + 5-day forecast |
  | `pageNotes` | notes |

- **Redrawing:** `redraw(mode)` rebuilds the page. The minute tick only refreshes widgets registered with `self:clock(widget, update_fn)` (the big clock, the header time) in their own rectangle. Every 30 ticks it does a `"full"` refresh to clear ghosting.
- **Tab bar:** `tab_bar` is `"hidden"` by default or `"always"` for the original fixed rail. Hidden pages reclaim the rail and divider width. The left-edge handle or an eastward swipe starting within 36 design pixels reveals `buildRail()` in the same page's `OverlapGroup`. `view.handleEvent` intercepts overlay taps before child propagation to prevent click-through. Other horizontal swipes switch tabs cyclically; calendar months use arrows. `rail_open` survives page rebuilds, ticks and midnight; `rail_task` hides it after 10 seconds and is cancelled on selection, mode change, suspend or close. Only the transient rail blocks naps. All gestures mark activity through the existing 120-second awake window; it does not rely on touch waking the Kindle from kernel suspend (device-dependent and unverified on the PW4).
- **Storage:** `self:get(key, default)` / `self:put(key, value)` wrap `LuaSettings` (`koreader/settings/kindledash.lua`). Keys: `tasks`, `notes`, `weather`, `air`, `stocks`, `symbols`, `location`, `tab`, `tab_bar`, `autostart`, `clock24`, `wifi_off`, `flip`, `panchang_en`, `sleep_mode`, `saved_sleep_screen`. Holidays live in their own file, `settings/kindledash_holidays.lua`.
- **Version:** `_meta.lua` has `version`; `VERSION` in `main.lua` reads it for the gear title and the menu.
- **Updates:** `updateIfDue(manual, only)` works out which jobs are due (`weatherDue`, `stocksDue` using the trading session Yahoo reports), then:
  1. connects (switching Wi-Fi on in power-save mode);
  2. runs one request per UI tick, so taps still work;
  3. switches Wi-Fi off again (`wifi_off` skips this while `/tmp/dropbear_koreader.pid` is alive);
  4. redraws.

  Failures back off for 10 minutes (`RETRY_AFTER`). With sleep mode on, nothing updates automatically from 11 PM to 6 AM (`quietNight`).
- **Air quality:** `fetchAir()` (part of the weather job) asks Open-Meteo's air-quality API for the last 24 hours of pollutants. It averages each over its CPCB window (24 h; 8 h for O₃ and CO), maps it to a sub-index with the `CPCB` table, and stores the highest as `air.aqi` with its `category` and `dominant` pollutant.
- **Sleep mode:** `maybeNap()` → `napBlocker()` → `doNap()` → `kernel_nap(seconds)`, which sets the RTC wake alarm (`/sys/class/rtc/rtc1/wakealarm` on a PW4) and writes `mem` to `/sys/power/state`. The call returns after the wake-up, and the minute tick then runs. `/tmp/kindledash-naps.log` records naps, early wakes and blockers. Blockers include a running SSH server and an open transient tab bar, so with SSH on the log shows "SSH server running" rather than naps.
- **Phone editing:** `phone.lua` is loaded on demand. It serves plain HTML forms on port 8686 through KOReader's `SimpleTCPServer`, polled by `UIManager:insertZMQ`. Every URL starts with a random code; the server stops after 15 idle minutes, 20 bad codes, or Stop. On a Kindle it adds and removes an iptables rule for the port.
- **Kindle status bar:** on firmware 5.16+, `pause_status_bar()` pauses `JunoStatusBarDriver` while the dashboard is open, so its clock doesn't draw over the dashboard (see `AGENTS.md`).
- **Hindu calendar:** `panchang.lua` is pure Lua (no KOReader dependencies).
  - **Positions:** Sun from Meeus ch. 25; Moon from the main terms of Meeus ch. 47 (table 47.A).
  - **Sunrise:** −0.833° altitude.
  - **Sidereal:** Lahiri ayanamsa for sidereal signs.
  - **`P.day(y, m, d, lat, lon)`** returns:
    - `tithi`: 1–30 at sunrise;
    - `paksha`;
    - `month`: Purnimanta, 1 = Chaitra;
    - `adhik`: true when there's no sankranti between two new moons;
    - `samvat`, `special` (`purnima` / `amavasya` / `ekadashi`), plus Hindi and English names.

  The plugin caches results per day (`Dash:panchangDay`). A month takes about 0.2 s on a Paperwhite.

  To check changes, run `python3 tests/validate_panchang.py` (needs `pip install ephem` and `luajit`). It compares Moon and Sun longitudes, sunrise and tithi with PyEphem for 2026–2030.
- **Holidays:** `holidays.lua` is generated by `scripts/update-holidays.py` from Google's public "Holidays in India" ICS. Each entry is `{ name, is_public_holiday }` per date.
  - On the device, `fetchHolidays` re-downloads the ICS every 30 days as part of a normal update. It parses it with `parse_holidays` and stores it in `settings/kindledash_holidays.lua`.
  - `holidayData()` uses whichever copy is newer: the bundled file or the device's cache.
- **HTTPS:** `https_json(url, user_agent)` uses `ssl.https` with `verify = "peer"` and KOReader's `data/ca-bundle.crt`.
- **Icons:** glyphs from `fonts/nerdfonts/symbols.ttf` (Font Awesome `U+F0xx`, Weather Icons `U+E3xx`), drawn with `icon(glyph, size)`. `ICON` and `WMO` hold the mappings. KOReader's copy keeps the original Weather Icons codes as glyph names (`uniF00D` → `U+E30D`), which is how to find new ones with fontTools.

### Layout helpers

Sizes are written for a 1448 × 1072 landscape screen and scaled by `px(n)`.

| Helper | Use |
| --- | --- |
| `text(s, size, {style="b"/"i", color, max_width})` | one line, truncated with … |
| `textbox(s, size, width, {height, alignment})` | wrapped text |
| `icon(glyph, size, color)` | a glyph from the symbol font |
| `box(widget, w, h, "left"/"right"/"center")` | fixed-size cell |
| `topbox(widget, w, h)` | fixed-size area with the content at the top |
| `spread(width, left, right)` | left and right content on one row |
| `tappable(widget, on_tap, on_hold)` | make anything touchable |
| `caps(label)`, `small_button(label, cb, size)`, `hrule`, `vrule` | section label, button, lines |

Gotchas:
- KOReader's `VerticalGroup` / `HorizontalGroup` cache their size on the first `getSize()`. If you measure a group and then add children, call `group:resetLayout()`.
- `LeftContainer` / `CenterContainer` centre content vertically; use `topbox` to pin it to the top.

## Adding a tab or widget

1. Add `{ id = "mytab", label = _("My tab") }` to `TABS` and an icon to `ICON.mytab`. Six tabs fit comfortably; seven is the practical maximum.
2. Write `Dash:pageMytab(cw, ch)` and register it in `buildPage()`'s `builders` and `titles`.
3. For data:
   - add `Dash:fetchMything()` returning a table;
   - add a `mythingDue(now)` rule and a job in `updateIfDue`;
   - store it with `self:put("mything", data)`.

   Prefer HTTPS APIs without keys, and keep refreshes infrequent.
4. Run `scripts/test-emulator.sh` (it screenshots every tab in `tests/dashtest.koplugin/main.lua`; add yours to the tab list there) and check `test-output/*.png`.
5. Run `scripts/deploy.sh`, restart KOReader on the Kindle, then `scripts/screenshot.sh`.

Ideas from [kairothq/kindle-trmnl's catalog](https://github.com/kairothq/kindle-trmnl/tree/main/catalog):
- a habit tracker;
- a countdown;
- GitHub contributions;
- an ICS calendar feed on the Calendar tab (enter the secret URL on the Kindle, not in this repo).

## Testing without the Kindle

`scripts/test-emulator.sh` downloads KOReader's Linux desktop build (same version as the Kindle, `KO_VERSION`). It runs it headless in a Debian container with SDL's dummy video driver at the Kindle's resolution. With the test harness plugin (`tests/dashtest.koplugin`), it checks that:

- the dashboard opens on start, in landscape;
- every tab renders;
- a clock tick, a task toggle, the full task list and flipping the screen all work;
- closing restores the original rotation.

It also checks:
- AQI and a `USD/INR` currency pair arrive (skipped offline);
- the forecast starts today even when the data starts yesterday;
- phone editing end to end: a `curl` "phone" inside the container loads the page, adds a task, edits notes, gets 403 for a wrong code, and presses Stop;
- sleep mode: nights are clock-only, nap lengths for both modes, early wake, Off blocks naps (with a fake nap function, nothing suspends);
- hidden rail: reclaimed width, handle/edge reveal, no extra window or tap-through, tab selection, cyclic swipes, auto-hide and timer cancellation, tick/full/midnight preservation, and transient versus permanent rail nap blockers;
- KOReader's sleep-screen setting is restored on close.

It prints PASS/FAIL per step and saves screenshots to `test-output/`.

## CI and releases

`.github/workflows/ci.yml` runs on every push and pull request:
- Lua syntax and the globals allow-list;
- `bash -n` on the scripts;
- `tests/validate_panchang.py`;
- `scripts/test-emulator.sh` with Docker. The screenshots and log are uploaded as the `emulator-screenshots` artifact.

To release: bump `version` in `_meta.lua`, commit, run `scripts/release.sh`, and push the commit and tag. `.github/workflows/release.yml` checks the tag matches `_meta.lua` and publishes a GitHub Release with `kindledash-v<version>.zip` (the `kindledash.koplugin/` folder, without `defaults.lua`).

Options:

- `DASHTEST_EMPTY=1`: first-run state, with no tasks or notes.
- `DASHTEST_MONTH=8`: show the calendar 8 months ahead (six-week months).
- `DASHTEST_WAIT=20`: wait longer for the network.

Crashes appear in `test-output/log.txt` with a Lua traceback.

## Debugging on the Kindle

```bash
scripts/kindle-ssh.sh 'tail -50 /mnt/us/koreader/crash.log'          # KOReader log incl. plugin errors
scripts/kindle-ssh.sh 'cat /mnt/us/koreader/settings/kindledash.lua' # stored data and caches
scripts/screenshot.sh                                                # what's on screen now
```

- **SSH needs Wi-Fi.** In power-save mode, the dashboard leaves Wi-Fi on while KOReader's SSH server is running. If SSH was stopped, Wi-Fi is only on briefly during updates: start the SSH server from KOReader (close the dashboard first), or untick *Turn Wi-Fi off between updates*.
- **Restart after deploying.** KOReader loads plugins only at start-up: after deploying, restart KOReader (☰ → Exit → Restart KOReader).
- **Something broke after a deploy?** `scripts/rollback.sh` swaps back to the previous version; `scripts/deploy.sh v1.0.0` installs any tagged version.
- **Sleep mode:** `scripts/kindle-ssh.sh 'cat /tmp/kindledash-naps.log'`. While SSH is running the Kindle never naps, so to watch real naps, stop the SSH server and read the log afterwards.
