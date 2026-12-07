-- Test-only plugin: does nothing unless DASHTEST=<output dir> is set.
-- Checks the dashboard opens on start in landscape, renders every tab, handles taps and timers,
-- and restores the original screen rotation on close. Saves a screenshot per step.
local UIManager = require("ui/uimanager")
local Device = require("device")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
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
    local t = 0

    local function shot(name)
        UIManager:forceRePaint()
        Device.screen:shot(out .. "/" .. name .. ".png")
    end
    local function step(delay, label, fn)
        t = t + delay
        UIManager:scheduleIn(t, function()
            local ok, err = pcall(fn)
            if ok then
                logger.info("DASHTEST ok", label)
            else
                failures = failures + 1
                logger.err("DASHTEST FAIL", label, err)
            end
        end)
    end
    local function dash() return ui.kindledash end

    step(1.8, "opens on start", function() assert(dash().view, "dashboard did not open on start") end)
    step(0.2, "landscape while open", function()
        assert(Screen:getWidth() > Screen:getHeight(), "screen is not landscape")
        local m = tonumber(os.getenv("DASHTEST_MONTH") or "")
        if m then dash().month_offset = m end
    end)
    step(tonumber(os.getenv("DASHTEST_WAIT") or "15"), "today tab", function()
        dash():switchTab("today"); dash():redraw("full"); shot("1-today")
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
    step(1, "flip screen", function()
        dash():flip()
        assert(Screen:getWidth() > Screen:getHeight(), "not landscape after flip")
        shot((n + 2) .. "-flipped")
        dash():flip()
    end)
    step(1, "close dashboard", function()
        dash():close()
        assert(dash().view == nil, "dashboard still open after close")
    end)
    step(1, "rotation restored", function()
        assert(Screen:getRotationMode() == original_rotation,
            "rotation " .. tostring(Screen:getRotationMode()) .. " ~= original " .. tostring(original_rotation))
        shot((n + 3) .. "-file-browser")
    end)
    step(1, "quit", function()
        local f = io.open(out .. "/result.txt", "w")
        f:write(failures == 0 and "PASS\n" or ("FAIL " .. failures .. "\n"))
        f:close()
        UIManager:quit()
    end)
end

return Test
