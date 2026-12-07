--[[--
Hindu lunar calendar (panchang) basics, computed on the device. Pure Lua, no dependencies.

- Sun: Meeus, Astronomical Algorithms ch. 25 (≈0.01°).
- Moon: Meeus ch. 47 main series (≈0.003°), enough to place tithi boundaries within a couple of minutes.
- Sunrise: standard solar-altitude method (−0.833°).
- Sidereal positions use the Lahiri (Chitrapaksha) ayanamsa.

Conventions: the tithi of a day is the one prevailing at local sunrise (udaya tithi). Month names follow
the Purnimanta scheme used by Hindi calendars (Krishna paksha belongs to the following month).
]]

local P = {}

local rad, deg = math.rad, math.deg
local sin, cos, floor = math.sin, math.cos, math.floor

local function norm(a) a = a % 360; if a < 0 then a = a + 360 end; return a end

function P.jd(t) return t / 86400 + 2440587.5 end

-- Apparent geocentric longitude of the Sun (degrees, tropical).
function P.sun_longitude(jd)
    local T = (jd - 2451545.0) / 36525
    local L0 = 280.46646 + 36000.76983 * T + 0.0003032 * T * T
    local M = rad(357.52911 + 35999.05029 * T - 0.0001537 * T * T)
    local C = (1.914602 - 0.004817 * T - 0.000014 * T * T) * sin(M)
        + (0.019993 - 0.000101 * T) * sin(2 * M) + 0.000289 * sin(3 * M)
    local omega = rad(125.04 - 1934.136 * T)
    return norm(L0 + C - 0.00569 - 0.00478 * sin(omega))
end

-- Meeus table 47.A (longitude): multiples of D, M, M', F and the coefficient in 1e-6 degrees.
local MOON_TERMS = {
    { 0, 0, 1, 0, 6288774 }, { 2, 0, -1, 0, 1274027 }, { 2, 0, 0, 0, 658314 }, { 0, 0, 2, 0, 213618 },
    { 0, 1, 0, 0, -185116 }, { 0, 0, 0, 2, -114332 }, { 2, 0, -2, 0, 58793 }, { 2, -1, -1, 0, 57066 },
    { 2, 0, 1, 0, 53322 }, { 2, -1, 0, 0, 45758 }, { 0, 1, -1, 0, -40923 }, { 1, 0, 0, 0, -34720 },
    { 0, 1, 1, 0, -30383 }, { 2, 0, 0, -2, 15327 }, { 0, 0, 1, 2, -12528 }, { 0, 0, 1, -2, 10980 },
    { 4, 0, -1, 0, 10675 }, { 0, 0, 3, 0, 10034 }, { 4, 0, -2, 0, 8548 }, { 2, 1, -1, 0, -7888 },
    { 2, 1, 0, 0, -6766 }, { 1, 0, -1, 0, -5163 }, { 1, 1, 0, 0, 4987 }, { 2, -1, 1, 0, 4036 },
    { 2, 0, 2, 0, 3994 }, { 4, 0, 0, 0, 3861 }, { 2, 0, -3, 0, 3665 }, { 0, 1, -2, 0, -2689 },
    { 2, 0, -1, 2, -2602 }, { 2, -1, -2, 0, 2390 }, { 1, 0, 1, 0, -2348 }, { 2, -2, 0, 0, 2236 },
    { 0, 1, 2, 0, -2120 }, { 0, 2, 0, 0, -2069 }, { 2, -2, -1, 0, 2048 }, { 2, 0, 1, -2, -1773 },
    { 2, 0, 0, 2, -1595 }, { 4, -1, -1, 0, 1215 }, { 0, 0, 2, 2, -1110 }, { 3, 0, -1, 0, -892 },
    { 2, 1, 1, 0, -810 }, { 4, -1, -2, 0, 759 }, { 0, 2, -1, 0, -713 }, { 2, 2, -1, 0, -700 },
    { 2, 1, -2, 0, 691 }, { 2, -1, 0, -2, 596 }, { 4, 0, 1, 0, 549 }, { 0, 0, 4, 0, 537 },
    { 4, -1, 0, 0, 520 }, { 1, 0, -2, 0, -487 }, { 2, 1, 0, -2, -399 }, { 0, 0, 2, -2, -381 },
    { 1, 1, 1, 0, 351 }, { 3, 0, -2, 0, -340 }, { 4, 0, -3, 0, 330 }, { 2, -1, 2, 0, 327 },
    { 0, 2, 1, 0, -323 }, { 1, 1, -1, 0, 299 }, { 2, 0, 3, 0, 294 },
}

