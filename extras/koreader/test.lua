-- Run from the KOReader directory with its bundled LuaJIT:
-- ./luajit /path/to/test.lua /path/to/nowcast.koplugin/main.lua
require("setupkoenv")
local JSON = require("json")
local timers, files = {}, {}
package.loaded["ui/uimanager"] = {
    scheduleIn = function(_, _, callback) timers[callback] = true end,
    unschedule = function(_, callback) timers[callback] = nil end,
}
package.loaded["ui/widget/container/widgetcontainer"] = {
    extend = function(_, object) return object end,
}
-- Isolate tests from the live reader's temporary snapshot.
io.open = function(path)
    return {
        write = function(_, content) files[path] = content; return true end,
        close = function() return true end,
    }
end
os.rename = function(old, new) files[new] = files[old]; files[old] = nil; return true end
local plugin = dofile(assert(arg[1]))
plugin.startSender = function() end -- Lifecycle test never starts network workers.
plugin.ui = { doc_props = { display_title = "Test book" } }
local function check(state, title, heartbeat)
    local sample = JSON.decode(assert(files["/tmp/nowcast-reading.json"]))
    assert(sample.state == state and sample.title == title)
    assert((next(timers) ~= nil) == heartbeat)
    assert(sample.source == "Kindle" and type(sample.observedAt) == "number")
    local count = 0
    for _ in pairs(sample) do count = count + 1 end
    assert(count == 5, "Unexpected private metadata")
end
plugin:init()
check("idle", "", false)
plugin:onReaderReady()
check("reading", "Test book", true)
plugin:onSuspend()
check("idle", "", false)
plugin:onResume()
check("reading", "Test book", true)
plugin.ui.doc_props.display_title = "Second book"
plugin.refresh()
check("reading", "Second book", true)
plugin:onCloseDocument()
check("idle", "", false)
plugin:onResume()
check("idle", "", false)
plugin.ui.doc_props = {}
plugin:onReaderReady()
check("idle", "", true)
plugin:onExit()
check("idle", "", false)
print("PASS: book change, suspend/resume, close, missing metadata, privacy fields")
