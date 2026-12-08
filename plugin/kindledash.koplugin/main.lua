--[[--
Kindle Dashboard: a self-contained landscape dashboard for KOReader.

Tabs on the left edge: Today, Calendar, Tasks, Stocks, Weather, Notes.
Everything runs on the Kindle. Tasks and notes are stored in settings/kindledash.lua.
Weather (Open-Meteo) and stock quotes (Yahoo Finance) are fetched over
certificate-verified HTTPS on a battery-friendly schedule; by default Wi-Fi
is switched on only for each update.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local LuaSettings = require("luasettings")
local Menu = require("ui/widget/menu")
local OverlapGroup = require("ui/widget/overlapgroup")
local QRWidget = require("ui/widget/qrwidget")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

local BLACK = Blitbuffer.COLOR_BLACK
local WHITE = Blitbuffer.COLOR_WHITE
local DARK = Blitbuffer.COLOR_GRAY_5 -- secondary text: dark enough to read from across a room
local LIGHT = Blitbuffer.COLOR_LIGHT_GRAY
local SHADE = Blitbuffer.COLOR_GRAY_E

local WEATHER_EVERY = 60 * 60
local STOCKS_OPEN_EVERY = 15 * 60    -- while the US market is open
local STOCKS_CLOSED_EVERY = 6 * 3600 -- otherwise, just enough to learn the next session
local HOLIDAYS_EVERY = 30 * 86400      -- refresh the holiday list monthly
local RETRY_AFTER = 10 * 60
local QUIET_FROM, QUIET_TO = 0, 6    -- no weather updates overnight
local NIGHT_FROM, NIGHT_TO = 23, 6   -- sleep mode: no data updates these hours ("deep": no clock either)
local AWAKE_AFTER_TOUCH = 120        -- sleep mode: stay awake this long after a touch or a wake-up press
local NAP_MIN = 15                   -- sleep mode: don't bother napping for less than this
local SLEEP_MODES = { "off", "naps", "deep" }
local SLEEP_LABELS = {
    off = _("Off (always awake)"),
    naps = _("Between clock updates"),
    deep = _("Between clock updates, and all night"),
}
local MAX_SYMBOLS = 5
local RAIL_TIMEOUT = 10

local PLUGIN_DIR = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"

-- Optional personal defaults (defaults.lua next to this file, git-ignored; see defaults.example.lua).
local USER_DEFAULTS = {}
do
    local ok, d = pcall(dofile, PLUGIN_DIR .. "defaults.lua")
    if ok and type(d) == "table" then USER_DEFAULTS = d end
end
local VERSION = (function()
    local ok, meta = pcall(dofile, PLUGIN_DIR .. "_meta.lua")
    return ok and type(meta) == "table" and meta.version or "dev"
end)()
local DEFAULT_SYMBOLS = USER_DEFAULTS.symbols or { "IBM", "GTLB", "SNDK" }
local DEFAULT_LOCATION = USER_DEFAULTS.location or { name = "Bengaluru", lat = 12.97, lon = 77.59 }
local CA_FILE = "data/ca-bundle.crt" -- KOReader always runs from its install directory
local SYMBOL_FONT = "nerdfonts/symbols.ttf"

-- Icons from KOReader's bundled Nerd Font (Font Awesome + Weather Icons).
local ICON = {
    today = "\u{F017}", calendar = "\u{F073}", tasks = "\u{F046}", stocks = "\u{F201}",
    weather = "\u{E302}", notes = "\u{F24A}", cog = "\u{F013}", wifi = "\u{F1EB}", bolt = "\u{F0E7}",
    up = "\u{F0D8}", down = "\u{F0D7}", left = "\u{F053}", right = "\u{F054}", plus = "\u{F067}",
    checked = "\u{F046}", unchecked = "\u{F096}", sunrise = "\u{E34C}", sunset = "\u{E34D}",
    amavasya = "\u{F111}", purnima = "\u{F10C}",
    leaf = "\u{F06C}", gift = "\u{F06B}", moon = "\u{F186}", humidity = "\u{E373}", wind = "\u{E34B}", raindrop = "\u{E34A}",
    battery = { "\u{F244}", "\u{F243}", "\u{F242}", "\u{F241}", "\u{F240}" },
}

local TABS = {
    { id = "today", label = _("Today") },
    { id = "calendar", label = _("Calendar") },
    { id = "tasks", label = _("Tasks") },
    { id = "stocks", label = _("Stocks") },
    { id = "weather", label = _("Weather") },
    { id = "notes", label = _("Notes") },
}

-- WMO weather code -> label, day icon, night icon
local WMO = {}
local function wmo(codes, label, day, night) for _, c in ipairs(codes) do WMO[c] = { label, day, night or day } end end
wmo({ 0 }, "Clear", "\u{E30D}", "\u{E32B}")
wmo({ 1 }, "Mostly clear", "\u{E30D}", "\u{E32B}")
wmo({ 2 }, "Partly cloudy", "\u{E302}", "\u{E37E}")
wmo({ 3 }, "Overcast", "\u{E312}")
wmo({ 45, 48 }, "Fog", "\u{E313}")
wmo({ 51, 53, 55, 56, 57 }, "Drizzle", "\u{E31B}")
wmo({ 61, 63, 66 }, "Rain", "\u{E318}")
wmo({ 65, 67 }, "Heavy rain", "\u{E318}")
wmo({ 80, 81 }, "Showers", "\u{E319}")
wmo({ 82 }, "Heavy showers", "\u{E319}")
wmo({ 71, 73, 75, 77, 85, 86 }, "Snow", "\u{E31A}")
wmo({ 95 }, "Thunderstorm", "\u{E31D}")
wmo({ 96, 99 }, "Thunder + hail", "\u{E314}")
local function weather_info(code, night)
    local w = WMO[code] or { "—", "\u{E312}" }
    return w[1], night and w[3] or w[2]
end

--------------------------------------------------------------------------
-- Layout helpers. Sizes are designed for a 1448 × 1072 landscape screen.

local W, H
local function px(n) return math.floor(n * W / 1448 + 0.5) end

local _faces = {}
local function face(size, style)
    local key = (style or "r") .. size
    if _faces[key] then return _faces[key] end
    local unit = Screen:scaleBySize(1000) / 1000
    local pt = math.max(6, math.floor(px(size) / unit + 0.5))
    local f
    if style == "i" then f = Font:getFace("NotoSans-Italic.ttf", pt)
    elseif style == "icon" then f = Font:getFace(SYMBOL_FONT, pt) end
    f = f or Font:getFace(style == "b" and "tfont" or "cfont", pt)
    _faces[key] = f
    return f
end

local function text(s, size, opts)
    opts = opts or {}
    return TextWidget:new{
        text = s, face = face(size, opts.style), fgcolor = opts.color or BLACK,
        max_width = opts.max_width, padding = 0,
    }
end

local function icon(glyph, size, color) return text(glyph, size, { style = "icon", color = color }) end

local function textbox(s, size, width, opts)
    opts = opts or {}
    return TextBoxWidget:new{
        text = s, face = face(size, opts.style), fgcolor = opts.color or BLACK, width = width,
        height = opts.height, height_overflow_show_ellipsis = opts.height ~= nil,
        alignment = opts.alignment or "left", line_height = opts.line_height or 0.2,
    }
end

local function vspace(n) return VerticalSpan:new{ width = px(n) } end
local function hspace(n) return HorizontalSpan:new{ width = px(n) } end
local function hrule(width, thick, color)
    return LineWidget:new{ dimen = Geom:new{ w = width, h = thick or px(2) }, background = color or BLACK }
end
local function vrule(height, thick, color)
    return LineWidget:new{ dimen = Geom:new{ w = thick or px(2), h = height }, background = color or BLACK }
end

local function box(widget, w, h, align)
    local d = Geom:new{ w = w, h = h or widget:getSize().h }
    if align == "right" then return RightContainer:new{ dimen = d, widget } end
    if align == "center" then return CenterContainer:new{ dimen = d, widget } end
    return LeftContainer:new{ dimen = d, widget }
end

-- Top-aligned fixed-size area (Left/CenterContainer centre vertically).
local function topbox(widget, w, h)
    local filler = math.max(0, h - widget:getSize().h)
    return VerticalGroup:new{ align = "left", box(widget, w), VerticalSpan:new{ width = filler } }
end

local NOWHERE = Geom:new{ x = -1, y = -1, w = 0, h = 0 }
local function tappable(widget, on_tap, on_hold)
    local c = InputContainer:new{ widget }
    local function range() return c.dimen or NOWHERE end
    if on_tap then
        c.ges_events.DashTap = { GestureRange:new{ ges = "tap", range = range } }
        c.onDashTap = function() on_tap(); return true end
    end
    if on_hold then
        c.ges_events.DashHold = { GestureRange:new{ ges = "hold", range = range } }
        c.onDashHold = function() on_hold(); return true end
    end
    return c
end

local function spread(width, left, right, height)
    local h = height or math.max(left:getSize().h, right and right:getSize().h or 0)
    local d = Geom:new{ w = width, h = h }
    return OverlapGroup:new{
        dimen = d, allow_mirroring = false,
        LeftContainer:new{ dimen = d:copy(), left },
        right and RightContainer:new{ dimen = d:copy(), right } or nil,
    }
end

local function small_button(label, callback, size)
    return Button:new{
        text = label, callback = callback, bordersize = px(2), radius = px(10),
        text_font_size = math.floor(px(size or 24) / (Screen:scaleBySize(1000) / 1000) + 0.5),
        padding_h = px(16), padding_v = px(6), text_font_bold = true,
    }
end

local function caps(label, color) return text(label:upper(), 22, { style = "b", color = color or DARK }) end

-- Intraday price line: points are {t, v}; x spans the trading session.
local Sparkline = Widget:extend{ width = 0, height = 0, points = nil, t0 = nil, t1 = nil, baseline = nil, thickness = 3 }
function Sparkline:getSize() return Geom:new{ w = self.width, h = self.height } end
function Sparkline:paintTo(bb, x, y)
    local pts = self.points
    if not pts or #pts < 2 then return end
    local lo, hi = math.huge, -math.huge
    for _, p in ipairs(pts) do lo = math.min(lo, p[2]); hi = math.max(hi, p[2]) end
    if self.baseline then lo = math.min(lo, self.baseline); hi = math.max(hi, self.baseline) end
    if hi - lo < 1e-9 then hi = lo + 1 end
    local t0 = self.t0 or pts[1][1]
    local t1 = self.t1 or pts[#pts][1]
    if t1 <= t0 then t1 = t0 + 1 end
    local w, h, th = self.width - 1, self.height - self.thickness, self.thickness
    local function pos(p)
        local fx = math.max(0, math.min(1, (p[1] - t0) / (t1 - t0)))
        return x + math.floor(fx * w + 0.5), y + math.floor((hi - p[2]) / (hi - lo) * h + 0.5)
    end
    if self.baseline then
        local by = y + math.floor((hi - self.baseline) / (hi - lo) * h + 0.5)
        for xx = x, x + w, 10 do bb:paintRect(xx, by, 5, 1, LIGHT) end
    end
    local px0, py0 = pos(pts[1])
    for i = 2, #pts do
        local px1, py1 = pos(pts[i])
        local steps = math.max(math.abs(px1 - px0), math.abs(py1 - py0), 1)
        for s = 0, steps do
            local ix = px0 + math.floor((px1 - px0) * s / steps + 0.5)
            local iy = py0 + math.floor((py1 - py0) * s / steps + 0.5)
            bb:paintRect(ix, iy, th, th, BLACK)
        end
        px0, py0 = px1, py1
    end
end

--------------------------------------------------------------------------
-- Small utilities

local function trim(s) return (s or ""):gsub("^%s+", ""):gsub("%s+$", "") end
local function round(v) return math.floor(v + 0.5) end
local function date_at_noon(y, m, d) return os.time{ year = y, month = m, day = d, hour = 12 } end

local function clock_text(use24)
    if use24 then return os.date("%H:%M"), "" end
    return tostring(tonumber(os.date("%I"))) .. os.date(":%M"), os.date("%p")
end

local function short_time(ts, use24)
    if use24 then return os.date("%H:%M", ts) end
    return tostring(tonumber(os.date("%I", ts))) .. os.date(":%M %p", ts)
end

local function ago(ts)
    if not ts then return _("never") end
    local d = os.time() - ts
    if d < 90 then return _("just now") end
    if d < 3600 then return T(_("%1 min ago"), math.floor(d / 60)) end
    if d < 86400 then return T(_("%1 h ago"), math.floor(d / 3600)) end
    return os.date("%d %b", ts)
end

local function url_encode(s)
    return (tostring(s):gsub("[^%w%-%._~]", function(ch) return string.format("%%%02X", ch:byte()) end))
end

local function fmt_price(v)
    if not v then return "—" end
    if v >= 1000 then return string.format("%.0f", v) end
    return string.format("%.2f", v)
end

local function num(v) return type(v) == "number" and v or nil end

--------------------------------------------------------------------------
-- Network

local function wifi_connected()
    if not Device:isKindle() then
        local NetworkMgr = require("ui/network/manager")
        return NetworkMgr:isConnected()
    end
    local f = io.popen("lipc-get-prop com.lab126.wifid cmState 2>/dev/null")
    local state = f and f:read("*l") or ""
    if f then f:close() end
    return state == "CONNECTED"
end

local function wifi_on()
    if Device:isKindle() then
        os.execute("(lipc-set-prop com.lab126.cmd wirelessEnable 1; lipc-set-prop com.lab126.wifid enable 1) >/dev/null 2>&1")
    else
        pcall(function() require("ui/network/manager"):turnOnWifi() end)
    end
end

-- KOReader's SSH server needs Wi-Fi: never switch it off underneath an SSH session.
local function ssh_running()
    local f = io.open("/tmp/dropbear_koreader.pid", "r")
    if not f then return false end
    local pid = tonumber(f:read("*l") or "")
    f:close()
    if not pid then return false end
    local p = io.open("/proc/" .. pid .. "/stat", "r")
    if p then p:close(); return true end
    return false
end

-- Sleep mode: suspend the whole Kindle until its real-time clock wakes it. The e-ink keeps the
-- dashboard visible meanwhile. Same approach as TRMNL's Kindle client: RTC alarm + "mem" suspend.
local RTC_DIR = (function()
    for _, r in ipairs({ "/sys/class/rtc/rtc1", "/sys/class/rtc/rtc0" }) do
        local f = io.open(r .. "/wakealarm", "r")
        if f then f:close(); return r end
    end
end)()

-- Small rolling log in RAM (tmpfs) for checking sleep behaviour afterwards over SSH.
local NAP_LOG = "/tmp/kindledash-naps.log"
local function nap_log(msg)
    local f = io.open(NAP_LOG, "a")
    if not f then return end
    f:write(os.date("%Y-%m-%d %H:%M:%S "), msg, "\n")
    local size = f:seek("end")
    f:close()
    if size and size > 16000 then os.execute("tail -n 100 " .. NAP_LOG .. " > " .. NAP_LOG .. ".tmp && mv " .. NAP_LOG .. ".tmp " .. NAP_LOG) end
end

local function kernel_nap(seconds)
    local t0 = os.time()
    os.execute(string.format("echo 0 > %s/wakealarm && echo +%d > %s/wakealarm && echo mem > /sys/power/state",
        RTC_DIR, seconds, RTC_DIR))
    return os.time() - t0
end

-- Kindle firmware 5.16+ has its own status bar (JunoStatusBarDriver) that redraws its clock straight onto
-- the screen every minute, on top of KOReader. KOReader only pauses the older one (awesome), so the
-- dashboard pauses this one while open. The flag file holds the pausing KOReader's PID; a tiny watchdog
-- resumes the status bar if that KOReader exits or crashes, so the Kindle's own UI never keeps a frozen clock.
local STATUS_BAR = "JunoStatusBarDriver"
local STATUS_BAR_FLAG = "/tmp/kindledash-statusbar-paused"
local statusbar_watchdog = false

local function own_pid()
    local f = io.open("/proc/self/stat", "r")
    if not f then return nil end
    local pid = tonumber((f:read("*l") or ""):match("^(%d+)"))
    f:close()
    return pid
end

local function pause_status_bar(on)
    if not Device:isKindle() then return end
    local pid = own_pid()
    if not pid then return end
    if not on then
        os.execute(string.format('[ "$(cat %s 2>/dev/null)" = "%d" ] && rm -f %s && killall -CONT %s >/dev/null 2>&1',
            STATUS_BAR_FLAG, pid, STATUS_BAR_FLAG, STATUS_BAR))
        return
    end
    if not statusbar_watchdog then
        statusbar_watchdog = true
        os.execute(string.format("(exec 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&-; while kill -0 %d 2>/dev/null; do sleep 20; done; "
            .. '[ "$(cat %s 2>/dev/null)" = "%d" ] && rm -f %s && killall -CONT %s) </dev/null >/dev/null 2>&1 &',
            pid, STATUS_BAR_FLAG, pid, STATUS_BAR_FLAG, STATUS_BAR))
    end
    os.execute(string.format("killall -STOP %s >/dev/null 2>&1 && echo %d > %s", STATUS_BAR, pid, STATUS_BAR_FLAG))
end

local function wifi_off()
    if ssh_running() then return end
    local NetworkMgr = require("ui/network/manager")
    local ok = pcall(function() NetworkMgr:turnOffWifi() end)
    if not ok and Device:isKindle() then
        os.execute("lipc-set-prop com.lab126.cmd wirelessEnable 0 >/dev/null 2>&1")
    end
end

local function https_get(url, user_agent)
    local https = require("ssl.https")
    local socketutil = require("socketutil")
    local sink = {}
    socketutil:set_timeout(10, 30)
    local ok, code = https.request{
        url = url,
        sink = socketutil.table_sink(sink),
        headers = { ["User-Agent"] = user_agent or "KOReader-kindledash/2.0" },
        protocol = "any",
        options = { "all", "no_sslv2", "no_sslv3" },
        verify = "peer",
        cafile = CA_FILE,
    }
    socketutil:reset_timeout()
    if ok ~= 1 then return nil, tostring(code) end
    if code ~= 200 then return nil, "HTTP " .. tostring(code) end
    return table.concat(sink)
end

local function https_json(url, user_agent)
    local body, err = https_get(url, user_agent)
    if not body then return nil, err end
    local parsed, data = pcall(require("json").decode, body)
    if not parsed or type(data) ~= "table" then return nil, "bad JSON" end
    return data
end

local HOLIDAYS_URL = "https://calendar.google.com/calendar/ical/en.indian%23holiday%40group.v.calendar.google.com/public/basic.ics"

-- Google's public "Holidays in India" ICS -> { ["YYYY-MM-DD"] = { { name, is_public }, ... } }
local function parse_holidays(ics)
    ics = ics:gsub("\r?\n[ \t]", "")
    local function unescape(v)
        return (v:gsub("\\,", ","):gsub("\\;", ";"):gsub("\\n", " "):gsub("\\\\", "\\"))
    end
    local days, count = {}, 0
    for block in ics:gmatch("BEGIN:VEVENT(.-)END:VEVENT") do
        local y, m, d = block:match("DTSTART;VALUE=DATE:(%d%d%d%d)(%d%d)(%d%d)")
        local summary = block:match("\nSUMMARY:([^\r\n]*)")
        if y and summary then
            local desc = unescape(block:match("\nDESCRIPTION:([^\r\n]*)") or "")
            local key = y .. "-" .. m .. "-" .. d
            days[key] = days[key] or {}
            table.insert(days[key], { unescape(summary), desc:find("^Public holiday") ~= nil })
            count = count + 1
        end
    end
    for _, list in pairs(days) do
        table.sort(list, function(a, b)
            if a[2] ~= b[2] then return a[2] end
            return a[1] < b[1]
        end)
    end
    if count < 100 then return nil end
    return days
end

-- Shorter display name: drop parenthetical alternates.
local function holiday_label(name)
    return (name:gsub("%s*%b()", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

--==========================================================================--

local Dash = WidgetContainer:extend{
    name = "kindledash",
    is_doc_only = false,
}

-- Plugin modules load once per KOReader run, so this auto-opens only on start-up,
-- not every time you come back to the file browser from a book.
local autostart_done = false

function Dash:init()
    self.store = LuaSettings:open(DataStorage:getSettingsDir() .. "/kindledash.lua")
    if self.store:has("news") then self:put("news", nil) end -- removed feature
    self.tick_task = function() self:onTick() end
    Dispatcher:registerAction("kindledash_show", {
        category = "none", event = "KindleDashShow", title = _("Show dashboard"), general = true,
    })
    self.ui.menu:registerToMainMenu(self)
    if not autostart_done and not self.ui.document and self:get("autostart", true) then
        autostart_done = true
        UIManager:scheduleIn(1, function() self:show() end)
    end
end

function Dash:get(key, default)
    local v = self.store:readSetting(key)
    if v == nil then return default end
    return v
end

function Dash:put(key, value)
    if value == nil then
        self.store:delSetting(key)
    else
        self.store:saveSetting(key, value)
    end
    self.store:flush()
end

function Dash:location() return self:get("location", DEFAULT_LOCATION) end
function Dash:symbols() return self:get("symbols", DEFAULT_SYMBOLS) end

-- Symbols as people type them: currency pairs as "USD/INR" rather than Yahoo's "USDINR=X".
function Dash:symbolsText()
    local out = {}
    for _, sym in ipairs(self:symbols()) do
        local base, quote = sym:match("^(%u%u%u)(%u%u%u)=X$")
        table.insert(out, base and (base .. "/" .. quote) or sym)
    end
    return table.concat(out, ", ")
end
function Dash:use24() return self:get("clock24", false) end
function Dash:powerSave() return self:get("wifi_off", true) end
function Dash:tabBarAlwaysShown() return self:get("tab_bar", "hidden") == "always" end

function Dash:setTabBar(mode)
    self:put("tab_bar", mode)
    self:hideRail(false)
    self:redraw("ui")
end

function Dash:addToMainMenu(menu_items)
    menu_items.kindledash = {
        text = _("Dashboard"),
        sorting_hint = "tools",
        sub_item_table = {
            { text = _("Open dashboard"), callback = function() self:show() end },
            { text = _("Edit from phone"), callback = function() self:showPhoneEdit() end },
            { text = T(_("Version %1"), VERSION), enabled_func = function() return false end, separator = true },
            {
                text = _("Tab bar"),
                sub_item_table = {
                    {
                        text = _("Hidden"), radio = true,
                        checked_func = function() return not self:tabBarAlwaysShown() end,
                        callback = function() self:setTabBar("hidden") end,
                    },
                    {
                        text = _("Always shown"), radio = true,
                        checked_func = function() return self:tabBarAlwaysShown() end,
                        callback = function() self:setTabBar("always") end,
                    },
                },
            },
            {
                text = _("Open when KOReader starts"),
                checked_func = function() return self:get("autostart", true) end,
                callback = function() self:put("autostart", not self:get("autostart", true)) end,
            },
            {
                text_func = function() return T(_("Stocks: %1"), self:symbolsText()) end,
                keep_menu_open = true,
                callback = function(touchmenu) self:editSymbols(touchmenu) end,
            },
            {
                text_func = function() return T(_("Weather location: %1"), self:location().name) end,
                keep_menu_open = true,
                callback = function(touchmenu) self:editLocation(touchmenu) end,
            },
            {
                text_func = function() return T(_("Sleep: %1"), SLEEP_LABELS[self:sleepMode()]) end,
                help_text = _("Lets the Kindle sleep with the dashboard on screen. It wakes by itself every minute to update the clock, and for data updates. From 11 PM to 6 AM only the clock updates; \"all night\" also stops the clock then and sleeps until 6 AM. Press the power button to use it; it stays awake for 2 minutes after you touch it. Never sleeps while charging or while the SSH server runs."),
                sub_item_table = (function()
                    local items = {}
                    for _i, m in ipairs(SLEEP_MODES) do
                        table.insert(items, {
                            text = SLEEP_LABELS[m],
                            radio = true,
                            checked_func = function() return self:sleepMode() == m end,
                            callback = function() self:setSleepMode(m) end,
                        })
                    end
                    return items
                end)(),
            },
            {
                text = _("Turn Wi-Fi off between updates"),
                help_text = _("Saves battery: Wi-Fi is switched on only while the dashboard updates. It stays on while KOReader's SSH server is running."),
                checked_func = function() return self:powerSave() end,
                callback = function() self:put("wifi_off", not self:powerSave()) end,
            },
            {
                text = _("Hindu calendar in English"),
                help_text = _("Show tithi and month names in English instead of Hindi on the Calendar tab."),
                checked_func = function() return self:get("panchang_en", false) end,
                callback = function() self:put("panchang_en", not self:get("panchang_en", false)) end,
            },
            {
                text = _("24-hour clock"),
                checked_func = function() return self:use24() end,
                callback = function() self:put("clock24", not self:use24()) end,
            },
            {
                text = _("Flip landscape direction"),
                checked_func = function() return self:get("flip", false) end,
                callback = function() self:put("flip", not self:get("flip", false)) end,
            },
        },
    }
end

function Dash:onKindleDashShow() self:show() end

--------------------------------------------------------------------------
-- Showing, rotating and closing

function Dash:targetRotation()
    return self:get("flip", false) and Screen.DEVICE_ROTATED_COUNTER_CLOCKWISE or Screen.DEVICE_ROTATED_CLOCKWISE
end

function Dash:rotateTo(mode)
    if mode ~= nil and Screen:getRotationMode() ~= mode then
        -- Through the event, so the file browser underneath re-lays itself out too.
        UIManager:broadcastEvent(Event:new("SetRotationMode", mode))
        if Screen:getRotationMode() ~= mode then Screen:setRotationMode(mode) end
    end
end

function Dash:measure()
    W, H = Screen:getWidth(), Screen:getHeight()
    _faces = {}
    if self.view then self.view.dimen = Geom:new{ x = 0, y = 0, w = W, h = H } end
end

function Dash:show()
    if self.view then return end
    self.prev_rotation = Screen:getRotationMode()
    self:rotateTo(self:targetRotation())
    self:measure()
    self.tab = self:get("tab", "today")
    self.month_offset = 0
    self.today_key = os.date("%Y-%m-%d")
    self.ticks = 0
    self.wifi_was_on = wifi_connected()
    self.last_touch = os.time()
    self.nap_task = self.nap_task or function() self:doNap() end
    self:useLeaveAsIsSleepScreen(true)
    pause_status_bar(true)
    local view = InputContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = W, h = H },
        covers_fullscreen = true,
    }
    view.ges_events.DashClose = { GestureRange:new{ ges = "hold", range = function() return view.dimen end } }
    -- Any touch keeps the Kindle awake for a while (sleep mode).
    local base_handle = view.handleEvent
    view.handleEvent = function(v, event)
        if event.handler == "onGesture" then
            self.last_touch = os.time()
            if self.nap_task then UIManager:unschedule(self.nap_task) end
            local ges = event.args[1]
            if ges.ges == "swipe" and self:onTabSwipe(ges) then return true end
            -- Intercept before children: an overlay tap must never reach the page beneath it.
            if self.rail_open then
                if ges.ges == "tap" then
                    if ges.pos.x < px(176) then
                        self.rail_widget:handleEvent(event)
                    else
                        self:hideRail()
                    end
                elseif ges.ges == "hold" then
                    self:close()
                end
                return true
            end
        end
        return base_handle(v, event)
    end
    view.onDashClose = function() self:close(); return true end
    view.onCloseWidget = function()
        self:hideRail(false)
        if self.phone then self.phone:stop("dashboard closed") end
        self:stopTimers()
        self.asleep_until = nil
        self:useLeaveAsIsSleepScreen(false)
        pause_status_bar(false)
        self:setAwake(false)
        if view[1] then view[1]:free() end
        self.view = nil
        local prev = self.prev_rotation
        local restore_wifi = self.wifi_was_on and self:powerSave()
        UIManager:nextTick(function()
            self:rotateTo(prev)
            UIManager:setDirty("all", "full")
            if restore_wifi and not wifi_connected() then wifi_on() end
        end)
    end
    self.view = view
    self:rebuild()
    UIManager:show(view, "full")
    self:setAwake(true)
    self:scheduleTick()
    UIManager:scheduleIn(1, function() self:updateIfDue(false) end)
end

function Dash:close()
    if self.view then UIManager:close(self.view, "full") end
end

function Dash:stopTimers()
    UIManager:unschedule(self.tick_task)
    if self.nap_task then UIManager:unschedule(self.nap_task) end
end

function Dash:onSuspend()
    if self.view and Device:isKindle() then nap_log("suspend (power button / KOReader sleep)") end
    self:stopTimers()
    self:hideRail()
end

function Dash:onResume()
    if not self.view then return end
    if Device:isKindle() then nap_log("resume (power button)") end
    self.last_touch = os.time() -- woken with the power button: stay awake for a while
    self.asleep_until = nil
    self:setAwake(true)
    self:redraw("full")
    self:scheduleTick()
    UIManager:scheduleIn(5, function() if self.view then self:updateIfDue(false) end end)
end

function Dash:onCloseWidget()
    if self.phone then self.phone:stop("KOReader closing") end
    self:close()
end

-- Keep the Kindle from sleeping while the dashboard is open (same switches as KOReader's Keep alive plugin).
function Dash:setAwake(on)
    local ok, PluginShare = pcall(require, "pluginshare")
    if ok and PluginShare then
        PluginShare.pause_auto_suspend = on
        PluginShare.keepalive = on
    end
    pcall(function()
        if on and not self.standby_prevented then
            UIManager:preventStandby(); self.standby_prevented = true
        elseif not on and self.standby_prevented then
            UIManager:allowStandby(); self.standby_prevented = false
        end
    end)
    if Device:isKindle() then
        os.execute("lipc-set-prop com.lab126.powerd preventScreenSaver " .. (on and "1" or "0") .. " >/dev/null 2>&1")
    end
end

function Dash:rebuild()
    local view = self.view
    if not view then return end
    if view[1] then view[1]:free() end
    self.clocks = {}
    view[1] = self:buildPage()
end

function Dash:redraw(mode)
    if not self.view then return end
    self:rebuild()
    UIManager:setDirty(self.view, mode or "ui")
end

function Dash:switchTab(id)
    local was_open = self.rail_open
    self:hideRail(false)
    if self.tab == id then
        if was_open then self:redraw("ui") end
        return
    end
    self.tab = id
    self:put("tab", id)
    if id ~= "calendar" then self.month_offset = 0 end
    self:redraw("ui")
end

function Dash:showRail()
    if not self.view or self:tabBarAlwaysShown() then return end
    self:hideRail(false)
    self.rail_open = true
    self.rail_task = function() self:hideRail() end
    UIManager:scheduleIn(RAIL_TIMEOUT, self.rail_task)
    self:redraw("ui")
end

function Dash:hideRail(redraw)
    if self.rail_task then UIManager:unschedule(self.rail_task) end
    self.rail_task = nil
    local was_open = self.rail_open
    self.rail_open = nil
    if was_open and redraw ~= false then self:redraw("ui") end
end

function Dash:onTabSwipe(ges)
    if ges.direction ~= "east" and ges.direction ~= "west" then return end
    if not self:tabBarAlwaysShown() and ges.direction == "east" and ges.pos.x < px(36) then
        self:showRail()
        return true
    end
    for i, tab in ipairs(TABS) do
        if tab.id == self.tab then
            local next_i = i + (ges.direction == "west" and 1 or -1)
            self:switchTab(TABS[(next_i - 1) % #TABS + 1].id)
            return true
        end
    end
end

function Dash:flip()
    self:put("flip", not self:get("flip", false))
    self:rotateTo(self:targetRotation())
    self:measure()
    self:redraw("full")
end

--------------------------------------------------------------------------
-- Sleep mode

function Dash:sleepMode()
    local m = self:get("sleep_mode", USER_DEFAULTS.sleep_mode or "off")
    if m == "night" then m = "deep" end -- pre-1.1 name
    return SLEEP_LABELS[m] and m or "off"
end

function Dash:canNap() return self.nap_fn ~= nil or (Device:isKindle() and RTC_DIR ~= nil) end

local function is_night(t)
    local h = tonumber(os.date("%H", t))
    return h >= NIGHT_FROM or h < NIGHT_TO
end

local function night_end(now)
    local d = os.date("*t", now)
    local target = os.time{ year = d.year, month = d.month, day = d.day, hour = NIGHT_TO, min = 0, sec = 5 }
    if target <= now then target = target + 86400 end
    return target
end

-- With sleep mode on, nights (11 PM–6 AM) are clock-only: no weather, stock or holiday updates.
function Dash:quietNight(now)
    return self:sleepMode() ~= "off" and is_night(now)
end

-- While the dashboard is open, KOReader's sleep screen is "leave as-is" so the dashboard stays visible.
function Dash:useLeaveAsIsSleepScreen(on)
    local keys = { "screensaver_type", "screensaver_show_message" }
    if on then
        if not self:get("saved_sleep_screen") then
            local saved = {}
            for _i, k in ipairs(keys) do
                local v = G_reader_settings:readSetting(k)
                saved[k] = { set = v ~= nil, value = v }
            end
            self:put("saved_sleep_screen", saved)
        end
        G_reader_settings:saveSetting("screensaver_type", "disable")
        G_reader_settings:saveSetting("screensaver_show_message", false)
    else
        local saved = self:get("saved_sleep_screen")
        if saved then
            for _i, k in ipairs(keys) do
                local entry = saved[k]
                if entry and entry.set then G_reader_settings:saveSetting(k, entry.value) else G_reader_settings:delSetting(k) end
            end
            self:put("saved_sleep_screen", nil)
        end
    end
end

-- Returns why the Kindle can't nap right now, or nil.
function Dash:napBlocker()
    if not self.view then return "closed" end
    local mode = self:sleepMode()
    if mode == "off" then return "off" end
    if not self:canNap() then return "unsupported" end
    if self.fetching then return "updating" end
    if self.phone then return "phone editing" end
    if self.rail_open then return "tab bar open" end
    if ssh_running() then return "SSH server running" end
    if Device:hasBattery() and Device:getPowerDevice():isCharging() then return "charging" end
    if os.time() - (self.last_touch or 0) < AWAKE_AFTER_TOUCH then return "recently used" end
    if UIManager:getTopmostVisibleWidget() ~= self.view then return "dialog open" end
    return nil
end

function Dash:maybeNap()
    if not self.nap_task then return end
    UIManager:unschedule(self.nap_task)
    local blocker = self:napBlocker()
    if blocker ~= self.nap_blocker and blocker ~= "recently used" then nap_log("awake: " .. tostring(blocker or "napping allowed")) end
    self.nap_blocker = blocker
    if blocker then return end
    UIManager:scheduleIn(2, self.nap_task) -- let the e-ink finish its refresh first
end

function Dash:doNap()
    self.nap_blocker = self:napBlocker()
    if self.nap_blocker then return end
    local now = os.time()
    local night = self:sleepMode() == "deep" and is_night(now)
    local target = night and night_end(now) or (now - now % 60 + 60)
    if night and not self.asleep_until then
        -- Show "Sleeping until 6:00 AM" before going to sleep for the night.
        self.asleep_until = target
        self:redraw("full")
        UIManager:scheduleIn(3, self.nap_task)
        return
    end
    local seconds = target - now
    if seconds < NAP_MIN then return end
    UIManager:forceRePaint()
    logger.dbg("kindledash: napping", seconds, "s")
    if not self.nap_fn then nap_log(string.format("nap %ds%s", seconds, night and " (night)" or "")) end
    local slept = (self.nap_fn or kernel_nap)(seconds)
    self.last_nap = { at = now, planned = seconds, slept = slept }
    if slept < seconds - 3 then
        -- Woken early (power button): stay awake so the dashboard can be used.
        self.last_touch = os.time()
        if not self.nap_fn then nap_log(string.format("woken early after %ds", slept)) end
    end
    if self.asleep_until and (os.time() >= self.asleep_until - 10 or slept < seconds - 3) then
        self.asleep_until = nil
        self:redraw("full")
    end
    -- KOReader's timers use a monotonic clock that stops during suspend, so the minute tick
    -- still looks a minute away. Run it now if its minute has come, else re-arm it on wall time.
    if self.view then
        if os.time() >= target then
            UIManager:unschedule(self.tick_task)
            UIManager:nextTick(self.tick_task)
        else
            self:scheduleTick()
        end
    end
end

function Dash:setSleepMode(mode)
    self:put("sleep_mode", mode)
    self.asleep_until = nil
    if self.view then self:redraw("ui") end
end

-- "Edit from phone": start the LAN editing page and show its QR code until stopped.
function Dash:showPhoneEdit()
    if self.phone then return self:showPhonePanel() end
    self:ensureOnline(function(online)
        if not online then
            UIManager:show(InfoMessage:new{ text = _("Wi-Fi is not connected, so the phone can't reach the Kindle.") })
            return
        end
        self._phone_mod = self._phone_mod or dofile(PLUGIN_DIR .. "phone.lua")
        local phone, err = self._phone_mod.start(self, function()
            self.phone = nil
            if self.phone_panel then
                UIManager:close(self.phone_panel)
                self.phone_panel = nil
            end
            self:changed()
            if self:powerSave() and self.view then UIManager:scheduleIn(1, wifi_off) end
        end)
        if not phone then
            UIManager:show(InfoMessage:new{ text = T(_("Couldn't start phone editing: %1"), tostring(err)) })
            return
        end
        self.phone = phone
        self:showPhonePanel()
    end, true, true)
end

function Dash:showPhonePanel()
    if self.phone_panel or not self.phone then return end
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    if W ~= sw or H ~= sh then _faces = {} end
    W, H = sw, sh
    local qr_size = math.floor(math.min(sw, sh) * 0.55)
    local info_w = math.floor(sw * 0.42)
    local info = VerticalGroup:new{
        align = "left",
        text(_("Edit from your phone"), 44, { style = "b" }),
        vspace(24),
        textbox(_("1. Connect your phone to the same Wi-Fi as the Kindle.\n2. Scan this code with the phone camera, or open:"), 28, info_w),
        vspace(12),
        text(self.phone.url, 28, { style = "b", max_width = info_w }),
        vspace(20),
        textbox(_("Edit tasks, notes, stocks and the weather location. Changes show here straight away. Editing stops by itself after 15 minutes without changes."), 26, info_w, { color = DARK }),
        vspace(28),
        small_button(_("Stop editing"), function() if self.phone then self.phone:stop("stopped on Kindle") end end, 28),
    }
    local content = HorizontalGroup:new{
        align = "center",
        QRWidget:new{ text = self.phone.url, width = qr_size, height = qr_size },
        hspace(60),
        info,
    }
    local panel = InputContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }, covers_fullscreen = true,
        FrameContainer:new{
            width = sw, height = sh, padding = 0, bordersize = 0, background = WHITE,
            CenterContainer:new{ dimen = Geom:new{ w = sw, h = sh }, content },
        },
    }
    panel.onCloseWidget = function() self.phone_panel = nil end
    self.phone_panel = panel
    UIManager:show(panel, "full")
end

function Dash:showControls()
    local dialog
    local function item(label, fn)
        return { { text = label, callback = function() UIManager:close(dialog); fn() end } }
    end
    dialog = ButtonDialog:new{
        title = T(_("Dashboard %1"), VERSION),
        buttons = {
            item(_("Refresh now"), function() self:updateIfDue(true) end),
            item(_("Edit from phone"), function() self:showPhoneEdit() end),
            item(self:tabBarAlwaysShown() and _("Tab bar: Always shown") or _("Tab bar: Hidden"), function()
                self:setTabBar(self:tabBarAlwaysShown() and "hidden" or "always")
            end),
            item(T(_("Edit stocks (%1)"), self:symbolsText()), function() self:editSymbols() end),
            item(T(_("Weather location (%1)"), self:location().name), function() self:editLocation() end),
            item(self:powerSave() and _("Wi-Fi: off between updates ✓") or _("Wi-Fi: stays on"), function()
                self:put("wifi_off", not self:powerSave())
                self:redraw("ui")
            end),
            item(T(_("Sleep: %1"), SLEEP_LABELS[self:sleepMode()]), function()
                local i = 1
                for k, m in ipairs(SLEEP_MODES) do if m == self:sleepMode() then i = k end end
                self:setSleepMode(SLEEP_MODES[i % #SLEEP_MODES + 1])
            end),
            item(_("Flip screen"), function() self:flip() end),
            item(_("Close dashboard"), function() self:close() end),
        },
    }
    UIManager:show(dialog)
end

--------------------------------------------------------------------------
-- Clock

function Dash:scheduleTick()
    UIManager:unschedule(self.tick_task)
    UIManager:scheduleIn(60 - (os.time() % 60) + 0.2, self.tick_task)
end

function Dash:onTick()
    if not self.view then return end
    self.ticks = (self.ticks or 0) + 1
    local key = os.date("%Y-%m-%d")
    if key ~= self.today_key then
        self.today_key = key
        self.month_offset = 0
        self:redraw("full")
    elseif self.ticks % 30 == 0 then
        self:redraw("full") -- clear e-ink ghosting twice an hour
    else
        for _, c in ipairs(self.clocks or {}) do
            c.update()
            if c.area.dimen then
                local region = c.area.dimen:copy()
                UIManager:setDirty(self.view, function() return "ui", region end)
            end
        end
    end
    self:scheduleTick()
    self:updateIfDue(false)
    self:maybeNap()
end

-- Register a widget that the minute tick refreshes in place.
function Dash:clock(widget, update)
    local area = InputContainer:new{ widget }
    table.insert(self.clocks, { area = area, update = update })
    return area
end

--------------------------------------------------------------------------
-- Data: weather and stocks

function Dash:fetchWeather()
    local loc = self:location()
    local url = string.format(
        "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f"
        .. "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day"
        .. "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"
        .. "&timezone=auto&forecast_days=6", loc.lat, loc.lon)
    local data, err = https_json(url)
    if not data then return nil, err end
    local cur, daily = data.current or {}, data.daily or {}
    local w = {
        at = os.time(),
        temp = num(cur.temperature_2m), feels = num(cur.apparent_temperature),
        humidity = num(cur.relative_humidity_2m), wind = num(cur.wind_speed_10m),
        code = num(cur.weather_code), is_day = cur.is_day ~= 0, days = {},
    }
    local times = type(daily.time) == "table" and daily.time or {}
    for i = 1, math.min(6, #times) do
        local function at(field) local t = daily[field]; return type(t) == "table" and t[i] or nil end
        local function hhmm(v) return type(v) == "string" and v:sub(12, 16) or nil end
        table.insert(w.days, {
            date = tostring(times[i]), code = num(at("weather_code")),
            max = num(at("temperature_2m_max")), min = num(at("temperature_2m_min")),
            rain = num(at("precipitation_probability_max")),
            sunrise = hhmm(at("sunrise")), sunset = hhmm(at("sunset")),
        })
    end
    return w
end

-- Forecast days from today on (up to 5). Open-Meteo's list can still start with yesterday
-- just after local midnight, and stored data ages too, so pick by date rather than position.
function Dash:forecast()
    local w = self:get("weather")
    local today, out = os.date("%Y-%m-%d"), {}
    for _, d in ipairs(w and w.days or {}) do
        if d.date >= today and #out < 5 then table.insert(out, d) end
    end
    return out, today
end

-- India's National AQI (CPCB): sub-index per pollutant from breakpoints, AQI = highest sub-index.
-- Concentration upper limits per band (µg/m³; CO in mg/m³) for AQI bands 0–50, 51–100, 101–200, 201–300, 301–400, 401–500.
local CPCB = {
    { key = "pm2_5", label = "PM2.5", hours = 24, limits = { 30, 60, 90, 120, 250, 380 } },
    { key = "pm10", label = "PM10", hours = 24, limits = { 50, 100, 250, 350, 430, 510 } },
    { key = "nitrogen_dioxide", label = "NO₂", hours = 24, limits = { 40, 80, 180, 280, 400, 520 } },
    { key = "sulphur_dioxide", label = "SO₂", hours = 24, limits = { 40, 80, 380, 800, 1600, 2400 } },
    { key = "ozone", label = "O₃", hours = 8, limits = { 50, 100, 168, 208, 748, 1000 } },
    { key = "carbon_monoxide", label = "CO", hours = 8, scale = 0.001, limits = { 1, 2, 10, 17, 34, 50 } },
}
local AQI_BANDS = { 50, 100, 200, 300, 400, 500 }
local AQI_LABELS = { "Good", "Satisfactory", "Moderate", "Poor", "Very poor", "Severe" }

local function cpcb_subindex(c, limits)
    local lo_c, lo_i = 0, 0
    for i, hi_c in ipairs(limits) do
        if c <= hi_c or i == #limits then
            local v = lo_i + (math.min(c, hi_c) - lo_c) * (AQI_BANDS[i] - lo_i) / (hi_c - lo_c)
            return math.floor(v + 0.5)
        end
        lo_c, lo_i = hi_c, AQI_BANDS[i]
    end
end

local function aqi_category(aqi)
    for i, hi in ipairs(AQI_BANDS) do if aqi <= hi then return AQI_LABELS[i] end end
    return AQI_LABELS[#AQI_LABELS]
end

function Dash:fetchAir()
    local loc = self:location()
    local keys = {}
    for _, p in ipairs(CPCB) do table.insert(keys, p.key) end
    local url = string.format("https://air-quality-api.open-meteo.com/v1/air-quality?latitude=%.4f&longitude=%.4f"
        .. "&hourly=%s&past_hours=24&forecast_hours=1&timezone=auto", loc.lat, loc.lon, table.concat(keys, ","))
    local data, err = https_json(url)
    if not data then return nil, err end
    local hourly = type(data.hourly) == "table" and data.hourly or {}
    local best, dominant, values = nil, nil, {}
    for _, p in ipairs(CPCB) do
        local series = type(hourly[p.key]) == "table" and hourly[p.key] or {}
        local sum, n = 0, 0
        for i = #series, math.max(1, #series - p.hours + 1), -1 do
            if num(series[i]) then sum = sum + series[i]; n = n + 1 end
        end
        if n >= math.ceil(p.hours * 0.6) then
            local avg = sum / n * (p.scale or 1)
            values[p.key] = avg
            local si = cpcb_subindex(avg, p.limits)
            if not best or si > best then best, dominant = si, p.label end
        end
    end
    if not best or not values.pm2_5 and not values.pm10 then return nil, "no particulate data" end
    return { at = os.time(), aqi = best, category = aqi_category(best), dominant = dominant,
        pm25 = values.pm2_5, pm10 = values.pm10 }
end

function Dash:fetchQuote(symbol)
    local data, err = https_json("https://query1.finance.yahoo.com/v8/finance/chart/" .. url_encode(symbol)
        .. "?range=1d&interval=15m", "Mozilla/5.0 (KOReader dashboard)")
    if not data then return nil, err end
    local result = data.chart and type(data.chart.result) == "table" and data.chart.result[1]
    local meta = result and result.meta
    if type(meta) ~= "table" or not num(meta.regularMarketPrice) then
        return nil, "unknown symbol"
    end
    local points = {}
    local stamps = type(result.timestamp) == "table" and result.timestamp or {}
    local quote = result.indicators and type(result.indicators.quote) == "table" and result.indicators.quote[1]
    local closes = quote and type(quote.close) == "table" and quote.close or {}
    for i, t in ipairs(stamps) do
        if num(t) and num(closes[i]) then table.insert(points, { t, closes[i] }) end
    end
    local regular = type(meta.currentTradingPeriod) == "table" and meta.currentTradingPeriod.regular
    local name = type(meta.shortName) == "string" and meta.shortName or (type(meta.longName) == "string" and meta.longName or symbol)
    local currency_pair = meta.instrumentType == "CURRENCY" and name:match("^%u%u%u/%u%u%u$")
    return {
        symbol = symbol,
        label = currency_pair and name or nil, -- "USD/INR" instead of "INR=X"
        name = currency_pair and _("Exchange rate") or name,
        price = meta.regularMarketPrice,
        prev = num(meta.chartPreviousClose) or num(meta.previousClose),
        currency = type(meta.currency) == "string" and meta.currency or "",
        time = num(meta.regularMarketTime),
        day_low = num(meta.regularMarketDayLow), day_high = num(meta.regularMarketDayHigh),
        year_low = num(meta.fiftyTwoWeekLow), year_high = num(meta.fiftyTwoWeekHigh),
        points = points,
        period = type(regular) == "table" and num(regular.start) and { start = regular.start, stop = regular["end"] } or nil,
    }
end

function Dash:fetchStocks()
    local old = self:get("stocks", {})
    local old_by = {}
    for _, q in ipairs(old.items or {}) do old_by[q.symbol] = q end
    local items, errors, period = {}, {}, nil
    for _, sym in ipairs(self:symbols()) do
        local q, err = self:fetchQuote(sym)
        if q then
            period = period or q.period
        else
            table.insert(errors, sym .. ": " .. tostring(err))
            q = old_by[sym] or { symbol = sym, name = sym, missing = true }
        end
        table.insert(items, q)
    end
    if #errors == #items and #items > 0 then return nil, table.concat(errors, "; ") end
    return { at = os.time(), items = items, period = period or old.period }, (#errors > 0 and table.concat(errors, "; ") or nil)
end

function Dash:marketState()
    local s = self:get("stocks")
    local p = s and s.period
    local now = os.time()
    if p and p.start and p.stop then
        if now >= p.start and now < p.stop then return "open", p end
        if now < p.start then return "pre", p end
    end
    return "closed", p
end

function Dash:weatherDue(now)
    local w = self:get("weather")
    if not w then return true end
    -- Air quality missing (first run after an update or a failed fetch): try again, at most hourly.
    if not self:get("air") and now - (self.air_tried or 0) >= WEATHER_EVERY then return true end
    local hour = tonumber(os.date("%H", now))
    if hour >= QUIET_FROM and hour < QUIET_TO then return false end
    return now - (w.at or 0) >= WEATHER_EVERY
end

function Dash:stocksDue(now)
    local s = self:get("stocks")
    if not s or #(s.items or {}) == 0 then return true end
    local have = {}
    for _, q in ipairs(s.items) do have[q.symbol] = true end
    for _, sym in ipairs(self:symbols()) do
        if not have[sym] then return true end -- symbol list changed
    end
    local age = now - (s.at or 0)
    local state, p = self:marketState()
    if state == "open" then return age >= STOCKS_OPEN_EVERY end
    if p and p.stop and now >= p.stop and (s.at or 0) < p.stop + 60 then return true end -- closing prices
    if state == "pre" then return false end
    return age >= STOCKS_CLOSED_EVERY
end

-- Fetch whatever is due. `manual` fetches everything now.
function Dash:updateIfDue(manual, only)
    if self.fetching then return end
    local now = os.time()
    if not manual and self.retry_at and now < self.retry_at then return end
    if not manual and self:quietNight(now) and self:get("weather") and self:get("stocks") then return end
    local jobs = {}
    if (only == nil or only == "weather") and (manual or self:weatherDue(now)) then table.insert(jobs, "weather") end
    if (only == nil or only == "stocks") and (manual or self:stocksDue(now)) then table.insert(jobs, "stocks") end
    if only == nil and self:holidaysDue(now) then table.insert(jobs, "holidays") end
    if #jobs == 0 then return end
    self.fetching = true

    local function finish(errors, went_online)
        self.fetching = false
        self.last_error = #errors > 0 and table.concat(errors, "; ") or nil
        self.retry_at = self.last_error and (os.time() + RETRY_AFTER) or nil
        if self.last_error then logger.warn("kindledash:", self.last_error) end
        if went_online and self:powerSave() and self.view and not self.phone then
            UIManager:scheduleIn(1, wifi_off)
        end
        if self.view then
            self:redraw("full")
            self:maybeNap()
        end
    end

    local function run()
        if manual then UIManager:show(InfoMessage:new{ text = _("Updating…"), timeout = 1 }) end
        local errors, i = {}, 0
        local function step()
            i = i + 1
            local job = jobs[i]
            if not job then return finish(errors, true) end
            if job == "weather" then
                local w, err = self:fetchWeather()
                if w then self:put("weather", w) else table.insert(errors, "weather: " .. tostring(err)) end
                self.air_tried = os.time()
                local a, aerr = self:fetchAir()
                if a then self:put("air", a) else table.insert(errors, "air quality: " .. tostring(aerr)) end
            elseif job == "holidays" then
                local h, err = self:fetchHolidays()
                if not h then table.insert(errors, "holidays: " .. tostring(err)) end
            else
                local s, err = self:fetchStocks()
                if s then self:put("stocks", s) end
                if err then table.insert(errors, "stocks: " .. tostring(err)) end
            end
            UIManager:nextTick(step) -- let touches through between requests
        end
        UIManager:scheduleIn(manual and 1 or 0, step)
    end

    self:ensureOnline(function(online)
        if online then return run() end
        self.fetching = false
        self.retry_at = os.time() + RETRY_AFTER
        if manual then
            self.last_error = _("Wi-Fi did not connect")
            UIManager:show(InfoMessage:new{ text = _("Wi-Fi did not connect. Showing saved data."), timeout = 3 })
        end
    end, manual or self:powerSave(), manual)
end

-- Calls cb(true) once Wi-Fi is connected, switching it on first if allowed (polls up to 60 s), else cb(false).
function Dash:ensureOnline(cb, allow_enable, announce)
    if wifi_connected() then return cb(true) end
    if not allow_enable then return cb(false) end
    wifi_on()
    if announce then UIManager:show(InfoMessage:new{ text = _("Connecting to Wi-Fi…"), timeout = 2 }) end
    local tries = 0
    local function poll()
        tries = tries + 1
        if wifi_connected() then return cb(true) end
        if tries % 15 == 0 then wifi_on() end
        if tries >= 60 then
            if self:powerSave() and not self.phone then wifi_off() end
            return cb(false)
        end
        UIManager:scheduleIn(1, poll)
    end
    UIManager:scheduleIn(1, poll)
end

--------------------------------------------------------------------------
-- Calendar data: panchang (computed) and holidays (bundled, refreshed monthly)

function Dash:panchang()
    self._panchang = self._panchang or dofile(PLUGIN_DIR .. "panchang.lua")
    return self._panchang
end

-- Panchang for a civil date at the weather location; cached in memory.
function Dash:panchangDay(y, m, d)
    local loc = self:location()
    local key = string.format("%04d-%02d-%02d|%.2f|%.2f", y, m, d, loc.lat, loc.lon)
    self.pcache = self.pcache or {}
    if self.pcache[key] == nil then
        local ok, r = pcall(self:panchang().day, y, m, d, loc.lat, loc.lon)
        if not ok then logger.warn("kindledash: panchang failed", r) end
        self.pcache[key] = ok and r or false
    end
    return self.pcache[key] or nil
end

function Dash:panchangEnglish() return self:get("panchang_en", false) end

function Dash:tithiLabel(p)
    if not p then return "" end
    return self:panchangEnglish() and p.name_en or p.name_hi
end

function Dash:monthLabel(p)
    local P = self:panchang()
    local en = self:panchangEnglish()
    local name = (en and P.MONTH_EN or P.MONTH_HI)[p.month] or "?"
    if p.adhik then name = (en and "Adhik " or "अधिक ") .. name end
    return name
end

function Dash:pakshaLabel(p)
    if self:panchangEnglish() then return p.paksha == "krishna" and "Krishna" or "Shukla" end
    return p.paksha == "krishna" and "कृष्ण" or "शुक्ल"
end

-- "पौष कृष्ण त्रयोदशी" / "Pausha Krishna Trayodashi" (Purnima/Amavasya need no paksha)
function Dash:panchangLine(p)
    if not p then return "" end
    if p.special == "purnima" or p.special == "amavasya" then
        return self:monthLabel(p) .. " " .. self:tithiLabel(p)
    end
    return self:monthLabel(p) .. " " .. self:pakshaLabel(p) .. " " .. self:tithiLabel(p)
end

function Dash:holidayData()
    if not self._holidays then
        self.hstore = self.hstore or LuaSettings:open(DataStorage:getSettingsDir() .. "/kindledash_holidays.lua")
        local cached = self.hstore:readSetting("data")
        local ok, bundled = pcall(dofile, PLUGIN_DIR .. "holidays.lua")
        bundled = ok and bundled or { days = {} }
        local by, bm, bd = tostring(bundled.updated or ""):match("(%d+)-(%d+)-(%d+)")
        bundled.at = by and os.time{ year = tonumber(by), month = tonumber(bm), day = tonumber(bd), hour = 12 } or 0
        self._holidays = (cached and (cached.at or 0) > bundled.at) and cached or bundled
    end
    return self._holidays
end

function Dash:holidaysOn(y, m, d)
    return (self:holidayData().days or {})[string.format("%04d-%02d-%02d", y, m, d)] or {}
end

function Dash:holidaysDue(now)
    return now - (self:holidayData().at or 0) >= HOLIDAYS_EVERY
end

function Dash:fetchHolidays()
    local body, err = https_get(HOLIDAYS_URL)
    if not body then return nil, err end
    local days = parse_holidays(body)
    if not days then return nil, "unexpected calendar format" end
    local data = { at = os.time(), days = days }
    self.hstore = self.hstore or LuaSettings:open(DataStorage:getSettingsDir() .. "/kindledash_holidays.lua")
    self.hstore:saveSetting("data", data)
    self.hstore:flush()
    self._holidays = data
    return data
end

function Dash:showDayDetails(y, m, d)
    local t = date_at_noon(y, m, d)
    local lines = { os.date("%A, ", t) .. d .. os.date(" %B %Y", t) }
    local p = self:panchangDay(y, m, d)
    if p then
        table.insert(lines, "")
        table.insert(lines, self:panchangLine(p))
        local P = self:panchang()
        local en_line = P.MONTH_EN[p.month] .. " " .. (p.special and "" or ((p.paksha == "krishna" and "Krishna " or "Shukla "))) .. p.name_en
        if p.adhik then en_line = "Adhik " .. en_line end
        if not self:panchangEnglish() then table.insert(lines, en_line) end
        table.insert(lines, T(_("Vikram Samvat %1 · tithi at sunrise (%2)"), p.samvat, short_time(p.sunrise, self:use24())))
    end
    local hol = self:holidaysOn(y, m, d)
    if #hol > 0 then
        table.insert(lines, "")
        for _i, h in ipairs(hol) do
            table.insert(lines, h[1] .. (h[2] and _("  (public holiday)") or ""))
        end
    end
    UIManager:show(InfoMessage:new{ text = table.concat(lines, "\n"), show_icon = false })
end

--------------------------------------------------------------------------
-- Editing: tasks, notes, symbols, location

function Dash:tasks() return self:get("tasks", {}) end

function Dash:addTask()
    local dialog
    dialog = InputDialog:new{
        title = _("New task"),
        input_hint = _("What needs doing?"),
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            {
                text = _("Add"), is_enter_default = true,
                callback = function()
                    local t = trim(dialog:getInputText())
                    UIManager:close(dialog)
                    if t ~= "" then
                        local tasks = self:tasks()
                        table.insert(tasks, { text = t:sub(1, 200), done = false, created = os.time() })
                        self:put("tasks", tasks)
                    end
                    self:redraw("ui")
                end,
            },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Dash:toggleTask(index, after)
    local tasks = self:tasks()
    if not tasks[index] then return end
    tasks[index].done = not tasks[index].done
    tasks[index].done_at = tasks[index].done and os.time() or nil
    self:put("tasks", tasks)
    if after then after() else self:redraw("ui") end
end

function Dash:deleteTask(index, after)
    local tasks = self:tasks()
    if not tasks[index] then return end
    UIManager:show(ConfirmBox:new{
        text = T(_("Delete this task?\n\n%1"), tasks[index].text),
        ok_text = _("Delete"),
        ok_callback = function()
            local current = self:tasks()
            table.remove(current, index)
            self:put("tasks", current)
            if after then after() else self:redraw("ui") end
        end,
    })
end

function Dash:clearDone()
    local kept = {}
    for _, t in ipairs(self:tasks()) do if not t.done then table.insert(kept, t) end end
    self:put("tasks", kept)
    self:redraw("ui")
end

-- Full-screen list of every task: tap to tick, hold to delete.
function Dash:showAllTasks()
    local menu
    local function items()
        local list = {}
        for i, t in ipairs(self:tasks()) do
            table.insert(list, { text = (t.done and "☑  " or "☐  ") .. t.text, index = i })
        end
        if #list == 0 then table.insert(list, { text = _("No tasks"), select_enabled = false }) end
        return list
    end
    local function refresh() menu:switchItemTable(nil, items(), -1) end
    menu = Menu:new{
        title = _("Tasks — tap to tick, hold to delete"),
        item_table = items(),
        covers_fullscreen = true, is_borderless = true, is_popout = false,
        width = Screen:getWidth(), height = Screen:getHeight(),
        onMenuChoice = function(m, item)
            if item.index then self:toggleTask(item.index, refresh) end
            return true
        end,
        onMenuHold = function(m, item)
            if item.index then self:deleteTask(item.index, refresh) end
            return true
        end,
    }
    local base_close = menu.onCloseWidget
    menu.onCloseWidget = function(m)
        if base_close then base_close(m) end
        self:redraw("full")
    end
    UIManager:show(menu)
end

function Dash:editNotes()
    local dialog
    dialog = InputDialog:new{
        title = _("Notes"),
        input = self:get("notes", ""),
        fullscreen = true, condensed = true, allow_newline = true, cursor_at_end = true,
        add_scroll_buttons = true,
        save_callback = function(content)
            self:put("notes", content or "")
            return true, _("Notes saved")
        end,
        close_callback = function() self:redraw("full") end,
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Dash:changed()
    if self.view then self:redraw("ui") end
end

local parse_symbols

-- Accepts "IBM, GTLB" or a list; keeps up to MAX_SYMBOLS, refetches prices.
function Dash:setSymbols(input)
    local list = type(input) == "table" and input or parse_symbols(input)
    if #list == 0 then list = DEFAULT_SYMBOLS end
    while #list > MAX_SYMBOLS do table.remove(list) end
    self:put("symbols", list)
    self:put("stocks", nil)
    if self.view then
        self:redraw("ui")
        self:updateIfDue(true, "stocks")
    end
end

-- Looks a city up (Open-Meteo geocoding) and makes it the weather/panchang location. Returns ok, label_or_error.
function Dash:lookupLocation(name)
    name = trim(name)
    if name == "" then
        self:put("location", DEFAULT_LOCATION)
    else
        if not wifi_connected() then return false, _("Connect to Wi-Fi to look up a location.") end
        local data, err = https_json("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" .. url_encode(name))
        local hit = data and type(data.results) == "table" and data.results[1]
        if not hit or not num(hit.latitude) then return false, T(_("Could not find %1. %2"), name, err or "") end
        local label = hit.name .. (type(hit.admin1) == "string" and (", " .. hit.admin1) or "")
        self:put("location", { name = label, lat = hit.latitude, lon = hit.longitude })
    end
    self.pcache = nil
    self:put("weather", nil)
    self:put("air", nil)
    if self.view then self:updateIfDue(true, "weather") end
    return true, self:location().name
end

function parse_symbols(s)
    local out, seen = {}, {}
    for word in (s or ""):upper():gmatch("[^,%s]+") do
        local sym = word
        local base, quote = sym:match("^(%u%u%u)/(%u%u%u)$")
        if base then sym = base .. quote .. "=X" end -- currency pair, e.g. USD/INR -> USDINR=X
        if sym:match("^[%w%.%-%^=]+$") and not seen[sym] then
            seen[sym] = true
            table.insert(out, sym)
        end
    end
    return out
end

function Dash:editSymbols(touchmenu)
    local dialog
    dialog = InputDialog:new{
        title = _("Stocks"),
        description = T(_("Up to %1 Yahoo Finance symbols, separated by commas. Examples: IBM, AAPL, RELIANCE.NS, ^GSPC, USD/INR"), MAX_SYMBOLS),
        input = self:symbolsText(),
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            {
                text = _("Save"), is_enter_default = true,
                callback = function()
                    local input = dialog:getInputText()
                    UIManager:close(dialog)
                    self:setSymbols(input)
                    if touchmenu then touchmenu:updateItems() end
                end,
            },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Dash:editLocation(touchmenu)
    local loc = self:location()
    local dialog
    dialog = InputDialog:new{
        title = _("Weather location"),
        description = T(_("Enter a city name. Leave it empty to restore %1."), DEFAULT_LOCATION.name),
        input = loc.name,
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            {
                text = _("Save"), is_enter_default = true,
                callback = function()
                    local name = dialog:getInputText()
                    UIManager:close(dialog)
                    local ok, msg = self:lookupLocation(name)
                    UIManager:show(InfoMessage:new{
                        text = ok and T(_("Weather location set to %1."), msg) or msg, timeout = ok and 3 or nil })
                    if touchmenu then touchmenu:updateItems() end
                end,
            },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

--------------------------------------------------------------------------
-- Frame: tab rail and header

function Dash:buildRail(rail_w)
    local n = #TABS
    local cell_h = math.floor(H / n)
    local rail = VerticalGroup:new{ align = "center" }
    for i, tab in ipairs(TABS) do
        local selected = tab.id == self.tab
        local fg = selected and WHITE or BLACK
        local content = VerticalGroup:new{
            align = "center",
            icon(ICON[tab.id], 46, fg),
            vspace(10),
            text(tab.label, 24, { style = "b", color = fg }),
        }
        local h = (i == n) and (H - cell_h * (n - 1)) or cell_h
        local cell = FrameContainer:new{
            width = rail_w, height = h, padding = 0, bordersize = 0,
            background = selected and BLACK or WHITE,
            CenterContainer:new{ dimen = Geom:new{ w = rail_w, h = h }, content },
        }
        local item = OverlapGroup:new{
            dimen = Geom:new{ w = rail_w, h = h }, allow_mirroring = false,
            cell,
        }
        if i < n and not selected and TABS[i + 1].id ~= self.tab then
            table.insert(item, VerticalGroup:new{
                VerticalSpan:new{ width = h - 1 },
                CenterContainer:new{ dimen = Geom:new{ w = rail_w, h = 1 }, hrule(rail_w - px(24), 1, LIGHT) },
            })
        end
        table.insert(rail, tappable(item, function() self:switchTab(tab.id) end))
    end
    return rail
end

function Dash:battery()
    if not Device:hasBattery() then return nil end
    local powerd = Device:getPowerDevice()
    local pct = powerd:getCapacity() or 0
    local level = math.max(1, math.min(5, math.floor(pct / 25 + 0.5) + 1))
    local g = HorizontalGroup:new{ align = "center", icon(ICON.battery[level], 30), hspace(8), text(pct .. "%", 24, { style = "b" }) }
    if powerd:isCharging() then table.insert(g, 1, icon(ICON.bolt, 24)); table.insert(g, 2, hspace(6)) end
    return g
end

function Dash:buildHeader(width, title, subtitle, show_time)
    local title_w = text(title, 46, { style = "b" })
    local left = HorizontalGroup:new{ align = "bottom", title_w }
    local right = HorizontalGroup:new{ align = "center" }
    if show_time and self.asleep_until then
        table.insert(right, text(T(_("Sleeping until %1"), short_time(self.asleep_until, self:use24())), 26, { style = "b" }))
        table.insert(right, hspace(24))
    elseif show_time then
        local tw = text(os.date("%a %d %b · ") .. short_time(os.time(), self:use24()), 26, { style = "b" })
        table.insert(right, self:clock(tw, function()
            tw:setText(os.date("%a %d %b · ") .. short_time(os.time(), self:use24()))
        end))
        table.insert(right, hspace(24))
    end
    table.insert(right, icon(ICON.wifi, 26, wifi_connected() and BLACK or LIGHT))
    table.insert(right, hspace(20))
    local bat = self:battery()
    if bat then table.insert(right, bat); table.insert(right, hspace(24)) end
    table.insert(right, icon(ICON.cog, 34))
    local right_tap = tappable(FrameContainer:new{ bordersize = 0, padding = px(8), right }, function() self:showControls() end)
    if subtitle and subtitle ~= "" then
        table.insert(left, hspace(20))
        local room = width - title_w:getSize().w - right_tap:getSize().w - px(60)
        table.insert(left, text(subtitle, 32, { style = "b", color = Blitbuffer.COLOR_GRAY_3, max_width = room }))
        left:resetLayout()
    end
    return VerticalGroup:new{
        align = "left",
        spread(width, left, right_tap, px(70)),
        vspace(8),
        hrule(width, px(3)),
    }
end

--------------------------------------------------------------------------
-- Pages

function Dash:weatherNow(w)
    local night = w.is_day == false
    local label, glyph = weather_info(w.code, night)
    return label, glyph
end

function Dash:stockRow(q, widths, sizes)
    local change, pct, glyph, color = nil, nil, nil, BLACK
    if q.price and q.prev and q.prev ~= 0 then
        change = q.price - q.prev
        pct = change / q.prev * 100
        glyph = change >= 0 and ICON.up or ICON.down
    end
    local sym = text(q.label or q.symbol, sizes.sym, { style = "b" })
    local price = text(q.missing and "—" or fmt_price(q.price), sizes.price, { style = "b" })
    local delta
    if pct then
        delta = HorizontalGroup:new{
            align = "center",
            icon(glyph, sizes.delta, color), hspace(6),
            text(string.format("%.2f%%", math.abs(pct)), sizes.delta, { style = "b", color = color }),
        }
    else
        delta = text("—", sizes.delta, { color = DARK })
    end
    return sym, price, delta, change
end

-- Next public holiday from today: name, days until (0 = today).
function Dash:nextHoliday()
    local data = self:holidayData()
    if self._holiday_keys_for ~= data then
        local keys = {}
        for k, list in pairs(data.days or {}) do
            for _, h in ipairs(list) do if h[2] then table.insert(keys, k); break end end
        end
        table.sort(keys)
        self._holiday_keys, self._holiday_keys_for = keys, data
    end
    local today = os.date("%Y-%m-%d")
    for _, k in ipairs(self._holiday_keys) do
        if k >= today then
            local y, m, d = k:match("(%d+)-(%d+)-(%d+)")
            local now = os.date("*t")
            local days = math.floor((date_at_noon(tonumber(y), tonumber(m), tonumber(d))
                - date_at_noon(now.year, now.month, now.day)) / 86400 + 0.5)
            for _, h in ipairs(data.days[k]) do
                if h[2] then return holiday_label(h[1]), days end
            end
        end
    end
end

function Dash:pageToday(cw, ch)
    local left_w = math.floor(cw * 0.47)
    local gap = px(36)
    local right_w = cw - left_w - 2 * gap - px(2)

    ---- Left: big clock, weather, details, quote
    -- Biggest clock that fits the column, sized for the widest time so it never jumps.
    local t, ampm = clock_text(self:use24())
    local widest = self:use24() and "20:08" or "10:08"
    local size = 196
    while size > 100 do
        local probe = text(widest, size, { style = "b" })
        local fits = probe:getSize().w + px(12) + px(80) <= left_w - px(16)
        probe:free()
        if fits then break end
        size = size - 8
    end
    local clock_box
    if self.asleep_until then
        clock_box = box(VerticalGroup:new{
            align = "left",
            HorizontalGroup:new{ align = "center", icon(ICON.moon, 84), hspace(24), text(_("Sleeping"), 84, { style = "b" }) },
            vspace(10),
            text(T(_("until %1 · press power to wake"), short_time(self.asleep_until, self:use24())), 30, { style = "b", color = DARK }),
        }, left_w, math.floor(size * 1.15))
    else
        local tw = text(t, size, { style = "b" })
        local aw = text(ampm, math.floor(size * 0.27), { style = "b" })
        local clock = self:clock(HorizontalGroup:new{ align = "bottom", tw, hspace(12), aw }, function()
            local nt, na = clock_text(self:use24())
            tw:setText(nt); aw:setText(na)
        end)
        clock_box = box(clock, left_w)
    end

    local w = self:get("weather")
    local today = self:forecast()[1] or {}
    local weather
    if w and w.temp then
        local label, glyph = self:weatherNow(w)
        weather = HorizontalGroup:new{
            align = "center",
            icon(glyph, 104),
            hspace(24),
            text(round(w.temp) .. "°", 92, { style = "b" }),
            hspace(24),
            VerticalGroup:new{
                align = "left",
                text(label, 34, { style = "b", max_width = left_w - px(320) }),
                text(T(_("feels %1°"), round(w.feels or w.temp)), 28, { color = DARK }),
                text((today.max and today.min) and (T(_("%1° / %2°"), round(today.max), round(today.min))
                    .. (today.rain and T(_(" · rain %1%"), round(today.rain)) or "")) or "", 28, { color = DARK }),
            },
        }
    else
        weather = VerticalGroup:new{ align = "left", text(_("Weather"), 34, { style = "b" }), text(_("Loads on the next update"), 26, { color = DARK }) }
    end
    weather = tappable(weather, function() self:switchTab("weather") end)

    -- Details: two columns of icon + value, then the next holiday across both.
    -- Details: AQI on its own row, two-column pairs, then the next holiday.
    local col_w = math.floor(left_w / 2)
    local row_h = px(58)
    local function item(glyph, value, bold, width)
        return box(HorizontalGroup:new{ align = "center",
            box(icon(glyph, 30, DARK), px(44), nil, "center"), hspace(12),
            text(value, 30, { style = bold and "b" or nil, max_width = (width or col_w) - px(60) }) }, width or col_w, row_h)
    end
    local details = VerticalGroup:new{ align = "left" }
    local air = self:get("air")
    if air and air.aqi then
        table.insert(details, item(ICON.leaf, T(_("AQI %1 · %2"), air.aqi, air.category), true, left_w))
    end
    local pairs_ = {}
    if w and w.humidity then table.insert(pairs_, item(ICON.humidity, T(_("Humidity %1%"), round(w.humidity)))) end
    if w and w.wind then table.insert(pairs_, item(ICON.wind, T(_("Wind %1 km/h"), round(w.wind)))) end
    if today.sunrise then table.insert(pairs_, item(ICON.sunrise, today.sunrise)) end
    if today.sunset then table.insert(pairs_, item(ICON.sunset, today.sunset)) end
    for i = 1, #pairs_, 2 do
        table.insert(details, HorizontalGroup:new{ align = "center", pairs_[i], pairs_[i + 1] or hspace(0) })
    end
    local hname, hdays = self:nextHoliday()
    if hname then
        local when = hdays == 0 and _("today") or (hdays == 1 and _("tomorrow") or T(_("in %1 days"), hdays))
        table.insert(details, item(ICON.gift, T(_("%1 %2"), hname, when), true, left_w))
    end

    self.quotes = self.quotes or dofile(PLUGIN_DIR .. "quotes.lua")
    local doy = tonumber(os.date("%j")) + tonumber(os.date("%Y")) * 366
    local q = self.quotes[(doy % #self.quotes) + 1]
    local quote = VerticalGroup:new{
        align = "left",
        textbox("“" .. q[1] .. "”", 28, left_w, { style = "i" }),
        vspace(6),
        text("— " .. q[2], 24, { color = DARK }),
    }
    local used = clock_box:getSize().h + px(14) + weather:getSize().h + px(24) + details:getSize().h + quote:getSize().h
    local left = VerticalGroup:new{
        align = "left",
        clock_box, vspace(14), weather, vspace(24), details,
        VerticalSpan:new{ width = math.max(px(16), ch - used) },
        quote,
    }

    ---- Right: tasks, notes preview, stocks
    local block_gap = px(20)
    local stocks = self:get("stocks", {})
    local items = stocks.items or {}
    local state = self:marketState()
    local status = state == "open" and _("US market open") or _("US market closed")
    local stock_block = VerticalGroup:new{
        align = "left",
        spread(right_w, caps(_("Stocks")), text(status, 22, { color = DARK })),
        vspace(4),
    }
    if #items == 0 then
        table.insert(stock_block, text(_("Waiting for the first update…"), 26, { color = DARK }))
    end
    for _, quote_item in ipairs(items) do
        local sym, price, delta = self:stockRow(quote_item, nil, { sym = 32, price = 32, delta = 28 })
        local row = HorizontalGroup:new{
            align = "center",
            box(sym, px(170)),
            box(price, px(190), nil, "right"),
            box(delta, right_w - px(360), nil, "right"),
        }
        table.insert(stock_block, box(row, right_w, px(60)))
    end
    stock_block = tappable(stock_block, function() self:switchTab("stocks") end)

    local notes = trim(self:get("notes", ""))
    local note_lines = 3
    local notes_body
    if notes == "" then
        notes_body = text(_("No notes yet · tap to write"), 26, { color = DARK })
    else
        notes_body = textbox(notes, 26, right_w, { height = math.floor(px(26) * 1.25 * note_lines) })
    end
    local notes_block = tappable(VerticalGroup:new{
        align = "left",
        caps(_("Notes")), vspace(6), notes_body,
    }, function() self:switchTab("notes") end)

    local tasks_h = ch - stock_block:getSize().h - notes_block:getSize().h - 4 * block_gap - 2
    local tasks = self:taskList(right_w, tasks_h, 30, px(58), true)
    local right = VerticalGroup:new{
        align = "left",
        topbox(tasks, right_w, tasks_h),
        VerticalSpan:new{ width = block_gap }, hrule(right_w, 1, LIGHT), VerticalSpan:new{ width = block_gap },
        notes_block,
        VerticalSpan:new{ width = block_gap }, hrule(right_w, 1, LIGHT), VerticalSpan:new{ width = block_gap },
        stock_block,
    }

    return HorizontalGroup:new{
        align = "top",
        topbox(left, left_w, ch),
        hspace(36),
        vrule(ch, px(2), LIGHT),
        hspace(36),
        right,
    }
end

-- Task list sized to (width, height). `compact` adds the section label used on Today.
function Dash:taskList(width, height, size, row_h, compact, columns)
    local tasks = self:tasks()
    local list = VerticalGroup:new{ align = "left" }
    if compact then
        table.insert(list, spread(width, caps(_("Tasks · tap to tick")),
            small_button("+", function() self:addTask() end, 26)))
        table.insert(list, vspace(6))
    end
    local order = {}
    for i, t in ipairs(tasks) do if not t.done then table.insert(order, i) end end
    for i, t in ipairs(tasks) do if t.done then table.insert(order, i) end end
    if #order == 0 then
        table.insert(list, textbox(_("No tasks yet. Tap + to add one.\nTap a task to tick it, hold to delete."), 26, width, { color = DARK }))
        list:resetLayout()
        return list
    end
    local header_h = list:getSize().h
    local per_col = math.max(1, math.floor((height - header_h) / row_h))
    columns = (#order > per_col) and (columns or 1) or 1
    local col_w = math.floor((width - (columns - 1) * px(40)) / columns)
    local capacity = per_col * columns
    local overflow = #order > capacity
    if overflow then capacity = capacity - 1 end
    local function row(idx)
        local t = tasks[idx]
        local mark = icon(t.done and ICON.checked or ICON.unchecked, size, t.done and DARK or BLACK)
        local label = text(t.text, size, { color = t.done and DARK or BLACK, max_width = col_w - px(56) })
        local r = HorizontalGroup:new{ align = "center", mark, hspace(18), label }
        if t.done then
            -- strike-through like a ticked paper list
            local lw = label:getSize().w
            r = OverlapGroup:new{
                dimen = Geom:new{ w = r:getSize().w, h = r:getSize().h }, allow_mirroring = false,
                r,
                VerticalGroup:new{ VerticalSpan:new{ width = math.floor(r:getSize().h / 2) },
                    HorizontalGroup:new{ HorizontalSpan:new{ width = mark:getSize().w + px(18) }, hrule(lw, px(2), DARK) } },
            }
        end
        return tappable(box(r, col_w, row_h), function() self:toggleTask(idx) end, function() self:deleteTask(idx) end)
    end
    local cols = HorizontalGroup:new{ align = "top" }
    local n = 0
    for c = 1, columns do
        local col = VerticalGroup:new{ align = "left" }
        for _ = 1, per_col do
            n = n + 1
            if n > capacity or not order[n] then break end
            table.insert(col, row(order[n]))
        end
        if c == columns and overflow then
            local more = text(T(_("+ %1 more — tap to see all"), #order - capacity), 22, { color = DARK })
            table.insert(col, tappable(box(more, col_w, row_h), function() self:showAllTasks() end))
        end
        if c > 1 then table.insert(cols, hspace(40)) end
        table.insert(cols, col)
        if n > capacity then break end
    end
    table.insert(list, cols)
    list:resetLayout()
    return list
end

function Dash:pageCalendar(cw, ch)
    local now = os.date("*t")
    local y, m = now.year, now.month + (self.month_offset or 0)
    while m < 1 do m = m + 12; y = y - 1 end
    while m > 12 do m = m - 12; y = y + 1 end
    local first = os.date("*t", date_at_noon(y, m, 1))
    local days_in_month = os.date("*t", date_at_noon(y, m + 1, 0)).day
    local lead = (first.wday + 5) % 7 -- Monday first
    local rows = math.ceil((lead + days_in_month) / 7)
    local is_this_month = (y == now.year and m == now.month)
    local en = self:panchangEnglish()

    -- Hindu months and Vikram Samvat year(s) this Gregorian month spans
    local pdays, months, seen, samvats = {}, {}, {}, {}
    for d = 1, days_in_month do
        local p = self:panchangDay(y, m, d)
        pdays[d] = p
        if p then
            local name = self:monthLabel(p)
            if not seen[name] then seen[name] = true; table.insert(months, name) end
            if samvats[#samvats] ~= p.samvat then table.insert(samvats, p.samvat) end
        end
    end
    local hindu = ""
    if #months > 0 then
        hindu = table.concat(months, " – ") .. "  ·  " .. (en and "Vikram Samvat " or "विक्रम संवत ") .. table.concat(samvats, "–")
    end

    local nav = HorizontalGroup:new{
        align = "center",
        small_button(_("Today"), function() self.month_offset = 0; self:redraw("ui") end),
        hspace(14),
        small_button("‹", function() self.month_offset = (self.month_offset or 0) - 1; self:redraw("ui") end, 30),
        hspace(10),
        small_button("›", function() self.month_offset = (self.month_offset or 0) + 1; self:redraw("ui") end, 30),
    }
    local month_title = text(os.date("%B %Y", date_at_noon(y, m, 1)), 34, { style = "b" })
    local title = HorizontalGroup:new{
        align = "center", month_title, hspace(24),
        text(hindu, 26, { color = DARK, max_width = cw - nav:getSize().w - month_title:getSize().w - px(60) }),
    }
    local top = spread(cw, title, nav)

    local sw, sh = px(30), px(20)
    local swatch = VerticalGroup:new{
        hrule(sw, 1, DARK),
        HorizontalGroup:new{ vrule(sh - 2, 1, DARK), hrule(sw - 2, sh - 2, SHADE), vrule(sh - 2, 1, DARK) },
        hrule(sw, 1, DARK),
    }
    local legend = HorizontalGroup:new{
        align = "center",
        icon(ICON.amavasya, 22), hspace(8), text(en and "Amavasya" or "अमावस्या", 22, { color = DARK }), hspace(26),
        icon(ICON.purnima, 22), hspace(8), text(en and "Purnima" or "पूर्णिमा", 22, { color = DARK }), hspace(26),
        swatch, hspace(8), text(_("public holiday"), 22, { color = DARK }), hspace(26),
    }
    table.insert(legend, text(T(_("tithi at sunrise in %1 · tap a day for details"), self:location().name), 20,
        { color = DARK, max_width = cw - legend:getSize().w }))
    legend:resetLayout()

    local cell_w = math.floor(cw / 7)
    local names_h = px(38)
    local pad = px(8)
    local cell_h = math.floor((ch - top:getSize().h - px(10) - names_h - px(2) - legend:getSize().h - px(10) - rows) / rows)
    local inner_w = cell_w - 2 * pad

    local function cell(day)
        local p = pdays[day]
        local hol = self:holidaysOn(y, m, day)
        local public = false
        for _, h in ipairs(hol) do if h[2] then public = true end end
        local today = is_this_month and day == now.day
        local num = text(tostring(day), 32, { style = (today or public) and "b" or nil, color = today and WHITE or BLACK })
        local badge = num
        if today then
            badge = FrameContainer:new{
                background = BLACK, bordersize = 0, radius = px(8), padding = 0,
                padding_left = px(8), padding_right = px(8), num,
            }
        end
        local mark
        if p and p.special == "amavasya" then mark = icon(ICON.amavasya, 24)
        elseif p and p.special == "purnima" then mark = icon(ICON.purnima, 24) end
        local head = HorizontalGroup:new{ align = "center", badge }
        if mark then table.insert(head, hspace(12)); table.insert(head, mark) end
        local content = VerticalGroup:new{ align = "left", head, vspace(2) }
        if p then
            local special = p.special ~= nil
            table.insert(content, text(self:tithiLabel(p), 23,
                { style = special and "b" or nil, color = special and BLACK or DARK, max_width = inner_w }))
        end
        local line_h = px(29)
        local max_lines = math.max(0, math.floor((cell_h - 2 * pad - content:getSize().h) / line_h))
        for i, h in ipairs(hol) do
            if i > max_lines then break end
            if i == max_lines and #hol > max_lines then
                table.insert(content, text(T(_("+%1 more"), #hol - i + 1), 18, { color = DARK }))
                break
            end
            table.insert(content, text(holiday_label(h[1]), 20,
                { style = h[2] and "b" or nil, color = h[2] and BLACK or DARK, max_width = inner_w }))
        end
        content:resetLayout()
        local frame = FrameContainer:new{
            width = cell_w, height = cell_h, bordersize = 0, padding = pad,
            background = public and SHADE or WHITE,
            topbox(content, inner_w, cell_h - 2 * pad),
        }
        return tappable(frame, function() self:showDayDetails(y, m, day) end)
    end

    local grid = VerticalGroup:new{ align = "left", top, vspace(10) }
    local names = HorizontalGroup:new{}
    for i, n in ipairs({ "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }) do
        table.insert(names, box(text(n, 24, { style = "b", color = i >= 6 and DARK or BLACK }), cell_w, names_h, "center"))
    end
    table.insert(grid, names)
    table.insert(grid, hrule(cell_w * 7, px(2), BLACK))
    local day = 1 - lead
    for r = 1, rows do
        local week = HorizontalGroup:new{ align = "top" }
        for _ = 1, 7 do
            if day >= 1 and day <= days_in_month then
                table.insert(week, cell(day))
            else
                table.insert(week, box(HorizontalSpan:new{ width = 0 }, cell_w, cell_h))
            end
            day = day + 1
        end
        table.insert(grid, week)
        if r < rows then table.insert(grid, hrule(cell_w * 7, 1, LIGHT)) end
    end
    table.insert(grid, vspace(10))
    table.insert(grid, legend)
    return grid
end

function Dash:pageTasks(cw, ch)
    local controls = HorizontalGroup:new{
        align = "center",
        small_button(_("+ Add task"), function() self:addTask() end),
        hspace(14),
        small_button(_("Clear done"), function() self:clearDone() end),
        hspace(14),
        small_button(_("Full list"), function() self:showAllTasks() end),
    }
    local top = spread(cw, text(_("Tap a task to tick it · hold to delete"), 24, { color = DARK }), controls)
    local list_h = ch - top:getSize().h - px(20)
    return VerticalGroup:new{
        align = "left",
        top, vspace(20),
        self:taskList(cw, list_h, 30, px(66), false, 2),
    }
end

function Dash:pageStocks(cw, ch)
    local s = self:get("stocks", {})
    local items = s.items or {}
    local footer_left = text(T(self:sleepMode() ~= "off"
        and _("Yahoo Finance · updated %1 · every 15 min while the US market is open, not 11 PM–6 AM")
        or _("Yahoo Finance · updated %1 · every 15 min while the US market is open"), ago(s.at)), 22, { color = DARK, max_width = cw - px(200) })
    local footer = spread(cw, footer_left, small_button(_("Edit stocks"), function() self:editSymbols() end))
    if #items == 0 then
        return VerticalGroup:new{ align = "left",
            topbox(textbox(_("No prices yet. They load on the next update, or tap the gear icon (top right) › Refresh now."), 28, cw, { color = DARK }), cw, ch - footer:getSize().h),
            footer }
    end
    local rows_h = ch - footer:getSize().h - px(16)
    local row_h = math.min(px(260), math.floor((rows_h - #items) / math.max(#items, 3)))
    local col_sym, col_price, col_delta = px(300), px(250), px(280)
    local spark_w = cw - col_sym - col_price - col_delta - px(60)
    local list = VerticalGroup:new{ align = "left" }
    for i, q in ipairs(items) do
        local sym, price, delta, change = self:stockRow(q, nil, { sym = 40, price = 44, delta = 30 })
        local left = VerticalGroup:new{ align = "left", sym, vspace(4), text(q.name or "", 22, { color = DARK, max_width = col_sym - px(10) }) }
        local ranges = {}
        if q.day_low and q.day_high then table.insert(ranges, T(_("Day %1–%2"), fmt_price(q.day_low), fmt_price(q.day_high))) end
        if q.year_low and q.year_high then table.insert(ranges, T(_("52 wk %1–%2"), fmt_price(q.year_low), fmt_price(q.year_high))) end
        local mid = VerticalGroup:new{ align = "right", price, vspace(4), text(q.currency or "", 22, { color = DARK }) }
        local chg = VerticalGroup:new{ align = "right", delta, vspace(4),
            text(change and string.format("%+.2f", change) or "", 24, { color = DARK }) }
        local spark = Sparkline:new{
            width = spark_w, height = math.max(px(40), row_h - px(56)), points = q.points,
            baseline = q.prev, thickness = math.max(2, px(3)),
            t0 = q.period and q.period.start, t1 = q.period and q.period.stop,
        }
        local numbers = VerticalGroup:new{
            align = "left",
            HorizontalGroup:new{ align = "center",
                box(left, col_sym), box(mid, col_price, nil, "right"), box(chg, col_delta, nil, "right") },
        }
        if #ranges > 0 and row_h >= px(150) then
            table.insert(numbers, vspace(10))
            table.insert(numbers, text(table.concat(ranges, "   ·   "), 24, { color = DARK, max_width = col_sym + col_price + col_delta }))
        end
        local row = HorizontalGroup:new{ align = "center", numbers, hspace(60), spark }
        table.insert(list, box(row, cw, row_h))
        if i < #items then table.insert(list, hrule(cw, 1, LIGHT)) end
    end
    return VerticalGroup:new{ align = "left", topbox(list, cw, rows_h), vspace(16), footer }
end

function Dash:pageWeather(cw, ch)
    local w = self:get("weather")
    local footer = spread(cw,
        text(T(_("Open-Meteo · updated %1 · hourly, paused %2"), ago(w and w.at),
            self:sleepMode() ~= "off" and _("11 PM–6 AM") or _("12–6 AM")), 22, { color = DARK }),
        small_button(_("Change location"), function() self:editLocation() end))
    if not (w and w.temp) then
        return VerticalGroup:new{ align = "left",
            topbox(textbox(_("No weather yet. It loads on the next update, or tap the gear icon (top right) › Refresh now."), 28, cw, { color = DARK }), cw, ch - footer:getSize().h),
            footer }
    end
    local label, glyph = self:weatherNow(w)
    local today = self:forecast()[1] or {}
    local details = VerticalGroup:new{
        align = "left",
        text(label, 46, { style = "b" }),
        vspace(8),
        text(T(_("Feels like %1°"), round(w.feels or w.temp)), 30),
        vspace(6),
        text(T(_("Humidity %1% · Wind %2 km/h"), round(w.humidity or 0), round(w.wind or 0)), 26, { color = DARK }),
        vspace(6),
        (function()
            local air = self:get("air")
            if not (air and air.aqi) then return VerticalSpan:new{ width = 0 } end
            return HorizontalGroup:new{ align = "center",
                icon(ICON.leaf, 28), hspace(10),
                text(T(_("AQI %1 · %2"), air.aqi, air.category), 28, { style = "b" }), hspace(14),
                text(T(_("(mainly %1)"), air.dominant or "PM2.5"), 24, { color = DARK }) }
        end)(),
        vspace(6),
        HorizontalGroup:new{ align = "center",
            icon(ICON.sunrise, 28, DARK), hspace(8), text(today.sunrise or "—", 26, { color = DARK }), hspace(24),
            icon(ICON.sunset, 28, DARK), hspace(8), text(today.sunset or "—", 26, { color = DARK }) },
    }
    local hero = HorizontalGroup:new{
        align = "center",
        box(icon(glyph, 190), px(260), nil, "center"),
        hspace(20),
        text(round(w.temp) .. "°", 170),
        hspace(70),
        details,
    }
    local days, today_key = self:forecast()
    local col = math.floor(cw / math.max(1, #days))
    local forecast = HorizontalGroup:new{ align = "top" }
    for i, d in ipairs(days) do
        local yy, mo, da = d.date:match("(%d+)-(%d+)-(%d+)")
        local name = d.date == today_key and _("Today") or (yy and os.date("%a", date_at_noon(tonumber(yy), tonumber(mo), tonumber(da))) or "?")
        local dlabel, dglyph = weather_info(d.code, false)
        local colw = VerticalGroup:new{
            align = "center",
            text(name, 34, { style = "b" }),
            vspace(16),
            icon(dglyph, 104),
            vspace(16),
            text(string.format("%s° / %s°", d.max and round(d.max) or "?", d.min and round(d.min) or "?"), 38, { style = "b" }),
            vspace(8),
            text(dlabel, 26, { color = DARK, max_width = col - px(10) }),
            text(d.rain and T(_("rain %1%"), d.rain) or "", 26, { color = DARK }),
        }
        table.insert(forecast, box(colw, col, nil, "center"))
    end
    local body = VerticalGroup:new{
        align = "left",
        box(hero, cw),
        vspace(24), hrule(cw, px(2), LIGHT), vspace(24),
        forecast,
    }
    return VerticalGroup:new{ align = "left", topbox(body, cw, ch - footer:getSize().h), footer }
end

function Dash:pageNotes(cw, ch)
    local notes = trim(self:get("notes", ""))
    local footer = text(_("Tap anywhere on the note to edit"), 22, { color = DARK })
    local body_h = ch - footer:getSize().h - px(16)
    local body
    if notes == "" then
        body = textbox(_("Nothing here yet. Tap to write a note."), 30, cw, { color = DARK })
    else
        body = textbox(notes, 30, cw, { height = body_h })
    end
    return tappable(VerticalGroup:new{ align = "left", topbox(body, cw, body_h), vspace(16), footer },
        function() self:editNotes() end)
end

function Dash:todaySubtitle()
    local now = os.date("*t")
    local parts = { now.day .. os.date(" %B") }
    local p = self:panchangDay(now.year, now.month, now.day)
    if p then table.insert(parts, self:panchangLine(p)) end
    local hol = self:holidaysOn(now.year, now.month, now.day)
    if hol[1] then table.insert(parts, holiday_label(hol[1][1])) end
    return table.concat(parts, " · ")
end

function Dash:buildPage()
    local rail_w = px(176)
    local margin = px(36)
    local always = self:tabBarAlwaysShown()
    local cw = W - (always and rail_w + px(4) or 0) - 2 * margin
    local tab = self.tab

    local titles = {
        today = { os.date("%A"), self:todaySubtitle() },
        calendar = { _("Calendar"), "" },
        tasks = { _("Tasks"), nil },
        stocks = { _("Stocks"), nil },
        weather = { _("Weather"), self:location().name },
        notes = { _("Notes"), "" },
    }
    if tab == "tasks" then
        local open, done = 0, 0
        for _, t in ipairs(self:tasks()) do if t.done then done = done + 1 else open = open + 1 end end
        titles.tasks[2] = T(_("%1 open · %2 done"), open, done)
    elseif tab == "stocks" then
        local state, p = self:marketState()
        if state == "open" and p then
            titles.stocks[2] = T(_("US market open · closes %1"), short_time(p.stop, self:use24()))
        elseif state == "pre" and p then
            titles.stocks[2] = T(_("US market opens %1"), os.date("%a ", p.start) .. short_time(p.start, self:use24()))
        else
            titles.stocks[2] = _("US market closed")
        end
    end
    if not titles[tab] then tab = "today"; self.tab = tab end

    local header = self:buildHeader(cw, titles[tab][1], titles[tab][2], tab ~= "today")
    local top_pad, gap, bottom_pad = px(20), px(24), px(24)
    local ch = H - top_pad - header:getSize().h - gap - bottom_pad
    local builders = {
        today = self.pageToday, calendar = self.pageCalendar, tasks = self.pageTasks,
        stocks = self.pageStocks, weather = self.pageWeather, notes = self.pageNotes,
    }
    local page = builders[tab](self, cw, ch)
    local content = VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = top_pad }, header, VerticalSpan:new{ width = gap }, page,
    }
    local row = HorizontalGroup:new{ align = "top" }
    self.rail_widget = nil
    if always then
        self.rail_widget = self:buildRail(rail_w)
        table.insert(row, self.rail_widget)
        table.insert(row, vrule(H, px(4), BLACK))
    end
    table.insert(row, HorizontalSpan:new{ width = margin })
    table.insert(row, content)
    row:resetLayout()
    local frame = FrameContainer:new{
        width = W, height = H, padding = 0, bordersize = 0, background = WHITE,
        row,
    }
    if always then return frame end
    local overlay
    if self.rail_open then
        self.rail_widget = self:buildRail(rail_w)
        overlay = HorizontalGroup:new{
            align = "top", self.rail_widget, vrule(H, px(4), BLACK),
        }
    else
        overlay = LeftContainer:new{
            dimen = Geom:new{ w = px(28), h = H },
            tappable(FrameContainer:new{
                padding = 0, bordersize = px(1), background = SHADE,
                CenterContainer:new{
                    dimen = Geom:new{ w = px(26), h = px(94) },
                    text("›", 36, { style = "b" }),
                },
            }, function() self:showRail() end),
        }
    end
    return OverlapGroup:new{
        dimen = Geom:new{ w = W, h = H }, allow_mirroring = false,
        frame, overlay,
    }
end

return Dash
