--[[
Bookshelf's progress bars in your Reading Log style.

Bookshelf draws the %bar of its home-screen lines with one painter,
lib/bookshelf_bar_paint (paintProgressBar). main.lua puts Reading Log in
front of it: when "Bookshelf progress bars" is on in Tools > Reading Log, or
a line's bar style is set to "Reading Log", the bar is drawn here instead, in
the style your cards use:

  Default        a rounded bar in your accent colour
  Cute           a row of hearts filling up
  Cyber          lit segments, like a readout
  Dark Academia  a ledger's double rule, a brass bar and a diamond at the tip
  a mix of your own   as its rings (hearts, segments or the pocket watch)
  Gothic         a thread of silk with a spider at the end
  Dachshund      paw prints
  Forest         a row of pines
  Ocean          a wave with a fish at its crest
  Space          a trail of stars to a ringed planet
  Honey          a bar of honey dripping
  Christmas      a string of lights
  Winter         snowflakes
  any other downloaded style: a rounded bar in its colours

The colours are the style's accents. The bar sits on Bookshelf's own card or
page, so its edges are blended with the colour read from under it, and an
accent too close to that colour is darkened (or lightened) until it reads.
Vertical and reversed bars, and bars too small to draw in, are left to
Bookshelf.
]]

local A = ...
local G = A.G
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local sin, cos, PI = math.sin, math.cos, math.pi

local B = {}

-- the downloaded styles that have a bar of their own
local PACK = { christmas = "lights", dachshund = "paws", forest = "pines", gothic = "silk",
    honey = "honey", ocean = "waves", space = "orbit", winter = "snow" }
-- a mix of your own: as its rings
local BY_RINGS = { hearts = "cute", segments = "cyber", watch = "academia" }

--- Which bar the style on now draws.
function B.design()
    local p = A.packs and A.packs.active and A.packs.active()
    if p then return PACK[p.id] or "plain" end
    local ok, now = pcall(A.styleNow)
    now = ok and now or "default"
    if now == "cute" or now == "cyber" or now == "academia" then return now end
    if now == "own" or now == "mixed" then return BY_RINGS[A.get("ring_shape")] or "plain" end
    return "plain"
end

-- ─── colours ─────────────────────────────────────────────────────────────────

local function under(bb, x, y, w, h)
    local ok, c = pcall(function()
        local px = bb:getPixel(min(bb:getWidth() - 1, max(0, x + 1)), min(bb:getHeight() - 1, max(0, floor(y + h / 2))))
        local v = px:getColorRGB32()
        return { v.r, v.g, v.b }
    end)
    return ok and c or { 255, 255, 255 }
end

-- hue, saturation and lightness (0..1), and back
local function toHsl(c)
    local r, g, b = c[1] / 255, c[2] / 255, c[3] / 255
    local hi, lo = max(r, g, b), min(r, g, b)
    local l = (hi + lo) / 2
    if hi == lo then return 0, 0, l end
    local d = hi - lo
    local s = l > 0.5 and d / (2 - hi - lo) or d / (hi + lo)
    local h
    if hi == r then h = (g - b) / d + (g < b and 6 or 0)
    elseif hi == g then h = (b - r) / d + 2
    else h = (r - g) / d + 4 end
    return h / 6, s, l
end
local function fromHsl(h, s, l)
    if s == 0 then local v = l * 255; return { v, v, v } end
    local function hue(p, q, t)
        if t < 0 then t = t + 1 elseif t > 1 then t = t - 1 end
        if t < 1 / 6 then return p + (q - p) * 6 * t end
        if t < 1 / 2 then return q end
        if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
        return p
    end
    local q = l < 0.5 and l * (1 + s) or l + s - l * s
    local p = 2 * l - q
    return { hue(p, q, h + 1 / 3) * 255, hue(p, q, h) * 255, hue(p, q, h - 1 / 3) * 255 }
end

