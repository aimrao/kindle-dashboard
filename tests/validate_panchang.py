#!/usr/bin/env python3
"""Check the on-device panchang maths (plugin/kindledash.koplugin/panchang.lua) against PyEphem.

    python3 -m pip install ephem        # once
    python3 tests/validate_panchang.py  # needs luajit on PATH

Compares, for every day over several years at Bengaluru: Moon and Sun longitudes, sunrise time,
and the tithi at sunrise. Expect sub-arcminute errors and at most a rare mismatch on days where a
tithi changes within a minute of sunrise (where published panchangs can differ too).
"""
import datetime
import math
import pathlib
import subprocess
import sys

import ephem

ROOT = pathlib.Path(__file__).resolve().parent.parent
LAT, LON = "12.97", "77.59"


def ecl_lon(body, when):
    body.compute(when)
    return math.degrees(ephem.Ecliptic(ephem.Equatorial(body.ra, body.dec, epoch=when), epoch=when).lon)


def to_unix(d):
    return (ephem.Date(d).datetime() - datetime.datetime(1970, 1, 1)).total_seconds()


def main():
    out = subprocess.run(["luajit", "tests/panchang_dump.lua", "2026", "5", LAT, LON],
                         cwd=ROOT, capture_output=True, text=True, check=True).stdout
    rows = [line.split(",") for line in out.strip().splitlines()]
    obs = ephem.Observer()
    obs.lat, obs.lon, obs.pressure, obs.horizon = LAT, LON, 0, "-0:34"
    worst_moon = worst_sun = worst_sunrise = 0.0
    mismatches = []
    for date, sunrise, tithi, _month, _adhik, moon, sun, _samvat in rows:
        y, m, d = map(int, date.split("-"))
        obs.date = ephem.Date(datetime.datetime(y, m, d) - datetime.timedelta(hours=5, minutes=30))
        ref_sunrise = obs.next_rising(ephem.Sun())
        worst_sunrise = max(worst_sunrise, abs(to_unix(ref_sunrise) - int(sunrise)))
        at = ephem.Date(datetime.datetime(1970, 1, 1) + datetime.timedelta(seconds=int(sunrise)))
        worst_moon = max(worst_moon, abs((float(moon) - ecl_lon(ephem.Moon(), at) + 180) % 360 - 180))
        worst_sun = max(worst_sun, abs((float(sun) - ecl_lon(ephem.Sun(), at) + 180) % 360 - 180))
        elong = (ecl_lon(ephem.Moon(), ref_sunrise) - ecl_lon(ephem.Sun(), ref_sunrise)) % 360
        if int(elong // 12) + 1 != int(tithi):
            mismatches.append((date, int(tithi), int(elong // 12) + 1, round(elong % 12, 4)))
    print(f"{len(rows)} days: moon ≤ {worst_moon * 3600:.0f}\", sun ≤ {worst_sun * 3600:.0f}\", "
          f"sunrise ≤ {worst_sunrise:.0f} s, tithi mismatches {len(mismatches)} {mismatches[:5]}")
    ok = worst_moon < 0.05 and worst_sun < 0.02 and worst_sunrise < 60 and len(mismatches) <= 3
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