-- Apparent geocentric longitude of the Moon (degrees, tropical; nutation approximated like the Sun's).
function P.moon_longitude(jd)
    local T = (jd - 2451545.0) / 36525
    local T2, T3, T4 = T * T, T * T * T, T * T * T * T
    local Lp = 218.3164477 + 481267.88123421 * T - 0.0015786 * T2 + T3 / 538841 - T4 / 65194000
    local D = 297.8501921 + 445267.1114034 * T - 0.0018819 * T2 + T3 / 545868 - T4 / 113065000
    local M = 357.5291092 + 35999.0502909 * T - 0.0001536 * T2 + T3 / 24490000
    local Mp = 134.9633964 + 477198.8675055 * T + 0.0087414 * T2 + T3 / 69699 - T4 / 14712000
    local F = 93.2720950 + 483202.0175233 * T - 0.0036539 * T2 - T3 / 3526000 + T4 / 863310000
    local E = 1 - 0.002516 * T - 0.0000074 * T2
    local A1 = 119.75 + 131.849 * T
    local A2 = 53.09 + 479264.290 * T
    local sum = 0
    for _, t in ipairs(MOON_TERMS) do
        local coeff = t[5]
        local m = t[2]
        if m == 1 or m == -1 then coeff = coeff * E elseif m == 2 or m == -2 then coeff = coeff * E * E end
        sum = sum + coeff * sin(rad(t[1] * D + m * M + t[3] * Mp + t[4] * F))
    end
    sum = sum + 3958 * sin(rad(A1)) + 1962 * sin(rad(Lp - F)) + 318 * sin(rad(A2))
    local omega = rad(125.04452 - 1934.136261 * T)
    return norm(Lp + sum / 1e6 - 0.00478 * sin(omega))
end

-- Lahiri ayanamsa (degrees).
function P.ayanamsa(jd)
    local T = (jd - 2451545.0) / 36525
    return 23.85706 + 1.396971 * T + 0.000308 * T * T
end

-- Moon−Sun elongation in degrees [0, 360) at unix time t.
function P.elongation(t)
    local jd = P.jd(t)
    return norm(P.moon_longitude(jd) - P.sun_longitude(jd))
end

-- Tithi number 1..30 at unix time t (1–15 Shukla, 16–30 Krishna; 15 = Purnima, 30 = Amavasya).
function P.tithi(t) return floor(P.elongation(t) / 12) + 1 end

-- Sidereal sign of the Sun (0 = Mesha … 11 = Meena) at unix time t.
function P.sun_sign(t)
    local jd = P.jd(t)
    return floor(norm(P.sun_longitude(jd) - P.ayanamsa(jd)) / 30)
end

-- Unix time of the most recent new moon at or before t (elongation 0), found by bisection.
function P.previous_new_moon(t)
    local e = P.elongation(t)
    local lo = t - (e / 360) * 29.530589 * 86400 - 2 * 86400
    local hi = lo + 4 * 86400
    -- bracket: elongation wraps from ~360 to ~0 between lo and hi
    for _ = 1, 50 do
        local mid = (lo + hi) / 2
        local em = P.elongation(mid)
        if em > 180 then lo = mid else hi = mid end
        if hi - lo < 30 then break end
    end
    return (lo + hi) / 2
end

-- Sunrise (unix time) for the civil date y-m-d at latitude/longitude (degrees, east positive).
function P.sunrise(y, m, d, lat, lon)
    -- days since J2000 at 0h UT of the date, then iterate on the event time
    local function days_from_civil(yy, mm, dd)
        yy = mm <= 2 and yy - 1 or yy
        local era = floor(yy / 400)
        local yoe = yy - era * 400
        local doy = floor((153 * (mm + (mm > 2 and -3 or 9)) + 2) / 5) + dd - 1
        local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
        return era * 146097 + doe - 719468
    end
    local t0 = days_from_civil(y, m, d) * 86400
    local t = t0 + (12 - lon / 15) * 3600 -- start at local solar noon
    for _ = 1, 3 do
        local jd = P.jd(t)
        local T = (jd - 2451545.0) / 36525
        local lambda = rad(P.sun_longitude(jd))
        local eps = rad(23.439291 - 0.0130042 * T)
        local decl = math.asin(sin(eps) * sin(lambda))
        local L0 = norm(280.46646 + 36000.76983 * T)
        local ra = deg(math.atan2(cos(eps) * sin(lambda), cos(lambda)))
        local eqt = norm(L0 - 0.0057183 - ra + 180) - 180 -- equation of time, degrees
        local noon = t0 + (12 - lon / 15 - eqt / 15) * 3600
        local cosH = (sin(rad(-0.833)) - sin(rad(lat)) * sin(decl)) / (cos(rad(lat)) * cos(decl))
        if cosH < -1 or cosH > 1 then return noon end -- polar day/night: fall back to noon
        local Hh = deg(math.acos(cosH)) / 15
        t = noon - Hh * 3600
    end
    return floor(t + 0.5)
end

P.TITHI_HI = { "प्रतिपदा", "द्वितीया", "तृतीया", "चतुर्थी", "पंचमी", "षष्ठी", "सप्तमी", "अष्टमी",
    "नवमी", "दशमी", "एकादशी", "द्वादशी", "त्रयोदशी", "चतुर्दशी", "पूर्णिमा" }
P.TITHI_EN = { "Pratipada", "Dwitiya", "Tritiya", "Chaturthi", "Panchami", "Shashthi", "Saptami", "Ashtami",
    "Navami", "Dashami", "Ekadashi", "Dwadashi", "Trayodashi", "Chaturdashi", "Purnima" }
P.MONTH_HI = { "चैत्र", "वैशाख", "ज्येष्ठ", "आषाढ़", "श्रावण", "भाद्रपद", "आश्विन", "कार्तिक",
    "मार्गशीर्ष", "पौष", "माघ", "फाल्गुन" }
P.MONTH_EN = { "Chaitra", "Vaishakha", "Jyeshtha", "Ashadha", "Shravana", "Bhadrapada", "Ashvin", "Kartika",
    "Margashirsha", "Pausha", "Magha", "Phalguna" }

-- Amanta month (1 = Chaitra … 12 = Phalguna) and adhika flag for the lunar month containing time t.
function P.amanta_month(t)
    local nm = P.previous_new_moon(t)
    local next_nm = P.previous_new_moon(nm + 32 * 86400)
    local s1, s2 = P.sun_sign(nm), P.sun_sign(next_nm)
    local month = (s1 + 1) % 12 + 1
    return month, s1 == s2
end

--[[
Day details for the civil date y-m-d at a location. Returns a table:
  tithi      1..30 at sunrise
  paksha     "shukla" | "krishna"
  name_hi / name_en   tithi name (Purnima / Amavasya for 15 / 30)
  month      Purnimanta month 1..12 (Chaitra = 1), adhik = true for an adhika (extra) month
  samvat     Vikram Samvat year
  special    "purnima" | "amavasya" | "ekadashi" | nil
]]
function P.day(y, m, d, lat, lon)
    local sr = P.sunrise(y, m, d, lat, lon)
    local tithi = P.tithi(sr)
    local idx = (tithi - 1) % 15 + 1
    local krishna = tithi > 15
    local amanta, adhik = P.amanta_month(sr)
    -- Purnimanta: Krishna paksha takes the next month's name, except inside an adhika month,
    -- which keeps its own name for both halves.
    local month = amanta
    if krishna and not adhik then month = amanta % 12 + 1 end
    local out = {
        sunrise = sr, tithi = tithi, paksha = krishna and "krishna" or "shukla",
        month = month, adhik = adhik,
        -- Vikram Samvat starts at Chaitra Shukla Pratipada (amanta Chaitra).
        -- (Jan–Jun dates still in the previous lunar year's months 7–12 belong to the old year.)
        samvat = (m <= 6 and amanta >= 7) and (y + 56) or (y + 57),
    }
    if tithi == 30 then
        out.name_hi, out.name_en, out.special = "अमावस्या", "Amavasya", "amavasya"
    else
        out.name_hi, out.name_en = P.TITHI_HI[idx], P.TITHI_EN[idx]
        if tithi == 15 then out.special = "purnima" elseif idx == 11 then out.special = "ekadashi" end
    end
    return out
end

return P
