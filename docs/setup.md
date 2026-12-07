# Setup: from a stock Kindle to the dashboard

Everything needed is in this repository. Steps marked **(Kindle)** are done on the device; the rest run on your computer.

Time: about 30–60 minutes. Risk: jailbreaking is at your own risk and may affect warranty; following these steps is widely done and low risk.

## 0. What you need

- A Kindle on firmware that has a jailbreak (see step 2). This repo was built on a **Kindle Paperwhite 10th gen (PW4), firmware 5.18.1.1.1**, jailbroken with **SpiderCat**.
- Wi-Fi. A computer (macOS or Linux; Windows via WSL) on the same network.
- Optional: a USB cable **that carries data**. Many micro-USB cables only charge: if the computer doesn't see the Kindle at all, that's why. You can do everything without USB.

## 1. Identify the Kindle and stop updates (Kindle)

1. **Airplane Mode on.** Swipe down, then Airplane Mode. Keep it on until step 3, so the Kindle can't update itself to a firmware with no jailbreak.
2. **Note the model and firmware.** Settings → Device options → Device info: note the **firmware version** and the **first 8 characters of the serial number**.
3. **If you have a data cable, fill the storage** (recommended by KindleModding). Copy large dummy files until only ~50–90 MB is free, so an update can't download during the jailbreak. Delete any `update*.bin` / `update.bin.tmp.partial` in the Kindle's root first.
4. **Never factory-reset** to "start over". A reset Kindle may update itself before you can stop it.

## 2. Choose the jailbreak

Modern jailbreaks (firmware 5.16.3 and later) all end the same way: update blocking, the KPM package manager and the ability to run KOReader. Pick by firmware:

| Method | Firmware | Notes |
| --- | --- | --- |
| **SpiderCat** | 5.16.3 – 5.19.5 | Almost every model from 2019 on (KT4, PW4, KOA3, KT5, PW5, KT6, PW6, Colorsoft, Scribe). Works unregistered. Everything on the Kindle; no computer needed. **Used here.** |
| **Véra** | up to 5.19.6 / 5.20.x on newer models | KT5/PW5/KT6/PW6/Colorsoft/Scribe. Two "books" and a few font settings. |
| **AdBreak** | 5.18.1 – 5.18.5.0.1 | Needs the lock-screen ads ("Special Offers") version. |
| **WinterBreak** | below 5.18.1 | Uses the Kindle Store page (Mesquito). |
| Legacy (KUAL/MRPI era) | older than 5.16.3 | Different post-jailbreak steps. |

Firmware ranges change as Amazon patches and new jailbreaks appear. Confirm with the official [KindleModding Jailbreaking Wizard](https://kindlemodding.org/jailbreak-wizard.html): enter the serial prefix and firmware, and it names the method. If there's no method for your firmware, keep Airplane Mode on and wait for one.

## 3. Jailbreak with SpiderCat (Kindle)

1. **Turn Wi-Fi on.** SpiderCat downloads its installer while it runs, so **Wi-Fi must stay on until the Kindle restarts.**
2. **Download the book.** Kindle Web Browser → `kindlemodding.org/spidercat` → download. With a USB cable you can instead copy `https://kindlemodding.org/spidercat/spidercat.azw3` into `documents/`.
3. **Open it.** Close the browser and open **SpiderCat** from the Library. You'll see a blank page for a few seconds, then text scrolling down. Ignore any "application error" popups.
4. **Wait for the restart.** The last line reads `executing`, then "Restarting Kindle", and the Kindle reboots. Updates are now blocked.

Troubleshooting:

- **Stuck at `executing` for many minutes?** Wi-Fi is off or not connected (this happened here: 30 minutes in Airplane Mode). Turn Wi-Fi on; it finishes within seconds.
- **`abort:no-firm`?** The model or firmware isn't supported; re-check with the wizard.
- **Nothing happens when opening the book?** It has no Wi-Fi.

Check it worked: a **JAILBROKEN** document appears in the Library, and Device info still shows the same firmware.

## 4. Install KOReader (Kindle)

In the home screen search bar, type each line and press Enter:

```
;kpm update
;kpm install koreader
```

A KOReader item appears in the Library; open it. Other useful KPM commands: `;kpm install jobman` (jailbreak manager: update blocking, recovery, SSH), `;kpm uninstall <name>`.

## 5. Connect your computer over SSH

```bash
git clone <this repo> && cd kindle-dashboard
cp .env.example .env        # set KINDLE_HOST in step 2 below
```

1. **(Kindle)** In KOReader: tap the top of the screen, then the gear → **Network** → turn Wi-Fi on → **SSH server**. Tick **Login without password**, then tap **SSH server** to start it. Note the IP in the popup and put it in `.env` as `KINDLE_HOST`.
2. Run `scripts/setup-ssh.sh`. It creates `~/.ssh/kindle_dashboard_ed25519` if needed, pins the Kindle's host key and authorises the key on the Kindle.
3. **(Kindle)** In SSH server: **untick "Login without password"**, tick **Login with key only**, then stop and start the SSH server.
4. Run `scripts/setup-ssh.sh --verify`. It must say password-less login is refused.

More: [ssh.md](ssh.md).

## 6. Install the dashboard

```bash
cp plugin/kindledash.koplugin/defaults.example.lua plugin/kindledash.koplugin/defaults.lua   # your city, stocks (optional)
scripts/test-emulator.sh   # optional: render and test on the computer first (needs Podman or Docker)
scripts/deploy.sh          # copies the plugin and verifies checksums
```

**(Kindle)** In KOReader: ☰ → Exit → **Restart KOReader**. The dashboard opens by itself in landscape. Then `scripts/screenshot.sh` shows you the Kindle's screen.

To save battery, stop KOReader's SSH server when you don't need it. With **Turn Wi-Fi off between updates** (default), the dashboard keeps Wi-Fi off except during updates, but leaves it on while SSH runs. For days on a charge, turn on **Sleep** in the gear menu (see the README).

**Is the clock a minute off?** If you ever set the Kindle's time by hand, it may have invented a time zone such as `GMT+05:29`. Run `scripts/set-timezone.sh` (it uses your computer's UTC offset; or pass one, e.g. `+05:30`), then restart KOReader.

## Reference: this repo's device log (7 Dec 2026)

| | |
| --- | --- |
| Model | Kindle Paperwhite 10th generation (PW4) |
| Firmware | 5.18.1.1.1 (OTA updates now blocked) |
| Jailbreak | SpiderCat, done from the Kindle browser (the USB cable was charge-only) |
| KOReader | v2026.07.1 via KPM |
| Screen | 1072 × 1448 visible (framebuffer stride 1088), 300 dpi, 8-bit grayscale |
| User storage | ~6 GB at `/mnt/us` |

Lessons:

- A charge-only cable looks exactly like "the Mac doesn't detect the Kindle".
- `executing` that never changes means no network.
- Keep `KO_VERSION` in `scripts/test-emulator.sh` in step with the Kindle's KOReader version.
