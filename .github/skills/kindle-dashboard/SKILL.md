---
name: kindle-dashboard
description: Use for any work on this Kindle e-ink dashboard (KOReader plugin). Covers setting up or jailbreaking a Kindle, installing KOReader, SSH setup, deploying and rolling back, adding or changing tabs/widgets/data sources, the Hindu calendar (panchang) and Indian holidays, stocks, weather and air quality, phone editing, sleep mode and battery, clock or time-zone problems, debugging crashes or blank screens on the device, CI, and tagging a release.
---

# Kindle Dashboard skill

Read `AGENTS.md` at the repo root first. It covers the golden rules, the file map, the architecture and KOReader gotchas. This skill gives step-by-step playbooks. Pick the one that matches the request.

Talk plainly with the user. Some steps can only be done by hand on the Kindle; mark those clearly, ask for one at a time, and wait for confirmation.

## Playbook A: set up a Kindle from scratch

Follow `docs/setup.md` in order:
1. **Identify:** ask for the firmware version and the first 8 serial characters (Settings → Device options → Device info). Keep Airplane Mode on until the jailbreak.
2. **Choose:** use the table in `docs/setup.md` §2, and tell the user to confirm on the KindleModding wizard. If there's no method, stop: keep Airplane Mode on and wait.
3. **Jailbreak (user, on the Kindle):** SpiderCat from the Kindle browser at `kindlemodding.org/spidercat`, with **Wi-Fi on until it reboots**. Stuck at `executing` means no Wi-Fi.
4. **KOReader (user):** `;kpm update`, then `;kpm install koreader` in the home search bar.
5. **SSH:** have the user start KOReader's SSH server with "Login without password", then you run:
   1. `cp .env.example .env` and set `KINDLE_HOST`;
   2. `scripts/setup-ssh.sh`;
   3. ask the user to switch to "Login with key only";
   4. `scripts/setup-ssh.sh --verify`. It must pass.
6. **Dashboard:** run `scripts/test-emulator.sh`, then `scripts/deploy.sh`. The user restarts KOReader; then you run `scripts/screenshot.sh` and look at the image.
7. **Personal defaults (optional):** copy `defaults.example.lua` to `defaults.lua` (git-ignored), set the city, stocks and sleep mode, and redeploy.
8. **Clock check:** compare the dashboard's clock with a phone. If it's a minute off, run `scripts/set-timezone.sh` and have the user restart KOReader.

If USB is needed and the computer doesn't see the Kindle, suspect a charge-only cable before anything else. `ioreg -p IOUSB` (macOS) or `lsusb` should list an Amazon device (vendor 0x1949).

## Playbook B: add or change a feature

1. **Locate:** find the builder (`pageToday`, `pageCalendar`, …) or the data function (`fetchWeather`, `fetchStocks`, `fetchHolidays`, `panchang.lua`). Read the surrounding code and copy its patterns.
2. **New tab:**
   - add it to `TABS` and an icon to `ICON`;
   - write `Dash:pageX(cw, ch)`;
   - register it in `buildPage()` (`builders`, `titles`);
   - add its id to the tab list in `tests/dashtest.koplugin/main.lua`, and update the swipe-order assertions there (`TABS` order is the swipe order, wrapping at the ends).
   - Builders get `cw`, which is wider when the tab bar is hidden (the default): test the layout in both tab bar modes.
3. **New data:**
   - `fetchX()` returns a plain table; store it with `self:put("x", data)`;
   - add `xDue(now)` with a conservative interval and a job in `updateIfDue`.
   - Prefer free HTTPS APIs without keys, and keep payloads small (the UI blocks during a request).
   - Never put API keys in the repo; if one is unavoidable, read it from a setting the user enters on the Kindle.
4. **Layout:**
   - Use the helpers: `text`, `textbox`, `icon`, `box`, `topbox`, `spread`, `tappable`, `small_button`, `caps`, `hrule` / `vrule`.
   - Sizes are pixels on a 1448 × 1072 design: wrap numbers in `px()`.
   - Grays: `BLACK`, `DARK`, `LIGHT`, `SHADE`.
   - Call `resetLayout()` after inserting into a group you've already measured.
