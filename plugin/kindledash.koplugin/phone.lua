--[[--
"Edit from phone": a tiny web server inside KOReader, started on demand from the dashboard.

- Uses KOReader's own SimpleTCPServer + UIManager:insertZMQ (the HTTP Inspector plugin's mechanism),
  so requests are handled on the UI loop between screen updates.
- Every URL starts with a random access code (/<code>/...), shown on the Kindle as a QR code.
  Wrong codes are counted; after 20 the server stops.
- Opens the Kindle firewall port only while running; stops after IDLE_STOP seconds without requests.
- Plain HTML forms (POST → redirect), so any phone browser works. No app, no JavaScript.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local PORT = 8686
local IDLE_STOP = 15 * 60
local MAX_BAD = 20

local Phone = {}
Phone.__index = Phone

local function html_escape(s)
    return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function url_decode(s)
    s = (s or ""):gsub("+", " ")
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function parse_form(body)
    local out = {}
    for pair in (body or ""):gmatch("[^&]+") do
        local k, v = pair:match("^([^=]*)=?(.*)$")
        if k then out[url_decode(k)] = url_decode(v) end
    end
    return out
end

local function random_code()
    local alphabet = "abcdefghjkmnpqrstuvwxyz23456789"
    local f = io.open("/dev/urandom", "rb")
    local bytes = f and f:read(8)
    if f then f:close() end
    local code = {}
    for i = 1, 8 do
        local b = bytes and bytes:byte(i) or math.random(0, 255)
        local idx = b % #alphabet + 1
        code[i] = alphabet:sub(idx, idx)
    end
    return table.concat(code)
end

-- This device's LAN address: a connected UDP socket reveals the outgoing interface address without sending.
local function local_ip()
    local ok, ip = pcall(function()
        local socket = require("socket")
        local u = socket.udp()
        u:setpeername("192.0.2.1", 9) -- TEST-NET-1, never routed; no packet is sent for UDP connect
        local addr = u:getsockname()
        u:close()
        return addr
    end)
    if ok and ip and ip ~= "0.0.0.0" then return ip end
    return nil
end

local function firewall(open)
    if not Device:isKindle() then return end
    local op = open and "-A" or "-D"
    os.execute(string.format("iptables %s INPUT -p tcp --dport %d -m conntrack --ctstate NEW,ESTABLISHED -j ACCEPT 2>/dev/null", op, PORT))
    os.execute(string.format("iptables %s OUTPUT -p tcp --sport %d -m conntrack --ctstate ESTABLISHED -j ACCEPT 2>/dev/null", op, PORT))
end

-- dash: the dashboard plugin (uses its tasks/notes/symbols/location methods); on_stop: called once when stopped.
function Phone.start(dash, on_stop)
    local ip = local_ip()
    if not ip then return nil, "No network address. Is Wi-Fi connected?" end
    local self = setmetatable({ dash = dash, on_stop = on_stop, code = random_code(), bad = 0,
        last = os.time(), ip = ip }, Phone)
    self.url = string.format("http://%s:%d/%s/", ip, PORT, self.code)
    firewall(true)
    local ServerClass = require("ui/message/simpletcpserver")
    self.server = ServerClass:new{
        host = "*", port = PORT,
        receiveCallback = function(data, client) return self:onRequest(data, client) end,
    }
    local ok, err = self.server:start()
    if not ok then
        firewall(false)
        return nil, err
    end
    self.queue = UIManager:insertZMQ(self.server)
    self.idle_task = function() self:checkIdle() end
    UIManager:scheduleIn(60, self.idle_task)
    logger.info("kindledash: phone editing started on port", PORT)
    return self
end

function Phone:stop(reason)
    if self.stopped then return end
    self.stopped = true
    UIManager:unschedule(self.idle_task)
    if self.queue then UIManager:removeZMQ(self.queue) end
    pcall(function() self.server:stop() end)
    firewall(false)
    logger.info("kindledash: phone editing stopped:", reason or "")
    if self.on_stop then self.on_stop(reason) end
end

function Phone:checkIdle()
    if self.stopped then return end
    if os.time() - self.last >= IDLE_STOP then return self:stop("idle") end
    UIManager:scheduleIn(60, self.idle_task)
end

function Phone:respond(client, status, headers, body)
    local lines = { "HTTP/1.1 " .. status }
    headers = headers or {}
    headers["Content-Length"] = tostring(#(body or ""))
    headers["Connection"] = "close"
    headers["Cache-Control"] = "no-store"
    for k, v in pairs(headers) do table.insert(lines, k .. ": " .. v) end
    pcall(function() self.server:send(table.concat(lines, "\r\n") .. "\r\n\r\n" .. (body or ""), client) end)
end

function Phone:redirect(client, note)
    local loc = "/" .. self.code .. "/" .. (note and ("?done=" .. note) or "")
    return self:respond(client, "303 See Other", { Location = loc }, "")
end

function Phone:onRequest(data, client)
    local method, path = data:match("^(%u+) (%S+) HTTP")
    if not method then return self:respond(client, "400 Bad Request", nil, "") end
    if path == "/favicon.ico" then return self:respond(client, "404 Not Found", nil, "") end
    local code, rest = path:match("^/([^/?]+)(.*)$")
    if code ~= self.code then
        self.bad = self.bad + 1
        self:respond(client, "403 Forbidden", { ["Content-Type"] = "text/plain" }, "Wrong or expired link. Open it again from the Kindle.")
        if self.bad >= MAX_BAD then self:stop("too many wrong codes") end
        return
    end
    self.last = os.time()
    local route, query = rest:match("^/?([^?]*)%??(.*)$")
    if method == "GET" then
        local done = parse_form(query).done
        return self:respond(client, "200 OK", { ["Content-Type"] = "text/html; charset=utf-8" }, self:page(done))
    end
    if method ~= "POST" then return self:respond(client, "405 Method Not Allowed", nil, "") end
    local len = tonumber(data:match("[Cc]ontent%-[Ll]ength:%s*(%d+)") or "0") or 0
    local body = ""
    if len > 0 and len < 200000 then
        client:settimeout(2, "t")
        body = client:receive(len) or ""
    end
    local f = parse_form(body)
    local note = self:apply(route, f)
    return self:redirect(client, note)
end

-- Apply one form action; returns a short note shown at the top of the page.
function Phone:apply(route, f)
    local dash = self.dash
    if route == "task/add" and (f.text or ""):match("%S") then
        local tasks = dash:tasks()
        table.insert(tasks, { text = f.text:gsub("^%s+", ""):gsub("%s+$", ""):sub(1, 200), done = false, created = os.time() })
        dash:put("tasks", tasks)
        dash:changed()
        return "added"
    elseif route == "task/toggle" then
        local i = tonumber(f.i)
        local tasks = dash:tasks()
        if i and tasks[i] then
            tasks[i].done = not tasks[i].done
            tasks[i].done_at = tasks[i].done and os.time() or nil
            dash:put("tasks", tasks)
            dash:changed()
        end
        return "saved"
    elseif route == "task/delete" then
        local i = tonumber(f.i)
        local tasks = dash:tasks()
        if i and tasks[i] then
            table.remove(tasks, i)
            dash:put("tasks", tasks)
            dash:changed()
        end
        return "deleted"
    elseif route == "task/clear" then
        local kept = {}
        for _, t in ipairs(dash:tasks()) do if not t.done then table.insert(kept, t) end end
        dash:put("tasks", kept)
        dash:changed()
        return "cleared"
    elseif route == "notes" then
        dash:put("notes", ((f.notes or ""):gsub("\r\n", "\n")))
        dash:changed()
        return "saved"
    elseif route == "stocks" then
        dash:setSymbols(f.symbols or "")
        return "saved"
    elseif route == "location" then
        local ok, msg = dash:lookupLocation(f.city or "")
        return ok and "saved" or ("error:" .. (msg or "not found"))
    elseif route == "stop" then
        UIManager:nextTick(function() self:stop("stopped from phone") end)
        return "stopped"
    end
    return nil
end

function Phone:page(done)
    local dash = self.dash
    local base = "/" .. self.code .. "/"
    local out = {}
    local function w(s) table.insert(out, s) end
    w([[<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Kindle Dashboard</title><style>
body{font:17px/1.4 -apple-system,Segoe UI,Roboto,sans-serif;max-width:640px;margin:0 auto;padding:12px;color:#111}
h1{font-size:22px;margin:4px 0 12px}h2{font-size:18px;margin:22px 0 8px;border-bottom:2px solid #111;padding-bottom:4px}
.row{display:flex;align-items:center;gap:8px;padding:6px 0;border-bottom:1px solid #ddd}
.row form{margin:0}.t{flex:1;word-break:break-word}.done{color:#888;text-decoration:line-through}
input[type=text],textarea{width:100%;box-sizing:border-box;font:inherit;padding:10px;border:1px solid #999;border-radius:8px}
textarea{min-height:160px}button{font:inherit;padding:9px 14px;border-radius:8px;border:1px solid #111;background:#fff}
button.primary{background:#111;color:#fff}.inline{display:flex;gap:8px;margin-top:8px}.inline input{flex:1}
.note{background:#eef6ee;border:1px solid #9c9;padding:8px;border-radius:8px}.err{background:#fbeaea;border-color:#d99}
.muted{color:#666;font-size:14px}</style></head><body><h1>Kindle Dashboard</h1>]])
    if done then
        if done:match("^error:") then
            w('<p class="note err">' .. html_escape(done:sub(7)) .. "</p>")
        elseif done == "stopped" then
            w('<p class="note">Editing stopped. Close this page.</p></body></html>')
            return table.concat(out)
        else
            w('<p class="note">Saved. The Kindle shows it now.</p>')
        end
    end
    -- Tasks
    w("<h2>Tasks</h2>")
    local tasks = dash:tasks()
    if #tasks == 0 then w('<p class="muted">No tasks yet.</p>') end
    for i, t in ipairs(tasks) do
        w('<div class="row"><form method="post" action="' .. base .. 'task/toggle"><input type="hidden" name="i" value="' .. i
            .. '"><button aria-label="tick">' .. (t.done and "☑" or "☐") .. '</button></form><span class="t'
            .. (t.done and " done" or "") .. '">' .. html_escape(t.text) .. '</span><form method="post" action="' .. base
            .. 'task/delete"><input type="hidden" name="i" value="' .. i .. '"><button aria-label="delete">✕</button></form></div>')
    end
    w('<form method="post" action="' .. base .. 'task/add" class="inline"><input type="text" name="text" placeholder="New task" maxlength="200">'
        .. '<button class="primary">Add</button></form>')
    w('<form method="post" action="' .. base .. 'task/clear" class="inline"><button>Clear done tasks</button></form>')
    -- Notes
    w('<h2>Notes</h2><form method="post" action="' .. base .. 'notes"><textarea name="notes">'
        .. html_escape(dash:get("notes", "")) .. '</textarea><div class="inline"><button class="primary">Save notes</button></div></form>')
    -- Stocks
    w('<h2>Stocks</h2><form method="post" action="' .. base .. 'stocks"><input type="text" name="symbols" value="'
        .. html_escape(dash:symbolsText()) .. '"><p class="muted">Up to 5 Yahoo Finance symbols, e.g. IBM, AAPL, RELIANCE.NS, ^GSPC, USD/INR</p>'
        .. '<button class="primary">Save stocks</button></form>')
    -- Location
    w('<h2>Weather location</h2><form method="post" action="' .. base .. 'location"><input type="text" name="city" value="'
        .. html_escape(dash:location().name) .. '"><p class="muted">City name. Also sets the place whose sunrise defines the day\'s tithi.</p>'
        .. '<button class="primary">Save location</button></form>')
    w('<h2>Done?</h2><form method="post" action="' .. base .. 'stop"><button>Stop editing</button></form>'
        .. '<p class="muted">Editing also stops by itself after 15 minutes without changes.</p></body></html>')
    return table.concat(out)
end

Phone.PORT = PORT
return Phone