local function colours(bg)
    local tone = A.tone("ink")
    local dark = A.luma(bg) < 128
    local ink = dark and { 236, 236, 236 } or { 24, 24, 24 }
    -- An accent that doesn't stand out from the page (a deep red on a dark
    -- shelf, a pale yellow on a white one) is made lighter or darker until it
    -- does, keeping its hue and how colourful it is: mixing it with white or
    -- black instead washed it out to a grey.
    local function strong(c)
        c = c or ink
        if abs(A.luma(c) - A.luma(bg)) >= 90 then return c end
        local h, sat, l = toHsl(c)
        if sat < 0.08 then return A.mix(c, ink, 0.6) end
        sat = min(1, sat * 1.1)
        local step = dark and 0.04 or -0.04
        local out = c
        for _ = 1, 20 do
            l = A.clamp(l + step, 0.05, 0.92)
            out = fromHsl(h, sat, l)
            if abs(A.luma(out) - A.luma(bg)) >= 90 or l <= 0.05 or l >= 0.92 then break end
        end
        return out
    end
    return {
        bg = bg, ink = ink,
        a = strong(tone.accent), b = strong(tone.accent2 or tone.accent),
        track = A.mix(bg, ink, 0.14), faint = A.mix(bg, ink, 0.32), line = A.mix(bg, ink, 0.7),
    }
end

-- ─── the bars ────────────────────────────────────────────────────────────────
-- Each draws in x, y, w, h with f (0..1) read, colours c.

local D = {}

local function rr(bb, x, y, w, h, r, rgb, c) G.rrect(bb, x, y, w, h, r, rgb, c.bg, false) end
local function disc(bb, cx, cy, r, rgb, c) G.disc(bb, cx, cy, r, rgb, c.bg, false) end
local function line(bb, pts, lw, rgb, c) G.polyline(bb, pts, lw, rgb, c.bg, false) end
local function sprite(bb, cx, cy, size, parts, c, turn) G.sprite(bb, cx, cy, size, turn or 0, parts, { lw = max(1, size * 0.06) }, c.bg, false) end

-- n things across the bar, how full each is
local function steps(w, each, lo)
    return max(lo or 3, floor(w / each))
end
local function share(f, n, i) return A.clamp(f * n - (i - 1), 0, 1) end

function D.plain(bb, x, y, w, h, f, c)
    local r = floor(h / 2)
    rr(bb, x, y, w, h, r, c.track, c)
    if f > 0 then rr(bb, x, y, max(h, floor(w * f + 0.5)), h, r, c.a, c) end
end

function D.cute(bb, x, y, w, h, f, c)
    local hw = h * 1.15
    local n = steps(w, hw * 1.2)
    local gap = (w - n * hw) / max(1, n - 1)
    for i = 1, n do
        local cx = x + hw / 2 + (i - 1) * (hw + gap)
        G.heart(bb, cx, y + h / 2, hw, h, { outer = share(f, n, i), line = c.a, fill = c.a, track = c.track,
            t = max(1, h * 0.08) }, c.bg, false)
    end
end

function D.cyber(bb, x, y, w, h, f, c)
    local da, db = abs(A.luma(c.a) - A.luma(c.bg)), abs(A.luma(c.b) - A.luma(c.bg))
    c.trail, c.head = (da >= db) and c.a or c.b, (da >= db) and c.b or c.a
    local n = steps(w, h * 0.9, 6)
    local gap = max(1, floor(h * 0.18))
    local sw = (w - (n - 1) * gap) / n
    local lit = f * n
    for i = 1, n do
        local sx = floor(x + (i - 1) * (sw + gap) + 0.5)
        local ew = floor(x + i * sw + (i - 1) * gap + 0.5) - sx
        G.rect(bb, sx, y, ew, h, c.track, false)
        local part = A.clamp(lit - (i - 1), 0, 1)
        if part > 0 then
            -- the last lit segment is the bright one, the trail in the accent
            -- that stands out more from the page
            local col = (i == ceil(lit)) and c.head or c.trail
            G.rect(bb, sx, y, max(1, floor(ew * part + 0.5)), h, col, false)
        end
    end
