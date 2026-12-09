local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local JSON = require("json")

-- Local snapshot, with optional explicitly provisioned HTTPS transport.
-- /tmp is volatile; consumers MUST expire snapshots after 90 seconds.
local path = "/tmp/nowcast-reading.json"
local Nowcast = WidgetContainer:extend{ name = "nowcast" }

function Nowcast:init()
    self.reading = false
    self.suspended = false
    self.coverHash = nil
    self.refresh = function()
        self:publish()
        if self.reading and not self.suspended then
            UIManager:scheduleIn(30, self.refresh)
        end
    end
    self:publish()
end

function Nowcast:publish()
    local title = self.reading and not self.suspended
        and self.ui.doc_props and self.ui.doc_props.display_title
    -- Reject missing or oversized metadata; never fall back to a file path.
    if type(title) ~= "string" or title == "" or #title > 400 or title:find("%c") then
        title = nil
    elseif select(2, title:gsub("[^\128-\191]", "")) > 100 then
        title = nil
    end
    local snapshot = {
        version = 1,
        state = title and "reading" or "idle",
        title = title or "",
        source = "Kindle",
        observedAt = os.time(),
    }
    if title and self.coverHash then snapshot.coverHash = self.coverHash end
    local ok, encoded = pcall(JSON.encode, snapshot)
    if not ok then return end
    local file = io.open(path .. ".tmp", "w")
    if not file then return end
    local written = file:write(encoded)
    local closed = file:close()
    if written and closed then os.rename(path .. ".tmp", path) end
end

function Nowcast:restartHeartbeat()
    UIManager:unschedule(self.refresh)
    self.refresh()
end

function Nowcast:onReaderReady()
    self.reading = true
    self.suspended = false
    local ok, hash = pcall(function()
        return dofile("plugins/nowcast.koplugin/cover.lua")(self.ui.document)
    end)
    self.coverHash = ok and hash or nil
    self:restartHeartbeat()
    self:startSender()
end

function Nowcast:onSuspend()
    self.suspended = true
    UIManager:unschedule(self.refresh)
    self:publish()
end

function Nowcast:onResume()
    self.suspended = false
    self:restartHeartbeat()
    self:startSender()
end

function Nowcast:startSender()
    local config = io.open("/mnt/us/koreader/settings/nowcast/curl.conf", "r")
    if not config then return end
    config:close()
    os.execute("cd /mnt/us/koreader && start-stop-daemon -S -b -m " ..
        "-p /tmp/nowcast-sender.pid -x /mnt/us/koreader/luajit -- " ..
        "plugins/nowcast.koplugin/sender.lua >/dev/null 2>&1")
end

function Nowcast:onCloseDocument()
    self.reading = false
    self.coverHash = nil
    UIManager:unschedule(self.refresh)
    self:publish()
end

function Nowcast:onCloseWidget()
    self:onCloseDocument()
end

function Nowcast:onExit()
    self:onCloseDocument()
end

return Nowcast
