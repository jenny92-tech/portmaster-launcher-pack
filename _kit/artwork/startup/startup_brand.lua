-- INPUT: Pack's precomposed, opaque top-down startup tile
-- OUTPUT: one centered handoff frame in the current LÖVE window
-- POS: NX only, after committing settings and before relinquishing display
return function()
    local g = love.graphics
    local raw = love.filesystem.read("startup.rgba")
    local side = 480
    if not raw or #raw ~= side * side * 4 then return end
    local data = love.image.newImageData(side, side, "rgba8", love.data.newByteData(raw))
    local image = g.newImage(data)
    local w, h = g.getDimensions()
    local n = math.min(w, h)
    g.push("all")
    local ok, err = pcall(function()
        g.origin()
        g.setScissor()
        g.setColor(1, 1, 1, 1)
        g.clear(data:getPixel(0, 0))
        g.draw(image, math.floor((w-n)/2), math.floor((h-n)/2), 0, n/side, n/side)
        g.present()
    end)
    g.pop()
    image:release()
    data:release()
    if not ok then error(err) end
end
