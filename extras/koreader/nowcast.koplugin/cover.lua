-- Embedded e-book covers only. Never render a PDF page or take a screenshot.
return function(document)
    if not document or not document.loadDocument then return nil end
    local consent = io.open("/mnt/us/koreader/settings/nowcast/share-covers", "r")
    if not consent then return nil end
    consent:close()
    local image = document:getCoverPageImage()
    if not image then return nil end
    local ok, result = pcall(function()
        local w, h = image:getWidth(), image:getHeight()
        if w <= 0 or h <= 0 then return nil end
        local ratio = math.min(1, 384 / math.max(w, h))
        image = require("ui/renderimage"):scaleBlitBuffer(image,
            math.max(1, math.floor(w * ratio)), math.max(1, math.floor(h * ratio)))
        local tmp = "/tmp/nowcast-cover.jpg.tmp"
        if not image:writeToFile(tmp, "jpg", 75, false) then return nil end
        local file = io.open(tmp, "rb")
        if not file then return nil end
        local size = file:seek("end"); file:close()
        if not size or size > 131072 then os.remove(tmp); return nil end
        if not os.rename(tmp, "/tmp/nowcast-cover.jpg") then return nil end
        local hash = io.popen("sha256sum /tmp/nowcast-cover.jpg")
        if not hash then return nil end
        local value = hash:read("*l"); hash:close()
        return value and value:match("^([a-f0-9]+)")
    end)
    if image then image:free() end
    if ok and result and #result == 64 then return result end
end
