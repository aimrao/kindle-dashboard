-- Test-only plugin: does nothing unless DASHTEST=<output dir> is set.
-- Checks the dashboard opens on start in landscape, renders every tab, handles taps and timers,
-- and restores the original screen rotation on close. Saves a screenshot per step.
local UIManager = require("ui/uimanager")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local time = require("ui/time")
local Screen = Device.screen

local Test = WidgetContainer:extend{ name = "dashtest", is_doc_only = false }
local started = false

function Test:init()
    local out = os.getenv("DASHTEST")
    if not out or started then return end
    started = true
    local ui = self.ui
    local failures = 0
    local original_rotation = Screen:getRotationMode()
    local original_sleep_screen = G_reader_settings:readSetting("screensaver_type")
    local naps = {}
    local steps = {}

    local function shot(name)
        UIManager:forceRePaint()
        Device.screen:shot(out .. "/" .. name .. ".png")
    end
    local function step(delay, label, fn)
        table.insert(steps, { delay = delay, label = label, run = fn })
    end
    local function dash() return ui.kindledash end
    local function gesture(kind, x, y, direction)
        UIManager:forceRePaint()
        return dash().view:handleEvent(Event:new("Gesture", {
            ges = kind, pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, direction = direction,
        }))
    end
    local function queued(action)
        for _, task in ipairs(UIManager._task_queue) do
            if task.action == action then return true end
        end
        return false
    end
    local function content_width()
        local width
        local build = dash().buildHeader
        dash().buildHeader = function(self, w, ...)
            width = w
            return build(self, w, ...)
        end
        local ok, err = pcall(dash().redraw, dash(), "ui")
        dash().buildHeader = build
        assert(ok, err)
        return width
    end
    local hidden_width, rail_timer
    -- Naps shorter than 15 s are skipped, so wait out the end of a minute before forcing one.
    local function wait_past_minute()
        local left = 60 - os.time() % 60
        if left < 17 then os.execute("sleep " .. (left + 1)) end
    end

    step(1.8, "opens on start", function() assert(dash().view, "dashboard did not open on start") end)
    step(0.1, "sleep screen is leave-as-is while open", function()
        assert(G_reader_settings:readSetting("screensaver_type") == "disable", "screensaver_type not switched to disable")
    end)
    step(0.2, "landscape while open", function()
        assert(Screen:getWidth() > Screen:getHeight(), "screen is not landscape")
        assert(not dash():tabBarAlwaysShown() and not dash().rail_open, "tab bar should default to hidden")
        hidden_width = content_width()
        assert(not dash().rail_widget, "hidden mode built a permanent rail")
        dash():setTabBar("always")
        local scale = Screen:getWidth() / 1448
        assert(hidden_width - content_width() == math.floor(176 * scale + 0.5) + math.floor(4 * scale + 0.5),
            "hidden layout did not reclaim the rail width")
        assert(dash().rail_widget, "always-shown rail missing")
        dash():setTabBar("hidden")
        local m = tonumber(os.getenv("DASHTEST_MONTH") or "")
        if m then dash().month_offset = m end
    end)
    step(tonumber(os.getenv("DASHTEST_WAIT") or "15"), "today tab", function()
        dash():switchTab("today"); dash():redraw("full"); shot("1-today")
    end)
    step(0.1, "forecast starts today even if the data starts yesterday", function()
        local saved = dash():get("weather")
        local today = os.date("%Y-%m-%d")
        dash():put("weather", { at = os.time(), temp = 20, days = {
            { date = os.date("%Y-%m-%d", os.time() - 86400) }, { date = today }, { date = os.date("%Y-%m-%d", os.time() + 86400) } } })
        local days, key = dash():forecast()
        dash():put("weather", saved)
        assert(key == today and days[1].date == today and #days == 2, "forecast should skip yesterday")
    end)
    step(0.1, "air quality and currency pair fetched", function()
        local empty = os.getenv("DASHTEST_EMPTY") == "1"
        local expected = empty and "IBM, GTLB, SNDK" or "IBM, GTLB, SNDK, USD/INR"
        assert(dash():symbolsText() == expected, "symbols shown as " .. dash():symbolsText())
        if not dash():get("weather") then logger.warn("DASHTEST offline? skipping network checks"); return end
        local air = dash():get("air")
        assert(air and type(air.aqi) == "number" and air.category, "air quality missing after weather update")
        local items = (dash():get("stocks") or {}).items or {}
        local fx = items[4]
        if not empty then
            assert(fx and fx.symbol == "USDINR=X" and fx.label == "USD/INR", "USD/INR not fetched as a currency pair")
        end
    end)
    local n = 2
    for _, tab in ipairs({ "calendar", "tasks", "stocks", "weather", "notes" }) do
        local idx = n
        step(1, tab .. " tab", function()
            dash():switchTab(tab)
            if tab == "calendar" and tonumber(os.getenv("DASHTEST_MONTH") or "") then
                dash().month_offset = tonumber(os.getenv("DASHTEST_MONTH")); dash():redraw("ui")
            end
            shot(idx .. "-" .. tab)
        end)
        n = n + 1
    end
    step(1, "calendar day details", function()
        local P = dash():panchang()
        local p = dash():panchangDay(2026, 11, 9)
        assert(p and p.special == "amavasya", "expected Amavasya on 2026-11-09")
        local hol = dash():holidaysOn(2026, 11, 8)
        assert(hol[1] and hol[1][1]:find("Diwali"), "expected Diwali on 2026-11-08")
        assert(P.day(2026, 5, 20, 12.97, 77.59).adhik, "expected Adhik Jyeshtha in May 2026")
        dash():switchTab("calendar")
        dash():showDayDetails(2026, 11, 8)
        shot(n .. "a-day-details")
        UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
    end)
    step(1, "calendar in English", function()
        dash():put("panchang_en", true)
        dash():redraw("full")
        shot(n .. "b-calendar-english")
        dash():put("panchang_en", false)
    end)
    step(1, "clock tick and task toggle", function()
        dash():switchTab("today")
        dash():onTick()
        if #dash():tasks() > 0 then dash():toggleTask(1) end
        shot(n .. "-today-toggled")
    end)
    step(1, "task list", function() dash():showAllTasks(); shot((n + 1) .. "-task-list") end)
    step(1, "close task list", function()
        UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
        if #dash():tasks() > 0 then dash():toggleTask(1) end
    end)
    step(0.2, "edge swipe reveals an in-page rail", function()
        dash():switchTab("today")
        local view = dash().view
        local windows = #UIManager._window_stack
        dash().last_touch = 0
        gesture("swipe", 1, 200, "east")
        assert(dash().rail_open and dash().rail_widget, "edge swipe did not reveal rail")
        assert(dash().view == view and #UIManager._window_stack == windows, "rail opened another window")
        assert(dash().last_touch >= os.time() - 1, "swipe did not mark activity")
        rail_timer = dash().rail_task
        assert(queued(rail_timer), "auto-hide timer not scheduled")
        assert(content_width() == hidden_width, "overlay narrowed the page")
        shot("tabs-overlay")
    end)
    step(0.2, "rail survives minute, full and midnight redraws", function()
        dash():onTick()
        assert(dash().rail_open and dash().rail_task == rail_timer, "minute tick lost rail state")
        dash().ticks = 29
        dash():onTick()
        assert(dash().rail_open and dash().rail_task == rail_timer, "full tick lost rail state")
        dash().today_key = "yesterday"
        dash():onTick()
        assert(dash().rail_open and dash().rail_task == rail_timer, "midnight redraw lost rail state")
        shot("tabs-overlay-after-ticks")
    end)
    step(0.2, "outside tap closes without activating the page", function()
        -- Tap exactly on the underlying gear: it must dismiss only the overlay.
        local windows = #UIManager._window_stack
        gesture("tap", Screen:getWidth() - 50, 45)
        assert(not dash().rail_open and not queued(rail_timer), "outside tap left rail or timer open")
        assert(#UIManager._window_stack == windows, "outside tap reached the page beneath the rail")
    end)
    step(0.2, "handle and rail selection consume taps", function()
        dash().last_touch = 0
        gesture("tap", 10, Screen:getHeight() / 2)
        assert(dash().rail_open, "handle did not reveal rail")
        assert(dash().last_touch >= os.time() - 1, "tap did not mark activity")
        rail_timer = dash().rail_task
        gesture("tap", 50, Screen:getHeight() / 4)
        assert(dash().tab == "calendar" and not dash().rail_open, "rail selection did not switch and close")
        assert(not queued(rail_timer), "selection left auto-hide scheduled")
        dash():showRail()
        rail_timer = dash().rail_task
        gesture("tap", 50, Screen:getHeight() / 4)
        assert(not dash().rail_open and not queued(rail_timer), "selected-tab tap should also close rail")
    end)
    step(0.2, "horizontal swipes navigate tabs, not calendar months", function()
        dash().month_offset = 3
        gesture("swipe", 400, 400, "west")
        assert(dash().tab == "tasks", "left swipe did not select next tab")
        gesture("swipe", 400, 400, "east")
        assert(dash().tab == "calendar" and dash().month_offset == 0, "right swipe did not select previous tab")
        dash().month_offset = 3
        gesture("swipe", 400, 400, "north")
        assert(dash().tab == "calendar" and dash().month_offset == 3, "vertical swipe changed tab/month")
        gesture("tap", Screen:getWidth() - 60, 155)
        assert(dash().tab == "calendar" and dash().month_offset == 4, "calendar next-month arrow failed")
        gesture("tap", Screen:getWidth() - 117, 155)
        assert(dash().tab == "calendar" and dash().month_offset == 3, "calendar previous-month arrow failed")
        dash():switchTab("today")
        gesture("swipe", 400, 400, "east")
        assert(dash().tab == "notes", "previous tab did not wrap")
        gesture("swipe", 400, 400, "west")
        assert(dash().tab == "today", "next tab did not wrap")
    end)
    step(0.2, "always-shown mode cancels transient rail", function()
        dash():showRail()
        rail_timer = dash().rail_task
        dash():setTabBar("always")
        assert(not dash().rail_open and not queued(rail_timer), "mode change left transient rail/timer")
        gesture("swipe", 1, 200, "west")
        assert(dash().tab == "calendar" and not dash().rail_open, "always-shown swipe failed")
        gesture("tap", 50, Screen:getHeight() / 4)
        assert(dash().rail_widget and not dash().rail_open, "permanent rail was hidden")
        shot("tabs-always-shown")
        dash():setTabBar("hidden")
        dash():showRail()
        rail_timer = dash().rail_task
    end)
    step(10.3, "rail auto-hides after ten seconds", function()
        assert(not dash().rail_open and not dash().rail_task and not queued(rail_timer), "auto-hide failed")
        assert(content_width() == hidden_width, "auto-hide changed full-width layout")
    end)
    step(0.2, "suspend closes rail and cancels timer", function()
        dash():showRail()
        rail_timer = dash().rail_task
        dash():onSuspend()
        assert(not dash().rail_open and not dash().rail_widget and not queued(rail_timer), "suspend retained rail/timer")
        dash():onResume()
        assert(not dash().rail_open, "resume reopened transient rail")
    end)
    step(1, "phone editing starts", function()
        dash():showPhoneEdit()
        assert(dash().phone and dash().phone.url, "phone server did not start")
        local f = io.open(out .. "/phone_url.txt", "w"); f:write(dash().phone.url); f:close()
    end)
    step(1, "phone QR screen", function()
        assert(dash().phone_panel, "QR panel not shown")
        shot((n + 1) .. "a-phone-qr")
    end)
    step(8, "phone edits applied", function()
        local function read(name)
            local f = io.open(out .. "/" .. name); if not f then return "" end
            local v = f:read("*a"); f:close(); return v
        end
        assert(read("phone_page.html"):find("Kindle Dashboard", 1, true), "phone page did not load")
        assert(read("phone_add.txt") == "303", "add task returned " .. read("phone_add.txt"))
        assert(read("phone_bad.txt") == "403", "wrong code returned " .. read("phone_bad.txt"))
        local found = false
        for _i, t in ipairs(dash():tasks()) do if t.text == "Call the plumber (from phone)" then found = true end end
        assert(found, "task added from phone not found")
        assert(dash():get("notes", "") == "Edited on the phone", "notes not updated from phone")
        assert(dash().phone == nil, "phone editing should have stopped after Stop was pressed")
        assert(dash().phone_panel == nil, "QR panel should close when editing stops")
    end)
    step(1, "nights are clock-only with sleep mode on", function()
        local night = os.time{ year = 2026, month = 12, day = 7, hour = 23, min = 30 }
        local noon = os.time{ year = 2026, month = 12, day = 7, hour = 12, min = 0 }
        dash():setSleepMode("naps")
        assert(dash():quietNight(night) and not dash():quietNight(noon), "naps: 11:30 PM should be quiet, noon not")
        dash():setSleepMode("off")
        assert(not dash():quietNight(night), "sleep off: nights should keep updating")
    end)
    step(0.1, "sleep mode schedules a nap", function()
        wait_past_minute()
        dash().nap_fn = function(seconds) table.insert(naps, seconds); return seconds end
        dash():setSleepMode("deep")
        dash():showRail()
        dash().last_touch = 0
        assert(dash():napBlocker() == "tab bar open", "transient rail did not block napping")
        dash():setTabBar("always")
        dash():switchTab("today")
        dash().last_touch = 0
        dash():maybeNap()
        assert(dash().nap_blocker == nil, "unexpected nap blocker: " .. tostring(dash().nap_blocker))
    end)
    step(4, "night screen or day nap", function()
        if dash().asleep_until then shot((n + 1) .. "b-sleeping") end
        if #naps == 0 then
            wait_past_minute()
            dash().last_touch = 0
            dash():maybeNap()
        end
    end)
    step(5, "nap happened", function()
        assert(#naps >= 1, "no nap happened (blocker: " .. tostring(dash().nap_blocker) .. ")")
        local h = tonumber(os.date("%H"))
        local night = (h >= 23 or h < 6) and dash():sleepMode() == "deep"
        if night then
            assert(naps[1] > 60, "deep sleep at night should last until 6 AM, got " .. naps[1])
        else
            assert(naps[1] <= 60, "nap should end at the next minute, got " .. naps[1])
        end
        logger.info("DASHTEST nap seconds", naps[1], dash():sleepMode(), night and "(night)" or "")
        -- "naps" keeps the clock running at night: never more than a minute.
        naps = {}
        dash().asleep_until = nil
        dash():setSleepMode("naps")
        dash().last_touch = 0
        wait_past_minute()
        dash():doNap()
        assert(naps[1] and naps[1] <= 60, "naps mode slept " .. tostring(naps[1]) .. " s")
        assert(dash().asleep_until == nil, "naps mode should not show the night screen")
    end)
    step(1, "clock ticks right after a suspend", function()
        -- On the Kindle, wall time moves on during a nap but KOReader's timer clock does not.
        local real_time = os.time
        dash().nap_fn = function(seconds)
            os.time = function(t) if t then return real_time(t) end return real_time() + seconds end
            return seconds
        end
        dash().last_touch = 0
        wait_past_minute()
        dash():scheduleTick()
        local ok, err = pcall(dash().doNap, dash())
        os.time = real_time
        dash().nap_fn = function(seconds) table.insert(naps, seconds); return seconds end
        assert(ok, err)
        local due
        for _, task in ipairs(UIManager._task_queue) do
            if task.action == dash().tick_task then due = time.to_s(task.time - time.now()) end
        end
        assert(due and due <= 1, "clock tick should run at once after waking, due in " .. tostring(due))
    end)
    step(1, "early wake keeps it awake", function()
        dash().nap_fn = function() return 0 end -- simulates the power button waking it at once
        dash().last_touch = 0
        wait_past_minute()
        dash():doNap()
        assert(dash().asleep_until == nil, "night screen should clear after an early wake")
        assert(dash():napBlocker() == "recently used", "expected to stay awake, got " .. tostring(dash():napBlocker()))
        dash():setSleepMode("off")
        dash().last_touch = 0
        dash():maybeNap()
        assert(dash().nap_blocker == "off", "sleep off should block naps")
        dash().nap_fn = nil
        dash():setTabBar("hidden")
    end)
    step(1, "flip screen", function()
        dash():flip()
        assert(Screen:getWidth() > Screen:getHeight(), "not landscape after flip")
        shot((n + 2) .. "-flipped")
        dash():flip()
    end)
    step(1, "hold closes dashboard without reaching underlying task", function()
        dash():switchTab("tasks")
        local windows = #UIManager._window_stack
        dash():showRail()
        rail_timer = dash().rail_task
        gesture("hold", Screen:getWidth() / 2, 200)
        assert(dash().view == nil, "dashboard still open after close")
        assert(not dash().rail_open and not queued(rail_timer), "close retained rail/timer")
        assert(#UIManager._window_stack == windows - 1, "hold reached a page handler")
    end)
    step(1, "rotation restored", function()
        assert(Screen:getRotationMode() == original_rotation,
            "rotation " .. tostring(Screen:getRotationMode()) .. " ~= original " .. tostring(original_rotation))
        assert(G_reader_settings:readSetting("screensaver_type") == original_sleep_screen,
            "sleep screen setting not restored: " .. tostring(G_reader_settings:readSetting("screensaver_type")))
        shot((n + 3) .. "-file-browser")
    end)
    step(1, "quit", function()
        local f = io.open(out .. "/result.txt", "w")
        f:write(failures == 0 and "PASS\n" or ("FAIL " .. failures .. "\n"))
        f:close()
        UIManager:quit()
    end)
    -- Use relative delays: waiting for a minute boundary must not collapse later steps into one tick.
    local function run_step(i)
        local s = steps[i]
        if not s then return end
        UIManager:scheduleIn(s.delay, function()
            local ok, err = pcall(s.run)
            if ok then
                logger.info("DASHTEST ok", s.label)
            else
                failures = failures + 1
                logger.err("DASHTEST FAIL", s.label, err)
            end
            run_step(i + 1)
        end)
    end
    run_step(1)
end

return Test
