-- Optional worker: only enabled by an explicitly provisioned curl.conf.
-- Run from KOReader's directory. curl verifies the configured CA and hostname.
require("setupkoenv")
local JSON = require("json")
local socket = require("socket")
local path = "/tmp/nowcast-reading.json"
local lastSent, lastCoverHash, nextAttempt = nil, nil, 0
while true do
    local file = io.open(path, "r")
    local data = file and file:read(2049)
    if file then file:close() end
    local ok, value = pcall(JSON.decode, data or "")
    local now = os.time()
    if ok and type(value) == "table" and type(value.observedAt) == "number" then
        local age = now - value.observedAt
        if age > 120 then break end
        if data ~= lastSent and #data <= 2048 and age >= -10 and age <= 90 and now >= nextAttempt then
            local original = data
            if value.coverHash and value.coverHash ~= lastCoverHash then
                local cover = io.open("/tmp/nowcast-cover.jpg", "rb")
                local bytes = cover and cover:read(131073)
                if cover then cover:close() end
                if bytes and #bytes <= 131072 then
                    local out = io.open("/tmp/nowcast-cover-outgoing.jpg", "wb")
                    if out then out:write(bytes); out:close() end
                    local pipe = io.popen("sha256sum /tmp/nowcast-cover-outgoing.jpg")
                    local hash = pipe and pipe:read("*l")
                    if pipe then pipe:close() end
                    if hash and hash:match("^([a-f0-9]+)") == value.coverHash then
                        local status = os.execute("curl --config /mnt/us/koreader/settings/nowcast/cover-curl.conf " ..
                            "--data-binary @/tmp/nowcast-cover-outgoing.jpg -o /dev/null >/dev/null 2>&1")
                        if status == 0 then lastCoverHash = value.coverHash end
                    end
                end
            end
            if value.coverHash ~= lastCoverHash then value.coverHash = nil end
            data = JSON.encode(value)
            -- Copy an atomic snapshot before curl opens it. No private data in argv.
            local out = io.open("/tmp/nowcast-outgoing.json", "w")
            if out then
                out:write(data); out:close()
                local status = os.execute("curl --config /mnt/us/koreader/settings/nowcast/curl.conf " ..
                    "--data-binary @/tmp/nowcast-outgoing.json -o /tmp/nowcast-send-result.json >/dev/null 2>&1")
                if status == 0 then
                    lastSent = original
                    local response = io.open("/tmp/nowcast-send-result.json", "r")
                    local body = response and response:read(1024)
                    if response then response:close() end
                    local valid, result = pcall(JSON.decode, body or "")
                    if valid and result.coverReady == false then lastCoverHash = nil end
                end
            end
            nextAttempt = now + 5
        end
    end
    socket.sleep(2)
end