5. **Settings:** add a menu entry in `addToMainMenu` and, if it's handy on the device, in `showControls`. Document new keys in `AGENTS.md` and `docs/development.md`.
   - **Gestures:** `view.handleEvent` in `Dash:show()` sees every gesture first. It records `last_touch` (the awake window), handles horizontal swipes (`onTabSwipe`) and, while the transient tab bar is open, swallows taps so they never reach the page underneath. Anything that must keep the Kindle awake belongs in `napBlocker()`; any new timer must be cancelled in `stopTimers()` / `onSuspend()` / close.
6. **Verify:** run the checklist in `AGENTS.md`. Always **open the screenshots** and check:
   - text clipping or overlap;
   - vertical alignment;
   - the empty state (`DASHTEST_EMPTY=1`);
   - a long month (`DASHTEST_MONTH`) if the calendar changed.
7. **Deploy:** `scripts/deploy.sh`, then the user restarts KOReader, then `scripts/screenshot.sh`.

Icon glyphs: KOReader's `fonts/nerdfonts/symbols.ttf` holds Font Awesome 4 at their usual codepoints (`U+F0xx`–`U+F2xx`) and Weather Icons at `U+E300`–`U+E3E3`. Weather Icons keep their original codes as glyph names (`uniF00D` → `U+E30D`). To check a glyph exists:

```bash
python3 -c "from fontTools.ttLib import TTFont as F; c=F('<ko>/fonts/nerdfonts/symbols.ttf').getBestCmap(); print(0xF111 in c)"
```

Here `<ko>` is `.cache/koreader-*/lib/koreader` after one emulator run.

## Playbook C: debug on the device