end

function D.academia(bb, x, y, w, h, f, c)
    local cy = y + h / 2
    local t = max(1, floor(h * 0.08))
    -- the ledger's double rule
    G.rect(bb, x, floor(cy - h * 0.22), w, t, c.faint, false)
    G.rect(bb, x, floor(cy + h * 0.22) - t + 1, w, t, c.faint, false)
    -- tenths, ticked
    for k = 1, 9 do
        G.rect(bb, floor(x + w * k / 10), floor(cy - h * 0.34), t, floor(h * 0.68), c.faint, false)
    end
    local fx = x + (w - h) * f + h / 2
    if f > 0 then rr(bb, x, floor(cy - h * 0.16), max(2, floor(fx - x)), max(2, floor(h * 0.32)), floor(h * 0.16), c.a, c) end
    sprite(bb, fx, cy, h, { { "r", 0, 0, 0.3, 0.3, PI / 4, 0.04, c.b, c.ink } }, c)
end

function D.silk(bb, x, y, w, h, f, c)
    local cy = y + h * 0.42
    line(bb, { x, cy, x + w, cy }, max(1, h * 0.06), c.faint, c)
    local sx = x + (w - h * 0.6) * f + h * 0.3
    if f > 0 then
        line(bb, { x, cy, sx, cy }, max(1.5, h * 0.12), c.a, c)
        -- knots in the thread
        local k = max(h * 1.4, 8)
        local px = x + k
        while px < sx - h * 0.4 do disc(bb, px, cy, max(1.2, h * 0.09), c.a, c); px = px + k end
    end
    -- the spider, hanging from its thread
    local s, ink = h * 0.95, c.ink
    local legs = {}
    for _, side in ipairs({ -1, 1 }) do
        for k, a in ipairs({ -0.32, -0.12, 0.1, 0.3 }) do
            local reach = 0.42 + (k == 1 and 0.04 or 0)
            legs[#legs + 1] = { "s", side * 0.12, a * 0.5, side * reach, a + (k > 2 and 0.12 or -0.1), 0.035, ink }
        end
    end
    local parts = legs
    parts[#parts + 1] = { "e", 0, 0.05, 0.17, 0.2, 0, ink, ink }
    parts[#parts + 1] = { "e", 0, -0.2, 0.1, 0.09, 0, ink, ink }
    sprite(bb, sx, cy + h * 0.12, s, parts, c)
end

local function paw(fill, line_c)
    return {
        { "e", 0, 0.14, 0.2, 0.16, 0, fill, line_c },
        { "e", -0.21, -0.07, 0.07, 0.09, -0.35, fill, line_c },
        { "e", -0.075, -0.2, 0.07, 0.09, -0.12, fill, line_c },
        { "e", 0.075, -0.2, 0.07, 0.09, 0.12, fill, line_c },
        { "e", 0.21, -0.07, 0.07, 0.09, 0.35, fill, line_c },
    }
end

function D.paws(bb, x, y, w, h, f, c)
    local n = steps(w, h * 1.1, 4)
    local each = w / n
    for i = 1, n do
        local on = share(f, n, i) >= 0.5
        local up = (i % 2 == 0) and -1 or 1
        sprite(bb, x + each * (i - 0.5), y + h / 2 + up * h * 0.08, h * 0.95,
            on and paw(c.a, c.a) or paw(c.track, c.faint), c, up * 0.25 + PI / 2)
    end
end

function D.pines(bb, x, y, w, h, f, c)
    local n = steps(w, h * 0.75, 5)
    local each = w / n
    for i = 1, n do
        local on = share(f, n, i) >= 0.5
        local grow = on and 1 or 0.78
        local fill, edge = on and c.a or c.track, on and c.a or c.faint
        sprite(bb, x + each * (i - 0.5), y + h / 2, h * grow, {
            { "r", 0, 0.38, 0.05, 0.12, 0, 0, on and c.line or c.faint, nil },
            { "t", 0, -0.5, -0.32, 0.34, 0.32, 0.34, fill, edge },
            { "t", 0, -0.5, -0.24, 0.05, 0.24, 0.05, fill, edge },
        }, c)
    end
end

function D.waves(bb, x, y, w, h, f, c)
    local cy, amp = y + h * 0.5, h * 0.2
    local period = max(h * 2.2, 12)
    local pts, done = {}, {}
    local fx = x + (w - h) * f + h * 0.2
    for px = x, x + w, 2 do
        local py = cy + sin((px - x) / period * 2 * PI) * amp
        pts[#pts + 1] = px; pts[#pts + 1] = py
        if px <= fx then done[#done + 1] = px; done[#done + 1] = py end
    end
    line(bb, pts, max(1, h * 0.1), c.faint, c)
    if #done >= 4 then line(bb, done, max(1.5, h * 0.22), c.a, c) end
    -- a fish riding the wave
    local fy = cy + sin((fx - x) / period * 2 * PI) * amp
    sprite(bb, fx + h * 0.3, fy - h * 0.05, h * 0.9, {
        { "t", -0.5, -0.18, -0.5, 0.18, -0.28, 0, c.b, c.ink },
        { "e", 0, 0, 0.32, 0.18, 0, c.b, c.ink },
        { "e", 0.16, -0.04, 0.035, 0.035, 0, c.ink, c.ink },
    }, c)
end

function D.orbit(bb, x, y, w, h, f, c)
    local cy = y + h / 2
    local px = x + (w - h) * f + h / 2
    -- stars ahead faint, behind bright and joined
    local n = steps(w, h * 0.9, 5)
    local last
    for i = 1, n do
        local sx = x + (i - 0.5) * w / n
        local sy = cy + ((i % 3) - 1) * h * 0.18
        if sx < px - h * 0.5 then
            if last then line(bb, { last[1], last[2], sx, sy }, max(1, h * 0.05), c.faint, c) end
            sprite(bb, sx, sy, h * 0.7, { { "*", 0, 0, 0.4, c.a } }, c)
            last = { sx, sy }
        elseif sx > px + h * 0.5 then
            disc(bb, sx, sy, max(1, h * 0.07), c.faint, c)
        end
    end
    sprite(bb, px, cy, h, {
        { "e", 0, 0, 0.3, 0.3, 0, c.b, c.ink },
        { "s", -0.5, 0.12, 0.5, -0.12, 0.045, c.ink },
    }, c)
end

function D.honey(bb, x, y, w, h, f, c)
    local bh = floor(h * 0.55)
    local r = floor(bh / 2)
    rr(bb, x, y, w, bh, r, c.track, c)
    if f <= 0 then return end
    local fw = max(bh, floor(w * f + 0.5))
    rr(bb, x, y, fw, bh, r, c.a, c)
    -- drips hanging from the honey
    local k = max(h * 1.6, 10)
    local i = 0
    local dx = x + k * 0.6
    while dx < x + fw - r do
        local long = (i % 3 == 1) and 0.42 or ((i % 3 == 2) and 0.22 or 0.32)
        local dl = h * long
        G.rect(bb, floor(dx - h * 0.07), y + bh - 1, max(1, floor(h * 0.14)), floor(dl), c.a, false)
        disc(bb, dx, y + bh + dl, max(1.5, h * 0.11), c.a, c)
        dx = dx + k
        i = i + 1
    end
end

local LIGHTS = { { 214, 48, 49 }, { 46, 160, 67 }, { 230, 180, 40 }, { 52, 120, 200 } }

function D.lights(bb, x, y, w, h, f, c)
    local n = steps(w, h * 1.1, 4)
    local each = w / n
    local top = y + h * 0.22
    -- the wire, sagging between bulbs
    local pts = {}
    for i = 0, n do
        local wx = x + each * i
        pts[#pts + 1] = wx; pts[#pts + 1] = top
        if i < n then pts[#pts + 1] = wx + each / 2; pts[#pts + 1] = top + h * 0.12 end
    end
    line(bb, pts, max(1, h * 0.07), c.line, c)
    for i = 1, n do
        local bx = x + each * (i - 0.5)
        local by = top + h * 0.12
        local on = share(f, n, i) >= 0.5
        local col = on and LIGHTS[(i - 1) % #LIGHTS + 1] or c.track
        G.rect(bb, floor(bx - h * 0.08), floor(by - h * 0.02), max(1, floor(h * 0.16)), max(1, floor(h * 0.14)), c.line, false)
        sprite(bb, bx, by + h * 0.36, h * 0.85, { { "e", 0, 0, 0.17, 0.26, 0, col, on and col or c.faint } }, c)
    end
end

local function flake(col)
    local parts = {}
    for k = 0, 2 do
        local a = k * PI / 3
        parts[#parts + 1] = { "s", -0.42 * cos(a), -0.42 * sin(a), 0.42 * cos(a), 0.42 * sin(a), 0.05, col }
    end
    return parts
end

function D.snow(bb, x, y, w, h, f, c)
    local cy = y + h / 2
    line(bb, { x, cy, x + w, cy }, max(1, h * 0.06), c.track, c)
    local n = steps(w, h * 1.05, 4)
    local each = w / n
    if f > 0 then line(bb, { x, cy, x + w * f, cy }, max(1.5, h * 0.12), c.faint, c) end
    for i = 1, n do
        local on = share(f, n, i) >= 0.5
        local sx = x + each * (i - 0.5)
        if on then sprite(bb, sx, cy, h * 0.95, flake(c.a), c)
        else disc(bb, sx, cy, max(1, h * 0.08), c.faint, c) end
    end
end

-- ─── painting ────────────────────────────────────────────────────────────────

--- Paint a bar; true when it was drawn (false: leave it to Bookshelf).
---
--- Bookshelf often repaints through a stand-in for the screen that clips every
--- call to a few rectangles (lib/bookshelf_clip_bb: changing shelves, lifting
--- a book). That stand-in has no setPixel, which the hearts, paws and every
--- curved edge need. So the bar is always drawn in a small bitmap of its own,
--- over a copy of what is on screen there, and copied back with one blit,
--- which the stand-in clips as it should.
function B.paint(bb, x, y, w, h, fraction)
    x, y, w, h = floor(x + 0.5), floor(y + 0.5), floor(w + 0.5), floor(h + 0.5)
    if w < 24 or h < 4 then return false end
    local f = A.clamp(tonumber(fraction) or 0, 0, 1)
    if f ~= f then f = 0 end
    local real = bb
    if type(bb) == "table" and rawget(bb, "_is_clip") then real = rawget(bb, "_bb") end
    -- only what is on the screen
    local rw, rh = real:getWidth(), real:getHeight()
    if x < 0 or y < 0 or x + w > rw or y + h > rh then return false end
    local Blitbuffer = require("ffi/blitbuffer")
    local off = Blitbuffer.new(w, h, real:getType())
    off:blitFrom(real, 0, 0, x, y, w, h)
    local c = colours(under(off, 0, 0, w, h))
    local which = B.design()
    -- the pictures need room; a thin bar is the plain one
    if h < 10 then which = "plain" end
    local draw = D[which] or D.plain
    local ok, err = pcall(draw, off, 0, 0, w, h, f, c)
    if not ok then
        A.log("Bookshelf bar:", which, err)
        off:blitFrom(real, 0, 0, x, y, w, h)
        pcall(D.plain, off, 0, 0, w, h, f, c)
    end
    bb:blitFrom(off, x, y, 0, 0, w, h)
    off:free()
    return true
end

B.DESIGNS = D
return B
