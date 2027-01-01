--[[
sheet.lua — a card over the screen, drawn like a day of the cover calendar.

The window part of dayview.lua, for other cards that draw their own content:
a trend's chart (panels.lua), the Log a session form (settings.lua). The
caller gives draw(self, w) -> canvas (with regions) and on_tap(self, region);
the X ("close" region), a tap outside the card, a swipe down or Back close it.
Read the first time it's needed (see A.sheet in init.lua).
]]

local A = ...

local floor, min, max = math.floor, math.min, math.max

local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange = require("ui/gesturerange")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen = Device.screen

local Sheet = InputContainer:extend{
    name = "readinglog_sheet",
    modal = true,
    dithered = true,
    -- draw(self, w) -> canvas; on_tap(self, region, ges); on_swipe(self, dir)
    draw = nil,
    on_tap = nil,
    on_swipe = nil,
    on_close = nil,
    -- the card's width: a share of the screen's, and of its height
    -- (full: the whole screen, a page of its own)
    full = false,
    w_share = 0.7,
    h_share = 0.5,
}

function Sheet:layout()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local w = min(floor(sw * self.w_share), floor(sh * self.h_share))
    if self.full then w = sw end
    -- (the height a full page has to fill)
    self.page_h = sh
    local old = self.card
    self.card = self:draw(w)
    -- (a very small screen: a narrower card until it fits)
    while not self.full and self.card.h > sh * 0.95 and w > sw * 0.5 do
        w = floor(w * 0.9)
        local too_big = self.card
        self.card = self:draw(w)
        if too_big and too_big.free and too_big ~= self.card then pcall(too_big.free, too_big) end
    end
    -- (the card it replaces: its text's memory back)
    if old and old ~= self.card and old.free then pcall(old.free, old) end
    local ch = min(self.card.h, self.full and sh or sh - 10)
    self.cx, self.cy = floor((sw - w) / 2), floor((sh - ch) / 2)
    self.card_dimen = Geom:new{ x = self.cx, y = self.cy, w = w, h = ch }
    self[1] = self.card
end

function Sheet:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self:layout()
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    local function all() return self.dimen end
    self.ges_events = {
        ReadingLogSheetTap = { GestureRange:new{ ges = "tap", range = all } },
        ReadingLogSheetHold = { GestureRange:new{ ges = "hold", range = all } },
        ReadingLogSheetSwipe = { GestureRange:new{ ges = "swipe", range = all } },
        -- KOReader's screenshot: two fingers on opposite corners
        ReadingLogSheetShot = { GestureRange:new{ ges = "two_finger_tap",
            scale = { self:diagonal() - Screen:scaleBySize(200), self:diagonal() }, rate = 1.0 } },
    }
    if Device:hasKeys() then
        self.key_events = { Close = { { Device.input.group.Back } } }
    end
end

function Sheet:paintTo(bb, x, y)
    self.card:paintTo(bb, (x or 0) + self.cx, (y or 0) + self.cy)
end

--- Draw it again (after a change): the area the old and new cards cover.
function Sheet:refresh()
    if self._closed then return end
    local old = self.card_dimen
    self:layout()
    local new = self.card_dimen
    local area = old and old:combine(new) or new
    UIManager:setDirty("all", "flashui", area, true)
end

function Sheet:close()
    if self._closed then return end
    self._closed = true
    UIManager:close(self, "flashui", self.card_dimen, true)
    if self.on_close then pcall(self.on_close, self) end
end
function Sheet:onClose() self:close() return true end
-- gone from the screen: its card's memory back
function Sheet:onCloseWidget()
    local c = self.card
    if c and c.free then pcall(c.free, c) end
end
function Sheet:onReadingLogSheetHold() return true end

function Sheet:diagonal()
    return math.sqrt(Screen:getWidth() ^ 2 + Screen:getHeight() ^ 2)
end

function Sheet:screenshot() return A.screenshot() end
function Sheet:onReadingLogSheetShot() return self:screenshot() end

function Sheet:onReadingLogSheetSwipe(_, ges)
    local dir = ges and ges.direction
    -- (a swipe corner to corner: KOReader's other screenshot gesture)
    if A.isScreenshotGesture(ges) then return A.screenshot() end
    if dir == "south" then self:close() return true end
    if self.on_swipe then pcall(self.on_swipe, self, dir) end
    return true
end

local function hit(regions, x, y)
    for _, r in ipairs(regions or {}) do
        if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then return r.id end
    end
    return nil
end

function Sheet:onReadingLogSheetTap(_, ges)
    local p = ges and ges.pos
    local region
    if p then region = hit(self.card.regions, p.x - self.cx, p.y - self.cy) end
    if region == "close" then self:close() return true end
    if region and self.on_tap then
        local ok, err = pcall(self.on_tap, self, region, ges)
        if not ok then A.log("sheet tap failed:", err) end
        return true
    end
    -- a tap inside the card that isn't on anything: leave it open
    if p and self.card_dimen and self.card_dimen:contains(p) then return true end
    self:close()
    return true
end

--- Show a sheet: o = { draw, on_tap, on_swipe, on_close, w_share, h_share, ... }
return function(o)
    local v = Sheet:new(o)
    UIManager:show(v, "flashui", v.card_dimen, nil, nil, true)
    return v
end