| Symptom | Check / fix |
| --- | --- |
| Scripts can't connect | KOReader's SSH server isn't running, the Kindle is off Wi-Fi, or `KINDLE_HOST` changed (the SSH popup shows the IP) |
| Dashboard didn't change after deploy | KOReader wasn't restarted (plugins load at start-up) |
| Dashboard doesn't appear | `scripts/kindle-ssh.sh 'grep -n -i "kindledash\|error" /mnt/us/koreader/crash.log \| tail -30'`; check the "Open when KOReader starts" setting |
| Crash or blank screen after a change | Read the traceback in `crash.log`; reproduce with `scripts/test-emulator.sh` (same KOReader version), fix, test, redeploy |
| Data not updating | Look at `/mnt/us/koreader/settings/kindledash.lua` (`weather.at`, `stocks.at`), the last error in `crash.log` (`kindledash:` lines), and whether Wi-Fi power-save is on. In the emulator, fetches use the computer's network |
| Wrong tithi or month | Run `tests/validate_panchang.py`; check the location (sunrise depends on it) and remember tithi is taken at sunrise. Compare one day with a published panchang for the same city |
| A holiday is missing or wrong | Run `scripts/update-holidays.py`, then redeploy (the Kindle also refreshes monthly) |
| Upside down | Gear → Flip screen |
| Ghosting | A full refresh happens every 30 minutes; tab switches use partial `ui` refreshes |
| Sleeps or screensaver appears | `setAwake` must run on show and resume; check KOReader's autosuspend settings |
| Sleep mode doesn't sleep, or sleeps too much | `scripts/kindle-ssh.sh 'cat /tmp/kindledash-naps.log'` lists each nap, early wake and why it stayed awake. While KOReader's SSH server is running it never naps (by design; the log says "SSH server running"); to observe real naps, stop SSH, use the Kindle, then start SSH again and read the log. An open transient tab bar ("tab bar open") also blocks naps; Always shown does not. The 2-minute window after a tap or swipe ("recently used") blocks naps too, but `maybeNap()` deliberately leaves it out of the log, so a gap in the log right after touching is normal |
| No tab bar / can't switch tabs | The tab bar is hidden by default: tap the **›** handle at the left edge, swipe right from the very left edge, or swipe left/right anywhere else. Gear → Tab bar → Always shown restores the fixed rail. Whether a touch wakes a suspended Kindle depends on the device and hasn't been verified here; it wakes at the next scheduled RTC alarm (normally the next minute in naps mode; 06:00 in deep mode at night) or with the power button |
| Clock is a minute off | The Kindle's time zone is a made-up offset (`cat /var/local/system/tzVar` shows e.g. `GMT+05:29`). Run `scripts/set-timezone.sh [+HH:MM]`, then restart KOReader. `--restore` puts the original back |
| A sideways clock appears in a corner | The firmware 5.16+ status bar (`JunoStatusBarDriver`) is drawing; the dashboard pauses it while open. Check `cat /tmp/kindledash-statusbar-paused` (KOReader's PID) and `grep State /proc/$(pidof JunoStatusBarDriver)/status` (`T` = paused) |
| Phone page doesn't load | Phone and Kindle must be on the same Wi-Fi (no guest network or client isolation). Port 8686 is opened with iptables only while editing. Look for `kindledash: phone editing` lines in `crash.log` |
| A deploy broke something | `scripts/rollback.sh` (swaps the Kindle's current and backup plugin; run again to undo), restart KOReader, then fix in the emulator |

Useful commands:
- `scripts/screenshot.sh` shows what the user sees.
- `scripts/kindle-ssh.sh 'cat /mnt/us/koreader/settings/kindledash.lua'` shows stored data.
- `scripts/kindle-ssh.sh 'lipc-get-prop com.lab126.wifid cmState'` shows the Wi-Fi state.

To check logic quickly on the Kindle's own LuaJIT:
1. Copy a pure-Lua file to `/tmp`.
2. Run `cd /mnt/us/koreader && ./luajit /tmp/x.lua`.

Pipe files with `scripts/kindle-ssh.sh 'cat > /tmp/x.lua' < x.lua`.

## Playbook D: optimise battery or performance

- **Biggest cost:** keeping the Kindle awake while the dashboard is open, then Wi-Fi.
- **Wi-Fi:** power-save mode (`wifi_off`) switches Wi-Fi on only for updates, and leaves it on while KOReader's SSH server runs.
- **Sleep mode** saves the most: the Kindle is suspended except for about a second per minute. Tune `NIGHT_FROM/TO`, `AWAKE_AFTER_TOUCH` and `NAP_MIN` at the top of `main.lua`. Anything that must keep it awake belongs in `napBlocker()`.
- **Update intervals:** these constants live at the top of `main.lua`: `WEATHER_EVERY`, `STOCKS_OPEN_EVERY`, `STOCKS_CLOSED_EVERY`, `HOLIDAYS_EVERY`, `QUIET_FROM/TO`, `RETRY_AFTER`. Lengthen them rather than add polling.
- **Screen refreshes:** the minute tick refreshes only the clock rectangles; a full refresh happens every 30 ticks. Avoid redrawing whole pages on timers.
- **Panchang:** a month is about 0.2 s on a PW4 and is memoised per day. Don't compute it per paint.

## Playbook E: prepare a public release

1. **Scan for sensitive data.** This should print nothing except the deliberate examples (`192.168.1.50`, the city-level Bengaluru defaults):
   ```bash
   git ls-files | xargs grep -n -I -i -E "([0-9]{1,3}\.){3}[0-9]{1,3}|@[a-z0-9-]+\.(com|org|io)|/Users/|/home/|ghp_|github_pat_|BEGIN .*PRIVATE KEY|password *=|api[_-]?key *="
   ```
2. **Check ignored files:** `git status --ignored` should list `.env`, `defaults.lua` and test output as ignored, never staged.
3. **Check screenshots:** images in `docs/img/` come from the emulator with fixture data and public defaults. Regenerate with `scripts/test-emulator.sh` and copy the PNGs you need.
4. **Check commit identity:** use the repository owner's public or no-reply email (`git config --local user.email …`). Check with `git log --format='%an <%ae>'`.
5. **Update docs:** keep `README.md` and `AGENTS.md` current when features or settings change.
6. **Version and tag:**
   1. bump `version` in `plugin/kindledash.koplugin/_meta.lua` (semantic versioning) and commit;
   2. `scripts/release.sh` creates the tag `v<version>` after checking the tree is clean;
   3. push the commit and the tag **from the checkout that holds the release commit** (check `git log -1 --oneline` and `git status` there first; a worktree's branch may not be in the main checkout's `main`), e.g. `git push origin HEAD:main` then `git push origin v<version>`. `release.yml` checks the tag matches `_meta.lua`, zips the plugin without `defaults.lua` and publishes the GitHub Release (marked Latest only if it's the newest version);
   4. check the Actions tab: CI must pass, and the release must list `kindledash-v<version>.zip` (e.g. `kindledash-v1.2.0.zip`).

   Check the tag doesn't already exist first: `git tag -l v<version>` and `git ls-remote --tags origin v<version>`. Pushing workflow files needs a token with the **Workflows** permission as well as **Contents**. Never put a token in a remote URL, script or file in the repo.
