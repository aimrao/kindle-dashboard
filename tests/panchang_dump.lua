-- Prints one CSV line per day for validate_panchang.py:
-- date,sunrise_unix,tithi,month,adhik,moon_longitude,sun_longitude,samvat
-- Usage: luajit tests/panchang_dump.lua [start_year] [years] [lat] [lon]
package.path = "plugin/kindledash.koplugin/?.lua;" .. package.path
local P = require("panchang")
local start_year = tonumber(arg[1]) or 2026
local years = tonumber(arg[2]) or 5
local lat, lon = tonumber(arg[3]) or 12.97, tonumber(arg[4]) or 77.59
local t = os.time{ year = start_year, month = 1, day = 1, hour = 12 }
for i = 0, years * 365 do
    local d = os.date("*t", t + i * 86400)
    local r = P.day(d.year, d.month, d.day, lat, lon)
    local jd = P.jd(r.sunrise)
    print(string.format("%04d-%02d-%02d,%d,%d,%d,%s,%.5f,%.5f,%d", d.year, d.month, d.day, r.sunrise, r.tithi,
        r.month, tostring(r.adhik), P.moon_longitude(jd), P.sun_longitude(jd), r.samvat))
end
