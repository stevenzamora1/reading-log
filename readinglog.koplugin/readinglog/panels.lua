--[[
Reading Log panels: one builder per card.

A builder takes `env` and returns a Canvas:
  env.w, env.h      the box to fill, in pixels
  env.tone          resolved card colours (see A.tone)
  env.ts            text-size multiplier (1 = normal; small text gets it all, see boost)
  env.cfg(key, d)   this card's saved setting
  env.refresh       call to redraw this card after a background read lands
  env.nested        true inside the dashboard (panel keeps its own rectangle)
  env.native        on its own on the home screen: the app's card is the card
                    (no frame of our own; see A.nativeTone)
  env.slot          which saved set a slotted card uses (tbr / deadline)

Sizes are worked out from the box: `s` is how big the box is against the
card's reference design, and every length is a reference length times `s`.
]]

local A = ...
local T = A._
local D = A.D
local P = {}
A.panels = P
A.state = A.state or {}

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local round = A.round

--- A card's height for its width (its shape): what it was designed at, or
--- what it asks for itself (`shape`, for a card whose settings change it,
--- such as the Book club's year).
function A.cardRatio(name, w)
    local def = P[name]
    if not def then return 0.5 end
    if def.shape then
        local ok, r, rn = pcall(def.shape, name)
        if ok and r then return (w < 760 and rn) or r end
    end
    return (w < 760 and def.ratio_narrow) or def.ratio or 0.5
end

--- A card's share of a Dashboard page (its row's height).
function A.cardWeight(name)
    local def = P[name]
    if def and def.weight then
        local ok, v = pcall(def.weight, name)
        if ok and v then return v end
    end
    return A.DASH_WEIGHT and A.DASH_WEIGHT[name] or 0.25
end

-- Smallest text worth drawing: about 1.2 mm on the screen in hand.
local function minFont()
    return max(9, floor(A.screen():scaleBySize(13) / 2))
end

-- How much of the text-size boost a font of reference size n gets: all of it
-- for small text (labels, captions, axis figures: the text that is hard to
-- read on e-ink), none for big text (titles, clock, big figures, which are
-- already easy to read and would otherwise crowd everything else off the
-- card), in between on a slope.
-- On top of that, the reader's own Text size (ts above the base A.TEXT_SCALE)
-- reaches every text: small text fully, big text at half strength, so a
-- change shows on the big figures too without pushing the rest off the card.
local function boost(n, ts)
    ts = ts or 1
    local base = A.TEXT_SCALE or 1
    local small = A.clamp((36 - n) / 16, 0, 1)
    local own = ts / base
    return (1 + (base - 1) * small) * (1 + (own - 1) * max(0.5, small))
end
A.textBoost = boost

-- Returns px(n) for lengths and fpx(n) for font sizes, both scaled by s.
local function scaler(s, ts)
    local floor_px = minFont()
    return function(n) return max(1, floor(n * s + 0.5)) end,
           function(n) return max(floor_px, floor(n * s * boost(n, ts) + 0.5)) end
end

A.panelScaler = scaler

local function card(env, s)
    local radius = max(4, round(32 * s))
    radius = min(radius, floor(min(env.w, env.h) / 4))
    if env.native or env.bare then
        -- The page is the card: nothing drawn under the content,
        -- or a soft frameless panel for the tinted styles. (`bare`: a card on
        -- a see-through wallpaper, which draws no background at all.)
        return A.canvas{ w = env.w, h = env.h, tone = env.tone, radius = radius,
            plain = env.bare or not env.tone.panel, bleed = env.bleed }
    end
    return A.canvas{
        w = env.w, h = env.h, tone = env.tone, radius = radius,
        border_w = env.tone.border and (env.tone.border_thin and max(1, round(2 * s)) or max(2, round(4 * s))) or 0,
        bleed = env.bleed and not env.nested,
        page = env.page,
        behind = env.behind,
    }
end

-- Over a Simple UI wallpaper (the Dashboard's page left clear, see
-- modules.lua), text that sits straight on the page gets a plate behind it
-- in the page colour, framed like the tab bar, so it stays readable on any
-- wallpaper. Without a wallpaper nothing changes. Returns the padding to
-- inset the text by.
local function platePad(px) return px(26), px(18) end
local function plate(c, x, y, w, h, px)
    local bg, fg, _, accent = A.plateColours()
    local r = A.THEMES[A.themeId()].square and 0 or max(6, floor(min(h * 0.3, px(32))))
    local CYT = A.cutTheme()
    if CYT then
        -- the Cyber theme: framed like its cards, two corners cut off
        local tone = { bg = bg, border = A.mix(fg, bg, 0.6), accent = accent }
        local bw, inv = max(1, round(px(2))), c.inv
        c:mark("plateCY", x, y, w, h, r, bw, bg, fg, accent, inv)
        c:op(function(bb, ox, oy) CYT.frame(bb, ox + x, oy + y, w, h, r, bw, tone, A.BEHIND, inv) end)
        return
    end
    c:frame(x, y, w, h, r, max(2, round(px(3))), fg, bg, A.BEHIND)
end

-- Two centred lines for a card with nothing to show yet.
local function emptyState(env, c, s, heading, line1, line2)
    local _, fpx = scaler(s, env.ts)
    local tone = env.tone
    local pad = round(36 * s)
    if heading then
        c:label(heading, fpx(22), pad, round(26 * s), { bold = true, caps = true, color = tone.accent, max_w = env.w - 2 * pad })
    end
    local t1 = c:text(line1, fpx(30), { bold = true, color = tone.fg, max_w = env.w - 2 * pad })
    local t2 = line2 and c:textbox(line2, fpx(22), env.w - 2 * pad, 2, { color = tone.muted, align = "center" }) or nil
    local total = t1.h + (t2 and (t2.h + round(6 * s)) or 0)
    local y = floor((env.h - total) / 2) + (heading and round(10 * s) or 0)
    c:put(t1, env.w / 2, y, "c")
    if t2 then c:put(t2, (env.w - t2.w) / 2, y + t1.h + round(6 * s)) end
    return c
end

local function monthLetter(m)
    return A.i18n.monthLetter(m)
end

local function shortMonth(m)
    return A.date("%b", os.time{ year = 2024, month = m, day = 15, hour = 12 })
end

-- The month the Monthly cards show: this one, or one the reader stepped back
-- to with the arrows on the Monthly page (A.state.month_offset, 0 to -12).
-- Returns year, month, whether it is this month.
function A.viewMonth()
    local off = A.clamp(floor(tonumber(A.state.month_offset) or 0), -(D.BACK_MONTHS or 12), 0)
    local t = os.date("*t")
    local vt = os.date("*t", os.time{ year = t.year, month = t.month + off, day = 1, hour = 12 })
    return vt.year, vt.month, off == 0
end

-- The year the Yearly cards show: this one, or one the reader stepped back
-- to with the arrows on the Yearly page (A.state.year_offset, 0 to -10).
-- Returns the year, and whether it is this one.
function A.viewYear()
    local off = A.clamp(floor(tonumber(A.state.year_offset) or 0), -(D.BACK_YEARS or 10), 0)
    local y = tonumber(os.date("%Y")) + off
    return y, off == 0
end

-- "September", or "September 2025" for a month of another year.
function A.monthTitle(y, m)
    local name = A.date("%B", os.time{ year = y, month = m, day = 15, hour = 12 })
    if y ~= tonumber(os.date("%Y")) then name = name .. " " .. y end
    return name
end

-- ════════════════════════════════════════════════════════════════════════════
-- Banner: clock, date, and a two-line name for the library
-- ════════════════════════════════════════════════════════════════════════════

P.banner = {
    does = T("flashes the screen clean"),
    title = T("Banner"), tone = "ink", ratio = 0.19, ratio_narrow = 0.42, tick = true,
    summary = T("Clock, date and your library's name, or today's reading at a glance. Works offline."),
}

-- Tapping the clock flashes the whole screen once: the manual cure for
-- ghosting, wherever it came from.
function P.banner.tap() A.cleanScreen() end

-- The time as text, and "PM" (or nil) for a twelve-hour clock.
local function clockText(now)
    if G_reader_settings and G_reader_settings:isTrue("twelve_hour_clock") then
        return (os.date("%I:%M", now):gsub("^0", "")), os.date("%p", now)
    end
    return os.date("%H:%M", now), nil
end

-- Three looks, picked in the card's settings (Style):
--   heading  (default) like the Yearly and Monthly page headings: the date as
--            a small accent line over the time in big bold type, your two
--            lines the same way on the right. On the Dashboard it sits
--            straight on the page, with no card round it.
--   glance   the time and date, with today's pages, minutes and streak
--   classic  thin digits, a divider, serif lines
function P.banner.build(env)
    local style = env.cfg("style", "heading")
    if style == "classic" then return P.banner.classic(env) end
    if style == "glance" then return P.banner.glance(env) end
    return P.banner.heading(env)
end

function P.banner.heading(env)
    local w, h = env.w, env.h
    local s = min(h / 170, w / 700)
    local px, fpx = scaler(s, env.ts)
    local c, fg, accent, muted, accent2
    if env.nested then
        local page_bg, page_fg, page_dark, page_accent = A.dashPage()
        if env.see then page_bg, page_fg, page_dark, page_accent = A.plateColours() end
        fg, accent = page_fg, page_accent
        c = A.canvas{ w = w, h = h, plain = true }
        muted = A.mix(page_bg, page_fg, 0.72)
        local th = A.theme()
        accent2 = A.shown(page_dark and th.gold2 or th.wine2)
    else
        c = card(env, s)
        fg, accent, muted, accent2 = env.tone.fg, env.tone.accent, env.tone.muted, env.tone.accent2
    end
    local CYT = A.cutTheme()
    local pad = env.nested and 0 or px(36)
    local see = env.nested and env.see
    local plate_x, plate_y = 0, 0
    if see then plate_x, plate_y = platePad(px); pad = plate_x end
    local now = os.time()
    local time_str, suffix = clockText(now)
    local kicker = A.date("%A", now) .. "  \xE2\x80\xA2  " .. tonumber(os.date("%d", now)) .. " " .. A.date("%B", now)
    local t_k = c:text(kicker, fpx(24), { bold = true, caps = true, color = accent })
    local t_t = c:text(time_str, fpx(84), { bold = true, color = fg })
    local t_suf = suffix and c:text(suffix, fpx(30), { bold = true, color = muted }) or nil
    local tight = round(t_t.h * 0.14)
    local block = t_k.h + t_t.h - tight
    local y = floor((h - block) / 2)
    local line1, line2 = env.cfg("line1", ""), env.cfg("line2", "")
    if see then
        local left_w = max(t_k.w, t_t.w + (t_suf and (t_suf.w + px(10)) or 0))
        local pw = (line1 ~= "" or line2 ~= "") and w or min(w, left_w + 2 * plate_x)
        local ph = min(h, block + 2 * plate_y)
        plate(c, 0, floor((h - ph) / 2), pw, ph, px)
    end
    c:put(t_k, pad, y)
    local ty = y + t_k.h - tight
    if CYT then
        CYT.glitch(c, time_str, fpx(84), pad - round(t_t.px * 0.03), ty, { color = fg, color2 = accent2 })
    else
        c:put(t_t, pad - round(t_t.px * 0.03), ty)
    end
    if t_suf then c:put(t_suf, pad + t_t.w + px(10), ty + t_t.base, "l", "base") end
    local left_w = max(t_k.w, t_t.w + (t_suf and (t_suf.w + px(10)) or 0))

    -- your two lines, right-aligned, in the same small-over-big pattern
    local room = w - 2 * pad - left_w - px(48)
    if room > px(120) and (line1 ~= "" or line2 ~= "") then
        local t1 = line1 ~= "" and c:text(line1, fpx(24), { bold = true, caps = true, color = muted, max_w = room }) or nil
        local f2 = fpx(50)
        local t2 = line2 ~= "" and c:text(line2, f2, { bold = true, color = fg }) or nil
        if t2 and t2.w > room then
            t2 = c:text(line2, max(minFont(), floor(f2 * max(0.55, room / t2.w))), { bold = true, color = fg, max_w = room })
        end
        -- the big line sits on the clock's baseline
        local base = ty + t_t.base
        if t2 then c:put(t2, w - pad, base, "r", "base") end
        if t1 then c:put(t1, w - pad, y + t_k.base, "r", "base") end
    end
    return c
end

function P.banner.glance(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(h / 200, w / 760)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local pad = px(36)
    local now = os.time()
    local time_str, suffix = clockText(now)
    local t_k = c:text(A.date("%A", now) .. "  \xE2\x80\xA2  " .. tonumber(os.date("%d", now)) .. " " .. A.date("%b", now),
        fpx(22), { bold = true, caps = true, color = tone.accent })
    local t_t = c:text(time_str, fpx(76), { bold = true, color = tone.fg })
    local t_suf = suffix and c:text(suffix, fpx(26), { bold = true, color = tone.muted }) or nil
    local tight = round(t_t.h * 0.14)
    local y = floor((h - (t_k.h + t_t.h - tight)) / 2)
    c:put(t_k, pad, y)
    local ty = y + t_k.h - tight
    local CYT = A.cutTheme()
    if CYT then
        CYT.glitch(c, time_str, fpx(76), pad - round(t_t.px * 0.03), ty, { color = tone.fg })
    else
        c:put(t_t, pad - round(t_t.px * 0.03), ty)
    end
    if t_suf then c:put(t_suf, pad + t_t.w + px(8), ty + t_t.base, "l", "base") end
    local left_w = max(t_k.w, t_t.w + (t_suf and (t_suf.w + px(8)) or 0))

    -- today at a glance: pages, minutes, streak (the Activity rings' figures)
    local st
    if env.sample then st = { today = { pages = 24, secs = 1560 }, streak = 5 }
    else st = D.stats(env.refresh) end
    local vals
    if st then
        vals = {
            { A.thousands(st.today.pages or 0), (st.today.pages == 1) and T("page today") or T("pages today"), tone.accent },
            { A.fmtMinutes((st.today.secs or 0) / 60), T("read today"), tone.accent2 },
            { tostring(st.streak or 0), A.i18n.ngettext("day streak", "day streak", st.streak or 0), tone.fg },
        }
    else
        local dash = st == false and "\xE2\x80\x94" or "\xE2\x80\xA6"
        vals = { { dash, T("pages today"), tone.accent }, { dash, T("read today"), tone.accent2 }, { dash, T("day streak"), tone.fg } }
    end
    local x0 = pad + left_w + px(40)
    local area = w - pad - x0
    if area < px(200) then return c end
    local cw = area / 3
    for i, v in ipairs(vals) do
        local cx = x0 + (i - 1) * cw
        local t_l = c:text(v[2], fpx(19), { bold = true, caps = true, color = tone.muted, max_w = cw - px(12) })
        local t_v = c:text(v[1], fpx(54), { bold = true, color = tone.fg, max_w = cw - px(12) })
        local bh = t_v.h + t_l.h - round(t_v.h * 0.12)
        local by = floor((h - bh) / 2)
        -- a short bar in the figure's colour, as on the Month totals card
        c:rrect(cx, by + round(t_v.h * 0.2), max(3, px(6)), bh - round(t_v.h * 0.3), max(2, px(3)), v[3], tone.bg)
        c:put(t_v, cx + px(18), by)
        c:put(t_l, cx + px(18), by + t_v.h - round(t_v.h * 0.12))
    end
    return c
end

function P.banner.classic(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(h / 210, w / 640)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local pad = px(40)
    local now = os.time()

    local twelve = G_reader_settings and G_reader_settings:isTrue("twelve_hour_clock")
    local time_str, suffix
    if twelve then
        time_str = (os.date("%I:%M", now):gsub("^0", ""))
        suffix = os.date("%p", now)
    else
        time_str = os.date("%H:%M", now)
    end
    local date_str = A.date("%A", now) .. ", " .. tonumber(os.date("%d", now)) .. " " .. A.date("%B", now)

    local line1 = env.cfg("line1", "")
    local line2 = env.cfg("line2", "")
    local has_right = (line1 ~= "" or line2 ~= "")

    local t_time = c:text(time_str, fpx(82), { color = tone.fg })
    local t_suf = suffix and c:text(suffix, fpx(28), { color = tone.muted, bold = true }) or nil
    local t_date = c:text(date_str, fpx(27), { color = tone.accent })
    local left_w = max(t_time.w + (t_suf and (t_suf.w + px(10)) or 0), t_date.w)

    -- The big digits carry a lot of built-in leading; pull the date up under them.
    local tighten = round(t_time.h * 0.16)
    local block_h = t_time.h + t_date.h - tighten
    local y0 = floor((h - block_h) / 2) - round(t_time.h * 0.03)

    local div_x = pad + left_w + px(44)
    local right_room = w - pad - (div_x + px(40))
    local t1, t2
    if has_right and right_room > px(150) then
        local f1, f2 = fpx(44), fpx(64)
        t1 = line1 ~= "" and c:text(line1, f1, { serif = true, color = tone.fg }) or nil
        t2 = line2 ~= "" and c:text(line2, f2, { serif = true, color = tone.fg }) or nil
        local need = max(t1 and t1.w or 0, t2 and t2.w or 0)
        if need > right_room then
            -- Shrink to fit, down to a size that still reads as a title (on a
            -- tall banner that is a long way down); past that, an ellipsis.
            local k = max(0.4, right_room / need)
            f1, f2 = max(minFont(), floor(f1 * k)), max(minFont(), floor(f2 * k))
            t1 = line1 ~= "" and c:text(line1, f1, { serif = true, color = tone.fg, max_w = right_room }) or nil
            t2 = line2 ~= "" and c:text(line2, f2, { serif = true, color = tone.fg, max_w = right_room }) or nil
        end
    else
        has_right = false
    end

    local lx = pad
    if not has_right then lx = floor((w - left_w) / 2) end
    c:put(t_time, lx, y0)
    if t_suf then c:put(t_suf, lx + t_time.w + px(10), y0 + t_time.base, "l", "base") end
    c:put(t_date, lx, y0 + t_time.h - tighten)

    if has_right then
        c:rect(div_x, 0, max(2, px(3)), h, tone.accent)
        local gap = t1 and t2 and -round((t2.h) * 0.14) or 0
        local rh = (t1 and t1.h or 0) + (t2 and t2.h or 0) + gap
        local ry = floor((h - rh) / 2)
        if t1 then c:put(t1, w - pad, ry, "r"); ry = ry + t1.h + gap end
        if t2 then c:put(t2, w - pad, ry, "r") end
    end
    return c
end

-- ════════════════════════════════════════════════════════════════════════════
-- Continue reading
-- ════════════════════════════════════════════════════════════════════════════

-- ─── polaroids ───────────────────────────────────────────────────────────────
-- The Polaroid look: each day's cover in a white frame with a wide bottom
-- edge (the day's time read written on it), a little crooked, like photos
-- pinned to a board.

local POLA_M, POLA_B = 0.06, 0.27           -- the frame's sides and top, and its bottom (x its width)
local POLA_RATIO = POLA_M + 1.5 * (1 - 2 * POLA_M) + POLA_B
local function polaroidOn() return A.get("calendar_look", "plain") == "polaroid" end
local function polaroidLook(tone)
    if tone.dark then
        return { frame = { 238, 236, 230 }, edge = { 170, 170, 166 }, shadow = A.mix(tone.bg, { 0, 0, 0 }, 0.6),
            caption = { 24, 24, 24 }, photo_edge = { 120, 120, 118 } }
    end
    return { frame = { 255, 255, 253 }, edge = { 204, 204, 200 }, shadow = A.mix(tone.bg, { 0, 0, 0 }, 0.16),
        caption = { 24, 24, 24 }, photo_edge = { 128, 128, 126 } }
end
-- a different tilt for each day, 2 to 4 degrees either way, never straight
local TILTS = { -4, 3, -2, 4, -3, 2 }
local function tiltFor(day, month)
    return math.rad(TILTS[((day * 7 + month * 3) % 6) + 1])
end
A.polaroidLook = polaroidLook

-- One polaroid of width pw centred on cx, cy, turned by ang.
local function polaroid(c, cx, cy, pw, ang, book, caption, f_cap, px, L)
    local m, mb = pw * POLA_M, pw * POLA_B
    local photo_w = floor(pw - 2 * m)
    local photo_h = floor(photo_w * 1.5)
    local ph = pw * POLA_RATIO
    local sh = max(1, px(3)) / pw
    c:sprite(cx, cy, pw, ang, {
        { "r", sh * 0.6, sh, 0.5, 0.5 * POLA_RATIO, 0, 0.012, L.shadow, nil },
        { "r", 0, 0, 0.5, 0.5 * POLA_RATIO, 0, 0.012, L.frame, L.edge },
    }, { lw = 1 })
    -- the photo sits a little above the middle: the bottom edge is the wide one
    local d = (mb - m) / 2
    local pcx, pcy = cx + math.sin(ang) * d, cy - math.cos(ang) * d
    c:tilted(book.fp, pcx, pcy, photo_w, photo_h, ang, { title = book.title })
    -- a fine smooth line round the photo, so its turned edge isn't stepped
    local ex, ey = 0.5, 0.5 * photo_h / photo_w
    local er = max(0.6, px(1) * 0.75) / photo_w
    c:sprite(pcx, pcy, photo_w, ang, {
        { "s", -ex, -ey, ex, -ey, er, L.photo_edge }, { "s", ex, -ey, ex, ey, er, L.photo_edge },
        { "s", ex, ey, -ex, ey, er, L.photo_edge }, { "s", -ex, ey, -ex, -ey, er, L.photo_edge },
    }, { lw = 1 })
    if caption then
        -- written on the wide bottom edge, as big as it fits
        local cd = ph / 2 - mb / 2
        local size = f_cap
        local t = c:text(caption, size, { bold = true, color = L.caption })
        while t.w > photo_w and size > minFont() do
            size = max(minFont(), floor(size * 0.9))
            t = c:text(caption, size, { bold = true, color = L.caption })
        end
        c:put(t, cx - math.sin(ang) * cd, cy + math.cos(ang) * cd, "c", "mid")
    end
    return ph
end

-- ─── the club as a garden ────────────────────────────────────────────────────
-- Each pick's progress bar grows as a stem with leaves, a bud at its tip and
-- a flower at the end once it's read; a finished book gets a dragonfly
-- sticker on its cover.

local function gardenLook(tone)
    if tone.dark then
        return { stem = { 126, 192, 120 }, leaf = { 104, 172, 104 }, leaf_line = { 160, 218, 152 },
            track = A.mix(tone.bg, tone.fg, 0.22), petal = { 255, 160, 204 }, petal_line = { 255, 112, 176 },
            middle = { 255, 210, 90 }, middle_line = { 214, 150, 40 },
            wing = { 226, 244, 248 }, wing_line = { 70, 140, 160 }, body = { 40, 140, 160 }, body_line = { 18, 76, 96 },
            sticker = { 255, 255, 255 } }
    end
    return { stem = { 92, 156, 88 }, leaf = { 120, 178, 110 }, leaf_line = { 66, 124, 70 },
        track = tone.track, petal = { 240, 140, 182 }, petal_line = { 196, 60, 124 },
        middle = { 250, 200, 70 }, middle_line = { 200, 140, 30 },
        wing = { 218, 240, 244 }, wing_line = { 60, 128, 150 }, body = { 30, 122, 142 }, body_line = { 14, 70, 90 },
        sticker = { 255, 255, 255 } }
end

local function dragonflyParts(L)
    local W, WL, B, BL = L.wing, L.wing_line, L.body, L.body_line
    local rad = math.rad
    return {
        { "e", -0.40, -0.11, 0.40, 0.10, rad(8), W, WL },     -- forewings
        { "e", 0.40, -0.11, 0.40, 0.10, rad(-8), W, WL },
        { "e", -0.35, 0.07, 0.35, 0.095, rad(-14), W, WL },  -- hind wings
        { "e", 0.35, 0.07, 0.35, 0.095, rad(14), W, WL },
        { "e", 0, 0.45, 0.05, 0.40, 0, B, BL },               -- tail
        { "e", 0, -0.02, 0.085, 0.13, 0, B, BL },             -- thorax
        { "e", 0, -0.21, 0.105, 0.085, 0, B, BL },            -- head
    }
end

local function bloomParts(L)
    local parts = {}
    for k = 0, 4 do
        local a = math.rad(-90 + k * 72)
        parts[#parts + 1] = { "e", 0.34 * math.cos(a), 0.34 * math.sin(a), 0.34, 0.24, a, L.petal, L.petal_line }
    end
    parts[#parts + 1] = { "e", 0, 0, 0.2, 0.2, 0, L.middle, L.middle_line }
    return parts
end

local function budParts(L)
    local rad = math.rad
    return {
        { "e", 0.08, 0, 0.36, 0.22, 0, L.petal, L.petal_line },                 -- the bud, pointing right
        { "v", -0.18, 0, 0.42, 0.12, rad(-28), L.leaf, L.leaf_line, false },    -- and the leaves round its base
        { "v", -0.18, 0, 0.42, 0.12, rad(28), L.leaf, L.leaf_line, false },
    }
end

local function sproutParts(L)
    local rad = math.rad
    return {
        { "s", 0, 0.3, 0, -0.05, 0.06, L.stem },
        { "v", 0, -0.02, 0.55, 0.17, rad(-145), L.leaf, L.leaf_line, true },
        { "v", 0, -0.02, 0.62, 0.19, rad(-35), L.leaf, L.leaf_line, true },
    }
end

-- A pick's progress as a stem along x..x+w, in a row of height h from y.
local function gardenStem(c, x, y, w, h, pct, finished, px, L)
    local sy = y + h * 0.62                    -- the stem's line, a little below the middle
    local amp = max(1, px(3))
    local period = max(20, px(70))
    local bloom_r = floor(h * 0.48)
    local grow = w - bloom_r - px(4)
    local tip = x + grow * (finished and 1 or A.clamp(pct, 0, 1))
    local function wave(from, to, lw, col)
        if to - from < 1 then return end
        local pts = {}
        local steps = max(2, floor((to - from) / max(2, px(4))))
        for k = 0, steps do
            local xx = from + (to - from) * k / steps
            pts[#pts + 1] = xx
            pts[#pts + 1] = sy + amp * math.sin((xx - x) / period * 2 * math.pi)
        end
        c:polyline(pts, lw, col)
    end
    local function yAt(xx) return sy + amp * math.sin((xx - x) / period * 2 * math.pi) end
    -- where it will grow, faintly
    wave(tip, x + grow, max(1, px(2)), L.track)
    if pct <= 0 and not finished then
        local sz = h * 0.85
        c:sprite(x + sz * 0.45, sy - sz * 0.28, sz, 0, sproutParts(L), { lw = max(1, px(2)) })
        return
    end
    wave(x, tip, max(2, px(5)), L.stem)
    -- leaves along what has grown, one up, one down
    local step = max(px(30), floor(h * 0.85))
    local leaf = h * 0.55
    local up = true
    local lx = x + px(14)
    while lx < tip - px(14) do
        local turn = up and math.rad(-48) or math.rad(48)
        c:sprite(lx, yAt(lx), leaf, 0, { { "v", 0, 0, 1, 0.34, turn, L.leaf, L.leaf_line, true } }, { lw = max(1, px(2)) })
        lx = lx + step
        up = not up
    end
    if finished then
        c:sprite(x + w - bloom_r, yAt(x + grow) - bloom_r * 0.35, bloom_r * 2, 0, bloomParts(L), { lw = max(1, px(2)) })
    else
        local bud = h * 0.85
        c:sprite(tip + bud * 0.3, yAt(tip), bud, 0, budParts(L), { lw = max(1, px(2)) })
    end
end

-- A dragonfly sticker on the top right of a finished book's cover.
local function dragonflySticker(c, x, y, cover_w, cover_h, px, L)
    local size = max(px(24), cover_w * 0.34)
    c:sprite(x + cover_w - size * 0.62, y + size * 0.62, size, math.rad(35), dragonflyParts(L),
        { lw = max(1, px(2)), halo = max(2, px(4)), halo_col = L.sticker })
end
A.gardenLook, A.dragonflyParts = gardenLook, dragonflyParts

-- ─── charts: book spines on a shelf, hills with hearts ───────────────────────
-- The cozy chart look: each bar is a book standing on a wooden shelf (pastel,
-- two bands near its ends, the best one with a heart on top), and each line
-- has a soft hill under it, hearts on its points and a flower on the last.

local function cozyOn() return A.get("chart_look", "plain") == "cozy" end
local SPINES = { { 244, 170, 192 }, { 168, 204, 236 }, { 188, 224, 186 }, { 248, 212, 148 }, { 206, 186, 236 },
    { 246, 190, 158 } }
local WOOD, WOOD_EDGE = { 200, 154, 106 }, { 146, 104, 66 }
local function spineColour(i, tone)
    local p = SPINES[(i - 1) % #SPINES + 1]
    return tone.dark and A.mix(tone.bg, p, 0.72) or p
end
local function cozyHeart(tone)
    if tone.dark then return { 255, 136, 187 }, { 255, 200, 224 } end
    return { 236, 110, 160 }, { 176, 36, 98 }
end
-- the shelf the books stand on: x..x+w, its top at y; returns its thickness
local function shelf(c, x, y, w, px, tone)
    local th = max(4, px(9))
    c:rrect(x - px(4), y, w + px(8), th, max(1, px(2)), tone.dark and A.mix(tone.bg, WOOD, 0.72) or WOOD)
    c:rect(x - px(4), y + th - max(1, px(2)), w + px(8), max(1, px(2)), WOOD_EDGE)
    return th
end
-- one book standing at x with its foot on `base`, bw wide and bh tall
local function spineUp(c, x, base, bw, bh, col, px)
    if bh < 1 or bw < 1 then return end
    local top = base - bh
    local r = max(1, min(px(4), floor(min(bw, bh) * 0.2)))
    if bw >= 5 and bh >= 5 then
        c:frame(x, top, bw, bh, r, 1, A.mix(col, { 0, 0, 0 }, 0.3), col)
    else
        c:rect(x, top, bw, bh, col)
    end
    -- two thin bands near the ends, where there's room for them
    local band = A.mix(col, { 0, 0, 0 }, 0.24)
    local bt = max(1, px(2))
    if bw >= max(5, px(8)) then
        local inset = max(px(5), floor(bh * 0.12))
        if bh >= px(28) then
            c:rect(x + 1, top + inset, bw - 2, bt, band)
            c:rect(x + 1, base - inset - bt, bw - 2, bt, band)
        elseif bh >= px(14) then
            c:rect(x + 1, top + floor(bh * 0.3), bw - 2, bt, band)
        end
    end
end
-- one book lying flat from x, len long and th thick (the compare card)
local function spineFlat(c, x, y, len, th, col, px)
    if len < 1 or th < 1 then return end
    local r = max(1, min(px(4), floor(min(len, th) * 0.2)))
    c:frame(x, y, len, th, r, 1, A.mix(col, { 0, 0, 0 }, 0.3), col)
    local band = A.mix(col, { 0, 0, 0 }, 0.24)
    local bt = max(1, px(2))
    if len >= px(40) then
        local inset = max(px(6), floor(len * 0.05))
        c:rect(x + inset, y + 1, bt, th - 2, band)
        c:rect(x + len - inset - bt, y + 1, bt, th - 2, band)
    end
end
-- a heart sitting on top of a bar centred at cx whose top is y
local function bestHeart(c, cx, y, size, tone, px)
    local fill, line = cozyHeart(tone)
    c:heart(cx, y - size * 0.5 - max(1, px(2)), size, size, { outer = 1, line = line, fill = fill, track = fill,
        t = max(1, px(2)) })
end
-- a soft hill under a line: pts = { x1, y1, x2, y2, ... }, down to `bottom`
local function hill(c, pts, bottom, col)
    local n = floor(#pts / 2)
    if n < 2 then return end
    for i = 1, 2 * n - 2, 2 do
        local xa, ya, xb, yb = pts[i], pts[i + 1], pts[i + 2], pts[i + 3]
        local x0, x1 = floor(xa + 0.5), floor(xb + 0.5)
        for x = x0, x1 - 1 do
            local t = (xb > xa) and ((x + 0.5 - xa) / (xb - xa)) or 0
            local y = floor(ya + (yb - ya) * t + 0.5)
            if bottom - y > 0 then c:rect(x, y, 1, bottom - y, col) end
        end
    end
end
-- a heart on a point of a line
local function pointHeart(c, x, y, size, col, px)
    c:heart(x, y, size, size, { outer = 1, line = A.mix(col, { 0, 0, 0 }, 0.3), fill = col, track = col,
        t = max(1, px(2)) })
end
A.cozyOn = cozyOn

-- ─── Continue reading as a scrapbook ─────────────────────────────────────────
-- The cover as a polaroid taped to the card, and the progress bar as a vine.

local function scrapOn() return A.get("continue_look", "classic") == "scrapbook" end
-- a card's Cyber look, when it is picked: the Cyber drawing kit (cyber.lua), or nil
local function cyLook(key, val) return A.get(key, "") == val and A.cyber() or nil end
A.cyLook = cyLook
local function neonOn() return cyLook("chart_look", "neon") end
-- a card's Dark Academia look, when it is picked: the drawing kit (academia.lua), or nil
local function acLook(key, val) return A.get(key, "") == val and A.academia() or nil end
A.acLook = acLook
local function candlesOn() return acLook("chart_look", "candles") end
local function scrapLook(tone)
    local L = polaroidLook(tone)
    L.tape, L.tape_line = { 248, 206, 220 }, { 226, 160, 186 }
    if tone.dark then L.tape, L.tape_line = { 214, 150, 176 }, { 240, 190, 210 } end
    return L
end

-- The scrapbook cover in the box x, y, w, h (where the plain cover goes).
local function scrapCover(c, x, y, w, h, book, px, L)
    local ang = math.rad(-3)
    local pw = min(w * 0.98 / 1.05, h * 0.96 / (POLA_RATIO + 0.05))
    local ph = pw * POLA_RATIO
    local cx, cy = x + w / 2, y + h / 2 + px(2)
    polaroid(c, cx, cy, pw, ang, book, nil, nil, px, L)
    -- washi tape across the top
    c:sprite(cx - pw * 0.02, cy - ph / 2 + px(2), pw * 0.62, math.rad(-5),
        { { "r", 0, 0, 0.5, 0.12, 0, 0.02, L.tape, L.tape_line } }, { lw = 1 })
end

P.continue = {
    does = T("opens the book"),
    title = T("Continue reading"), tone = "paper", ratio = 0.36, ratio_narrow = 0.62,
    summary = T("Books in progress, with cover and time left. Works offline."),
}

local SAMPLE_READING = {
    { title = "Carrie", author = "Stephen King", pct = 0.20, left_min = 282 },
    { title = "The Haunting of Hill House", author = "Shirley Jackson", pct = 0.46, left_min = 190 },
}

local function readingNow(env)
    if env.sample then return SAMPLE_READING end
    return D.reading(tonumber(env.cfg("count", 5)) or 5)
end

function P.continue.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local stacked = (w / h) < 1.9
    local s = stacked and min(w / 546, h / 400) or min(h / 400, w / 760)
    local px = scaler(s, env.ts)
    local c = card(env, s)
    local list = readingNow(env)
    if #list == 0 then
        return emptyState(env, c, s, T("Continue reading"), T("Nothing in progress"),
            T("Open a book and it shows up here."))
    end
    local idx = A.clamp(tonumber(A.state.continue_idx) or 1, 1, #list)
    A.state.continue_idx = idx
    local book = list[idx]
    -- the picker's sample render must not disturb what a tap on the live card opens
    if not env.sample then A.state.continue_fp = book.fp end

    local floor_px = minFont()
    local function f(n) return max(floor_px, floor(n * s * boost(n, env.ts) + 0.5)) end
    local edge = tone.border or tone.muted
    local pct_txt = string.format("%d%%", floor(book.pct * 100 + 0.5))
    local left_txt = book.left_min and (A.fmtMinutes(book.left_min) .. T(" left")) or nil
    local scrap = scrapOn() and scrapLook(tone) or nil
    local gl = scrap and gardenLook(tone) or nil
    local CY = not scrap and cyLook("continue_look", "hud")
    local AC = not scrap and not CY and acLook("continue_look", "framed")
    local bar_h = scrap and max(px(20), px(36)) or CY and max(6, px(16)) or AC and px(58)
        or (A.packHas and A.packHas("bar")) and max(8, px(18)) or max(5, px(12))
    local function drawCover(x, y, cw, ch)
        if scrap then
            scrapCover(c, x, y, cw, ch, book, px, scrap)
        elseif AC then
            -- the cover framed like a painting, its brass plate under it
            local plate_h = (ch >= px(240) and cw >= px(110)) and (f(19) * 2 + px(10)) or 0
            local fh = ch - (plate_h > 0 and (plate_h + px(10)) or 0)
            local fw = min(cw, floor(fh * 0.72))
            AC.frameCover(c, book.fp, x + floor((cw - fw) / 2), y, fw, fh, { title = book.title })
            if plate_h > 0 then
                AC.placard(c, x + cw / 2, y + fh + px(10), min(cw, fw + px(16)), book.title, book.author, f(18))
            end
        elseif CY then
            CY.cover(c, book.fp, x, y, cw, ch, { title = book.title })
        else
            c:cover(book.fp, x, y, cw, ch, { title = book.title, edge = edge })
            -- a downloaded style can dress it (stylepacks.lua)
            if A.packHas and A.packHas("bookCover") then
                A.packCall("bookCover", c, x, y, cw, ch, tone, { pct = A.clamp(book.pct or 0, 0, 1) })
            end
        end
    end
    -- how long this book has been on the go, from the first session the
    -- statistics recorded, and the time spent reading it so far
    local days_n, book_secs
    if env.sample then
        days_n, book_secs = 12, 4 * 3600 + 25 * 60
    else
        local _
        days_n, _, book_secs = D.dayOfBook(env.refresh, book.fp)
    end
    local span_txt, time_txt
    if days_n then
        span_txt = A.plural(days_n, "day", "days") .. T(" of reading")
        if book_secs and book_secs >= 60 then time_txt = A.fmtMinutes(book_secs / 60) .. T(" read") end
    end

    -- progress bar, "20%  ...  4 h left", and the two buttons, in a column
    -- x..x+width whose bottom edge is `bottom`. Returns the y it starts at.
    local function footer(x, width, bottom, with_buttons)
        local btn_h = f(58)
        local t_pct = c:text(pct_txt, f(26), { bold = true, color = tone.fg })
        local t_left = left_txt and c:text(left_txt, f(24), { bold = true, color = tone.muted, max_w = width - t_pct.w - f(20) }) or nil
        local y_btn = bottom - btn_h
        local y_row = (with_buttons and (y_btn - px(12)) or bottom) - t_pct.h
        local y_bar = y_row - px(8) - bar_h
        if scrap then
            gardenStem(c, x, y_bar, width, bar_h, A.clamp(book.pct, 0, 1), book.pct >= 0.995, px, gl)
        elseif CY then
            CY.segbar(c, x, y_bar, width, bar_h, A.clamp(book.pct, 0, 1), max(10, floor(width / px(26))), tone.btn, tone.track)
        elseif AC then
            AC.penBar(c, x, y_bar, width, bar_h, A.clamp(book.pct, 0, 1), tone)
        elseif A.packBar and A.packBar(c, x, y_bar, width, bar_h, A.clamp(book.pct, 0, 1), tone, tone.btn) then
            -- a downloaded style's own bar
        else
            c:rrect(x, y_bar, width, bar_h, bar_h / 2, tone.track)
            c:rrect(x, y_bar, max(bar_h, round(width * A.clamp(book.pct, 0, 1))), bar_h, bar_h / 2, tone.btn, tone.track)
        end
        c:put(t_pct, x, y_row)
        if t_left then c:put(t_left, x + width, y_row + t_pct.base, "r", "base") end
        if with_buttons then
            local two = width >= f(28) * 13
            local bgap = px(16)
            local w1 = two and floor((width - bgap) / 2) or width
            if CY then
                CY.cutRect(c, x, y_btn, w1, btn_h, btn_h * 0.4, tone.btn)
            else
                c:rrect(x, y_btn, w1, btn_h, btn_h / 2, tone.btn)
            end
            c:label(T("Continue"), f(28), x + w1 / 2, y_btn + btn_h / 2,
                { bold = true, caps = CY and true or nil, color = tone.btn_fg, anchor = "c", valign = "mid" })
            c:region("open", x, y_btn, w1, btn_h, px(6))
            if two then
                local x2, w2 = x + w1 + bgap, width - w1 - bgap
                c:frame(x2, y_btn, w2, btn_h, CY and 0 or btn_h / 2, max(2, px(4)), tone.border or tone.fg, tone.bg)
                c:label(T("Details"), f(28), x2 + w2 / 2, y_btn + btn_h / 2,
                    { bold = true, caps = CY and true or nil, color = tone.fg, anchor = "c", valign = "mid" })
                c:region("details", x2, y_btn, w2, btn_h, px(6))
            end
        end
        return y_bar
    end

    -- "CONTINUE READING" on the left, the "1 / 3 >" pager on the right.
    -- Returns the y below the row.
    local function header(x, width, y)
        local pill_h = f(46)
        local used = 0
        if #list > 1 then
            local t_pg = c:text(string.format("%d / %d  \xE2\x80\xBA", idx, #list), f(22), { bold = true, color = tone.fg })
            local pw = t_pg.w + f(36)
            local pxx = x + width - pw
            c:frame(pxx, y, pw, pill_h, CY and 0 or pill_h / 2, max(2, px(3)), tone.border or tone.fg, tone.bg)
            c:put(t_pg, pxx + pw / 2, y + pill_h / 2, "c", "mid")
            c:region("next", pxx, y, pw, pill_h, px(14))
            used = pw + px(14)
        end
        -- the label is the first thing to go when the column is narrow
        local t_label = c:text(T("Continue reading"), f(24), { bold = true, caps = true, color = tone.accent })
        if t_label.w <= width - used then
            c:put(t_label, x, y + pill_h / 2, "l", "mid")
        elseif used == 0 then
            c:label(T("Reading"), f(24), x, y + pill_h / 2,
                { bold = true, caps = true, color = tone.accent, valign = "mid", max_w = width })
        end
        return y + pill_h
    end

    -- "4 days of reading  ·  2 h 14 m read" as the line after one whose
    -- baseline is prev_base (font prev_px), in a column x..x+width, if its
    -- letters stay above limit_y. Lines are spaced by baseline, not by the
    -- text boxes, whose built-in leading would waste the room. Returns
    -- whether it was drawn.
    local function spanLine(x, width, prev_base, prev_px, limit_y)
        if not span_txt then return false end
        local t_a = c:text(span_txt, f(25), { bold = true, color = tone.accent2 })
        local base = prev_base + floor(max(prev_px, t_a.px) * 1.2 + 0.5)
        if base + t_a.px * 0.28 > limit_y or t_a.w > width then return false end
        c:put(t_a, x, base, "l", "base")
        if time_txt then
            local t_b = c:text("  \xC2\xB7  " .. time_txt, f(25), { bold = true, color = tone.muted })
            if t_a.w + t_b.w <= width then c:put(t_b, x + t_a.w, base, "l", "base") end
        end
        return true
    end

    if stacked then
        -- Squarer card: cover and titles on top, bar and buttons full width below.
        local pad = px(30)
        local inner = w - 2 * pad
        local y_bar = footer(pad, inner, h - pad, h >= f(58) * 5)
        local top_h = y_bar - px(18) - pad
        local cover_h = max(8, top_h)
        local cover_w = round(cover_h * 2 / 3)
        if cover_w > inner * 0.34 then
            cover_w = round(inner * 0.34)
            cover_h = round(cover_w * 1.5)
        end
        drawCover(pad, pad, cover_w, cover_h)
        c:region("open", pad, pad, cover_w, cover_h)
        local tx = pad + cover_w + px(24)
        local tw = w - pad - tx
        local y = header(tx, tw, pad) + px(8)
        local room = pad + top_h - y
        local t_author = book.author and c:text(book.author, f(24), { color = tone.muted, max_w = tw }) or nil
        local t_title = c:textbox(book.title, f(34), tw, 2, { bold = true, color = tone.fg })
        if t_title.h + (t_author and t_author.h or 0) > room then
            t_title = c:textbox(book.title, f(34), tw, 1, { bold = true, color = tone.fg })
        end
        if t_title.h <= room then
            c:put(t_title, tx, y)
            local prev_base, prev_px = y + t_title.base, t_title.px
            if t_author and t_title.h + t_author.h <= room then
                c:put(t_author, tx, y + t_title.h)
                prev_base, prev_px = y + t_title.h + t_author.base, t_author.px
            end
            spanLine(tx, tw, prev_base, prev_px, pad + top_h)
        end
        return c
    end

    -- Wide card: cover on the left, everything else in a column beside it.
    local pad_x, pad_y = px(40), px(26)
    local cover_h = h - 2 * pad_y
    local cover_w = round(cover_h * 2 / 3)
    drawCover(pad_x, pad_y, cover_w, cover_h)
    c:region("open", pad_x, pad_y, cover_w, cover_h)
    local tx = pad_x + cover_w + px(38)
    local tw = w - tx - pad_x
    local y = header(tx, tw, pad_y + px(4)) + px(6)
    local t_title = c:text(book.title, f(44), { bold = true, color = tone.fg })
    if t_title.w > tw then t_title = c:text(book.title, f(36), { bold = true, color = tone.fg, max_w = tw }) end
    local t_author = book.author and c:text(book.author, f(28), { color = tone.muted, max_w = tw }) or nil
    local bottom = h - pad_y
    local need = t_title.h + f(58) + f(26) * 1.4 + bar_h + px(40)
    local with_buttons = (bottom - y) >= need
    local y_bar = footer(tx, tw, bottom, with_buttons)
    c:put(t_title, tx, y)
    local prev_base, prev_px = y + t_title.base, t_title.px
    local author_y = y + t_title.h - px(8)
    if t_author and author_y + t_author.h <= y_bar - px(6) then
        c:put(t_author, tx, author_y)
        prev_base, prev_px = author_y + t_author.base, t_author.px
    end
    -- "4 days of reading  ·  2 h 14 m read" under the author; on a short card,
    -- the days alone at the right-hand end of the author's line
    if not spanLine(tx, tw, prev_base, prev_px, y_bar - px(4)) and span_txt and t_author then
        local t_a = c:text(span_txt, f(25), { bold = true, color = tone.accent2 })
        if t_author.w + px(24) + t_a.w <= tw and author_y + t_author.h <= y_bar - px(6) then
            c:put(t_a, tx + tw, prev_base, "r", "base")
        end
    end
    return c
end

function P.continue.tap(env, region)
    local fp = A.state.continue_fp
    if region == "next" then
        A.state.continue_idx = (tonumber(A.state.continue_idx) or 1) + 1
        local list = readingNow(env)
        if A.state.continue_idx > #list then A.state.continue_idx = 1 end
        return
    end
    if not fp then return end
    if region == "details" then D.showDetails(env.ctx, fp) else D.openBook(env.ctx, fp) end
end

function P.continue.keep(region) return region == "next" end
function P.continue.controls(region) return region == "open" or region == "details" or region == "next" end

-- ════════════════════════════════════════════════════════════════════════════
-- Activity rings: pages, minutes, streak
-- ════════════════════════════════════════════════════════════════════════════

P.activity = {
    does = T("opens reading progress"),
    title = T("Activity rings"), tone = "plum", ratio = 0.61, ratio_narrow = 0.61,
    summary = T("Today's pages, minutes and streak as rings. Needs the statistics plugin."),
}

local SAMPLE_STATS = {
    today = { pages = 24, secs = 1560 }, streak = 5, best = 21, week_pages = 262, week_secs = 15120,
    week = {
        { pages = 140, secs = 5400, wday = 2 }, { pages = 121, secs = 4800, wday = 3 },
        { pages = 1, secs = 120, wday = 4, today = true }, { pages = 0, secs = 0, wday = 5, future = true },
        { pages = 0, secs = 0, wday = 6, future = true }, { pages = 0, secs = 0, wday = 7, future = true },
        { pages = 0, secs = 0, wday = 1, future = true },
    },
    days = {},
}

local function statsFor(env)
    if env.sample then return SAMPLE_STATS end
    -- figures handed over (the reader panel's, with today put in)
    if env.stats then return env.stats end
    return D.stats(env.refresh)
end

-- ─── hearts instead of rings ─────────────────────────────────────────────────
-- One setting for every rings card: two hearts, one inside the other, that
-- fill up like a glass. The outer one with pages, the inner one with time.

local function hearts() return A.get("ring_shape", "rings") == "hearts" end
A.hearts = hearts

-- The Cyber shape: each ring broken into lit segments (cyber.lua).
local function segs() return A.get("ring_shape", "rings") == "segments" end
A.segs = segs

-- A ring, or its segmented form when that shape is chosen.
local function ringOf(c, cx, cy, R, t, frac, track, fill)
    -- a downloaded style's own ring (stylepacks.lua)
    if A.packRing and A.get("ring_shape", "rings") == "rings" and A.packRing(c, cx, cy, R, t, frac, track, fill) then return end
    local CY = segs() and A.cyber()
    if CY then return CY.segring(c, cx, cy, R, t, frac, track, fill) end
    local shape = A.get("ring_shape", "rings")
    local AC = (shape == "dial" or shape == "watch") and A.academia()
    if AC and shape == "watch" then return AC.watchRing(c, cx, cy, R, t, frac, track, fill, c.tone or A.tone("ink")) end
    if AC then return AC.dial(c, cx, cy, R, t, frac, track, fill, c.tone or A.tone("ink")) end
    c:ring(cx, cy, R, t, frac, track, fill)
end

-- The colours of the two hearts (pages, time): pinks, or the card's own.
local function heartColors(tone)
    if A.get("heart_colors", "pink") ~= "pink" then return tone.series[1], tone.series[2] end
    if tone.dark then return { 255, 136, 187 }, { 255, 196, 222 } end
    return { 228, 96, 152 }, { 190, 30, 100 }
end
A.heartColors = heartColors

-- What's still empty inside a heart: lighter than a ring's track.
local function heartTrack(tone) return A.mix(tone.bg, tone.track, 0.6) end

-- Whether a day that's over gets a broken heart: when a goal was missed, or
-- only when both were.
local function heartBroken(fp, fm)
    if A.get("heart_broken", "any") == "both" then return fp < 1 and fm < 1 end
    return fp < 1 or fm < 1
end
A.heartBroken = heartBroken

-- One day's hearts in a d x d box. o = { future, past (the day is over),
-- single (no room for the inner heart) }
local function dayHeart(c, cx, cy, d, tone, fp, fm, o)
    local single = o.single
    if o.future then
        c:heart(cx, cy, d, d, { outer = 0, inner = (not single) and 0 or nil, line = tone.track, track = tone.bg })
        return
    end
    local c1, c2 = heartColors(tone)
    c:heart(cx, cy, d, d, { outer = fp, inner = (not single) and fm or nil, line = c1, line_in = c2,
        track = heartTrack(tone), broken = o.past and heartBroken(fp, fm) or nil })
end

function P.activity.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 335)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local st = statsFor(env)
    if st == false then
        return emptyState(env, c, s, T("Activity"), T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(30)
    local t_label = c:label(T("Activity"), fpx(22), pad, px(24), { bold = true, caps = true, color = tone.accent })
    c:label(T("Today"), fpx(22), w - pad, px(24), { color = tone.accent2, anchor = "r" })

    local pages = st and st.today.pages or 0
    local mins = st and floor(st.today.secs / 60 + 0.5) or 0
    local streak = st and st.streak or 0
    local page_goal = max(1, tonumber(env.cfg("page_goal", 30)) or 30)
    local min_goal = D.dailyMinutesGoal()
    local streak_goal = max(1, tonumber(env.cfg("streak_goal", 7)) or 7)

    local top = px(24) + t_label.h + px(10)
    local avail = h - top - px(22)
    local R = min(px(118), floor(avail / 2), floor(w * 0.24))
    local cx, cy = pad + R, top + floor(avail / 2)
    local t = max(3, round(R * 0.215))
    local gap = max(1, round(R * 0.055))
    local cols = tone.series
    if hearts() then
        local c1, c2 = heartColors(tone)
        cols = { c1, c2, tone.series[3] }
        c:heart(cx, cy, 2 * R, 2 * R, { outer = pages / page_goal, inner = mins / min_goal, line = c1, line_in = c2,
            track = heartTrack(tone) })
    else
        ringOf(c, cx, cy, R, t, pages / page_goal, tone.track, cols[1])
        ringOf(c, cx, cy, R - t - gap, t, mins / min_goal, tone.track, cols[2])
        ringOf(c, cx, cy, R - 2 * (t + gap), t, streak / streak_goal, tone.track, cols[3])
    end

    local lines = {
        st and A.plural(pages, "page", "pages") or "\xE2\x80\xA6",
        st and (A.fmtMinutes(mins) .. T(" read")) or "\xE2\x80\xA6",
        st and (streak > 0 and (T("Streak ") .. A.plural(streak, "day", "days")) or T("No streak yet")) or "\xE2\x80\xA6",
    }
    local tx = cx + R + px(34)
    local room = w - pad - tx
    local size = fpx(29)
    local texts
    for _ = 1, 3 do
        texts = {}
        local widest = 0
        for i, str in ipairs(lines) do
            texts[i] = c:text(str, size, { bold = true, color = cols[i] })
            widest = max(widest, texts[i].w)
        end
        if widest <= room or size <= minFont() then break end
        size = max(minFont(), floor(size * max(0.6, room / widest)))
    end
    local step = max(texts[1].h + px(4), px(57))
    step = min(step, floor((2 * R) / 3))
    local y = cy - step
    for i = 1, 3 do
        c:put(texts[i], tx, y + (i - 1) * step, "l", "mid")
    end
    return c
end

function P.activity.tap(env)
    D.dispatch(env.cfg("tap", "reading_progress"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Year goal
-- ════════════════════════════════════════════════════════════════════════════

P.goal = {
    does = T("shows the year's books"),
    title = T("Year goal"), tone = "wine", ratio = 0.61, ratio_narrow = 0.61,
    summary = T("Books finished this year against your goal. Works offline."),
}

--- The year's finished books narrowed to one collection (a set of files).
function A.yearIn(yr, set)
    local list, months, excluded = {}, {}, 0
    for m = 1, 12 do months[m] = {} end
    for _, it in ipairs(yr.list or {}) do
        if set[it.fp] then
            list[#list + 1] = it
            if it.excluded then excluded = excluded + 1 end
            if it.month and months[it.month] then table.insert(months[it.month], it) end
        end
    end
    return { year = yr.year, month = yr.month, months = months, list = list, total = #list - excluded,
             genres = yr.genres, recent = yr.recent }
end

--- A goal card's own target for its collection: what's set, or the whole
--- collection.
function A.collGoal(cfg, n)
    local v = tonumber(cfg("coll_target", nil))
    if v and v > 0 then return floor(v) end
    return max(1, n or 1)
end

local function yearFor(env)
    if env.sample then
        return { year = os.date("*t").year, month = os.date("*t").month, total = 29, months = {}, list = {}, genres = {
            { name = T("Horror"), n = 7 }, { name = T("Literary Fiction"), n = 7 }, { name = T("Thriller"), n = 7 } } }
    end
    -- the year the Yearly page shows (this one unless stepped back)
    local vy = A.viewYear()
    return D.yearOf(env.refresh, vy)
end

-- The months of the year shown that have happened: all twelve for a year
-- gone by, up to this one for this year.
local function monthsSoFar()
    local _, current = A.viewYear()
    return current and os.date("*t").month or 12
end

-- ─── the year goal as a jar of hearts ────────────────────────────────────────
-- One heart drops into the jar for each book finished; the jar holds the
-- year's goal. Past the goal the lid pops off and the hearts heap up over
-- the rim.

local function jarLook(tone)
    if tone.dark then
        return { glass_line = { 128, 160, 176 }, glass = A.mix(tone.bg, { 90, 124, 140 }, 0.3), shine = { 210, 230, 238 },
            lid = { 255, 136, 187 }, lid_line = { 255, 196, 222 },
            hearts = { { 255, 120, 180 }, { 255, 88, 156 }, { 255, 172, 210 } }, heart_line = { 150, 40, 90 },
            sparkle = { 255, 210, 90 } }
    end
    return { glass_line = { 146, 176, 190 }, glass = A.mix(tone.bg, { 205, 228, 238 }, 0.45), shine = { 255, 255, 255 },
        lid = { 236, 126, 176 }, lid_line = { 186, 48, 116 },
        hearts = { { 236, 110, 160 }, { 212, 62, 120 }, { 246, 162, 198 } }, heart_line = { 176, 36, 98 },
        sparkle = { 236, 170, 30 } }
end
local function jarOn() return A.get("goal_look", "number") == "jar" end
A.jarLook = jarLook

-- The rows of hearts that fit w x h, filled from the bottom: the heart size
-- and each slot's centre, n slots at least.
local function heartSlots(w, h, n)
    local hw = min(w / 2, h / 1.2)
    for _ = 1, 60 do
        local rh = hw * 0.8
        local rows = max(1, floor((h - hw) / rh) + 1)
        local cap = 0
        for j = 0, rows - 1 do
            local k = (j % 2 == 0) and floor(w / hw) or floor((w - hw / 2) / hw)
            cap = cap + max(1, k)
        end
        if cap >= n or hw < 4 then break end
        hw = hw * 0.95
    end
    local rh = hw * 0.8
    local slots = {}
    local j = 0
    while #slots < 400 do
        local y = h - hw / 2 - j * rh
        if y < hw * 0.4 then break end
        local odd = j % 2 == 1
        local k = odd and floor((w - hw / 2) / hw) or floor(w / hw)
        k = max(1, k)
        local spare = w - k * hw - (odd and hw / 2 or 0)
        for m = 0, k - 1 do
            slots[#slots + 1] = { (odd and hw / 2 or 0) + spare / 2 + m * hw + hw / 2, y }
        end
        j = j + 1
    end
    return hw, slots
end

-- A jar in the box x, y, w, h holding `done` of `target` hearts.
local function drawJar(c, x, y, w, h, done, target, px, L)
    -- a very big goal: a heart for every few books
    local per = target > 150 and math.ceil(target / 150) or 1
    local goal_n = math.ceil(target / per)
    local have = floor(done / per)
    local over = have > goal_n
    local box_top = y
    if over then
        -- room above the rim for the heap and the lid
        y, h = y + floor(h * 0.2), h - floor(h * 0.2)
    end
    local bw = max(2, px(4))
    local lid_h = max(px(10), floor(h * 0.085))
    local neck_w = floor(w * 0.74)
    local neck_x = x + floor((w - neck_w) / 2)
    local neck_top = y + floor(lid_h * 0.6)
    local body_top = y + lid_h + max(px(6), floor(h * 0.04))
    local body_h = y + h - body_top
    local r = floor(w * 0.17)
    c:frame(neck_x, neck_top, neck_w, body_top - neck_top + bw, max(2, px(5)), bw, L.glass_line, L.glass)
    c:frame(x, body_top, w, body_h, r, bw, L.glass_line, L.glass)
    c:rect(neck_x + bw, body_top, neck_w - 2 * bw, bw, L.glass)
    -- a shine down the glass
    local sx = x + bw + max(2, floor(w * 0.1))
    c:polyline({ sx, body_top + r * 0.8, sx, body_top + body_h * 0.62 }, max(2, px(4)), L.shine)
    c:polyline({ sx, body_top + body_h * 0.7, sx, body_top + body_h * 0.76 }, max(2, px(4)), L.shine)
    -- the hearts, from the bottom
    local ipad = max(1, px(4))
    local ix, iy = x + bw + ipad, body_top + bw + ipad
    local iw, ih = w - 2 * (bw + ipad), body_h - 2 * (bw + ipad)
    local hw, slots = heartSlots(iw, ih, goal_n)
    local function heartAt(cx, cy, i)
        -- a little out of line, like a real pile
        local jx = ((i * 37) % 11 - 5) / 5 * hw * 0.06
        local jy = ((i * 53) % 7 - 3) / 3 * hw * 0.05
        local col = L.hearts[(i * 7) % 3 + 1]
        c:heart(cx + jx, cy + jy, hw * 0.98, hw * 0.98, { outer = 1, line = L.heart_line, fill = col, track = col,
            t = max(1, hw * 0.07) })
    end
    local n_in = min(have, #slots)
    for i = 1, n_in do heartAt(ix + slots[i][1], iy + slots[i][2], i) end
    -- past the goal: the hearts heap up over the rim, the lid off to one side
    local heaped = 0
    if over and have > #slots then
        local extra = have - #slots
        local rh = hw * 0.8
        local base = body_top - hw * 0.1
        local k = max(1, floor((neck_w - 2 * bw) / hw))
        local row = 0
        while extra > 0 and k >= 1 and base - row * rh - hw * 0.45 >= box_top do
            local cy = base - row * rh
            local x0 = x + w / 2 - k * hw / 2 + hw / 2
            for m = 0, k - 1 do
                if extra <= 0 then break end
                heaped = heaped + 1
                heartAt(x0 + m * hw, cy, n_in + heaped)
                extra = extra - 1
            end
            row = row + 1
            k = k - 1
        end
    end
    local lid_w = floor(w * 0.82)
    if over then
        -- the lid, popped off and resting on the heap
        c:sprite(x + w * 0.2, y - h * 0.03, floor(w * 0.7), math.rad(-22),
            { { "e", 0, 0, 0.5, 0.13, 0, L.lid, L.lid_line } }, { lw = max(1, px(3)) })
    else
        local lx = x + floor((w - lid_w) / 2)
        c:frame(lx, y, lid_w, lid_h, max(2, px(5)), max(1, px(3)), L.lid_line, L.lid)
        for k = 1, 5 do
            local gx = lx + floor(lid_w * k / 6)
            c:rect(gx, y + floor(lid_h * 0.25), max(1, px(2)), floor(lid_h * 0.5), L.lid_line)
        end
    end
    if have >= goal_n then
        local sz = w * 0.5
        c:sprite(x + w / 2, y + h * 0.45, sz, 0, {
            { "*", 1.12, -0.7, 0.16, L.sparkle }, { "*", -1.12, -0.35, 0.11, L.sparkle }, { "*", 1.05, 0.25, 0.08, L.sparkle },
        })
    end
end

-- The terminal window both Terminal looks (the quote's and the year goal's)
-- draw in: the black screen with its scanlines, the neon frame with two
-- corners cut and an accent tick on the top edge. Returns what the lines
-- inside use: the colours, the inner box (ix, iw, y, bottom), the line font
-- (f, line_h), head(y, title) for the header row (returns the y under it)
-- and prompt(y) for the netrunner prompt (returns its width).
local function termWindow(env, c, CY, px, fpx, x, top, W, H)
    local tone = env.tone
    local th = A.theme()
    local neon = tone.dark and tone.accent or th.gold
    local neon2 = tone.dark and tone.accent2 or th.gold2
    local red = { 255, 68, 102 }
    local screen = { 8, 10, 14 }
    local ink, dim = { 228, 236, 240 }, { 120, 132, 140 }
    local bw = max(1, px(2))
    local cut = max(6, px(18))
    CY.cutFrame(c, x, top, W, H, cut, bw, neon2, screen)
    -- an accent tick on the top edge, like the Cyber cards'
    c:rect(x, top, floor(min(W * 0.14, cut * 2.4)), max(3, bw + 2), neon)
    -- scanlines
    local sl = A.mix(screen, neon2, 0.08)
    for yy = top + bw + px(3), top + H - bw - px(3), max(3, px(5)) do
        -- (kept inside the cut corners)
        local j = yy - top
        local xl = bw + px(4) + max(0, j - (H - cut))
        local xr = W - bw - px(4) - max(0, cut - j)
        if xr > xl then c:rect(x + xl, yy, xr - xl, 1, sl) end
    end
    local S = { neon = neon, neon2 = neon2, red = red, screen = screen, ink = ink, dim = dim }
    S.ix, S.iw = x + bw + px(18), W - 2 * bw - px(36)
    S.y, S.bottom = top + bw + px(10), top + H - bw - px(12)
    S.f = fpx(20)
    S.line_h = c:text("Ag", S.f, { mono = true }).h
    local ix, iw = S.ix, S.iw
    -- warning stripes, the glitched title and a signal meter, then a rule
    function S.head(y, title)
        local hh = S.line_h
        local hz = max(px(26), floor(hh * 1.6))
        CY.hazard(c, ix, y + floor(hh * 0.2), hz, floor(hh * 0.6), neon, screen, max(2, px(4)))
        CY.glitch(c, title, fpx(17), ix + hz + px(10), y + floor(hh / 2),
            { mono = true, bold = false, color = neon, color2 = neon2, alert = red, valign = "mid", max_w = iw * 0.6 })
        -- a signal meter at the right
        local mw, mh = max(3, px(5)), floor(hh * 0.8)
        for k = 0, 3 do
            local bh = floor(mh * (k + 1) / 4)
            c:rect(ix + iw - (4 - k) * (mw + px(3)), y + floor(hh * 0.1) + mh - bh, mw, bh, k < 3 and neon2 or dim)
        end
        y = y + hh + px(6)
        c:rect(ix, y, iw, 1, A.mix(screen, neon2, 0.45))
        return y + px(8)
    end
    function S.prompt(yy)
        local t_u = c:text("netrunner@kobo", S.f, { mono = true, color = neon })
        local t_c = c:text(":~$ ", S.f, { mono = true, color = neon2 })
        c:put(t_u, ix, yy)
        c:put(t_c, ix + t_u.w, yy)
        return t_u.w + t_c.w
    end
    return S
end

-- ─── the year goal as a terminal sync ────────────────────────────────────────
-- The Terminal goal look: the year's books synced on a netrunner's terminal
-- (the Terminal quote's window). The command, the books finished most
-- recently as files, newest first, each marked OK, then a bar of segments
-- and the count, big, with how it's going beside it and a cursor. At the
-- goal it reads SYNC COMPLETE in green; past it the bar and the count turn
-- magenta. On a small card the header goes first, then the command, then
-- files, so the bar and the count always fit.

local TERM_GREEN = { 51, 255, 136 }
-- the files on a preview
local SAMPLE_SYNCED = { "Piranesi", "Carrie", "Mexican Gothic", "The Haunting of Hill House",
    "The Only Good Indians", "Rebecca", "Dracula", "Frankenstein" }

local function lowerText(s)
    s = A.safe(s)
    local ok, U = pcall(require, "ffi/utf8proc")
    if ok and U and U.lowercase_dumb then
        local ok2, r = pcall(U.lowercase_dumb, s)
        if ok2 and type(r) == "string" then return r end
    end
    return s:lower()
end

-- A book's title as a file name: { "the_haunting_of_hill_house", "epub" },
-- with the book file's own extension when there is one.
local function syncName(title, fp)
    local ext = type(fp) == "string" and fp:match("%.(%w+)$") or nil
    local name = lowerText(title or "")
    name = name:gsub("%s+", "_"):gsub("[%p]", function(ch) return (ch == "_" or ch == "-") and ch or "" end)
    name = name:gsub("_+", "_"):gsub("^_", ""):gsub("_$", "")
    if name == "" then name = "book" end
    return { name, ext and ext:lower() or "epub" }
end

-- The file name as text no wider than max_w: a long name is cut short
-- before its extension ("the_haunting_of_hill_hou\xE2\x80\xA6.epub").
local function syncText(c, f, size, max_w, o)
    local full = f[1] .. "." .. f[2]
    local t = c:text(full, size, o)
    if t.w <= max_w then return t end
    local chars = {}
    for ch in f[1]:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
    local lo, hi, best = 1, #chars - 1, nil
    while lo <= hi do
        local mid = floor((lo + hi) / 2)
        local try = c:text(table.concat(chars, "", 1, mid) .. "\xE2\x80\xA6." .. f[2], size, o)
        if try.w <= max_w then best, lo = try, mid + 1 else hi = mid - 1 end
    end
    if best then return best end
    local r = {}
    for k, v in pairs(o) do r[k] = v end
    r.max_w = max_w
    return c:text(full, size, r)
end

-- o = { done, target, known (the year has been read), status, status_color,
-- files (names, newest first), year }
local function terminalGoal(env, c, CY, px, fpx, x, top, W, bottom, o)
    local H = bottom - top
    if H < px(40) or W < px(80) then return end
    local S = termWindow(env, c, CY, px, fpx, x, top, W, H)
    local ix, iw, y, ib = S.ix, S.iw, S.y, S.bottom
    local line_h = S.line_h
    local done, target = o.done, max(1, o.target)
    local over = o.known and done > target
    local hot = over and CY.MAGENTA or S.neon

    -- the bottom block: the bar, then the count and the status
    local cur_w = max(4, floor(S.f * 0.55))
    local bar_h = max(5, floor(line_h * 0.6))
    local st_col = o.status_color or S.neon2
    local t_st = c:text(A.upper(o.status or ""), fpx(20), { mono = true, bold = true, color = st_col })
    local n_px = fpx(42)
    local t_n, t_of, inline, block
    for _ = 1, 6 do
        t_n = c:text(o.known and tostring(done) or "\xE2\x80\xA6", n_px, { mono = true, bold = true, color = hot })
        local tail = px(18) + t_st.w + px(6) + cur_w
        -- "/36 BOOKS", or "/36" when that keeps the status on the same line
        t_of = c:text("/" .. target .. A.upper(T(" books")), fpx(22), { mono = true, color = S.neon2 })
        inline = t_n.w + px(2) + t_of.w + tail <= iw
        if not inline then
            local short = c:text("/" .. target, fpx(22), { mono = true, color = S.neon2 })
            if t_n.w + px(2) + short.w + tail <= iw then t_of, inline = short, true end
        end
        block = bar_h + px(10) + t_n.h + (inline and 0 or (t_st.h + px(2)))
        if block <= ib - y or n_px <= fpx(26) then break end
        n_px = max(fpx(26), floor(n_px * 0.85))
    end
    if not inline and t_st.w + px(6) + cur_w > iw then
        t_st = c:text(A.upper(o.status or ""), fpx(20), { mono = true, bold = true, color = st_col,
            max_w = iw - px(6) - cur_w })
    end

    -- what fits above it, a size smaller: the files first (two at least, or
    -- all of them), then the command, then the header
    local ff = fpx(16)
    local fl = c:text("Ag", ff, { mono = true }).h + px(3)
    local spare = ib - y - block - px(8)
    local head_h, cmd_h = line_h + px(14), line_h + px(4)
    local files = o.files or {}
    local want = min(#files, 8)
    local show_cmd = spare >= cmd_h + min(want, 2) * fl
    if show_cmd then spare = spare - cmd_h end
    local show_head = show_cmd and spare >= head_h + min(want, 3) * fl
    if show_head then spare = spare - head_h end
    local n_files = min(want, max(0, floor(spare / fl)))

    if show_head then y = S.head(y, "NET://SYNC_" .. tostring(o.year or "")) end
    if show_cmd then
        local pw = S.prompt(y)
        local cmd = "sync --year " .. tostring(o.year or "")
        if c:text(cmd, S.f, { mono = true }).w > iw - pw then cmd = "sync " .. tostring(o.year or "") end
        c:label(cmd, S.f, ix + pw, y, { mono = true, color = S.ink, max_w = iw - pw })
        y = y + cmd_h
    end
    if n_files > 0 then
        local t_ok = c:text("OK", ff, { mono = true, bold = true, color = TERM_GREEN })
        local t_dots = c:text(" ... ", ff, { mono = true, color = S.dim })
        for i = 1, n_files do
            local name_w = iw - t_ok.w - t_dots.w
            local t_f = syncText(c, files[i], ff, name_w, { mono = true, color = S.neon2 })
            c:put(t_f, ix, y)
            c:put(t_dots, ix + t_f.w, y)
            c:put(t_ok, ix + t_f.w + t_dots.w, y)
            y = y + fl
        end
    end

    -- the bar and the count, at the bottom
    local by = ib - block
    local n_seg = min(20, max(8, floor(iw / max(6, px(16)))))
    CY.segbar(c, ix, by, iw, bar_h, o.known and min(1, done / target) or 0, n_seg, hot, A.mix(S.screen, S.ink, 0.18))
    local ry = by + bar_h + px(10)
    c:put(t_n, ix - round(n_px * 0.02), ry)
    local base = ry + t_n.base
    c:put(t_of, ix + t_n.w + px(2), base, "l", "base")
    local sx, sy
    if inline then
        sx = ix + iw - cur_w - px(6) - t_st.w
        c:put(t_st, sx, base, "l", "base")
        sy = base - t_st.base
    else
        sx, sy = ix, ry + t_n.h + px(2)
        c:put(t_st, sx, sy)
    end
    c:rect(sx + t_st.w + px(6), sy + floor(t_st.h * 0.16), cur_w, floor(t_st.h * 0.68), S.neon)
end

-- The Shards goal look: one slanted shard per book of the goal, lit as books
-- are finished; books past the goal add shards in magenta.
local function drawShards(c, CY, x, y, w, h, done, target, tone, px)
    local n = min(120, max(target, done))
    if n <= 0 or w < 8 or h < 8 then return end
    local cols = A.clamp(round(math.sqrt(n * (w / h) / 1.8)), 1, n)
    local rows = ceil(n / cols)
    local gap = max(2, px(5))
    local cw, chh = (w + gap) / cols, (h + gap) / rows
    -- not too tall for their width
    if chh > cw * 0.9 then chh = cw * 0.9 end
    local y0 = y + floor((h - (rows * chh - gap)) / 2)
    local over = CY.MAGENTA
    for i = 1, n do
        local r, k = floor((i - 1) / cols), (i - 1) % cols
        local col = (i <= min(done, target)) and tone.accent or (i > target and over) or tone.track
        local sw, sh = floor(cw - gap), floor(chh - gap)
        CY.slant(c, x + floor(k * cw), y0 + floor(r * chh), sw, sh, col, min(floor(sh * 0.5), floor(sw * 0.4)))
    end
end

function P.goal.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local strip = (w / h) > 2.6
    local s = strip and min(h / 200, w / 620) or min(w / 546, h / 335)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    -- the year the Yearly page shows (this one unless stepped back), with
    -- that year's goal
    local yr = yearFor(env)
    -- a goal for one collection: only its books count, against the card's own number
    local coll_name = (not env.sample) and env.cfg("coll", nil) or nil
    local coll_set, coll_n = D.collectionSet(coll_name)
    if coll_set and yr then yr = A.yearIn(yr, coll_set) end
    local t = os.date("*t")
    local vy, current = A.viewYear()
    if env.sample then vy, current = t.year, true end
    local pad = px(32)
    local jar = jarOn()
    local CYt = not jar and cyLook("goal_look", "terminal")
    local CYs = not jar and not CYt and cyLook("goal_look", "shards")
    local ACg = not jar and not CYt and not CYs and acLook("goal_look", "globe")
    -- a downloaded style's own picture (stylepacks.lua), where the jar would go
    local PG = not (jar or CYt or CYs or ACg) and A.packHas and A.packHas("goal")
    local strip_jw = 0
    if ACg and strip then strip_jw = floor(min((h - px(24)) / 2.7, w * 0.09) * 2.4) + px(30) end
    if (jar or PG) and strip then strip_jw = min(floor((h - px(30)) * 0.72), floor(w * 0.16)) + px(30) end
    if CYs and strip then strip_jw = min(floor((h - px(34)) * 1.2), floor(w * 0.22)) + px(30) end
    local t_label = c:label(tostring(vy) .. T(" goal"), fpx(22), pad + strip_jw, px(22), { bold = true, caps = true, color = tone.accent })
    if coll_set then
        local t_coll = c:text(D.collectionLabel(coll_name), fpx(21), { bold = true, color = tone.muted,
            max_w = max(1, w - 2 * pad - strip_jw - t_label.w - px(16)) })
        if t_coll.w > px(30) then c:put(t_coll, w - pad, px(22) + t_label.base, "r", "base") end
    end

    local target, other = D.yearGoalFor(vy)
    if env.sample then target, other = 36, 0 end
    if coll_set then target, other = A.collGoal(env.cfg, coll_n), 0 end
    local done = (yr and yr.total or 0) + (other or 0)

    -- a year gone by with no goal kept for it: its books, and no goal (as
    -- the number look lays it out, the note where the pill would be)
    if not target then
        local top0 = px(22) + t_label.h
        local big_px = fpx(strip and 120 or 150)
        local big = c:text(yr and tostring(done) or "\xE2\x80\xA6", big_px, { bold = true, color = tone.fg })
        local note_h = fpx(56)
        local note_y = strip and floor((h - note_h) / 2) or (h - px(26) - note_h)
        local band_bottom = strip and (h - px(10)) or note_y
        local by = top0 + floor((band_bottom - top0 - big.h) / 2) - round(big.h * 0.02)
        c:put(big, pad - round(big_px * 0.04), by)
        local t_of = c:text(done == 1 and T("book read") or T("books read"), fpx(28), { color = tone.accent2 })
        local ox = pad + big.w + px(16)
        if ox + t_of.w <= w - pad then c:put(t_of, ox, by + big.base - round(big_px * 0.02), "l", "base") end
        local nx = strip and floor(w * 0.52) or pad
        local t_no = c:text(T("No goal set for that year"), fpx(24), { bold = true, color = tone.muted, max_w = w - pad - nx })
        local t_hint = c:text(T("Set one in the card's settings"), fpx(19), { color = tone.muted, max_w = w - pad - nx })
        local ny = note_y + floor((note_h - t_no.h - t_hint.h) / 2)
        c:put(t_no, nx, ny); c:put(t_hint, nx, ny + t_no.h)
        if not env.sample then c:region("books", 0, 0, w, h) end
        return c
    end

    local status
    local yday = tonumber(os.date("%j"))
    local leap = (t.year % 4 == 0 and (t.year % 100 ~= 0 or t.year % 400 == 0))
    -- (a year gone by: all of it, so it's reached or short)
    local expected = current and (target * yday / (leap and 366 or 365)) or target
    local diff = done - expected
    if not yr then
        status = "\xE2\x80\xA6"
    elseif not current and done < target then
        status = A.plural(target - done, "book", "books") .. T(" short")
    elseif done > target then
        status = A.tr("Goal reached, +%1", done - target)
    elseif done >= target then
        status = T("Goal reached")
    elseif diff >= 1 then
        status = A.plural(floor(diff), "book", "books") .. T(" ahead")
    elseif diff <= -1 then
        status = A.plural(ceil(-diff), "book", "books") .. T(" behind")
    else
        status = T("On track")
    end

    local top = px(22) + t_label.h
    if CYt then
        -- the Terminal look: the whole card under the title is the terminal
        local st, st_col = status, nil
        if yr and done > target then
            st, st_col = A.tr("Sync complete, +%1", done - target), CYt.MAGENTA
        elseif yr and done >= target then
            st, st_col = T("Sync complete"), TERM_GREEN
        elseif yr and diff <= -1 then
            st_col = { 255, 68, 102 }
        end
        local files = {}
        if env.sample then
            for i, title in ipairs(SAMPLE_SYNCED) do files[i] = syncName(title) end
        else
            for _, it in ipairs(yr and yr.list or {}) do
                if not it.excluded then
                    files[#files + 1] = syncName(it.title, it.fp)
                    if #files >= 8 then break end
                end
            end
        end
        terminalGoal(env, c, CYt, px, fpx, pad, top + px(8), w - 2 * pad, h - px(22),
            { done = done, target = target, known = yr and true or false, status = st, status_color = st_col,
              files = files, year = vy })
        if not env.sample then c:region("books", 0, 0, w, h) end
        return c
    end
    -- the jar on the left, everything else beside it
    local lx = pad
    if jar then
        local jy = strip and px(14) or (top + px(6))
        local jh = h - jy - px(16)
        local jw = min(floor(jh * 0.72), floor(w * (strip and 0.16 or 0.36)))
        jh = min(jh, floor(jw / 0.72))
        drawJar(c, pad, jy + floor((h - px(16) - jy - jh) / 2), jw, jh, done, target, px, jarLook(tone))
        lx = pad + jw + px(30)
    elseif PG then
        local jy = strip and px(14) or (top + px(6))
        local jh = h - jy - px(16)
        local jw = min(floor(jh * 0.8), floor(w * (strip and 0.16 or 0.36)))
        jh = min(jh, floor(jw / 0.8))
        A.packCall("goal", c, pad, jy + floor((h - px(16) - jy - jh) / 2), jw, jh, done, target, tone)
        lx = pad + jw + px(30)
    elseif CYs then
        local jy = strip and px(14) or (top + px(14))
        local jh = h - jy - px(20)
        local jw = min(floor(jh * 1.2), floor(w * (strip and 0.22 or 0.4)))
        drawShards(c, CYs, pad, jy, jw, jh, done, target, tone, px)
        lx = pad + jw + px(30)
    elseif ACg then
        -- the globe and its stand are about 2.7 radii tall and 2.4 wide
        local jy = strip and px(12) or (top + px(10))
        local jh = h - jy - px(12)
        local R = floor(min(jh / 2.7, w * (strip and 0.09 or 0.17)))
        local gw = floor(R * 2.4)
        local gy = jy + floor((jh - R * 2.7) / 2) + floor(R * 1.12)
        ACg.globe(c, pad + floor(gw / 2), gy, R, target > 0 and done / target or 0, tone)
        lx = pad + gw + px(28)
    end
    local pill_h = fpx(56)
    local big_px = fpx(strip and 120 or (lx > pad and 120 or 150))
    local big = c:text(yr and tostring(done) or "\xE2\x80\xA6", big_px, { bold = true, color = tone.fg })
    local of_txt = T("of ") .. A.plural(target, "book", "books")

    -- where the pill goes, and the band the number is centred in
    local pill_x, pill_y, pill_w, band_bottom
    if strip then
        pill_w = min(floor(w * 0.42), px(420))
        pill_x, pill_y = w - pad - pill_w, floor((h - pill_h) / 2)
        band_bottom = h - px(10)
    else
        pill_x, pill_w = lx, w - pad - lx
        pill_y = h - px(26) - pill_h
        band_bottom = pill_y
        -- no room for both: the number wins
        if pill_y < top + big.h * 0.62 then pill_y, band_bottom = nil, h - px(10) end
    end

    local by = top + floor((band_bottom - top - big.h) / 2) - round(big.h * 0.02)
    c:put(big, lx - round(big_px * 0.04), by)
    local ox = lx + big.w + px(16)
    local limit = (strip and pill_x - px(16)) or (w - pad + px(8))
    local t_of = c:text(of_txt, fpx(28), { color = tone.accent2 })
    if ox + t_of.w > limit then t_of = c:text("/ " .. target, fpx(28), { color = tone.accent2 }) end
    if ox + t_of.w <= limit then
        c:put(t_of, ox, by + big.base - round(big_px * 0.02), "l", "base")
    end
    if pill_y then
        local behind = yr and done < target and diff <= -1
        local fill, ink = tone.btn, tone.btn_fg
        if CYs then
            -- behind: the pill goes red
            if behind then fill, ink = tone.alert, tone.bg end
            CYs.cutRect(c, pill_x, pill_y, pill_w, pill_h, pill_h * 0.4, fill)
        else
            c:rrect(pill_x, pill_y, pill_w, pill_h, pill_h / 2, fill)
        end
        -- a smaller size before it gets cut short
        local size = fpx(26)
        for _ = 1, 3 do
            local probe = c:text(status, size, { bold = true, caps = CYs and true or nil, color = ink })
            if probe.w <= pill_w - px(30) or size <= minFont() then break end
            size = max(minFont(), floor(size * 0.88))
        end
        local t_st = c:text(status, size, { bold = true, caps = CYs and true or nil, color = ink, max_w = pill_w - px(30) })
        c:put(t_st, pill_x + pill_w / 2, pill_y + pill_h / 2, "c", "mid")
    end
    -- tap: the year's books
    if not env.sample then c:region("books", 0, 0, w, h) end
    return c
end

-- A titled row of covers with a caption under each: the TBR shelf and the
-- recently-finished card. A very wide, short box moves the title to a column
-- on the left so the covers can use the full height.
--   o = { title=, dots=bool, counter=, counter_color=, tagline=, items=, max_n=, prefix= }
--   items[i] = { fp=, title=, label=, strong=bool }
-- Returns the files shown, in order (for the tap handler).
local function coverShelf(env, c, s, o)
    local w, h, tone = env.w, env.h, env.tone
    local px, fpx = scaler(s, env.ts)
    local pad = px(36)
    local items = o.items
    local probe = c:text("Ag", fpx(19), { bold = true })
    local has_labels = false
    for _, it in ipairs(items) do if it.label then has_labels = true end end
    local label_h = has_labels and (probe.h + px(10)) or px(6)
    local tagline = o.tagline or ""
    local area_x, area_w, top, avail_h

    if (w / h) > 3.4 then
        local lw = floor(w * 0.27)
        local y = px(24)
        local t_title = c:textbox(o.title, fpx(26), lw - pad, 2, { bold = true, caps = true, color = tone.fg })
        c:put(t_title, pad, y)
        y = y + t_title.h + px(6)
        if o.counter then
            local t = c:label(o.counter, fpx(24), pad, y, { bold = true, color = o.counter_color or tone.accent2, max_w = lw - pad })
            y = y + t.h + px(6)
        end
        if tagline ~= "" then
            local t_tag = c:textbox(tagline, fpx(20), lw - pad, 2, { color = tone.muted })
            if y + t_tag.h <= h - px(16) then c:put(t_tag, pad, y) end
        end
        area_x, area_w = lw + px(8), w - lw - px(8) - pad
        top = px(20)
        avail_h = h - top - label_h - px(16)
    else
        local hy = px(28)
        local t_title = c:text(o.title, fpx(26), { bold = true, caps = true, color = tone.fg, max_w = w * 0.6 })
        local tx = pad
        if o.dots then
            local dot = max(3, px(8))
            c:disc(pad + dot, hy + t_title.h / 2, dot, tone.accent)
            tx = pad + 2 * dot + px(12)
            c:disc(tx + t_title.w + px(12) + dot, hy + t_title.h / 2, dot, tone.accent)
        end
        c:put(t_title, tx, hy)
        if o.counter then
            c:label(o.counter, fpx(24), w - pad, hy + t_title.base,
                { bold = true, color = o.counter_color or tone.accent2, anchor = "r", valign = "base" })
        end
        local t_tag = tagline ~= "" and c:text(tagline, fpx(24), { bold = true, caps = true, color = tone.fg, max_w = w - 2 * pad }) or nil
        if t_tag then c:put(t_tag, w / 2, h - px(20) - t_tag.h, "c") end
        area_x, area_w = pad, w - 2 * pad
        top = hy + t_title.h + px(20)
        avail_h = h - top - label_h - (t_tag and (t_tag.h + px(14)) or 0) - px(20)
    end

    if #items == 0 then
        local cy = top + avail_h / 2
        local t1 = c:text(o.empty or T("Nothing here yet"), fpx(28), { bold = true, color = tone.fg, max_w = area_w })
        c:put(t1, area_x + area_w / 2, cy - t1.h / 2, "c")
        if o.empty_hint then
            c:label(o.empty_hint, fpx(22), area_x + area_w / 2, cy + t1.h / 2 + px(4),
                { color = tone.muted, anchor = "c", max_w = area_w })
        end
        return {}
    end
    if avail_h < 24 then return {} end

    local n = min(#items, o.max_n or 6)
    local gap = px(26)
    local min_cw = max(px(56), A.screen():scaleBySize(32))
    local ch = floor(avail_h)
    local cw = round(ch / 1.5)
    local fit_w = floor((area_w - (n - 1) * gap) / n)
    if fit_w < cw then
        if fit_w < min_cw then
            -- too many to show at a readable size: show fewer, not smaller
            n = A.clamp(floor((area_w + gap) / (min_cw + gap)), 1, n)
            fit_w = floor((area_w - (n - 1) * gap) / n)
        end
        cw = min(cw, fit_w)
        ch = round(cw * 1.5)
    end
    if n > 1 then gap = min(px(80), floor((area_w - n * cw) / (n - 1))) end
    local x0 = area_x + floor((area_w - (n * cw + (n - 1) * gap)) / 2)
    local cy0 = top + floor((avail_h - ch) / 2)
    local files = {}
    for i = 1, n do
        local b = items[i]
        local x = x0 + (i - 1) * (cw + gap)
        c:cover(b.fp, x, cy0, cw, ch, { title = b.title, edge = tone.border or tone.bg })
        if b.label then
            c:label(b.label, fpx(19), x + cw / 2, cy0 + ch + px(10),
                { bold = true, caps = true, anchor = "c", max_w = cw + gap * 0.8,
                  color = b.strong and tone.accent2 or tone.muted })
        end
        files[i] = b.fp or false
        c:region((o.prefix or "book:") .. i, x, cy0, cw, ch + label_h, px(4))
    end
    return files
end

-- ════════════════════════════════════════════════════════════════════════════
-- Shelf of covers from a collection (the "October TBR" card)
-- ════════════════════════════════════════════════════════════════════════════

P.tbr = {
    does = T("opens the book tapped"),
    title = T("TBR shelf"), tone = "paper", ratio = 0.41, ratio_narrow = 0.6, slots = true,
    summary = T("A row of covers from one of your collections. Works offline."),
}

-- Which collection the shelf shows: the chosen one, else a likely TBR.
function P.tbr.collection(env)
    local names, fav = D.collections()
    local want = env.cfg("coll", "")
    for _, n in ipairs(names) do if n == want then return n end end
    local month = os.date("%B"):lower()
    local best
    for _, n in ipairs(names) do
        local l = n:lower()
        if l:find("tbr", 1, true) and l:find(month, 1, true) then return n end
        if not best and (l:find("tbr", 1, true) or l:find("to be read", 1, true) or l:find("to read", 1, true)) then
            best = n
        end
    end
    return best or fav or names[1]
end

local function tbrBooks(env)
    if env.sample then
        local out = {}
        for i, t in ipairs{ "Carrie", "Needless Street", "Wayward Girls", "Ask for Andrea", "Come Closer", "HEX" } do
            out[i] = { title = t, label = (i == 1 or i == 5) and T("Digital") or T("Hardcopy"), strong = not (i == 1 or i == 5) }
        end
        return out, 6, T("October TBR")
    end
    local coll = P.tbr.collection(env)
    local files = coll and D.collection(coll) or {}
    local hard = env.cfg("hardcopy", "Hardcopy")
    local names = D.collections()
    local has_hard = false
    for _, n in ipairs(names) do if n == hard then has_hard = true end end
    local mode = env.cfg("labels", "auto")
    if mode == "auto" then mode = (has_hard and hard ~= coll) and "format" or "status" end
    local out, todo = {}, 0
    for _, fp in ipairs(files) do
        local pct, status = D.progress(fp)
        if status ~= "finished" then todo = todo + 1 end
        local info = D.info(fp)
        local label, strong
        if mode == "format" then
            strong = D.inCollection(hard, fp)
            label = strong and T("Hardcopy") or T("Digital")
        elseif mode == "none" then
            label = nil
        elseif status == "finished" then
            label, strong = T("Read"), true
        elseif pct and pct > 0 then
            label, strong = string.format("%d%%", floor(pct * 100 + 0.5)), true
        else
            label = T("To read")
        end
        out[#out + 1] = { fp = fp, title = info.title, label = label, strong = strong }
    end
    return out, todo, coll
end

function P.tbr.build(env)
    local w, h = env.w, env.h
    local s = min(h / 460, w / 900)
    if (w / h) > 3.4 then s = min(h / 300, w / 900) end
    local c = card(env, s)
    local books, todo, coll = tbrBooks(env)
    local title = env.cfg("title", "")
    if title == "" then
        title = env.sample and T("October TBR") or (A.date("%B") .. T(" TBR"))
    end
    local tagline = env.sample and T("It's spooky season") or env.cfg("tagline", "")
    local name = coll and D.collectionLabel(coll) or T("a collection")
    local files = coverShelf(env, c, s, {
        title = title, dots = true, counter = todo .. T(" to read"), tagline = tagline,
        items = books, max_n = A.clamp(tonumber(env.cfg("count", 6)) or 6, 2, 10),
        empty = T("No books here yet"), empty_hint = T("Add some to \xE2\x80\x9C") .. name .. "\xE2\x80\x9D.",
    })
    if not env.sample then A.state["tbr_files_" .. tostring(env.slot or 1)] = files end
    return c
end

function P.tbr.tap(env, region)
    local i = region and tonumber(region:match("^book:(%d+)$"))
    local files = A.state["tbr_files_" .. tostring(env.slot or 1)]
    local fp = i and files and files[i]
    if not fp then return end
    if env.cfg("tap", "open") == "details" then D.showDetails(env.ctx, fp) else D.openBook(env.ctx, fp) end
end

-- ════════════════════════════════════════════════════════════════════════════
-- Top genres of the year
-- ════════════════════════════════════════════════════════════════════════════

P.genres = {
    does = T("nothing"),
    title = T("Top genres"), tone = "plum", ratio = 0.25, ratio_narrow = 0.52,
    summary = T("The genres you finished most this year. Works offline."),
}

function P.genres.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local rows = A.clamp(tonumber(env.cfg("count", 3)) or 3, 2, 6)
    local s = min(h / (104 + 57 * rows), w / 760)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local yr = yearFor(env)
    local pad = px(38)
    local t_head = c:label(T("Top genres"), fpx(22), pad, px(26), { bold = true, caps = true, color = tone.accent })
    local year = yr and yr.year or os.date("*t").year
    local sub = c:text(T("books finished in ") .. year, fpx(22), { bold = true, color = tone.muted })
    if pad + t_head.w + px(30) + sub.w <= w - pad then c:put(sub, w - pad, px(26), "r") end

    local list = yr and yr.genres or {}
    if yr == nil then
        c:label("\xE2\x80\xA6", fpx(30), w / 2, h / 2, { anchor = "c", valign = "mid", color = tone.muted })
        return c
    end
    if #list == 0 then
        c:label(T("Finish a book this year to see your genres"), fpx(24), w / 2, h / 2 + px(10),
            { anchor = "c", valign = "mid", color = tone.muted, max_w = w - 2 * pad })
        return c
    end
    rows = min(rows, #list)
    local top = px(26) + t_head.h + px(12)
    local area = h - top - px(22)
    local row_h = min(px(60), floor(area / rows))
    local y0 = top + floor((area - rows * row_h) / 2)
    local count_w = px(64)
    local name_w = min(floor(w * 0.32), px(330))
    local bx = pad + name_w
    local bmax = w - pad - count_w - bx
    local bar_h = max(4, px(14))
    local top_n = max(1, list[1].n)
    for i = 1, rows do
        local g = list[i]
        local col = tone.series[((i - 1) % #tone.series) + 1]
        local cy = y0 + (i - 1) * row_h + row_h / 2
        c:label(g.name, fpx(28), pad, cy, { bold = true, color = tone.fg, valign = "mid", max_w = name_w - px(16) })
        c:rrect(bx, cy - bar_h / 2, max(bar_h, round(bmax * g.n / top_n)), bar_h, bar_h / 2, col)
        c:label(tostring(g.n), fpx(26), w - pad, cy, { bold = true, color = col, anchor = "r", valign = "mid" })
    end
    return c
end

-- ════════════════════════════════════════════════════════════════════════════
-- Year in covers: a stack of what you finished, month by month
-- ════════════════════════════════════════════════════════════════════════════

P.year_covers = {
    does = T("shows the book tapped (elsewhere: opens the reading calendar)"),
    title = T("Year in covers"), tone = "ink", ratio = 0.34, ratio_narrow = 0.7,
    summary = T("Every cover you finished this year, in the order you finished them. Works offline."),
}

-- The grid that shows n covers (2:3) biggest in a W x H area, `gap` apart
-- side by side, each row with a label lane `lane` px tall above it (the lane
-- is the space between rows). Returns rows, columns, cover width.
local function coverGrid(n, W, H, gap, lane)
    local best_r, best_c, best_w = 1, max(1, n), 0
    for rows = 1, min(max(1, n), 12) do
        local cols = ceil(n / rows)
        local cw = (W - (cols - 1) * gap) / cols
        local ch = (H - rows * lane) / rows
        local k = min(cw, ch / 1.5)
        if k > best_w then best_r, best_c, best_w = rows, cols, k end
    end
    return best_r, best_c, floor(best_w)
end

-- Layouts: "wall" (default) = every cover of the year as big as the card
-- allows, oldest first, with the month named where each month starts;
-- "months" = the earlier look, a small stack of covers over each month.
function P.year_covers.build(env)
    -- the Gallery wall look (Dark Academia): the covers hung in gilt frames
    -- on a dark green wall, whichever the layout
    local ACy = acLook("year_covers_look", "gallery")
    if env.cfg("layout", "wall") == "months" and not ACy then return P.year_covers.months(env) end
    local w, h, tone = env.w, env.h, env.tone
    local s = min(h / 380, w / 640)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local yr = yearFor(env)
    if yr and yr.total == 0 and not env.sample then
        return emptyState(env, c, s, T("Year in covers"), T("No books finished yet"),
            T("Each book you finish this year adds its cover here."))
    end
    local pad = px(36)
    local t_head = c:label(T("Year in covers"), fpx(22), pad, px(26), { bold = true, caps = true, color = tone.accent })
    c:label(yr and (yr.total .. T(" finished")) or "\xE2\x80\xA6", fpx(24), w - pad, px(26) + t_head.base,
        { bold = true, color = tone.fg, anchor = "r", valign = "base" })
    if not yr then return c end

    -- oldest first, so the wall reads like the year: left to right, top down
    local all = {}
    if env.sample then
        local now_m = os.date("*t").month
        for m = 1, now_m do
            for _ = 1, (m % 3) + 1 do all[#all + 1] = { month = m } end
        end
    else
        for i = #yr.list, 1, -1 do all[#all + 1] = yr.list[i] end
    end

    local top = px(26) + t_head.base + px(14)
    local W, H = w - 2 * pad, h - top - px(22)
    local gap = max(2, px(10))
    -- room for a month name in capitals above each row
    local lane = round(fpx(19) * 0.74) + px(10)
    if ACy then
        local m = px(10)
        top, H = top + m + px(4), H - m - px(4)
        c:rect(pad - m, top - m, W + 2 * m, H + 2 * m, { 23, 34, 25 })
        c:rect(pad - m + 1, top - m + 1, W + 2 * m - 2, H + 2 * m - 2, { 36, 53, 43 })
        lane, gap = px(12), max(3, px(14))
    end
    -- smallest cover worth showing: about 4 mm across on the screen in hand
    local min_cw = max(px(46), A.screen():scaleBySize(24))
    -- Too many to show at a readable size: the newest that fit, after a tile
    -- counting the rest.
    local n = #all
    local shown, more = n, 0
    local rows, cols, cw = coverGrid(n, W, H, gap, lane)
    if cw < min_cw and n > 1 then
        local per_row = max(1, floor((W + gap) / (min_cw + gap)))
        local fit_rows = max(1, floor(H / (lane + min_cw * 1.5)))
        shown = A.clamp(per_row * fit_rows - 1, 1, n - 1)
        more = n - shown
        rows, cols, cw = coverGrid(shown + 1, W, H, gap, lane)
    end
    cw = max(8, cw)
    local ch = floor(cw * 1.5)
    local cells = shown + (more > 0 and 1 or 0)
    cols = min(cols, cells)
    local block_w = cols * cw + (cols - 1) * gap
    local block_h = rows * (lane + ch)
    local x0 = pad + floor((W - block_w) / 2)
    local y0 = top + floor((H - block_h) / 2)
    local now = os.date("*t")
    if not select(2, A.viewYear()) then now = { month = 0, year = (A.viewYear()) } end
    local files = {}

    local function cell(i)
        local r, col = floor((i - 1) / cols), (i - 1) % cols
        return x0 + col * (cw + gap), y0 + r * (lane + ch) + lane, col
    end

    local k = 0
    if more > 0 then
        k = 1
        local x, y = cell(1)
        if ACy then
            c:rect(x, y + floor(ch * 0.3), cw, floor(ch * 0.4), ACy.GOLD_DARK)
            c:rect(x + 1, y + floor(ch * 0.3) + 1, cw - 2, floor(ch * 0.4) - 2, { 201, 162, 74 })
        else
            c:rrect(x, y, cw, ch, max(2, px(6)), tone.track)
        end
        local t_n = c:text("+" .. more, fpx(cw > px(70) and 34 or 26), { bold = true, color = tone.fg, max_w = cw - 4 })
        local t_e = c:text(T("earlier"), fpx(19), { bold = true, color = tone.label })
        if t_e.w > cw - 4 then t_e = c:text(T("more"), fpx(17), { bold = true, color = tone.label }) end
        if t_e.w > cw - 4 then t_e = nil end
        local ty = y + floor((ch - t_n.h - (t_e and t_e.h or 0)) / 2)
        c:put(t_n, x + cw / 2, ty, "c")
        if t_e then c:put(t_e, x + cw / 2, ty + t_n.h, "c") end
    end
    local prev_m
    for j = more + 1, n do
        k = k + 1
        local it = all[j]
        local x, y, col = cell(k)
        if ACy then
            -- frames of a few sizes, hung on their centres, like a salon wall
            local sc = ({ 1, 0.86, 0.94, 0.8, 0.97, 0.9 })[k % 6 + 1]
            local fw, fh = floor(cw * sc), floor(ch * sc)
            ACy.frameCover(c, it.fp, x + floor((cw - fw) / 2), y + floor((ch - fh) / 2), fw, fh, { title = it.title, mat = 0.05 })
        else
            c:cover(it.fp, x, y, cw, ch, { title = it.title, edge = tone.border or tone.bg })
        end
        -- name the month where it starts, and again at the start of a row
        if not ACy and (it.month ~= prev_m or col == 0) then
            local is_now = (it.month == now.month)
            local fresh = it.month ~= prev_m
            local color = is_now and tone.accent or (fresh and tone.label or tone.muted)
            local room = cw + gap - px(6)
            local t = c:text(shortMonth(it.month), fpx(19), { bold = true, caps = true, color = color })
            if t.w > room then t = c:text(monthLetter(it.month), fpx(19), { bold = true, color = color }) end
            c:put(t, x, y - px(6), "l", "base")
        end
        prev_m = it.month
        if it.fp then
            files[k] = it.fp
            c:region("book:" .. k, x, y, cw, ch, px(3))
        end
    end
    if not env.sample then A.state.year_cover_files = files end
    return c
end

function P.year_covers.months(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(h / 380, w / 860)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local yr = yearFor(env)
    local pad = px(36)
    local t_head = c:label(T("Year in covers"), fpx(22), pad, px(26), { bold = true, caps = true, color = tone.accent })
    c:label(yr and (yr.total .. T(" finished")) or "\xE2\x80\xA6", fpx(24), w - pad, px(26) + t_head.base,
        { bold = true, color = tone.fg, anchor = "r", valign = "base" })

    local t_letter = c:text("M", fpx(22), { color = tone.muted })
    local base_y = h - px(22) - t_letter.h - px(22)
    c:rect(pad, base_y, w - 2 * pad, max(1, px(2)), A.mix(tone.bg, tone.accent, 0.8))

    local col_w = (w - 2 * pad) / 12
    local stack_w = floor(min(col_w * 0.74, px(74)))
    local t_count = c:text("8", fpx(22), { bold = true })
    local top_y = px(26) + t_head.h + px(8) + t_count.h + px(6)
    local max_h = base_y - px(3) - top_y
    local now_m = select(2, A.viewYear()) and os.date("*t").month or 0

    local max_n = 1
    local months = yr and yr.months or {}
    for m = 1, 12 do max_n = max(max_n, months[m] and #months[m] or 0) end
    local ch = round(stack_w * 1.5)
    local sl = max(3, round(ch * 0.21))
    local need = ch + (max_n - 1) * sl
    if need > max_h then
        local k = max_h / need
        ch = max(6, floor(ch * k))
        sl = max(2, floor(sl * k))
    end

    for m = 1, 12 do
        local cx = pad + (m - 1) * col_w + col_w / 2
        local is_now = (m == now_m)
        c:label(monthLetter(m), fpx(22), cx, base_y + px(14),
            { anchor = "c", color = is_now and tone.accent or tone.label, bold = true })
        if is_now then c:disc(cx, base_y + px(14) + t_letter.h + px(8), max(2, px(4)), tone.accent) end
        local list = months[m]
        if list and #list > 0 then
            local n = #list
            local sh = ch + (n - 1) * sl
            local x = floor(cx - stack_w / 2)
            local y = base_y - px(3) - sh
            c:cover(list[1].fp, x, y, stack_w, ch, { title = list[1].title, edge = tone.bg, top = true })
            for j = 2, n do
                local sy = y + ch + (j - 2) * sl
                c:cover(list[j].fp, x, sy, stack_w, sl, { edge = tone.bg, border = false })
                c:rect(x, sy, stack_w, 1, tone.bg)
            end
            c:label(tostring(n), fpx(22), cx, y - px(6) - t_count.h, { anchor = "c", bold = true, color = tone.accent })
        end
    end
    return c
end

function P.year_covers.tap(env, region)
    local i = region and tonumber(region:match("^book:(%d+)$"))
    local files = A.state.year_cover_files
    local fp = i and files and files[i]
    if fp then return D.showDetails(env.ctx, fp) end
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- This week, day by day
-- ════════════════════════════════════════════════════════════════════════════

P.week = {
    does = T("opens the reading calendar"),
    title = T("This week"), tone = "ink", ratio = 0.61, ratio_narrow = 0.61,
    summary = T("Pages or minutes read each day this week. Needs the statistics plugin."),
}

local DAY_LETTERS = {}
for day = 1, 7 do DAY_LETTERS[day] = A.i18n.dayLetter(day) end

function P.week.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 335)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local st = statsFor(env)
    if st == false then
        return emptyState(env, c, s, T("This week"), T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(30)
    local by_minutes = env.cfg("metric", "pages") == "minutes"
    local t_head = c:label(T("This week"), fpx(22), pad, px(24), { bold = true, caps = true, color = tone.accent })
    local total
    if not st then total = "\xE2\x80\xA6"
    elseif by_minutes then total = A.fmtMinutes(st.week_secs / 60)
    else total = A.plural(st.week_pages, "page", "pages") end
    c:label(total, fpx(24), w - pad, px(24) + t_head.base, { bold = true, color = tone.fg, anchor = "r", valign = "base" })

    local t_day = c:text("M", fpx(20), { bold = true })
    local cozy = cozyOn()
    local shelf_th = cozy and max(4, px(9)) or 0
    local base_y = h - px(22) - t_day.h - px(8) - shelf_th
    local top = px(24) + t_head.h + px(18)
    local area = max(4, base_y - top)
    local col_w = (w - 2 * pad) / 7
    local bar_w = max(4, floor(col_w * (cozy and 0.56 or 0.5)))
    local week = st and st.week or {}
    local top_v = 1
    local best_i, best_v = nil, 0
    for i = 1, 7 do
        local d = week[i]
        if d then
            local v = by_minutes and d.secs or d.pages
            top_v = max(top_v, v)
            if v > best_v then best_i, best_v = i, v end
        end
    end
    local heart_s = min(max(bar_w * 0.8, px(16)), px(32))
    if cozy then
        area = area - heart_s - px(2)
        shelf(c, pad, base_y, w - 2 * pad, px, tone)
    end
    for i = 1, 7 do
        local d = week[i] or { pages = 0, secs = 0, wday = ((D.weekStart() + i - 2) % 7) + 1, future = true }
        local v = by_minutes and d.secs or d.pages
        local cx = pad + (i - 1) * col_w + col_w / 2
        local x = floor(cx - bar_w / 2)
        if cozy then
            if v > 0 then
                local bh = min(area, max(px(10), round(area * v / top_v)))
                spineUp(c, x, base_y, bar_w, bh, d.today and tone.accent or spineColour(i, tone), px)
                if i == best_i then bestHeart(c, cx, base_y - bh, heart_s, tone, px) end
            end
        else
            local bh = v > 0 and max(bar_w, round(area * v / top_v)) or max(3, px(6))
            bh = min(bh, area)
            local col = v <= 0 and tone.track or (d.today and tone.accent or tone.accent2)
            local CY = v > 0 and neonOn()
            local ACc = v > 0 and not CY and candlesOn()
            if CY then
                CY.bar(c, x, base_y - bh, bar_w, bh, col, tone.bg, px(3))
            elseif ACc then
                ACc.candle(c, x + bar_w / 2, base_y, bar_w, bh, d.today, not d.today, tone)
            elseif v > 0 and A.packHas and A.packHas("chartBar") and A.packCall("chartBar", c, x, base_y - bh, bar_w, bh, tone, col,
                    { current = d.today, i = i }) then
                -- a downloaded style's own bar (stylepacks.lua)
            else
                c:rrect(x, base_y - bh, bar_w, bh, min(bar_w / 2, px(10)), col)
            end
        end
        c:label(DAY_LETTERS[d.wday] or "", fpx(20), cx, base_y + shelf_th + px(8),
            { anchor = "c", bold = true, color = d.today and tone.accent or tone.label })
    end
    return c
end

function P.week.tap(env)
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Reading heatmap
-- ════════════════════════════════════════════════════════════════════════════

P.heatmap = {
    does = T("opens the reading calendar"),
    title = T("Reading heatmap"), tone = "plum", ratio = 0.27, ratio_narrow = 0.6,
    summary = T("A square for every day, brighter the more you read. Needs the statistics plugin."),
}

function P.heatmap.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(h / 300, w / 700)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local st = statsFor(env)
    if st == false then
        return emptyState(env, c, s, T("Reading heatmap"), T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(36)
    local t_head = c:label(T("Reading heatmap"), fpx(22), pad, px(24), { bold = true, caps = true, color = tone.accent })
    if st then
        local info = T("Streak ") .. st.streak .. T("  \xC2\xB7  Best ") .. st.best
        local t_info = c:text(info, fpx(22), { bold = true, color = tone.muted })
        if pad + t_head.w + px(24) + t_info.w <= w - pad then c:put(t_info, w - pad, px(24), "r") end
    end

    local t_m = c:text(shortMonth(3), fpx(17), { color = tone.muted })
    local grid_top = px(24) + t_head.h + px(8) + t_m.h + px(4)
    local grid_h = h - grid_top - px(24)
    local g = max(2, px(5))
    local cell = floor((grid_h - 6 * g) / 7)
    if cell < 3 then return c end
    local label_w = t_m.w + px(10)
    local weeks = floor((w - 2 * pad - label_w + g) / (cell + g))
    weeks = A.clamp(weeks, 4, 26)
    -- spread the columns across the width
    local gx = g
    if weeks > 1 then
        gx = min(g * 3, floor((w - 2 * pad - label_w - weeks * cell) / (weeks - 1)))
        gx = max(g, gx)
    end
    local grid_w = weeks * cell + (weeks - 1) * gx
    local x0 = pad + label_w + floor((w - 2 * pad - label_w - grid_w) / 2)

    local t = os.date("*t")
    local ws = D.weekStart()
    local back = (t.wday - ws) % 7
    local days = st and st.days or {}

    -- levels from the spread of the days on show
    local vals = {}
    local first_off = -((weeks - 1) * 7 + back)
    for off = first_off, 0 do
        local key = os.date("%Y-%m-%d", os.time{ year = t.year, month = t.month, day = t.day + off, hour = 12 })
        local d = days[key]
        if d and d.secs > 0 then vals[#vals + 1] = d.secs end
    end
    table.sort(vals)
    local function q(p) return vals[max(1, ceil(#vals * p))] or 0 end
    local q1, q2, q3 = q(0.25), q(0.5), q(0.75)
    local shades = {
        tone.track, A.mix(tone.track, tone.accent, 0.38), A.mix(tone.track, tone.accent, 0.62),
        A.mix(tone.track, tone.accent, 0.82), tone.accent,
    }
    local r = max(1, floor(cell * 0.22))
    local last_month
    for col = 0, weeks - 1 do
        local x = x0 + col * (cell + gx)
        for row = 0, 6 do
            local off = first_off + col * 7 + row
            if off <= 0 then
                local dt = os.time{ year = t.year, month = t.month, day = t.day + off, hour = 12 }
                local key = os.date("%Y-%m-%d", dt)
                local d = days[key]
                local v = d and d.secs or 0
                local lvl = 1
                if v > 0 then
                    if v <= q1 then lvl = 2 elseif v <= q2 then lvl = 3 elseif v <= q3 then lvl = 4 else lvl = 5 end
                end
                local y = grid_top + row * (cell + g)
                if off == 0 then
                    c:frame(x - 2, y - 2, cell + 4, cell + 4, r + 2, max(1, px(2)), tone.fg, shades[lvl])
                else
                    c:rrect(x, y, cell, cell, r, shades[lvl])
                end
                if row == 0 then
                    local mo = tonumber(os.date("%m", dt))
                    if mo ~= last_month then
                        if last_month ~= nil or tonumber(os.date("%d", dt)) <= 7 then
                            c:label(shortMonth(mo), fpx(18), x, grid_top - t_m.h - px(4), { bold = true, color = tone.label })
                        end
                        last_month = mo
                    end
                end
            end
        end
    end
    for _, row in ipairs{ 0, 2, 4, 6 } do
        local wd = ((ws - 1 + row) % 7) + 1
        c:label(DAY_LETTERS[wd], fpx(18), pad, grid_top + row * (cell + g) + cell / 2,
            { bold = true, color = tone.label, valign = "mid" })
    end
    return c
end

function P.heatmap.tap(env)
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Recently finished
-- ════════════════════════════════════════════════════════════════════════════

P.finished = {
    does = T("shows the book tapped"),
    title = T("Recently finished"), tone = "wine", ratio = 0.36, ratio_narrow = 0.6,
    summary = T("The last few books you finished this year. Works offline."),
}

function P.finished.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(h / 400, w / 860)
    if (w / h) > 3.4 then s = min(h / 300, w / 900) end
    local c = card(env, s)
    local yr = yearFor(env)
    local list = yr and yr.list or {}
    if env.sample then
        list = {}
        for i, tt in ipairs{ "Our Wives Under the Sea", "The Starless Sea", "Dark Matter", "Educated" } do
            list[i] = { title = tt, month = 10 - floor(i / 2), day = 3 * i }
        end
    end
    local items = {}
    for i, b in ipairs(list) do
        items[i] = { fp = b.fp, title = b.title, label = b.day .. " " .. shortMonth(b.month), strong = true }
    end
    local files = coverShelf(env, c, s, {
        title = T("Recently finished"), counter = yr and (yr.total .. T(" this year")) or nil,
        counter_color = tone.fg, items = items,
        max_n = A.clamp(tonumber(env.cfg("count", 6)) or 6, 2, 10),
        empty = yr == nil and "\xE2\x80\xA6" or T("Nothing finished yet this year"),
    })
    if not env.sample then A.state.finished_files = files end
    return c
end

function P.finished.tap(env, region)
    local i = region and tonumber(region:match("^book:(%d+)$"))
    local fp = i and A.state.finished_files and A.state.finished_files[i]
    if fp then D.showDetails(env.ctx, fp) end
end

-- ════════════════════════════════════════════════════════════════════════════
-- Longest reads: the books that took longest, this year or this month
-- ════════════════════════════════════════════════════════════════════════════
-- Ranked by reading time (or by days, from the first session to the day the
-- book was marked finished). Each row: cover, title, a bar against the
-- longest, the ranking figure large and the other one small.

local function longestCard(period)
    local def = {
        does = T("shows the book tapped"),
        title = period == "month" and T("Longest reads (month)") or T("Longest reads (year)"),
        tone = period == "month" and "tint2" or "tint", ratio = 0.62, ratio_narrow = 0.75,
        summary = period == "month"
            and T("The books you finished this month that took longest, by reading time or days. Needs the statistics plugin.")
            or T("The books you finished this year that took longest, by reading time or days. Needs the statistics plugin."),
    }
    local state_key = "longest_files_" .. period

    local SAMPLE = {
        { title = "The Starless Sea", author = "Erin Morgenstern", secs = 61200, span = 34, read_days = 21 },
        { title = "A Little Life", author = "Hanya Yanagihara", secs = 50400, span = 41, read_days = 26 },
        { title = "Piranesi", author = "Susanna Clarke", secs = 19800, span = 9, read_days = 6 },
        { title = "Educated", author = "Tara Westover", secs = 16200, span = 12, read_days = 8 },
    }

    function def.build(env)
        local w, h, tone = env.w, env.h, env.tone
        local s = min(w / 546, h / 400)
        local px, fpx = scaler(s, env.ts)
        local c = card(env, s)
        local now = os.date("*t")
        local by = env.cfg("by", "time")
        local vy, vm = A.viewMonth()
        local yy = A.viewYear()
        local when = period == "month" and A.monthTitle(vy, vm) or tostring(yy)
        local rows
        if env.sample then
            rows = SAMPLE
        elseif period == "month" then
            rows = D.longest(env.refresh, vm, by, vy)
        else
            rows = D.longest(env.refresh, nil, by, yy)
        end
        if rows == false then
            return emptyState(env, c, s, T("Longest reads"), T("No reading statistics"),
                T("Turn on KOReader's Reading statistics plugin."))
        end
        local pad = px(28)
        local t_head = c:label(T("Longest reads"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
        local t_when = c:text(when, fpx(21), { bold = true, color = tone.muted })
        if pad + t_head.w + px(16) + t_when.w <= w - pad then
            c:put(t_when, w - pad, px(22) + t_head.base, "r", "base")
        end
        local top = px(22) + t_head.h + px(14)
        if not rows then return c end
        if #rows == 0 then
            local msg = (period == "month" or not select(2, A.viewYear())) and (T("Nothing finished in ") .. when)
                or T("Nothing finished this year yet")
            c:label(msg, fpx(24), w / 2, top + (h - top) / 2, { anchor = "c", valign = "mid", color = tone.muted, max_w = w - 2 * pad })
            return c
        end

        -- What one full row needs: title, bar, then author and second figure.
        local probe_t = c:text("Ag", fpx(22), { bold = true })
        local probe_s = c:text("Ag", fpx(19))
        local bar_h = max(3, px(8))
        local full_row = probe_t.h + px(12) + bar_h + px(8) + probe_s.h
        -- As many rows as fit at a readable height, no more than asked for,
        -- and no taller than a full row: spare room goes to a total underneath.
        local want = A.clamp(tonumber(env.cfg("count", 3)) or 3, 1, 6)
        local t_foot = c:text("Ag", fpx(19))
        local avail = h - top - px(20)
        local min_row = px(64)
        local gap = px(14)
        local n = min(want, #rows, max(1, floor((avail + gap) / (min_row + gap))))
        local row_h = A.clamp(floor((avail - gap * (n - 1)) / n), min_row, full_row)
        local show_foot = (avail - n * row_h - (n - 1) * gap) >= t_foot.h + px(16)
        local cover_h = row_h
        local cover_w = floor(cover_h * 0.66)
        local x_text = pad + cover_w + px(18)
        local text_w = w - pad - x_text
        local function fig(r)
            if by == "days" then return r.span end
            return r.secs
        end
        local top_v = 0
        for i = 1, n do top_v = max(top_v, fig(rows[i]) or 0) end
        top_v = max(top_v, 1)
        local files = {}
        for i = 1, n do
            local r = rows[i]
            local y = top + (i - 1) * (row_h + gap)
            files[i] = r.fp
            c:cover(r.fp, pad, y, cover_w, cover_h, { title = r.title, edge = tone.muted })
            local big = by == "days" and A.plural(r.span, "day", "days") or A.fmtMinutes((r.secs or 0) / 60)
            local small = by == "days" and A.fmtMinutes((r.secs or 0) / 60) or A.plural(r.span, "day", "days")
            local t_big = c:text(big, fpx(26), { bold = true, color = tone.accent })
            local t_small = c:text(small, fpx(19), { bold = true, color = tone.muted })
            -- title on the first line, the figures to its right
            local t_title = c:text(r.title or "", fpx(22), { bold = true, color = tone.fg,
                max_w = max(px(40), text_w - t_big.w - px(14)) })
            c:put(t_title, x_text, y + px(2))
            c:put(t_big, w - pad, y + px(2) + t_title.base, "r", "base")
            -- A bar against the longest. Under it, the author and the second
            -- figure; in a short row the second figure goes beside the bar.
            local bar_y = y + px(2) + t_title.h + px(10)
            local sub_y = bar_y + bar_h + px(8)
            local roomy = sub_y + t_small.h <= y + row_h + px(4)
            local bar_w = roomy and text_w or (text_w - t_small.w - px(14))
            if bar_y + bar_h <= y + row_h and bar_w > px(30) then
                c:rrect(x_text, bar_y, bar_w, bar_h, bar_h / 2, tone.track)
                local fw = max(bar_h, floor(bar_w * (fig(r) or 0) / top_v))
                c:rrect(x_text, bar_y, fw, bar_h, bar_h / 2, tone.accent)
                if not roomy then c:put(t_small, w - pad, bar_y + bar_h / 2, "r", "mid") end
            end
            if roomy then
                local author = (r.author and r.author ~= "") and c:text(r.author, fpx(19), { color = tone.muted,
                    max_w = max(px(40), text_w - t_small.w - px(14)) }) or nil
                if author then c:put(author, x_text, sub_y) end
                c:put(t_small, w - pad, sub_y, "r")
            end
            c:region("book:" .. i, pad, y, w - 2 * pad, row_h)
        end
        if show_foot then
            -- the whole period: how many books, how much reading in them
            local secs = 0
            for _, r in ipairs(rows) do secs = secs + (r.secs or 0) end
            local line = A.plural(#rows, "book", "books") .. T(" finished  \xC2\xB7  ")
                .. A.fmtMinutes(secs / 60) .. T(" read in them")
            c:label(line, fpx(19), pad, h - px(20), { valign = "base", color = tone.muted, max_w = w - 2 * pad })
        end
        if not env.sample then A.state[state_key] = files end
        return c
    end

    function def.tap(env, region)
        local i = region and tonumber(region:match("^book:(%d+)$"))
        local fp = i and A.state[state_key] and A.state[state_key][i]
        if fp then D.showDetails(env.ctx, fp) end
    end
    return def
end

P.longest_year = longestCard("year")
P.longest_month = longestCard("month")

-- ════════════════════════════════════════════════════════════════════════════
-- Pages goal: pages read this year (or month, or week) against a goal
-- ════════════════════════════════════════════════════════════════════════════

P.pages_goal = {
    does = T("nothing"),
    title = T("Pages goal"), tone = "wine", ratio = 0.61, ratio_narrow = 0.61,
    summary = T("Pages read this year, this month or this week against a goal of your own. Needs the statistics plugin."),
}

local PAGES_TARGET = { year = 10000, month = 1000, week = 250 }
local function pagesText(n) return A.thousands(n) .. " " .. A.i18n.ngettext("page", "pages", n) end
A.pagesText = pagesText

--- The pages goal for a period, as set on the card (or the default).
function A.pagesGoalTarget(cfg, period)
    local v = tonumber(cfg("target_" .. period, nil))
    if v and v > 0 then return floor(v) end
    return PAGES_TARGET[period] or PAGES_TARGET.year
end

-- How far into the period today is (0..1, today counted) and the days left
-- in it, today included.
local function periodPace(period)
    local t = os.date("*t")
    if period == "week" then
        local elapsed = ((t.wday - D.weekStart()) % 7) + 1
        return elapsed / 7, 7 - elapsed + 1
    elseif period == "month" then
        local n = tonumber(os.date("%d", os.time{ year = t.year, month = t.month + 1, day = 0, hour = 12 })) or 30
        return t.day / n, n - t.day + 1
    end
    local n = tonumber(os.date("%j", os.time{ year = t.year, month = 12, day = 31, hour = 12 })) or 365
    local doy = tonumber(os.date("%j")) or 1
    return doy / n, n - doy + 1
end

function P.pages_goal.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local strip = (w / h) > 2.6
    local s = strip and min(h / 200, w / 620) or min(w / 546, h / 335)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local period = env.cfg("period", "year")
    if not PAGES_TARGET[period] then period = "year" end
    local target = A.pagesGoalTarget(env.cfg, period)
    -- a goal for one collection: only pages in its books count
    local coll_name = (not env.sample) and env.cfg("coll", nil) or nil
    local coll_set = D.collectionSet(coll_name)
    local done
    if env.sample then
        done = ({ year = 6240, month = 640, week = 180 })[period]
    elseif coll_set then
        local by = D.pagesByBook(env.refresh, period)
        if by == false then
            return emptyState(env, c, s, T("Pages goal"), T("No reading statistics"), T("Turn on KOReader's Reading statistics plugin."))
        end
        if by then
            done = 0
            for fp, n in pairs(by) do if coll_set[fp] then done = done + n end end
        end
    elseif period == "year" then
        local pt = D.pagesTurned(env.refresh, "year")
        if pt == false then
            return emptyState(env, c, s, T("Pages goal"), T("No reading statistics"), T("Turn on KOReader's Reading statistics plugin."))
        end
        done = pt and pt.pages or nil
    else
        local st = D.stats(env.refresh)
        if st == false then
            return emptyState(env, c, s, T("Pages goal"), T("No reading statistics"), T("Turn on KOReader's Reading statistics plugin."))
        end
        done = st and (period == "month" and st.month_pages or st.week_pages) or nil
    end
    local pad = px(32)
    local t = os.date("*t")
    local when = (period == "year" and tostring(t.year)) or (period == "month" and A.monthTitle(t.year, t.month)) or T("This week")
    if coll_set then when = D.collectionLabel(coll_name) .. " \xC2\xB7 " .. when end

    -- a downloaded style's picture on the left, like the Year goal's
    local PG = A.packHas and A.packHas("goal")
    local strip_jw = 0
    if PG and strip then strip_jw = min(floor((h - px(30)) * 0.72), floor(w * 0.16)) + px(30) end
    local t_label = c:label(T("Pages goal"), fpx(22), pad + strip_jw, px(22), { bold = true, caps = true, color = tone.accent })
    local t_when = c:text(when, fpx(21), { bold = true, color = tone.muted,
        max_w = max(1, w - 2 * pad - strip_jw - t_label.w - px(16)) })
    if t_when.w > px(30) then
        c:put(t_when, w - pad, px(22) + t_label.base, "r", "base")
    end
    local top = px(22) + t_label.h + px(6)
    local lx = pad
    if PG then
        local jy = strip and px(14) or (top + px(6))
        local jh = h - jy - px(16)
        local jw = min(floor(jh * 0.8), floor(w * (strip and 0.16 or 0.36)))
        jh = min(jh, floor(jw / 0.8))
        A.packCall("goal", c, pad, jy + floor((h - px(16) - jy - jh) / 2), jw, jh, done or 0, target, tone)
        lx = pad + jw + px(30)
    end
    local col_w = w - pad - lx

    -- where things stand
    local frac_time, days_left = periodPace(period)
    local frac = (done and target > 0) and min(1, done / target) or 0
    local status, need
    if done then
        local diff = done - target * frac_time
        local slack = max(1, target * 0.01)
        if done > target then
            status = A.tr("Goal reached, +%1", A.thousands(done - target))
        elseif done >= target then
            status = T("Goal reached")
        elseif diff >= slack then
            status = pagesText(floor(diff)) .. T(" ahead")
        elseif diff <= -slack then
            status = pagesText(ceil(-diff)) .. T(" behind")
        else
            status = T("On track")
        end
        if done < target then need = A.tr("%1 a day to reach it", pagesText(ceil((target - done) / max(1, days_left)))) end
    end

    -- from the bottom up: the day's need, the status and the percentage, the bar
    local y = h - px(20)
    -- the day's need: a little smaller to fit, then on two lines, never cut short
    local t_need
    if need then
        local nsize = fpx(20)
        for _ = 1, 3 do
            if c:text(need, nsize).w <= col_w or nsize <= minFont() then break end
            nsize = max(minFont(), floor(nsize * 0.9))
        end
        if c:text(need, nsize).w <= col_w then
            t_need = c:text(need, nsize, { color = tone.muted })
        else
            t_need = c:textbox(need, nsize, col_w, 2, { color = tone.muted })
        end
    end
    local t_pct = c:text(floor(frac * 100 + 0.5) .. "%", fpx(24), { bold = true, color = tone.fg })
    -- the status beside the percentage: a little smaller before it's cut
    -- short, and the percentage left out before the status is
    local st_size, st_room = fpx(24), col_w - t_pct.w - px(16)
    for _ = 1, 3 do
        local probe = c:text(status or "\xE2\x80\xA6", st_size, { bold = true })
        if probe.w <= st_room or st_size <= minFont() then break end
        st_size = max(minFont(), floor(st_size * 0.88))
    end
    local t_status = c:text(status or "\xE2\x80\xA6", st_size, { bold = true, color = tone.accent2 })
    if t_status.w > st_room then
        t_pct = nil
        t_status = c:text(status or "\xE2\x80\xA6", st_size, { bold = true, color = tone.accent2, max_w = col_w })
    end
    local bar_h = max(4, px(14))
    local function room(extra) return y - extra - bar_h - px(14) - top end
    local big_min = fpx(54)
    if t_need and room(t_need.h + px(4) + t_status.h + px(10)) >= big_min then
        y = y - t_need.h
        c:put(t_need, lx, y)
        y = y - px(4)
    end
    if room(t_status.h + px(10)) >= big_min * 0.8 then
        y = y - t_status.h
        c:put(t_status, lx, y)
        if t_pct then c:put(t_pct, w - pad, y + t_status.base, "r", "base") end
        y = y - px(10)
    end
    local bar_y = y - bar_h
    if not (A.packBar and A.packBar(c, lx, bar_y, col_w, bar_h, frac, tone, tone.accent)) then
        c:rrect(lx, bar_y, col_w, bar_h, bar_h / 2, tone.track)
        if frac > 0 then c:rrect(lx, bar_y, max(bar_h, floor(col_w * frac)), bar_h, bar_h / 2, tone.accent, tone.track) end
    end

    -- the number, as big as the room between the title and the bar allows
    local band_top, band_bottom = top, bar_y - px(12)
    local size = fpx(strip and 90 or (lx > pad and 96 or 120))
    local big, t_of
    local of_txt = T("of ") .. pagesText(target)
    for _ = 1, 6 do
        big = c:text(done and A.thousands(done) or "\xE2\x80\xA6", size, { bold = true, color = tone.fg })
        t_of = c:text(of_txt, max(fpx(20), floor(size * 0.26)), { color = tone.accent2 })
        if big.h <= band_bottom - band_top and big.w + px(14) + t_of.w <= col_w then break end
        if big.h <= band_bottom - band_top and big.w <= col_w and size <= fpx(64) then
            t_of = c:text("/ " .. A.thousands(target), max(fpx(20), floor(size * 0.26)), { color = tone.accent2 })
            if big.w + px(14) + t_of.w <= col_w then break end
        end
        size = floor(size * 0.86)
    end
    local by = band_top + floor((band_bottom - band_top - big.h) / 2)
    c:put(big, lx - round(size * 0.03), by)
    if big.w + px(14) + t_of.w <= col_w then
        c:put(t_of, lx + big.w + px(14), by + big.base, "l", "base")
    end
    return c
end

-- ════════════════════════════════════════════════════════════════════════════
-- Finish speed: how many days the books you finished took
-- ════════════════════════════════════════════════════════════════════════════
-- A dot for each book on a scale from a day to a year (a log scale, so a
-- weekend's read and a summer's both have room), the typical book's time as
-- a dashed line and a big number, and the fastest and slowest books.

P.finish_speed = {
    does = T("shows the book tapped"),
    title = T("Finish speed"), tone = "ink", ratio = 0.62, ratio_narrow = 1.0,
    summary = T("How many days the books you finished took, first page to last: the typical book, how many took a week or less, the fastest and the slowest. Needs the statistics plugin."),
}

local SPEED_SAMPLE = {}
do
    local spans = { 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 5, 5, 5, 6, 6, 7, 7, 8, 9, 9, 10, 11, 13, 15 }
    for i, d in ipairs(spans) do SPEED_SAMPLE[i] = { span = d, title = "", sample = i } end
    SPEED_SAMPLE[1].title, SPEED_SAMPLE[1].author = "Lovesickness", "Junji Ito"
    SPEED_SAMPLE[#spans].title, SPEED_SAMPLE[#spans].author = "A Parade of Horribles", "Matt Dinniman"
end

-- A dot's colour from its book's cover: the cover shrunk to a few pixels,
-- the vivid ones counting for more than the greys. nil until the cover is in.
local _dot_colours = {}
local function coverColour(fp)
    if not fp then return nil end
    local hit = _dot_colours[fp]
    if hit then return hit end
    local bb = D.cover(fp, 6, 9)
    if not bb then return nil end
    local ok, col = pcall(function()
        local W, H = bb:getWidth(), bb:getHeight()
        local sr, sg, sb, sw = 0, 0, 0, 0
        for yy = 0, H - 1 do
            for xx = 0, W - 1 do
                local p = bb:getPixel(xx, yy):getColorRGB32()
                local r, g, b = p.r, p.g, p.b
                local sat = max(r, g, b) - min(r, g, b)
                local wgt = 1 + sat * sat / 64
                sr, sg, sb, sw = sr + r * wgt, sg + g * wgt, sb + b * wgt, sw + wgt
            end
        end
        return { floor(sr / sw), floor(sg / sw), floor(sb / sw) }
    end)
    if ok and col then _dot_colours[fp] = col; return col end
    return nil
end

-- Dot colours in the style's own colours: the accents and the chart colours,
-- with a blend between each pair, so the dots differ yet sit in the theme. A
-- book keeps its colour (picked from its file name).
local function themeDots(tone)
    local base, seen = {}, {}
    local function add(col)
        if type(col) ~= "table" then return end
        local k = col[1] .. "," .. col[2] .. "," .. col[3]
        if seen[k] then return end
        if math.abs(A.luma(col) - A.luma(tone.bg)) < 40 then col = A.mix(col, tone.fg, 0.4) end
        seen[k] = true
        base[#base + 1] = col
    end
    add(tone.accent); add(tone.accent2)
    for _, col in ipairs(tone.series or {}) do add(col) end
    local pal = {}
    for i, col in ipairs(base) do
        pal[#pal + 1] = col
        local nxt = base[i % #base + 1]
        if #base > 1 then pal[#pal + 1] = A.mix(col, nxt, 0.5) end
        pal[#pal + 1] = A.mix(col, tone.fg, 0.3)
    end
    return pal
end

local function themeDot(pal, r, i)
    local key = r.fp or r.title or ""
    local h = 0
    if key ~= "" then
        for k = 1, #key do h = (h * 31 + key:byte(k)) % 1000003 end
    else
        h = r.sample or i
    end
    return pal[(h % #pal) + 1]
end

-- The level each dot sits at in a beeswarm: 0 on the middle line, then
-- above and below in turn, the first level with room. xs go up in order.
local function swarm(xs, d, max_level)
    local placed, out = {}, {}
    local overflow = false
    for i, x in ipairs(xs) do
        local best
        for k = 0, 2 * max_level do
            local lv = (k % 2 == 1) and -((k + 1) / 2) or (k / 2)
            local row = placed[lv]
            local free = true
            if row then
                for j = #row, 1, -1 do
                    if math.abs(x - row[j]) < d * 0.98 then free = false break end
                end
            end
            if free then best = lv break end
        end
        if not best then best = 0; overflow = true end
        placed[best] = placed[best] or {}
        local row = placed[best]
        row[#row + 1] = x
        out[i] = best
    end
    return out, overflow
end

local function speedPlot(env, c, x0, y0, pw, ph, rows, median, px, fpx)
    local tone = env.tone
    local probe = c:text("Ag", fpx(17))
    local axis_y = y0 + ph - probe.h - px(10)
    local top, bottom = y0, axis_y - px(8)
    if bottom - top < px(24) then return end
    local L = math.log(365)
    local inset = px(12)
    local function X(v) return x0 + inset + (pw - 2 * inset) * min(1, math.log(max(1, v)) / L) end
    local d = A.clamp(floor((bottom - top) / 6.5), px(9), px(22))
    local max_level = max(0, floor(((bottom - top) / (d * 0.92) - 1) / 2))
    local xs = {}
    for i, r in ipairs(rows) do xs[i] = X(r.span) end
    local levels = swarm(xs, d, max_level)
    local mid = (top + bottom) / 2
    -- the typical book: a dashed line
    local mx = floor(X(median) + 0.5)
    local dash, gap = max(3, px(7)), max(3, px(6))
    local yy = top
    while yy < axis_y do
        c:rect(mx - max(1, floor(px(3) / 2)), floor(yy), max(2, px(3)), floor(min(dash, axis_y - yy)), tone.muted)
        yy = yy + dash + gap
    end
    -- the dots
    local mode = env.cfg("dots", "theme")
    local covers = mode == "covers"
    local pal = (mode == "accent") and { tone.accent } or themeDots(tone)
    for i, r in ipairs(rows) do
        local col = covers and coverColour(r.fp) or nil
        if not col then col = themeDot(pal, r, i) end
        if math.abs(A.luma(col) - A.luma(tone.bg)) < 40 then col = A.mix(col, tone.fg, 0.4) end
        c:disc(xs[i], mid + levels[i] * d * 0.92, d / 2, col)
    end
    -- the scale
    c:rect(x0, axis_y, pw, max(2, px(3)), A.mix(tone.bg, tone.fg, 0.35))
    local ticks = { { 1, A.plural(1, "day", "days") }, { 7, T("1 week") }, { 30, T("1 month") }, { 365, T("1 year") }, { 91, T("3 months") } }
    local taken = {}
    for _, tk in ipairs(ticks) do
        local t_l = c:text(tk[2], fpx(16), { color = tone.muted })
        local cx = X(tk[1])
        local lx = A.clamp(cx - t_l.w / 2, x0, x0 + pw - t_l.w)
        local ok = true
        for _, sp in ipairs(taken) do
            if lx < sp[2] + px(4) and lx + t_l.w > sp[1] - px(4) then ok = false break end
        end
        if ok then
            taken[#taken + 1] = { lx, lx + t_l.w }
            c:put(t_l, lx, axis_y + max(2, px(3)) + px(6))
        end
    end
end

function P.finish_speed.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 400)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local period = env.cfg("period", "year")
    local rows
    -- the year the Yearly page shows (this one unless stepped back)
    local vy, current = A.viewYear()
    if env.sample then vy, current = tonumber(os.date("%Y")), true end
    if env.sample then rows = SPEED_SAMPLE else rows = D.finishSpeeds(env.refresh, period, vy) end
    if rows == false then
        return emptyState(env, c, s, T("Finish speed"), T("No reading statistics"), T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(28)
    local when = period == "12m" and T("Last 12 months") or tostring(vy)
    local t_head = c:label(T("Finish speed"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
    local t_when = c:text(when, fpx(21), { bold = true, color = tone.muted })
    if pad + t_head.w + px(16) + t_when.w <= w - pad then
        c:put(t_when, w - pad, px(22) + t_head.base, "r", "base")
    end
    local top = px(22) + t_head.h + px(14)
    if not rows then return c end
    if #rows == 0 then
        local msg = period == "12m" and T("Nothing finished in the last 12 months")
            or (current and T("Nothing finished this year yet")) or A.tr(T("Nothing finished in %1"), vy)
        c:label(msg, fpx(24), w / 2, top + (h - top) / 2, { anchor = "c", valign = "mid", color = tone.muted, max_w = w - 2 * pad })
        return c
    end
    local n = #rows
    local median
    if n % 2 == 1 then median = rows[(n + 1) / 2].span
    else median = floor((rows[n / 2].span + rows[n / 2 + 1].span) / 2 + 0.5) end
    local quick = 0
    for _, r in ipairs(rows) do if r.span <= 7 then quick = quick + 1 end end
    local fast, slow = rows[1], rows[n]

    -- the fastest and slowest: a column on the right when the card is wide,
    -- else a row of two along the bottom (when there's room for them)
    local wide = (w / h) >= 1.25
    local side_w = wide and floor(w * 0.36) or 0
    if wide and side_w < px(230) then side_w = 0 end
    local main_w = w - 2 * pad - (side_w > 0 and (side_w + px(24)) or 0)
    local foot_h = 0
    if not wide and h - top > px(330) then
        foot_h = A.clamp(floor((h - top) * 0.24), px(84), px(130))
        -- the words in it grow with the text size: make room for them, or
        -- leave the row out when the card is too short for both
        local need = c:text("Ag", fpx(16), { bold = true }).h + c:text("Ag", fpx(19), { bold = true }).h
            + c:text("Ag", fpx(20)).h + px(8)
        if need > foot_h then foot_h = need end
        local words = c:text("0", fpx(64), { bold = true }).h + 2 * c:text("Ag", fpx(20)).h + px(20)
        if h - top - foot_h - px(38) - words < px(100) then foot_h = 0 end
    end

    local function bookRow(r, label, x, y, rw, rh, region)
        local ch = min(rh, px(118))
        local cw = floor(ch * 0.66)
        c:cover(r.fp, x, y + floor((rh - ch) / 2), cw, ch, { title = r.title, edge = tone.muted })
        local tx = x + cw + px(14)
        local tw = rw - cw - px(14)
        local t1 = c:text(label, fpx(16), { bold = true, caps = true, color = tone.muted, max_w = tw })
        local t3 = c:text(A.plural(r.span, "day", "days"), fpx(20), { color = tone.accent2, max_w = tw })
        local probe = c:text("Ag", fpx(19), { bold = true })
        local title = r.title or ""
        local lines = (rh >= t1.h + 2 * probe.h + t3.h + px(8)) and 2 or 1
        -- (one long word is shortened, not broken across lines)
        if lines == 2 and (c:text(title, fpx(19), { bold = true }).w <= tw or not title:find("%s")) then lines = 1 end
        local t2 = lines == 2 and c:textbox(title, fpx(19), tw, 2, { bold = true, color = tone.fg })
            or c:text(title, fpx(19), { bold = true, color = tone.fg, max_w = tw })
        -- too tall for the row: the label goes first, then the second line
        if t1.h + t2.h + t3.h + px(4) > rh then t1 = nil end
        if (t1 and t1.h or 0) + t2.h + t3.h + px(4) > rh then t3 = nil end
        local th = (t1 and t1.h or 0) + t2.h + (t3 and t3.h or 0) + px(4)
        local ty = y + max(0, floor((rh - th) / 2))
        local yy = ty
        if t1 then c:put(t1, tx, yy); yy = yy + t1.h + px(2) end
        c:put(t2, tx, yy)
        if t3 then c:put(t3, tx, yy + t2.h + px(2)) end
        c:region(region, x, y, rw, rh)
    end
    local files = { fast = fast.fp, slow = slow.fp }
    if side_w > 0 then
        local sx = w - pad - side_w
        local gap = px(18)
        local count = (n > 1) and 2 or 1
        local rh = min(px(150), floor((h - top - px(20) - gap * (count - 1)) / count))
        local sy = top + floor((h - top - px(20) - (rh * count + gap * (count - 1))) / 2)
        bookRow(fast, T("Fastest"), sx, sy, side_w, rh, "book:fast")
        if count == 2 then bookRow(slow, T("Slowest"), sx, sy + rh + gap, side_w, rh, "book:slow") end
    elseif foot_h > 0 then
        local fy = h - px(20) - foot_h
        if n > 1 then
            local half = floor((w - 2 * pad - px(20)) / 2)
            bookRow(fast, T("Fastest"), pad, fy, half, foot_h, "book:fast")
            bookRow(slow, T("Slowest"), pad + half + px(20), fy, half, foot_h, "book:slow")
        else
            bookRow(fast, T("Fastest"), pad, fy, w - 2 * pad, foot_h, "book:fast")
        end
    end

    -- the typical book, and how many took a week or less
    local big = c:text(tostring(median), fpx(64), { bold = true, color = tone.fg })
    c:put(big, pad, top - px(6))
    local cap_txt = median == 1 and T("day for a typical book") or T("days for a typical book")
    local cap_w = main_w - big.w - px(16)
    local t_cap = c:text(cap_txt, fpx(20), { bold = true, caps = true, color = tone.muted })
    local y = top - px(6) + big.h + px(4)
    if t_cap.w <= cap_w then
        c:put(t_cap, pad + big.w + px(16), top - px(6) + big.base, "l", "base")
    elseif cap_w >= px(110) then
        local t2 = c:textbox(cap_txt, fpx(19), cap_w, 2, { bold = true, caps = true, color = tone.muted })
        c:put(t2, pad + big.w + px(16), top - px(6) + floor((big.h - t2.h) / 2))
    else
        t_cap = c:text(cap_txt, fpx(18), { bold = true, caps = true, color = tone.muted, max_w = main_w })
        c:put(t_cap, pad, y)
        y = y + t_cap.h + px(4)
    end
    local line = quick > 0 and A.tr("You finished %1 in a week or less.", A.plural(quick, "book", "books"))
        or A.tr("The quickest took %1.", A.plural(fast.span, "day", "days"))
    local t_line = c:textbox(line, fpx(20), main_w, 2, { color = tone.fg })
    c:put(t_line, pad, y)
    y = y + t_line.h + px(10)
    local plot_bottom = h - px(14) - (foot_h > 0 and (foot_h + px(18)) or 0)
    speedPlot(env, c, pad, y, main_w, plot_bottom - y, rows, median, px, fpx)
    if not env.sample then A.state.finish_speed_files = files end
    return c
end

function P.finish_speed.tap(env, region)
    local which = region and region:match("^book:(%a+)$")
    local fp = which and A.state.finish_speed_files and A.state.finish_speed_files[which]
    if fp then D.showDetails(env.ctx, fp) end
end

-- ════════════════════════════════════════════════════════════════════════════
-- Decades: when the books in your library were published
-- ════════════════════════════════════════════════════════════════════════════
-- A dot for each book on a line of years (its cover's colour), the typical
-- book's year as a dashed line and a big number, the decade with the most
-- books, and the oldest and newest books. The years come from the book files
-- (pubdates.lua), read in the background the first time.

P.decades = {
    does = T("shows the book tapped"),
    title = T("Decades"), tone = "ink", ratio = 0.62, ratio_narrow = 1.0,
    summary = T("When the books in your library were published: a dot for each book on a line of years, the typical year, the decade with the most books, and the oldest and newest. Can count only finished books, or one collection."),
}

local DECADES_SAMPLE = {}
do
    local years = { 1897, 1925, 1937, 1951, 1954, 1965, 1981, 1986, 1988, 1991, 1995, 1997, 1999,
        2001, 2003, 2005, 2006, 2008, 2009, 2010, 2011, 2012, 2012, 2013, 2014, 2015, 2016, 2016,
        2017, 2018, 2019, 2020, 2021, 2022, 2023, 2024, 2025 }
    for i, y in ipairs(years) do DECADES_SAMPLE[i] = { year = y, title = "", sample = i } end
    DECADES_SAMPLE[1].title, DECADES_SAMPLE[1].author = "Dracula", "Bram Stoker"
    DECADES_SAMPLE[#years].title, DECADES_SAMPLE[#years].author = "Onyx Storm", "Rebecca Yarros"
end

-- A tidy step for year ticks: 5, 10, 20, 25, 50, 100, ... years.
local function yearStep(span, max_ticks)
    for _, st in ipairs({ 5, 10, 20, 25, 50, 100, 200, 250, 500 }) do
        if span / st <= max_ticks then return st end
    end
    return 1000
end

local function decadePlot(env, c, x0, y0, pw, ph, rows, median, px, fpx)
    local tone = env.tone
    local probe = c:text("Ag", fpx(17))
    local axis_y = y0 + ph - probe.h - px(10)
    local top, bottom = y0, axis_y - px(8)
    if bottom - top < px(24) then return end
    local n = #rows
    -- the years shown: the oldest book to the newest, but a few very old
    -- books don't get to squash everyone else into a corner (they sit at the
    -- left edge)
    local lo, hi = rows[1].year, rows[n].year
    local cut = false
    if hi - lo > 120 and n >= 8 then
        local p = rows[max(1, floor(n * 0.04) + 1)].year
        if hi - p < (hi - lo) * 0.6 then lo = p; cut = true end
    end
    -- the books older than the line starts all sit at its left end, as one year
    local first_shown = lo
    local function shownYear(y) return cut and max(y, first_shown) or y end
    if hi - lo < 20 then
        local mid_y = (hi + lo) / 2
        lo, hi = floor(mid_y - 10), floor(mid_y + 10)
    end
    local margin = max(1, floor((hi - lo) * 0.04 + 0.5))
    lo, hi = lo - margin, hi + 1 + margin
    local step = yearStep(hi - lo, max(3, floor(pw / px(105))))
    local inset = px(12)
    local function X(y)
        return x0 + inset + (pw - 2 * inset) * A.clamp((y + 0.5 - lo) / (hi - lo), 0, 1)
    end
    -- A big library: one dot for several books of the same year (2, 5, 10,
    -- ...), so the swarm stays readable; a year's last few books get a
    -- smaller dot, its area the share of a full one. The fewest books per dot
    -- that keeps the dots to what fits at a readable size.
    local d0 = A.clamp(floor((bottom - top) / 6.5), px(9), px(22))
    local fit = floor(0.45 * ((pw - 2 * inset) / d0) * ((bottom - top) / (d0 * 0.92)))
    local cap = A.clamp(fit, 30, 160)
    local per_dot = 1
    if n > cap then
        local by_year, years = {}, {}
        for _, r in ipairs(rows) do
            local y = shownYear(r.year)
            if not by_year[y] then by_year[y] = 0; years[#years + 1] = y end
            by_year[y] = by_year[y] + 1
        end
        for _, k in ipairs({ 2, 3, 4, 5, 10, 20, 25, 50, 100, 200, 500, 1000 }) do
            per_dot = k
            local dots = 0
            for _, y in ipairs(years) do dots = dots + math.ceil(by_year[y] / k) end
            if dots <= cap then break end
        end
    end
    local dots = rows
    if per_dot > 1 then
        dots = {}
        local i0 = 1
        while i0 <= n do
            local y = shownYear(rows[i0].year)
            local j = i0
            while j + 1 <= n and shownYear(rows[j + 1].year) == y and j - i0 + 1 < per_dot do j = j + 1 end
            dots[#dots + 1] = { year = y, fp = rows[i0].fp, sample = rows[i0].sample, n = j - i0 + 1 }
            i0 = j + 1
        end
    end
    local nd = #dots
    -- each dot somewhere along its year (a steady spread, not random), so a
    -- big library packs into a swarm instead of a column per year
    local xs = {}
    for k, r in ipairs(dots) do xs[k] = X(r.year - 0.5 + (k * 0.6180339) % 1) end
    local d = d0
    local max_level, levels
    while true do
        max_level = max(0, floor(((bottom - top) / (d * 0.92) - 1) / 2))
        local over
        levels, over = swarm(xs, d, max_level)
        if not over or d <= px(4) then break end
        d = max(px(4), floor(d * 0.85))
    end
    local mid = (top + bottom) / 2
    -- the typical book: a dashed line
    local mx = floor(X(median) + 0.5)
    local dash, gap = max(3, px(7)), max(3, px(6))
    local yy = top
    while yy < axis_y do
        c:rect(mx - max(1, floor(px(3) / 2)), floor(yy), max(2, px(3)), floor(min(dash, axis_y - yy)), tone.muted)
        yy = yy + dash + gap
    end
    -- the dots (cover colours, when picked, for up to 250 dots; else the style's)
    local mode = env.cfg("dots", "theme")
    local covers = mode == "covers"
    local pal = (mode == "accent") and { tone.accent } or themeDots(tone)
    for i, r in ipairs(dots) do
        local col = (covers and nd <= 250) and coverColour(r.fp) or nil
        if not col then col = themeDot(pal, r, i) end
        if math.abs(A.luma(col) - A.luma(tone.bg)) < 40 then col = A.mix(col, tone.fg, 0.4) end
        local rad = d / 2
        if per_dot > 1 and r.n < per_dot then rad = max(px(2), rad * math.sqrt(r.n / per_dot)) end
        c:disc(xs[i], mid + levels[i] * d * 0.92, rad, col)
    end
    -- the scale
    c:rect(x0, axis_y, pw, max(2, px(3)), A.mix(tone.bg, tone.fg, 0.35))
    local taken = {}
    -- grouped: what a dot stands for, at the right end of the scale
    if per_dot > 1 then
        local t_g = c:text(A.tr("= %1", A.plural(per_dot, "book", "books")), fpx(16), { bold = true, color = tone.muted })
        local gx = x0 + pw - t_g.w
        local gy = axis_y + max(2, px(3)) + px(6)
        local dr = max(px(4), floor(t_g.h * 0.3))
        c:disc(gx - px(6) - dr, gy + t_g.h / 2, dr, tone.accent)
        c:put(t_g, gx, gy)
        taken[#taken + 1] = { gx - px(6) - 2 * dr, x0 + pw }
    end
    -- older books than the line shows sit at its left end: "‹ 1640"
    if cut then
        local t_o = c:text("\xE2\x80\xB9 " .. rows[1].year, fpx(16), { bold = true, color = tone.muted })
        taken[#taken + 1] = { x0, x0 + t_o.w }
        c:put(t_o, x0, axis_y + max(2, px(3)) + px(6))
    end
    for yv = math.ceil(lo / step) * step, hi, step do
        local label = tostring(yv)
        local t_l = c:text(label, fpx(16), { color = tone.muted })
        local cx = X(yv - 0.5)
        local lx = A.clamp(cx - t_l.w / 2, x0, x0 + pw - t_l.w)
        local ok = true
        for _, sp in ipairs(taken) do
            if lx < sp[2] + px(6) and lx + t_l.w > sp[1] - px(6) then ok = false break end
        end
        if ok then
            taken[#taken + 1] = { lx, lx + t_l.w }
            c:rect(floor(cx), axis_y + max(2, px(3)), max(1, px(2)), px(5), A.mix(tone.bg, tone.fg, 0.35))
            c:put(t_l, lx, axis_y + max(2, px(3)) + px(6))
        end
    end
end

function P.decades.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 400)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local scope = env.cfg("books", "library")
    local coll = env.cfg("coll", "")
    local data
    if env.sample then
        data = { rows = DECADES_SAMPLE, none = 3, pending = 0, total = #DECADES_SAMPLE + 3 }
    else
        data = D.decades(env.refresh, scope, coll)
    end
    local pad = px(28)
    local which = (coll ~= "" and D.collectionLabel(coll)) or (scope == "finished" and T("Finished")) or T("Library")
    local t_head = c:label(T("Decades"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
    local t_when = c:text(which, fpx(21), { bold = true, color = tone.muted, max_w = max(px(40), w - 2 * pad - t_head.w - px(16)) })
    if pad + t_head.w + px(16) + t_when.w <= w - pad then
        c:put(t_when, w - pad, px(22) + t_head.base, "r", "base")
    end
    local top = px(22) + t_head.h + px(14)
    if data == false then
        return emptyState(env, c, s, T("Decades"), T("No library found"), T("Set a home folder in KOReader's file browser."))
    end
    if not data then return c end
    local rows = data.rows
    local n = #rows
    if n == 0 then
        local msg
        if data.pending > 0 then
            msg = A.tr("Reading publication dates\xE2\x80\xA6 %1 to go", data.pending)
        elseif data.total == 0 then
            msg = scope == "finished" and T("No finished books yet") or T("No books here yet")
        else
            msg = T("None of these books has a publication date")
        end
        c:label(msg, fpx(24), w / 2, top + (h - top) / 2, { anchor = "c", valign = "mid", color = tone.muted, max_w = w - 2 * pad })
        return c
    end
    local median
    if n % 2 == 1 then median = rows[(n + 1) / 2].year
    else median = floor((rows[n / 2].year + rows[n / 2 + 1].year) / 2) end
    -- the decade with the most books
    local per, best, best_n = {}, nil, 0
    for _, r in ipairs(rows) do
        local dk = floor(r.year / 10) * 10
        per[dk] = (per[dk] or 0) + 1
        if per[dk] > best_n or (per[dk] == best_n and dk > best) then best, best_n = dk, per[dk] end
    end
    local old, new = rows[1], rows[n]

    -- the oldest and newest: a column on the right when the card is wide,
    -- else a row of two along the bottom (when there's room for them)
    local wide = (w / h) >= 1.25
    local side_w = wide and floor(w * 0.36) or 0
    if wide and side_w < px(230) then side_w = 0 end
    local main_w = w - 2 * pad - (side_w > 0 and (side_w + px(24)) or 0)
    local foot_h = 0
    if not wide and h - top > px(330) then
        foot_h = A.clamp(floor((h - top) * 0.24), px(84), px(130))
        -- the words in it grow with the text size: make room for them, or
        -- leave the row out when the card is too short for both
        local need = c:text("Ag", fpx(16), { bold = true }).h + c:text("Ag", fpx(19), { bold = true }).h
            + c:text("Ag", fpx(20)).h + px(8)
        if need > foot_h then foot_h = need end
        local words = c:text("0", fpx(64), { bold = true }).h + 2 * c:text("Ag", fpx(20)).h + px(20)
        if h - top - foot_h - px(38) - words < px(100) then foot_h = 0 end
    end

    local function bookRow(r, label, x, y, rw, rh, region)
        local ch = min(rh, px(118))
        local cw = floor(ch * 0.66)
        c:cover(r.fp, x, y + floor((rh - ch) / 2), cw, ch, { title = r.title, edge = tone.muted })
        local tx = x + cw + px(14)
        local tw = rw - cw - px(14)
        local t1 = c:text(label, fpx(16), { bold = true, caps = true, color = tone.muted, max_w = tw })
        local t3 = c:text(tostring(r.year), fpx(20), { color = tone.accent2, max_w = tw })
        local probe = c:text("Ag", fpx(19), { bold = true })
        local title = r.title or ""
        local lines = (rh >= t1.h + 2 * probe.h + t3.h + px(8)) and 2 or 1
        if lines == 2 and (c:text(title, fpx(19), { bold = true }).w <= tw or not title:find("%s")) then lines = 1 end
        local t2 = lines == 2 and c:textbox(title, fpx(19), tw, 2, { bold = true, color = tone.fg })
            or c:text(title, fpx(19), { bold = true, color = tone.fg, max_w = tw })
        -- too tall for the row: the label goes first, then the second line
        if t1.h + t2.h + t3.h + px(4) > rh then t1 = nil end
        if (t1 and t1.h or 0) + t2.h + t3.h + px(4) > rh then t3 = nil end
        local th = (t1 and t1.h or 0) + t2.h + (t3 and t3.h or 0) + px(4)
        local ty = y + max(0, floor((rh - th) / 2))
        local yy = ty
        if t1 then c:put(t1, tx, yy); yy = yy + t1.h + px(2) end
        c:put(t2, tx, yy)
        if t3 then c:put(t3, tx, yy + t2.h + px(2)) end
        c:region(region, x, y, rw, rh)
    end
    local files = { old = old.fp, new = new.fp }
    if side_w > 0 then
        local sx = w - pad - side_w
        local gap = px(18)
        local count = (n > 1) and 2 or 1
        local rh = min(px(150), floor((h - top - px(20) - gap * (count - 1)) / count))
        local sy = top + floor((h - top - px(20) - (rh * count + gap * (count - 1))) / 2)
        bookRow(old, T("Oldest"), sx, sy, side_w, rh, "book:old")
        if count == 2 then bookRow(new, T("Newest"), sx, sy + rh + gap, side_w, rh, "book:new") end
    elseif foot_h > 0 then
        local fy = h - px(20) - foot_h
        if n > 1 then
            local half = floor((w - 2 * pad - px(20)) / 2)
            bookRow(old, T("Oldest"), pad, fy, half, foot_h, "book:old")
            bookRow(new, T("Newest"), pad + half + px(20), fy, half, foot_h, "book:new")
        else
            bookRow(old, T("Oldest"), pad, fy, w - 2 * pad, foot_h, "book:old")
        end
    end

    -- the typical year, the busiest decade, and what has no date
    local big = c:text(tostring(median), fpx(64), { bold = true, color = tone.fg })
    c:put(big, pad, top - px(6))
    local cap_txt = T("year for a typical book")
    local cap_w = main_w - big.w - px(16)
    local t_cap = c:text(cap_txt, fpx(20), { bold = true, caps = true, color = tone.muted })
    local y = top - px(6) + big.h + px(4)
    if t_cap.w <= cap_w then
        c:put(t_cap, pad + big.w + px(16), top - px(6) + big.base, "l", "base")
    elseif cap_w >= px(110) then
        local t2 = c:textbox(cap_txt, fpx(19), cap_w, 2, { bold = true, caps = true, color = tone.muted })
        c:put(t2, pad + big.w + px(16), top - px(6) + floor((big.h - t2.h) / 2))
    else
        t_cap = c:text(cap_txt, fpx(18), { bold = true, caps = true, color = tone.muted, max_w = main_w })
        c:put(t_cap, pad, y)
        y = y + t_cap.h + px(4)
    end
    local decades_n = 0
    for _ in pairs(per) do decades_n = decades_n + 1 end
    local line
    if best_n > 1 then
        line = A.tr("Most are from the %1: %2.", A.tr("%1s", best), A.plural(best_n, "book", "books"))
    else
        line = A.tr("One book each from %1 decades.", decades_n)
    end
    if data.pending > 0 then
        line = line .. " " .. A.tr("Still reading dates: %1 to go.", data.pending)
    elseif data.none > 0 then
        line = line .. " " .. A.tr("%1 with no date.", A.plural(data.none, "book", "books"))
    end
    local t_line = c:textbox(line, fpx(20), main_w, 2, { color = tone.fg })
    c:put(t_line, pad, y)
    y = y + t_line.h + px(10)
    local plot_bottom = h - px(14) - (foot_h > 0 and (foot_h + px(18)) or 0)
    decadePlot(env, c, pad, y, main_w, plot_bottom - y, rows, median, px, fpx)
    if not env.sample then A.state[(env.name or "decades") .. "_files"] = files end
    return c
end

function P.decades.tap(env, region)
    local which = region and region:match("^book:(%a+)$")
    local kept = A.state[(env.name or "decades") .. "_files"]
    local fp = which and kept and kept[which]
    if fp then D.showDetails(env.ctx, fp) end
end

-- ════════════════════════════════════════════════════════════════════════════
-- Finish by: a real book against a date (a library loan, say)
-- ════════════════════════════════════════════════════════════════════════════

P.deadline = {
    does = T("opens its book"),
    title = T("Finish by"), tone = "wine", ratio = 0.61, ratio_narrow = 0.61, slots = true,
    summary = T("Pages a day to finish a book by a date. Works offline."),
}

function P.deadline.state(env)
    local fp = env.cfg("book", "")
    local y, m, d = A.parseYmd(env.cfg("due", ""))
    if fp == "" or not y then return nil end
    local t = os.date("*t")
    local today = A.dayNumber(t.year, t.month, t.day)
    local due = A.dayNumber(y, m, d)
    local sy, sm, sd = A.parseYmd(env.cfg("since", ""))
    local since = sy and A.dayNumber(sy, sm, sd) or today
    local pct, status, pages = D.progress(fp)
    pct = A.clamp(tonumber(pct) or 0, 0, 1)
    if status == "finished" then pct = 1 end
    local info = D.info(fp)
    local days_left = due - today
    local st = {
        fp = fp, title = info.title, label = env.cfg("label", T("Finish by")),
        pct = pct, pages = tonumber(pages), days_left = days_left,
        due_txt = d .. " " .. shortMonth(m), done = pct >= 0.995,
    }
    local span = max(1, due - since)
    st.expected = A.clamp((today - since) / span, 0, 1)
    local divisor = max(1, days_left + 1) -- today still counts
    if st.pages and st.pages > 0 then
        st.per_day = ceil(st.pages * (1 - pct) / divisor)
        st.unit = T("pages a day")
    else
        st.per_day = ceil(100 * (1 - pct) / divisor)
        st.unit = T("% a day")
    end
    return st
end

function P.deadline.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 335)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local st
    if env.sample then
        st = { title = "Piranesi", label = T("Library loan"), pct = 0.71, days_left = 12, due_txt = T("21 Oct"),
               expected = 0.6, per_day = 7, unit = T("pages a day") }
    else
        st = P.deadline.state(env)
    end
    if not st then
        return emptyState(env, c, s, T("Finish by"), T("Pick a book and a date"),
            T("Long-press this card, then Module settings."))
    end
    if not env.sample then A.state["deadline_fp_" .. tostring(env.slot or 1)] = st.fp end
    local pad = px(32)
    local head = st.label ~= "" and st.label or T("Finish by")
    head = (head:lower() == T("finish by")) and (T("Finish by ") .. st.due_txt) or (head .. T("  \xC2\xB7  due ") .. st.due_txt)
    local t_head = c:label(head, fpx(22), pad, px(24), { bold = true, caps = true, color = tone.accent, max_w = w - 2 * pad })
    local t_title = c:label(st.title, fpx(32), pad, px(24) + t_head.h + px(4), { bold = true, color = tone.fg, max_w = w - 2 * pad })

    local pill_h = fpx(52)
    local pill_y = h - px(24) - pill_h
    local bar_h = max(4, px(12))
    local bar_y = pill_y - px(18) - bar_h
    local top = px(24) + t_head.h + px(4) + t_title.h
    local big_txt, unit_txt
    if st.done then big_txt, unit_txt = T("Done"), ""
    elseif st.days_left < 0 then big_txt, unit_txt = tostring(-st.days_left), (st.days_left == -1 and T("day over") or T("days over"))
    elseif st.days_left == 0 then big_txt, unit_txt = T("Today"), ""
    else big_txt, unit_txt = tostring(st.days_left), (st.days_left == 1 and T("day left") or T("days left")) end
    local room = bar_y - px(6) - top
    local big_px = min(fpx(92), floor(room * 0.8))
    local big = c:text(big_txt, big_px, { bold = true, color = tone.fg })
    local by = top + floor((room - big.h) / 2)
    c:put(big, pad - round(big_px * 0.04), by)
    local ux = pad + big.w + px(14)
    if unit_txt ~= "" then
        c:label(unit_txt, fpx(26), ux, by + big.base - round(big_px * 0.02), { color = tone.accent2, valign = "base" })
    end
    if not st.done and st.days_left >= 0 then
        local t_rate = c:text(tostring(st.per_day), fpx(40), { bold = true, color = tone.fg })
        local t_unit = c:text(st.unit, fpx(20), { bold = true, color = tone.muted })
        local rx = w - pad
        if rx - max(t_rate.w, t_unit.w) > ux + px(150) * (unit_txt ~= "" and 1 or 0.2) then
            local ry = by + floor((big.h - t_rate.h - t_unit.h) / 2) + px(4)
            c:put(t_rate, rx, ry, "r")
            c:put(t_unit, rx, ry + t_rate.h - px(4), "r")
        end
    end

    local bwid = w - 2 * pad
    c:rrect(pad, bar_y, bwid, bar_h, bar_h / 2, tone.track)
    c:rrect(pad, bar_y, max(bar_h, round(bwid * st.pct)), bar_h, bar_h / 2, tone.accent, tone.track)
    if not st.done then
        local mx = pad + round(bwid * st.expected)
        c:rect(mx - 1, bar_y - px(5), max(2, px(3)), bar_h + px(10), tone.fg)
    end

    local status
    if st.done then status = T("Finished")
    elseif st.days_left < 0 then status = T("Past due  \xC2\xB7  ") .. floor(st.pct * 100 + 0.5) .. T("% read")
    elseif st.pct + 0.02 >= st.expected then status = T("On pace  \xC2\xB7  ") .. floor(st.pct * 100 + 0.5) .. T("% read")
    else status = T("Behind  \xC2\xB7  ") .. floor(st.pct * 100 + 0.5) .. T("% read") end
    c:rrect(pad, pill_y, bwid, pill_h, pill_h / 2, tone.btn)
    c:label(status, fpx(24), w / 2, pill_y + pill_h / 2,
        { bold = true, color = tone.btn_fg, anchor = "c", valign = "mid", max_w = bwid - px(30) })
    return c
end

function P.deadline.tap(env)
    local fp = A.state["deadline_fp_" .. tostring(env.slot or 1)]
    if fp then D.openBook(env.ctx, fp) end
end

-- ════════════════════════════════════════════════════════════════════════════
-- Book club: this month's picks from one collection, and how much of the
-- whole list is read
-- ════════════════════════════════════════════════════════════════════════════

P.bookclub = {
    does = T("opens the pick tapped"),
    title = T("Book club"), tone = "ink", ratio = 0.27, ratio_narrow = 0.62,
    summary = T("This month's picks from your book club collection, and how many are read. Works offline."),
}

-- The collection that holds the club's books: the chosen one, else one named
-- like "bookclub 2026" (this year's first), else any "book club" collection.
function P.bookclub.collection(env)
    local names = D.collections()
    local want = env.cfg("coll", "")
    for _, n in ipairs(names) do if n == want then return n end end
    local year = tostring(os.date("*t").year)
    local best
    for _, n in ipairs(names) do
        local squashed = (n:lower():gsub("[%s%-_]", ""))
        if squashed:find("bookclub", 1, true) then
            if n:find(year, 1, true) then return n end
            best = best or n
        end
    end
    return best
end

-- "YYYY-MM" for the month `offset` months from now.
function P.bookclub.monthKey(offset)
    local t = os.date("*t")
    local when = os.time{ year = t.year, month = t.month + (offset or 0), day = 1, hour = 12 }
    return os.date("%Y-%m", when), when
end

-- Every book in the collection with its progress, and this month's picks.
-- Picks are the ones ticked in the settings for this month; until some are
-- ticked, whatever from the collection is being read right now stands in.
function P.bookclub.state(env)
    local coll = P.bookclub.collection(env)
    if not coll then return nil end
    local files = D.collection(coll) or {}
    local by_fp, books, done = {}, {}, 0
    for i, fp in ipairs(files) do
        local pct, status = D.progress(fp)
        pct = A.clamp(tonumber(pct) or 0, 0, 1)
        local finished = status == "finished"
        if finished then done = done + 1 end
        local info = D.info(fp)
        books[i] = {
            fp = fp, title = info.title, author = info.author,
            pct = finished and 1 or pct, finished = finished,
            started = status == "reading" or (pct > 0 and pct < 0.995),
        }
        by_fp[fp] = books[i]
    end
    local all = env.cfg("picks", nil)
    local chosen = type(all) == "table" and all[P.bookclub.monthKey(0)] or nil
    local picks, auto = {}, false
    if type(chosen) == "table" then
        for _, fp in ipairs(chosen) do
            if by_fp[fp] then picks[#picks + 1] = by_fp[fp] end
        end
    end
    if #picks == 0 then
        auto = true
        for _, b in ipairs(books) do
            if b.started and not b.finished then picks[#picks + 1] = b end
        end
    end
    -- the tally: the books chosen for this year's months (a club's list
    -- with next year's books in it already counts this year's); the whole
    -- collection while none are chosen for this year
    local total = #books
    local year_pre = os.date("%Y") .. "-"
    local in_year, yn, yd = {}, 0, 0
    for key, list in pairs(type(all) == "table" and all or {}) do
        if type(key) == "string" and key:sub(1, 5) == year_pre and type(list) == "table" then
            for _, fp in ipairs(list) do
                local b = by_fp[fp]
                if b and not in_year[fp] then
                    in_year[fp] = true
                    yn = yn + 1
                    if b.finished then yd = yd + 1 end
                end
            end
        end
    end
    if yn > 0 then total, done = yn, yd end
    return { coll = coll, books = books, total = total, done = done, picks = picks, auto = auto, year_only = yn > 0 }
end

function P.bookclub.build(env)
    if env.cfg("view", "month") == "year" then return P.bookclub.buildYear(env) end
    local w, h, tone = env.w, env.h, env.tone
    local s = h / 300
    if w < 760 * s then s = w / 760 end
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local st
    if env.sample then
        st = { coll = "bookclub 2026", total = 12, done = 7, books = {}, picks = {
            { title = "The Haunting of Hill House", author = "Shirley Jackson", pct = 0.46, started = true },
            { title = "HEX", author = "Thomas Olde Heuvelt", pct = 0 },
        } }
    else
        st = P.bookclub.state(env)
    end
    if not st then
        return emptyState(env, c, s, T("Book club"), T("No book club collection yet"),
            T("Make a collection called \xE2\x80\x9Cbookclub ") .. os.date("%Y") .. T("\xE2\x80\x9D and add your books to it."))
    end
    local pad = px(36)
    local month = A.date("%B")
    local title = env.cfg("title", (env.name and A.panels[env.name] and A.panels[env.name].title) or T("Book club"))
    if title == "" then title = T("Book club") end

    -- header: "BOOK CLUB · OCTOBER", and how long the month has left
    local t = os.date("*t")
    local last = os.date("*t", os.time{ year = t.year, month = t.month + 1, day = 0, hour = 12 }).day
    local left = last - t.day
    local t_left = c:text(left == 0 and T("Last day") or (A.plural(left, "day", "days") .. T(" left")), fpx(22), { bold = true, color = tone.muted })
    local t_head = c:label(title .. "  \xC2\xB7  " .. month, fpx(22), pad, px(24),
        { bold = true, caps = true, color = tone.accent, max_w = w - 2 * pad - t_left.w - px(20) })
    c:put(t_left, w - pad, px(24) + t_head.base, "r", "base")

    -- along the bottom: one segment per book in the collection, filled for
    -- each one finished, with the count beside it
    -- (each copy, Book club 2 and on, with its own look)
    local look_key = (env.name or "bookclub") .. "_look"
    local CY = cyLook(look_key, "stream")
    local AC = not CY and acLook(look_key, "ledger")
    local t_count = c:text(st.done .. T(" of ") .. st.total .. T(" read"), fpx(22), { bold = true, color = tone.fg })
    local bar_h = max(5, px(16))
    local bar_y = h - px(24) - bar_h
    c:put(t_count, w - pad, bar_y + bar_h / 2, "r", "mid")
    local bwid = w - 2 * pad - t_count.w - px(18)
    if AC then
        -- a tally of the club's books, the read ones in ink
        AC.tally(c, pad, bar_y - px(14), bwid, bar_h + px(24), st.done, st.total, tone.fg, A.mix(tone.bg, tone.fg, 0.28))
    elseif st.total > 0 and st.total <= 40 then
        local sgap = max(2, px(6))
        local seg = (bwid - (st.total - 1) * sgap) / st.total
        if seg < bar_h * 0.6 then
            sgap = max(1, floor(sgap / 2))
            seg = (bwid - (st.total - 1) * sgap) / st.total
        end
        for i = 1, st.total do
            local x0 = pad + round((i - 1) * (seg + sgap))
            local x1 = pad + round((i - 1) * (seg + sgap) + seg)
            local col = i <= st.done and tone.accent or tone.track
            if CY then
                local sk = min(floor(bar_h * 0.6), floor((x1 - x0) * 0.4))
                CY.slant(c, x0, bar_y, max(2, x1 - x0) + floor(sk / 2), bar_h, col, sk)
            else
                c:rrect(x0, bar_y, max(2, x1 - x0), bar_h, bar_h / 2, col)
            end
        end
    else
        c:rrect(pad, bar_y, bwid, bar_h, bar_h / 2, tone.track)
        if st.total > 0 and st.done > 0 then
            c:rrect(pad, bar_y, max(bar_h, round(bwid * st.done / st.total)), bar_h, bar_h / 2, tone.accent, tone.track)
        end
    end
    bwid = w - 2 * pad

    -- this month's picks, side by side
    local garden = not CY and not AC and env.cfg("look", "classic") == "garden"
    local gl = garden and gardenLook(tone) or nil
    local top = px(24) + t_head.h + px(14)
    local area_h = bar_y - px(20) - top
    local picks = st.picks
    local max_n = (w / h) < 1.9 and 2 or 3
    local n = min(#picks, max_n)
    local files = {}
    if n == 0 or area_h < px(60) then
        local line
        if st.total == 0 then
            line = T("Add your club's books to \xE2\x80\x9C") .. D.collectionLabel(st.coll) .. "\xE2\x80\x9D"
        elseif n == 0 then
            line = T("Choose ") .. month .. T("'s books in Module settings")
        end
        if line and area_h >= px(30) then
            c:label(line, fpx(24), w / 2, top + area_h / 2, { anchor = "c", valign = "mid", color = tone.muted, max_w = bwid })
        end
    else
        local gap = px(30)
        local col_w = floor((bwid - (n - 1) * gap) / n)
        for i = 1, n do
            local b = picks[i]
            local x = pad + (i - 1) * (col_w + gap)
            local cover_h = floor(area_h)
            local cover_w = round(cover_h * 2 / 3)
            if cover_w > col_w * 0.38 then
                cover_w = round(col_w * 0.38)
                cover_h = round(cover_w * 1.5)
            end
            local cy = top + floor((area_h - cover_h) / 2)
            if CY then
                CY.cover(c, b.fp, x, cy, cover_w, cover_h, { title = b.title, color = b.finished and tone.accent or tone.accent2 })
            elseif AC then
                AC.frameCover(c, b.fp, x, cy, cover_w, cover_h, { title = b.title })
            else
                c:cover(b.fp, x, cy, cover_w, cover_h, { title = b.title, edge = tone.muted })
            end
            if garden and b.finished then dragonflySticker(c, x, cy, cover_w, cover_h, px, gl) end
            local tx = x + cover_w + px(20)
            local tw = col_w - cover_w - px(20)
            -- bottom of the column: status over a small progress bar (or a stem)
            local mb_h = garden and max(px(20), min(px(44), floor(cover_h * 0.3)))
                or (A.packHas and A.packHas("bar")) and max(7, px(16)) or max(5, px(11))
            local status = b.finished and T("Finished") or (b.pct > 0 and string.format("%d%%", floor(b.pct * 100 + 0.5)) or T("Not started"))
            local t_status = c:text(status, fpx(22), { bold = true, max_w = tw,
                color = (b.finished and tone.accent) or (b.pct > 0 and tone.fg) or tone.muted })
            -- the words run the cover's height, so a short cover (a narrow
            -- card) has its title beside it rather than above it
            local mb_y = cy + cover_h - mb_h
            if garden then
                gardenStem(c, tx, mb_y, tw, mb_h, b.pct, b.finished, px, gl)
            elseif CY then
                mb_h = max(5, px(12))
                mb_y = cy + cover_h - mb_h
                CY.segbar(c, tx, mb_y, tw, mb_h, b.pct, max(8, floor(tw / px(24))), b.finished and tone.accent or tone.accent2, tone.track)
            elseif AC then
                mb_h = max(4, px(10))
                mb_y = cy + cover_h - mb_h
                AC.inkLine(c, tx, mb_y, tw, mb_h, b.pct, tone)
            elseif A.packBar and A.packBar(c, tx, mb_y, tw, mb_h, b.pct, tone, tone.accent) then
                -- a downloaded style's own bar
            else
                c:rrect(tx, mb_y, tw, mb_h, mb_h / 2, tone.track)
                if b.pct > 0 then
                    c:rrect(tx, mb_y, max(mb_h, round(tw * b.pct)), mb_h, mb_h / 2, tone.accent, tone.track)
                end
            end
            local st_y = mb_y - px(6) - t_status.h
            if CY and b.finished then
                -- "FINISHED" on a block of the accent
                local t_chip = c:text(status, fpx(19), { bold = true, caps = true })
                st_y = mb_y - px(7) - t_chip.h - floor(fpx(19) * 0.1)
                CY.chip(c, status, fpx(19), tx, st_y, tone.accent, tone.bg, { caps = true, max_w = tw })
            elseif AC and b.finished then
                -- stamped, like a library card
                local t_st = c:text(status, fpx(17), { serif = true, bold = true, caps = true })
                st_y = mb_y - px(10) - t_st.h - floor(fpx(17) * 0.2) - 4
                AC.stamp(c, status, fpx(17), tx, st_y, tone.accent)
            else
                c:put(t_status, tx, st_y)
            end
            -- top of the column: title, then author if there is room
            local room = st_y - px(4) - cy
            local t_title = c:textbox(b.title, fpx(n == 1 and 34 or 28), tw, 2, { bold = true, color = tone.fg })
            if t_title.h > room then t_title = c:textbox(b.title, fpx(n == 1 and 34 or 28), tw, 1, { bold = true, color = tone.fg }) end
            if t_title.h <= room then
                c:put(t_title, tx, cy - px(2))
                local t_author = b.author and c:text(b.author, fpx(21), { color = tone.muted, max_w = tw }) or nil
                if t_author and t_title.h + t_author.h <= room then c:put(t_author, tx, cy - px(2) + t_title.h) end
            end
            files[i] = b.fp or false
            c:region("pick:" .. i, x, top, col_w, area_h, px(4))
        end
    end
    if not env.sample then A.state[(env.name or "bookclub") .. "_files"] = files end
    return c
end

function P.bookclub.tap(env, region)
    if env.cfg("view", "month") == "year" then return P.bookclub.tapYear(env, region) end
    local i = region and tonumber(region:match("^pick:(%d+)$"))
    local kept = A.state[(env.name or "bookclub") .. "_files"]
    local fp = i and kept and kept[i]
    if fp then D.openBook(env.ctx, fp) end
end
function P.bookclub.keep(region) return region == "prev" or region == "next" end

-- ─── the Book club's year: every month's picks on one card ──────────────────
-- (in a function of its own: the file is at Lua's 200 locals)
;(function()
local CLUB_BACK = 5

local function viewYear(env) return (env.cfg("view", "month") == "year") end

-- taller in its year view, on a Dashboard page as on a home screen
P.bookclub.shape = function(name)
    if A.get(name .. "_view", "month") == "year" then return 0.6, 0.95 end
end
P.bookclub.weight = function(name)
    if A.get(name .. "_view", "month") == "year" then return 0.5 end
end

local function isPlan(env) return env.name == "tbr_year" end

local function clubYear(env)
    local start = (isPlan(env) and env.cfg("start", "this") == "next") and 1 or 0
    local off = A.clamp(floor(tonumber(A.state[(env.name or "bookclub") .. "_yoff"]) or start), -CLUB_BACK,
        A.clubAhead and A.clubAhead(env) or 0)
    local now = tonumber(os.date("%Y"))
    return now + off, off == 0
end

-- Each month of year y: { picks = { {fp, title, finished, pct} }, auto }
-- How many years ahead the whole year can go: next year, and further when
-- books are chosen for a later year already.
local function clubAhead(env)
    local now_y = tonumber(os.date("%Y"))
    local ahead = 1
    local all = env.cfg("picks", nil)
    for key, list in pairs(type(all) == "table" and all or {}) do
        local ky = tonumber(tostring(key):match("^(%d%d%d%d)%-"))
        if ky and type(list) == "table" and #list > 0 and ky - now_y > ahead then ahead = ky - now_y end
    end
    return math.min(ahead, 10)
end
A.clubAhead = clubAhead

local function yearPicks(env, y)
    local all = env.cfg("picks", nil)
    if type(all) ~= "table" then all = {} end
    local t = os.date("*t")
    local months, total, done = {}, 0, 0
    local st
    for m = 1, 12 do
        local key = string.format("%04d-%02d", y, m)
        local list = {}
        local auto = false
        local chosen = all[key]
        if type(chosen) == "table" and #chosen > 0 then
            for _, fp in ipairs(chosen) do
                local pct, status = D.progress(fp)
                pct = A.clamp(tonumber(pct) or 0, 0, 1)
                local info = D.info(fp)
                list[#list + 1] = { fp = fp, title = info and info.title or "?", finished = status == "finished",
                    pct = status == "finished" and 1 or pct }
            end
        elseif y == t.year and m == t.month and not isPlan(env) then
            -- this month with nothing ticked: what the month view shows
            st = st or P.bookclub.state(env)
            if st and st.auto then
                for _, b in ipairs(st.picks) do
                    list[#list + 1] = { fp = b.fp, title = b.title, finished = b.finished, pct = b.pct }
                end
                auto = #list > 0
            end
        end
        for _, b in ipairs(list) do
            total = total + 1
            if b.finished then done = done + 1 end
        end
        months[m] = { picks = list, auto = auto }
    end
    return months, total, done
end

local SAMPLE_TITLES = { { "Rebecca", true }, { "Piranesi", true }, { "Circe", true }, { "Beloved", true },
    { "Dracula", true }, { "Kindred", true }, { "The Hobbit", true }, { "Emma", false }, { "Dune", true },
    { "Mexican Gothic", true }, { "Frankenstein", false }, { "Jane Eyre", false } }

function P.bookclub.buildYear(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 1000, h / 600)
    if w / h < 1.25 then s = min(w / 700, h / 760) end
    local px, fpx = A.panelScaler(s, env.ts)
    local c = A.panelCard(env, s)
    local y, current = clubYear(env)
    local months, total, done
    local coll = not env.sample and (isPlan(env) and P.tbr.collection(env) or P.bookclub.collection(env)) or "bookclub"
    if env.sample then
        y, current = tonumber(os.date("%Y")), true
        months, total, done = {}, 0, 0
        local now_m = tonumber(os.date("%m"))
        for m = 1, 12 do
            local list = {}
            if m <= now_m then
                local t = SAMPLE_TITLES[m]
                list[1] = { title = t[1], finished = t[2] and m < now_m, pct = (m == now_m) and 0.46 or (t[2] and 1 or 0.3) }
                if m % 4 == 0 and m < now_m then list[2] = { title = SAMPLE_TITLES[13 - m][1], finished = true, pct = 1 } end
            end
            for _, b in ipairs(list) do total = total + 1; if b.finished then done = done + 1 end end
            months[m] = { picks = list }
        end
    elseif not coll and isPlan(env) then
        return A.panelEmpty(env, c, s, T("TBR year"), T("No collection yet"),
            T("Make a collection of the books you want to read, then choose it in Module settings."))
    elseif not coll then
        return A.panelEmpty(env, c, s, T("Book club"), T("No book club collection yet"),
            T("Make a collection called \xE2\x80\x9Cbookclub ") .. os.date("%Y") .. T("\xE2\x80\x9D and add your books to it."))
    else
        months, total, done = yearPicks(env, y)
    end
    local pad = px(22)
    local title = env.cfg("title", (env.name and A.panels[env.name] and A.panels[env.name].title) or T("Book club"))
    if title == "" then title = T("Book club") end
    local sq = tone.square

    -- header: "BOOK CLUB · 2026", the year's tally, the arrows
    local bsz = px(44)
    local hy = px(16)
    local function arrow(x, glyph, on, id)
        local col = on and tone.fg or tone.track
        c:frame(x, hy, bsz, bsz, sq and 0 or bsz / 2, max(2, px(3)), col, tone.bg)
        local t = c:text(glyph, fpx(24), { bold = true, color = col })
        c:put(t, x + bsz / 2, hy + bsz / 2, "c", "mid")
        if on then c:region(id, x, hy, bsz, bsz, px(8)) end
    end
    local now_y = tonumber(os.date("%Y"))
    arrow(w - pad - bsz, "\xE2\x80\xBA", y < now_y + clubAhead(env), "next")
    arrow(w - pad - 2 * bsz - px(12), "\xE2\x80\xB9", y > now_y - CLUB_BACK, "prev")
    local t_count = c:text(A.tr(T("%1 of %2 read"), done, total), fpx(22), { bold = true, color = tone.fg })
    local count_x = w - pad - 2 * bsz - px(12) - px(20)
    local t_head = c:text(title .. "  \xC2\xB7  " .. y, fpx(22), { bold = true, caps = true, color = tone.accent,
        max_w = count_x - t_count.w - px(20) - pad })
    c:put(t_head, pad, hy + bsz / 2, "l", "mid")
    if total > 0 then c:put(t_count, count_x, hy + bsz / 2, "r", "mid") end
    local top = hy + bsz + px(12)
    local bottom = h - px(16)

    -- the months as a grid: as many across (6, 4, 3 or 2) as gives the
    -- biggest covers for this card's shape and the busiest month's books
    local gx, gy = px(10), px(10)
    local lane = c:text("JAN", fpx(17), { bold = true }).h + px(9)
    local busiest = 1
    for m = 1, 12 do busiest = max(busiest, #(months[m] and months[m].picks or {})) end
    busiest = min(busiest, 2)
    local cols, rows, cw, ch
    local best = -1
    for _, try in ipairs{ 6, 4, 3, 2 } do
        local r = 12 / try
        local tw = (w - 2 * pad - (try - 1) * gx) / try
        local th = (bottom - top - (r - 1) * gy) / r
        local bh = th - lane - px(12)
        local bw = min(bh * 2 / 3, (tw - px(12) - (busiest - 1) * px(5)) / busiest)
        if bw > best then best, cols, rows, cw, ch = bw, try, r, tw, th end
    end
    local t = os.date("*t")
    local files = {}
    for m = 1, 12 do
        local ci, ri = (m - 1) % cols, floor((m - 1) / cols)
        local x = pad + round(ci * (cw + gx))
        local yy = top + round(ri * (ch + gy))
        local mo = months[m]
        local this = current and m == t.month
        local past = y < now_y or (current and m < t.month)
        -- the cell: a soft panel, this month's framed in the accent
        if this then
            c:frame(x, yy, floor(cw), floor(ch), sq and 0 or px(14), max(2, px(3)), tone.accent, tone.soft or tone.track)
        else
            c:rrect(x, yy, floor(cw), floor(ch), sq and 0 or px(14), tone.soft or tone.track, tone.bg)
        end
        local t_m = c:text(shortMonth(m), fpx(17), { bold = true, caps = true,
            color = this and tone.accent or ((past or #mo.picks > 0) and tone.fg or tone.muted) })
        c:put(t_m, x + px(10), yy + px(5))
        -- read this month: a tick beside the name when every pick is done
        local all_done = #mo.picks > 0
        for _, b in ipairs(mo.picks) do if not b.finished then all_done = false end end
        if all_done then
            local t_ok = c:text("\xE2\x9C\x93", fpx(17), { bold = true, color = tone.accent })
            c:put(t_ok, x + cw - px(10), yy + px(5), "r")
        end
        -- the covers, side by side, overlapping when there are several
        local area_y = yy + px(5) + t_m.h + px(4)
        local area_h = yy + ch - px(4) - area_y
        local n = #mo.picks
        if n == 0 then
            -- an empty slot: a book-shaped outline, a dash for a month gone by
            local sh = max(px(20), area_h - px(4))
            local sw = min(round(sh * 2 / 3), floor(cw - px(24)))
            sh = round(sw * 1.5)
            if sh > area_h then sh = area_h; sw = round(sh * 2 / 3) end
            local sx = x + floor((cw - sw) / 2)
            if past then
                local t_d = c:text("\xE2\x80\x94", fpx(24), { bold = true, color = tone.track })
                c:put(t_d, x + cw / 2, area_y + area_h / 2, "c", "mid")
            else
                c:frame(sx, area_y + floor((area_h - sh) / 2), sw, sh, sq and 0 or px(6), max(1, px(2)), tone.track, tone.soft or tone.bg)
            end
        else
            local bh = area_h - max(4, px(8))
            local bw = round(bh * 2 / 3)
            local maxw = cw - px(12)
            local step = bw + px(5)
            if n > 1 and bw + (n - 1) * step > maxw then
                -- side by side and a little smaller, if that keeps them
                -- nearly full size; otherwise full size, overlapping
                local fit = floor((maxw - (n - 1) * px(5)) / n)
                if fit >= bw * 0.7 then
                    bw = fit; bh = round(bw * 1.5); step = bw + px(5)
                else
                    step = max(floor(bw * 0.3), floor((maxw - bw) / (n - 1)))
                end
            end
            if bw > maxw then bw = floor(maxw); bh = round(bw * 1.5) end
            local span = bw + (n - 1) * step
            local sx = x + floor((cw - span) / 2)
            local top_y = area_y + floor((area_h - max(4, px(8)) - bh) / 2)
            for i, b in ipairs(mo.picks) do
                local bx = sx + (i - 1) * step
                local by = top_y
                c:cover(b.fp, bx, by, bw, bh, { title = b.title, edge = tone.muted })
                -- progress under the cover: full and in the accent when read
                local lh = max(3, px(6))
                local ly = by + bh + max(1, px(3))
                if b.finished then
                    c:rect(bx, ly, bw, lh, tone.accent)
                    -- a ticked badge on the cover's corner
                    local r = max(px(11), floor(bw * 0.16))
                    local cx, cy = bx + bw - r + floor(r * 0.25), by + bh - r + floor(r * 0.25)
                    c:disc(cx, cy, r, tone.accent, tone.bg)
                    local t_ck = c:text("\xE2\x9C\x93", max(minFont and A.minFont() or 9, floor(r * 1.25)), { bold = true, color = tone.btn_fg or tone.bg })
                    c:put(t_ck, cx, cy, "c", "mid")
                elseif (b.pct or 0) > 0 then
                    c:rect(bx, ly, bw, lh, tone.track)
                    c:rect(bx, ly, max(lh, round(bw * b.pct)), lh, tone.fg)
                end
            end
        end
        c:region("month:" .. m, x, yy, floor(cw), floor(ch))
    end
    if not env.sample then A.state[(env.name or "bookclub") .. "_year"] = { y = y, months = months } end
    return c
end

-- A month of the year view tapped: its books (to open), and choosing them
function P.bookclub.tapYear(env, region)
    local name = env.name or "bookclub"
    if region == "prev" or region == "next" then
        local key = name .. "_yoff"
        local off = (clubYear(env) - tonumber(os.date("%Y"))) + (region == "prev" and -1 or 1)
        A.state[key] = A.clamp(off, -CLUB_BACK, A.clubAhead(env))
        A.epoch = (A.epoch or 0) + 1
        return
    end
    local m = region and tonumber(region:match("^month:(%d+)$"))
    local kept = A.state[name .. "_year"]
    if not (m and kept) then return end
    local t = os.date("*t")
    local offset = (kept.y - t.year) * 12 + (m - t.month)
    local picks = kept.months[m] and kept.months[m].picks or {}
    local when = os.time{ year = kept.y, month = m, day = 15, hour = 12 }
    local S = A.S
    if #picks == 0 then return A.clubPicks(env.ctx, env, function() end, offset) end
    -- the month's books as cards, like a day of the cover calendar: cover,
    -- title, author, status and progress; arrows go through them
    local view = A.dayView and A.dayView()
    if not view then return A.clubPicks(env.ctx, env, function() end, offset) end
    local key = string.format("%04d-%02d", kept.y, m)
    local entries = {}
    for k, b in ipairs(picks) do
        local info = b.fp and D.info(b.fp) or {}
        local _, _, pages = D.progress(b.fp)
        entries[k] = { fp = b.fp, title = b.title or info.title, author = info.author,
            pct = b.finished and 1 or (b.pct or 0), finished = b.finished, pages = tonumber(pages) }
    end
    -- the month card (and the home screen under it) drawn again with the new picks
    local function refreshCard()
        A.epoch = (A.epoch or 0) + 1
        D.gen = (D.gen or 0) + 1
        if D.invalidate then pcall(D.invalidate) end
        if A.host and A.host.repaint then pcall(A.host.repaint, env.ctx)
        elseif env.refresh then pcall(env.refresh) end
    end
    view(env.ctx, key, entries, {
        header = A.date("%B", when) .. " " .. kept.y,
        cells = function(e)
            local first
            if e.finished then
                -- when it was finished (its status already says Finished)
                local d = e.fp and D.finishedOn(e.fp)
                local fy, fm, fd
                if type(d) == "string" then fy, fm, fd = d:match("^(%d+)-(%d+)-(%d+)") end
                if type(d) == "number" then local tt = os.date("*t", d); fy, fm, fd = tt.year, tt.month, tt.day end
                if fy then
                    local ft = os.time{ year = tonumber(fy), month = tonumber(fm), day = tonumber(fd), hour = 12 }
                    first = { A.date("%b", ft) .. " " .. tonumber(fd), T("Finished") }
                else
                    first = { "100%", T("Read so far") }
                end
            else
                first = { (e.pct or 0) > 0 and (floor(e.pct * 100 + 0.5) .. "%") or "0%", T("Read so far") }
            end
            local cells = { first }
            if e.pages and e.pages > 0 then cells[#cells + 1] = { A.thousands(e.pages), T("Pages") } end
            return cells
        end,
        actions = {
            { T("Remove"), danger = true, function(e, v)
                local all = env.cfg("picks", nil)
                local copy = {}
                for k, l in pairs(type(all) == "table" and all or {}) do copy[k] = l end
                local list = {}
                for _, fp in ipairs(type(copy[key]) == "table" and copy[key] or {}) do
                    if fp ~= e.fp then list[#list + 1] = fp end
                end
                copy[key] = (#list > 0) and list or nil
                env.setcfg("picks", copy)
                refreshCard()
                -- the next book of the month, or close when none is left
                table.remove(v.list, v.i)
                if #v.list == 0 then return v:close() end
                v.i = math.min(v.i, #v.list)
                v.grid = v.grid and #v.list > 1
                v:redraw()
            end },
            { T("Choose books"), function(_, v)
                v:close()
                A.clubPicks(env.ctx, env, function() end, offset)
            end },
        },
    })
end

-- ─── TBR year: the books you mean to read, laid out month by month ─────────
-- The Book club's year grid, with its own collection and its own months.
P.tbr_year = {
    does = T("shows a month's books, or lets you choose them"),
    title = T("TBR year"), tone = "paper", ratio = 0.6, ratio_narrow = 0.95,
    summary = T("The books you want to read, laid out month by month, this year and next. Works offline."),
}
P.tbr_year.weight = function() return 0.5 end
-- the collection's books, to choose from: not yet read first
P.tbr_year.books = function(env)
    local coll = P.tbr.collection(env)
    local out, read = {}, {}
    for _, fp in ipairs(coll and D.collection(coll) or {}) do
        local pct, status = D.progress(fp)
        local info = D.info(fp)
        local b = { fp = fp, title = info and info.title or "?", finished = status == "finished",
            pct = A.clamp(tonumber(pct) or 0, 0, 1) }
        if b.finished then read[#read + 1] = b else out[#out + 1] = b end
    end
    for _, b in ipairs(read) do out[#out + 1] = b end
    return out, coll
end
P.tbr_year.build = function(env) return P.bookclub.buildYear(env) end
P.tbr_year.tap = function(env, region) return P.bookclub.tapYear(env, region) end
P.tbr_year.keep = function(region) return region == "prev" or region == "next" end
end)()

-- ════════════════════════════════════════════════════════════════════════════
-- Week rings: a pair of rings for each day of the week, and daily averages
-- ════════════════════════════════════════════════════════════════════════════

P.week_rings = {
    does = T("opens the reading calendar"),
    title = T("Week rings"), tone = "plum", ratio = 0.61, ratio_narrow = 0.61,
    summary = T("Pages and minutes rings for each day this week, with daily averages. Needs the statistics plugin."),
}

function P.week_rings.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 335)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local st = statsFor(env)
    if st == false then
        return emptyState(env, c, s, T("This week"), T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(28)
    local cols = tone.series
    if hearts() then cols = { heartColors(tone) } end
    -- the same daily goals as the Activity rings card
    local page_goal = max(1, tonumber(A.get("activity_page_goal", 30)) or 30)
    local min_goal = D.dailyMinutesGoal()
    local week = st and st.week or {}

    local t_head = c:label(T("This week"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
    if st then
        local total = A.plural(st.week_pages, "page", "pages") .. "  \xC2\xB7  " .. A.fmtMinutes(st.week_secs / 60)
        local t_total = c:text(total, fpx(21), { bold = true, color = tone.muted })
        if pad + t_head.w + px(20) + t_total.w > w - pad then
            t_total = c:text(A.plural(st.week_pages, "page", "pages"), fpx(21), { bold = true, color = tone.muted })
        end
        if pad + t_head.w + px(20) + t_total.w <= w - pad then
            c:put(t_total, w - pad, px(22) + t_head.base, "r", "base")
        end
    end

    -- averages along the bottom, over the days of the week so far
    local elapsed = 0
    for i = 1, 7 do if week[i] and not week[i].future then elapsed = elapsed + 1 end end
    elapsed = max(1, elapsed)
    local avg_pages = st and floor(st.week_pages / elapsed + 0.5) or nil
    local avg_mins = st and (st.week_secs / 60 / elapsed) or nil
    local half = floor((w - 2 * pad) / 2)
    local t_v1 = c:text(avg_pages and A.plural(avg_pages, "page", "pages") or "\xE2\x80\xA6", fpx(27),
        { bold = true, color = cols[1], max_w = half - px(8) })
    local t_v2 = c:text(avg_mins and A.fmtMinutes(avg_mins) or "\xE2\x80\xA6", fpx(27),
        { bold = true, color = cols[2], max_w = half - px(8) })
    local t_c1 = c:text(T("a day on average"), fpx(18), { bold = true, color = tone.muted, max_w = half - px(8) })
    local t_c2 = c:text(T("a day on average"), fpx(18), { bold = true, color = tone.muted, max_w = half - px(8) })
    local tighten = round(t_v1.h * 0.12)
    local stats_y = h - px(18) - (t_v1.h + t_c1.h - tighten)
    c:put(t_v1, pad, stats_y)
    c:put(t_c1, pad, stats_y + t_v1.h - tighten)
    c:put(t_v2, pad + half + px(8), stats_y)
    c:put(t_c2, pad + half + px(8), stats_y + t_v1.h - tighten)

    -- day letters, then one pair of rings under each
    local t_l = c:text("M", fpx(20), { bold = true })
    local letters_y = px(22) + t_head.h + px(10)
    local rings_top = letters_y + t_l.h + px(8)
    local ring_area = stats_y - px(12) - rings_top
    local col_w = (w - 2 * pad) / 7
    local d = min(floor(col_w * 0.9), floor(ring_area))
    if d >= 10 then
        local R = d / 2
        local t = max(2, round(R * 0.27))
        local gap = max(1, round(R * 0.08))
        local cy = rings_top + ring_area / 2
        local ws = D.weekStart()
        for i = 1, 7 do
            local day = week[i] or { pages = 0, secs = 0, wday = ((ws + i - 2) % 7) + 1, future = true }
            local cx = pad + (i - 0.5) * col_w
            c:label(DAY_LETTERS[day.wday] or "", fpx(20), cx, letters_y,
                { anchor = "c", bold = true, color = day.today and tone.accent or tone.label })
            local fp = day.future and 0 or day.pages / page_goal
            local fm = day.future and 0 or (day.secs / 60) / min_goal
            if A.packHas and A.packHas("day") and A.packCall("day", c, cx, cy, d, fp, fm, tone,
                    { future = day.future, today = day.today, past = not day.future and not day.today }) then
                -- a downloaded style's own day (stylepacks.lua)
            elseif hearts() then
                dayHeart(c, cx, cy, d, tone, fp, fm, { future = day.future, past = not day.future and not day.today })
            else
                -- segments: a day that's over and missed its goals is red
                local c1, c2 = cols[1], cols[2]
                if segs() and not day.future and not day.today and heartBroken(fp, fm) then c1, c2 = tone.alert, tone.alert end
                -- a ring with nothing in it is all track: no start dot
                ringOf(c, cx, cy, R, t, fp, tone.track, fp > 0 and c1 or tone.track)
                ringOf(c, cx, cy, R - t - gap, t, fm, tone.track, fm > 0 and c2 or tone.track)
                local hole = R - 2 * t - 2 * gap
                if fp >= 1 and fm >= 1 and hole >= 2 then
                    -- both goals met: fill the middle
                    c:disc(cx, cy, max(1.5, hole * 0.7), cols[3])
                end
            end
        end
    end
    return c
end

function P.week_rings.tap(env)
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Month rings: the same two rings for every day of this month, as a calendar
-- ════════════════════════════════════════════════════════════════════════════

P.month_rings = {
    does = T("opens the reading calendar"),
    title = T("Month rings"), tone = "plum", ratio = 0.82, ratio_narrow = 0.9,
    summary = T("Pages and minutes rings for each day this month, laid out as a calendar. Needs the statistics plugin."),
}

function P.month_rings.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 450)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local st = statsFor(env)
    local now = os.date("*t")
    -- the month shown: this one, or one stepped back to on the Monthly page
    local year, month, current = A.viewMonth()
    if env.sample then year, month, current = now.year, now.month, true end
    local month_name = A.monthTitle(year, month)
    if st == false then
        return emptyState(env, c, s, month_name, T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(28)
    local cols = tone.series
    if hearts() then cols = { heartColors(tone) } end
    -- the same daily goals as the Activity and Week rings cards
    local page_goal = max(1, tonumber(A.get("activity_page_goal", 30)) or 30)
    local min_goal = D.dailyMinutesGoal()

    -- the month, day by day; a past month has every day behind it
    local today = current and now.day or 99
    local n_days = tonumber(os.date("%d", os.time{ year = year, month = month + 1, day = 0, hour = 12 })) or 30
    local first_wday = tonumber(os.date("%w", os.time{ year = year, month = month, day = 1, hour = 12 })) + 1
    local ws = D.weekStart()
    local offset = (first_wday - ws) % 7
    local n_rows = ceil((offset + n_days) / 7)
    local days = st and st.days or {}
    local function dayRec(d)
        if env.sample then
            -- a believable month for the picker's preview
            if d > today then return { pages = 0, secs = 0 } end
            local v = (d * 37) % 11
            return { pages = v * 7, secs = v * 380 }
        end
        return days[string.format("%04d-%02d-%02d", year, month, d)] or { pages = 0, secs = 0 }
    end
    local sum_pages, sum_secs = 0, 0
    for d = 1, min(today, n_days) do
        local rec = dayRec(d)
        sum_pages, sum_secs = sum_pages + (rec.pages or 0), sum_secs + (rec.secs or 0)
    end

    local t_head = c:label(month_name, fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
    -- Top right: the averages per day over the month so far, each in the
    -- colour of its ring ("86 pages  1 h 35 m  a day"). Shortened, then
    -- dropped, when the card is too narrow for them beside the month.
    local elapsed = max(1, min(today, n_days))
    do
        local dots = "\xE2\x80\xA6"
        local v_pages = st and A.plural(floor(sum_pages / elapsed + 0.5), "page", "pages") or dots
        local v_time = st and A.fmtMinutes(sum_secs / 60 / elapsed) or dots
        local f_v = fpx(23)
        local function try(parts)
            local items, width = {}, 0
            for i, p in ipairs(parts) do
                local t = c:text(p[1], p[3] or f_v, { bold = true, color = p[2] })
                items[i] = t
                width = width + t.w + (i > 1 and px(14) or 0)
            end
            if pad + t_head.w + px(20) + width > w - pad then return false end
            local x = w - pad - width
            for i, t in ipairs(items) do
                if i > 1 then x = x + px(14) end
                c:put(t, x, px(22) + t_head.base, "l", "base")
                x = x + t.w
            end
            return true
        end
        local _ = try({ { v_pages, cols[1] }, { v_time, cols[2] }, { T("a day"), tone.muted, fpx(19) } })
            or try({ { v_pages, cols[1] }, { v_time, cols[2] } })
            or try({ { v_pages, cols[1] } })
    end
    local stats_y = h - px(12)

    -- weekday letters, then one row of rings per week
    local t_l = c:text("M", fpx(19), { bold = true })
    local letters_y = px(22) + t_head.h + px(8)
    local grid_top = letters_y + t_l.h + px(6)
    local grid_h = stats_y - grid_top
    local col_w = (w - 2 * pad) / 7
    local row_h = grid_h / n_rows
    local today_col = current and (((offset + today - 1) % 7) + 1) or 0
    for i = 1, 7 do
        local wday = ((ws + i - 2) % 7) + 1
        local is_today = (i == today_col)
        c:label(DAY_LETTERS[wday] or "", fpx(19), pad + (i - 0.5) * col_w, letters_y,
            { anchor = "c", bold = true, color = is_today and tone.accent or tone.label })
    end
    -- as big as the cell allows, leaving a little air (and room for the
    -- short bar under today)
    local d_ring = min(floor(col_w * 0.9), floor(row_h * 0.86))
    if d_ring >= 8 then
        local R = d_ring / 2
        local two = R >= 13            -- room for both rings; below that, pages only
        local t = two and max(2, round(R * 0.27)) or max(2, round(R * 0.38))
        local gap = max(1, round(R * 0.08))
        for d = 1, n_days do
            local slot = offset + d - 1
            local cx = pad + ((slot % 7) + 0.5) * col_w
            local cy = grid_top + (floor(slot / 7) + 0.5) * row_h
            local rec = dayRec(d)
            local future = d > today
            local fp = future and 0 or (rec.pages or 0) / page_goal
            local fm = future and 0 or ((rec.secs or 0) / 60) / min_goal
            if A.packHas and A.packHas("day") and A.packCall("day", c, cx, cy, d_ring, fp, fm, tone,
                    { future = future, today = current and d == today, past = d < today, small = not two }) then
                -- a downloaded style's own day (stylepacks.lua)
            elseif hearts() then
                dayHeart(c, cx, cy, d_ring, tone, fp, fm, { future = future, past = d < today, single = not two })
            else
                local c1, c2 = cols[1], cols[2]
                if segs() and not future and d < today and heartBroken(fp, fm) then c1, c2 = tone.alert, tone.alert end
                -- a ring with nothing in it is all track: no start dot
                ringOf(c, cx, cy, R, t, fp, tone.track, fp > 0 and c1 or tone.track)
                if two then
                    ringOf(c, cx, cy, R - t - gap, t, fm, tone.track, fm > 0 and c2 or tone.track)
                    local hole = R - 2 * t - 2 * gap
                    if fp >= 1 and fm >= 1 and hole >= 2 then c:disc(cx, cy, max(1.5, hole * 0.7), cols[3]) end
                elseif fm >= 1 and R - t >= 3 then
                    -- one ring only: the minutes goal shows as a filled middle
                    c:disc(cx, cy, max(1.5, (R - t) * 0.6), cols[2])
                end
            end
            if current and d == today then
                -- today: a short bar under its rings
                local bar_w, bar_h = max(4, round(R * 0.9)), max(2, round(R * 0.14))
                local by = cy + R + max(1, round((row_h - d_ring) * 0.2))
                if by + bar_h <= grid_top + grid_h + px(8) then
                    c:rrect(cx - bar_w / 2, by, bar_w, bar_h, bar_h / 2, tone.fg)
                end
            end
        end
    end
    return c
end

function P.month_rings.tap(env)
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Year chart: books finished and pages read, month by month, as two lines
-- ════════════════════════════════════════════════════════════════════════════

P.year_chart = {
    does = T("lists a month's books"),
    title = T("Books and pages"), tone = "ink", ratio = 0.4, ratio_narrow = 0.62,
    summary = T("Books finished and pages read each month this year, as two lines. Tap a month for its books."),
}

local MONTH_LETTERS = {}
for month = 1, 12 do MONTH_LETTERS[month] = monthLetter(month) end

-- A step for an axis with four divisions that reaches `top`: 1, 2, 2.5 or 5
-- times a power of ten.
local function niceStep(top)
    if not (top and top > 0) then return 1 end
    local raw = top / 4
    local mag = 10 ^ floor(math.log10(raw))
    for _, k in ipairs{ 1, 2, 2.5, 5, 10 } do
        if k * mag >= raw then return k * mag end
    end
    return 10 * mag
end

-- Points along a smooth curve through (xs[i], ys[i]) that never swings past
-- its neighbouring values (monotone cubic, Fritsch-Carlson), so a month with
-- nothing in it stays on the axis instead of dipping below it.
local function smoothPoints(xs, ys, steps)
    local n = #xs
    local out = {}
    if n == 0 then return out end
    if n == 1 then return { xs[1], ys[1], xs[1], ys[1] } end
    local d, m = {}, {}
    for i = 1, n - 1 do d[i] = (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]) end
    m[1], m[n] = d[1], d[n - 1]
    for i = 2, n - 1 do
        if d[i - 1] * d[i] <= 0 then m[i] = 0 else m[i] = (d[i - 1] + d[i]) / 2 end
    end
    for i = 1, n - 1 do
        if d[i] == 0 then
            m[i], m[i + 1] = 0, 0
        else
            local a, b = m[i] / d[i], m[i + 1] / d[i]
            local q = a * a + b * b
            if q > 9 then
                local t = 3 / math.sqrt(q)
                m[i], m[i + 1] = t * a * d[i], t * b * d[i]
            end
        end
    end
    for i = 1, n - 1 do
        local x0, x1, y0, y1 = xs[i], xs[i + 1], ys[i], ys[i + 1]
        local hx = x1 - x0
        for k = (i == 1) and 0 or 1, steps do
            local t = k / steps
            local t2, t3 = t * t, t * t * t
            local y = (2 * t3 - 3 * t2 + 1) * y0 + (t3 - 2 * t2 + t) * hx * m[i]
                + (-2 * t3 + 3 * t2) * y1 + (t3 - t2) * hx * m[i + 1]
            out[#out + 1] = x0 + t * hx
            out[#out + 1] = y
        end
    end
    return out
end

local SAMPLE_BOOKS = { 0, 0, 0, 0, 2, 5, 9, 5, 10, 3, 0, 0 }
local SAMPLE_PAGES = { 0, 0, 0, 0, 820, 2340, 3760, 3300, 3180, 1420, 0, 0 }

function P.year_chart.build(env)
    local w, h, tone = env.w, env.h, env.tone
    -- sized like the other cards: by width, unless the card is short
    local s = min(w / 900, h / 330)
    if w < 760 then s = min(w / 600, h / 380) end
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local cols = tone.series
    local Screen = A.screen()
    if not (Screen.isColorEnabled and Screen:isColorEnabled()) then
        -- in greys the two accents look alike: ink for books, a light grey for pages
        cols = { tone.fg, A.mix(tone.bg, tone.fg, 0.45) }
    end
    local vy, current = A.viewYear()
    local cur = monthsSoFar()
    local mode = env.cfg("pages", "read")

    -- the figures, month by month
    local books, pages = {}, {}
    local have_pages = true
    if env.sample then
        for m = 1, 12 do books[m], pages[m] = SAMPLE_BOOKS[m], SAMPLE_PAGES[m] end
        cur = 10
    else
        local yr = D.yearOf(env.refresh, vy)
        for m = 1, 12 do
            local list = yr and yr.months and yr.months[m] or {}
            books[m] = #list
            local p = 0
            for _, it in ipairs(list) do p = p + (tonumber(it.pages) or 0) end
            pages[m] = p
        end
        if mode == "read" then
            local st = statsFor(env)
            if st and st.month_pages then
                if current then
                    for m = 1, 12 do pages[m] = st.month_pages[m] or 0 end
                else
                    pages = D.yearMonths(st, vy)
                end
            else
                have_pages = false
            end
        end
    end
    local total_b, total_p, max_b, max_p = 0, 0, 0, 0
    for m = 1, cur do
        total_b, total_p = total_b + books[m], total_p + pages[m]
        max_b, max_p = max(max_b, books[m]), max(max_p, pages[m])
    end

    local pad = px(28)
    -- header: what it is on the left, the year's totals as a legend on the right
    local t_head = c:label(T("Books and pages"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
    local dot_r = max(3, px(7))
    local function legend(parts)
        local items, width = {}, 0
        for _, part in ipairs(parts) do
            local t = c:text(part[1], fpx(21), { bold = true, color = tone.fg })
            items[#items + 1] = { t = t, col = part[2] }
            width = width + 2 * dot_r + px(8) + t.w
        end
        return items, width + px(18) * (#items - 1)
    end
    local parts = { { A.plural(total_b, "book", "books"), cols[1] } }
    if have_pages then parts[2] = { A.thousands(total_p) .. T(" pages"), cols[2] } end
    local items, lw_total = legend(parts)
    if pad + t_head.w + px(24) + lw_total > w - pad then
        -- too long beside the title: numbers only
        parts = { { tostring(total_b), cols[1] } }
        if have_pages then parts[2] = { A.thousands(total_p), cols[2] } end
        items, lw_total = legend(parts)
    end
    if pad + t_head.w + px(24) + lw_total <= w - pad then
        local x = w - pad - lw_total
        local base = px(22) + t_head.base
        for _, it in ipairs(items) do
            c:disc(x + dot_r, base - it.t.base * 0.36, dot_r, it.col)
            x = x + 2 * dot_r + px(8)
            c:put(it.t, x, base, "l", "base")
            x = x + it.t.w + px(18)
        end
    end

    -- the axes: four divisions, both scales on the same grid lines
    local step_b = max(1, ceil(max_b / 4))
    local top_b = 4 * step_b
    local step_p = niceStep(max(max_p, 400))
    local top_p = 4 * step_p
    local f_axis = fpx(18)
    local left, right = {}, {}
    local wl, wr = 0, 0
    for i = 0, 4 do
        left[i] = c:text(tostring(i * step_b), f_axis, { bold = true, color = tone.label })
        wl = max(wl, left[i].w)
        if have_pages then
            local v = i * step_p
            local label = v >= 10000 and (A.thousands(v / 1000) .. "k") or A.thousands(v)
            right[i] = c:text(label, f_axis, { bold = true, color = tone.label })
            wr = max(wr, right[i].w)
        end
    end
    local t_m = c:text("M", fpx(19), { bold = true })
    local plot_top = px(22) + t_head.h + px(18) + floor(left[0].h / 2)
    local plot_bottom = h - px(16) - t_m.h - px(8)
    local x0 = pad + wl + px(12)
    local x1 = w - pad - (have_pages and (wr + px(12)) or px(6))
    if plot_bottom - plot_top < px(30) or x1 - x0 < 12 * 6 then return c end
    local ph = plot_bottom - plot_top
    local grid_w = max(1, px(2))
    for i = 0, 4 do
        local y = plot_bottom - ph * i / 4
        c:rect(x0, floor(y + 0.5) - floor(grid_w / 2), x1 - x0, grid_w, i == 0 and A.mix(tone.track, tone.fg, 0.35) or tone.track)
        c:put(left[i], x0 - px(12), y, "r", "mid")
        if right[i] then c:put(right[i], x1 + px(12), y, "l", "mid") end
    end

    -- months along the bottom: short names when they fit, else initials
    local xs = {}
    for m = 1, 12 do xs[m] = x0 + (x1 - x0) * (m - 1) / 11 end
    local col_w = (x1 - x0) / 11
    local names, widest = {}, 0
    for m = 1, 12 do
        names[m] = A.date("%b", os.time{ year = vy, month = m, day = 1, hour = 12 })
        local t = c:text(names[m], fpx(19), { bold = true })
        widest = max(widest, t.w)
    end
    if widest > col_w * 0.92 then names = MONTH_LETTERS end
    for m = 1, 12 do
        local is_cur = (m == cur) and current
        c:label(names[m], fpx(19), xs[m], plot_bottom + px(8),
            { anchor = "c", bold = true, color = is_cur and tone.fg or tone.label })
        -- tapping a month lists the books finished in it
        local rx = (m == 1) and x0 - col_w / 2 or xs[m] - col_w / 2
        c:region("month:" .. m, rx, plot_top, col_w, plot_bottom - plot_top + px(8) + t_m.h)
    end

    -- the two lines, up to this month; pages underneath, books on top
    local lw = max(2, round(4.5 * s))
    local dot = max(2.5, 6 * s)
    local cozy = cozyOn()
    local CY = not cozy and neonOn()
    local ACl = not cozy and not CY and candlesOn()
    local function curve(values, top)
        local ys = {}
        local xs_c = {}
        for m = 1, cur do
            xs_c[m] = xs[m]
            ys[m] = plot_bottom - ph * min(1, values[m] / top)
        end
        if CY or ACl then
            -- straight lines from point to point
            local pts = {}
            for m = 1, cur do pts[#pts + 1] = xs_c[m]; pts[#pts + 1] = ys[m] end
            return xs_c, ys, pts
        end
        return xs_c, ys, smoothPoints(xs_c, ys, 16)
    end
    local pxs, pys, ppts
    if have_pages then pxs, pys, ppts = curve(pages, top_p) end
    local bxs, bys, bpts = curve(books, top_b)
    if cozy then
        -- soft hills under the lines, pages behind books
        if ppts then hill(c, ppts, floor(plot_bottom), A.mix(tone.bg, cols[2], tone.dark and 0.3 or 0.16)) end
        hill(c, bpts, floor(plot_bottom), A.mix(tone.bg, cols[1], tone.dark and 0.3 or 0.16))
    elseif ACl then
        -- engraved hatching under each line, the pages' one way, the books' the other
        if ppts then ACl.hatch(c, ppts, floor(plot_bottom), cols[2], 1) end
        ACl.hatch(c, bpts, floor(plot_bottom), cols[1], -1)
    end
    if not (cozy or CY or ACl) and A.packHas and A.packHas("line") then
        -- a downloaded style's own lines (stylepacks.lua)
        local okp = (not ppts) or A.packCall("line", c, ppts, pxs, pys, cur, lw, cols[2], tone, { series = 2 })
        local okb = A.packCall("line", c, bpts, bxs, bys, cur, lw, cols[1], tone, { series = 1 })
        if okp and okb then return c end
    end
    if ppts then c:polyline(ppts, lw, cols[2]) end
    c:polyline(bpts, lw, cols[1])
    if cozy then
        local hs = max(px(12), dot * 3.2)
        local gl = gardenLook(tone)
        if pxs then for m = 1, cur - 1 do pointHeart(c, pxs[m], pys[m], hs, cols[2], px) end end
        for m = 1, cur - 1 do pointHeart(c, bxs[m], bys[m], hs, cols[1], px) end
        -- the latest month: a heart for pages, a flower for books
        if pxs then pointHeart(c, pxs[cur], pys[cur], hs * 1.2, cols[2], px) end
        c:sprite(bxs[cur], bys[cur], hs * 1.9, 0, bloomParts(gl), { lw = max(1, px(2)) })
    elseif CY then
        local r = dot * 1.6
        if pxs then for m = 1, cur do CY.diamond(c, pxs[m], pys[m], r, cols[2]) end end
        for m = 1, cur do CY.diamond(c, bxs[m], bys[m], r, cols[1]) end
    elseif ACl then
        -- ink blots on the points, and a wax seal on the latest
        local r = dot * 1.25
        if pxs then for m = 1, cur - 1 do c:disc(pxs[m], pys[m], r, cols[2]) end end
        for m = 1, cur - 1 do c:disc(bxs[m], bys[m], r, cols[1]) end
        if pxs then ACl.seal(c, pxs[cur], pys[cur], r * 2.1, cols[2]) end
        ACl.seal(c, bxs[cur], bys[cur], r * 2.1, cols[1])
    else
        if pxs then for m = 1, cur do c:disc(pxs[m], pys[m], dot, cols[2]) end end
        for m = 1, cur do c:disc(bxs[m], bys[m], dot, cols[1]) end
    end
    return c
end

function P.year_chart.tap(env, region)
    local m = region and tonumber(region:match("^month:(%d+)$"))
    if not m then return end
    return A.listFinished(env, tonumber(os.date("%Y")), m)
end

-- A dialog listing the books finished in month m of year y; tap one for its details.
function A.listFinished(env, y, m)
    local list = D.finishedIn(nil, y, m) or {}
    local month_name = A.monthTitle(y, m)
    local S = A.S
    S.open(env.ctx, T("Finished in ") .. month_name, function(api)
        local rows = {}
        if #list == 0 then rows[1] = S.header(T("No books finished in ") .. month_name) end
        for _, it in ipairs(list) do
            local label = A.safe(it.title or it.fp:match("([^/]+)$") or "?")
            if it.author and it.author ~= "" then label = label .. "  \xC2\xB7  " .. A.safe(it.author) end
            rows[#rows + 1] = { { text = label, callback = function()
                api.close()
                D.showDetails(env.ctx, it.fp)
            end } }
        end
        return rows
    end)
end

-- ════════════════════════════════════════════════════════════════════════════
-- Bar charts: time read month by month, pages read day by day
-- ════════════════════════════════════════════════════════════════════════════

-- "142 h" for a big total, "4 h 12 m" for a small one
local function hoursText(secs)
    secs = tonumber(secs) or 0
    if secs >= 10 * 3600 then return A.thousands(floor(secs / 3600 + 0.5)) .. " h" end
    return A.fmtMinutes(secs / 60)
end

-- 2.5 -> "2.5", 3 -> "3"
local function figure(v)
    if v == floor(v) then return A.thousands(v) end
    return A.decimal(v)
end

-- A dashed line from x0 to x1 at y.
local function dashed(c, x0, x1, y, lw, dash, gap, rgb)
    local x = x0
    while x < x1 do
        c:rect(x, y - floor(lw / 2), min(dash, x1 - x), lw, rgb)
        x = x + dash + gap
    end
end

-- A bar chart in the box (o.x, o.y, o.w, o.h) of canvas c: the value axis on
-- the left with four grid lines, one bar per slot, labels under the bars.
--   o.n          number of slots
--   o.values[i]  the figure, or nil for a slot still to come (no bar)
--   o.labels[i]  text under slot i, or nil
--   o.current    the slot drawn in the first accent (this month, today)
--   o.fmt(v)     an axis figure
--   o.floor_top  the axis reaches at least this
--   o.average    optional: a dashed line at this value
--   o.avg_label  what to call it on the chart ("average 42")
--   o.mark       optional: text over the current bar
--   o.region     optional: a tap region per slot, named o.region .. i
local function barChart(c, tone, s, ts, o)
    local px, fpx = scaler(s, ts)
    local n = o.n
    local top_v = o.floor_top or 1
    for i = 1, n do
        local v = o.values[i]
        if v then top_v = max(top_v, v) end
    end
    local step = niceStep(top_v)
    local top = 4 * step
    local f_axis = fpx(18)
    local ylab, wl = {}, 0
    for i = 0, 4 do
        ylab[i] = c:text(o.fmt(i * step), f_axis, { bold = true, color = tone.label })
        wl = max(wl, ylab[i].w)
    end
    local t_x = c:text("0", fpx(19), { bold = true })
    local cozy = cozyOn()
    local shelf_th = cozy and max(4, px(9)) or 0
    local plot_top = o.y + floor(ylab[4].h / 2)
    local plot_bottom = o.y + o.h - t_x.h - px(8) - shelf_th
    local x0 = o.x + wl + px(12)
    local x1 = o.x + o.w
    if plot_bottom - plot_top < px(24) or x1 - x0 < n * 3 then return end
    local ph = plot_bottom - plot_top
    local grid_w = max(1, px(2))
    for i = 0, 4 do
        local gy = floor(plot_bottom - ph * i / 4 + 0.5)
        if not (cozy and i == 0) then
            c:rect(x0, gy - floor(grid_w / 2), x1 - x0, grid_w, i == 0 and A.mix(tone.track, tone.fg, 0.35) or tone.track)
        end
        c:put(ylab[i], x0 - px(12), gy, "r", "mid")
    end
    local col_w = (x1 - x0) / n
    local bar_w = max(2, floor(col_w * (o.bar_k or (cozy and 0.72 or 0.6))))
    if cozy then shelf(c, x0, floor(plot_bottom + 0.5), x1 - x0, px, tone) end
    -- the best slot gets a heart
    local best_i, best_v = nil, 0
    if cozy then
        for i = 1, n do
            local v = o.values[i]
            if v and v > best_v then best_i, best_v = i, v end
        end
    end
    local heart_s = min(max(bar_w * 1.25, px(14)), px(30))
    local radius = min(floor(bar_w / 2), px(6))
    local base = floor(plot_bottom + 0.5) - floor(grid_w / 2)
    local stub = max(2, px(4))
    for i = 1, n do
        local cx = x0 + (i - 0.5) * col_w
        local bx = floor(cx - bar_w / 2)
        local v = o.values[i]
        local is_cur = (i == o.current)
        if v then
            local bh = (v > 0) and max(stub, round(ph * min(1, v / top))) or 0
            if bh > 0 and cozy then
                spineUp(c, bx, floor(plot_bottom + 0.5), bar_w, bh, is_cur and tone.accent or spineColour(i, tone), px)
                if i == best_i then
                    bestHeart(c, cx, floor(plot_bottom + 0.5) - bh, heart_s, tone, px)
                    bh = bh + heart_s + px(2)
                end
            end
            if bh > 0 then
                local CY = not cozy and neonOn()
                local ACc = not cozy and not CY and candlesOn()
                if ACc then
                    ACc.candle(c, cx, base, bar_w, bh, is_cur, not is_cur, tone)
                    -- (the label over the current bar clears its flame)
                    if is_cur then bh = bh + min(floor(bar_w * 1.7), px(46)) end
                elseif CY then
                    CY.bar(c, bx, base - bh, bar_w, bh, is_cur and tone.accent or tone.accent2, tone.bg, px(3))
                elseif not cozy and A.packHas and A.packHas("chartBar") and A.packCall("chartBar", c, bx, base - bh, bar_w, bh, tone,
                        is_cur and tone.accent or tone.accent2, { current = is_cur, i = i }) then
                    -- a downloaded style's own bar (stylepacks.lua)
                elseif not cozy then
                    local col = is_cur and tone.accent or tone.accent2
                    -- rounded on top, square where it stands on the axis
                    local r = min(radius, floor(bh / 2))
                    c:rrect(bx, base - bh, bar_w, bh, r, col, tone.bg)
                    if bh > r and r > 0 then c:rect(bx, base - r, bar_w, r, col) end
                end
                if is_cur and o.mark then
                    -- Just over the bar. The figure is wider than a bar, so it
                    -- is slid sideways (centred, or starting at the bar's left
                    -- or right edge) to whichever position clears the bars it
                    -- spans lowest: usually towards the empty months still to
                    -- come, rather than lifting it over a taller neighbour.
                    local t_m = c:text(o.mark, fpx(19), { bold = true, color = tone.accent })
                    local function reachAt(mx)
                        local reach = base - bh
                        for j = 1, n do
                            local jx = x0 + (j - 0.5) * col_w
                            local vj = o.values[j]
                            if j ~= i and vj and vj > 0 and jx + bar_w / 2 >= mx - px(4) and jx - bar_w / 2 <= mx + t_m.w + px(4) then
                                local hj = max(stub, round(ph * min(1, vj / top))) + ((j == best_i) and (heart_s + px(2)) or 0)
                                reach = min(reach, base - hj)
                            end
                        end
                        return reach
                    end
                    local best_x, best_reach
                    for _, mx in ipairs{ cx - t_m.w / 2, bx, bx + bar_w - t_m.w } do
                        mx = A.clamp(mx, x0, x1 - t_m.w)
                        local rr = reachAt(mx)
                        if not best_reach or rr > best_reach + 1 then best_x, best_reach = mx, rr end
                    end
                    local my = best_reach - px(6) - t_m.h
                    if my >= o.y - px(4) then c:put(t_m, best_x, my) end
                end
            end
        end
        local lab = o.labels[i]
        if lab then
            c:label(lab, fpx(19), cx, plot_bottom + shelf_th + px(8),
                { anchor = "c", bold = true, color = is_cur and tone.fg or tone.label })
        end
        if o.region then c:region(o.region .. i, cx - col_w / 2, plot_top, col_w, o.y + o.h - plot_top) end
    end
    if o.average and o.average > 0 then
        local ay = floor(plot_bottom - ph * min(1, o.average / top) + 0.5)
        local lw = max(2, px(3))
        dashed(c, x0, x1, ay, lw, px(10), px(7), tone.fg)
        if o.avg_label then
            -- named at its right-hand end, on a patch of card so bars and grid
            -- lines do not run through the words; below the line near the top
            local t = c:text(o.avg_label, fpx(19), { bold = true, color = tone.fg })
            local ty = ay - lw - px(4) - t.h
            if ty < o.y then ty = ay + lw + px(4) end
            local tx = x1 - t.w
            c:rect(tx - px(8), ty, t.w + px(8), t.h, tone.bg)
            c:put(t, tx, ty)
        end
    end
end

-- The figures a card header shows on the right: bold text, with optional
-- muted text before it, right-aligned at x and sitting on baseline y.
-- Returns false (and draws nothing) when it would run into `left_edge`.
local function headerRight(c, tone, fpx, parts, x, y, left_edge)
    local items, width = {}, 0
    for i, p in ipairs(parts) do
        local t = c:text(p[1], fpx(21), { bold = true, color = p[2] == "muted" and tone.muted or tone.fg })
        items[i] = { t = t, dash = p.dash }
        width = width + t.w + (p.dash and (fpx(21) * 1.6) or 0) + (i > 1 and fpx(10) or 0)
    end
    if x - width < left_edge then return false end
    local cx = x - width
    for i, it in ipairs(items) do
        if i > 1 then cx = cx + fpx(10) end
        if it.dash then
            local dw = floor(fpx(21) * 1.6)
            dashed(c, cx, cx + dw - fpx(6), floor(y - it.t.base * 0.36), max(2, round(fpx(21) / 7)),
                max(3, floor(dw / 4)), max(2, floor(dw / 7)), tone.fg)
            cx = cx + dw
        end
        c:put(it.t, cx, y, "l", "base")
        cx = cx + it.t.w
    end
    return true
end

-- ─── Time read, month by month ──────────────────────────────────────────────

P.year_time = {
    does = T("lists a month's books"),
    title = T("Time read by month"), tone = "ink", ratio = 0.62, ratio_narrow = 0.75,
    summary = T("Hours read each month this year, as bars. Tap a month for its books. Needs the statistics plugin."),
}

local SAMPLE_MONTH_SECS = { 0, 0, 0, 0, 30600, 52200, 77400, 64800, 61200, 23400, 0, 0 }

function P.year_time.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 400)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local now = { year = (A.viewYear()) }
    local cur, secs = monthsSoFar(), {}
    if env.sample then
        cur = 10
        for m = 1, 12 do secs[m] = SAMPLE_MONTH_SECS[m] end
    else
        local st = statsFor(env)
        if st == false then
            return emptyState(env, c, s, T("Time read"), T("No reading statistics"),
                T("Turn on KOReader's Reading statistics plugin."))
        end
        local vy, current = A.viewYear()
        if current then
            for m = 1, 12 do secs[m] = st and st.month_secs and st.month_secs[m] or 0 end
        else
            local _, ms = D.yearMonths(st, vy)
            secs = ms
        end
    end
    local pad = px(28)
    local t_head = c:label(T("Time read"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
    local total = 0
    for m = 1, cur do total = total + secs[m] end
    local base = px(22) + t_head.base
    if not headerRight(c, tone, fpx, { { tostring(now.year), "muted" }, { hoursText(total) } }, w - pad, base, pad + t_head.w + px(16)) then
        headerRight(c, tone, fpx, { { hoursText(total) } }, w - pad, base, pad + t_head.w + px(16))
    end

    -- hours on the axis; months under the bars, short names when they fit
    local values, labels = {}, {}
    for m = 1, 12 do values[m] = (m <= cur) and secs[m] / 3600 or nil end
    local col_w = (w - 2 * pad) / 12 * 0.86
    local widest = 0
    for m = 1, 12 do
        labels[m] = shortMonth(m)
        widest = max(widest, c:text(labels[m], fpx(19), { bold = true }).w)
    end
    if widest > col_w * 0.92 then
        for m = 1, 12 do labels[m] = MONTH_LETTERS[m] end
    end
    local top = px(22) + t_head.h + px(22)
    barChart(c, tone, s, env.ts, {
        x = pad, y = top, w = w - 2 * pad, h = h - top - px(18),
        n = 12, values = values, labels = labels, current = select(2, A.viewYear()) and cur or nil, bar_k = 0.62,
        floor_top = 4, fmt = function(v) return figure(v) .. " h" end,
        mark = (select(2, A.viewYear()) and secs[cur] > 0) and hoursText(secs[cur]) or nil, region = "month:",
    })
    return c
end

function P.year_time.tap(env, region) return P.year_chart.tap(env, region) end

-- ─── Pages (or time) read each day this month ───────────────────────────────

P.month_chart = {
    does = T("opens the reading calendar"),
    title = T("Pages per day"), tone = "ink", ratio = 0.4, ratio_narrow = 0.62,
    summary = T("Pages (or time) read each day this month, as bars, with your daily average. Needs the statistics plugin."),
}

function P.month_chart.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 900, h / 330)
    if w < 760 then s = min(w / 600, h / 380) end
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local by_time = env.cfg("metric", "pages") == "time"
    local now = os.date("*t")
    local year, month, current = A.viewMonth()
    if env.sample then year, month, current = now.year, now.month, true end
    local n_days = tonumber(os.date("%d", os.time{ year = year, month = month + 1, day = 0, hour = 12 })) or 30
    -- a past month has all its days behind it
    local today = current and now.day or n_days
    local st = statsFor(env)
    if st == false then
        return emptyState(env, c, s, by_time and T("Time per day") or T("Pages per day"), T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local values, total = {}, 0
    for d = 1, n_days do
        if d <= today then
            local rec
            if env.sample then
                local v = (d * 37) % 11
                rec = { pages = v * 9, secs = v * 520 }
            else
                rec = st and st.days and st.days[string.format("%04d-%02d-%02d", year, month, d)] or {}
            end
            local v = by_time and (rec.secs or 0) / 60 or (rec.pages or 0)
            values[d] = v
            total = total + v
        end
    end
    local avg = total / max(1, today)

    local pad = px(28)
    local t_head = c:label(by_time and T("Time per day") or T("Pages per day"), fpx(22), pad, px(22),
        { bold = true, caps = true, color = tone.accent })
    local base = px(22) + t_head.base
    local tot_txt = by_time and A.fmtMinutes(total) or A.plural(floor(total + 0.5), "page", "pages")
    local avg_txt = T("average ") .. (by_time and A.fmtMinutes(avg) or A.thousands(avg))
    local left_edge = pad + t_head.w + px(20)
    if st then
        if not headerRight(c, tone, fpx, { { A.monthTitle(year, month), "muted" }, { tot_txt } }, w - pad, base, left_edge) then
            headerRight(c, tone, fpx, { { tot_txt } }, w - pad, base, left_edge)
        end
    end

    -- day numbers: the 1st, every fifth day, and today
    local labels = {}
    for d = 1, n_days do
        if d == 1 or d % 5 == 0 then labels[d] = tostring(d) end
    end
    if current then
        for d = today - 2, today + 2 do
            if d ~= today and d >= 1 and d <= n_days then labels[d] = nil end
        end
        labels[today] = tostring(today)
    end
    local top = px(22) + t_head.h + px(18)
    barChart(c, tone, s, env.ts, {
        x = pad, y = top, w = w - 2 * pad, h = h - top - px(16),
        n = n_days, values = values, labels = labels, current = current and today or nil, bar_k = 0.58,
        floor_top = by_time and 60 or 20, average = st and avg > 0 and avg or nil, avg_label = avg_txt,
        fmt = by_time and function(v)
            if v >= 60 and v % 60 == 0 then return figure(v / 60) .. " h" end
            return figure(v) .. " m"
        end or figure,
    })
    return c
end

function P.month_chart.tap(env)
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Month totals: books finished, time spent reading, pages read this month
-- ════════════════════════════════════════════════════════════════════════════

P.month_totals = {
    does = T("lists this month's books"),
    title = T("Month totals"), tone = "ink", ratio = 0.82, ratio_narrow = 0.9,
    summary = T("Books finished, time spent reading and pages read this month. Needs the statistics plugin."),
}

function P.month_totals.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local wide = w / h > 1.7
    -- sized like Month rings, its usual neighbour, so the two headers match
    local s = wide and min(w / 900, h / 300) or min(w / 546, h / 450)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local now = os.date("*t")
    local year, month, current = A.viewMonth()
    if env.sample then year, month, current = now.year, now.month, true end
    local n_days = tonumber(os.date("%d", os.time{ year = year, month = month + 1, day = 0, hour = 12 })) or 30
    local books, secs, pages
    if env.sample then
        books, secs, pages = 3, 45600, 1234
    else
        local st = statsFor(env)
        local list = D.finishedIn(env.refresh, year, month)
        books = list and #list or nil
        if st then
            local ms = D.monthStats(st, year, month)
            secs, pages = ms.secs, ms.pages
        end
        if st == false then secs, pages = false, false end
    end
    local pad = px(30)
    local month_name = A.monthTitle(year, month)
    local t_head = c:label(month_name, fpx(22), pad, px(24), { bold = true, caps = true, color = tone.accent })
    -- (on the Dashboard the page heading already says which day it is)
    local t_day = c:text(current and (T("day ") .. now.day .. T(" of ") .. n_days) or A.plural(n_days, "day", "days"),
        fpx(21), { bold = true, color = tone.muted })
    if not env.nested and pad + t_head.w + px(16) + t_day.w <= w - pad then
        c:put(t_day, w - pad, px(24) + t_head.base, "r", "base")
    end
    local dots = "\xE2\x80\xA6"
    local stats_off = T("turn on Reading statistics")
    local blocks = {
        { value = books and tostring(books) or dots, label = (books == 1) and T("book finished") or T("books finished"),
          col = tone.fg, region = "books" },
        { value = secs == false and "\xE2\x80\x94" or (secs and A.fmtMinutes(secs / 60) or dots),
          label = secs == false and stats_off or T("spent reading"), col = tone.accent2 },
        { value = pages == false and "\xE2\x80\x94" or (pages and A.thousands(pages) or dots),
          label = pages == false and stats_off or ((pages == 1) and T("page read") or T("pages read")), col = tone.accent },
    }
    local top = px(24) + t_head.h + px(14)
    local bottom = h - px(22)
    local stripe = max(3, px(8))
    if wide then
        -- three columns
        local cw = (w - 2 * pad) / 3
        for i, b in ipairs(blocks) do
            local x = pad + (i - 1) * cw
            local inner = cw - px(24)
            local t_l = c:text(b.label, fpx(22), { bold = true, color = tone.muted, max_w = inner })
            local size = min(fpx(64), floor((bottom - top - t_l.h) * 0.9))
            local t_v = c:text(b.value, size, { bold = true, color = tone.fg })
            if t_v.w > inner then t_v = c:text(b.value, max(minFont(), floor(size * inner / t_v.w)), { bold = true, color = tone.fg }) end
            local y = top + floor((bottom - top - t_v.h - t_l.h) / 2)
            c:rrect(x, y + px(6), stripe, t_v.h + t_l.h - px(12), stripe / 2, b.col, tone.bg)
            c:put(t_v, x + stripe + px(16), y)
            c:put(t_l, x + stripe + px(16), y + t_v.h - px(4))
            if b.region then c:region(b.region, x, top, cw, bottom - top) end
        end
        return c
    end
    -- three rows, divided by thin lines
    local rh = (bottom - top) / 3
    local inner = w - 2 * pad - stripe - px(20)
    for i, b in ipairs(blocks) do
        local y0 = top + (i - 1) * rh
        if i > 1 then c:rect(pad, floor(y0), w - 2 * pad, max(1, px(2)), tone.track) end
        local t_l = c:text(b.label, fpx(23), { bold = true, color = tone.muted, max_w = inner })
        local size = min(fpx(70), floor((rh - t_l.h - px(16)) * 0.95))
        local t_v = c:text(b.value, size, { bold = true, color = tone.fg })
        if t_v.w > inner then t_v = c:text(b.value, max(minFont(), floor(size * inner / t_v.w)), { bold = true, color = tone.fg }) end
        local tight = round(t_v.h * 0.1)
        local block_h = t_v.h + t_l.h - tight
        local y = floor(y0 + (rh - block_h) / 2)
        c:rrect(pad, y + round(t_v.h * 0.16), stripe, block_h - round(t_v.h * 0.22), stripe / 2, b.col, tone.bg)
        c:put(t_v, pad + stripe + px(20), y)
        c:put(t_l, pad + stripe + px(20), y + t_v.h - tight)
        if b.region then c:region(b.region, pad, floor(y0), w - 2 * pad, floor(rh)) end
    end
    return c
end

function P.month_totals.tap(env, region)
    if region == "books" then
        local y, m = A.viewMonth()
        return A.listFinished(env, y, m)
    end
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- When you read: the hours of the day the reading happened
-- ════════════════════════════════════════════════════════════════════════════

P.when_read = {
    does = T("nothing"),
    title = T("When you read"), tone = "ink", ratio = 0.62, ratio_narrow = 0.75,
    summary = T("Which hours of the day you read in, over the month the Monthly page shows. Needs the statistics plugin."),
}

-- the four parts of the day, by starting hour
local DAY_PARTS = {
    { name = T("Morning"),   many = T("Mornings"),   from = 5,  to = 11 },
    { name = T("Afternoon"), many = T("Afternoons"), from = 12, to = 16 },
    { name = T("Evening"),   many = T("Evenings"),   from = 17, to = 20 },
    { name = T("Night"),     many = T("Nights"),     from = 21, to = 28 }, -- through 4 am
}
local function partOf(hr)
    for i, p in ipairs(DAY_PARTS) do
        if (hr >= p.from and hr <= p.to) or (hr + 24 >= p.from and hr + 24 <= p.to) then return i end
    end
    return 4
end

local function hourName(hr, short)
    local twelve = G_reader_settings and G_reader_settings:isTrue("twelve_hour_clock")
    if not twelve then return short and tostring(hr) or string.format("%02d:00", hr) end
    local h12 = hr % 12 == 0 and 12 or hr % 12
    if short then return h12 .. (hr < 12 and "a" or "p") end
    return h12 .. (hr < 12 and " am" or " pm")
end

local SAMPLE_HOURS = { [7] = 900, [8] = 1500, [12] = 1200, [13] = 600, [17] = 600, [18] = 1800, [19] = 2400,
    [20] = 3600, [21] = 4800, [22] = 4200, [23] = 1800, [0] = 600 }

function P.when_read.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 400)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    -- always the month the Monthly page shows (its arrows change it)
    local vy, vm = A.viewMonth()
    local hours = {}
    if env.sample then
        for hr = 0, 23 do hours[hr] = SAMPLE_HOURS[hr] or 0 end
    else
        local st = statsFor(env)
        if st == false then
            return emptyState(env, c, s, T("When you read"), T("No reading statistics"),
                T("Turn on KOReader's Reading statistics plugin."))
        end
        local src = st and D.monthStats(st, vy, vm).hours
        for hr = 0, 23 do hours[hr] = src and src[hr] or 0 end
    end
    local pad = px(28)
    local t_head = c:label(T("When you read"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
    local span = A.monthTitle(vy, vm)
    local t_span = c:text(span, fpx(21), { bold = true, color = tone.muted })
    if pad + t_head.w + px(16) + t_span.w <= w - pad then
        c:put(t_span, w - pad, px(22) + t_head.base, "r", "base")
    end

    local total, parts, peak_hr = 0, { 0, 0, 0, 0 }, 0
    for hr = 0, 23 do
        total = total + hours[hr]
        local p = partOf(hr)
        parts[p] = parts[p] + hours[hr]
        if hours[hr] > hours[peak_hr] then peak_hr = hr end
    end
    local top = px(22) + t_head.h + px(16)
    if total <= 0 then
        local msg = T("No reading in ") .. span
        c:label(msg, fpx(24), w / 2, top + (h - top) / 2, { anchor = "c", valign = "mid", color = tone.muted, max_w = w - 2 * pad })
        return c
    end
    local peak_part = 1
    for i = 2, 4 do if parts[i] > parts[peak_part] then peak_part = i end end
    local share = floor(100 * parts[peak_part] / total + 0.5)

    -- the headline: "Evenings", "41% of your reading · most at 9 pm"
    local t_big = c:text(DAY_PARTS[peak_part].many, fpx(40), { bold = true, color = tone.fg, max_w = w - 2 * pad })
    local sub = share .. T("% of your reading  \xC2\xB7  most at ") .. hourName(peak_hr)
    local t_sub = c:text(sub, fpx(21), { bold = true, color = tone.muted })
    if t_sub.w > w - 2 * pad then
        t_sub = c:text(share .. T("% of your reading"), fpx(21), { bold = true, color = tone.muted, max_w = w - 2 * pad })
    end
    local tight = round(t_big.h * 0.12)
    c:put(t_big, pad - round(t_big.px * 0.03), top - tight)
    local y = top - tight + t_big.h - tight
    c:put(t_sub, pad, y)
    y = y + t_sub.h + px(10)

    -- the four parts along the bottom, when there is room for them
    local t_pn = c:text("Ag", fpx(19), { bold = true })
    local t_pv = c:text("0%", fpx(24), { bold = true })
    local parts_h = t_pn.h + t_pv.h
    local bottom = h - px(20)
    -- (only when every name fits its quarter of the width)
    local widest_part = c:text(T("Afternoon"), fpx(19), { bold = true }).w
    local show_parts = (bottom - y) - parts_h - px(14) >= px(70) and widest_part <= (w - 2 * pad) / 4 - px(6)
    local hist_bottom = show_parts and (bottom - parts_h - px(14)) or bottom

    -- 24 bars, one per hour; the busiest part of the day in the first accent
    local t_hl = c:text("12a", fpx(18), { bold = true })
    local cozy = cozyOn()
    local shelf_th = cozy and max(4, px(9)) or 0
    local plot_bottom = hist_bottom - t_hl.h - px(6) - shelf_th
    local ph = plot_bottom - y
    if ph >= px(20) then
        local col_w = (w - 2 * pad) / 24
        local bar_w = max(2, floor(col_w * (cozy and 0.76 or 0.66)))
        local radius = min(floor(bar_w / 2), px(4))
        local top_v = 0
        for hr = 0, 23 do top_v = max(top_v, hours[hr]) end
        local heart_s = min(max(bar_w * 1.3, px(14)), px(26))
        if cozy then
            -- room for the heart over the busiest hour
            ph = ph - heart_s - px(2)
            shelf(c, pad, plot_bottom, w - 2 * pad, px, tone)
        else
            c:rect(pad, plot_bottom, w - 2 * pad, max(1, px(2)), A.mix(tone.track, tone.fg, 0.35))
        end
        for hr = 0, 23 do
            local cx = pad + (hr + 0.5) * col_w
            local v = hours[hr]
            if v > 0 then
                local bh = max(max(2, px(4)), round(ph * v / top_v))
                local bx = floor(cx - bar_w / 2)
                if cozy then
                    -- the busiest part of the day in full colour, the rest paler
                    local col = spineColour(hr + 1, tone)
                    if partOf(hr) ~= peak_part then col = A.mix(col, tone.bg, 0.45) end
                    spineUp(c, bx, plot_bottom, bar_w, bh, col, px)
                    if hr == peak_hr then bestHeart(c, cx, plot_bottom - bh, heart_s, tone, px) end
                else
                    local col = partOf(hr) == peak_part and tone.accent or tone.accent2
                    local CY = neonOn()
                    local ACc = not CY and candlesOn()
                    if ACc then
                        ACc.candle(c, cx, plot_bottom, bar_w, bh, hr == peak_hr, false, tone)
                    elseif CY then
                        CY.bar(c, bx, plot_bottom - bh, bar_w, bh, col, tone.bg, px(3))
                    else
                        local r = min(radius, floor(bh / 2))
                        c:rrect(bx, plot_bottom - bh, bar_w, bh, r, col, tone.bg)
                        if bh > r and r > 0 then c:rect(bx, plot_bottom - r, bar_w, r, col) end
                    end
                end
            end
            if hr % 6 == 0 then
                c:label(hourName(hr, true), fpx(18), pad + hr * col_w, plot_bottom + shelf_th + px(6),
                    { bold = true, color = tone.label })
            end
        end
    end
    if show_parts then
        local cw = (w - 2 * pad) / 4
        local py = bottom - parts_h
        for i, p in ipairs(DAY_PARTS) do
            local x = pad + (i - 1) * cw
            local pct = floor(100 * parts[i] / total + 0.5)
            c:label(p.name, fpx(19), x, py, { bold = true, color = tone.label, max_w = cw - px(6) })
            c:label(pct .. "%", fpx(24), x, py + t_pn.h,
                { bold = true, color = i == peak_part and tone.accent or tone.fg })
        end
    end
    return c
end

-- ════════════════════════════════════════════════════════════════════════════
-- Page heading (dashboard only): small line over a big title, no card
-- ════════════════════════════════════════════════════════════════════════════

-- nav (optional): { prev = bool, next = bool, today = bool } puts big month
-- buttons on the right: a Today button (only when away from this month) and
-- two arrow buttons, with tap regions now / prev / next. A button that has
-- nowhere to go is drawn faded.
function P.heading(env, kicker, title, nav)
    local w, h = env.w, env.h
    local bg, fg, dark, accent = A.dashPage()
    if env.see then bg, fg, dark, accent = A.plateColours() end
    local c = A.canvas{ w = w, h = h, plain = true }
    local s = h / 150
    local px, fpx = scaler(s, env.ts)
    local room = w
    local btn = {}
    if nav then
        -- as big as the heading allows: thumb-sized on a Kobo
        local bs = max(32, floor(min(h * 0.8, w * 0.11)))
        local gap = max(8, floor(bs * 0.2))
        local x = w - bs
        btn.next = { x = x, w = bs }
        x = x - gap - bs
        btn.prev = { x = x, w = bs }
        if nav.today then
            local t_today = c:text(T("Today"), fpx(30), { bold = true })
            local tw = t_today.w + floor(bs * 0.7)
            x = x - floor(gap * 1.6) - tw
            btn.now = { x = x, w = tw }
        end
        btn.bs = bs
        room = x - px(24)
    end
    local inset, inset_y = 0, 0
    if env.see then inset, inset_y = platePad(px); room = room - 2 * inset end
    local t_k = kicker and c:text(kicker, fpx(24), { bold = true, caps = true, color = accent, max_w = room }) or nil
    local t_t = c:text(title, fpx(74), { bold = true, color = fg, max_w = room })
    local tight = round(t_t.h * 0.14)
    local total = (t_k and t_k.h or 0) + t_t.h - tight
    local y = floor((h - total) / 2)
    local CYT = A.cutTheme()
    local th = A.theme()
    if env.see then
        local pw = max(t_k and t_k.w or 0, t_t.w) + 2 * inset
        local ph = min(h, total + 2 * inset_y)
        plate(c, 0, floor((h - ph) / 2), pw, ph, px)
    end
    if t_k then c:put(t_k, inset, y); y = y + t_k.h - tight end
    if CYT then
        CYT.glitch(c, title, fpx(74), inset - round(t_t.px * 0.03), y,
            { color = fg, color2 = A.shown(dark and th.gold2 or th.wine2), max_w = room })
    else
        c:put(t_t, inset - round(t_t.px * 0.03), y)
    end
    if nav then
        local bs = btn.bs
        local by = floor((h - bs) / 2)
        local dim = A.mix(fg, bg, 0.7)
        local bw_ = max(3, floor(bs * 0.05))
        local function arrow(b, dir, on)
            local col = on and fg or dim
            c:frame(b.x, by, b.w, bs, CYT and 0 or floor(bs * 0.28), bw_, col, bg, bg)
            -- a thick chevron, drawn rather than typed, so it is bold at any size
            local cx, cy, a = b.x + b.w / 2, by + bs / 2, bs * 0.17
            local lw = max(3, bs * 0.085)
            local pts = (dir < 0) and { cx + a * 0.55, cy - a, cx - a * 0.45, cy, cx + a * 0.55, cy + a }
                or { cx - a * 0.55, cy - a, cx + a * 0.45, cy, cx - a * 0.55, cy + a }
            c:polyline(pts, lw, col, bg)
        end
        arrow(btn.prev, -1, nav.prev)
        arrow(btn.next, 1, nav.next)
        c:region("prev", btn.prev.x, by, btn.prev.w, bs, px(12))
        c:region("next", btn.next.x, by, btn.next.w, bs, px(12))
        if btn.now then
            -- "Today": the way back, in the colour of the selected tab
            local fill = A.shown(dark and th.gold or th.wine)
            local on_fill = A.shown(dark and th.ink or th.paper)
            local ph = floor(bs * 0.78)
            local py = floor((h - ph) / 2)
            if CYT then
                CYT.cutRect(c, btn.now.x, py, btn.now.w, ph, ph * 0.35, fill)
            else
                c:rrect(btn.now.x, py, btn.now.w, ph, ph / 2, fill, bg)
            end
            c:label(T("Today"), fpx(30), btn.now.x + btn.now.w / 2, py + ph / 2,
                { bold = true, caps = CYT and true or nil, anchor = "c", valign = "mid", color = on_fill })
            c:region("now", btn.now.x, by, btn.now.w, bs, px(12))
        end
    end
    return c
end

-- ════════════════════════════════════════════════════════════════════════════
-- Reading trends: the last 90 days against the year, like Apple's Fitness
-- ════════════════════════════════════════════════════════════════════════════

P.trends = {
    does = T("opens the reading progress view"),
    title = T("Reading trends"), tone = "ink", ratio = 0.6, ratio_narrow = 1.15,
    summary = T("Your last 90 days against your year, like the trends in Apple's Fitness app. Needs the statistics plugin."),
}

local TREND_GROUPS = {
    { id = "keep", title = T("Keep it going") },
    { id = "look", title = T("Worth a look") },
    { id = "more", title = T("Needs more data") },
}

local SAMPLE_TRENDS = {
    { id = "time", name = T("Time read"), unit = T("min/day"), recent = 107, base = 92, group = "keep" },
    { id = "pages", name = T("Pages"), unit = T("pages/day"), recent = 312, base = 268, group = "keep" },
    { id = "days", name = T("Reading days"), unit = T("days/week"), recent = 6.4, base = 5.9, group = "keep" },
    { id = "books", name = T("Books finished"), unit = T("books/month"), recent = 4.3, base = 3.6, group = "keep" },
    { id = "session", name = T("Session length"), unit = T("min/session"), recent = 24, base = 31, group = "look",
      hint = T("Your sittings are shorter lately. One long read a week helps.") },
    { id = "speed", name = T("Reading speed"), unit = T("pages/hr"), recent = 68, base = 74, group = "look",
      hint = T("Slower pages can just mean a denser book.") },
}

-- Six colours that read apart on colour e-ink, starting from the card's lead
-- accent and stepping round the palette.
local function trendColours(tone)
    if tone.cut then
        -- the Cyber theme: neon yellow, cyan, red, magenta, green, orange
        return { tone.series[1], tone.series[2], tone.alert, { 255, 68, 221 }, { 57, 255, 136 }, { 255, 138, 0 } }
    end
    if tone.ruled then
        -- Dark Academia: oxblood, brass, bottle green, plum, ink blue, umber
        return { { 122, 31, 31 }, { 136, 102, 34 }, { 47, 74, 58 }, { 91, 58, 122 }, { 35, 48, 74 }, { 140, 90, 46 } }
    end
    local id1 = A.accentIds()
    -- (the Cyber theme's own neon accents are left out of the round)
    local order = {}
    for _, id in ipairs(A.ACCENT_ORDER) do
        if not A.THEME_ACCENTS[id] or id == id1 then order[#order + 1] = id end
    end
    local start = 1
    for i, id in ipairs(order) do if id == id1 then start = i end end
    local out = {}
    for k = 0, 5 do
        local fam = A.ACCENTS[order[(start - 1 + k * 2) % #order + 1]]
        out[k + 1] = tone.dark and fam.bright or fam.deep
    end
    return out
end

local function trendValue(item, v)
    if v == nil then return "\xE2\x80\x93" end
    if item.id == "days" or item.id == "books" then return A.decimal(v) end
    return A.thousands(floor(v + 0.5))
end

-- The sticky notes' little drawings: a sprout growing (up), a leaf drooping
-- (down), a small sun (holding steady / not enough yet).
local function trendDoodle(c, cx, cy, r, dir, tone, px)
    local L = gardenLook(tone)
    local rad = math.rad
    if dir == "up" then
        c:sprite(cx, cy + r * 0.25, r * 2.1, 0, {
            { "s", 0, 0.42, 0, -0.06, 0.05, L.stem },
            { "v", 0, -0.02, 0.5, 0.17, rad(-150), L.leaf, L.leaf_line, true },
            { "v", 0, -0.04, 0.58, 0.19, rad(-30), L.leaf, L.leaf_line, true },
            { "e", 0, 0.46, 0.3, 0.07, 0, A.mix(L.leaf_line, { 120, 80, 40 }, 0.6) },
        }, { lw = max(1, px(2)) })
    elseif dir == "down" then
        local dry, dry_line = { 196, 176, 104 }, { 140, 120, 60 }
        c:sprite(cx, cy, r * 2.1, 0, {
            { "s", -0.3, -0.42, -0.06, -0.12, 0.045, dry_line },
            { "v", -0.08, -0.14, 0.62, 0.2, rad(62), dry, dry_line, true },
        }, { lw = max(1, px(2)) })
    else
        local sun = { 255, 204, 80 }
        local parts = { { "e", 0, 0, 0.22, 0.22, 0, sun, { 226, 160, 40 } } }
        for k = 0, 7 do
            local a = k * math.pi / 4
            parts[#parts + 1] = { "s", 0.32 * math.cos(a), 0.32 * math.sin(a), 0.44 * math.cos(a), 0.44 * math.sin(a), 0.045, sun }
        end
        c:sprite(cx, cy, r * 2, 0, parts, { lw = max(1, px(2)) })
    end
end

-- A chevron in a circle: up, down, or a dash for "not yet".
local function trendBadge(c, cx, cy, r, dir, col, disc, CY)
    if CY then CY.diamond(c, cx, cy, r * 1.12, disc) else c:disc(cx, cy, r, disc) end
    local a = r * 0.42
    local lw = max(2, r * 0.2)
    if dir == "up" then
        c:polyline({ cx - a, cy + a * 0.45, cx, cy - a * 0.5, cx + a, cy + a * 0.45 }, lw, col, disc)
    elseif dir == "down" then
        c:polyline({ cx - a, cy - a * 0.45, cx, cy + a * 0.5, cx + a, cy - a * 0.45 }, lw, col, disc)
    else
        c:rrect(floor(cx - a), floor(cy - lw / 2), floor(2 * a), max(2, floor(lw)), lw / 2, col, disc)
    end
end

function P.trends.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 760, h / 560)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local list
    if env.sample then list = SAMPLE_TRENDS else list = D.trends(env.refresh) end
    if list == false then
        return emptyState(env, c, s, T("Reading trends"), T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(36)
    local t_head = c:label(T("Trends"), fpx(22), pad, px(26), { bold = true, caps = true, color = tone.accent })
    local t_sub = c:text(T("Last 90 days vs your year"), fpx(20), { bold = true, color = tone.label })
    if pad + t_head.w + px(24) + t_sub.w <= w - pad then c:put(t_sub, w - pad, px(26) + t_head.base, "r", "base") end
    if not list then
        c:label("\xE2\x80\xA6", fpx(30), w / 2, h / 2, { anchor = "c", valign = "mid", color = tone.muted })
        return c
    end
    local cols = trendColours(tone)
    local colour = {}
    for i, def in ipairs(D.TREND_DEFS) do colour[def.id] = cols[i] end
    local groups = {}
    for _, g in ipairs(TREND_GROUPS) do
        local items = {}
        for _, it in ipairs(list) do if it.group == g.id then items[#items + 1] = it end end
        if #items > 0 then groups[#groups + 1] = { id = g.id, title = g.title, items = items } end
    end

    local top = px(26) + t_head.h + px(10)
    local W, H = w - 2 * pad, h - top - px(24)
    local gap = max(4, px(14))
    local ncol = (W >= 2 * A.screen():scaleBySize(140)) and 2 or 1
    local t_sec = c:text(T("Keep"), fpx(26), { bold = true })
    local sec_h = t_sec.h + px(4)
    local hint_size = fpx(19)
    local t_hint = c:text("Ag", hint_size, {})
    local base_h = px(104)

    -- Plan: section titles, and "worth a look" tiles across the full width
    -- with a hint, while that fits; then plain tiles; then smaller tiles.
    -- rich: "worth a look" tiles across the full width with their hint;
    -- look_wide: across the full width without it
    local look_wide = true
    local function plan(rich, titles, tile_h)
        local total, rows = 0, {}
        for gi, g in ipairs(groups) do
            if titles then total = total + sec_h end
            local wide = (rich or look_wide) and g.id == "look"
            local per = wide and 1 or ncol
            local n_rows = math.ceil(#g.items / per)
            local th = (wide and rich) and (tile_h + t_hint.h * 2 + px(4)) or tile_h
            total = total + n_rows * th + (n_rows - 1) * gap
            if gi < #groups then total = total + gap + px(4) end
            rows[gi] = { per = per, th = th, wide = wide and rich }
        end
        return total, rows
    end
    local function rowsAndGaps(L)
        local n_rows, n_gaps = 0, 0
        for gi, g in ipairs(groups) do
            local r = math.ceil(#g.items / L[gi].per)
            n_rows = n_rows + r
            n_gaps = n_gaps + r - 1 + (gi < #groups and 1 or 0)
        end
        return n_rows, n_gaps
    end
    -- Try the richest layout first; each may shrink its tiles a little (section
    -- titles matter more than big tiles) before the next, plainer one is tried.
    local configs = {
        { rich = true, wide = true, titles = true },
        { rich = false, wide = true, titles = true },
        { rich = false, wide = false, titles = true },
        { rich = false, wide = false, titles = false },
    }
    local rich, titles, tile_h, total, layout
    for ci, cf in ipairs(configs) do
        rich, look_wide, titles, tile_h = cf.rich, cf.wide, cf.titles, base_h
        total, layout = plan(rich, titles, tile_h)
        if total > H then
            local n_rows, n_gaps = rowsAndGaps(layout)
            local floor_h = (ci == #configs) and px(40) or px(72)
            local th = floor(tile_h - (total - H) / max(1, n_rows)) - 1
            if ci == #configs then
                th = floor((H - n_gaps * gap - (#groups - 1) * px(4)) / max(1, n_rows))
            end
            if th >= floor_h then
                tile_h = th
                total, layout = plan(rich, titles, tile_h)
            elseif ci == #configs then
                tile_h = floor_h
                total, layout = plan(rich, titles, tile_h)
            end
        end
        if total <= H then break end
    end
    if total > H then
        -- a very small card: as many tiles as fit, the best news first
        local max_rows = max(1, floor((H + gap) / (tile_h + gap)))
        local keep_n = max_rows * ncol
        local cut, n = {}, 0
        for _, g in ipairs(groups) do
            local items = {}
            for _, it in ipairs(g.items) do
                if n < keep_n then items[#items + 1] = it; n = n + 1 end
            end
            if #items > 0 then cut[#cut + 1] = { id = g.id, title = g.title, items = items } end
        end
        groups = cut
        rich, look_wide, titles = false, false, false
        total, layout = plan(rich, titles, tile_h)
    end

    local tile_bg = A.mix(tone.bg, tone.fg, tone.dark and 0.14 or 0.07)
    local disc_bg = tone.dark and A.mix(tone.bg, tone.fg, 0.24) or tone.bg
    -- the Sticky notes look: each trend on a pastel note with a bit of tape
    local notes = A.get("trends_look", "plain") == "notes"
    local CYd = not notes and cyLook("trends_look", "diagnostics")
    local ACt = not notes and not CYd and acLook("trends_look", "catalogue")
    -- (a library catalogue card: cream, a thin edge, a red rule, a punched hole)
    local card_bg = A.mix(tone.bg, { 255, 252, 242 }, tone.dark and 0.15 or 0.6)
    local NOTE = { { 255, 240, 158 }, { 255, 214, 228 }, { 204, 240, 218 }, { 208, 226, 252 }, { 230, 216, 252 }, { 255, 224, 196 } }
    local note_i = 0
    local y = top + max(0, floor((H - total) / 2 * 0.4))
    for gi, g in ipairs(groups) do
        if titles then
            c:label(g.title, fpx(26), pad, y, { bold = true, color = tone.fg })
            y = y + sec_h
        end
        local L = layout[gi]
        local tw = floor((W - (L.per - 1) * gap) / L.per)
        for i, it in ipairs(g.items) do
            local col_i = (i - 1) % L.per
            local row_i = floor((i - 1) / L.per)
            local x = pad + col_i * (tw + gap)
            local ty = y + row_i * (L.th + gap)
            local th = L.th
            local note_bg
            if notes then
                note_i = note_i + 1
                local pastel = NOTE[(note_i - 1) % #NOTE + 1]
                note_bg = tone.dark and A.mix(tone.bg, pastel, 0.3) or pastel
                local sh = max(2, px(4))
                c:rrect(x + sh, ty + sh, tw, th, px(4), A.mix(tone.bg, { 0, 0, 0 }, tone.dark and 0.5 or 0.14))
                c:rrect(x, ty, tw, th, px(4), note_bg)
                -- a darker strip where the note is stuck down
                c:rect(x, ty, tw, max(2, px(5)), A.mix(note_bg, { 0, 0, 0 }, 0.06))
            elseif CYd then
                -- a square readout; "worth a look" gets warning stripes down its edge
                c:rect(x, ty, tw, th, tile_bg)
                local edge_w = max(4, px(12))
                if it.group == "look" then
                    CYd.hazard(c, x, ty, edge_w, th, tone.accent, tone.bg, max(3, px(7)))
                else
                    c:rect(x, ty, max(3, px(5)), th, (it.group == "more") and tone.track or colour[it.id])
                end
                c:rect(x + tw - px(34), ty, px(34), max(2, px(3)), tone.border or tone.muted)
            elseif ACt then
                c:frame(x, ty, tw, th, 0, 1, A.mix(tone.bg, tone.fg, 0.3), card_bg)
                c:disc(x + tw / 2, ty + th - max(5, px(9)), max(3, px(5)), tone.bg, card_bg)
            elseif A.packHas and A.packHas("trendTile") and A.packCall("trendTile", c, x, ty, tw, th, tone, i) then
                -- a downloaded style's own tile (stylepacks.lua)
            else
                c:rrect(x, ty, tw, th, min(px(24), floor(tile_h / 3)), tile_bg)
            end
            c._trend_tiles = c._trend_tiles or {}
            c._trend_tiles[#c._trend_tiles + 1] = { "trend:" .. it.id, x, ty, tw, th }
            local k = tile_h / base_h
            local r = floor(tile_h * 0.27)
            local col = (it.group == "more") and tone.muted or colour[it.id]
            local bx, by = x + px(CYd and 26 or 16) + r, ty + floor(tile_h / 2)
            local dir = it.group == "keep" and "up" or (it.group == "look" and "down" or "flat")
            if notes then
                trendDoodle(c, bx, by, r, dir, tone, px)
            elseif not (CYd or ACt) and A.packHas and A.packHas("trendBadge") and A.packCall("trendBadge", c, bx, by, r, dir, tone, col) then
                -- a downloaded style's own mark (stylepacks.lua)
            else
                trendBadge(c, bx, by, r, dir, col, ACt and card_bg or disc_bg, CYd)
            end
            local tx = bx + r + px(18)
            local room = x + tw - tx - px(14)
            local f_name, f_val, f_unit = fpx(24 * k), fpx(36 * k), fpx(20 * k)
            local t_name = c:text(it.name, f_name, { color = tone.fg, max_w = room })
            local t_val = c:text(trendValue(it, it.recent), f_val, { bold = true, color = col })
            local t_unit = c:text(it.unit, f_unit, { bold = true, caps = true, color = col, max_w = max(8, room - t_val.w - px(6)) })
            local block = t_name.h + t_val.h - floor(t_val.h * 0.18)
            local ny = ty + floor((tile_h - block) / 2)
            local base_y = ny + t_name.h - floor(t_val.h * 0.18) + t_val.base
            if ACt then
                c:rect(tx, ny + t_name.h - floor(t_name.h * 0.12), max(8, x + tw - px(14) - tx), max(1, px(2)), { 196, 106, 106 })
            end
            if notes then
                -- a highlighter swoosh under the figure, a little wavy
                local sw = t_val.w + px(5) + t_unit.w + px(8)
                local sy = base_y - floor(t_val.px * 0.16)
                local lw_ = max(4, floor(t_val.px * 0.42))
                local deeper = tone.dark and A.mix(note_bg, { 255, 255, 255 }, 0.18)
                    or { note_bg[1] - (255 - note_bg[1]), note_bg[2] - (255 - note_bg[2]), note_bg[3] - (255 - note_bg[3]) }
                c:polyline({ tx - px(4), sy + px(2), tx + sw * 0.35, sy - px(1), tx + sw * 0.7, sy + px(1), tx + sw, sy - px(2) },
                    lw_, deeper, note_bg)
            end
            c:put(t_name, tx, ny)
            c:put(t_val, tx, base_y, "l", "base")
            c:put(t_unit, tx + t_val.w + px(5), base_y, "l", "base")
            -- the year's figure, when there is room for it
            if it.base and it.group ~= "more" then
                local t_year = c:text(T("year: ") .. trendValue(it, it.base), fpx(19 * k), { bold = true, color = tone.label })
                local ex = tx + t_val.w + px(5) + t_unit.w + px(16)
                -- (clear of the folded corner on a sticky note)
                local rx = x + tw - px(14) - (notes and max(px(10), min(floor(th * 0.26), px(26))) or 0)
                if ex + t_year.w <= rx then c:put(t_year, rx, base_y, "r", "base") end
            end
            if L.wide and it.hint then
                local t_h = c:textbox(it.hint, hint_size, tw - (tx - x) - px(14), 2, { color = tone.muted })
                c:put(t_h, tx, ty + tile_h - px(6))
            end
            if notes then
                -- the bottom right corner folded over
                local f = max(px(10), min(floor(th * 0.26), px(26)))
                c:sprite(x + tw, ty + th, f, 0, {
                    { "t", -1, 0, 0, -1, 0, 0, A.mix(tone.bg, { 0, 0, 0 }, tone.dark and 0.5 or 0.14), nil },
                    { "t", -1, 0, 0, -1, -1, -1, A.mix(note_bg, { 0, 0, 0 }, tone.dark and 0.2 or 0.12),
                        A.mix(note_bg, { 0, 0, 0 }, 0.25) },
                }, { lw = 1 })
                -- a bit of tape across the top, a little crooked
                local tape_w = min(tw * 0.3, px(110))
                local turn = math.rad((note_i % 2 == 0) and 4 or -4)
                local tcol = (note_i % 2 == 0) and { 248, 206, 220 } or { 200, 232, 218 }
                c:sprite(x + tw - tape_w * 0.62, ty + px(1), tape_w, turn,
                    { { "r", 0, 0, 0.5, 0.16, 0, 0.02, tone.dark and A.mix(tone.bg, tcol, 0.55) or tcol,
                        A.mix(tcol, { 0, 0, 0 }, 0.15) } }, { lw = 1 })
            end
        end
        local n_rows = math.ceil(#g.items / L.per)
        y = y + n_rows * L.th + (n_rows - 1) * gap + gap + px(4)
    end
    -- each trend tapped: its chart (A.trendView)
    if not env.sample then
        A.state["trends_list_" .. tostring(env.name or "trends")] = list
        for _, rg in ipairs(c._trend_tiles or {}) do c:region(rg[1], rg[2], rg[3], rg[4], rg[5]) end
    end
    return c
end

function P.trends.tap(env, region)
    local id = type(region) == "string" and region:match("^trend:(.+)$")
    local list = A.state["trends_list_" .. tostring(env.name or "trends")]
    if id and type(list) == "table" then
        for i, it in ipairs(list) do
            if it.id == id then return A.trendView(env, list, i) end
        end
    end
    D.dispatch(env.cfg("tap", "reading_progress"))
end

-- A trend tapped: a card over the screen with what it means, its year week
-- by week (books: month by month) with the last 90 days' average and the
-- year's, the two figures, arrows through the other trends, and a button for
-- KOReader's reading progress. With too little history yet: the chart of
-- what there is, and a note.
function A.trendView(env, list, i)
    local sheet = A.sheet and A.sheet()
    if not sheet then return D.dispatch(env.cfg("tap", "reading_progress")) end
    local tone = A.tone("ink")
    local cols = trendColours(env.tone or tone)
    local colour = {}
    for k, def in ipairs(D.TREND_DEFS) do colour[def.id] = cols[k] end
    local function chevron(c, cx, cy, r, dir, lw, col)
        c:polyline({ cx - dir * r * 0.5, cy - r, cx + dir * r * 0.5, cy, cx - dir * r * 0.5, cy + r }, lw, col)
    end
    local function draw(self, w)
        local s = w / 900
        local function px(v) return max(1, floor(v * s + 0.5)) end
        local it = list[self.i]
        local n = #list
        local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
        local rule = A.mix(tone.fg, tone.bg, 0.8)
        local col = colour[it.id] or tone.accent
        local pad = px(34)
        local head_h = px(96)
        local chart_h = px(420)
        local stats_h = px(170)
        local pager_h = n > 1 and px(100) or 0
        local act_h = px(110)
        -- what it means, in a sentence (and its hint, when it's down)
        local line, hint
        local fmt = function(v) return trendValue(it, v) .. " " .. it.unit end
        if it.group == "more" then
            line = T("Still needs more data for a full 90-day average")
        elseif it.ratio and it.ratio >= 0.97 and it.ratio <= 1.03 then
            line = A.tr(T("Holding steady: %1 lately, %2 over the year"), fmt(it.recent), fmt(it.base))
        elseif it.group == "keep" then
            line = A.tr(T("Up: %1 lately, against %2 over the year"), fmt(it.recent), fmt(it.base))
        else
            line = A.tr(T("Down: %1 lately, against %2 over the year"), fmt(it.recent), fmt(it.base))
            hint = it.hint
        end
        local tw = w - 2 * pad
        local probe = A.canvas{ w = w, h = px(10), tone = tone }
        local t_line_p = probe:textbox(line, px(28), tw, 3, { bold = true })
        local t_hint_p = hint and probe:textbox(hint, px(24), tw, 2, {}) or nil
        local text_h = px(24) + t_line_p.h + (t_hint_p and (px(8) + t_hint_p.h) or 0) + px(12)
        local h = head_h + text_h + chart_h + stats_h + pager_h + act_h + px(16)
        local c = A.canvas{ w = w, h = h, tone = tone, radius = px(28), border_w = max(2, px(3)) }
        -- the heading, and the X
        c:label(it.name, px(34), w / 2, head_h / 2, { bold = true, anchor = "c", valign = "mid", max_w = w - 2 * px(110) })
        local xr = px(20)
        local xc, yc = w - pad - xr, head_h / 2
        local lw = max(2, px(4))
        c:polyline({ xc - xr, yc - xr, xc + xr, yc + xr }, lw, tone.fg)
        c:polyline({ xc - xr, yc + xr, xc + xr, yc - xr }, lw, tone.fg)
        c:region("close", xc - xr * 2.5, 0, xr * 5, head_h)
        c:rect(pad, head_h - 1, w - 2 * pad, max(1, px(2)), rule)
        local ty = head_h + px(24)
        local t_line = c:textbox(line, px(28), tw, 3, { bold = true, color = it.group == "more" and tone.fg or col })
        c:put(t_line, pad, ty)
        ty = ty + t_line.h
        if hint then
            local t_hint = c:textbox(hint, px(24), tw, 2, { color = muted })
            c:put(t_hint, pad, ty + px(8))
        end
        -- the chart: a bar a week (a month for books); the last 90 days in the
        -- trend's colour, the rest paler; the two averages as lines
        local cy0 = head_h + text_h
        local series, blk = D.trendSeries(it.id)
        series = series or {}
        local first = 1
        while first <= #series and (series[first].len or 0) == 0 do first = first + 1 end
        local bars = {}
        for k = first, #series do bars[#bars + 1] = series[k] end
        local ax_l, ax_r = pad + px(70), w - pad
        local top_y, base_y = cy0 + px(20), cy0 + chart_h - px(80)
        local hi = 0
        for _, b in ipairs(bars) do hi = max(hi, b.v or 0) end
        hi = max(hi, it.recent or 0, it.base or 0)
        if hi <= 0 then hi = 1 end
        hi = hi * 1.12
        local function yof(v) return base_y - (base_y - top_y) * (v / hi) end
        c:rect(ax_l, base_y, ax_r - ax_l, max(1, px(2)), muted)
        c:label(trendValue(it, hi / 1.12), px(20), ax_l - px(10), yof(hi / 1.12), { anchor = "r", valign = "mid", color = muted })
        c:label("0", px(20), ax_l - px(10), base_y, { anchor = "r", valign = "mid", color = muted })
        if #bars == 0 then
            c:label(T("Nothing read yet"), px(26), (ax_l + ax_r) / 2, (top_y + base_y) / 2, { anchor = "c", valign = "mid", color = muted })
        else
            local nb = #series
            local slot = (ax_r - ax_l) / nb
            local bw = max(2, floor(slot * 0.7))
            local recent_from = nb - math.ceil((D.TREND_RECENT or 90) / (blk or 7)) + 1
            local pale = A.mix(col, tone.bg, 0.6)
            local last_m
            for k = first, nb do
                local b = series[k]
                local x = floor(ax_l + (k - 1) * slot + (slot - bw) / 2)
                local v = b.v or 0
                if v > 0 then
                    local y = floor(yof(v))
                    c:rect(x, y, bw, max(1, base_y - y), k >= recent_from and col or pale)
                end
                -- the months along the bottom, under the first bar of each
                local m = tonumber(os.date("%m", b.from_t + floor(blk / 2) * 86400))
                if m ~= last_m and (last_m ~= nil or blk >= 30) then
                    local mt = os.time{ year = 2001, month = m, day = 15, hour = 12 }
                    local name = A.date("%b", mt)
                    -- (a letter where three won't fit between months)
                    if slot * (30 / blk) < px(64) then name = name:sub(1, 1) end
                    c:label(name, px(19), x + bw / 2, base_y + px(10), { anchor = "c", color = muted })
                end
                last_m = m
            end
            -- the year's average across it all, the last 90 days' across theirs
            if it.base and it.base > 0 then
                local y = floor(yof(it.base))
                local dash = px(14)
                local xx = ax_l
                while xx < ax_r do
                    c:rect(floor(xx), y - max(1, px(1)), min(dash, ax_r - xx), max(2, px(3)), tone.fg)
                    xx = xx + dash * 1.8
                end
            end
            if it.recent and it.recent > 0 then
                local y = floor(yof(it.recent))
                local x0 = floor(ax_l + (math.max(first, recent_from) - 1) * slot)
                c:rect(x0, y - max(1, px(2)), ax_r - x0, max(3, px(5)), col)
            end
            -- the key
            local ky = base_y + px(56)
            local kx = ax_l
            c:rect(kx, ky - px(2), px(34), max(3, px(5)), col)
            local t1 = c:text(T("Last 90 days"), px(20), { color = muted })
            c:put(t1, kx + px(44), ky, "l", "mid")
            kx = kx + px(44) + t1.w + px(34)
            for d = 0, 1 do c:rect(kx + d * px(22), ky - px(1), px(12), max(2, px(3)), tone.fg) end
            local t2 = c:text(T("Your year"), px(20), { color = muted })
            c:put(t2, kx + px(44), ky, "l", "mid")
        end
        -- the two figures
        local sy = cy0 + chart_h
        c:rect(pad, sy, w - 2 * pad, max(1, px(2)), rule)
        local cells = { { trendValue(it, it.recent), T("Last 90 days") }, { trendValue(it, it.base), T("Last 365 days") } }
        local cw = (w - 2 * pad) / #cells
        for k, cell in ipairs(cells) do
            local ccx = pad + cw * (k - 0.5)
            local t_v = c:text(cell[1], px(42), { bold = true, color = k == 1 and col or tone.fg, max_w = cw - px(16) })
            local t_u = c:text(it.unit, px(20), { bold = true, caps = true, color = muted, max_w = cw - px(16) })
            local t_l = c:text(cell[2], px(24), { color = muted, max_w = cw - px(16) })
            local vy = sy + (stats_h - t_v.h - t_u.h - px(10) - t_l.h) / 2
            c:put(t_v, ccx, vy, "c")
            c:put(t_u, ccx, vy + t_v.h + px(2), "c")
            c:put(t_l, ccx, vy + t_v.h + t_u.h + px(10), "c")
            if k > 1 then c:rect(floor(pad + cw * (k - 1)), sy + px(22), max(1, px(2)), stats_h - px(44), rule) end
        end
        -- ‹  2 of 6  ›
        if n > 1 then
            local py = sy + stats_h
            c:rect(pad, py, w - 2 * pad, max(1, px(2)), rule)
            local mid = py + pager_h / 2
            c:label(A.tr("%1 of %2", self.i, n), px(28), w / 2, mid, { bold = true, anchor = "c", valign = "mid" })
            local bwd, bh = px(120), px(64)
            local r = px(16)
            local alw = max(2, px(5))
            for _, b in ipairs({ { "prev", pad, -1, self.i > 1 }, { "next", w - pad - bwd, 1, self.i < n } }) do
                local id, bx, dir, on = b[1], b[2], b[3], b[4]
                local bcol = on and tone.fg or A.mix(tone.fg, tone.bg, 0.7)
                c:frame(bx, mid - bh / 2, bwd, bh, bh / 2, max(1, px(2)), bcol, tone.bg)
                chevron(c, bx + bwd / 2, mid, r, dir, alw, bcol)
                c:region(id, bx - px(10), py, bwd + px(20), pager_h)
            end
        end
        -- KOReader's reading progress
        local ay = sy + stats_h + pager_h
        c:rect(pad, ay, w - 2 * pad, max(1, px(2)), rule)
        local bh = px(70)
        local bwd = min(w - 2 * pad, px(420))
        local bx, by = floor((w - bwd) / 2), ay + floor((act_h - bh) / 2)
        c:frame(bx, by, bwd, bh, bh / 2, max(2, px(3)), tone.fg, tone.bg)
        c:label(T("Reading progress"), px(24), w / 2, by + bh / 2, { bold = true, anchor = "c", valign = "mid", max_w = bwd - px(24) })
        c:region("progress", bx, by, bwd, bh)
        return c
    end
    local function turn(self, step)
        local to = self.i + step
        if to < 1 or to > #list then return end
        self.i = to
        self:refresh()
    end
    return sheet{
        i = i or 1, draw = draw,
        on_tap = function(self, region)
            if region == "prev" then return turn(self, -1) end
            if region == "next" then return turn(self, 1) end
            if region == "progress" then
                self:close()
                require("ui/uimanager"):nextTick(function() D.dispatch(env.cfg("tap", "reading_progress")) end)
            end
        end,
        on_swipe = function(self, dir)
            if dir == "west" then turn(self, 1) elseif dir == "east" then turn(self, -1) end
        end,
    }
end

-- ════════════════════════════════════════════════════════════════════════════
-- Monthly challenge: one goal for the month, as a single ring
-- ════════════════════════════════════════════════════════════════════════════

P.challenge = {
    does = T("opens the reading calendar"),
    title = T("Monthly challenge"), tone = "ink", ratio = 0.61, ratio_narrow = 0.61,
    summary = T("One goal for the month, picked from your last three months or set by you. Needs the statistics plugin."),
}

local SAMPLE_CHALLENGE = {
    metric = "pages", target = 6000, done = 4210, frac = 4210 / 6000, n_days = 31, day = 18, left_days = 13,
    remaining = 1790, per_day = 128, complete = false, on_pace = true, auto_metric = true, auto_target = true,
}

-- ─── the challenge as a flower ───────────────────────────────────────────────
local PINK = { 246, 166, 200 }
local function flowerLook(tone)
    if tone.dark then
        return { fills = { { 255, 120, 180 }, { 255, 152, 200 }, { 255, 188, 216 }, { 255, 92, 160 } },
            line = { 255, 112, 176 }, empty_line = A.mix(tone.bg, PINK, 0.45), empty = A.mix(tone.bg, PINK, 0.14),
            leaf = { 104, 172, 104 }, leaf_line = { 156, 216, 150 }, sparkle = { 255, 210, 90 } }, { 255, 136, 187 }
    end
    return { fills = { { 222, 84, 148 }, { 236, 126, 176 }, PINK, { 196, 40, 112 } },
        line = { 190, 50, 120 }, empty_line = { 236, 170, 200 }, empty = A.mix(tone.bg, PINK, 0.16),
        leaf = { 120, 178, 110 }, leaf_line = { 70, 128, 72 }, sparkle = { 236, 170, 30 } }, { 190, 50, 120 }
end
local function flowerOn() return A.get("challenge_style", "ring") == "flower" end
A.flowerLook = flowerLook

local function challengeGoal(ch)
    if ch.metric == "minutes" then
        if ch.target >= 120 then return T("Read ") .. figure(floor(ch.target / 6 + 0.5) / 10) .. T(" hours") end
        return T("Read ") .. ch.target .. T(" minutes")
    end
    if ch.metric == "days" then return T("Read on ") .. ch.target .. T(" days") end
    return T("Read ") .. A.thousands(ch.target) .. T(" pages")
end

local function challengeDone(ch)
    if ch.metric == "minutes" then return hoursText(ch.done * 60) .. T(" of ") .. hoursText(ch.target * 60) end
    if ch.metric == "days" then return ch.done .. T(" of ") .. ch.target .. T(" days") end
    return A.thousands(ch.done) .. T(" of ") .. A.thousands(ch.target)
end

local function challengeNeed(ch)
    if ch.complete then
        local over = ch.done - ch.target
        if over <= 0 then return T("Challenge complete!") end
        if ch.metric == "minutes" then return T("Done, ") .. hoursText(over * 60) .. T(" over") end
        if ch.metric == "days" then return T("Done, ") .. A.plural(over, "day", "days") .. T(" over") end
        return T("Done, ") .. A.thousands(over) .. T(" over")
    end
    if ch.metric == "days" then
        return T("Read on ") .. ch.remaining .. T(" of the ") .. (ch.left_days + 1) .. T(" days left")
    end
    if ch.metric == "minutes" then return A.fmtMinutes(math.ceil(ch.per_day)) .. T(" a day to go") end
    return A.plural(math.ceil(ch.per_day), "page", "pages") .. T(" a day to go")
end

function P.challenge.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 335)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local ch
    if env.sample then
        ch = SAMPLE_CHALLENGE
    else
        ch = D.challenge(env.refresh, env.cfg("metric", "auto"), tonumber(env.cfg("target", nil)))
    end
    if ch == false then
        return emptyState(env, c, s, T("Monthly challenge"), T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(30)
    local month = A.date("%B")
    local t_label = c:label(month .. T(" challenge"), fpx(22), pad, px(24), { bold = true, caps = true, color = tone.accent })
    if not ch then
        c:label("\xE2\x80\xA6", fpx(30), w / 2, h / 2, { anchor = "c", valign = "mid", color = tone.muted })
        return c
    end
    local right = ch.complete and T("Done") or (ch.left_days == 0 and T("Last day") or (A.plural(ch.left_days, "day", "days") .. T(" left")))
    local t_right = c:text(right, fpx(22), { bold = true, color = tone.label })
    if pad + t_label.w + px(16) + t_right.w <= w - pad then c:put(t_right, w - pad, px(24) + t_label.base, "r", "base") end

    local col = ({ pages = tone.series[1], minutes = tone.series[2], days = tone.series[3] })[ch.metric] or tone.accent
    local top = px(24) + t_label.h + px(10)
    local avail = h - top - px(22)
    local R = min(px(118), floor(avail / 2), floor(w * 0.24))
    local cx, cy = pad + R, top + floor(avail / 2)
    local pct = floor(ch.frac * 100 + 0.5)
    local flower = flowerOn()
    local CYr = not flower and cyLook("challenge_style", "reticle")
    local CYn = not flower and not CYr and cyLook("challenge_style", "neural")
    local ACh = not flower and not CYr and not CYn and acLook("challenge_style", "hourglass")
    local ACc = not flower and not CYr and not CYn and not ACh and acLook("challenge_style", "chess")
    local mate = false
    -- a downloaded style's own centrepiece (stylepacks.lua), in place of the plain ring
    local packed = not (flower or CYr or CYn or ACh or ACc) and A.packChallenge
        and A.packChallenge(c, cx, cy, R, min(1, ch.frac), tone, col)
    if packed then
        -- drawn; the percentage goes with the text beside it
    elseif flower then
        -- a peony coloured in petal by petal; the leaves reach a little past R
        local look
        look, col = flowerLook(tone)
        look.frac = ch.frac
        c:flower(cx, cy, floor(R * 0.9), look)
    elseif CYr then
        CYr.reticle(c, cx, cy, R, min(1, ch.frac), tone.track, col, tone.border or tone.muted)
        c:label(pct .. "%", fpx(30 * R / px(118)), cx, cy, { bold = true, anchor = "c", valign = "mid", color = tone.fg })
    elseif CYn then
        -- the signal moving through a neural network, link by link
        CYn.neural(c, cx - R, cy - R * 0.82, 2 * R, R * 1.64, min(1, ch.frac), tone.accent2, tone.accent, tone.track)
    elseif ACh then
        ACh.hourglass(c, cx, cy, floor(R * 1.9), min(1, ch.frac), tone)
    elseif ACc then
        -- your knight, one move for every 5%; checkmate at 100%
        local _, m = ACc.chess(c, cx - R, cy - R, 2 * R, min(1, ch.frac), tone)
        mate = m
    else
        local t = max(4, round(R * 0.25))
        c:ring(cx, cy, R, t, min(1, ch.frac), tone.track, col)
        c:label(pct .. "%", fpx(34 * R / px(118)), cx, cy, { bold = true, anchor = "c", valign = "mid", color = tone.fg })
    end

    local tx = cx + R + px(34)
    local room = w - pad - tx
    local lines = {
        { challengeGoal(ch), 30, tone.fg, true },
        { challengeDone(ch) .. ((flower or ACh or ACc or CYn or packed) and ("  \xC2\xB7  " .. pct .. "%") or ""), 24, col, true },
        { (mate and ch.done <= ch.target) and T("Checkmate!") or challengeNeed(ch), 21, ch.complete and col or tone.muted, true },
    }
    local status = (not ch.complete) and (ch.on_pace and T("On pace") or T("Behind pace")) or nil
    local size_k = 1
    local texts
    for _ = 1, 4 do
        texts = {}
        local widest = 0
        for i, l in ipairs(lines) do
            texts[i] = c:text(l[1], max(minFont(), floor(fpx(l[2]) * size_k)), { bold = l[4], color = l[3] })
            widest = max(widest, texts[i].w)
        end
        if widest <= room then break end
        size_k = size_k * max(0.6, room / widest)
    end
    local t_status
    if status then
        -- (the pill is the challenge's colour: dark text on a light one, as
        -- the days' white is on dark cards)
        t_status = c:text(status, max(minFont(), floor(fpx(20) * size_k)), { bold = true, caps = CYr and true or nil,
            color = ch.on_pace and ((A.luma(col) > 140) and { 0, 0, 0 } or { 255, 255, 255 }) or tone.fg })
    end
    local gap_l = px(10)
    local pill_h = t_status and (t_status.h + px(8)) or 0
    local n_lines = 3
    local function height()
        local hsum = 0
        for i = 1, n_lines do hsum = hsum + texts[i].h end
        return hsum + (n_lines - 1) * gap_l + (t_status and (pill_h + gap_l) or 0)
    end
    -- a short card: let the pace pill go, then the last line
    local room_h = h - top - px(12)
    if height() > room_h then t_status = nil end
    if height() > room_h then n_lines = 2 end
    local total = height()
    local y = max(top, cy - floor(total / 2))
    for i = 1, n_lines do
        c:put(texts[i], tx, y)
        y = y + texts[i].h + gap_l
    end
    if t_status then
        local pw = t_status.w + px(24)
        if CYr then
            CYr.cutRect(c, tx, y, pw + px(6), pill_h, pill_h * 0.4, ch.on_pace and col or tone.alert)
            pw = pw + px(6)
        else
            c:rrect(tx, y, pw, pill_h, pill_h / 2, ch.on_pace and col or tone.track)
        end
        c:put(t_status, tx + pw / 2, y + pill_h / 2, "c", "mid")
    end
    -- on a wide card: the running total against a straight line to the target
    local widest = 0
    for i = 1, 3 do widest = max(widest, texts[i].w) end
    local gx0 = tx + widest + px(60)
    local gx1 = w - pad
    if gx1 - gx0 >= px(240) and ch.series and #ch.series > 0 then
        local t_day = c:text("31", fpx(19), { bold = true })
        local gy0 = top + px(34)
        local gy1 = h - px(22) - t_day.h - px(8)
        local top_v = max(ch.target, ch.done) * 1.08
        local function X(d) return gx0 + (gx1 - gx0) * d / ch.n_days end
        local function Y(v) return gy1 - (gy1 - gy0) * v / top_v end
        c:rect(gx0, gy1, gx1 - gx0, max(1, px(2)), tone.track)
        local lw = max(2, px(3))
        local t_goal = c:text("goal", fpx(19), { bold = true, color = tone.label })
        dashed(c, gx0, gx1 - t_goal.w - px(10), floor(Y(ch.target)), max(1, px(2)), px(10), px(8), tone.label)
        c:put(t_goal, gx1, floor(Y(ch.target)), "r", "mid")
        -- the pace line: where the total should be by each day
        local pts = { X(0), Y(0), X(ch.n_days), Y(ch.target) }
        local n = 24
        local dash_pts = {}
        for k = 0, n do
            local f = k / n
            dash_pts[#dash_pts + 1] = pts[1] + (pts[3] - pts[1]) * f
            dash_pts[#dash_pts + 1] = pts[2] + (pts[4] - pts[2]) * f
        end
        for k = 1, #dash_pts - 2, 4 do
            c:polyline({ dash_pts[k], dash_pts[k + 1], dash_pts[k + 2], dash_pts[k + 3] }, max(1, px(2)), tone.label)
        end
        local line = { X(0), Y(0) }
        for d = 1, #ch.series do
            line[#line + 1] = X(d)
            line[#line + 1] = Y(ch.series[d])
        end
        if cozyOn() then
            hill(c, line, floor(gy1), A.mix(tone.bg, col, tone.dark and 0.3 or 0.16))
            c:polyline(line, lw, col)
            c:sprite(X(#ch.series), Y(ch.series[#ch.series]), max(px(26), px(30)), 0, bloomParts(gardenLook(tone)),
                { lw = max(1, px(2)) })
        elseif neonOn() then
            c:polyline(line, lw, col)
            neonOn().diamond(c, X(#ch.series), Y(ch.series[#ch.series]), max(4, px(11)), col)
        elseif candlesOn() then
            local floor_line = {}
            for i = 1, #line do floor_line[i] = line[i] end
            candlesOn().hatch(c, floor_line, floor(gy1), col, 1)
            c:polyline(line, lw, col)
            c:disc(X(#ch.series), Y(ch.series[#ch.series]), max(3, px(8)), col)
            c:disc(X(#ch.series), Y(ch.series[#ch.series]), max(1.5, px(4)), tone.bg)
        else
            c:polyline(line, lw, col)
            c:disc(floor(X(#ch.series)), floor(Y(ch.series[#ch.series])), max(3, px(7)), col)
        end
        c:label("1", fpx(19), gx0, gy1 + px(8), { bold = true, color = tone.label })
        c:label(tostring(ch.n_days), fpx(19), gx1, gy1 + px(8), { bold = true, anchor = "r", color = tone.label })
    end
    return c
end

function P.challenge.tap(env)
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Finish forecast: when the books in progress will be done at your pace
-- ════════════════════════════════════════════════════════════════════════════

P.forecast = {
    does = T("opens the book tapped"),
    title = T("Finish forecast"), tone = "ink", ratio = 0.61, ratio_narrow = 0.61,
    summary = T("When you'll finish the books you're reading at your recent pace, and where your year is heading."),
}

local function whenText(fc)
    if not fc then return "\xE2\x80\x93", T("Read a little to get a forecast") end
    if fc.days <= 0 then return T("Today"), T("at your pace") end
    if fc.days == 1 then return T("Tomorrow"), T("at your pace") end
    return A.date("%b", fc.when) .. " " .. tonumber(os.date("%d", fc.when)), T("in ") .. fc.days .. T(" days")
end

-- ─── the forecast as a desk calendar ─────────────────────────────────────────
-- The Calendar look: the finish date on a little tear-off calendar page,
-- the day circled with a heart, washi tape at the top; the other books get a
-- date sticker each.

local function calendarPageOn() return A.get("forecast_look", "plain") == "calendar" end
local function calPage(c, x, y, pw, ph, when, px, fpx, tone)
    local paper = { 255, 254, 250 }
    local band = { 232, 98, 142 }
    local fill, line = cozyHeart(tone)
    c:rrect(x + max(2, px(4)), y + max(2, px(5)), pw, ph, px(8), A.mix(tone.bg, { 0, 0, 0 }, tone.dark and 0.5 or 0.16))
    c:rrect(x, y, pw, ph, px(8), paper)
    local bh = floor(ph * 0.28)
    c:rrect(x, y, pw, bh, px(8), band, paper)
    c:rect(x, y + bh - px(8), pw, px(8), band)
    -- the tear line under the month
    local dash = max(2, px(5))
    for xx = x + px(6), x + pw - px(6) - dash, dash * 2 do c:rect(xx, y + bh + px(4), dash, max(1, px(2)), { 214, 210, 200 }) end
    c:label(A.upper(A.date("%b", when)), floor(bh * 0.62), x + pw / 2, y + bh / 2,
        { bold = true, anchor = "c", valign = "mid", color = { 255, 255, 255 } })
    -- the day, circled with a heart
    local cy = y + bh + (ph - bh) * 0.52
    local hs = min(pw * 0.86, (ph - bh) * 0.96)
    c:heart(x + pw / 2, cy, hs, hs, { outer = 0, line = fill, track = paper, t = max(2, px(4)) })
    local t_day = c:text(tostring(tonumber(os.date("%d", when))), floor((ph - bh) * 0.42), { bold = true, color = { 40, 40, 40 } })
    c:put(t_day, x + pw / 2, cy - (ph - bh) * 0.04, "c", "mid")
    -- washi tape across the top left corner
    c:sprite(x + pw * 0.08, y + pw * 0.06, pw * 0.55, math.rad(-40),
        { { "r", 0, 0, 0.5, 0.14, 0, 0.02, { 200, 232, 218 }, { 150, 200, 178 } } }, { lw = 1 })
    return line
end
local function dateSticker(c, xr, cy, txt, i, fpx, px, tone)
    local t = c:text(txt, fpx(21), { bold = true, color = { 50, 50, 50 } })
    local sw, sh = t.w + px(20), t.h + px(6)
    local col = spineColour(i, { dark = false, bg = tone.bg })
    c:rrect(xr - sw + px(2), cy - sh / 2 + px(3), sw, sh, sh * 0.3, A.mix(tone.bg, { 0, 0, 0 }, tone.dark and 0.5 or 0.14))
    c:frame(xr - sw, cy - sh / 2, sw, sh, sh * 0.3, 1, A.mix(col, { 0, 0, 0 }, 0.25), col)
    c:put(t, xr - sw / 2, cy, "c", "mid")
    return sw
end

function P.forecast.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 335)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local books, avg, pace
    if env.sample then
        books = SAMPLE_READING
        avg = { secs = 6420, pages = 312 }
        pace = { done = 29, projected = 36, goal = 36 }
    else
        books = D.reading(3)
        local st = D.stats(env.refresh)
        avg = D.recentAverage(st)
        pace = D.yearPace(D.year(env.refresh))
    end
    if #books == 0 then
        return emptyState(env, c, s, T("Finish forecast"), T("Nothing in progress"),
            T("Open a book and its finish date shows here."))
    end
    local pad = px(30)
    local t_label = c:label(T("Finish forecast"), fpx(22), pad, px(24), { bold = true, caps = true, color = tone.accent })
    if avg.secs > 0 then
        local t_rate = c:text(T("at ") .. A.fmtMinutes(avg.secs / 60) .. T(" a day"), fpx(20), { bold = true, color = tone.label })
        if pad + t_label.w + px(16) + t_rate.w <= w - pad then c:put(t_rate, w - pad, px(24) + t_label.base, "r", "base") end
    end
    local top = px(24) + t_label.h + px(12)
    -- the year's pace along the bottom
    local foot_h = 0
    if pace and pace.projected then
        local txt = T("On pace for ") .. A.plural(pace.projected, "book", "books") .. T(" this year")
        local t_f = c:text(txt, fpx(21), { bold = true, color = tone.fg, max_w = w - 2 * pad })
        foot_h = t_f.h + px(14)
        c:put(t_f, pad, h - px(20) - t_f.h)
        if pace.goal and pace.projected >= pace.goal then
            local t_g = c:text(T("goal ") .. pace.goal, fpx(21), { bold = true, color = tone.accent2 })
            if pad + t_f.w + px(14) + t_g.w <= w - pad then c:put(t_g, w - pad, h - px(20) - t_f.h, "r") end
        end
    end
    local area_h = h - top - px(20) - foot_h
    local files = {}
    local count = A.clamp(tonumber(env.cfg("count", 3)) or 3, 1, 3)
    local others = min(#books - 1, count - 1)
    local wide = (w / h) >= 2.0 and others > 0
    local main_w = wide and floor((w - 2 * pad) * 0.5) or (w - 2 * pad)
    local row_h = px(48)
    -- the first book large: cover, title, the date
    local main = books[1]
    local fc = D.forecastFor(main, avg)
    local big, small = whenText(fc)
    -- the Countdown look: "T-8" big, and the date under it in red
    local CYc = cyLook("forecast_look", "countdown")
    if CYc and fc then big, small = "T-" .. max(0, fc.days), big end
    -- the Almanac look: the finish date written out, "Tuesday, 3 November"
    local ACf = not CYc and acLook("forecast_look", "almanac")
    if ACf and fc then big = A.date("%A", fc.when) .. ", " .. tonumber(os.date("%d", fc.when)) .. " " .. A.date("%B", fc.when) end
    local cov_h = min(area_h, floor(main_w * 0.3 * 1.5))
    local cov_w = floor(cov_h / 1.5)
    local room = main_w - cov_w - px(22)
    local t_title = c:textbox(main.title or "", fpx(26), room, 2, { bold = true, color = tone.fg })
    local t_big = (ACf and fc) and c:textbox(big, fpx(30), room, 2, { serif = true, italic = true, color = tone.fg })
        or c:text(big, fpx(CYc and 54 or 46), { bold = true, color = tone.accent, max_w = room })
    local t_small = c:text(small, fpx(CYc and 23 or 21), { bold = true, caps = CYc and true or nil,
        color = (CYc and fc) and tone.alert or (ACf and fc) and tone.accent or tone.muted, max_w = room })
    local block = t_title.h + px(6) + t_big.h + t_small.h
    local cal = not CYc and not ACf and calendarPageOn() and fc ~= nil
    local page_h = cal and min(px(150), floor(area_h - t_title.h - px(14))) or 0
    if cal and page_h < px(70) then cal = false end
    if cal then block = t_title.h + px(14) + page_h end
    local small_n = 0
    if not wide and others > 0 then
        small_n = A.clamp(floor((area_h - block - px(10)) / row_h), 0, others)
    end
    local main_h = area_h - small_n * row_h
    cov_h = min(cov_h, main_h)
    cov_w = floor(cov_h / 1.5)
    local cy0 = top + floor((main_h - cov_h) / 2)
    if ACf then
        ACf.frameCover(c, main.fp, pad, cy0, cov_w, cov_h, { title = main.title })
    elseif CYc then
        CYc.cover(c, main.fp, pad, cy0, cov_w, cov_h, { title = main.title })
    else
        c:cover(main.fp, pad, cy0, cov_w, cov_h, { title = main.title, edge = tone.border or tone.bg })
    end
    files[1] = main.fp or false
    local tx = pad + cov_w + px(22)
    local y = top + max(0, floor((main_h - block) / 2))
    c:put(t_title, tx, y)
    if cal then
        -- the date on a tear-off page, the weekday and "in 7 days" beside it
        y = y + t_title.h + px(14)
        page_h = min(page_h, main_h - (y - top))
        local page_w = floor(page_h * 0.88)
        calPage(c, tx, y, page_w, page_h, fc.when, px, fpx, tone)
        local sx = tx + page_w + px(20)
        local sroom = main_w - (sx - pad)
        if sroom > px(60) then
            local wd = fc.days <= 0 and T("Today") or (fc.days == 1 and T("Tomorrow") or A.date("%A", fc.when))
            local t_wd = c:text(wd, fpx(30), { bold = true, color = tone.accent, max_w = sroom })
            local t_in = c:text(small, fpx(21), { bold = true, color = tone.muted, max_w = sroom })
            local by_ = y + floor((page_h - t_wd.h - t_in.h) / 2)
            c:put(t_wd, sx, by_)
            c:put(t_in, sx, by_ + t_wd.h)
        end
    else
        y = y + t_title.h + px(6)
        c:put(t_big, tx, y)
        c:put(t_small, tx, y + t_big.h - floor(t_big.h * 0.08))
        if ACf and fc and y + t_big.h + t_small.h + fpx(14) < top + main_h then
            ACf.ornament(c, tx + fpx(26), y + t_big.h + t_small.h + fpx(6), fpx(14), ACf.brass(tone))
        end
    end
    c:region("book:1", pad, top, main_w, main_h, px(4))
    -- the others, one line each: under the first, or beside it on a wide card
    local lx, lw, ly
    if wide then
        lx = pad + main_w + px(36)
        lw = w - pad - lx
        small_n = A.clamp(floor(area_h / row_h), 0, others)
        ly = top + floor((area_h - small_n * row_h) / 2)
    else
        lx, lw, ly = pad, w - 2 * pad, top + main_h
    end
    for i = 2, 1 + small_n do
        local b = books[i]
        local f2 = D.forecastFor(b, avg)
        local d_txt = f2 and (whenText(f2)) or "\xE2\x80\x93"
        if CYc and f2 then d_txt = "T-" .. max(0, f2.days) end
        local t_d = c:text(d_txt, fpx(22), { bold = true, color = CYc and tone.accent2 or tone.accent })
        local d_w = t_d.w
        if not CYc and not ACf and calendarPageOn() and f2 then d_w = c:text(d_txt, fpx(21), { bold = true }).w + px(20) end
        local t_n = c:text(b.title or "", fpx(22), { color = tone.fg, max_w = lw - d_w - px(20) })
        if not wide or i > 2 then c:rect(lx, ly, lw, max(1, px(2)), tone.track) end
        c:put(t_n, lx, ly + row_h / 2, "l", "mid")
        if not CYc and not ACf and calendarPageOn() and f2 then
            dateSticker(c, lx + lw, ly + row_h / 2, d_txt, i, fpx, px, tone)
        else
            c:put(t_d, lx + lw, ly + row_h / 2, "r", "mid")
        end
        files[i] = b.fp or false
        c:region("book:" .. i, lx, ly, lw, row_h)
        ly = ly + row_h
    end
    if not env.sample then A.state.forecast_files = files end
    return c
end

function P.forecast.tap(env, region)
    local i = region and tonumber(region:match("^book:(%d+)$"))
    local fp = i and A.state.forecast_files and A.state.forecast_files[i]
    if fp then D.openBook(env.ctx, fp) end
end

-- ════════════════════════════════════════════════════════════════════════════
-- Control centre: buttons for any action, and the front light
-- ════════════════════════════════════════════════════════════════════════════

P.control = {
    does = T("nothing (each button runs its own action)"),
    title = T("Control centre"), tone = "ink", ratio = 0.3, ratio_narrow = 0.62,
    summary = T("Buttons for any action you choose, with brightness and warmth. Works offline."),
}

local G = {
    wifi = "\xEE\xB2\xA8", night = "\xEE\xB2\x93", bulb = "\xEE\xB7\xA6", rotate = "\xEE\xAD\xB4",
    calendar = "\xEE\x9F\xAC", sleep = "\xEE\xAE\xB1", search = "\xEE\xA9\x88", sun = "\xEE\x9F\x9F",
    flame = "\xEF\x92\x90", puzzle = "\xEE\xAC\xB0",
}
A.GLYPH = G

A.CONTROL_DEFAULTS = {
    { label = T("Wi-Fi"), icon = G.wifi, action = { toggle_wifi = true } },
    { label = T("Night mode"), icon = G.night, action = { night_mode = true } },
    { label = T("Light"), icon = G.bulb, action = { toggle_frontlight = true } },
    { label = T("Rotate"), icon = G.rotate, action = { toggle_rotation = true } },
    { label = T("Calendar"), icon = G.calendar, action = { stats_calendar_view = true } },
    { label = T("Sleep"), icon = G.sleep, action = { suspend = true } },
    { label = T("Search"), icon = G.search, action = { file_search = true } },
    { label = T("Light settings"), icon = G.sun, action = { show_frontlight_dialog = true } },
}

--- The buttons the card shows: what was set for each slot, else the default.
function A.controlButtons(count)
    count = A.clamp(tonumber(count) or 6, 1, 8)
    local saved = A.get("control_buttons", nil)
    local out = {}
    for i = 1, count do
        local e = type(saved) == "table" and saved[i] or nil
        if type(e) ~= "table" or not (type(e.action) == "table" or type(e.qa) == "string" or type(e.plugin) == "table"
                or type(e.menu_path) == "table" or e.internal) then
            e = A.CONTROL_DEFAULTS[i]
        end
        out[i] = e
    end
    return out
end

function A.setControlButton(i, entry)
    local saved = A.get("control_buttons", nil)
    local list = {}
    if type(saved) == "table" then for k = 1, 8 do list[k] = saved[k] or false end end
    for k = 1, 8 do if list[k] == nil then list[k] = false end end
    list[i] = entry or false
    A.set("control_buttons", list)
end

-- A glyph, as large as fits a size x size box, centred on (cx, cy).
local function glyphAt(c, glyph, size, cx, cy, col)
    -- a glyph's ink is smaller than its line box, so size it by its width
    local g = (glyph and glyph ~= "") and glyph or G.puzzle
    local t = c:text(g, size, { symbol = true, color = col })
    if t.w > size * 1.05 then
        t = c:text(g, max(8, floor(size * size / t.w)), { symbol = true, color = col })
    end
    c:put(t, cx, cy, "c", "mid")
end

-- The buttons and the light bars, drawn inside (x0, y0, W, Hh) of canvas c.
-- o = { count, brightness, warmth, prefix (for tap regions), compact }
local function controlPanel(c, env, x0, y0, W, Hh, px, fpx, tone, o)
    local count = A.clamp(tonumber(o.count) or 6, 1, 8)
    local buttons = A.controlButtons(count)
    local light = env.sample and { has_light = true, has_warmth = true, level = 50, warmth = 30, on = true } or D.light()
    local prefix = o.prefix or ""
    local sliders = {}
    if light.has_light and o.brightness then
        sliders[#sliders + 1] = { id = "bright", glyph = G.sun, value = light.on and light.level or 0, col = tone.accent }
    end
    if light.has_warmth and o.warmth then
        -- warmth in a warm colour: orange, or red when orange already leads
        local fam = A.ACCENTS[(A.accentIds()) == "orange" and "red" or "orange"]
        sliders[#sliders + 1] = { id = "warm", glyph = G.flame, value = light.warmth,
            col = tone.dark and fam.bright or fam.deep }
    end
    local sgap = px(14)
    local slider_h = 0
    if #sliders > 0 then
        slider_h = o.compact and A.clamp(floor(Hh * 0.2), px(40), px(58)) or max(px(48), floor(Hh * 0.17))
    end
    -- a small panel keeps its buttons first and lets the bars go
    local min_btn = px(o.compact and 64 or 80)
    while #sliders > 0 and Hh - #sliders * (slider_h + sgap) < min_btn do table.remove(sliders) end
    local btn_h = Hh - #sliders * (slider_h + sgap)
    -- buttons: one row when it is wide enough, else two; in a small panel,
    -- as many as fit
    local min_cell = px(o.compact and 96 or 120)
    local per_row, rows = count, 1
    if W / count < min_cell or btn_h > W / count * 2.2 then
        rows = (btn_h >= 2 * min_btn) and 2 or 1
        per_row = math.ceil(count / rows)
    end
    if o.compact then
        per_row = A.clamp(min(per_row, floor(W / min_cell)), 1, 8)
        count = min(count, per_row * rows)
        rows = math.ceil(count / per_row)
    end
    local cell_w = W / per_row
    local row_h = floor((btn_h - (rows - 1) * px(10)) / rows)
    local t_lab = c:text("Ag", fpx(19), { bold = true })
    local label_h = t_lab.h
    local b = floor(min(cell_w * 0.78, row_h - label_h - px(6)))
    local show_labels = b >= px(40)
    if not show_labels then b = floor(min(cell_w * 0.78, row_h)) end
    b = max(16, b)
    local tile = A.mix(tone.bg, tone.fg, tone.dark and 0.16 or 0.08)
    for i = 1, count do
        local e = buttons[i]
        local r_i = floor((i - 1) / per_row)
        local c_i = (i - 1) % per_row
        local n_in_row = (r_i == rows - 1) and (count - per_row * (rows - 1)) or per_row
        local row_w = n_in_row * cell_w
        local cx = x0 + (W - row_w) / 2 + (c_i + 0.5) * cell_w
        local block = b + (show_labels and (px(6) + label_h) or 0)
        local by = y0 + r_i * (row_h + px(10)) + floor((row_h - block) / 2)
        local on = (not env.sample) and D.toggleState(e) or nil
        -- a picture of the reader's own: just the picture, the size of the
        -- whole button, with no tile behind it. Otherwise the tile and icon.
        local drawn = e.image and c:image(e.image, cx - b / 2, by, b, b)
        if not drawn then
            c:rrect(floor(cx - b / 2), by, b, b, floor(b * 0.28), on and tone.btn or tile)
            glyphAt(c, e.icon or "", floor(b * 0.62), cx, by + b / 2, on and tone.btn_fg or tone.fg)
        end
        if show_labels then
            -- a picture has no tile to light up: its name takes the accent while it's on
            c:label(e.label or "", fpx(19), cx, by + b + px(6), { bold = true, anchor = "c",
                color = (drawn and on) and tone.btn or tone.label, max_w = cell_w - px(6) })
        end
        c:region(prefix .. "btn:" .. i, cx - cell_w / 2, by - px(4), cell_w, block + px(8))
    end
    -- the light: an icon, minus, ten steps, plus, the level
    local sy = y0 + Hh - #sliders * (slider_h + sgap) + sgap
    local right = x0 + W
    for _, sl in ipairs(sliders) do
        local mid = sy + slider_h / 2
        local ib = slider_h
        glyphAt(c, sl.glyph, floor(ib * 0.72), x0 + ib / 2, mid, sl.col)
        local t_val = c:text("100%", fpx(24), { bold = true })
        local val_w = t_val.w
        local bsz = floor(slider_h * 0.8)
        local x = x0 + ib + px(12)
        -- a narrow panel: the level goes first, then the minus and plus
        local show_val, show_pm = true, true
        if right - x - 2 * bsz - val_w - px(56) < px(120) then show_val = false; val_w = 0 end
        if right - x - 2 * bsz - px(42) < px(100) then show_pm = false; bsz = 0 end
        local function roundBtn(bx, sign, id)
            c:disc(bx + bsz / 2, mid, bsz / 2, tile)
            local a = bsz * 0.22
            local lw = max(2, floor(bsz * 0.09))
            c:rect(floor(bx + bsz / 2 - a), floor(mid - lw / 2), floor(2 * a), lw, tone.fg)
            if sign > 0 then c:rect(floor(bx + bsz / 2 - lw / 2), floor(mid - a), lw, floor(2 * a), tone.fg) end
            c:region(prefix .. sl.id .. ":" .. id, bx, sy, bsz, slider_h, px(4))
        end
        if show_pm then roundBtn(x, -1, "-") end
        local seg_x0 = x + (show_pm and (bsz + px(14)) or 0)
        local plus_x = right - (show_val and (val_w + px(14)) or 0) - bsz
        if show_pm then roundBtn(plus_x, 1, "+") end
        local seg_x1 = plus_x - (show_pm and px(14) or 0)
        local n = 10
        local sgap2 = max(2, px(6))
        local seg_w = (seg_x1 - seg_x0 - (n - 1) * sgap2) / n
        local seg_h = max(6, floor(slider_h * 0.42))
        local lit = floor(sl.value / 10 + 0.5)
        if seg_w >= 2 then
            for k = 1, n do
                local sx0 = floor(seg_x0 + (k - 1) * (seg_w + sgap2))
                local sx1 = floor(seg_x0 + (k - 1) * (seg_w + sgap2) + seg_w)
                c:rrect(sx0, floor(mid - seg_h / 2), max(2, sx1 - sx0), seg_h, floor(seg_h / 3), k <= lit and sl.col or tone.track)
                c:region(prefix .. sl.id .. ":" .. k, sx0 - sgap2 / 2, sy, (sx1 - sx0) + sgap2, slider_h)
            end
        end
        if show_val then
            c:label(sl.value .. "%", fpx(24), right, mid, { bold = true, anchor = "r", valign = "mid", color = tone.fg })
        end
        sy = sy + slider_h + sgap
    end
end

-- A tap on a Control centre button or light step (region without prefix).
local function controlTap(env, region, count)
    if type(region) ~= "string" then return end
    local i = tonumber(region:match("^btn:(%d+)$"))
    if i then
        local e = A.controlButtons(count)[i]
        if e then
            A.runTapAction(e, env.ctx)
            -- show the button's new state once the action has run
            local refresh = env.refresh
            if refresh then require("ui/uimanager"):scheduleIn(1, function() pcall(refresh) end) end
        end
        return
    end
    local which, step = region:match("^(%a+):(.+)$")
    if which ~= "bright" and which ~= "warm" then return end
    local light = D.light()
    local cur = which == "bright" and (light.on and light.level or 0) or light.warmth
    local v
    if step == "-" then v = cur - 10 elseif step == "+" then v = cur + 10 else v = (tonumber(step) or 0) * 10 end
    v = A.clamp(floor(v / 10 + 0.5) * 10, which == "bright" and 10 or 0, 100)
    if which == "bright" then D.setLight(v) else D.setWarmth(v) end
end

function P.control.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 1000, h / 300, 1.6)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local pad = px(26)
    controlPanel(c, env, pad, pad, w - 2 * pad, h - 2 * pad, px, fpx, tone, {
        count = env.cfg("count", 6),
        brightness = env.cfg("brightness", true) ~= false,
        warmth = env.cfg("warmth", true) ~= false,
    })
    return c
end

function P.control.controls(region)
    return type(region) == "string" and (region:match("^btn:") or region:match("^bright:") or region:match("^warm:")) ~= nil
end

function P.control.keep(region)
    return type(region) == "string" and (region:match("^bright:") or region:match("^warm:")) ~= nil
end

function P.control.tap(env, region)
    controlTap(env, region, env.cfg("count", 6))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Device: battery, storage, memory, Wi-Fi and the front light
-- ════════════════════════════════════════════════════════════════════════════
-- The battery large, the rest as rows beside it (or under it in a tall box,
-- such as a slot among the books on Bookshelf's shelf). Four looks:
--   plain    a battery and plain rows with level bars
--   hearts   (Cute) a heart that empties as the battery runs down, with a
--            caption, and the rows as pastel pills with five little hearts
--   monitor  (Cyber) a segmented ring and a readout: codes, values and
--            slanted segment bars, a signal meter for Wi-Fi
--   candle   (Dark Academia) a candle burning down beside a ledger
-- Read once a minute while it is on screen, and redrawn only when something
-- it shows has changed (see D.deviceSig).

P.device = {
    does = T("opens the battery statistics"),
    title = T("Device"), tone = "ink", ratio = 0.5, ratio_narrow = 0.62,
    summary = T("Battery, storage, memory, Wi-Fi and the front light. Works offline."),
    poll = function() return D.deviceSig() end,
}

do
local SAMPLE_DEVICE = {
    battery = { pct = 72, charging = false, charged = false },
    light = { has_light = true, has_warmth = true, on = true, level = 40, warmth = 20 },
    wifi = { on = true, connected = true },
    disk_total = 31248000000, disk_free = 25985000000,
    mem_total = 536870912, mem_free = 201326592, mem_own = 283115520,
}

local function fmtSize(bytes)
    if not bytes then return "\xE2\x80\x93" end
    local gb = bytes / 1073741824
    if gb >= 1 then return string.format("%.1f GB", gb) end
    return string.format("%d MB", floor(bytes / 1048576 + 0.5))
end

-- The rows, in the order they give way when there is no room (last first).
local function deviceRows(d)
    local rows = {}
    if d.disk_total and d.disk_free then
        rows[#rows + 1] = { id = "disk", label = T("Storage"), code = "DSK", value = A.tr("%1 free", fmtSize(d.disk_free)),
            short = fmtSize(d.disk_free), frac = A.clamp(1 - d.disk_free / d.disk_total, 0, 1) }
    end
    if d.mem_own then
        rows[#rows + 1] = { id = "mem", label = T("Memory"), code = "MEM", value = fmtSize(d.mem_own),
            frac = d.mem_total and A.clamp(d.mem_own / d.mem_total, 0, 1) or nil }
    end
    if d.wifi then
        rows[#rows + 1] = { id = "wifi", label = T("Wi-Fi"), code = "NET", on = d.wifi.on, connected = d.wifi.connected,
            value = d.wifi.connected and T("Connected") or (d.wifi.on and T("On") or T("Off")),
            short = d.wifi.connected and T("On") or nil }
    end
    local l = d.light
    if l and l.has_light then
        local on = l.on and (l.level or 0) > 0
        rows[#rows + 1] = { id = "light", label = T("Light"), code = "LUM", frac = on and l.level / 100 or 0,
            value = on and (l.level .. "%") or T("Off") }
    end
    return rows
end

-- Which look, and its drawing kit for Cyber and Dark Academia.
local function deviceLook()
    local CYm = cyLook("device_look", "monitor")
    if CYm then return "monitor", CYm end
    local ACc = acLook("device_look", "candle")
    if ACc then return "candle", ACc end
    if A.get("device_look", "plain") == "hearts" then return "hearts" end
    return "plain"
end

local function lowBattery(b) return b and b.pct <= 20 and not b.charging end

-- the cute caption under the heart
local function heartCaption(b)
    if b.charging then return T("Having a snack") end
    if b.pct >= 80 then return T("Full of energy") end
    if b.pct >= 50 then return T("Doing great") end
    if b.pct >= 20 then return T("Getting sleepy") end
    return T("Needs a snack!")
end

local PASTELS = { { 126, 206, 176 }, { 178, 156, 228 }, { 246, 168, 132 }, { 126, 186, 232 } }

local function bolt(c, cx, cy, size, fill, line)
    c:sprite(cx, cy, size, 0, {
        { "t", 0.12, -0.5, -0.26, 0.08, 0.04, 0.08, fill, line },
        { "t", -0.12, 0.5, 0.26, -0.08, -0.04, -0.08, fill, line },
    }, { lw = max(1, size * 0.04) })
end

-- The battery, large, in the box x, y, bw, bh. Returns nothing.
local function deviceHero(c, look, kit, b, x, y, bw, bh, px, fpx, tone, mono)
    local side = bw >= bh * 1.25
    local state = b.charging and T("Charging") or (b.charged and T("Charged")) or nil
    local low = lowBattery(b)
    local pct_txt = b.pct .. "%"
    -- the picture's box, and where the figures go
    local gw, gh, tx, ty, tw
    if side then
        gh = bh
        gw = min(floor(bw * 0.5), floor(bh * (look == "plain" and 0.62 or (look == "candle" and 0.5 or 1))))
        tx, tw = x + gw + px(18), bw - gw - px(18)
    else
        gw = bw
        gh = floor(bh * 0.66)
        tx, ty, tw = x, y + gh + px(8), bw
    end
    local big_px = fpx(side and 52 or 40)
    local serif = look == "candle"
    local t_big = c:text(pct_txt, big_px, { bold = not serif, serif = serif, mono = mono, color = low and tone.alert or tone.fg })
    while t_big.w > tw and big_px > minFont() do
        big_px = max(minFont(), floor(big_px * 0.88))
        t_big = c:text(pct_txt, big_px, { bold = not serif, serif = serif, mono = mono, color = low and tone.alert or tone.fg })
    end
    local cap
    if look == "hearts" then cap = heartCaption(b) else cap = state end
    if look == "monitor" and low and not cap then cap = T("Low power") end
    local cap_o = { bold = not serif, italic = serif, caps = (look == "monitor") or nil, mono = mono,
        color = (look == "monitor" and low) and tone.alert or (look == "monitor" and tone.accent2) or tone.muted }
    local t_cap
    if cap then
        cap_o.max_w = tw
        t_cap = c:text(cap, fpx(20), cap_o)
        -- too long for one line beside the picture: two lines
        if side and c:text(cap, fpx(20), { bold = cap_o.bold, italic = cap_o.italic, caps = cap_o.caps, mono = mono }).w > tw then
            t_cap = c:textbox(cap, fpx(20), tw, 2, cap_o)
        end
    end

    local cx, cy = x + gw / 2, y + gh / 2
    if look == "hearts" then
        local fill, line = cozyHeart(tone)
        local hw = min(gw, gh * 1.1) * 0.92
        c:heart(cx, cy, hw, hw * 0.92, { outer = b.pct / 100, line = line, fill = fill,
            track = A.mix(tone.bg, fill, tone.dark and 0.22 or 0.14), t = max(2, floor(hw * 0.045)) })
        local sp = { 255, 206, 84 }
        c:sprite(cx + hw * 0.5, cy - hw * 0.38, hw * 0.16, 0, { { "*", 0, 0, 0.5, sp } })
        c:sprite(cx - hw * 0.52, cy + hw * 0.2, hw * 0.11, 0, { { "*", 0, 0, 0.5, sp } })
        if b.charging then bolt(c, cx, cy, hw * 0.34, { 255, 255, 255 }, line) end
    elseif look == "monitor" then
        local CY = kit
        local R = floor(min(gw, gh) / 2) - px(2)
        local col = low and tone.alert or (b.charging and tone.accent2 or tone.accent)
        CY.segring(c, cx, cy, R, max(4, floor(R * 0.2)), b.pct / 100, A.mix(tone.bg, tone.fg, 0.16), col, 24)
        -- inside the ring: the figure, and PWR under it
        local inner = floor(R * 1.3)
        local ip = fpx(34)
        local t_in = c:text(pct_txt, ip, { mono = true, bold = true, color = low and tone.alert or tone.fg })
        while t_in.w > inner and ip > minFont() do
            ip = max(minFont(), floor(ip * 0.88))
            t_in = c:text(pct_txt, ip, { mono = true, bold = true, color = low and tone.alert or tone.fg })
        end
        local t_pw = c:text("PWR", max(minFont(), floor(ip * 0.42)), { mono = true, color = tone.accent2 })
        local blk = t_in.h + t_pw.h
        c:put(t_in, cx, cy - blk / 2, "c")
        c:put(t_pw, cx, cy - blk / 2 + t_in.h, "c")
        -- the figure is in the ring: beside it only the state
        t_big = nil
    elseif look == "candle" then
        local AC = kit
        local cw = max(6, floor(min(gw * 0.5, gh * 0.21)))
        local flame = max(6, min(cw * 1.7, 46))
        local full = gh - floor(flame * 1.2)
        local hold = max(3, floor(cw * 0.7))
        local hh = hold + max(2, floor((full - hold) * b.pct / 100))
        AC.candle(c, cx, y + gh, cw, hh, b.pct > 0, b.pct <= 0, tone)
    else
        -- a battery standing up: outline, the terminal on top, the charge
        -- filled from the bottom
        local h2 = floor(min(gh, gw / 0.5))
        local w2 = floor(min(gw * 0.9, h2 * 0.52))
        local nub_h = max(3, floor(h2 * 0.07))
        local bx, by = floor(cx - w2 / 2), floor(cy - h2 / 2) + nub_h
        local body_h = h2 - nub_h
        local t = max(2, floor(w2 * 0.08))
        -- the charge in ink, like a battery icon; green while charging, red when low
        local col = low and tone.alert or (b.charging and (tone.dark and { 92, 214, 132 } or { 34, 150, 74 }))
            or A.mix(tone.bg, tone.fg, 0.82)
        c:rrect(floor(cx - w2 * 0.2), by - nub_h, floor(w2 * 0.4), nub_h + t, max(1, floor(nub_h / 2)), tone.fg)
        c:frame(bx, by, w2, body_h, max(2, floor(w2 * 0.12)), t, tone.fg, tone.bg)
        local in_gap = t + max(1, floor(t * 0.7))
        local ih = body_h - 2 * in_gap
        local fh = floor(ih * b.pct / 100)
        if fh > 0 then
            c:rrect(bx + in_gap, by + in_gap + ih - fh, w2 - 2 * in_gap, fh, max(1, floor(w2 * 0.05)), col)
        end
        if b.charging then bolt(c, cx, by + body_h / 2, min(w2 * 0.7, body_h * 0.5), tone.bg, tone.fg) end
    end

    -- the figures: beside the picture, or under it
    if side then
        local blk = (t_big and t_big.h or 0) + (t_cap and t_cap.h or 0)
        local yy = y + floor((bh - blk) / 2)
        if t_big then c:put(t_big, tx, yy); yy = yy + t_big.h end
        if t_cap then c:put(t_cap, tx, yy) end
    else
        local yy = ty
        if t_big then c:put(t_big, x + bw / 2, yy, "c"); yy = yy + t_big.h end
        if t_cap and yy + t_cap.h <= y + bh + px(6) then c:put(t_cap, x + bw / 2, yy, "c") end
    end
end

-- How tall one row is in this look (to know how many fit).
local function deviceRowHeight(c, look, px, fpx, mono)
    local probe = c:text("Ag", fpx(22), { bold = true, mono = mono, serif = look == "candle" })
    if look == "candle" then return probe.h + px(8) end
    if look == "hearts" then return probe.h + px(10) end
    -- the line's own room under the letters is the space above the bar
    return probe.h + max(3, px(8))
end

-- The row's value, or its short form when the long one doesn't fit.
local function rowValue(c, r, size, room, o)
    local t = c:text(r.value, size, o)
    if t.w > room and r.short then t = c:text(r.short, size, o) end
    if t.w > room then
        local o2 = {}
        for k, v in pairs(o) do o2[k] = v end
        o2.max_w = max(8, room)
        t = c:text(r.short or r.value, size, o2)
    end
    return t
end

-- One row in the box x, y, rw, rh.
local function deviceRow(c, look, kit, r, i, x, y, rw, rh, px, fpx, tone, mono)
    local warn = r.frac and r.frac >= 0.9 and (r.id == "disk" or r.id == "mem")
    if look == "monitor" then
        local CY = kit
        local t_code = c:text(r.code, fpx(19), { mono = true, bold = true, color = tone.accent2 })
        local wifi_v = r.connected and T("Online") or (r.on and T("On") or T("Offline"))
        local rr = (r.id == "wifi") and { value = wifi_v } or r
        local t_val = rowValue(c, rr, fpx(21), rw - t_code.w - px(14), { mono = true, bold = true, caps = true,
            color = warn and tone.alert or tone.fg })
        local base = y + max(t_code.base, t_val.base)
        c:put(t_code, x, base, "l", "base")
        c:put(t_val, x + rw, base, "r", "base")
        local bar_h = max(3, px(8))
        local bar_y = y + rh - bar_h
        if r.frac then
            CY.segbar(c, x, bar_y, rw, bar_h, r.frac, A.clamp(floor(rw / max(6, px(14))), 6, 24),
                warn and tone.alert or tone.accent, A.mix(tone.bg, tone.fg, 0.16))
        elseif r.id == "wifi" then
            -- a signal meter: four bars, lit when connected (one when only on)
            local n, gap = 4, max(2, px(4))
            local mw = min(rw, px(70))
            local sw = floor((mw - (n - 1) * gap) / n)
            for k = 1, n do
                local sh = max(2, floor(bar_h * (0.5 + 0.5 * k / n) * 1.4))
                local lit = r.connected or (r.on and k <= 1)
                CY.slant(c, x + (k - 1) * (sw + gap), bar_y + bar_h - sh, sw, sh,
                    lit and tone.accent or A.mix(tone.bg, tone.fg, 0.16), floor(sw * 0.3))
            end
        end
        return
    end
    if look == "candle" then
        -- a ledger line: the name in italic, a dotted leader, the value
        local AC = kit
        local t_lab = c:text(r.label, fpx(21), { serif = true, italic = true, color = tone.muted })
        local t_val = rowValue(c, r, fpx(22), rw - t_lab.w - px(24), { serif = true, bold = true,
            color = warn and tone.alert or tone.fg })
        local base = y + floor((rh - t_val.h) / 2) + t_val.base
        c:put(t_lab, x, base, "l", "base")
        c:put(t_val, x + rw, base, "r", "base")
        local dot = max(1, px(3))
        local x0, x1 = x + t_lab.w + px(10), x + rw - t_val.w - px(10)
        for xx = x0, x1 - dot, dot * 3 do c:rect(floor(xx), base - dot, dot, dot, A.mix(tone.bg, tone.muted, 0.7)) end
        if i > 1 then c:rect(x, y - max(1, px(4)), rw, max(1, px(1)), A.mix(tone.bg, AC.GOLD, 0.55)) end
        return
    end
    if look == "hearts" then
        -- a pastel pill that is also the level: the filled part a deeper
        -- shade, a little heart before the name
        local pastel = PASTELS[(i - 1) % #PASTELS + 1]
        local light = A.mix(tone.bg, pastel, tone.dark and 0.22 or 0.25)
        local strong = A.mix(tone.bg, pastel, tone.dark and 0.5 or 0.62)
        local ink = tone.dark and tone.fg or A.mix(pastel, { 0, 0, 0 }, 0.6)
        c:rrect(x, y, rw, rh, rh / 2, light)
        local fw = r.frac and floor(rw * r.frac) or ((r.connected or r.on) and rw or 0)
        if fw > 0 then c:rrect(x, y, max(rh, fw), rh, rh / 2, strong, light) end
        local ip = floor(rh * 0.38)
        local hs = floor(rh * 0.5)
        local lab_px, val_px = fpx(19), fpx(21)
        local t_lab = c:text(r.label, lab_px, { bold = true, color = ink })
        local function need(size) return c:text(r.short or r.value, size, { bold = true }).w end
        -- a narrow pill: the little heart goes first, then the text gets smaller
        local heart = rw - 2 * ip - hs - px(8) - t_lab.w - px(14) >= need(val_px)
        if not heart and rw - 2 * ip - t_lab.w - px(14) < need(val_px) then
            lab_px, val_px = max(minFont(), floor(lab_px * 0.86)), max(minFont(), floor(val_px * 0.86))
            t_lab = c:text(r.label, lab_px, { bold = true, color = ink })
        end
        local lx = x + ip
        if heart then
            local fill, line = cozyHeart(tone)
            c:heart(x + ip + hs / 2, y + rh / 2, hs, hs * 0.92, { outer = 1, line = line, fill = fill,
                track = light, t = max(1, floor(hs * 0.1)) })
            lx = x + ip + hs + px(8)
        end
        local t_val = rowValue(c, r, val_px, rw - (lx - x) - t_lab.w - ip - px(14), { bold = true,
            color = warn and tone.alert or ink })
        c:put(t_lab, lx, y + rh / 2, "l", "mid")
        c:put(t_val, x + rw - ip, y + rh / 2, "r", "mid")
        return
    end
    -- plain: the name and the value on one line, a level bar under them
    local t_lab = c:text(r.label, fpx(18), { bold = true, caps = true, color = tone.label or tone.muted })
    local t_val = rowValue(c, r, fpx(22), rw - t_lab.w - px(14), { bold = true, color = warn and tone.alert or tone.fg })
    local base = y + max(t_lab.base, t_val.base)
    c:put(t_lab, x, base, "l", "base")
    c:put(t_val, x + rw, base, "r", "base")
    local bar_h = max(3, px(8))
    local bar_y = y + rh - bar_h
    if r.frac then
        c:rrect(x, bar_y, rw, bar_h, bar_h / 2, tone.track)
        local fw = floor(rw * r.frac)
        if fw > 0 then c:rrect(x, bar_y, max(bar_h, fw), bar_h, bar_h / 2, warn and tone.alert or tone.accent) end
    elseif r.id == "wifi" then
        -- three dots: all lit when connected, one when only on
        local dr = floor(bar_h / 2)
        local lit = r.connected and 3 or (r.on and 1 or 0)
        for k = 1, 3 do
            c:disc(x + dr + (k - 1) * (dr * 3), bar_y + dr, dr, k <= lit and tone.accent or tone.track)
        end
    end
end

function P.device.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local tall = w < h * 0.95
    local s = tall and min(w / 320, h / 480) or min(w / 546, h / 300)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local d = env.sample and SAMPLE_DEVICE or D.device()
    local look, kit = deviceLook()
    local mono = look == "monitor"
    local pad = px(tall and 22 or 30)
    local t_label = c:label(T("Device"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent })
    local top = px(22) + t_label.h + px(12)
    local bx, by, bw, bh = pad, top, w - 2 * pad, h - top - px(20)
    if bw < 20 or bh < 20 then return c end
    local rows = deviceRows(d)
    local row_h = deviceRowHeight(c, look, px, fpx, mono)
    local gap = px(look == "hearts" and 8 or 10)

    -- the battery's box and the rows' box
    local hx, hy, hw, hh, rx, ry, rw, rh
    if not d.battery then
        rx, ry, rw, rh = bx, by, bw, bh
    elseif tall then
        hh = A.clamp(floor(bh * 0.42), px(90), bh)
        -- room for at least two rows under it, when there are rows
        if #rows > 0 then hh = min(hh, max(px(80), bh - 2 * row_h - gap - px(16))) end
        hx, hy, hw = bx, by, bw
        rx, ry, rw, rh = bx, by + hh + px(16), bw, bh - hh - px(16)
    else
        hw = min(floor(bw * ((w / h) > 2.6 and 0.28 or 0.38)), floor(bh * 1.5))
        if #rows == 0 then hw = bw end
        hx, hy, hh = bx, by, bh
        -- the title is over the battery only: the rows can start level with it
        local rtop = px(22)
        rx, ry, rw, rh = bx + hw + px(28), rtop, bw - hw - px(28), h - rtop - px(20)
    end
    if d.battery then deviceHero(c, look, kit, d.battery, hx, hy, hw, hh, px, fpx, tone, mono) end

    -- the rows: as many as fit, in one column, or two when wide and short
    if rw and rw > px(60) and rh >= row_h and #rows > 0 then
        local per_col = max(1, floor((rh + gap) / (row_h + gap)))
        local cols = 1
        if per_col < #rows and rw >= 2 * px(240) then cols = 2 end
        local n = min(#rows, per_col * cols)
        local col_gap = px(30)
        local cw = floor((rw - (cols - 1) * col_gap) / cols)
        local in_col = math.ceil(n / cols)
        local used = in_col * row_h + (in_col - 1) * gap
        -- spread them out a little when there is room, not too far
        local extra = min(px(18), floor((rh - used) / max(1, in_col + 1)))
        local g = gap + (in_col > 1 and extra or 0)
        used = in_col * row_h + (in_col - 1) * g
        local y0 = ry + floor((rh - used) / 2)
        for i = 1, n do
            local col = floor((i - 1) / in_col)
            local k = (i - 1) % in_col
            deviceRow(c, look, kit, rows[i], i, rx + col * (cw + col_gap), y0 + k * (row_h + g), cw, row_h,
                px, fpx, tone, mono)
        end
    elseif not d.battery and #rows == 0 then
        c:label(T("Nothing to show on this device"), fpx(22), w / 2, h / 2, { anchor = "c", valign = "mid", color = tone.muted, max_w = w - 2 * pad })
    end
    return c
end

function P.device.tap(env)
    A.runTapAction({ action = { battery_statistics = true } }, env.ctx)
end
end

-- ════════════════════════════════════════════════════════════════════════════
-- This week vs last week: a sentence and two bars, like Apple Health
-- ════════════════════════════════════════════════════════════════════════════

P.compare = {
    does = T("opens the reading calendar"),
    title = T("This week vs last"), tone = "ink", ratio = 0.62, ratio_narrow = 0.75,
    summary = T("Your average a day this week against last week (or month, or year), like Apple Health. Needs the statistics plugin."),
}

local SAMPLE_COMPARE = {
    time = { period = "week", metric = "time", this = 52, last = 41, dir = "up", label_this = T("This week"), label_last = T("Last week"),
        sentence = T("You're averaging more minutes a day this week than last week.") },
    pages = { period = "week", metric = "pages", this = 268, last = 301, dir = "down", label_this = T("This week"), label_last = T("Last week"),
        sentence = T("You're averaging fewer pages a day this week than last week.") },
}

local function compareData(env, metric)
    if env.sample then return SAMPLE_COMPARE[metric] end
    return D.compare(env.refresh, env.cfg("period", "week"), metric)
end

local function compareValue(cmp, v)
    if v == nil then return "\xE2\x80\x93" end
    return A.thousands(floor(v + 0.5))
end

-- One measure: the heading, the sentence, then a figure and a bar for each
-- period. Returns the height used.
local function compareBlock(c, cmp, x, y, w, h, px, fpx, tone, compact)
    local col = cmp.metric == "pages" and tone.series[1] or tone.series[2]
    local unit = cmp.metric == "pages" and T("pages/day") or T("min/day")
    local yy = y
    if not compact then
        local glyph = cmp.metric == "pages" and "\xEE\x9E\xBD" or "\xEE\xB0\x9A"
        local t_icon = c:text(glyph, fpx(30), { symbol = true, color = col })
        local t_title = c:text(cmp.metric == "pages" and T("Pages") or T("Time read"), fpx(28), { bold = true, color = col })
        c:put(t_icon, x, yy + t_title.h / 2, "l", "mid")
        c:put(t_title, x + t_icon.w + px(10), yy)
        yy = yy + t_title.h + px(8)
    end
    local t_sent = c:textbox(cmp.sentence, fpx(compact and 21 or 28), w, compact and 2 or 3, { bold = true, color = tone.fg })
    c:put(t_sent, x, yy)
    yy = yy + t_sent.h + px(compact and 8 or 14)
    if not compact then
        c:rect(x, yy, w, max(1, px(2)), tone.track)
        yy = yy + px(16)
    end
    local top_v = max(cmp.this or 0, cmp.last or 0, 1e-9)
    local rows = { { cmp.this, cmp.label_this, true }, { cmp.last, cmp.label_last, false } }
    -- fit the two rows into what is left
    local left = y + h - yy
    local f_big, f_unit, f_bar = fpx(compact and 30 or 56), fpx(compact and 18 or 26), fpx(compact and 18 or 24)
    local t_probe = c:text("8", f_big, { bold = true })
    local bar_h = max(px(compact and 26 or 44), c:text("Ag", f_bar, { bold = true }).h + px(6))
    local row_h = t_probe.h + bar_h + px(compact and 4 or 14)
    if 2 * row_h > left then
        local k = max(0.6, left / (2 * row_h))
        f_big, f_unit, f_bar = max(minFont(), floor(f_big * k)), max(minFont(), floor(f_unit * k)), max(minFont(), floor(f_bar * k))
        bar_h = max(px(18), floor(bar_h * k))
    end
    for _, r in ipairs(rows) do
        local v, label, current = r[1], r[2], r[3]
        local t_v = c:text(compareValue(cmp, v), f_big, { bold = true, color = tone.fg })
        local t_u = c:text(unit, f_unit, { bold = true, color = tone.muted })
        c:put(t_v, x, yy)
        c:put(t_u, x + t_v.w + px(8), yy + t_v.base, "l", "base")
        local by = yy + t_v.h - floor(t_v.h * 0.06)
        -- no figure yet: a grey stub with the label greyed beside it
        local bw_ = v and max(bar_h, floor(w * v / top_v)) or bar_h
        local cozy = cozyOn()
        if cozy then
            local fill = not v and tone.track or (current and spineColour(1, tone) or A.mix(spineColour(2, tone), tone.bg, 0.25))
            spineFlat(c, x, by, bw_, bar_h, fill, px)
        else
            local fill = (v and current) and col or tone.track
            local CY = neonOn()
            if CY then
                CY.slant(c, x, by, bw_ + floor(bar_h * 0.3), bar_h, fill, floor(bar_h * 0.3))
            else
                c:rrect(x, by, bw_, bar_h, floor(bar_h * 0.22), fill)
            end
        end
        -- the label inside its bar, or just past a bar too short to hold it
        local probe = c:text(label or "", f_bar, { bold = true })
        local inside = v ~= nil and bw_ >= probe.w + px(32)
        local l_col = not v and tone.muted or (inside and current and not cozy) and tone.btn_fg or tone.fg
        local t_l = c:text(label or "", f_bar, { bold = true, color = l_col,
            max_w = max(8, w - px(28) - (inside and 0 or bw_)) })
        c:put(t_l, inside and (x + px(16)) or (x + bw_ + px(12)), by + bar_h / 2, "l", "mid")
        yy = by + bar_h + px(compact and 6 or 16)
    end
    return yy - y
end

function P.compare.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 600, h / 420)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local which = env.cfg("show", "time")
    local metrics = which == "both" and { "time", "pages" } or { which == "pages" and "pages" or "time" }
    local first = compareData(env, metrics[1])
    if first == false then
        return emptyState(env, c, s, T("This week vs last"), T("No reading statistics"),
            T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(34)
    if not first then
        c:label("\xE2\x80\xA6", fpx(30), w / 2, h / 2, { anchor = "c", valign = "mid", color = tone.muted })
        return c
    end
    -- both measures side by side on a wide card, one above the other on a
    -- tall one, else just the first
    local W, H = w - 2 * pad, h - 2 * pad
    if #metrics == 2 and w / h >= 1.6 then
        local cw = floor((W - px(40)) / 2)
        compareBlock(c, first, pad, pad, cw, H, px, fpx, tone)
        local second = compareData(env, metrics[2])
        if second then compareBlock(c, second, pad + cw + px(40), pad, cw, H, px, fpx, tone) end
    elseif #metrics == 2 and h / w >= 1.3 then
        local bh = floor((H - px(30)) / 2)
        compareBlock(c, first, pad, pad, W, bh, px, fpx, tone)
        local second = compareData(env, metrics[2])
        if second then compareBlock(c, second, pad, pad + bh + px(30), W, bh, px, fpx, tone) end
    else
        compareBlock(c, first, pad, pad, W, H, px, fpx, tone)
    end
    return c
end

function P.compare.tap(env)
    D.dispatch(env.cfg("tap", "stats_calendar_view"))
end

-- ════════════════════════════════════════════════════════════════════════════
-- Mini dashboard: one row of small cards for the top of the home screen
-- ════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════
-- Library: what you own, read and haven't started; authors; a random pick;
-- a quote from your highlights; today's sittings
-- ════════════════════════════════════════════════════════════════════════════

P.library = {
    does = T("nothing"),
    title = T("Library stats"), tone = "ink", ratio = 0.36, ratio_narrow = 0.6,
    summary = T("How many books you own, have read, are reading and haven't started."),
}

local SAMPLE_LIBRARY = { total = 412, counts = { finished = 168, reading = 4, on_hold = 6, unread = 234 } }

-- The four parts of the library, in the order they are drawn.
local function libraryParts(tone, counts)
    local parts = {
        { key = "finished", label = T("Read"), n = counts.finished or 0, col = tone.series[1] },
        { key = "reading", label = T("Reading"), n = counts.reading or 0, col = tone.series[2] },
        { key = "on_hold", label = T("On hold"), n = counts.on_hold or 0, col = tone.label },
        { key = "unread", label = T("Not started"), n = counts.unread or 0, col = tone.track },
    }
    if parts[3].n == 0 then table.remove(parts, 3) end
    return parts
end

-- The bar split into the parts, x..x+w.
local function libraryBar(c, parts, total, x, y, w, bh, tone)
    c:rrect(x, y, w, bh, bh / 2, tone.track)
    local xx = x
    for i, p in ipairs(parts) do
        if p.key ~= "unread" and p.n > 0 then
            local pw = (i == #parts) and (x + w - xx) or max(bh, floor(w * p.n / max(1, total) + 0.5))
            pw = min(pw, x + w - xx)
            if pw > 0 then c:rrect(xx, y, pw, bh, bh / 2, p.col, tone.track) end
            xx = xx + pw
        end
    end
end

function P.library.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 1000, h / 340)
    if w < 760 then s = min(w / 560, h / 420) end
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local lib = env.sample and SAMPLE_LIBRARY or D.library(env.refresh)
    if lib == false then
        return emptyState(env, c, s, T("Library"), T("No library found"), T("Set a home folder in KOReader's file browser."))
    end
    local pad = px(38)
    local W = w - 2 * pad
    local t_head = c:label(T("Library"), fpx(24), pad, pad, { bold = true, caps = true, color = tone.accent, max_w = W * 0.6 })
    if not lib then
        c:label(T("Counting your books\xE2\x80\xA6"), fpx(26), w / 2, h / 2, { anchor = "c", valign = "mid", color = tone.muted })
        return c
    end
    local total = lib.total or 0
    local parts = libraryParts(tone, lib.counts)
    local read_pct = total > 0 and floor((lib.counts.finished or 0) * 100 / total + 0.5) or 0
    local t_tot = c:text(A.thousands(total) .. T(" books  \xC2\xB7  ") .. read_pct .. T("% read"), fpx(24), { bold = true, color = tone.fg })
    if t_head.w + t_tot.w + px(20) > W then t_tot = c:text(A.thousands(total) .. T(" books"), fpx(24), { bold = true, color = tone.fg }) end
    if t_head.w + t_tot.w + px(20) <= W then c:put(t_tot, w - pad, pad + t_head.base, "r", "base") end
    local y = pad + t_head.h + px(14)
    local t_line = c:textbox(T("You've read ") .. read_pct .. T("% of your library."), fpx(30), W, 1, { bold = true, color = tone.fg })
    local bh = max(8, px(26))
    -- the figures: one row of up to four, or two rows of two when narrow
    local cols = (W / #parts >= px(190)) and #parts or 2
    local rows_n = math.ceil(#parts / cols)
    local t_big = c:text("8", fpx(56), { bold = true })
    local t_small = c:text("Ag", fpx(22), { bold = true })
    local fig_h = t_big.h + t_small.h
    local need = t_line.h + px(14) + bh + px(22) + rows_n * fig_h + (rows_n - 1) * px(10)
    local room = h - pad - y
    -- the sentence only on a roomy card: the figures matter more
    local show_line = need + t_line.h <= room
    if not show_line then need = need - t_line.h - px(14) end
    local k = 1
    if need > room then k = max(0.55, room / need) end
    y = y + max(0, floor((room - need * k) / 2))
    if show_line then
        c:put(t_line, pad, y)
        y = y + t_line.h + px(14)
    end
    libraryBar(c, parts, total, pad, y, W, max(6, floor(bh * k)), tone)
    y = y + floor(bh * k) + floor(px(22) * k)
    local cw = W / cols
    for i, p in ipairs(parts) do
        local col_i = (i - 1) % cols
        local row_i = floor((i - 1) / cols)
        local x = pad + col_i * cw
        local yy = y + row_i * floor((fig_h + px(10)) * k)
        local t_n = c:text(A.thousands(p.n), max(minFont(), floor(fpx(56) * k)), { bold = true, color = tone.fg, max_w = cw - px(8) })
        c:put(t_n, x, yy)
        local dot = max(4, floor(px(16) * k))
        local ly = yy + t_n.h
        local t_l = c:text(p.label, max(minFont(), floor(fpx(22) * k)), { bold = true, color = tone.label, max_w = cw - dot - px(18) })
        local dc = p.key == "unread" and (tone.border or tone.label) or p.col
        if p.key == "unread" then
            c:frame(x, ly + t_l.h / 2 - dot / 2, dot, dot, dot / 2, max(1, px(3)), dc, tone.bg)
        else
            c:rrect(x, ly + t_l.h / 2 - dot / 2, dot, dot, dot / 2, dc)
        end
        c:put(t_l, x + dot + px(10), ly)
    end
    return c
end

P.authors = {
    does = T("nothing"),
    title = T("Most-read authors"), tone = "ink", ratio = 0.5, ratio_narrow = 0.75,
    summary = T("The authors you've read most, by books finished or by hours read."),
}

local SAMPLE_AUTHORS = {
    books = { { name = "Stephen King", n = 9 }, { name = "Grady Hendrix", n = 5 }, { name = "Shirley Jackson", n = 4 },
              { name = "Gillian Flynn", n = 3 }, { name = "Tana French", n = 3 } },
    time = { { name = "Stephen King", n = 151200 }, { name = "Grady Hendrix", n = 70200 }, { name = "Tana French", n = 52200 },
             { name = "Shirley Jackson", n = 39600 }, { name = "Gillian Flynn", n = 32400 } },
}

local function authorValue(by, n)
    if by == "time" then return hoursText(n) end
    return A.plural(n, "book", "books")
end

function P.authors.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 600, h / 420)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local by = env.cfg("by", "books") == "time" and "time" or "books"
    local list = env.sample and SAMPLE_AUTHORS[by] or D.authors(env.refresh, by)
    if list == false then
        return emptyState(env, c, s, T("Most-read authors"), T("Nothing to count yet"),
            by == "time" and T("Needs the Reading statistics plugin.") or T("Set a home folder in KOReader's file browser."))
    end
    local pad = px(36)
    local W = w - 2 * pad
    local t_head = c:label(T("Most-read authors"), fpx(24), pad, pad, { bold = true, caps = true, color = tone.accent, max_w = W })
    local t_by = c:text(by == "time" and T("by time") or T("by books"), fpx(22), { bold = true, color = tone.label })
    if t_head.w + t_by.w + px(20) <= W then c:put(t_by, w - pad, pad + t_head.base, "r", "base") end
    if not list then return c end
    if #list == 0 then
        c:label(by == "time" and T("No reading time yet") or T("No finished books yet"), fpx(26), w / 2, h / 2,
            { anchor = "c", valign = "mid", bold = true, color = tone.muted, max_w = W })
        return c
    end
    local want = tonumber(env.cfg("count", 5)) or 5
    local top = pad + t_head.h + px(14)
    local room = h - pad - top
    local t_probe = c:text("Ag", fpx(26), { bold = true })
    local bar_h = max(4, px(10))
    local row_h = t_probe.h + bar_h + px(14)
    local n = min(want, #list, max(1, floor((room + px(14)) / row_h)))
    if n * row_h > room + px(14) then row_h = floor((room + px(14)) / n) end
    local hi = max(1, list[1].n)
    local yy = top + max(0, floor((room - n * row_h + px(14)) / 2))
    for i = 1, n do
        local a = list[i]
        local col = i == 1 and tone.series[1] or tone.series[2]
        local t_v = c:text(authorValue(by, a.n), fpx(24), { bold = true, color = tone.fg })
        local t_rank = c:text(tostring(i), fpx(26), { bold = true, color = col })
        local nx = pad + max(t_rank.w, px(26)) + px(14)
        local t_n = c:text(a.name, fpx(26), { bold = true, color = tone.fg, max_w = w - pad - nx - t_v.w - px(16) })
        c:put(t_rank, pad, yy)
        c:put(t_n, nx, yy)
        c:put(t_v, w - pad, yy + t_n.base, "r", "base")
        local by_ = yy + t_n.h + px(2)
        local bw_ = w - pad - nx
        c:rrect(nx, by_, bw_, bar_h, bar_h / 2, tone.track)
        c:rrect(nx, by_, max(bar_h, floor(bw_ * a.n / hi)), bar_h, bar_h / 2, col, tone.track)
        yy = yy + row_h
    end
    return c
end

P.pick = {
    does = T("opens the book"),
    title = T("Random pick"), tone = "paper", ratio = 0.5, ratio_narrow = 0.75,
    summary = T("A book you haven't started, picked from your library, a collection, genres or authors. Only the next book of a series."),
}

local SAMPLE_PICK = { fp = nil, title = "The Salt Crown", authors = { "Mara Vell" }, genres = { T("Fantasy") },
    series = "The Shadow Saga", num = 3, status = "unread" }

local PICK_WHEN = { day = T("Today's pick"), week = T("This week's pick"), month = T("This month's pick"), tap = T("Random pick") }

-- The settings the pick reads, wherever it is drawn (its card or the Mini
-- dashboard): the pick card's own saved values.
local function pickCfg(key, default) return A.get("pick_" .. key, default) end
local function pickSet(key, value) A.set("pick_" .. key, value) end

local function pickChoices()
    local coll
    local name = pickCfg("coll", "")
    if type(name) == "string" and name ~= "" then
        coll = {}
        for _, fp in ipairs(D.collection(name) or {}) do coll[fp] = true end
    end
    return { coll = coll, genres = pickCfg("genres", nil), authors = pickCfg("authors", nil) }
end

--- The book picked for now: book, library, candidates. nil while the library
--- loads, false without one. Keeps the pick for its day, week or month while
--- it is still unstarted (and still matches the choices).
function A.pickNow(refresh)
    local lib = D.library(refresh)
    if not lib then return lib end
    local cands = D.pickCandidates(lib.books, pickChoices())
    local period = D.pickPeriod(pickCfg("every", "week"))
    local st = pickCfg("state", nil)
    if type(st) ~= "table" then st = {} end
    if st.period == period and st.fp then
        for _, b in ipairs(cands) do if b.fp == st.fp then return b, lib, cands end end
    end
    local n = (st.period == period) and (tonumber(st.n) or 0) or 0
    local b = D.pickAt(cands, period, n, st.fp)
    local fp = b and b.fp or nil
    if st.period ~= period or st.fp ~= fp or (tonumber(st.n) or 0) ~= n then
        pickSet("state", { period = period, n = n, fp = fp })
    end
    return b, lib, cands
end

--- "Another": step to the next pick for this period.
function A.pickAgain()
    local lib = D.library()
    if not lib then return end
    local cands = D.pickCandidates(lib.books, pickChoices())
    local period = D.pickPeriod(pickCfg("every", "week"))
    local st = pickCfg("state", nil)
    if type(st) ~= "table" then st = {} end
    local n = ((st.period == period) and (tonumber(st.n) or 0) or 0) + 1
    local b = D.pickAt(cands, period, n, st.fp)
    pickSet("state", { period = period, n = n, fp = b and b.fp or nil })
    A.state.pick_fp = b and b.fp or A.state.pick_fp
end

-- "Book 3 of 4 · The Shadow Saga"
local function seriesText(lib, b)
    if not (b and b.series) then return nil end
    local num, of = D.seriesPlace(lib and lib.books or {}, b)
    if num then
        local shown = num == floor(num) and tostring(floor(num)) or tostring(num)
        return T("Book ") .. shown .. ((of and of >= num) and (T(" of ") .. of) or "") .. "  \xC2\xB7  " .. b.series
    end
    return b.series
end

function P.pick.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 600, h / 420)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local b, lib
    if env.sample then
        b, lib = SAMPLE_PICK, { books = { SAMPLE_PICK, { series = "The Shadow Saga", num = 4 } } }
    else
        b, lib = A.pickNow(env.refresh)
    end
    if b == false or (lib and not b) then
        return emptyState(env, c, s, T("Random pick"), T("Nothing to pick"),
            lib and T("No unstarted books match your choices.") or T("Set a home folder in KOReader's file browser."))
    end
    local pad = px(32)
    if b == nil then
        c:label(T("Random pick"), fpx(22), pad, pad, { bold = true, caps = true, color = tone.accent })
        c:label(T("Looking through your books\xE2\x80\xA6"), fpx(24), w / 2, h / 2, { anchor = "c", valign = "mid", color = tone.muted })
        return c
    end
    if not env.sample then A.state.pick_fp = b.fp end
    local cov_h = h - 2 * pad
    local cov_w = floor(cov_h / 1.5)
    if cov_w > (w - 2 * pad) * 0.42 then cov_w = floor((w - 2 * pad) * 0.42); cov_h = floor(cov_w * 1.5) end
    local cy = floor((h - cov_h) / 2)
    c:cover(b.fp, pad, cy, cov_w, cov_h, { title = b.title, edge = tone.border or tone.muted })
    c:region("open", pad, cy, cov_w, cov_h)
    local tx = pad + cov_w + px(26)
    local tw = w - pad - tx
    local btn_h = fpx(54)
    local y = pad
    local kick = PICK_WHEN[pickCfg("every", "week")] or T("Random pick")
    local k_px = fpx(22)
    local k_full = c:text(kick, k_px, { bold = true, caps = true })
    -- a longer heading (some languages) gets smaller before it is cut short
    if k_full.w > tw then k_px = max(minFont(), floor(k_px * tw / k_full.w)) end
    local t_k = c:text(kick, k_px, { bold = true, caps = true, color = tone.accent, max_w = tw })
    local by_ = h - pad - btn_h
    local with_btns = by_ - y >= btn_h * 2.2
    if not with_btns then by_ = h - pad end
    c:put(t_k, tx, y)
    y = y + t_k.h + px(8)
    local room = by_ - px(12) - y
    local t_title = c:textbox(b.title or "", fpx(32), tw, 3, { bold = true, color = tone.fg })
    if t_title.h > room * 0.6 then t_title = c:textbox(b.title or "", fpx(32), tw, 2, { bold = true, color = tone.fg }) end
    if t_title.h > room then t_title = c:textbox(b.title or "", fpx(28), tw, 1, { bold = true, color = tone.fg }) end
    local lines = { t_title }
    if b.authors and b.authors[1] then
        lines[#lines + 1] = c:text(table.concat(b.authors, ", "), fpx(24), { color = tone.muted, max_w = tw })
    end
    local ser = seriesText(lib, b)
    if ser then lines[#lines + 1] = c:textbox(ser, fpx(22), tw, 2, { bold = true, color = tone.accent2 }) end
    if b.genres and b.genres[1] then
        lines[#lines + 1] = c:text(table.concat(b.genres, ", ", 1, min(#b.genres, 3)), fpx(21), { bold = true, color = tone.label, max_w = tw })
    end
    for _, t in ipairs(lines) do
        if y + t.h > by_ - px(6) then break end
        c:put(t, tx, y)
        y = y + t.h + px(6)
    end
    if with_btns then
        local bgap = px(14)
        local fb = fpx(26)
        local pb = px(22)
        local t_o, t_a, need
        for _ = 1, 3 do
            t_o = c:text(T("Open"), fb, { bold = true, color = tone.btn_fg })
            t_a = c:text(T("Another"), fb, { bold = true, color = tone.fg })
            need = t_o.w + t_a.w + 4 * pb + bgap
            if need <= tw or fb <= minFont() then break end
            fb = max(minFont(), floor(fb * 0.88))
        end
        local two = need <= tw
        local cap = fpx(26) * 8
        local extra = two and floor((tw - need) / 2) or 0
        local w1 = two and min(cap, t_o.w + 2 * pb + extra) or tw
        -- (square buttons in the Cyber theme)
        local CYT = tone.cut and A.cyber()
        if CYT then
            CYT.cutRect(c, tx, by_, w1, btn_h, btn_h * 0.4, tone.btn)
        else
            c:rrect(tx, by_, w1, btn_h, btn_h / 2, tone.btn)
        end
        c:put(t_o, tx + w1 / 2, by_ + btn_h / 2, "c", "mid")
        c:region("open", tx, by_, w1, btn_h, px(6))
        if two then
            local x2 = tx + w1 + bgap
            local w2 = min(cap, t_a.w + 2 * pb + extra)
            c:frame(x2, by_, w2, btn_h, CYT and 0 or btn_h / 2, max(2, px(4)), tone.border or tone.fg, tone.bg)
            c:put(t_a, x2 + w2 / 2, by_ + btn_h / 2, "c", "mid")
            c:region("another", x2, by_, w2, btn_h, px(6))
        end
    end
    return c
end

function P.pick.tap(env, region)
    if region == "another" then A.pickAgain() return end
    local fp = A.state.pick_fp
    if not fp then return end
    if pickCfg("tap", "open") == "details" then D.showDetails(env.ctx, fp) else D.openBook(env.ctx, fp) end
end
function P.pick.keep(region) return region == "another" end
function P.pick.controls(region) return region == "open" or region == "another" end

P.quote = {
    does = T("opens the book"),
    title = T("Quote of the day"), tone = "tint2", ratio = 0.34, ratio_narrow = 0.6,
    summary = T("One of your own highlights each day, with the book it came from."),
}

local SAMPLE_QUOTE = { text = T("The rooms go on further than anyone has walked, and every one of them is patient."),
    title = "Piranesi", author = "Susanna Clarke", chapter = T("Chapter 1") }

-- "Piranesi, Susanna Clarke": the cover browser's title and author when it
-- has them (the quote carries the sidecar's, or the file name).
local function quoteSource(q, title_only)
    local title, author = q.title, q.author
    if q.filepath then
        local info = D.info(q.filepath)
        if info and info.title and info.title ~= "" then title = info.title end
        if info and info.author and info.author ~= "" then author = info.author end
    end
    title = title or ""
    if title_only or not author or author == "" then return title end
    return title .. ", " .. author
end

-- The largest text size the quote fits at, down to a floor.
local function fitQuote(c, text, w, room, top_px, floor_px, tone, mono, serif)
    local size = top_px
    while true do
        local line = floor(size * 1.25)
        local lines = max(1, floor(room / line))
        local t = c:textbox(text, size, w, lines, { bold = not serif, mono = mono, serif = serif, color = tone.fg })
        local probe = c:textbox(text, size, w, nil, { bold = not serif, mono = mono, serif = serif })
        if probe.h <= room or size <= floor_px then return t end
        size = max(floor_px, floor(size * 0.9))
    end
end

-- ─── notebook paper ──────────────────────────────────────────────────────────
-- The quote cards' Notebook paper look: a sheet of lined paper with a margin
-- line and punched holes, the quote written on the lines, washi tape across
-- the top corners.

local function paperOn() return A.get("quote_look", "plain") == "paper" end
local function paperLook(tone)
    if tone.dark then
        return { paper = { 40, 40, 46 }, rule = { 64, 84, 116 }, margin = { 150, 70, 96 }, edge = { 70, 70, 78 },
            tape = { 214, 150, 176 }, tape_line = { 240, 190, 210 }, tape2 = { 120, 180, 160 }, tape2_line = { 170, 220, 200 } }
    end
    return { paper = { 255, 254, 248 }, rule = { 176, 206, 234 }, margin = { 236, 146, 166 }, edge = { 214, 212, 204 },
        tape = { 248, 200, 216 }, tape_line = { 228, 160, 186 }, tape2 = { 196, 230, 214 }, tape2_line = { 150, 200, 178 } }
end
A.paperLook = paperLook

-- A quote card: heading and Another at the top, the words as large as they
-- fit, the source underneath. o = { head, text, source, sub (a line under the
-- source), extra (smaller text under the words), mark (false: no quote mark),
-- fp (what a tap opens) }
-- The Terminal look: the quote decrypted on a netrunner's terminal. A black
-- screen with scanlines in a neon frame with two corners cut off: a header
-- with warning stripes, a glitched title and a signal meter, the command and
-- a decrypt bar, the quote in a monospaced font, its source, and a cursor at
-- the next prompt. The screen stays black in a light theme too (a monitor),
-- in the accents' bright shades. Lines drop off from the bottom of that list
-- first on a small card. The window fills x..x+W, top..bottom.
local function terminalQuote(env, c, CY, o, px, fpx, x, top, W, bottom)
    local H = bottom - top
    if H < px(40) or W < px(80) then return end
    local S = termWindow(env, c, CY, px, fpx, x, top, W, H)
    local neon, neon2, screen, ink, dim = S.neon, S.neon2, S.screen, S.ink, S.dim
    local ix, iw = S.ix, S.iw
    local y, ibottom = S.y, S.bottom
    local f = S.f
    local line_h = S.line_h
    local room = ibottom - y
    -- The whole quote comes first: the screen's other lines are added, in
    -- this order, only while the quote still fits at a good size.
    local t_src = o.text and c:text(">> " .. A.upper(o.source or ""), fpx(18), { mono = true, color = neon2, max_w = iw }) or nil
    local q_probe = o.text and c:textbox(o.text, fpx(21), iw, nil, { mono = true }) or nil
    local spare = room - (q_probe and q_probe.h or 0) - (t_src and t_src.h + px(4) or 0)
    local function room_for(cost)
        if spare < cost then return false end
        spare = spare - cost
        return true
    end
    local show_head = room_for(line_h + px(14))
    local show_cmd = room_for(line_h + px(4))
    local show_bar = show_cmd and room_for(line_h + px(6))
    local show_last = room_for(line_h + px(4))
    if show_head then y = S.head(y, "NET://HIGHLIGHTS") end
    local prompt = S.prompt
    if not o.text then
        local pw = prompt(y)
        if o.waiting then
            c:label(o.waiting, f, ix + pw, y, { mono = true, color = dim, max_w = iw - pw })
        end
        return
    end
    if show_cmd then
        local pw = prompt(y)
        c:label("decrypt quote.dat", f, ix + pw, y, { mono = true, color = ink, max_w = iw - pw })
        y = y + line_h + px(4)
    end
    if show_bar then
        local bh = max(5, floor(line_h * 0.5))
        local bwid = min(floor(iw * 0.45), px(260))
        CY.segbar(c, ix, y + floor((line_h - bh) / 2), bwid, bh, 1, 12, neon, A.mix(screen, ink, 0.18))
        c:label("100% DECRYPTED", fpx(16), ix + bwid + px(12), y + floor(line_h / 2),
            { mono = true, color = neon2, valign = "mid", max_w = iw - bwid - px(12) })
        y = y + line_h + px(6)
    end
    local last_h = show_last and (line_h + px(4)) or 0
    local q_room = ibottom - y - t_src.h - px(4) - last_h
    local t_q = fitQuote(c, o.text, iw, q_room, fpx(26), fpx(16), { fg = ink }, true)
    c:put(t_q, ix, y)
    y = y + t_q.h + px(4)
    local cur_w = max(4, floor(f * 0.55))
    if not show_last and t_src.w + cur_w + px(8) > iw then
        t_src = c:text(">> " .. A.upper(o.source or ""), fpx(18), { mono = true, color = neon2, max_w = iw - cur_w - px(8) })
    end
    c:put(t_src, ix, y)
    local cx, cy, ch
    if show_last then
        y = y + t_src.h + px(4)
        cx, cy, ch = ix + prompt(y), y, line_h
    else
        cx, cy, ch = ix + t_src.w + px(8), y, t_src.h
    end
    c:rect(cx, cy + floor(ch * 0.16), cur_w, floor(ch * 0.68), neon)
end

-- The Manuscript look: the quote on a page of a manuscript. A cream page
-- inside a thin brass rule, the first letter a big initial in the accent,
-- the words in a serif beside and under it, the book in italic at the foot,
-- and a wax seal in the corner. The page fills x..x+W, top..bottom.
local function manuscriptQuote(env, c, AC, o, px, fpx, x, top, W, bottom)
    local tone = env.tone
    local H = bottom - top
    if H < px(40) or W < px(80) then return end
    local sheet = A.mix(tone.bg, { 255, 250, 236 }, tone.dark and 0.12 or 0.55)
    local ink = tone.dark and tone.fg or { 43, 33, 24 }
    c:frame(x, top, W, H, 0, 1, A.mix(tone.bg, tone.fg, 0.25), sheet)
    local ins = max(4, px(8))
    c:frame(x + ins, top + ins, W - 2 * ins, H - 2 * ins, 0, 1, A.mix(sheet, AC.brass(tone), 0.7), sheet)
    local ix, iw = x + ins + px(14), W - 2 * ins - px(28)
    local iy, ib = top + ins + px(12), top + H - ins - px(10)
    if not o.text then
        if o.waiting then
            c:label(o.waiting, fpx(22), x + W / 2, top + H / 2, { serif = true, italic = true, anchor = "c", valign = "mid",
                color = tone.muted, max_w = iw })
        end
        return
    end
    local t_src = c:text("\xE2\x80\x94 " .. (o.source or ""), fpx(19), { serif = true, italic = true,
        color = A.mix(sheet, ink, 0.7), max_w = iw - px(40) })
    local text = (o.text:gsub("^%s+", ""))
    local first = text:match("^[%z\1-\127\194-\244][\128-\191]*") or ""
    local rest = (text:sub(#first + 1):gsub("^%s+", " "))
    local room = ib - iy - t_src.h - px(6)
    local size, cap, qw = fpx(30), nil, nil
    for _ = 1, 14 do
        cap = c:text(first, floor(size * 2.3), { serif = true, bold = true, color = tone.accent })
        qw = iw - cap.w - px(10)
        local probe = c:textbox(rest, size, qw, nil, { serif = true })
        if probe.h <= room or size <= fpx(16) then break end
        size = max(fpx(16), floor(size * 0.9))
    end
    local lines = max(1, floor(room / floor(size * 1.18 + 0.5)))
    local t_q = c:textbox(rest, size, qw, lines, { serif = true, color = ink })
    c:put(cap, ix, iy - floor(cap.h * 0.12))
    c:put(t_q, ix + cap.w + px(10), iy)
    c:put(t_src, ix + iw, ib - t_src.h, "r")
    local sr = floor(fpx(13))
    if H > px(110) and ix + sr * 2 < ix + iw - t_src.w - px(10) then AC.seal(c, ix + sr, ib - sr, sr, tone.accent) end
end

local function drawQuote(env, c, s, o)
    local w, h, tone = env.w, env.h, env.tone
    local px, fpx = scaler(s, env.ts)
    local pad = px(38)
    local left = pad
    local paper = paperOn() and paperLook(tone) or nil
    -- the Terminal look: the quote typed out in a monospaced font
    local CYq = not paper and cyLook("quote_look", "terminal")
    local ACq = not paper and not CYq and acLook("quote_look", "manuscript")
    local sheet = px(14)
    if paper then
        -- the sheet, its holes and its margin line
        c:rrect(sheet, sheet, w - 2 * sheet, h - 2 * sheet, px(6), paper.edge)
        c:rrect(sheet + 1, sheet + 1, w - 2 * sheet - 2, h - 2 * sheet - 2, px(5), paper.paper)
        local hole_r = max(3, px(8))
        local hx = sheet + px(22)
        for k = 1, 3 do
            local hy = sheet + (h - 2 * sheet) * k / 4
            c:disc(hx, hy, hole_r + 1, paper.edge, paper.paper)
            c:disc(hx, hy, hole_r, tone.bg, paper.edge)
        end
        c:rect(sheet + px(48), sheet + 1, max(2, px(3)), h - 2 * sheet - 2, paper.margin)
        pad = px(46)
        left = sheet + px(62)
    end
    local W = w - left - pad
    local t_head = c:label(o.head, fpx(22), left, pad, { bold = true, caps = true, color = tone.accent, max_w = W * 0.6 })
    local pill_h = fpx(50)
    local t_an = c:text(T("Another"), fpx(22), { bold = true, color = tone.fg })
    local pw = t_an.w + fpx(48)
    if t_head.w + pw + px(20) <= W then
        local pxx = w - pad - pw
        local py = pad + t_head.h / 2 - pill_h / 2
        c:frame(pxx, py, pw, pill_h, CYq and 0 or pill_h / 2, max(2, px(3)), tone.border or tone.fg, paper and paper.paper or tone.bg,
            paper and paper.paper or nil)
        c:put(t_an, pxx + pw / 2, py + pill_h / 2, "c", "mid")
        c:region("another", pxx, py, pw, pill_h, px(12))
    end
    local function tape()
        if not paper then return end
        -- washi tape over the top corners
        local tl = max(px(40), floor(min(w, h) * 0.2))
        c:sprite(sheet + px(6), sheet + px(4), tl, math.rad(-38),
            { { "r", 0, 0, 0.5, 0.16, 0, 0.02, paper.tape, paper.tape_line } }, { lw = 1 })
        c:sprite(w - sheet - px(6), sheet + px(4), tl, math.rad(38),
            { { "r", 0, 0, 0.5, 0.16, 0, 0.02, paper.tape2, paper.tape2_line } }, { lw = 1 })
    end
    if CYq or ACq then
        if CYq then
            terminalQuote(env, c, CYq, o, px, fpx, left, pad + t_head.h + px(16), W, h - px(26))
        else
            manuscriptQuote(env, c, ACq, o, px, fpx, left, pad + t_head.h + px(16), W, h - px(26))
        end
        if o.text then c:region("open", 0, 0, w, h) end
        return c
    end
    if not o.text then
        if o.waiting then
            c:label(o.waiting, fpx(24), w / 2, h / 2, { anchor = "c", valign = "mid", color = tone.muted, max_w = W })
        end
        tape()
        return c
    end
    local t_src = c:text("\xE2\x80\x94 " .. (o.source or ""), fpx(24), { bold = true, color = tone.label, max_w = W })
    local t_sub = o.sub and c:text(o.sub, fpx(20), { bold = true, color = tone.accent2, max_w = W }) or nil
    local foot = t_src.h + (t_sub and (t_sub.h + px(4)) or 0)
    local top = pad + t_head.h + px(10)
    local mark = (o.mark ~= false) and c:text("\xE2\x80\x9C", fpx(96), { bold = true, color = tone.accent }) or nil
    local qx = left + (mark and (floor(mark.w * 0.9) + px(10)) or 0)
    local tw = w - pad - qx
    local t_extra = o.extra and c:textbox(o.extra, fpx(22), tw, 3, { color = tone.muted }) or nil
    local extra_h = t_extra and (t_extra.h + px(10)) or 0
    local room = h - pad - foot - px(14) - top - extra_h
    if t_extra and room < fpx(26) * 2 then
        room, extra_h, t_extra = room + extra_h, 0, nil
    end
    local t_q = fitQuote(c, o.text, tw, room, fpx(36), fpx(22), tone)
    local block = t_q.h + extra_h
    local yy = top + max(0, floor((room + extra_h - block) / 2))
    local sy = min(h - pad - foot, yy + block + px(14))
    if paper then
        -- the ruled lines, one under each line of the quote and on down the page
        local lpx = floor(1.18 * t_q.px + 0.5)
        local first = yy + lpx - floor(t_q.px * 0.12)
        while first - lpx > top do first = first - lpx end
        local lw = max(2, px(2))
        local ry = first
        local snapped = false
        while ry < h - sheet - px(10) do
            c:rect(sheet + px(48) + px(5), ry, w - 2 * sheet - px(48) - px(7), lw, paper.rule)
            -- the source written on the first free line under the quote
            if not snapped and ry - t_src.base - px(2) >= yy + block + px(6) then
                snapped = true
                sy = min(sy, ry - t_src.base - px(2))
                if ry - t_src.base - px(2) <= h - pad - foot then sy = ry - t_src.base - px(2) end
            end
            ry = ry + lpx
        end
    end
    if mark then c:put(mark, left, yy - floor(mark.h * 0.12)) end
    c:put(t_q, qx, yy)
    if t_extra then c:put(t_extra, qx, yy + t_q.h + px(10)) end
    c:put(t_src, qx, sy)
    if t_sub then c:put(t_sub, qx, sy + t_src.h + px(4)) end
    tape()
    c:region("open", 0, 0, w, h)
    return c
end

local function quoteScale(w, h)
    if w < 760 then return min(w / 560, h / 400) end
    return min(w / 1000, h / 340)
end

function P.quote.build(env)
    local w, h = env.w, env.h
    local s = quoteScale(w, h)
    local c = card(env, s)
    local q
    if env.sample then q = SAMPLE_QUOTE
    elseif not D.hasQuotes() then
        return emptyState(env, c, s, T("Quote of the day"), T("No highlights yet"), T("Highlight a line while you read and it can show up here."))
    else
        q = D.quote(env.refresh)
    end
    if q == false or (q and not q.text) then
        return emptyState(env, c, s, T("Quote of the day"), T("No highlights yet"),
            T("Highlight a line while you read and it can show up here."))
    end
    if q and not env.sample then A.state.quote_fp, A.state.quote_text = q.filepath, q.text end
    return drawQuote(env, c, s, { head = T("Quote of the day"), text = q and q.text, source = q and quoteSource(q) })
end

function P.quote.tap(env, region)
    if region == "another" then D.nextQuote() return end
    local fp = A.state.quote_fp
    if fp then D.openQuote(env.ctx, fp, A.state.quote_text) end
end
function P.quote.keep(region) return region == "another" end
function P.quote.controls(region) return region == "another" end

-- ════════════════════════════════════════════════════════════════════════════
-- Quote of the day 2, 3 and 4: more random highlights, each card with a pick
-- of its own. They never show the same highlight as each other or as Quote of
-- the day, and Another on one leaves the rest alone.
-- ════════════════════════════════════════════════════════════════════════════

local MORE_QUOTES = { "quote2", "quote3", "quote4" }

for i, name in ipairs(MORE_QUOTES) do
    P[name] = {
        does = T("opens the book"),
        title = A.tr("Quote of the day %1", i + 1), tone = "tint2", ratio = 0.34, ratio_narrow = 0.6,
        summary = T("Another random highlight of yours each day, never the same one as your other quote cards."),
    }
end

local function bookSource(fp)
    local info = D.info(fp)
    local title, author = info and info.title or "", info and info.author
    if author and author ~= "" then return title .. ", " .. author end
    return title
end

-- Every highlight card `name` may show, in one list: { {fp, e}, ... } (only
-- the books it may pick from, D.quoteFilter, and not in a colour it leaves
-- out, D.quoteSkipColours: each quote card has its own).
-- (helpers kept in one table: this file is near Lua's limit of locals)
local QT = {}
function QT.norm(t) return (t:gsub("%s+", " "):match("^%s*(.-)%s*$")):sub(1, 200) end

local function allHighlights(hl, name)
    local allow, fkey = D.quoteFilter(name)
    local skip, ckey = D.quoteSkipColours(name)
    fkey = (fkey or "") .. "#" .. (ckey or "")
    hl._flat = type(hl._flat) == "table" and hl._flat or {}
    local kept = hl._flat[name or "quote"]
    if kept and kept.key == fkey then return kept.list end
    local flat = {}
    for _, b in ipairs(hl.books) do
        if not allow or allow(b.fp) then
            for _, e in ipairs(b.list) do
                if not (skip and e.color and skip[e.color]) then flat[#flat + 1] = { fp = b.fp, e = e } end
            end
        end
    end
    hl._flat[name or "quote"] = { key = fkey, list = flat }
    return flat
end


-- Where a card is in today's shuffled list: its own place once Another was
-- tapped today, else its own starting place (each card starts on another one).
local function quotePos(name, day)
    local st = A.get(name .. "_state", nil)
    if type(st) == "table" and st.day == day and tonumber(st.pos) then return tonumber(st.pos) end
    for i, n in ipairs(MORE_QUOTES) do if n == name then return i - 1 end end
    return 0
end

-- From place `from` on in a card's list, the first one whose highlight no
-- card before it shows (`taken`: their texts).
local function freePlace(flat, order, taken, from)
    local count = #flat
    local p = from % count
    for _ = 1, count do
        if not taken[QT.norm(flat[order[p + 1]].e.text)] then return p end
        p = (p + 1) % count
    end
    return from % count
end

-- Today's order of a card's list, with no book three times in a row while
-- others are left: Another steps along it, so the same book shows at most
-- twice running.
local _spread = setmetatable({}, { __mode = "k" })
local function spreadOrder(flat, day)
    local kept = _spread[flat]
    if kept and kept.day == day then return kept.list end
    local order = D.dayOrder(#flat, day)
    local list = {}
    for i, v in ipairs(order) do list[i] = v end
    for i = 3, #list do
        local f = flat[list[i]].fp
        if f == flat[list[i - 1]].fp and f == flat[list[i - 2]].fp then
            for j = i + 1, #list do
                if flat[list[j]].fp ~= f then list[i], list[j] = list[j], list[i]; break end
            end
        end
    end
    _spread[flat] = { day = day, list = list }
    return list
end

-- A card's list and today's order of it (nil order when it has nothing).
function QT.cardList(hl, name, day)
    local flat = allHighlights(hl, name)
    if #flat == 0 then return flat, nil end
    return flat, spreadOrder(flat, day)
end

-- Where every quote card is today, settled in order: each skips the
-- highlights the cards before it show, and the one Quote of the day shows
-- (so two never show the same one). { [name] = place }, and the texts shown.
local function quotePlaces(hl, day)
    local taken, places = {}, {}
    local q = D.quotePeek()
    if q and type(q.text) == "string" then taken[QT.norm(q.text)] = true end
    for _, n in ipairs(MORE_QUOTES) do
        local flat, order = QT.cardList(hl, n, day)
        if order then
            local p = freePlace(flat, order, taken, quotePos(n, day))
            places[n] = p
            taken[QT.norm(flat[order[p + 1]].e.text)] = true
        end
    end
    return places
end

-- Another: the next highlight in this card's list that no other card is
-- showing. The other cards are kept where they are, so only this one changes.
function A.quoteAgain(name)
    local hl = D.highlights()
    if not hl then return end
    local day = os.date("%Y-%m-%d")
    local flat, order = QT.cardList(hl, name, day)
    if not order then return end
    local places = quotePlaces(hl, day)
    local taken = {}
    local q = D.quotePeek()
    if q and type(q.text) == "string" then taken[QT.norm(q.text)] = true end
    for _, n in ipairs(MORE_QUOTES) do
        if n ~= name and places[n] then
            local f, o = QT.cardList(hl, n, day)
            taken[QT.norm(f[o[places[n] + 1]].e.text)] = true
            if quotePos(n, day) ~= places[n] then A.set(n .. "_state", { day = day, pos = places[n] }) end
        end
    end
    A.set(name .. "_state", { day = day, pos = freePlace(flat, order, taken, (places[name] or 0) + 1) })
end

for _, name in ipairs(MORE_QUOTES) do
    P[name].build = function(env)
        local s = quoteScale(env.w, env.h)
        local c = card(env, s)
        local head = T("Quote of the day")
        if env.sample then
            return drawQuote(env, c, s, { head = head, text = SAMPLE_QUOTE.text,
                source = SAMPLE_QUOTE.title .. ", " .. SAMPLE_QUOTE.author })
        end
        local hl = D.highlights(env.refresh)
        if not hl then
            return drawQuote(env, c, s, { head = head, waiting = T("Finding your highlights\xE2\x80\xA6") })
        end
        local day = os.date("%Y-%m-%d")
        local flat, order = QT.cardList(hl, name, day)
        if not order then
            return emptyState(env, c, s, head, T("No highlights yet"),
                T("Highlight a line while you read and it can show up here."))
        end
        local pick = flat[order[(quotePlaces(hl, day)[name] or 0) + 1]]
        A.state[name .. "_fp"], A.state[name .. "_text"] = pick.fp, pick.e.text
        return drawQuote(env, c, s, { head = head, text = pick.e.text, source = bookSource(pick.fp) })
    end
    P[name].tap = function(env, region)
        if region == "another" then A.quoteAgain(name) return end
        local fp = A.state[name .. "_fp"]
        if fp then D.openQuote(env.ctx, fp, A.state[name .. "_text"]) end
    end
    P[name].keep = function(region) return region == "another" end
    P[name].controls = function(region) return region == "another" end
end

P.timeline = {
    does = T("opens the reading calendar"),
    title = T("Today's timeline"), tone = "ink", ratio = 0.36, ratio_narrow = 0.6,
    summary = T("When you read today: each sitting on a line through the day, and the book it was."),
}

local function sampleToday()
    local t = os.date("*t")
    local function at(hh, mm) return os.time{ year = t.year, month = t.month, day = t.day, hour = hh, min = mm } end
    return { sittings = {
        { start = at(7, 10), stop = at(7, 32), secs = 1300, title = "Carrie", book = 1 },
        { start = at(12, 40), stop = at(13, 5), secs = 1500, title = "The Haunting of Hill House", book = 2 },
        { start = at(21, 15), stop = at(22, 20), secs = 3900, title = "Carrie", book = 1 },
    } }
end

local function clockShort(t)
    local tt = os.date("*t", t)
    -- KOReader's own clock setting: 24-hour unless twelve-hour is chosen
    if not (G_reader_settings and G_reader_settings:isTrue("twelve_hour_clock")) then
        return string.format("%d:%02d", tt.hour, tt.min)
    end
    local hh = tt.hour % 12
    if hh == 0 then hh = 12 end
    return string.format("%d:%02d", hh, tt.min) .. (tt.hour < 12 and " am" or " pm")
end

local function hourMark(hr)
    if not (G_reader_settings and G_reader_settings:isTrue("twelve_hour_clock")) then
        return tostring(hr % 24)
    end
    if hr == 0 or hr == 24 then return "12a" end
    if hr == 12 then return "12p" end
    return (hr % 12) .. (hr < 12 and "a" or "p")
end

-- The day as a line, sittings as blocks along it. Returns the colour of each book.
local function timelineTrack(c, day, x, y, w, bh, px, fpx, tone, labels)
    local t = os.date("*t")
    local d0 = os.time{ year = t.year, month = t.month, day = t.day, hour = 0, min = 0, sec = 0 }
    local first_hr = 6
    for _, sit in ipairs(day.sittings) do first_hr = min(first_hr, os.date("*t", sit.start).hour) end
    local from = d0 + first_hr * 3600
    local span = 24 * 3600 - first_hr * 3600
    local function xAt(when) return x + w * A.clamp((when - from) / span, 0, 1) end
    local colours, order = {}, 0
    local pal = { tone.series[1], tone.series[2], tone.accent, tone.label }
    for _, sit in ipairs(day.sittings) do
        local k = sit.book or sit.title or 0
        if not colours[k] then order = order + 1; colours[k] = pal[(order - 1) % #pal + 1] end
    end
    local now = os.time()
    -- a downloaded style's own strip (stylepacks.lua)
    local packed = false
    if A.packHas and A.packHas("timeline") then
        local spans = {}
        for _, sit in ipairs(day.sittings) do
            spans[#spans + 1] = { (xAt(sit.start) - x) / w, (xAt(max(sit.stop, sit.start + 60)) - x) / w,
                colours[sit.book or sit.title or 0] }
        end
        packed = A.packCall("timeline", c, x, y, w, bh, spans, now > from and (xAt(now) - x) / w or nil, tone)
    end
    if not packed then
    c:rrect(x, y, w, bh, bh / 2, tone.track)
    for _, sit in ipairs(day.sittings) do
        local k = sit.book or sit.title or 0
        local x1, x2 = xAt(sit.start), xAt(max(sit.stop, sit.start + 60))
        local bw_ = max(bh * 0.5, x2 - x1)
        c:rrect(min(x1, x + w - bw_), y, bw_, bh, min(bh / 2, bw_ / 2), colours[k], tone.track)
    end
    end
    -- now
    if not packed and now > from then
        local nx = xAt(now)
        c:rect(floor(nx - max(1, px(2))), y - px(8), max(2, px(4)), bh + px(16), tone.fg)
    end
    if labels then
        local marks = {}
        for hr = first_hr, 24, 6 do marks[#marks + 1] = hr end
        if marks[#marks] ~= 24 then marks[#marks + 1] = 24 end
        for i, hr in ipairs(marks) do
            local mx = xAt(d0 + hr * 3600)
            local anchor = (i == 1 and "l") or (i == #marks and "r") or "c"
            c:label(hourMark(hr), fpx(19), mx, y + bh + px(6), { bold = true, color = tone.label, anchor = anchor })
        end
    end
    return colours
end

-- ─── the timeline as a skyline ───────────────────────────────────────────────
-- The Skyline look (Cyber): the day as a city at night. Each sitting is a lit
-- tower, as wide as the sitting was long and taller the longer it was, over
-- a dim skyline; "now" is a red line.

local function skylineTrack(c, CY, day, x, y, w, bh, px, fpx, tone, labels)
    local t = os.date("*t")
    local d0 = os.time{ year = t.year, month = t.month, day = t.day, hour = 0, min = 0, sec = 0 }
    local first_hr = 6
    for _, sit in ipairs(day.sittings) do first_hr = min(first_hr, os.date("*t", sit.start).hour) end
    local from = d0 + first_hr * 3600
    local span = 24 * 3600 - first_hr * 3600
    local function xAt(when) return x + w * A.clamp((when - from) / span, 0, 1) end
    local base = y + bh
    -- the dim city behind: a block every half hour, of a height that is the
    -- same every day
    local dim = A.mix(tone.bg, tone.track, 0.7)
    local slots = (24 - first_hr) * 2
    for i = 0, slots - 1 do
        local hgt = 0.18 + ((i * 37 + 11) % 23) / 23 * 0.42
        local bx0 = floor(x + w * i / slots)
        local bx1 = floor(x + w * (i + 1) / slots) - max(1, px(2))
        local bhh = floor(bh * hgt)
        if bx1 > bx0 then c:rect(bx0, base - bhh, bx1 - bx0, bhh, dim) end
    end
    c:rect(x, base, w, max(1, px(2)), tone.border or tone.muted)
    local colours, order = {}, 0
    local pal = { tone.series[1], tone.series[2], tone.accent, tone.label }
    for _, sit in ipairs(day.sittings) do
        local k = sit.book or sit.title or 0
        if not colours[k] then order = order + 1; colours[k] = pal[(order - 1) % #pal + 1] end
        local col = colours[k]
        local x1, x2 = xAt(sit.start), xAt(max(sit.stop, sit.start + 60))
        local bw_ = max(floor(bh * 0.3), floor(x2 - x1))
        local bx0 = floor(min(x1, x + w - bw_))
        local tall = floor(bh * A.clamp(0.4 + (sit.secs or 0) / 3600 * 0.6, 0.4, 1))
        CY.bar(c, bx0, base - tall, bw_, tall, col, tone.bg, max(1, px(3)))
        -- lit windows
        local win = max(2, px(4))
        local step = win * 3
        if bw_ >= step + win then
            for wy = base - tall + px(10), base - win - px(4), step do
                for wx = bx0 + win + px(2), bx0 + bw_ - 2 * win, step do
                    c:rect(wx, wy, win, win, col)
                end
            end
        end
    end
    -- now
    local now = os.time()
    if now > from then
        local nx = floor(xAt(now))
        c:rect(nx - max(1, px(1)), y - px(10), max(2, px(3)), bh + px(10), tone.alert)
        CY.diamond(c, nx, y - px(10), max(3, px(7)), tone.alert)
    end
    if labels then
        local marks = {}
        for hr = first_hr, 24, 6 do marks[#marks + 1] = hr end
        if marks[#marks] ~= 24 then marks[#marks + 1] = 24 end
        for i, hr in ipairs(marks) do
            local mx = xAt(d0 + hr * 3600)
            local anchor = (i == 1 and "l") or (i == #marks and "r") or "c"
            c:label(hourMark(hr), fpx(19), mx, base + px(8), { bold = true, color = tone.label, anchor = anchor })
        end
    end
    return colours
end

-- ─── the timeline as a celestial chart ───────────────────────────────────────
-- The Celestial look (Dark Academia): the day along an engraved baseline
-- with hour ticks, the sun's path dotted over it from a sun to a moon, each
-- sitting a bar of ink on the line, and a star on the path for now.

local function celestialTrack(c, AC, day, x, y, w, bh, px, fpx, tone, labels)
    local t = os.date("*t")
    local d0 = os.time{ year = t.year, month = t.month, day = t.day, hour = 0, min = 0, sec = 0 }
    local first_hr = 6
    for _, sit in ipairs(day.sittings) do first_hr = min(first_hr, os.date("*t", sit.start).hour) end
    local from = d0 + first_hr * 3600
    local span = 24 * 3600 - first_hr * 3600
    local function frac(when) return A.clamp((when - from) / span, 0, 1) end
    local base = y + floor(bh * 0.8)
    local ink = tone.fg
    local br = AC.brass(tone)
    local arc_h = bh * 0.62
    local function arcY(f) return base - arc_h * (1 - (2 * f - 1) ^ 2) end
    local dots = max(12, floor(w / px(14)))
    local dim = A.mix(tone.bg, tone.fg, 0.4)
    for i = 1, dots - 1 do
        local f = i / dots
        c:disc(x + w * f, arcY(f), max(1, px(1.8)), dim)
    end
    c:rect(x, base, w, max(1, px(2)), ink)
    for hr = first_hr, 24 do
        local tx = floor(x + w * frac(d0 + hr * 3600))
        local tall = (hr % 6 == 0) and px(10) or px(4)
        c:rect(tx, base - tall, max(1, px(2)), tall, ink)
    end
    local gr = max(4, px(9))
    AC.sun(c, x + gr * 2, base - arc_h * 0.55, gr, br)
    AC.moon(c, x + w - gr * 2, base - arc_h * 0.55, gr * 1.1, A.mix(tone.bg, tone.fg, 0.55))
    local colours, order = {}, 0
    local pal = { tone.series[1], tone.series[2], tone.accent, tone.label }
    for _, sit in ipairs(day.sittings) do
        local k = sit.book or sit.title or 0
        if not colours[k] then order = order + 1; colours[k] = pal[(order - 1) % #pal + 1] end
        local x1 = x + w * frac(sit.start)
        local x2 = x + w * frac(max(sit.stop, sit.start + 60))
        local bw_ = max(px(5), floor(x2 - x1))
        local bx = floor(min(x1, x + w - bw_))
        local sh = max(4, floor(bh * 0.17))
        c:rect(bx, base - sh, bw_, sh, colours[k])
    end
    local now = os.time()
    if now > from then
        local f = frac(now)
        AC.star(c, x + w * f, arcY(f), max(5, px(11)), tone.accent)
    end
    if labels then
        local marks = {}
        for hr = first_hr, 24, 6 do marks[#marks + 1] = hr end
        if marks[#marks] ~= 24 then marks[#marks + 1] = 24 end
        for i, hr in ipairs(marks) do
            local mx = x + w * frac(d0 + hr * 3600)
            local anchor = (i == 1 and "l") or (i == #marks and "r") or "c"
            c:label(hourMark(hr), fpx(19), mx, base + px(8), { bold = true, color = tone.label, anchor = anchor })
        end
    end
    return colours
end

-- ─── the timeline as a sky ───────────────────────────────────────────────────
-- The Sky look: the day as a strip of sky from a sun in the morning to a moon
-- and stars at night; each daytime sitting a cloud, each evening one a star,
-- bigger the longer it was, and a little heart over "now".

local function skyOn() return A.get("timeline_look", "plain") == "sky" end
local SKY = {   -- hour, colour
    { 0, { 54, 62, 108 } }, { 5, { 120, 118, 168 } }, { 6, { 250, 214, 190 } }, { 8, { 206, 230, 248 } },
    { 15, { 192, 224, 248 } }, { 17.5, { 250, 210, 176 } }, { 19, { 236, 160, 150 } }, { 20.5, { 128, 120, 176 } },
    { 22, { 70, 78, 128 } }, { 24, { 44, 50, 94 } },
}
local function skyAt(hr)
    for i = 2, #SKY do
        local a, b = SKY[i - 1], SKY[i]
        if hr <= b[1] then return A.mix(a[2], b[2], (hr - a[1]) / (b[1] - a[1])) end
    end
    return SKY[#SKY][2]
end
local CLOUD, CLOUD_EDGE = { 255, 255, 255 }, { 150, 168, 188 }
local STAR, STAR_EDGE = { 255, 230, 130 }, { 214, 170, 50 }
local function cloudParts()
    return {
        { "e", 0, 0.12, 0.5, 0.2, 0, CLOUD },
        { "e", -0.26, 0.04, 0.24, 0.2, 0, CLOUD },
        { "e", 0.04, -0.1, 0.28, 0.27, 0, CLOUD },
        { "e", 0.3, 0.04, 0.2, 0.17, 0, CLOUD },
    }
end
local function starParts() return { { "*", 0, 0, 0.5, STAR } } end
-- a sitting's little picture: a cloud by day, a star by night
local function sittingIcon(c, cx, cy, size, night, px)
    if night then
        c:sprite(cx, cy, size, 0, starParts(), { halo = max(1, px(2)), halo_col = STAR_EDGE })
    else
        c:sprite(cx, cy, size * 1.5, 0, cloudParts(), { halo = max(1, px(2)), halo_col = CLOUD_EDGE })
    end
end

local function skyTrack(c, day, x0, y, w0, sh, px, fpx, tone, labels)
    -- the sun just before the strip, the moon just after it
    local icon = floor(sh * 0.78)
    local x, w = x0 + icon + px(10), w0 - 2 * (icon + px(10))
    local t = os.date("*t")
    local d0 = os.time{ year = t.year, month = t.month, day = t.day, hour = 0, min = 0, sec = 0 }
    local first_hr = 6
    for _, sit in ipairs(day.sittings) do first_hr = min(first_hr, os.date("*t", sit.start).hour) end
    local from = d0 + first_hr * 3600
    local span = 24 * 3600 - first_hr * 3600
    local function xAt(when) return x + w * A.clamp((when - from) / span, 0, 1) end
    local function hourAtX(xx) return first_hr + (24 - first_hr) * (xx - x) / w end
    -- the sky, a column at a time, with round ends
    local r = floor(sh * 0.32)
    local step = max(1, px(2))
    for xx = floor(x), floor(x + w) - 1, step do
        local d = min(xx - x, x + w - xx - 1)
        local inset = 0
        if d < r then inset = floor(r - math.sqrt(max(0, r * r - (r - d) * (r - d))) + 0.5) end
        c:rect(xx, y + inset, step, sh - 2 * inset, skyAt(hourAtX(xx + step / 2)))
    end
    -- a few stars in the night sky
    local night_x = xAt(d0 + 21 * 3600)
    if x + w - night_x > sh then
        for k = 1, 6 do
            local sx = night_x + (x + w - night_x - sh * 0.9) * ((k * 0.37) % 1)
            local sy = y + sh * (0.22 + ((k * 0.53) % 1) * 0.56)
            c:sprite(sx, sy, sh * (0.12 + (k % 3) * 0.04), 0, { { "*", 0, 0, 0.5, { 236, 236, 250 } } })
        end
    end
    -- the sun in the morning, the moon at night
    local sun = { 255, 204, 80 }
    local sun_parts = { { "e", 0, 0, 0.26, 0.26, 0, sun, { 226, 160, 40 } } }
    for k = 0, 7 do
        local a = k * math.pi / 4
        sun_parts[#sun_parts + 1] = { "s", 0.36 * math.cos(a), 0.36 * math.sin(a), 0.48 * math.cos(a), 0.48 * math.sin(a), 0.05, sun }
    end
    c:sprite(x0 + icon / 2, y + sh / 2, icon, 0, sun_parts, { lw = max(1, px(2)) })
    local mx = x0 + w0 - icon / 2
    local moon = tone.dark and { 250, 240, 200 } or { 236, 214, 120 }
    c:sprite(mx, y + sh / 2, icon * 0.9, 0, {
        { "e", 0, 0, 0.4, 0.4, 0, moon, { 196, 170, 80 } },
        { "e", 0.2, -0.12, 0.33, 0.33, 0, tone.bg },
    }, { lw = max(1, px(2)) })
    -- the sittings: clouds by day, stars by night, bigger the longer
    for _, sit in ipairs(day.sittings) do
        local hr = os.date("*t", sit.start).hour
        local night = hr >= 19 or hr < 5
        local mins = (sit.secs or 0) / 60
        local size = sh * A.clamp(0.42 + mins / 120, 0.42, 0.95)
        local cx = (xAt(sit.start) + xAt(max(sit.stop, sit.start + 60))) / 2
        cx = A.clamp(cx, x + size * 0.6, x + w - size * 0.6)
        sittingIcon(c, cx, y + sh / 2, size, night, px)
    end
    -- now: a thin line through the sky and a little heart over it
    local now = os.time()
    if now > from then
        local nx = xAt(now)
        c:rect(floor(nx - max(1, px(1))), y, max(2, px(3)), sh, { 255, 255, 255 })
        local hs = max(px(14), sh * 0.32)
        local fill, line = cozyHeart(tone)
        c:heart(nx, y - hs * 0.55, hs, hs, { outer = 1, line = line, fill = fill, track = fill, t = max(1, px(2)) })
    end
    if labels then
        local marks = {}
        for hr = first_hr, 24, 6 do marks[#marks + 1] = hr end
        if marks[#marks] ~= 24 then marks[#marks + 1] = 24 end
        for i, hr in ipairs(marks) do
            local mxx = xAt(d0 + hr * 3600)
            local anchor = (i == 1 and "l") or (i == #marks and "r") or "c"
            c:label(hourMark(hr), fpx(19), mxx, y + sh + px(6), { bold = true, color = tone.label, anchor = anchor })
        end
    end
    return {}
end

function P.timeline.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 1000, h / 340)
    if w < 760 then s = min(w / 560, h / 420) end
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local day = env.sample and sampleToday() or D.today(env.refresh)
    if day == false then
        return emptyState(env, c, s, T("Today's timeline"), T("No reading statistics"), T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(36)
    local W = w - 2 * pad
    local t_head = c:label(T("Today"), fpx(24), pad, pad, { bold = true, caps = true, color = tone.accent, max_w = W * 0.5 })
    if not day then return c end
    local secs = 0
    for _, sit in ipairs(day.sittings) do secs = secs + sit.secs end
    local n = #day.sittings
    local right = n > 0 and (A.fmtMinutes(secs / 60) .. "  \xC2\xB7  " .. A.plural(n, "sitting", "sittings")) or T("Nothing read yet")
    local t_r = c:text(right, fpx(24), { bold = true, color = n > 0 and tone.fg or tone.muted })
    if t_head.w + t_r.w + px(20) <= W then c:put(t_r, w - pad, pad + t_head.base, "r", "base") end
    local sky = skyOn()
    local CYk = not sky and cyLook("timeline_look", "skyline")
    local ACk = not sky and not CYk and acLook("timeline_look", "celestial")
    local y = pad + t_head.h + px((sky or CYk or ACk) and 30 or 22)
    local bh = sky and max(16, px(56)) or CYk and max(16, px(72)) or ACk and max(16, px(66)) or max(8, px(34))
    local colours = sky and skyTrack(c, day, pad, y, W, bh, px, fpx, tone, true)
        or CYk and skylineTrack(c, CYk, day, pad, y, W, bh, px, fpx, tone, true)
        or ACk and celestialTrack(c, ACk, day, pad, y, W, bh, px, fpx, tone, true)
        or timelineTrack(c, day, pad, y, W, bh, px, fpx, tone, true)
    y = y + bh + px((CYk or ACk) and 8 or 6) + c:text("12a", fpx(19), { bold = true }).h + px(12)
    -- the sittings, newest first, as many as fit
    local t_probe = c:text("Ag", fpx(24), { bold = true })
    local row_h = t_probe.h + px(2)
    local fit = floor((h - floor(pad * 0.6) - y + px(8)) / row_h)
    if n == 0 then
        if fit >= 1 then
            c:label(T("Open a book and each sitting shows up here."), fpx(22), pad, y, { color = tone.muted, max_w = W })
        end
    else
        local cols = (W >= px(sky and 820 or 1100) and fit < n) and 2 or 1
        local cw = (W - (cols - 1) * px(30)) / cols
        local shown = min(n, fit * cols)
        for i = 1, shown do
            local sit = day.sittings[n - i + 1]
            local col_i = floor((i - 1) / fit)
            local row_i = (i - 1) % fit
            local x = pad + col_i * (cw + px(30))
            local yy = y + row_i * row_h
            local dot = max(4, px(16))
            local k = sit.book or sit.title or 0
            if sky then
                -- the sitting's cloud or star beside its time
                local hr = os.date("*t", sit.start).hour
                dot = max(px(14), floor(t_probe.h * 0.8))
                sittingIcon(c, x + dot / 2, yy + t_probe.h / 2, dot * 0.9, hr >= 19 or hr < 5, px)
            elseif CYk then
                CYk.diamond(c, x + dot / 2, yy + t_probe.h / 2, dot * 0.62, colours[k] or tone.accent)
            elseif ACk then
                ACk.seal(c, x + dot / 2, yy + t_probe.h / 2, dot * 0.5, colours[k] or tone.accent)
            else
                c:rrect(x, yy + t_probe.h / 2 - dot / 2, dot, dot, dot / 2, colours[k] or tone.accent)
            end
            local t_when = c:text(clockShort(sit.start), fpx(24), { bold = true, color = tone.fg })
            local t_len = c:text(A.fmtMinutes(sit.secs / 60), fpx(24), { bold = true, color = tone.label })
            local tx = x + dot + px(12)
            c:put(t_when, tx, yy)
            c:put(t_len, x + cw, yy, "r")
            local bx = tx + max(t_when.w, c:text("10:00 pm", fpx(24), { bold = true }).w) + px(18)
            local room = x + cw - t_len.w - px(16) - bx
            if room > px(60) and sit.title then
                c:label(sit.title, fpx(24), bx, yy, { color = tone.muted, max_w = room })
            end
        end
    end
    return c
end

function P.timeline.tap(env) D.dispatch("stats_calendar_view") end

-- ════════════════════════════════════════════════════════════════════════════
-- Cover calendar: each day of the month with the cover of the book you read
-- most that day, and the same for this week. Tap a day for its books.
-- ════════════════════════════════════════════════════════════════════════════

P.calendar = {
    does = T("opens a day's books"),
    title = T("Cover calendar"), tone = "ink", ratio = 1.05, ratio_narrow = 1.2,
    summary = T("Every day this month with the cover of the book you read most that day. Tap a day for its books. Needs the statistics plugin."),
}

P.cover_week = {
    does = T("opens a day's books"),
    title = T("Week in covers"), tone = "ink", ratio = 0.42, ratio_narrow = 0.6,
    summary = T("This week with the cover of the book you read each day. Tap a day for its books. Needs the statistics plugin."),
}

-- A month or week of made-up reading for the module picker's preview.
local function sampleCoverDays(from_t, n)
    local titles = { "Carrie", "The Haunting of Hill House", "Piranesi" }
    local out = {}
    for i = 0, n - 1 do
        if (i * 7) % 5 ~= 1 then
            local d = os.date("%Y-%m-%d", from_t + i * 86400 + 43200)
            out[d] = { { title = titles[(floor(i / 4) % 3) + 1], secs = 1200 + (i * 613) % 3600, pages = 20 + i } }
            if i % 6 == 2 then out[d][2] = { title = titles[((floor(i / 4) + 1) % 3) + 1], secs = 600, pages = 9 } end
        end
    end
    return out
end

local function dayKey(y, m, d) return string.format("%04d-%02d-%02d", y, m, d) end

-- One day, flat like the Cover Calendar plugin: a day with reading is its
-- cover (a second book fanned behind it, "+N" for more), centred with room
-- around it; a day without is just its number. Today's number sits on a
-- pill, and today's cover gets a bar underneath.
-- The Brackets calendar look: how a day's reading shows, by its minutes
-- (two hours or more in the first accent, half an hour in the second).
local function minutesColour(secs, tone)
    if secs >= 7200 then return tone.accent, tone.bg end
    if secs >= 1800 then return tone.accent2, tone.bg end
    return tone.track, tone.fg
end
local function bracketsOn() return not polaroidOn() and cyLook("calendar_look", "brackets") end
local function giltOn() return not polaroidOn() and acLook("calendar_look", "gilt") end

-- The time read under a day's cover: plain, or (Brackets) on a coloured tag.
local function timeTag(c, CY, secs, size, cx, y, tone, max_w, AC)
    local txt = A.fmtMinutes(secs / 60)
    if AC then
        -- (Gilt frames: on a small brass plate)
        local t = c:text(txt, size, { serif = true, bold = true, color = { 43, 33, 24 }, max_w = max_w - size })
        local pw, ph = t.w + floor(size * 0.8), t.h + 2
        c:rect(floor(cx - pw / 2), floor(y), pw, ph, AC.GOLD_DARK)
        c:rect(floor(cx - pw / 2) + 1, floor(y) + 1, pw - 2, ph - 2, { 201, 162, 74 })
        c:put(t, cx, y + ph / 2, "c", "mid")
    elseif CY then
        local bg, fg = minutesColour(secs, tone)
        CY.chip(c, txt, size, cx, y, bg, fg, { anchor = "c", max_w = max_w })
    else
        c:label(txt, size, cx, y, { bold = true, anchor = "c", color = tone.label, max_w = max_w })
    end
end

local function coverCell(c, x, y, w, h, day_n, books, o, px, fpx, tone)
    local is_today, future = o.today, o.future
    if books and books[1] and o.polaroid then
        local L = o.polaroid
        local ratio = o.ratio or 0.84
        local bar = max(3, px(6))
        local below = is_today and (bar + px(5)) or 0
        local two = books[2] ~= nil
        local ang = o.tilt or 0
        -- as big as fits, with room to turn (and for a second one behind)
        -- (a little over the cell's height is fine: pinned photos overlap)
        local pw = min(w * ratio / (1.05 + (two and 0.13 or 0)), (h * ratio - below) * 1.07 / (POLA_RATIO + 0.04))
        local ph = pw * POLA_RATIO
        local cx = x + w / 2 - (two and pw * 0.07 or 0)
        local cy = y + (h - below) / 2
        if two then polaroid(c, cx + pw * 0.15, cy + pw * 0.03, pw, -ang * 1.2, books[2], nil, nil, px, L) end
        local cap_px = max(minFont(), floor(pw * POLA_B * 0.66))
        polaroid(c, cx, cy, pw, ang, books[1], o.caption, cap_px, px, L)
        if #books > 2 and o.num_px then
            local t_more = c:text("+" .. (#books - 2), o.num_px, { bold = true, color = tone.btn_fg })
            local mw, mh = t_more.w + px(10), t_more.h
            local mx, my = cx + pw * 0.5 + (two and pw * 0.15 or 0) - mw + px(2), cy + ph * 0.5 - mh + px(2)
            c:rrect(mx, my, mw, mh, mh * 0.3, tone.label)
            c:put(t_more, mx + mw / 2, my + mh / 2, "c", "mid")
        end
        local box = { x = floor(cx - pw / 2), y = floor(cy - ph / 2), w = floor(pw + (two and pw * 0.15 or 0)), h = floor(ph), captioned = true }
        if is_today then
            c:rrect(cx - pw * 0.4, cy + ph / 2 + px(6), pw * 0.8, bar, bar / 2, tone.accent)
            box.h = box.h + px(6) + bar
        end
        return box
    end
    if books and books[1] then
        local ratio = o.ratio or 0.84
        local bar = max(3, px(6))
        local room_w, room_h = w * ratio, h * ratio - (is_today and (bar + px(5)) or 0)
        local two = books[2] ~= nil
        local fan = two and max(3, floor(min(room_w, room_h * 2 / 3) * 0.13)) or 0
        -- a 2:3 cover that fits the room, leaving space for the fanned one
        local ch = min(room_h - fan / 2, (room_w - fan) * 1.5)
        local cw = floor(ch * 2 / 3)
        ch = floor(ch)
        local bx = floor(x + (w - cw - fan) / 2)
        local by = floor(y + (h - ch - fan / 2 - (is_today and (bar + px(5)) or 0)) / 2)
        local CY = o.cy
        local AC = not CY and o.ac
        if CY then
            -- the cover in brackets coloured by the day's minutes; a second
            -- book is an outline set off behind it
            local secs = 0
            for _, e in ipairs(books) do secs = secs + (e.secs or 0) end
            local col = minutesColour(secs, tone)
            if col == tone.track then col = tone.border or tone.muted end
            if two then c:frame(bx + fan, by + floor(fan / 2), cw, ch, 0, max(1, px(2)), tone.accent2, tone.bg) end
            CY.cover(c, books[1].fp, bx, by, cw, ch, { title = books[1].title, color = col })
        elseif AC then
            -- hung in a gilt frame; a second book is a frame behind it
            if two then c:frame(bx + fan, by + floor(fan / 2), cw, ch, 0, max(1, px(2)), AC.GOLD, tone.bg) end
            AC.frameCover(c, books[1].fp, bx, by, cw, ch, { title = books[1].title, mat = 0.05 })
        else
            if two then
                c:cover(books[2].fp, bx + fan, by + floor(fan / 2), cw, ch, { title = books[2].title, edge = tone.border or tone.track })
            end
            c:cover(books[1].fp, bx, by, cw, ch, { title = books[1].title, edge = tone.border or tone.track })
            -- a downloaded style can dress it (stylepacks.lua)
            if A.packHas and A.packHas("calendarCover") then
                A.packCall("calendarCover", c, bx, by, cw + fan, ch + floor(fan / 2), tone, { today = is_today })
            end
        end
        if #books > 2 and o.num_px then
            local t_more = c:text("+" .. (#books - 2), o.num_px, { bold = true, color = tone.btn_fg })
            local mw, mh = t_more.w + px(10), t_more.h
            local mx, my = bx + cw + fan - mw + px(4), by + ch + floor(fan / 2) - mh + px(4)
            c:rrect(mx, my, mw, mh, mh * 0.3, tone.label)
            c:put(t_more, mx + mw / 2, my + mh / 2, "c", "mid")
        end
        local bh = ch + floor(fan / 2)
        if is_today then
            if CY then
                CY.slant(c, bx, by + bh + px(5), cw + fan, bar, tone.accent, bar)
            else
                c:rrect(bx, by + bh + px(5), cw + fan, bar, bar / 2, tone.accent)
            end
            bh = bh + px(5) + bar
        end
        return { x = bx, y = by, w = cw + fan, h = bh }
    end
    if not (o.cy or o.ac) and A.packHas and A.packHas("calendarEmpty")
            and A.packCall("calendarEmpty", c, x, y, w, h, day_n, tone, { today = is_today, future = future, num_px = o.num_px }) then
        return
    end
    local t_n = c:text(tostring(day_n), o.num_px, { bold = true,
        color = is_today and tone.btn_fg or (future and A.mix(tone.bg, tone.label, 0.45) or tone.label) })
    if is_today then
        local pw, ph = t_n.w + px(18), t_n.h + px(6)
        c:rrect(x + (w - pw) / 2, y + (h - ph) / 2, pw, ph, ph * 0.35, tone.btn)
    end
    c:put(t_n, x + w / 2, y + h / 2, "c", "mid")
end

local function calendarDays(env, which)
    if env.sample then
        if which == "week" then
            local t = os.date("*t")
            local back = (t.wday - D.weekStart()) % 7
            return sampleCoverDays(os.time{ year = t.year, month = t.month, day = t.day - back, hour = 0 }, back + 1)
        end
        local y, m = A.viewMonth()
        return sampleCoverDays(os.time{ year = y, month = m, day = 1, hour = 0 }, tonumber(os.date("%d")) or 20)
    end
    return D.coverDays(env.refresh, which)
end

local function periodTotals(days)
    local secs, pages, seen, n = 0, 0, {}, 0
    for _, list in pairs(days or {}) do
        for _, e in ipairs(list) do
            secs = secs + (e.secs or 0)
            pages = pages + (e.pages or 0)
            local k = e.fp or e.title
            if k and not seen[k] then seen[k] = true; n = n + 1 end
        end
    end
    return n, secs, pages
end

-- The month in three figures across the top: pages, books, time read.
local function calendarStats(c, days, x, y, W, px, fpx, tone)
    local n, secs, pages = periodTotals(days)
    local figs = {
        { A.thousands(pages), T("Pages read"), tone.series[1] },
        { tostring(n), T("Books read"), tone.series[2] },
        { hoursText(secs), T("Time read"), tone.fg },
    }
    -- one line: each figure with its label beside it, the three spread out
    local f_big, f_small = fpx(32), fpx(19)
    local items, total = {}, 0
    for i, f in ipairs(figs) do
        local t_v = c:text(f[1], f_big, { bold = true, color = f[3] })
        local t_l = c:text(f[2], f_small, { bold = true, color = tone.label })
        items[i] = { t_v, t_l }
        total = total + t_v.w + px(10) + t_l.w
    end
    if total > W * 0.94 then
        -- too narrow for the labels: the figures alone
        for _, it in ipairs(items) do it[2] = nil end
    end
    local h_line = items[1][1].h
    local cw = W / 3
    for i, it in ipairs(items) do
        local t_v, t_l = it[1], it[2]
        local wi = t_v.w + (t_l and (px(10) + t_l.w) or 0)
        local ix = (i == 1 and x) or (i == 3 and (x + W - wi)) or (x + cw + (cw - wi) / 2)
        c:put(t_v, ix, y)
        if t_l then c:put(t_l, ix + t_v.w + px(10), y + t_v.base, "l", "base") end
    end
    return h_line
end

-- Month or year, this card: Year/Month tapped, else its setting.
function P.calendar.view(env)
    local v = A.state["cal_view_" .. tostring(env.name or "calendar")]
    return v or env.cfg("show", "month")
end
-- The year it shows: stepped with its arrows, else the month's year.
function P.calendar.yearShown(env)
    local y = tonumber(A.state["cal_year_" .. tostring(env.name or "calendar")])
    if y then return y end
    local y_v = A.viewMonth()
    return y_v
end

-- The whole year in the card: a row a month with the covers of the books
-- finished in it (a busy month fans them out), rows close together so the
-- covers are as big as the card allows; ‹ › through the years, Month back.
function P.calendar.buildYear(env, c, s, px, fpx)
    local w, h, tone = env.w, env.h, env.tone
    local now_y = tonumber(os.date("%Y"))
    local y = P.calendar.yearShown(env)
    local yr
    if env.sample then
        yr = { months = {} }
        local titles = { "Carrie", "The Haunting of Hill House", "Piranesi", "Rebecca", "Circe" }
        for m = 1, 12 do
            yr.months[m] = {}
            for k = 1, (m * 7) % 4 + 1 do yr.months[m][k] = { title = titles[(m + k) % #titles + 1] } end
        end
    else
        yr = D.yearOf(env.refresh, y)
    end
    local pad = px(20)
    local pill = fpx(56)
    local bw_ = max(2, px(3))
    local function button(label_t, x_right, width, id, on)
        local col = on == false and A.mix(tone.fg, tone.bg, 0.7) or (tone.border or tone.fg)
        c:frame(x_right - width, pad, width, pill, pill / 2, bw_, col, tone.bg)
        c:put(label_t, x_right - width / 2, pad + pill / 2, "c", "mid")
        if on ~= false then c:region(id, x_right - width, pad, width, pill, px(8)) end
        return x_right - width - px(12)
    end
    local aw = floor(pill * 1.6)
    local ax = w - pad
    local dim = A.mix(tone.fg, tone.bg, 0.7)
    ax = button(c:text("\xE2\x80\xBA", fpx(44), { bold = true, color = y < now_y and tone.fg or dim }), ax, aw, "ynext", y < now_y)
    ax = button(c:text("\xE2\x80\xB9", fpx(44), { bold = true, color = y > now_y - 10 and tone.fg or dim }), ax, aw, "yprev", y > now_y - 10)
    local t_month = c:text(T("Month"), fpx(24), { bold = true, color = tone.fg })
    ax = button(t_month, ax, max(aw, t_month.w + fpx(40)), "monthview")
    local total = 0
    for m = 1, 12 do total = total + #(yr and yr.months and yr.months[m] or {}) end
    c:label(tostring(y), fpx(26), pad, pad + pill / 2, { bold = true, caps = true, color = tone.accent, valign = "mid", max_w = max(px(60), ax - pad) })
    local top = pad + pill + px(10)
    if not yr then
        c:label("\xE2\x80\xA6", fpx(30), w / 2, (top + h) / 2, { anchor = "c", valign = "mid", color = tone.muted })
        return c
    end
    -- the year in figures, as the month's: pages, books, time
    local pages, secs = 0, 0
    if env.sample then
        pages, secs = 18420, 640 * 3600
    else
        local st = D.stats(env.refresh)
        local mp, ms = D.yearMonths(st, y)
        for m = 1, 12 do pages, secs = pages + (mp[m] or 0), secs + (ms[m] or 0) end
    end
    local figs = {
        { A.thousands(pages), T("Pages read"), tone.series[1] },
        { tostring(total), T("Books read"), tone.series[2] },
        { hoursText(secs), T("Time read"), tone.fg },
    }
    local W = w - 2 * pad
    local f_big, f_small = fpx(32), fpx(19)
    local items, tw = {}, 0
    for i, f in ipairs(figs) do
        local t_v = c:text(f[1], f_big, { bold = true, color = f[3] })
        local t_l = c:text(f[2], f_small, { bold = true, color = tone.label })
        items[i] = { t_v, t_l }
        tw = tw + t_v.w + px(10) + t_l.w
    end
    if tw > W * 0.94 then for _, it in ipairs(items) do it[2] = nil end end
    local cw3 = W / 3
    for i, it in ipairs(items) do
        local t_v, t_l = it[1], it[2]
        local wi = t_v.w + (t_l and (px(10) + t_l.w) or 0)
        local ix = (i == 1 and pad) or (i == 3 and (pad + W - wi)) or (pad + cw3 + (cw3 - wi) / 2)
        c:put(t_v, ix, top)
        if t_l then c:put(t_l, ix + t_v.w + px(10), top + t_v.base, "l", "base") end
    end
    top = top + items[1][1].h + px(10)
    c:rect(pad, top, W, max(1, px(2)), tone.track)
    top = top + px(8)
    -- the rows, a hair apart
    local gap = max(1, px(2))
    local rh = floor((h - top - pad - 11 * gap) / 12)
    local fill = A.mix(tone.bg, tone.fg, tone.dark and 0.12 or 0.06)
    local ch = max(4, rh - max(2, px(2)))
    local cw = floor(ch * 2 / 3)
    local this_m = (y == now_y) and tonumber(os.date("%m")) or 13
    local f_m = max(minFont(), min(fpx(21), floor(rh * 0.3)))
    -- the month column as wide as the widest name
    local lab_w = 0
    for m = 1, 12 do
        local t = c:text(A.date("%b", os.time{ year = 2001, month = m, day = 15, hour = 12 }), f_m, { bold = true, caps = true })
        lab_w = max(lab_w, t.w)
    end
    lab_w = lab_w + px(24)
    for m = 1, 12 do
        local y0 = top + (m - 1) * (rh + gap)
        local list = yr.months and yr.months[m] or {}
        c:rrect(pad, y0, w - 2 * pad, rh, min(px(12), floor(rh / 4)), fill)
        local mt = os.time{ year = y, month = m, day = 15, hour = 12 }
        c:label(A.date("%b", mt), f_m, pad + lab_w / 2, y0 + rh / 2, { bold = true, caps = true, anchor = "c", valign = "mid",
            color = m > this_m and A.mix(tone.muted or tone.fg, tone.bg, 0.4) or (m == this_m and tone.accent or tone.fg) })
        local x0 = pad + lab_w
        local room = w - pad - max(2, px(4)) - x0
        local n = #list
        if n > 0 then
            local step = cw + max(1, px(3))
            if n * step > room then step = max(floor(cw * 0.2), floor((room - cw) / max(1, n - 1))) end
            local cy = y0 + floor((rh - ch) / 2)
            for k, it in ipairs(list) do
                c:cover(it.fp, x0 + (k - 1) * step, cy, cw, ch, { title = it.title, edge = tone.border or tone.bg })
            end
            if not env.sample then c:region("ymonth:" .. m, pad, y0, w - 2 * pad, rh) end
        end
    end
    return c
end

function P.calendar.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 1100, h / 1150)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    if P.calendar.view(env) == "year" then return P.calendar.buildYear(env, c, s, px, fpx) end
    local days = calendarDays(env, "month")
    if days == false then
        return emptyState(env, c, s, T("Cover calendar"), T("No reading statistics"), T("Turn on KOReader's Reading statistics plugin."))
    end
    local y_v, m_v, current = A.viewMonth()
    local pad = px(20)
    local W = w - 2 * pad
    local top = pad
    -- the month and its arrows: the card's own, unless it sits on a Dashboard
    -- page whose title already shows them
    if not (env.nested and env.page_heading) then
        -- wide buttons, easy to hit: Today (when you've stepped away), back, forward
        local pill = fpx(60)
        local aw = floor(pill * 1.7)
        local bw_ = max(2, px(3))
        local function button(label_t, x_right, width, id)
            c:frame(x_right - width, top, width, pill, pill / 2, bw_, tone.border or tone.fg, tone.bg)
            c:put(label_t, x_right - width / 2, top + pill / 2, "c", "mid")
            c:region(id, x_right - width, top, width, pill, px(8))
            return x_right - width - px(14)
        end
        local ax = w - pad
        if not current then
            ax = button(c:text("\xE2\x80\xBA", fpx(46), { bold = true, color = tone.fg }), ax, aw, "next")
        end
        if (tonumber(A.state.month_offset) or 0) > -D.BACK_MONTHS then
            ax = button(c:text("\xE2\x80\xB9", fpx(46), { bold = true, color = tone.fg }), ax, aw, "prev")
        end
        if not current then
            local t_today = c:text(T("Today"), fpx(24), { bold = true, color = tone.fg })
            ax = button(t_today, ax, max(aw, t_today.w + fpx(44)), "now")
        end
        -- the whole year, in the card (calendarYear)
        local t_year = c:text(T("Year"), fpx(24), { bold = true, color = tone.fg })
        if ax - max(aw, t_year.w + fpx(44)) > pad + px(160) then
            ax = button(t_year, ax, max(aw, t_year.w + fpx(44)), "year")
        end
        local t_head = c:label(A.monthTitle(y_v, m_v), fpx(26), pad, top + pill / 2,
            { bold = true, caps = true, color = tone.accent, valign = "mid", max_w = max(px(60), ax - pad) })
        if not current then c:region("now", pad, top, t_head.w, pill, px(8)) end
        top = top + pill + px(10)
    end
    -- the month in figures (on a page with its own heading, the Year button
    -- beside them)
    if days and h >= px(700) then
        local SW = W
        if env.nested and env.page_heading then
            local pill = fpx(56)
            local t_year = c:text(T("Year"), fpx(24), { bold = true, color = tone.fg })
            local yw = max(floor(pill * 1.9), t_year.w + fpx(44))
            c:frame(w - pad - yw, top, yw, pill, pill / 2, max(2, px(3)), tone.border or tone.fg, tone.bg)
            c:put(t_year, w - pad - yw / 2, top + pill / 2, "c", "mid")
            c:region("year", w - pad - yw, top, yw, pill, px(8))
            SW = W - yw - px(16)
        end
        top = top + calendarStats(c, days, pad, top, SW, px, fpx, tone) + px(12)
        c:rect(pad, top - px(5), W, max(1, px(2)), tone.track)
        top = top + px(6)
    end
    -- the days of the week
    local ws = D.weekStart()
    local g = max(2, px(6))
    local cw = (W - 6 * g) / 7
    local t_l = c:text("M", fpx(19), { bold = true })
    for i = 0, 6 do
        local wd = ((ws - 1 + i) % 7) + 1
        c:label(DAY_LETTERS[wd] or "", fpx(19), pad + i * (cw + g) + cw / 2, top, { bold = true, anchor = "c", color = tone.label })
    end
    top = top + t_l.h + px(4)
    if not days then return c end
    local n_days = tonumber(os.date("%d", os.time{ year = y_v, month = m_v + 1, day = 0, hour = 12 })) or 30
    local first_wday = tonumber(os.date("%w", os.time{ year = y_v, month = m_v, day = 1, hour = 12 })) + 1
    local offset = (first_wday - ws) % 7
    local n_rows = ceil((offset + n_days) / 7)
    local ch = (h - pad - top - (n_rows - 1) * g) / n_rows
    local now = os.date("*t")
    local num_px = max(minFont(), min(fpx(26), floor(cw * 0.24)))
    local time = env.cfg("time", true) ~= false
    local f_time = max(minFont(), min(fpx(18), floor(cw * 0.15)))
    local time_h = time and (c:text("0 m", f_time, { bold = true }).h) or 0
    local pola = polaroidOn() and polaroidLook(tone) or nil
    if pola then time_h = 0 end
    local CYb = bracketsOn()
    local ACb = not CYb and giltOn()
    if CYb or ACb then time_h = time_h + floor(f_time * 0.1) + px(2) end
    for d = 1, n_days do
        local slot = offset + d - 1
        local x = pad + (slot % 7) * (cw + g)
        local yy = top + floor(slot / 7) * (ch + g)
        local key = dayKey(y_v, m_v, d)
        local list = days[key]
        local is_today = current and d == now.day
        local future = current and d > now.day
        local secs = 0
        for _, e in ipairs(list or {}) do secs = secs + (e.secs or 0) end
        -- with the time on, the cover and its time are one block, centred
        -- (on a polaroid the time is written on it)
        local box = coverCell(c, floor(x), floor(yy), floor(cw), floor(ch - (list and time_h or 0)), d, list,
            { today = is_today, future = future, num_px = num_px, ratio = (time or pola) and 1 or 0.96,
              polaroid = pola, tilt = tiltFor(d, m_v), caption = (pola and time) and A.fmtMinutes(secs / 60) or nil,
              cap_px = f_time, cy = CYb, ac = ACb }, px, fpx, tone)
        if list and time and box and not box.captioned then
            timeTag(c, CYb, secs, f_time, x + cw / 2, box.y + box.h + px((CYb or ACb) and 3 or 1), tone, cw, ACb)
        end
        -- (any day: its card, to log a session on it too; not one still to come)
        if not future and key <= os.date("%Y-%m-%d") then c:region("day:" .. key, x, yy, cw, ch) end
    end
    return c
end

-- This week in seven columns: the weekday and date, its cover, the time read.
local function weekStrip(c, env, days, x0, y0, W, H, px, fpx, tone, o)
    local ws = D.weekStart()
    local now = os.date("*t")
    local back = (now.wday - ws) % 7
    local g = max(2, px(o.compact and 6 or 10))
    local cw = (W - 6 * g) / 7
    local f_l = fpx(o.compact and 17 or 19)
    local f_d = fpx(o.compact and 20 or 24)
    local t_d = c:text("30", f_d, { bold = true })
    -- the weekday and date on one line, so the covers get the height
    local head_h = t_d.h
    local t_time = c:text("0 m", f_l, { bold = true })
    local pola = polaroidOn() and polaroidLook(tone) or nil
    local CYb = bracketsOn()
    local ACb = not CYb and giltOn()
    local foot_h = (o.time and not pola) and (t_time.h + px((CYb or ACb) and 6 or 2)) or 0
    local cov_top = y0 + head_h + px(6)
    local cov_h = y0 + H - cov_top - foot_h
    -- covers narrower than the room is tall: the block is centred top to bottom
    local need_h = floor(cw * (pola and POLA_RATIO or 1.5) + 0.5) + px(6)
    if need_h < cov_h then
        local shift = floor((cov_h - need_h) / 2)
        y0, cov_top, cov_h = y0 + shift, cov_top + shift, need_h
    end
    for i = 0, 6 do
        local t = os.time{ year = now.year, month = now.month, day = now.day - back + i, hour = 12 }
        local dt = os.date("*t", t)
        local key = os.date("%Y-%m-%d", t)
        local cx = x0 + i * (cw + g) + cw / 2
        local is_today = i == back
        local future = i > back
        local t_n = c:text(tostring(dt.day), f_d, { bold = true,
            color = is_today and tone.btn_fg or (future and A.mix(tone.bg, tone.label, 0.45) or tone.fg) })
        local t_wd = c:text(DAY_LETTERS[dt.wday] or "", f_l, { bold = true, color = tone.label })
        local gap_l = px(6)
        local nw = is_today and (t_n.w + px(16)) or t_n.w
        local total = t_wd.w + gap_l + nw
        local ny = y0
        local nx = cx - total / 2 + t_wd.w + gap_l + nw / 2
        c:put(t_wd, cx - total / 2, y0 + t_d.h / 2, "l", "mid")
        if is_today then
            local pw, ph = t_n.w + px(16), t_n.h + px(2)
            c:rrect(nx - pw / 2, ny - px(1), pw, ph, ph * 0.35, tone.btn)
        end
        c:put(t_n, nx, ny, "c")
        local list = days and days[key]
        if list then
            local secs = 0
            for _, e in ipairs(list) do secs = secs + (e.secs or 0) end
            local box = coverCell(c, floor(cx - cw / 2), floor(cov_top), floor(cw), floor(cov_h), dt.day, list,
                { today = false, future = false, num_px = f_l, ratio = 1, polaroid = pola, tilt = tiltFor(dt.day, dt.month),
                  caption = (pola and o.time) and A.fmtMinutes(secs / 60) or nil, cap_px = f_l, cy = CYb, ac = ACb }, px, fpx, tone)
            if o.time and box and not box.captioned then
                timeTag(c, CYb, secs, f_l, cx, box.y + box.h + px((CYb or ACb) and 4 or 2), tone, cw + g, ACb)
            end
        end
        -- (any day: its card, to log a session on it too; not one still to come)
        if key <= os.date("%Y-%m-%d") then c:region(o.prefix .. "day:" .. key, cx - cw / 2, y0, cw, H) end
    end
end

function P.cover_week.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 1100, h / 460)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local days = calendarDays(env, "week")
    if days == false then
        return emptyState(env, c, s, T("Week in covers"), T("No reading statistics"), T("Turn on KOReader's Reading statistics plugin."))
    end
    local pad = px(22)
    local t_head = c:label(T("This week"), fpx(22), pad, pad, { bold = true, caps = true, color = tone.accent, max_w = (w - 2 * pad) * 0.6 })
    if days then
        local n, secs = periodTotals(days)
        local t_tot = c:text(A.plural(n, "book", "books") .. "  \xC2\xB7  " .. hoursText(secs), fpx(22), { bold = true, color = tone.label })
        if t_head.w + t_tot.w + px(20) <= w - 2 * pad then c:put(t_tot, w - pad, pad + t_head.base, "r", "base") end
    end
    local top = pad + t_head.h + px(8)
    weekStrip(c, env, days, pad, top, w - 2 * pad, h - pad - top, px, fpx, tone,
        { time = env.cfg("time", true) ~= false, prefix = "" })
    return c
end

-- A day's books, on a card of their own (dayview.lua); a book opens it.
local function showDay(env, key)
    local which = env.name == "cover_week" and "week" or "month"
    local days = (which == "week" and D.coverDays(nil, "week")) or D.coverDays(nil, "month") or {}
    local list = days[key] or (D.coverDays(nil, which == "week" and "month" or "week") or {})[key]
    if not list then
        -- not loaded (another month, or not read yet): just that day
        local yy, mm, dd = key:match("^(%d+)-(%d+)-(%d+)$")
        if yy then
            local from = os.time{ year = tonumber(yy), month = tonumber(mm), day = tonumber(dd), hour = 0 }
            local to = os.time{ year = tonumber(yy), month = tonumber(mm), day = tonumber(dd) + 1, hour = 0 }
            local ok, one = pcall(D.readDays, from, to)
            list = ok and type(one) == "table" and one[key] or nil
        end
    end
    -- the day's card (dayview.lua), with + Log a session for that day (not
    -- one still to come); after it, the day again. The plain list if it can't
    -- be shown.
    local view = A.dayView and A.dayView()
    local on_log
    if key <= os.date("%Y-%m-%d") and A.S and A.S.logSession then
        on_log = function()
            A.S.logSession(env.ctx, function() A.showCoverDay(env, key) end, { day = key })
        end
    end
    if view and pcall(view, env.ctx, key, list, { on_log = on_log }) then return end
    local y, m, d = key:match("^(%d+)-(%d+)-(%d+)$")
    local when = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }
    A.S.open(env.ctx, A.date("%A %d %B", when), function(api)
        local rows = {}
        for _, e in ipairs(list or {}) do
            local line = e.title .. "  \xC2\xB7  " .. A.fmtMinutes((e.secs or 0) / 60) .. "  \xC2\xB7  " .. A.plural(e.pages or 0, "page", "pages")
            rows[#rows + 1] = { { text = line, enabled = e.fp ~= nil, callback = function()
                api.close()
                if e.fp then D.openBook(env.ctx, e.fp) end
            end } }
        end
        if #rows == 0 then rows[1] = A.S.header(T("Nothing read that day")) end
        return rows
    end)
end
A.showCoverDay = showDay

local function stepCalendar(region)
    local off = tonumber(A.state.month_offset) or 0
    if region == "prev" then A.state.month_offset = max(-D.BACK_MONTHS, off - 1)
    elseif region == "next" then A.state.month_offset = min(0, off + 1)
    elseif region == "now" then A.state.month_offset = 0 end
end

function P.calendar.tap(env, region)
    if type(region) ~= "string" then return end
    local key = region:match("^day:(.+)$")
    if key then return showDay(env, key) end
    local name = tostring(env.name or "calendar")
    if region == "year" then
        A.state["cal_view_" .. name] = "year"
        A.state["cal_year_" .. name] = (A.viewMonth())
        return
    end
    if region == "monthview" then A.state["cal_view_" .. name] = "month" return end
    local now_y = tonumber(os.date("%Y"))
    if region == "yprev" or region == "ynext" then
        local y = P.calendar.yearShown(env) + (region == "yprev" and -1 or 1)
        A.state["cal_year_" .. name] = math.max(now_y - 10, math.min(now_y, y))
        return
    end
    local m = tonumber(region:match("^ymonth:(%d+)$") or "")
    if m then return A.calendarYearMonth(env, P.calendar.yearShown(env), m) end
    stepCalendar(region)
end

-- A month of the year view tapped: its books as cards, like a day.
function A.calendarYearMonth(env, y, m)
    local yr = D.yearOf(false, y, true)
    local list = yr and yr.months and yr.months[m] or {}
    local view = A.dayView and A.dayView()
    if not view or #list == 0 then return end
    local entries = {}
    for k, it in ipairs(list) do
        entries[k] = { fp = it.fp, title = it.title, author = it.author, pct = 1, day = it.day, month = it.month, year = it.year or y }
    end
    local mt = os.time{ year = y, month = m, day = 15, hour = 12 }
    view(env.ctx, string.format("%04d-%02d-01", y, m), entries, {
        header = A.date("%B", mt) .. " " .. y,
        cells = function(e)
            local cells = {}
            if e.day then
                local ft = os.time{ year = e.year or y, month = e.month or m, day = e.day, hour = 12 }
                cells[#cells + 1] = { A.date("%b", ft) .. " " .. e.day, T("Finished") }
            end
            local _, _, pages = D.progress(e.fp)
            if tonumber(pages) and tonumber(pages) > 0 then cells[#cells + 1] = { A.thousands(pages), T("Pages") } end
            if #cells == 0 then cells[1] = { "\xE2\x9C\x93", T("Finished") } end
            return cells
        end,
    })
end
--- A year's finished books as cards (the Year goal card's tap): newest
--- first, each with the day it was finished. coll_set: only a collection's.
function A.yearBooks(env, y, coll_set)
    local yr = D.yearOf(false, y, true)
    if yr and coll_set then yr = A.yearIn(yr, coll_set) end
    local view = A.dayView and A.dayView()
    local list = yr and yr.list or {}
    local entries = {}
    for _, it in ipairs(list) do
        if not it.excluded then
            entries[#entries + 1] = { fp = it.fp, title = it.title, author = it.author, pct = 1, day = it.day,
                month = it.month, year = it.year or y }
        end
    end
    if not view or #entries == 0 then
        local InfoMessage = require("ui/widget/infomessage")
        require("ui/uimanager"):show(InfoMessage:new{ text = A.tr(T("Nothing finished in %1"), y), timeout = 2 })
        return
    end
    -- newest first
    table.sort(entries, function(a, b)
        local ka = (a.month or 0) * 100 + (a.day or 0)
        local kb = (b.month or 0) * 100 + (b.day or 0)
        if ka ~= kb then return ka > kb end
        return (a.title or "") < (b.title or "")
    end)
    view(env.ctx, string.format("%04d-12-31", y), entries, {
        header = A.tr(T("%1 \xC2\xB7 %2"), y, A.plural(#entries, "book", "books")),
        cells = function(e)
            local cells = {}
            if e.day and e.month then
                local ft = os.time{ year = e.year or y, month = e.month, day = e.day, hour = 12 }
                cells[#cells + 1] = { A.date("%b", ft) .. " " .. e.day, T("Finished") }
            end
            local _, _, pages = D.progress(e.fp)
            if tonumber(pages) and tonumber(pages) > 0 then cells[#cells + 1] = { A.thousands(pages), T("Pages") } end
            if #cells == 0 then cells[1] = { "\xE2\x9C\x93", T("Finished") } end
            return cells
        end,
    })
end

function P.goal.tap(env, region)
    if region ~= "books" then return end
    local vy = A.viewYear()
    local coll_set = D.collectionSet(env.cfg("coll", nil))
    return A.yearBooks(env, vy, coll_set)
end

function P.calendar.keep(region)
    return region == "prev" or region == "next" or region == "now" or region == "year"
        or region == "monthview" or region == "yprev" or region == "ynext"
end
function P.calendar.controls(region)
    return type(region) == "string" and (region:match("^day:") ~= nil or region:match("^ymonth:") ~= nil or P.calendar.keep(region))
end

function P.cover_week.tap(env, region)
    local key = type(region) == "string" and region:match("^day:(.+)$")
    if key then return showDay(env, key) end
end
function P.cover_week.controls(region) return type(region) == "string" and region:match("^day:") ~= nil end

P.mini = {
    does = T("depends on the part tapped"),
    title = T("Mini dashboard"), tone = "ink", ratio = 0.3, ratio_narrow = 0.5,
    summary = T("One row of small cards for the top of the home screen: what you're reading, today's rings and the Control centre, or others you pick."),
}

A.MINI_TILES = { "today", "control", "reading", "rings", "compare", "week", "challenge", "forecast", "goal",
    "timeline", "pick", "quote", "library", "coverweek" }
A.MINI_DEFAULT = { "today", "control" }
A.MINI_MAX = 4
A.MINI_LABEL = {
    today = T("Reading and today's rings"), reading = T("Continue reading"), rings = T("Activity rings"),
    control = T("Control centre"), compare = T("This week vs last"), week = T("Week rings"),
    challenge = T("Monthly challenge"), forecast = T("Finish forecast"), goal = T("Year goal"),
    timeline = T("Today's timeline"), pick = T("Random pick"), quote = T("Quote of the day"), library = T("Library stats"),
    coverweek = T("Week in covers"),
}
-- how much of the row each wants, and the least it can be drawn in (dp)
local MINI_WEIGHT = { today = 2.0, reading = 1.4, rings = 1.25, control = 1.45, compare = 1.5, week = 1.5,
    challenge = 1.15, forecast = 1.2, goal = 0.9, timeline = 1.6, pick = 1.4, quote = 1.8, library = 1.3, coverweek = 2.4 }
local MINI_MIN = { today = 250, reading = 170, rings = 115, control = 120, compare = 165, week = 180,
    challenge = 140, forecast = 140, goal = 105, timeline = 150, pick = 150, quote = 160, library = 150, coverweek = 230 }

--- The kinds of small card in the row, in order (three at most).
function A.miniTiles(env)
    local out, seen = {}, {}
    for i = 1, A.MINI_MAX do
        local v = env.cfg("tile" .. i, A.MINI_DEFAULT[i] or "none")
        if A.MINI_LABEL[v] and not seen[v] then
            seen[v] = true
            out[#out + 1] = v
        end
    end
    if #out == 0 then out = { "reading" } end
    return out
end

local MINI = {}
--- One of the small cards, drawn in (x, y, w, h) of canvas c (the reader
--- panel uses the rings and week tiles).
function A.miniTile(kind, c, env, x, y, w, h, px, fpx, tone)
    local f = MINI[kind]
    if f then return f(c, env, x, y, w, h, px, fpx, tone) end
end

-- A small heading at the top of a tile; returns the y below it.
local function miniHead(c, text, x, y, w, fpx, tone, right)
    local t = c:label(text, fpx(19), x, y, { bold = true, caps = true, color = tone.accent, max_w = w })
    if right then
        local t_r = c:text(right, fpx(19), { bold = true, color = tone.label })
        if t.w + t_r.w + 12 <= w then c:put(t_r, x + w, y + t.base, "r", "base") end
    end
    return y + t.h
end

function MINI.reading(c, env, x, y, w, h, px, fpx, tone)
    local list = readingNow(env)
    local b = list[1]
    if not b then
        c:label(T("Nothing in progress"), fpx(22), x + w / 2, y + h / 2, { bold = true, anchor = "c", valign = "mid",
            color = tone.muted, max_w = w })
        return
    end
    -- a taller card gets a bigger cover (up to 42% of the width)
    local cov_h = h
    local cov_w = floor(cov_h / 1.5)
    if cov_w > w * 0.42 then cov_w = floor(w * 0.42); cov_h = floor(cov_w * 1.5) end
    local cy = y + floor((h - cov_h) / 2)
    c:cover(b.fp, x, cy, cov_w, cov_h, { title = b.title, edge = tone.border or tone.bg })
    -- a downloaded style can dress it, as on Continue reading
    if A.packHas and A.packHas("bookCover") then
        A.packCall("bookCover", c, x, cy, cov_w, cov_h, tone, { pct = A.clamp(b.pct or 0, 0, 1) })
    end
    local tx = x + cov_w + px(18)
    local room = x + w - tx
    local days = (not env.sample) and D.dayOfBook(env.refresh, b.fp) or 4
    local pct = floor((b.pct or 0) * 100 + 0.5)
    local s_pct = pct .. "%" .. (days and ("  \xC2\xB7  " .. A.plural(days, "day", "days")) or "")
    local s_left = b.left_min and (A.fmtMinutes(b.left_min) .. T(" left")) or nil
    local t_k, t_title, t_author, t_pct, t_left, bar_h, gap
    local lines = {}
    local function total()
        local sum = 0
        for _, t in ipairs(lines) do sum = sum + (t == "bar" and (bar_h + ((A.packHas and A.packHas("bar")) and floor(bar_h * 1.3) or 0)) or t.h) end
        return sum + (#lines - 1) * gap
    end
    -- the text grows with the card's height (f), each line only as far as
    -- its width allows
    local function line(str, n, f, opts)
        local t = c:text(str, fpx(n), opts)
        if f > 1 and t.w > 0 then
            local g = max(1, min(f, room / t.w))
            if g > 1.02 then t = c:text(str, fpx(n * g), opts) end
        end
        return t
    end
    local function make(f)
        t_k = line(T("Continue reading"), 18, f, { bold = true, caps = true, color = tone.accent, max_w = room })
        t_title = c:textbox(b.title or "", fpx(26 * f), room, 2, { bold = true, color = tone.fg })
        if t_title.h > h * 0.42 then t_title = c:textbox(b.title or "", fpx(26 * f), room, 1, { bold = true, color = tone.fg }) end
        t_author = b.author and line(b.author, 20, f, { color = tone.muted, max_w = room }) or nil
        t_pct = line(s_pct, 20, f, { bold = true, color = tone.fg, max_w = room })
        t_left = s_left and line(s_left, 20, f, { bold = true, color = tone.label, max_w = room }) or nil
        bar_h = max(4, px(9 * min(f, 1.6)))
        -- (a style's own bar needs a little more room to draw in)
        if A.packHas and A.packHas("bar") then bar_h = max(7, px(15 * min(f, 1.6))) end
        gap = px(8 * f)
        lines = {}
        for _, t in ipairs{ t_k, t_title, t_author or false, "bar", t_pct, t_left or false } do
            if t then lines[#lines + 1] = t end
        end
    end
    make(1)
    local f = A.clamp(h * 0.85 / max(1, total()), 1, 1.9)
    if f > 1.05 then
        make(f)
        while f > 1 and total() > h * 0.92 do
            f = max(1, f - 0.1)
            make(f)
        end
    end
    -- drop what does not fit: the kicker, then the author, then time left
    for _, drop in ipairs{ t_k, t_author, t_left } do
        if total() <= h then break end
        for i, t in ipairs(lines) do if t == drop then table.remove(lines, i) break end end
    end
    local yy = y + max(0, floor((h - total()) / 2))
    for _, t in ipairs(lines) do
        if t == "bar" then
            yy = yy + ((A.packHas and A.packHas("bar")) and floor(bar_h * 1.3) or 0) -- (room for what a style draws above its bar)
            local CYb = cyLook("continue_look", "hud")
            local ACb = not CYb and acLook("continue_look", "framed")
            if CYb then
                CYb.segbar(c, tx, yy, room, bar_h, pct / 100, max(8, floor(room / px(22))), tone.accent, tone.track)
            elseif ACb then
                ACb.inkLine(c, tx, yy, room, bar_h, pct / 100, tone)
            elseif A.packBar and A.packBar(c, tx, yy, room, bar_h, A.clamp(pct / 100, 0, 1), tone, tone.accent) then
                -- drawn by the style
            else
                c:rrect(tx, yy, room, bar_h, bar_h / 2, tone.track)
                if pct > 0 then c:rrect(tx, yy, max(bar_h, floor(room * pct / 100)), bar_h, bar_h / 2, tone.accent, tone.track) end
            end
            yy = yy + bar_h + gap
        else
            c:put(t, tx, yy)
            yy = yy + t.h + gap
        end
    end
    if not env.sample then A.state.mini_reading = b.fp end
    c:region("reading:open", x, y, w, h)
end

-- The book you are reading and today's rings, in one small card.
-- One card: the book you're reading, and under its progress a small row of
-- today's three rings with the pages, minutes and streak beside them.
function MINI.today(c, env, x, y, w, h, px, fpx, tone)
    local b = readingNow(env)[1]
    if not b then return MINI.rings(c, env, x, y, w, h, px, fpx, tone) end
    local st = statsFor(env)
    local cov_h = h
    local cov_w = floor(cov_h / 1.5)
    if cov_w > w * 0.4 then cov_w = floor(w * 0.4); cov_h = floor(cov_w * 1.5) end
    local CYh = cyLook("continue_look", "hud")
    local ACh = not CYh and acLook("continue_look", "framed")
    if CYh then
        CYh.cover(c, b.fp, x, y + floor((h - cov_h) / 2), cov_w, cov_h, { title = b.title })
    elseif ACh then
        ACh.frameCover(c, b.fp, x, y + floor((h - cov_h) / 2), cov_w, cov_h, { title = b.title })
    else
        c:cover(b.fp, x, y + floor((h - cov_h) / 2), cov_w, cov_h, { title = b.title, edge = tone.border or tone.bg })
    end
    local tx = x + cov_w + px(20)
    local room = x + w - tx
    local pct = floor((b.pct or 0) * 100 + 0.5)
    local pct_str = pct .. "%"
    if b.left_min then pct_str = pct_str .. "  \xC2\xB7  " .. A.fmtMinutes(b.left_min) .. T(" left") end

    -- today: three small rings and what they count
    local pages = st and st.today.pages or 0
    local mins = st and floor(st.today.secs / 60 + 0.5) or 0
    local streak = st and st.streak or 0
    local cols = tone.series
    if hearts() then
        local c1, c2 = heartColors(tone)
        cols = { c1, c2, tone.series[3] }
    end
    local figs = {
        { st and A.plural(pages, "page", "pages") or "\xE2\x80\xA6", cols[1] },
        { st and A.fmtMinutes(mins) or "\xE2\x80\xA6", cols[2] },
        { st and (streak > 0 and (T("Streak ") .. streak) or T("No streak")) or "\xE2\x80\xA6", cols[3] },
    }

    -- everything grows with the card's height (f); a line that would not
    -- fit its width grows less
    local t_title, t_author, t_pct, bar_h, gap, f_fig, t_sep, ft, dia, fx_room, one, row_h
    local function line(str, n, f, opts)
        local t = c:text(str, fpx(n), opts)
        if f > 1 and t.w > 0 then
            local g = max(1, min(f, room / t.w))
            if g > 1.02 then t = c:text(str, fpx(n * g), opts) end
        end
        return t
    end
    local function make(f)
        gap = px(8 * f)
        -- the book
        t_title = c:textbox(b.title or "", fpx(26 * f), room, 2, { bold = true, color = tone.fg })
        if t_title.h > h * 0.3 then t_title = c:textbox(b.title or "", fpx(26 * f), room, 1, { bold = true, color = tone.fg }) end
        t_author = b.author and line(b.author, 20, f, { color = tone.muted, max_w = room }) or nil
        t_pct = line(pct_str, 20, f, { bold = true, color = tone.label, max_w = room })
        bar_h = max(4, px(9 * min(f, 1.6)))
        -- today's figures beside small rings; they grow less when pages
        -- and minutes would no longer share a line
        local ff = f
        while true do
            f_fig = fpx(20 * ff)
            t_sep = c:text("  \xC2\xB7  ", f_fig, { bold = true, color = tone.label })
            ft = {}
            for k, fg in ipairs(figs) do ft[k] = c:text(fg[1], f_fig, { bold = true, color = fg[2] }) end
            dia = max(px(30 * ff), min(floor(h * 0.3), ft[1].h * 2))
            fx_room = room - dia - px(14)
            if ff <= 1 or ft[1].w + t_sep.w + ft[2].w <= fx_room then break end
            ff = max(1, ff - 0.1)
        end
        -- the figures on one line when they fit, else two (pages and minutes, then the streak)
        one = ft[1].w + ft[2].w + ft[3].w + 2 * t_sep.w <= fx_room
        if one and st then
            -- "2 m read" when there is room for the word
            local t_read = c:text(A.fmtMinutes(mins) .. T(" read"), f_fig, { bold = true, color = cols[2] })
            if ft[1].w + t_read.w + ft[3].w + 2 * t_sep.w <= fx_room then ft[2] = t_read end
        end
        row_h = max(dia, one and ft[1].h or (ft[1].h * 2))
    end

    local lines = { false, false, "bar", false, "today" }
    local function size(list)
        local sum, n = 0, 0
        for _, t in ipairs(list) do
            if t then
                n = n + 1
                sum = sum + ((t == "bar") and (bar_h + ((A.packHas and A.packHas("bar")) and floor(bar_h * 1.3) or 0)) or (t == "today") and row_h or t.h)
            end
        end
        return sum + (n - 1) * gap
    end
    local function fill()
        lines[1], lines[2], lines[4] = t_title, t_author or false, t_pct
    end
    make(1); fill()
    local f = A.clamp(h * 0.85 / max(1, size(lines)), 1, 1.8)
    if f > 1.05 then
        make(f); fill()
        while f > 1 and size(lines) > h * 0.92 do
            f = max(1, f - 0.1)
            make(f); fill()
        end
    end
    -- too tall: the author goes first, then the time left
    if size(lines) > h then lines[2] = false end
    if size(lines) > h then lines[4] = false end
    local yy = y + max(0, floor((h - size(lines)) / 2))
    local row_y
    for _, t in ipairs(lines) do
        if t == "bar" then
            yy = yy + ((A.packHas and A.packHas("bar")) and floor(bar_h * 1.3) or 0) -- (room for what a style draws above its bar)
            local CYb = cyLook("continue_look", "hud")
            local ACb = not CYb and acLook("continue_look", "framed")
            if CYb then
                CYb.segbar(c, tx, yy, room, bar_h, pct / 100, max(8, floor(room / px(22))), tone.accent, tone.track)
            elseif ACb then
                ACb.inkLine(c, tx, yy, room, bar_h, pct / 100, tone)
            elseif A.packBar and A.packBar(c, tx, yy, room, bar_h, A.clamp(pct / 100, 0, 1), tone, tone.accent) then
                -- drawn by the style
            else
                c:rrect(tx, yy, room, bar_h, bar_h / 2, tone.track)
                if pct > 0 then c:rrect(tx, yy, max(bar_h, floor(room * pct / 100)), bar_h, bar_h / 2, tone.accent, tone.track) end
            end
            yy = yy + bar_h + gap
        elseif t == "today" then
            row_y = yy
            local R = floor(dia / 2)
            local cx, cy = tx + R, yy + row_h / 2
            local rt = max(2, round(R * 0.215))
            local rg = max(1, round(R * 0.055))
            local page_goal = max(1, tonumber(A.get("activity_page_goal", 30)) or 30)
            local streak_goal = max(1, tonumber(A.get("activity_streak_goal", 7)) or 7)
            if hearts() then
                local c1, c2 = heartColors(tone)
                c:heart(cx, cy, dia, dia, { outer = pages / page_goal, inner = mins / D.dailyMinutesGoal(),
                    line = c1, line_in = c2, track = heartTrack(tone) })
            else
                ringOf(c, cx, cy, R, rt, pages / page_goal, tone.track, cols[1])
                ringOf(c, cx, cy, R - rt - rg, rt, mins / D.dailyMinutesGoal(), tone.track, cols[2])
                ringOf(c, cx, cy, R - 2 * (rt + rg), rt, streak / streak_goal, tone.track, cols[3])
            end
            local fx = tx + dia + px(14)
            if one then
                local xx = fx
                for i = 1, 3 do
                    c:put(ft[i], xx, cy, "l", "mid"); xx = xx + ft[i].w
                    if i < 3 then c:put(t_sep, xx, cy, "l", "mid"); xx = xx + t_sep.w end
                end
            else
                local top = cy - ft[1].h
                c:put(ft[1], fx, top)
                local sep2 = c:text("  \xC2\xB7  ", f_fig, { bold = true, color = tone.label })
                if ft[1].w + sep2.w + ft[2].w <= fx_room then
                    c:put(sep2, fx + ft[1].w, top); c:put(ft[2], fx + ft[1].w + sep2.w, top)
                    c:put(ft[3], fx, cy)
                else
                    c:put(ft[3], fx, cy)
                end
            end
            yy = yy + row_h + gap
        elseif t then
            c:put(t, tx, yy)
            yy = yy + t.h + gap
        end
    end
    if not env.sample then A.state.mini_reading = b.fp end
    -- the first region that holds the tap wins: the rings row, then the rest
    if row_y then c:region("rings:", tx, row_y, room, row_h) end
    c:region("reading:open", x, y, w, h)
end

function MINI.compare(c, env, x, y, w, h, px, fpx, tone)
    local cmp = env.sample and SAMPLE_COMPARE.time or D.compare(env.refresh, A.get("compare_period", "week"),
        A.get("compare_show", "time") == "pages" and "pages" or "time")
    if not cmp then return end
    compareBlock(c, cmp, x, y, w, h, px, fpx, tone, true)
    c:region("compare:", x, y, w, h)
end

-- The colours of the three rings (pages, minutes, streak) in this tone.
function A.ringColors(tone)
    local cols = tone.series
    if hearts() then
        local c1, c2 = heartColors(tone)
        return { c1, c2, tone.series[3] }
    end
    return { cols[1], cols[2], cols[3] }
end

function MINI.rings(c, env, x, y, w, h, px, fpx, tone)
    local st = statsFor(env)
    local pages = st and st.today.pages or 0
    local mins = st and floor(st.today.secs / 60 + 0.5) or 0
    local streak = st and st.streak or 0
    local page_goal = max(1, tonumber(A.get("activity_page_goal", 30)) or 30)
    local min_goal = D.dailyMinutesGoal()
    local streak_goal = max(1, tonumber(A.get("activity_streak_goal", 7)) or 7)
    local cols = tone.series
    if hearts() then
        local c1, c2 = heartColors(tone)
        cols = { c1, c2, tone.series[3] }
    end
    local lines = {
        st and A.plural(pages, "page", "pages") or "\xE2\x80\xA6",
        st and (A.fmtMinutes(mins) .. T(" read")) or "\xE2\x80\xA6",
        st and (streak > 0 and (T("Streak ") .. streak) or T("No streak")) or "\xE2\x80\xA6",
    }
    local texts, widest = {}, 0
    for i, str in ipairs(lines) do
        texts[i] = c:text(str, fpx(22), { bold = true, color = cols[i] })
        widest = max(widest, texts[i].w)
    end
    -- the rings beside their figures while the rings can stay a fair size
    local R = floor(min(h / 2, (w - px(16) - widest) / 2))
    local with_text = R >= h * 0.22
    if not with_text then R = floor(min(h / 2, w / 2)) end
    local cx = with_text and (x + R) or (x + w / 2)
    local cy = y + h / 2
    local t = max(3, round(R * 0.215))
    local g = max(1, round(R * 0.055))
    if hearts() then
        c:heart(cx, cy, 2 * R, 2 * R, { outer = pages / page_goal, inner = mins / min_goal, line = cols[1], line_in = cols[2],
            track = heartTrack(tone) })
    else
        ringOf(c, cx, cy, R, t, pages / page_goal, tone.track, cols[1])
        ringOf(c, cx, cy, R - t - g, t, mins / min_goal, tone.track, cols[2])
        ringOf(c, cx, cy, R - 2 * (t + g), t, streak / streak_goal, tone.track, cols[3])
    end
    if with_text then
        local step = min(floor((2 * R) / 3), texts[1].h + px(6))
        for i = 1, 3 do c:put(texts[i], cx + R + px(16), cy + (i - 2) * step, "l", "mid") end
    end
    c:region("rings:", x, y, w, h)
end

function MINI.control(c, env, x, y, w, h, px, fpx, tone)
    controlPanel(c, env, x, y, w, h, px, fpx, tone, {
        count = A.get("control_count", 6), prefix = "control:", compact = true,
        brightness = A.get("control_brightness", true) ~= false,
        warmth = A.get("control_warmth", true) ~= false,
    })
end

function MINI.week(c, env, x, y, w, h, px, fpx, tone)
    local st = statsFor(env)
    local week = st and st.week or {}
    local cols = tone.series
    local page_goal = max(1, tonumber(A.get("activity_page_goal", 30)) or 30)
    local min_goal = D.dailyMinutesGoal()
    local top = miniHead(c, T("This week"), x, y, w, fpx, tone,
        st and (A.plural(st.week_pages, "page", "pages")) or nil) + px(8)
    local t_l = c:text("M", fpx(19), { bold = true })
    local col_w = w / 7
    local d = min(floor(col_w * 0.88), floor(y + h - top - t_l.h - px(6)))
    if d < 10 then return end
    local R = d / 2
    local rt = max(2, round(R * 0.27))
    local g = max(1, round(R * 0.08))
    local cy = top + t_l.h + px(6) + R
    local ws = D.weekStart()
    for i = 1, 7 do
        local day = week[i] or { pages = 0, secs = 0, wday = ((ws + i - 2) % 7) + 1, future = true }
        local cx = x + (i - 0.5) * col_w
        c:label(DAY_LETTERS[day.wday] or "", fpx(19), cx, top, { anchor = "c", bold = true,
            color = day.today and tone.accent or tone.label })
        local fp = day.future and 0 or day.pages / page_goal
        local fm = day.future and 0 or (day.secs / 60) / min_goal
        if A.packHas and A.packHas("day") and A.packCall("day", c, cx, cy, d, fp, fm, tone,
                { future = day.future, today = day.today, past = not day.future and not day.today, small = true }) then
            -- a downloaded style's own day (stylepacks.lua)
        elseif hearts() then
            dayHeart(c, cx, cy, d, tone, fp, fm, { future = day.future, past = not day.future and not day.today,
                single = d < 26 })
        else
            local c1, c2 = cols[1], cols[2]
            if segs() and not day.future and not day.today and heartBroken(fp, fm) then c1, c2 = tone.alert, tone.alert end
            ringOf(c, cx, cy, R, rt, fp, tone.track, fp > 0 and c1 or tone.track)
            ringOf(c, cx, cy, R - rt - g, rt, fm, tone.track, fm > 0 and c2 or tone.track)
        end
    end
    c:region("week:", x, y, w, h)
end

-- This week's rings in one short row (the reader panel): the label and the
-- week's pages at the left, then each day's letter over its rings.
function MINI.weekrow(c, env, x, y, w, h, px, fpx, tone)
    local st = statsFor(env)
    local week = st and st.week or {}
    local cols = tone.series
    local page_goal = max(1, tonumber(A.get("activity_page_goal", 30)) or 30)
    local min_goal = D.dailyMinutesGoal()
    -- the week's totals at the left: pages, then the time read under them
    local t_k = c:text(T("This week"), fpx(15), { bold = true, caps = true, color = tone.accent })
    local t_p = c:text(st and A.plural(st.week_pages or 0, "page", "pages") or "\xE2\x80\xA6", fpx(15),
        { bold = true, color = tone.label })
    local t_t = st and c:text(A.fmtMinutes((st.week_secs or 0) / 60), fpx(15), { bold = true, color = tone.label }) or nil
    local lw = max(t_k.w, t_p.w, t_t and t_t.w or 0) + px(18)
    local blk = t_k.h + t_p.h + (t_t and t_t.h or 0)
    local ty = y + floor((h - blk) / 2)
    c:put(t_k, x, ty); ty = ty + t_k.h
    c:put(t_p, x, ty); ty = ty + t_p.h
    if t_t then c:put(t_t, x, ty) end
    local col_w = (w - lw) / 7
    local t_l = c:text("M", fpx(13), { bold = true })
    local d = min(floor(col_w * 0.72), floor(h - t_l.h - px(4)))
    if d < 8 then return end
    local R = d / 2
    local rt = max(2, round(R * 0.27))
    local g = max(1, round(R * 0.08))
    local cy = y + t_l.h + px(4) + R
    local ws = D.weekStart()
    for i = 1, 7 do
        local day = week[i] or { pages = 0, secs = 0, wday = ((ws + i - 2) % 7) + 1, future = true }
        local cx = x + lw + (i - 0.5) * col_w
        c:label(DAY_LETTERS[day.wday] or "", fpx(13), cx, y, { anchor = "c", bold = true,
            color = day.today and tone.accent or tone.label })
        local fp = day.future and 0 or day.pages / page_goal
        local fm = day.future and 0 or (day.secs / 60) / min_goal
        if A.packHas and A.packHas("day") and A.packCall("day", c, cx, cy, d, fp, fm, tone,
                { future = day.future, today = day.today, past = not day.future and not day.today, small = true }) then
            -- a downloaded style's own day (stylepacks.lua)
        elseif hearts() then
            dayHeart(c, cx, cy, d, tone, fp, fm, { future = day.future, past = not day.future and not day.today, single = d < 26 })
        else
            local c1, c2 = cols[1], cols[2]
            if segs() and not day.future and not day.today and heartBroken(fp, fm) then c1, c2 = tone.alert, tone.alert end
            ringOf(c, cx, cy, R, rt, fp, tone.track, fp > 0 and c1 or tone.track)
            ringOf(c, cx, cy, R - rt - g, rt, fm, tone.track, fm > 0 and c2 or tone.track)
        end
    end
    c:region("week:", x, y, w, h)
end

function MINI.challenge(c, env, x, y, w, h, px, fpx, tone)
    local ch = env.sample and SAMPLE_CHALLENGE or D.challenge(env.refresh, A.get("challenge_metric", "auto"),
        tonumber(A.get("challenge_target", nil)))
    if not ch then return end
    local col = ({ pages = tone.series[1], minutes = tone.series[2], days = tone.series[3] })[ch.metric] or tone.accent
    local R = floor(min(h / 2, w * 0.27))
    local cx, cy = x + R, y + h / 2
    local flower = flowerOn()
    local pct = floor(ch.frac * 100 + 0.5)
    local ACc
    -- a downloaded style's own centrepiece, as on the full card
    local packed = not flower and not (cyLook("challenge_style", "reticle") or cyLook("challenge_style", "neural")
        or acLook("challenge_style", "hourglass") or acLook("challenge_style", "chess"))
        and A.packChallenge and A.packChallenge(c, cx, cy, R, min(1, ch.frac), tone, col)
    if packed then
        ACc = true -- (the percentage goes with the text beside it)
    elseif flower then
        local look
        look, col = flowerLook(tone)
        look.frac = ch.frac
        c:flower(cx, cy, floor(R * 0.88), look)
    else
        local CYr = cyLook("challenge_style", "reticle")
        local CYn = not CYr and cyLook("challenge_style", "neural")
        local ACh = not CYr and not CYn and acLook("challenge_style", "hourglass")
        -- (ACc also stands for the network here: neither shows the % in the middle)
        ACc = (not CYr and not ACh and acLook("challenge_style", "chess")) or CYn
        if CYr then
            CYr.reticle(c, cx, cy, R, min(1, ch.frac), tone.track, col, tone.border or tone.muted)
        elseif CYn then
            CYn.neural(c, cx - R, cy - R * 0.82, 2 * R, R * 1.64, min(1, ch.frac), tone.accent2, tone.accent, tone.track)
        elseif ACh then
            ACh.hourglass(c, cx, cy, floor(R * 1.9), min(1, ch.frac), tone)
        elseif ACc and ACc.chess then
            ACc.chess(c, cx - R, cy - R, 2 * R, min(1, ch.frac), tone, { coords = false })
        else
            c:ring(cx, cy, R, max(3, round(R * 0.25)), min(1, ch.frac), tone.track, col)
        end
        if not ACh and not ACc then
            c:label(pct .. "%", fpx((CYr and 21 or 24) * R / px(100)), cx, cy, { bold = true, anchor = "c", valign = "mid" })
        end
    end
    local tx = cx + R + px(16)
    local room = x + w - tx
    local t1 = c:text(challengeGoal(ch), fpx(22), { bold = true, color = tone.fg, max_w = room })
    local t2 = c:text(challengeDone(ch) .. ((flower or ACc) and ("  \xC2\xB7  " .. pct .. "%") or ""), fpx(20),
        { bold = true, color = col, max_w = room })
    local t3 = c:text(ch.complete and T("Done!") or (ch.on_pace and T("On pace") or T("Behind pace")), fpx(19),
        { bold = true, color = tone.label, max_w = room })
    local total = t1.h + t2.h + t3.h + px(8)
    local yy = cy - total / 2
    c:put(t1, tx, yy); c:put(t2, tx, yy + t1.h + px(4)); c:put(t3, tx, yy + t1.h + t2.h + px(8))
    c:region("challenge:", x, y, w, h)
end

function MINI.forecast(c, env, x, y, w, h, px, fpx, tone)
    local books = env.sample and SAMPLE_READING or D.reading(1)
    local b = books[1]
    if not b then return end
    local avg = env.sample and { secs = 6420, pages = 312 } or D.recentAverage(D.stats(env.refresh))
    local big, small = whenText(D.forecastFor(b, avg))
    local top = miniHead(c, T("Finish forecast"), x, y, w, fpx, tone) + px(6)
    local t_t = c:text(b.title or "", fpx(21), { bold = true, color = tone.fg, max_w = w })
    local t_b = c:text(big, fpx(40), { bold = true, color = tone.accent, max_w = w })
    local t_s = c:text(small, fpx(19), { bold = true, color = tone.muted, max_w = w })
    local total = t_t.h + t_b.h + t_s.h
    local yy = top + max(0, floor((y + h - top - total) / 2))
    c:put(t_t, x, yy); c:put(t_b, x, yy + t_t.h); c:put(t_s, x, yy + t_t.h + t_b.h)
    if not env.sample then A.state.mini_forecast = b.fp end
    c:region("forecast:open", x, y, w, h)
end

function MINI.goal(c, env, x, y, w, h, px, fpx, tone)
    local yr = yearFor(env)
    local vy = env.sample and tonumber(os.date("%Y")) or A.viewYear()
    local target, other = D.yearGoalFor(vy)
    if env.sample then target, other = 36, 0 end
    local done = (yr and yr.total or 0) + (other or 0)
    -- a year gone by with no goal kept for it: its books only
    if not target then
        local top = miniHead(c, tostring(vy) .. T(" goal"), x, y, w, fpx, tone) + px(6)
        local t_n = c:text(tostring(done), fpx(64), { bold = true, color = tone.fg })
        local t_of = c:text(T("No goal set for that year"), fpx(19), { bold = true, color = tone.muted, max_w = w })
        local yy = top + max(0, floor((y + h - top - t_n.h - t_of.h) / 2))
        c:put(t_n, x, yy)
        c:put(t_of, x, yy + t_n.h - round(t_n.h * 0.1))
        c:region("goal:", x, y, w, h)
        return
    end
    -- the jar, or a downloaded style's own picture in its place
    local PG = not jarOn() and not (cyLook("goal_look", "terminal") or cyLook("goal_look", "shards")
        or acLook("goal_look", "globe")) and A.packHas and A.packHas("goal")
    if jarOn() or PG then
        local jh = h
        local jw = min(floor(jh * (PG and 0.8 or 0.72)), floor(w * 0.4))
        jh = floor(jw / (PG and 0.8 or 0.72))
        if PG then
            A.packCall("goal", c, x, y + floor((h - jh) / 2), jw, jh, done, target, tone)
        else
            drawJar(c, x, y + floor((h - jh) / 2), jw, jh, done, target, px, jarLook(tone))
        end
        local tx = x + jw + px(16)
        local room = x + w - tx
        local t_n = c:text(tostring(done), fpx(56), { bold = true, color = tone.fg, max_w = room })
        local t_of = c:text(T("of ") .. target .. T(" books"), fpx(20), { bold = true, color = tone.accent, max_w = room })
        local yy = y + floor((h - t_n.h - t_of.h) / 2)
        c:put(t_n, tx, yy)
        c:put(t_of, tx, yy + t_n.h - round(t_n.h * 0.1))
        c:region("goal:", x, y, w, h)
        return
    end
    local top = miniHead(c, tostring(vy) .. T(" goal"), x, y, w, fpx, tone) + px(6)
    local t_n = c:text(tostring(done), fpx(64), { bold = true, color = tone.fg })
    local t_of = c:text(T("of ") .. target .. T(" books"), fpx(21), { bold = true, color = tone.accent, max_w = w })
    local bar_h = max(5, px(12))
    local total = t_n.h + t_of.h + px(10) + bar_h
    local yy = top + max(0, floor((y + h - top - total) / 2))
    c:put(t_n, x - round(t_n.px * 0.03), yy)
    c:put(t_of, x, yy + t_n.h - round(t_n.h * 0.1))
    local by = yy + t_n.h + t_of.h + px(6)
    local CYs = cyLook("goal_look", "terminal") or cyLook("goal_look", "shards")
    local ACs = not CYs and acLook("goal_look", "globe")
    if CYs then
        CYs.segbar(c, x, by, w, bar_h, min(1, done / max(1, target)), min(target, max(8, floor(w / px(20)))), tone.accent, tone.track)
    elseif ACs then
        ACs.inkLine(c, x, by, w, bar_h, min(1, done / max(1, target)), tone)
    else
        c:rrect(x, by, w, bar_h, bar_h / 2, tone.track)
        if done > 0 then c:rrect(x, by, max(bar_h, floor(w * min(1, done / target))), bar_h, bar_h / 2, tone.accent, tone.track) end
    end
    c:region("goal:", x, y, w, h)
end

function MINI.timeline(c, env, x, y, w, h, px, fpx, tone)
    local day = env.sample and sampleToday() or D.today(env.refresh)
    if not day then return end
    local secs = 0
    for _, sit in ipairs(day.sittings) do secs = secs + sit.secs end
    local n = #day.sittings
    local top = miniHead(c, T("Today"), x, y, w, fpx, tone, n > 0 and A.plural(n, "sitting", "sittings") or nil) + px(6)
    local t_big = c:text(n > 0 and A.fmtMinutes(secs / 60) or T("Not yet"), fpx(40), { bold = true, color = n > 0 and tone.fg or tone.muted, max_w = w })
    local sky = skyOn()
    local bh = sky and max(10, px(40)) or max(6, px(22))
    local t_m = c:text("12a", fpx(17), { bold = true })
    local total = t_big.h + px(sky and 18 or 10) + bh + px(4) + t_m.h
    local yy = top + max(0, floor((y + h - top - total) / 2))
    c:put(t_big, x, yy)
    local track = sky and skyTrack or timelineTrack
    track(c, day, x, yy + t_big.h + px(sky and 18 or 10), w, bh, px, function(n_) return fpx(n_ * 0.9) end, tone, true)
    c:region("timeline:", x, y, w, h)
end

function MINI.pick(c, env, x, y, w, h, px, fpx, tone)
    local b, lib
    if env.sample then b, lib = SAMPLE_PICK, { books = { SAMPLE_PICK } } else b, lib = A.pickNow(env.refresh) end
    if not b then
        if lib then
            c:label(T("Nothing to pick"), fpx(22), x + w / 2, y + h / 2, { bold = true, anchor = "c", valign = "mid", color = tone.muted, max_w = w })
        end
        return
    end
    local cov_h = h
    local cov_w = floor(cov_h / 1.5)
    if cov_w > w * 0.38 then cov_w = floor(w * 0.38); cov_h = floor(cov_w * 1.5) end
    c:cover(b.fp, x, y + floor((h - cov_h) / 2), cov_w, cov_h, { title = b.title, edge = tone.border or tone.bg })
    local tx = x + cov_w + px(18)
    local room = x + w - tx
    local lines = {
        (function()
            local kick, k_px = PICK_WHEN[pickCfg("every", "week")] or T("Random pick"), fpx(18)
            local k_full = c:text(kick, k_px, { bold = true, caps = true })
            if k_full.w > room then k_px = max(minFont(), floor(k_px * room / k_full.w)) end
            return c:text(kick, k_px, { bold = true, caps = true, color = tone.accent, max_w = room })
        end)(),
        c:textbox(b.title or "", fpx(26), room, 2, { bold = true, color = tone.fg }),
    }
    if b.authors[1] then lines[#lines + 1] = c:text(b.authors[1], fpx(20), { color = tone.muted, max_w = room }) end
    local ser = seriesText(lib, b)
    if ser then lines[#lines + 1] = c:text(ser, fpx(19), { bold = true, color = tone.accent2, max_w = room }) end
    local total = 0
    for _, t in ipairs(lines) do total = total + t.h + px(4) end
    while total > h and #lines > 2 do total = total - lines[#lines].h - px(4); table.remove(lines) end
    local yy = y + max(0, floor((h - total) / 2))
    for _, t in ipairs(lines) do c:put(t, tx, yy); yy = yy + t.h + px(4) end
    if not env.sample then A.state.mini_pick = b.fp end
    c:region("pick:open", x, y, w, h)
end

function MINI.quote(c, env, x, y, w, h, px, fpx, tone)
    local q = env.sample and SAMPLE_QUOTE or (D.hasQuotes() and D.quote(env.refresh)) or nil
    if not q then
        if q == false or (not env.sample and not D.hasQuotes()) then
            c:label(T("No highlights yet"), fpx(22), x + w / 2, y + h / 2, { bold = true, anchor = "c", valign = "mid", color = tone.muted, max_w = w })
        end
        return
    end
    local t_src = c:text("\xE2\x80\x94 " .. quoteSource(q, true), fpx(19), { bold = true, color = tone.label, max_w = w })
    local mark = c:text("\xE2\x80\x9C", fpx(56), { bold = true, color = tone.accent })
    local qx = x + floor(mark.w * 0.9) + px(6)
    local t_q = fitQuote(c, q.text or "", x + w - qx, h - t_src.h - px(8), fpx(26), fpx(18), tone)
    local yy = y + max(0, floor((h - t_q.h - t_src.h - px(8)) / 2))
    c:put(mark, x, yy - floor(mark.h * 0.1))
    c:put(t_q, qx, yy)
    c:put(t_src, qx, yy + t_q.h + px(8))
    if not env.sample then A.state.mini_quote = q.filepath end
    c:region("quote:open", x, y, w, h)
end

function MINI.library(c, env, x, y, w, h, px, fpx, tone)
    local lib = env.sample and SAMPLE_LIBRARY or D.library(env.refresh)
    if not lib then return end
    local total = lib.total or 0
    local top = miniHead(c, T("Library"), x, y, w, fpx, tone, A.thousands(total) .. T(" books")) + px(6)
    local parts = libraryParts(tone, lib.counts)
    local bh = max(6, px(18))
    local t_n = c:text("8", fpx(34), { bold = true })
    local t_l = c:text("Ag", fpx(17), { bold = true })
    local block = bh + px(12) + t_n.h + t_l.h
    local yy = top + max(0, floor((y + h - top - block) / 2))
    libraryBar(c, parts, total, x, yy, w, bh, tone)
    yy = yy + bh + px(12)
    local shown = {}
    for _, p in ipairs(parts) do if p.key ~= "on_hold" then shown[#shown + 1] = p end end
    local cw = w / #shown
    for i, p in ipairs(shown) do
        local cx = x + (i - 1) * cw
        c:label(A.thousands(p.n), fpx(34), cx, yy, { bold = true, color = tone.fg, max_w = cw - px(4) })
        c:label(p.key == "unread" and T("To read") or p.label, fpx(17), cx, yy + t_n.h, { bold = true, color = tone.label, max_w = cw - px(4) })
    end
end

function MINI.coverweek(c, env, x, y, w, h, px, fpx, tone)
    local days = calendarDays(env, "week")
    if days == false then return end
    weekStrip(c, env, days, x, y, w, h, px, fpx, tone,
        { compact = true, time = false, prefix = "coverweek:" })
end

-- Tiles with a set shape (a row of days, a strip): how tall they are for
-- their width, at most. They sit in the middle of a taller space rather
-- than at its top. The others fill what they're given.
P.mini.TALL = { week = 0.42, compare = 0.55, timeline = 0.5, coverweek = 0.5 }

function P.mini.build(env)
    local MINI_TALL = P.mini.TALL
    local w, h, tone = env.w, env.h, env.tone
    local s = A.clamp(min(h / 300, w / 1100), 0.5, 1.2)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local kinds = A.miniTiles(env)
    local pad = px(24)
    local W, Hh = w - 2 * pad, h - 2 * pad
    local gap = px(36)
    local sc = A.screen()
    local function draw(k, x, y, tw, th)
        local cap = MINI_TALL[k] and floor(tw * MINI_TALL[k] + px(40)) or nil
        if cap and th > cap then
            y = y + floor((th - cap) / 2)
            th = cap
        end
        local ok, err = pcall(MINI[k], c, env, x, y, tw, th, px, fpx, tone)
        if not ok then A.log("mini", k, err) end
    end
    -- Stacked: the first card on the left, the others on top of each other
    -- on the right, when it's tall enough for that (or asked for)
    local layout = env.cfg("layout", "auto")
    local vgap = px(24)
    local min_h = px(130)
    if #kinds >= 3 and layout ~= "row" and (layout == "stack" or Hh >= 2 * min_h + vgap + px(60)) then
        local right = {}
        for i = 2, #kinds do right[#right + 1] = kinds[i] end
        while #right > 1 and (#right * min_h + (#right - 1) * vgap) > Hh do table.remove(right) end
        local wr = 0
        local need_r = 0
        for _, k in ipairs(right) do
            wr = max(wr, MINI_WEIGHT[k])
            need_r = max(need_r, sc:scaleBySize(MINI_MIN[k]))
        end
        local w1 = MINI_WEIGHT[kinds[1]]
        local lw = floor((W - gap) * w1 / (w1 + wr))
        if lw >= sc:scaleBySize(MINI_MIN[kinds[1]]) and (W - gap - lw) >= need_r then
            draw(kinds[1], pad, pad, lw, Hh)
            local rx, rw = pad + lw + gap, W - gap - lw
            c:rect(rx - floor(gap / 2), pad + px(8), max(1, px(2)), Hh - px(16), tone.track)
            local th = floor((Hh - (#right - 1) * vgap) / #right)
            local y = pad
            for i, k in ipairs(right) do
                if i > 1 then c:rect(rx + px(8), y - floor(vgap / 2), rw - px(16), max(1, px(2)), tone.track) end
                draw(k, rx, y, rw, (i == #right) and (pad + Hh - y) or th)
                y = y + th + vgap
            end
            return c
        end
    end
    -- Side by side: as many as fit, in order
    while #kinds > 1 do
        local need = (#kinds - 1) * gap
        for _, k in ipairs(kinds) do need = need + sc:scaleBySize(MINI_MIN[k]) end
        if need <= W then break end
        table.remove(kinds)
    end
    local total = 0
    for _, k in ipairs(kinds) do total = total + MINI_WEIGHT[k] end
    local avail = W - (#kinds - 1) * gap
    local x = pad
    for i, k in ipairs(kinds) do
        local tw = (i == #kinds) and (pad + W - x) or floor(avail * MINI_WEIGHT[k] / total)
        if i > 1 then c:rect(x - floor(gap / 2), pad + px(8), max(1, px(2)), Hh - px(16), tone.track) end
        draw(k, x, pad, tw, Hh)
        x = x + tw + gap
    end
    return c
end

local function miniSplit(region)
    if type(region) ~= "string" then return nil end
    return region:match("^(%a+):(.*)$")
end

function P.mini.controls(region)
    local kind = miniSplit(region)
    return kind == "control" or kind == "reading" or kind == "forecast" or kind == "pick" or kind == "quote"
        or kind == "coverweek"
end

function P.mini.keep(region)
    local kind, rest = miniSplit(region)
    return kind == "control" and (rest:match("^bright:") or rest:match("^warm:")) ~= nil
end

function P.mini.tap(env, region)
    local kind, rest = miniSplit(region)
    if kind == "coverweek" then
        local key = rest and rest:match("^day:(.+)$")
        if key then showDay({ name = "cover_week", ctx = env.ctx }, key) end
        return
    end
    if kind == "control" then return controlTap(env, rest, A.get("control_count", 6)) end
    if kind == "reading" then
        if A.state.mini_reading then D.openBook(env.ctx, A.state.mini_reading) end
        return
    end
    if kind == "forecast" then
        if A.state.mini_forecast then D.openBook(env.ctx, A.state.mini_forecast) end
        return
    end
    if kind == "pick" or kind == "quote" then
        local fp = A.state["mini_" .. kind]
        if fp then D.openBook(env.ctx, fp) end
        return
    end
    if kind == "timeline" then return D.dispatch("stats_calendar_view") end
    if kind == "goal" then return A.yearBooks(env, (A.viewYear())) end
    if kind == "rings" then return D.dispatch("reading_progress") end
    if kind == "week" or kind == "challenge" or kind == "compare" then return D.dispatch("stats_calendar_view") end
end

-- ════════════════════════════════════════════════════════════════════════════
-- Year in review: a whole page about one year, like a year-end recap
-- ════════════════════════════════════════════════════════════════════════════

P.recap = {
    does = T("steps through the years, or opens a book"),
    title = T("Year in review"), tone = "ink", ratio = 1.3, ratio_narrow = 1.75,
    summary = T("Your year, page by page: books, hours and pages, every cover, your best months and days, then the genres, authors, series and books your time went to, and when you read. The arrows at the top go back to earlier years."),
}

-- (in a function of its own: the file is at Lua's 200 locals)
;(function()
local RECAP_BACK = 10

-- The year shown: this one, or one the arrows stepped back to. In the first
-- two weeks of January, last year: the new one has barely begun.
local function recapYear(env)
    local key = (env.name or "recap") .. "_yoff"
    local off = A.clamp(floor(tonumber(A.state[key]) or 0), -RECAP_BACK, 0)
    local t = os.date("*t")
    local base = t.year
    if t.month == 1 and t.day <= 14 then base = base - 1 end
    return base + off, off == 0 and base == t.year, base
end

local SAMPLE_RECAP
local function sampleRecap()
    if SAMPLE_RECAP then return SAMPLE_RECAP end
    local y = tonumber(os.date("%Y"))
    local secs = { 21600, 18000, 9000, 25200, 30600, 52200, 77400, 64800, 61200, 23400, 41400, 12600 }
    local months = {}
    for m = 1, 12 do months[m] = { secs = secs[m], pages = floor(secs[m] / 75), books = ({ 2, 2, 1, 3, 3, 4, 6, 5, 4, 2, 3, 1 })[m] } end
    local titles = { "Piranesi", "The Hobbit", "Beloved", "Dune", "Circe", "Rebecca", "Emma", "Middlemarch",
        "The Secret History", "Frankenstein", "Jane Eyre", "Dracula", "Persuasion", "Kindred", "Station Eleven" }
    local fin = {}
    for i, t in ipairs(titles) do fin[i] = { title = t, author = "", month = (i % 12) + 1, day = 3, year = y } end
    SAMPLE_RECAP = {
        year = y, books = 36, secs = 437400, pages = 5832, days_read = 241, months = months, months_gone = 12,
        top_month = 7, low_month = 3, streak = 23, streak_end = y .. "-08-14",
        best_day = { ymd = y .. "-07-19", secs = 15720, pages = 212 },
        sitting = { start = os.time{ year = y, month = 7, day = 19, hour = 14 }, secs = 11100 },
        top_hour = 22, top_weekday = 1, highlights = 142,
        top_author = { name = "Ursula K. Le Guin", books = 4 },
        most_read = { title = "Middlemarch", secs = 68400 },
        quickest = { item = { title = "The Hobbit" }, days = 2 },
        slowest = { item = { title = "Middlemarch" }, days = 97 },
        first_book = fin[1], last_book = fin[15], finished = fin,
        quote = { text = T("The rooms go on further than anyone has walked, and every one of them is patient."), title = "Piranesi" },
    }
    local R = SAMPLE_RECAP
    -- when: evenings and nights, weekends most; a day-by-day year
    R.hours = {}
    local shape = { [0] = 5, 2, 1, 0, 0, 0, 1, 3, 4, 2, 1, 2, 4, 5, 3, 3, 4, 6, 9, 12, 15, 18, 21, 14 }
    for hr = 0, 23 do R.hours[hr] = shape[hr] * 1500 end
    R.days = {}
    local seed = 7
    for d = 0, 364 do
        seed = (seed * 1103515245 + 12345) % 2147483648
        local t = os.date("*t", os.time{ year = y, month = 1, day = 1, hour = 12 } + d * 86400)
        if t.year == y and seed % 100 < 66 then
            R.days[string.format("%04d-%02d-%02d", t.year, t.month, t.day)] = { secs = 600 + seed % 7200 * ((t.wday == 1 or t.wday == 7) and 2 or 1), pages = 30 }
        end
    end
    local function b(title, author, secs, pages, series, n)
        return { title = title, author = author, secs = secs, pages = pages, series = series, num = n,
            first = os.time{ year = y, month = 3, day = 1 }, last = os.time{ year = y, month = 4, day = 10 } }
    end
    local fl = { b("The Blade Itself", "Joe Abercrombie", 47300, 515, "The First Law", 1),
        b("Before They Are Hanged", "Joe Abercrombie", 43100, 441, "The First Law", 2),
        b("Last Argument of Kings", "Joe Abercrombie", 52800, 536, "The First Law", 3) }
    R.more = {
        genres = { { name = "Fantasy", secs = 172000 }, { name = "Science Fiction", secs = 98000 },
            { name = "Classics", secs = 61000 }, { name = "Mystery", secs = 30000 }, { name = "Horror", secs = 14000 } },
        rising = { name = "Science Fiction" },
        authors = { { name = "Joe Abercrombie", secs = 143200, books = 3 }, { name = "Ursula K. Le Guin", secs = 61000, books = 4 },
            { name = "Susanna Clarke", secs = 30500, books = 1 }, { name = "Octavia E. Butler", secs = 27000, books = 2 },
            { name = "George Eliot", secs = 68400 * 0.3, books = 1 } },
        series = { { name = "The First Law", secs = 143200, books = 3, list = fl, first = os.time{ year = y, month = 3, day = 1 }, last = os.time{ year = y, month = 4, day = 10 } },
            { name = "Earthsea", secs = 41000, books = 3, list = {} }, { name = "Dune", secs = 26000, books = 2, list = {} } },
        books = { fl[3], { title = "Middlemarch", author = "George Eliot", secs = 48400, pages = 880 }, fl[1], fl[2],
            { title = "Piranesi", author = "Susanna Clarke", secs = 30500, pages = 272 } },
    }
    -- pages and genres for the shelf, highlights, sittings, last year
    local pages_of = { 296, 412, 245, 264, 612, 333, 410, 474, 880, 559, 280, 418, 230, 264, 333 }
    local genre_of = { "Classics", "Classics", "Fantasy", "Science Fiction", "Science Fiction", "Fantasy", "Classics", "Classics",
        "Classics", "Mystery", "Horror", "Horror", "Classics", "Science Fiction", "Science Fiction" }
    for i, it in ipairs(R.finished) do it.pages = pages_of[i]; it.genres = { genre_of[i] } end
    R.hl_books = { { n = 38, title = "Piranesi" }, { n = 27, title = "Middlemarch" }, { n = 19, title = "Circe" } }
    for _, b2 in ipairs(R.hl_books) do b2.fp = nil end
    R.hl_months = { 6, 9, 4, 12, 15, 10, 22, 18, 14, 9, 17, 6 }
    -- each author's books, for their piles
    local splits = { { 0.37, 0.33, 0.30 }, { 0.4, 0.25, 0.2, 0.15 }, { 1 }, { 0.6, 0.4 }, { 1 } }
    for i, a in ipairs(R.more.authors) do
        a.list = {}
        for k, f in ipairs(splits[i]) do a.list[k] = { secs = a.secs * f } end
    end
    R.sittings = {}
    for i = 1, 420 do R.sittings[i] = 300 + (i * 7919) % 6000 + ((i % 9 == 0) and 4000 or 0) end
    R.more.all = {}
    local pph = { 62, 55, 48, 44, 40, 38, 35, 31, 27, 22 }
    local titles2 = { "The Hobbit", "Rebecca", "Dracula", "Circe", "Piranesi", "Emma", "Dune", "Beloved", "Middlemarch", "Ulysses" }
    for i = 1, 10 do R.more.all[i] = { title = titles2[i], secs = 36000, pages = pph[i] * 10 } end
    R.prev = { year = y - 1, books = 29, secs = 365000, pages = 4870, days_read = 199, streak = 15,
        finished = {}, days = {}, sittings = {} }
    for i = 1, 29 do R.prev.finished[i] = { month = (i % 12) + 1, day = 5 } end
    for d = 0, 364, 2 do
        local t = os.date("*t", os.time{ year = y - 1, month = 1, day = 1, hour = 12 } + d * 86400)
        R.prev.days[string.format("%04d-%02d-%02d", t.year, t.month, t.day)] = { secs = 1900, pages = 25 }
    end
    for i = 1, 300 do R.prev.sittings[i] = 600 + (i * 4973) % 4000 end
    return SAMPLE_RECAP
end

-- "7:00 pm, night owl" style words for the hour read most in
local function readerKind(hr)
    if not hr then return nil end
    if hr >= 5 and hr < 12 then return T("Early bird") end
    if hr >= 12 and hr < 17 then return T("Afternoon reader") end
    if hr >= 17 and hr < 21 then return T("Evening reader") end
    return T("Night owl")
end

local function hourText(hr)
    if G_reader_settings and G_reader_settings:isTrue("twelve_hour_clock") then
        local h12 = hr % 12
        return (h12 == 0 and 12 or h12) .. (hr < 12 and " am" or " pm")
    end
    return string.format("%02d:00", hr)
end

-- "Jul 19" (and the year when it isn't this one)
local function dayText(ymd)
    local y, m, d = tostring(ymd or ""):match("^(%d+)-(%d+)-(%d+)$")
    if not y then return "" end
    -- (in brackets: gsub's count isn't handed on, where it would become a
    -- tile's tap region)
    return (A.date("%a %b %d", os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
        :gsub(" 0(%d)$", " %1"))
end

local function spanText(days)
    if days >= 60 then return A.plural(floor(days / 30 + 0.5), "month", "months") end
    if days >= 14 then return A.plural(floor(days / 7 + 0.5), "week", "weeks") end
    return A.plural(days, "day", "days")
end

-- The standouts, in order of how worth showing they are. Each:
-- { icon, label, value, sub, region }.
local function recapFacts(r)
    local out = {}
    local function add(icon, label, value, sub, region)
        if value and value ~= "" then out[#out + 1] = { icon = icon, label = label, value = value, sub = sub, region = region } end
    end
    local function monthName(m) return A.date("%B", os.time{ year = r.year, month = m, day = 15, hour = 12 }) end
    if r.top_month then
        local mo = r.months[r.top_month]
        add("\xEF\x82\x91", T("Best month"), monthName(r.top_month),
            hoursText(mo.secs) .. (mo.books > 0 and ("  \xC2\xB7  " .. A.plural(mo.books, "book", "books")) or ""), "month:" .. r.top_month)
    end
    if r.low_month then
        local mo = r.months[r.low_month]
        add("\xEF\x89\x94", T("Slowest month"), monthName(r.low_month),
            hoursText(mo.secs) .. (mo.books > 0 and ("  \xC2\xB7  " .. A.plural(mo.books, "book", "books")) or ""), "month:" .. r.low_month)
    end
    if (r.streak or 0) > 1 then
        add("\xEF\x81\xAD", T("Longest streak"), A.plural(r.streak, "day", "days"),
            r.streak_end and (T("ended ") .. dayText(r.streak_end)) or nil)
    end
    if r.best_day then
        add("\xEF\x81\xB3", T("Biggest day"), dayText(r.best_day.ymd),
            hoursText(r.best_day.secs) .. "  \xC2\xB7  " .. A.plural(r.best_day.pages, "page", "pages"))
    end
    if r.top_hour then
        add(r.top_hour >= 7 and r.top_hour < 19 and "\xEF\x86\x85" or "\xEF\x86\x86", T("You read most"),
            readerKind(r.top_hour), T("around ") .. hourText(r.top_hour))
    end
    if r.sitting and (r.sitting.secs or 0) > 0 then
        add("\xEF\x83\xB4", T("Longest sitting"), hoursText(r.sitting.secs),
            dayText(os.date("%Y-%m-%d", r.sitting.start)))
    end
    if r.top_author then
        add("\xEF\x80\x87", T("Top author"), r.top_author.name,
            r.top_author.books and A.plural(r.top_author.books, "book", "books") or hoursText(r.top_author.secs or 0))
    end
    if r.most_read and r.most_read.title then
        add("\xEF\x80\x97", T("Most time with"), r.most_read.title, hoursText(r.most_read.secs or 0))
    end
    if r.quickest then
        add("\xEF\x83\xA7", T("Quickest read"), r.quickest.item.title, spanText(r.quickest.days), "book:quick")
    end
    if r.slowest then
        add("\xEF\x89\x94", T("Slowest read"), r.slowest.item.title, spanText(r.slowest.days), "book:slow")
    end
    if r.top_weekday then
        local name = A.date("%A", os.time{ year = 2024, month = 1, day = 6 + r.top_weekday, hour = 12 })
        add("\xEF\x81\xB3", T("Favourite day"), name, T("your most reading time"))
    end
    if r.first_book then
        add("\xEF\x80\xAE", T("First book"), r.first_book.title,
            dayText(string.format("%04d-%02d-%02d", r.year, r.first_book.month, r.first_book.day or 1)), "book:first")
    end
    if r.last_book and r.last_book ~= r.first_book then
        add("\xEF\x84\x9E", T("Latest book"), r.last_book.title,
            dayText(string.format("%04d-%02d-%02d", r.year, r.last_book.month, r.last_book.day or 1)), "book:last")
    end
    if (r.highlights or 0) > 0 then
        local sub
        if r.top_highlighted then
            local info = D.info(r.top_highlighted.fp)
            sub = info and info.title and (T("most in ") .. info.title) or nil
        end
        add("\xEF\x81\x80", T("Highlights"), A.thousands(r.highlights), sub)
    end
    return out
end


-- ─── the recap's other pages: where the time went ───────────────────────────
-- The card turns like a story: the overview, then a page each for the
-- genres, the authors, the series, the books and when you read, with dots
-- and arrows at the bottom. A page with nothing to say is left out.

local function recapPages(r)
    local m = r.more or {}
    local out = { "overview" }
    if #(r.finished or {}) > 0 then out[#out + 1] = "covers"; out[#out + 1] = "shelf" end
    if #(m.genres or {}) > 0 then out[#out + 1] = "genres" end
    if #(m.authors or {}) > 0 then out[#out + 1] = "people" end
    if #(m.series or {}) > 0 then out[#out + 1] = "series" end
    if #(m.books or {}) > 0 then out[#out + 1] = "books" end
    if (r.highlights or 0) > 0 then out[#out + 1] = "highlights" end
    local rated = 0
    for _, b in ipairs(m.all or {}) do
        if (b.secs or 0) >= 1800 and (b.pages or 0) >= 20 then rated = rated + 1 end
    end
    if rated > 0 then out[#out + 1] = "pace" end
    if r.hours then out[#out + 1] = "rhythm" end
    if r.days and next(r.days) then out[#out + 1] = "milestones" end
    if r.prev and ((r.prev.books or 0) > 0 or (r.prev.secs or 0) > 0) then out[#out + 1] = "compare" end
    return out
end

-- Colours for things ranked 1, 2, 3, ...: the style's own, then mixes
local function rankColours(tone)
    local s3 = tone.series and tone.series[3] or tone.fg
    return { tone.accent, tone.accent2, s3, A.mix(tone.accent, tone.fg, 0.45), A.mix(tone.accent2, tone.bg, 0.35) }
end

-- Text that reads on a fill
local function inkOn(col, tone)
    if type(col) ~= "table" then return tone.fg end
    return A.luma(col) < 150 and { 255, 255, 255 } or { 24, 22, 20 }
end

-- The page's kicker and its headline (wrapped, up to three lines); returns
-- where the page goes on below them.
local function headline(c, L, kicker, text, top)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local t_k = c:label(kicker, fpx(20), pad, top, { bold = true, caps = true, color = tone.accent })
    local t_h = c:textbox(text, fpx(L.narrow and 40 or 46), inner, 3, { bold = true, color = tone.fg })
    c:put(t_h, pad, top + t_k.h + px(6))
    return top + t_k.h + px(6) + t_h.h + px(24)
end

-- A row: a rank in a disc, a name with its figure at the end, and under
-- them a bar for its share
local function rankRow(c, L, x, y, w, rh, rank, name, frac, figure, col, sub)
    local px, fpx, tone = L.px, L.fpx, L.tone
    local d = min(rh - px(8), px(44))
    c:disc(x + d / 2, y + rh / 2, d / 2, col)
    local t_n = c:text(tostring(rank), fpx(20), { bold = true, color = inkOn(col, tone) })
    c:put(t_n, x + d / 2, y + rh / 2, "c", "mid")
    local tx = x + d + px(16)
    local t_f = c:text(figure, fpx(22), { bold = true, color = tone.fg })
    local t_s = sub and c:text(sub, fpx(20), { color = tone.muted }) or nil
    local right = t_f.w + (t_s and (t_s.w + px(14)) or 0)
    local tw = w - (tx - x) - right - px(16)
    local t_name = c:text(name, fpx(24), { bold = true, color = tone.fg, max_w = tw })
    local bar_h = max(3, px(8))
    local block = t_name.h + px(6) + bar_h
    local ty = y + floor((rh - block) / 2)
    c:put(t_name, tx, ty)
    c:put(t_f, x + w, ty + t_name.base, "r", "base")
    if t_s then c:put(t_s, x + w - t_f.w - px(14), ty + t_name.base, "r", "base") end
    local by = ty + t_name.h + px(6)
    local bw = x + w - tx
    c:rrect(tx, by, bw, bar_h, L.sq and 0 or bar_h / 2, tone.track, tone.bg)
    c:rrect(tx, by, max(bar_h, round(bw * A.clamp(frac, 0, 1))), bar_h, L.sq and 0 or bar_h / 2, col, tone.track)
end

local RECAP_DRAW = {}

-- One bar of a recap chart: a downloaded style's own bar when it draws
-- one (its chartBar, as on the other charts), a rounded one otherwise
-- Which of the built-in chart looks the style uses (Cute's books and
-- hearts, Cyber's segments, Dark Academia's candles), or nil for plain
local function recapLook()
    if cozyOn() then return "cute" end
    if neonOn() then return "cyber" end
    if candlesOn() then return "academia" end
    return nil
end

-- Cyber's panel: dark glass with scanlines, two corners cut, a neon edge
local function cyberPanel(c, L, x, y, w, h, col)
    local px, tone = L.px, L.tone
    local fill = A.mix(tone.bg, col, 0.1)
    c:rect(x, y, w, h, fill)
    local scan = A.mix(fill, col, 0.14)
    for yy = y + px(3), y + h - 1, max(3, px(7)) do c:rect(x, yy, w, 1, scan) end
    local ch = min(px(22), floor(min(w, h) * 0.22))
    for k = 0, ch do
        c:rect(x + w - ch + k, y + k, ch - k + 1, 1, tone.bg)
        c:rect(x, y + h - ch + k, k + 1, 1, tone.bg)
    end
    c:polyline({ x, y, x + w - ch, y, x + w, y + ch, x + w, y + h, x + ch, y + h, x, y + h - ch, x, y }, max(2, px(3)), col)
end

-- One bar of a recap chart, standing on y + h: a downloaded style's own bar
-- when it draws one, else the style's look (a book with a heart on the best
-- for Cute, segments for Cyber, a candle for Dark Academia), else a rounded
-- bar. Returns the height it took above the bar (a heart, a flame).
local function recapBar(c, x, y, w, h, r, col, tone, o)
    o = o or {}
    if A.packHas and A.packHas("chartBar") then
        local ok, done = pcall(A.packCall, "chartBar", c, x, y, w, h, tone, col, o)
        if ok and done then return 0 end
    end
    local px = o.px or function(v) return v end
    local look = recapLook()
    if look == "cute" then
        spineUp(c, x, y + h, w, h, o.current and col or spineColour(o.i or 1, tone), px)
        if o.best then
            local hs = min(max(w * 1.25, px(14)), px(30))
            bestHeart(c, x + w / 2, y, hs, tone, px)
            return hs + px(2)
        end
        return 0
    elseif look == "cyber" then
        local CY = neonOn()
        if CY then CY.bar(c, x, y, w, h, col, tone.bg, px(3)); return 0 end
    elseif look == "academia" then
        local ACc = candlesOn()
        if ACc then
            ACc.candle(c, x + w / 2, y + h, w, h, o.current, not o.current, tone)
            return o.current and min(floor(w * 1.7), px(46)) or 0
        end
    end
    c:rrect(x, y, w, h, r, col, tone.bg)
    return 0
end

-- ─── the downloadable styles' own things ───────────────────────────────────
-- For the styles you can download, what the genres float as (and what marks
-- the milestones and the page you're on): Christmas baubles, dachshund paw
-- prints, forest leaves, gothic roses, honeycomb cells, ocean bubbles, space
-- planets, winter snowballs. Each draws in a box `d` across centred on
-- cx, cy, and says where its words go (dy, a fraction of d) and how wide
-- they may be (w, a fraction of d). A style can bring its own with a
-- `recapMark(c, cx, cy, d, col, tone, big)` in its draw.lua.
local TOKENS = {}

local function lighter(col, tone, t) return A.mix(col, { 255, 255, 255 }, t or 0.35) end
local function darker(col, t) return A.mix(col, { 0, 0, 0 }, t or 0.3) end

TOKENS.christmas = function(c, cx, cy, d, col, tone, big)
    local line = darker(col, 0.35)
    local cap = A.mix(tone.fg, { 200, 170, 80 }, 0.6)
    c:sprite(cx, cy, d, 0, {
        { "r", 0, -0.47, 0.1, 0.06, 0, 0.02, cap, darker(cap) },
        { "e", 0, 0.04, 0.46, 0.46, 0, col, line },
        big and { "e", 0, 0.04, 0.46, 0.1, 0, lighter(col, tone, 0.25), nil } or { "e", 0, 0, 0.001, 0.001, 0, col, nil },
        { "e", -0.17, -0.14, 0.08, 0.05, -0.6, lighter(col, tone, 0.7), nil },
    }, { lw = math.max(1, d * 0.025) })
    return { dy = 0.04, w = 0.7 }
end

TOKENS.dachshund = function(c, cx, cy, d, col, tone, big)
    local line = darker(col, 0.3)
    c:sprite(cx, cy, d, 0, {
        { "e", 0, 0.14, 0.34, 0.3, 0, col, line },
        { "e", -0.37, -0.12, 0.11, 0.14, -0.35, col, line },
        { "e", -0.14, -0.35, 0.11, 0.14, -0.1, col, line },
        { "e", 0.14, -0.35, 0.11, 0.14, 0.1, col, line },
        { "e", 0.37, -0.12, 0.11, 0.14, 0.35, col, line },
    }, { lw = math.max(1, d * 0.02) })
    return { dy = 0.15, w = 0.55 }
end

TOKENS.forest = function(c, cx, cy, d, col, tone, big)
    c:sprite(cx, cy, d, 0, {
        { "s", 0, 0.5, 0, 0.32, 0.03, darker(col, 0.4) },
        { "v", 0, 0.4, 0.88, 0.62, -math.pi / 2, col, darker(col, 0.35), lighter(col, tone, 0.3) },
    }, { lw = math.max(1, d * 0.02) })
    return { dy = 0.0, w = 0.5 }
end

TOKENS.gothic = function(c, cx, cy, d, col, tone, big)
    local line = darker(col, 0.4)
    local parts = {}
    for k = 0, 4 do
        local a = k / 5 * 2 * math.pi - math.pi / 2
        parts[#parts + 1] = { "e", math.cos(a) * 0.24, math.sin(a) * 0.24, 0.26, 0.2, a, col, line }
    end
    for k = 0, 4 do
        local a = (k + 0.5) / 5 * 2 * math.pi - math.pi / 2
        parts[#parts + 1] = { "e", math.cos(a) * 0.12, math.sin(a) * 0.12, 0.18, 0.14, a, lighter(col, tone, 0.12), line }
    end
    parts[#parts + 1] = { "e", 0, 0, 0.17, 0.17, 0, darker(col, 0.15), line }
    c:sprite(cx, cy, d, 0, parts, { lw = math.max(1, d * 0.018) })
    return { dy = 0, w = 0.36 }
end

TOKENS.honey = function(c, cx, cy, d, col, tone, big)
    local parts = {}
    local R = 0.48
    local line = darker(col, 0.3)
    for k = 0, 5 do
        local a1 = k / 6 * 2 * math.pi + math.pi / 6
        local a2 = (k + 1) / 6 * 2 * math.pi + math.pi / 6
        parts[#parts + 1] = { "t", 0, 0, math.cos(a1) * R, math.sin(a1) * R, math.cos(a2) * R, math.sin(a2) * R, col, nil }
    end
    local r2 = R * 0.78
    for k = 0, 5 do
        local a1 = k / 6 * 2 * math.pi + math.pi / 6
        local a2 = (k + 1) / 6 * 2 * math.pi + math.pi / 6
        parts[#parts + 1] = { "t", 0, 0, math.cos(a1) * r2, math.sin(a1) * r2, math.cos(a2) * r2, math.sin(a2) * r2, lighter(col, tone, 0.12), nil }
    end
    c:sprite(cx, cy, d, 0, parts, {})
    local pts = {}
    for k = 0, 6 do
        local a = k / 6 * 2 * math.pi + math.pi / 6
        pts[#pts + 1] = cx + math.cos(a) * R * d
        pts[#pts + 1] = cy + math.sin(a) * R * d
    end
    c:polyline(pts, math.max(1, d * 0.03), line)
    return { dy = 0, w = 0.7 }
end

TOKENS.ocean = function(c, cx, cy, d, col, tone, big)
    c:sprite(cx, cy, d, 0, {
        { "e", 0, 0, 0.48, 0.48, 0, col, darker(col, 0.25) },
        { "e", -0.2, -0.22, 0.13, 0.07, -0.7, lighter(col, tone, 0.75), nil },
        { "e", 0.27, 0.25, 0.05, 0.03, -0.7, lighter(col, tone, 0.6), nil },
    }, { lw = math.max(1, d * 0.03) })
    return { dy = 0.02, w = 0.75 }
end

TOKENS.space = function(c, cx, cy, d, col, tone, big)
    local ring = lighter(col, tone, 0.45)
    -- the ring behind, the planet, the ring's front half over it
    c:sprite(cx, cy, d, -0.35, { { "e", 0, 0, 0.62, 0.15, 0, ring, darker(ring, 0.3) } }, { lw = math.max(1, d * 0.02) })
    c:sprite(cx, cy, d, 0, {
        { "e", 0, 0, 0.4, 0.4, 0, col, darker(col, 0.3) },
        { "e", 0.14, 0.16, 0.08, 0.05, 0.3, darker(col, 0.12), nil },
        { "e", -0.18, 0.08, 0.05, 0.035, 0.3, darker(col, 0.12), nil },
    }, { lw = math.max(1, d * 0.02) })
    return { dy = -0.02, w = 0.62 }
end

TOKENS.winter = function(c, cx, cy, d, col, tone, big)
    -- a snowball: snow white, edged in the colour, a shine and a shadow
    local snow = A.mix({ 255, 255, 255 }, col, 0.12)
    c:sprite(cx, cy, d, 0, {
        { "e", 0, 0, 0.48, 0.48, 0, snow, col },
        { "e", 0.1, 0.18, 0.3, 0.2, 0, A.mix(snow, col, 0.12), nil },
        { "e", -0.18, -0.2, 0.1, 0.06, -0.7, { 255, 255, 255 }, nil },
    }, { lw = math.max(2, d * 0.06) })
    return { dy = 0, w = 0.72, ink = darker(col, 0.25) }
end

-- The downloaded style's id when it has a thing of its own here (or brings
-- one), else nil
local function packToken()
    local st = A.styleNow and A.styleNow() or ""
    local id = type(st) == "string" and st:match("^pack:(.+)$")
    if not id then return nil end
    if A.packHas and A.packHas("recapMark") then return id end
    return TOKENS[id] and id or nil
end

-- Draw the style's thing; returns its text placement
local function drawToken(id, c, cx, cy, d, col, tone, big)
    if A.packHas and A.packHas("recapMark") then
        local ok, res = pcall(A.packCall, "recapMark", c, cx, cy, d, col, tone, big)
        if ok and res then return type(res) == "table" and res or { dy = 0, w = 0.6 } end
    end
    local f = TOKENS[id]
    if f then return f(c, cx, cy, d, col, tone, big) end
    c:disc(cx, cy, d / 2, col)
    return { dy = 0, w = 0.7 }
end

-- ─── books as things: a book lying flat, and piles of them ──────────────────

-- A book lying on its side, spine towards you: its cloth, a band near each
-- end, and a label in the middle when there is room
local function flatBook(c, L, x, y, w, h, col)
    local px, tone = L.px, L.tone
    c:rrect(x, y, w, h, L.sq and 0 or min(px(4), floor(h / 4)), col, tone.bg)
    local band = A.mix(col, tone.fg, 0.4)
    if h >= 6 and w >= px(40) then
        local bw = max(1, px(3))
        c:rect(x + floor(w * 0.07), y, bw, h, band)
        c:rect(x + w - floor(w * 0.07) - bw, y, bw, h, band)
    end
    if h >= px(16) and w >= px(90) then
        local lw, lh = floor(w * 0.32), max(3, floor(h * 0.42))
        c:rect(x + floor((w - lw) / 2), y + floor((h - lh) / 2), lw, lh, A.mix(col, tone.bg, 0.55))
    end
end

-- A cloth colour for the n-th book of a pile (a steady mix, the same each draw)
local function clothOf(L, n, seed)
    local tone = L.tone
    local cols = rankColours(tone)
    local list = { cols[1], cols[2], cols[3], A.mix(tone.bg, tone.fg, tone.dark and 0.5 or 0.62), cols[4], A.mix(tone.bg, tone.fg, 0.35) }
    return list[((n * 7 + (seed or 0) * 3) % #list) + 1]
end

-- A pile of books, bottom up, in a column w wide standing on `base`;
-- thick[i] is each book's thickness. Returns the top of the pile.
local function pile(c, L, cx, base, w, thick, seed, tint)
    local y = base
    local s = seed or 1
    for i, t in ipairs(thick) do
        -- an entry may be { thickness, cloth } (a book's volumes share one)
        local cloth
        if type(t) == "table" then t, cloth = t[1], t[2] end
        s = (s * 1103515245 + 12345) % 2147483648
        local bw = floor(w * (0.72 + (s % 28) / 100))
        local off = ((s % 3) - 1) * floor(w * 0.04)
        y = y - t
        flatBook(c, L, floor(cx - bw / 2 + off), y, bw, max(2, t - max(1, L.px(2))), tint or cloth or clothOf(L, i, seed))
    end
    return y
end


-- Genres: a map of your reading, each genre a block as big as its share of
-- the time, the top one largest; and the one that grew
RECAP_DRAW.genres = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local m = r.more
    local list = {}
    for i = 1, min(6, #m.genres) do list[i] = m.genres[i] end
    local total = 0
    for _, g in ipairs(list) do total = total + g.secs end
    local top = headline(c, L, T("Where your time went"), A.tr(T("Your thing was %1"), list[1].name), L.top)
    local bottom = L.bottom
    if m.rising then
        local t_r1 = c:text(T("\xE2\x80\xA6with a rising interest in"), fpx(26), { color = tone.fg, max_w = inner })
        local t_r2 = c:text(m.rising.name, fpx(34), { bold = true, color = tone.accent, max_w = inner })
        bottom = bottom - t_r1.h - t_r2.h
        c:put(t_r1, pad, bottom)
        c:put(t_r2, pad, bottom + t_r1.h)
        bottom = bottom - px(24)
    end
    -- Cute: floating hearts, Dark Academia: wax seals, each as big as its
    -- time, the biggest in the middle; the other styles: the map below
    local tok = packToken()
    if tok == "winter" and not (A.packHas and A.packHas("recapMark")) then
        return RECAP_DRAW.snowman(c, L, r, list, total, top, bottom)
    end
    local look = tok and ("token:" .. tok) or recapLook()
    if tok or look == "cute" or look == "academia" then
        return RECAP_DRAW.genreBubbles(c, L, r, list, total, top, bottom, look)
    end
    -- the blocks: laid out row by row so each stays as square as it can
    -- (a "squarified" map), biggest at the top left
    local box = { x = pad, y = top, w = inner, h = bottom - top }
    if box.h < px(120) then return end
    local area = box.w * box.h
    local items = {}
    for i, g in ipairs(list) do items[i] = { i = i, g = g, a = area * g.secs / total } end
    local rects = {}
    local function worst(row, side)
        local s, mx, mn = 0, 0, math.huge
        for _, it in ipairs(row) do s = s + it.a; mx = max(mx, it.a); mn = min(mn, it.a) end
        if s == 0 then return math.huge end
        return max(side * side * mx / (s * s), (s * s) / (side * side * mn))
    end
    local function layRow(row, b)
        local s = 0
        for _, it in ipairs(row) do s = s + it.a end
        if b.w >= b.h then
            -- a column down the left
            local cw = s / b.h
            local y = b.y
            for _, it in ipairs(row) do
                local hh = it.a / cw
                rects[it.i] = { x = b.x, y = y, w = cw, h = hh }
                y = y + hh
            end
            return { x = b.x + cw, y = b.y, w = b.w - cw, h = b.h }
        else
            -- a row across the top
            local rh = s / b.w
            local x = b.x
            for _, it in ipairs(row) do
                local ww = it.a / rh
                rects[it.i] = { x = x, y = b.y, w = ww, h = rh }
                x = x + ww
            end
            return { x = b.x, y = b.y + rh, w = b.w, h = b.h - rh }
        end
    end
    local b = box
    local row = {}
    local k = 1
    while k <= #items do
        local side = min(b.w, b.h)
        local it = items[k]
        local with = {}
        for _, v in ipairs(row) do with[#with + 1] = v end
        with[#with + 1] = it
        if #row == 0 or worst(with, side) <= worst(row, side) then
            row = with
            k = k + 1
        else
            b = layRow(row, b)
            row = {}
        end
    end
    if #row > 0 then layRow(row, b) end
    -- draw them: a gap between, rounded, the name, the hours and the share
    local cols = rankColours(tone)
    local gap = max(3, px(8))
    for i, g in ipairs(list) do
        local rc = rects[i]
        if rc then
            local x, y = round(rc.x + gap / 2), round(rc.y + gap / 2)
            local w, h = round(rc.x + rc.w - gap / 2) - x, round(rc.y + rc.h - gap / 2) - y
            local col = cols[i] or tone.fg
            local ink = inkOn(col, tone)
            local cyber = recapLook() == "cyber"
            if cyber then
                -- a neon panel: dark glass with scanlines, two corners cut,
                -- an outline in the genre's colour and a meter along the foot
                local fill = A.mix(tone.bg, col, 0.1)
                c:rect(x, y, w, h, fill)
                local scan = A.mix(fill, col, 0.14)
                for yy = y + px(3), y + h - 1, max(3, px(7)) do c:rect(x, yy, w, 1, scan) end
                local ch = min(px(26), floor(min(w, h) * 0.22))
                for k = 0, ch do
                    c:rect(x + w - ch + k, y + k, ch - k + 1, 1, tone.bg)
                    c:rect(x, y + h - ch + k, k + 1, 1, tone.bg)
                end
                local lw = max(2, px(3))
                c:polyline({ x, y, x + w - ch, y, x + w, y + ch, x + w, y + h, x + ch, y + h, x, y + h - ch, x, y }, lw, col)
                -- the meter: its share in segments
                local share = g.secs / max(1, m.total or total)
                local segs = 12
                local mh = max(4, px(10))
                local my = y + h - px(14) - mh
                local mx0 = x + px(16) + ch
                local mw = w - px(32) - ch
                if mw > px(60) and h > px(90) then
                    local sw = (mw - (segs - 1) * px(4)) / segs
                    for k = 0, segs - 1 do
                        local on = (k + 0.5) / segs <= share * 2.2
                        c:rect(round(mx0 + k * (sw + px(4))), my, max(2, floor(sw)), mh, on and col or A.mix(fill, col, 0.25))
                    end
                end
                ink = col
            else
                c:rrect(x, y, w, h, L.sq and 0 or px(16), col, tone.bg)
            end
            local ip = px(16)
            local room = w - 2 * ip
            -- the bigger the block, the bigger its words
            local scale = A.clamp(math.sqrt(w * h) / px(320), 0.55, 1.25)
            local pct = floor(100 * g.secs / max(1, m.total or total) + 0.5)
            local rank_s = cyber and string.format("[%02d]", i) or ("#" .. i)
            local fig_s = cyber and (hoursText(g.secs) .. " // " .. pct .. "%") or (hoursText(g.secs) .. "  \xC2\xB7  " .. pct .. "%")
            local t_rank = c:text(rank_s, max(L.minFont, floor(fpx(20) * scale)), { bold = true, color = ink })
            local t_name = c:text(g.name, max(L.minFont, floor(fpx(34) * scale)), { bold = true, color = ink, max_w = room, caps = cyber })
            local t_fig = c:text(fig_s, max(L.minFont, floor(fpx(22) * scale)), { color = cyber and tone.fg or ink, max_w = room })
            local need = t_rank.h + t_name.h + t_fig.h
            if room > px(40) and h - 2 * ip >= need then
                c:put(t_rank, x + ip, y + ip)
                c:put(t_name, x + ip, y + ip + t_rank.h)
                c:put(t_fig, x + ip, y + ip + t_rank.h + t_name.h)
            elseif room > px(30) and h - 2 * ip >= t_name.h then
                c:put(t_name, x + ip, y + ip)
                if h - 2 * ip >= t_name.h + t_fig.h then c:put(t_fig, x + ip, y + ip + t_name.h) end
            else
                local t_small = c:text(tostring(i), fpx(18), { bold = true, color = ink })
                c:put(t_small, x + w / 2, y + h / 2, "c", "mid")
            end
        end
    end
end

-- The genres as things floating together: hearts (Cute) or wax seals (Dark
-- Academia), each as big as the time in it, a numbered key under them
RECAP_DRAW.genreBubbles = function(c, L, r, list, total, top, bottom, look)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local cols = rankColours(tone)
    if look == "cute" then
        local pink = cozyHeart(tone)
        cols = { pink, tone.accent, tone.accent2, A.mix(pink, tone.fg, 0.35), A.mix(tone.accent2, tone.bg, 0.4), A.mix(pink, tone.bg, 0.45) }
    end
    -- the key: a small mark, a number, the name
    local items = {}
    local d = px(32)
    for i, g in ipairs(list) do items[i] = c:text(g.name, fpx(22), { color = tone.fg, max_w = inner / 2 }) end
    local rows, row, row_w = {}, {}, 0
    for i, t in ipairs(items) do
        local iw = d + px(10) + t.w + px(28)
        if row_w + iw > inner and #row > 0 then rows[#rows + 1] = { list = row, w = row_w }; row, row_w = {}, 0 end
        row[#row + 1] = i; row_w = row_w + iw
    end
    if #row > 0 then rows[#rows + 1] = { list = row, w = row_w } end
    local lh = max(d, items[1].h) + px(10)
    local ly = bottom - #rows * lh
    local tok = look:match("^token:(.+)$")
    local function mark(cx, cy, size, col, n, big)
        if tok then
            return drawToken(tok, c, cx, cy, size, col, tone, big)
        elseif look == "cute" then
            c:heart(cx, cy, size, size * 0.92, { outer = 1, line = A.mix(col, tone.fg, 0.25), fill = col, track = col, t = max(1, px(2)) })
        else
            -- a seal: a ring of bumps round a disc, a ring pressed in it
            local R = size / 2
            local bumps = big and 18 or 10
            for k = 0, bumps - 1 do
                local a = k / bumps * 2 * math.pi
                c:disc(cx + math.cos(a) * R * 0.88, cy + math.sin(a) * R * 0.88, R * 0.16, col)
            end
            c:disc(cx, cy, R * 0.9, col)
            if big then c:ring(cx, cy, R * 0.72, max(1, px(2)), 1, A.mix(col, tone.bg, 0.35), A.mix(col, tone.bg, 0.35)) end
        end
        return { dy = (look == "cute") and -0.06 or 0, w = (look == "cute") and 0.7 or 0.72 }
    end
    for ri, rw in ipairs(rows) do
        local x = pad + floor((inner - rw.w + px(28)) / 2)
        local y = ly + (ri - 1) * lh
        for _, i in ipairs(rw.list) do
            local pl = mark(x + d / 2, y + lh / 2, d, cols[i] or tone.fg, i, false) or {}
            local t_n = c:text(tostring(i), fpx(15), { bold = true, color = pl.ink or inkOn(cols[i] or tone.fg, tone) })
            c:put(t_n, x + d / 2, y + lh / 2 + floor((pl.dy or 0) * d), "c", "mid")
            c:put(items[i], x + d + px(10), y + lh / 2, "l", "mid")
            x = x + d + px(10) + items[i].w + px(28)
        end
    end
    -- the cluster: the biggest in the middle, the others round and over it
    local box_y, box_h = top, ly - px(18) - top
    if box_h < px(120) then return end
    local maxs = list[1].secs
    local R = {}
    for i, g in ipairs(list) do R[i] = math.sqrt(g.secs / maxs) end
    local pos = { { 0, 0 } }
    local angles = { -0.6, 2.5, 1.1, 3.9, -1.9 }
    for i = 2, #list do
        local placed
        for k = 0, 11 do
            local a = angles[(i - 2) % #angles + 1] + k * 0.52
            local dist = (R[1] + R[i]) * 0.8
            local cand = { math.cos(a) * dist, math.sin(a) * dist }
            local ok = true
            for j = 2, i - 1 do
                local dx, dy = cand[1] - pos[j][1], cand[2] - pos[j][2]
                if math.sqrt(dx * dx + dy * dy) < (R[i] + R[j]) * 0.9 then ok = false break end
            end
            if ok then placed = cand break end
        end
        local a0 = angles[(i - 2) % #angles + 1]
        pos[i] = placed or { math.cos(a0) * (R[1] + R[i]), math.sin(a0) * (R[1] + R[i]) }
    end
    local x0, x1, y0, y1 = 1e9, -1e9, 1e9, -1e9
    for i = 1, #list do
        x0 = min(x0, pos[i][1] - R[i]); x1 = max(x1, pos[i][1] + R[i])
        y0 = min(y0, pos[i][2] - R[i]); y1 = max(y1, pos[i][2] + R[i])
    end
    local scale = min(inner / (x1 - x0), box_h / (y1 - y0))
    local cx0 = pad + inner / 2 - (x0 + x1) / 2 * scale
    local cy0 = box_y + box_h / 2 - (y0 + y1) / 2 * scale
    for i = 1, #list do
        local rr = R[i] * scale
        local cx, cy = cx0 + pos[i][1] * scale, cy0 + pos[i][2] * scale
        local col = cols[i] or tone.fg
        -- a rim of the page round each, so the overlaps read as layers
        if tok then
            -- (the styles' things have their own outlines)
        elseif look == "cute" then
            c:heart(cx, cy, 2 * rr + px(10), (2 * rr + px(10)) * 0.92, { outer = 1, line = tone.bg, fill = tone.bg, track = tone.bg })
        else
            c:disc(cx, cy, rr + max(2, px(5)), tone.bg)
        end
        local pl = mark(cx, cy, 2 * rr, col, i, true) or {}
        local ink = pl.ink or inkOn(col, tone)
        local hrs = floor(list[i].secs / 3600)
        local mins = floor((list[i].secs % 3600) / 60)
        local big = hrs > 0 and (A.thousands(hrs) .. " h") or (mins .. " m")
        -- a heart's middle sits a little above its box's
        local ty = cy + (pl.dy or 0) * 2 * rr
        local room = (pl.w or 0.7) * 2 * rr
        local t_b = c:text(big, max(L.minFont, floor(min(fpx(40), rr * 0.4))), { bold = true, color = ink, serif = look == "academia" })
        if t_b.w < room then
            local small = hrs > 0 and mins > 0 and (mins .. " m") or nil
            local t_s = small and c:text(small, max(L.minFont, floor(min(fpx(24), rr * 0.26))), { color = ink, serif = look == "academia" }) or nil
            local bh = t_b.h + (t_s and t_s.h or 0)
            c:put(t_b, cx, ty - bh / 2, "c")
            if t_s and t_s.w < room then c:put(t_s, cx, ty - bh / 2 + t_b.h, "c") end
        end
    end
end

-- Winter: a snowman. Your top three genres are its snowballs, the biggest
-- at the bottom, each edged in its colour with its hours on it; a face,
-- a hat, stick arms and a scarf; the rest as snowballs in the snow beside it
RECAP_DRAW.snowman = function(c, L, r, list, total, top, bottom)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local cols = rankColours(tone)
    local function ball(cx, cy, rr, col)
        TOKENS.winter(c, cx, cy, 2 * rr, col, tone, true)
    end
    -- the key, as for the other styles
    local items = {}
    local d = px(32)
    for i, g in ipairs(list) do items[i] = c:text(g.name, fpx(22), { color = tone.fg, max_w = inner / 2 }) end
    local rows, row, row_w = {}, {}, 0
    for i, t in ipairs(items) do
        local iw = d + px(10) + t.w + px(28)
        if row_w + iw > inner and #row > 0 then rows[#rows + 1] = { list = row, w = row_w }; row, row_w = {}, 0 end
        row[#row + 1] = i; row_w = row_w + iw
    end
    if #row > 0 then rows[#rows + 1] = { list = row, w = row_w } end
    local lh = max(d, items[1].h) + px(10)
    local ly = bottom - #rows * lh
    for ri, rw in ipairs(rows) do
        local x = pad + floor((inner - rw.w + px(28)) / 2)
        local y = ly + (ri - 1) * lh
        for _, i in ipairs(rw.list) do
            ball(x + d / 2, y + lh / 2, d / 2, cols[i] or tone.fg)
            local t_n = c:text(tostring(i), fpx(15), { bold = true, color = A.mix(cols[i] or tone.fg, { 0, 0, 0 }, 0.25) })
            c:put(t_n, x + d / 2, y + lh / 2, "c", "mid")
            c:put(items[i], x + d + px(10), y + lh / 2, "l", "mid")
            x = x + d + px(10) + items[i].w + px(28)
        end
    end
    -- the snowman: radii by time (the head never bigger than the body)
    local ground = ly - px(30)
    local hat_room = px(70)
    local avail = ground - top - hat_room
    local n = min(3, #list)
    local w0 = { 1, 0.8, 0.62 }
    local R = {}
    for i = 1, n do
        R[i] = math.sqrt(list[i].secs / list[1].secs)
        R[i] = A.clamp(R[i], w0[i] * 0.7, w0[i])
        if i > 1 then R[i] = min(R[i], R[i - 1] * 0.92) end
    end
    local sum = 0
    for i = 1, n do sum = sum + 2 * R[i] * 0.9 end
    local scale = min(avail / sum, inner * 0.36 / R[1])
    local cx = pad + floor(inner * (#list > 3 and 0.4 or 0.5))
    -- the snow it stands in
    c:sprite(pad + inner / 2, ground, inner, 0, { { "e", 0, 0, 0.5, 0.04, 0, A.mix(tone.bg, { 255, 255, 255 }, 0.6), A.mix(tone.bg, tone.fg, 0.15) } }, { lw = max(1, px(2)) })
    local y = ground
    local centers = {}
    for i = 1, n do
        local rr = R[i] * scale
        local cy = y - rr
        centers[i] = { cy = cy, r = rr }
        y = cy - rr * 0.8
    end
    -- stick arms from the middle ball, behind it
    if n >= 2 then
        local m = centers[2]
        local arm = A.mix(tone.fg, { 120, 80, 40 }, 0.5)
        local lw = max(3, px(6))
        for _, sgn in ipairs({ -1, 1 }) do
            local x1 = cx + sgn * m.r * 0.7
            local y1 = m.cy - m.r * 0.1
            local x2 = cx + sgn * m.r * 1.9
            local y2 = m.cy - m.r * 0.75
            c:polyline({ x1, y1, x2, y2 }, lw, arm)
            local xm, ym = x1 + (x2 - x1) * 0.7, y1 + (y2 - y1) * 0.7
            c:polyline({ xm, ym, xm + sgn * m.r * 0.15, ym - m.r * 0.35 }, max(2, px(4)), arm)
        end
    end
    for i = 1, n do ball(cx, centers[i].cy, centers[i].r, cols[i] or tone.fg) end
    -- the scarf between the two top balls, the face and the hat on the head
    if n >= 2 then
        local h = centers[n]
        local scarf = tone.accent
        local sy = h.cy + h.r * 0.88
        c:rrect(floor(cx - h.r * 0.95), floor(sy - h.r * 0.13), floor(h.r * 1.9), max(4, floor(h.r * 0.26)), px(6), scarf, tone.bg)
        c:rrect(floor(cx + h.r * 0.35), floor(sy), max(4, floor(h.r * 0.26)), floor(h.r * 0.7), px(6), scarf, tone.bg)
    end
    local h = centers[n]
    local coal = { 40, 40, 48 }
    c:disc(cx - h.r * 0.32, h.cy - h.r * 0.42, max(2, h.r * 0.08), coal)
    c:disc(cx + h.r * 0.32, h.cy - h.r * 0.42, max(2, h.r * 0.08), coal)
    c:sprite(cx + h.r * 0.24, h.cy - h.r * 0.18, h.r, 0, { { "t", -0.24, -0.08, -0.24, 0.08, 0.3, 0, { 240, 130, 40 }, { 200, 100, 30 } } }, { lw = 1 })
    local hat = A.mix(tone.fg, { 0, 0, 0 }, 0.3)
    local hw, hh = h.r * 1.1, min(hat_room - px(10), h.r * 0.95)
    local brim_y = h.cy - h.r * 0.82
    c:rect(floor(cx - hw / 2), floor(brim_y - hh), floor(hw), floor(hh), hat)
    c:rect(floor(cx - hw / 2), floor(brim_y - hh * 0.32), floor(hw), max(3, floor(hh * 0.16)), tone.accent2)
    c:rrect(floor(cx - hw * 0.8), floor(brim_y - px(4)), floor(hw * 1.6), max(4, px(10)), px(4), hat, tone.bg)
    -- the hours on each ball (the head's under the eyes)
    for i = 1, n do
        local ce = centers[i]
        local g = list[i]
        local hrs = floor(g.secs / 3600)
        local mins = floor((g.secs % 3600) / 60)
        local big = hrs > 0 and (A.thousands(hrs) .. " h") or (mins .. " m")
        local ink = A.mix(cols[i] or tone.fg, { 0, 0, 0 }, 0.3)
        local t_b = c:text(big, max(L.minFont, floor(min(fpx(40), ce.r * 0.36))), { bold = true, color = ink })
        local ty = ce.cy + ((i == n) and ce.r * 0.3 or 0)
        if i == 2 and n >= 3 then ty = ce.cy + ce.r * 0.15 end
        c:put(t_b, cx, ty, "c", "mid")
    end
    -- the others: snowballs in the snow beside it
    local bx = cx + R[1] * scale + px(60)
    for i = 4, #list do
        local rr = max(px(26), min(R[1] * scale * 0.42, math.sqrt(list[i].secs / list[1].secs) * R[1] * scale))
        if bx + rr * 2 > pad + inner then break end
        ball(bx + rr, ground - rr * 0.9, rr, cols[i] or tone.fg)
        local hrs = floor(list[i].secs / 3600)
        local big = hrs > 0 and (A.thousands(hrs) .. " h") or (floor(list[i].secs / 60) .. " m")
        local t_b = c:text(big, max(L.minFont, floor(min(fpx(26), rr * 0.5))), { bold = true, color = A.mix(cols[i] or tone.fg, { 0, 0, 0 }, 0.3) })
        if t_b.w < rr * 1.6 then c:put(t_b, bx + rr, ground - rr * 0.9, "c", "mid") end
        bx = bx + rr * 2 + px(20)
    end
end

-- People: your top author, big, and your top five as piles of their books,
-- each book as thick as the time you spent in it
RECAP_DRAW.people = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local list = r.more.authors
    local top = headline(c, L, T("Your people"), T("You found your people"), L.top)
    local first = list[1]
    local t_l = c:text(T("Your top author"), fpx(22), { bold = true, caps = true, color = tone.muted })
    c:put(t_l, L.w / 2, top, "c")
    local t_name = c:textbox(first.name, fpx(L.narrow and 52 or 62), inner, 2, { bold = true, color = tone.accent, align = "center" })
    c:put(t_name, pad + floor((inner - t_name.w) / 2), top + t_l.h + px(4))
    local sub = A.tr(T("%1 together"), hoursText(first.secs)) .. "  \xC2\xB7  " .. A.plural(first.books, "book", "books")
    local t_sub = c:text(sub, fpx(24), { color = tone.fg, max_w = inner })
    local y = top + t_l.h + px(4) + t_name.h + px(4)
    c:put(t_sub, L.w / 2, y, "c")
    y = y + t_sub.h + px(40)
    -- the piles: one per author, names under them, hours over them
    local n = min(5, #list)
    local t_nm = c:text("X", fpx(20), { bold = true })
    local t_hr = c:text("X", fpx(22), { bold = true })
    local base = L.bottom - t_nm.h * 2 - px(14)
    local max_h = base - y - t_hr.h - px(10)
    if max_h < px(80) then return end
    local slot = inner / n
    local pw = min(floor(slot * 0.9), px(240))
    local scale = max_h / max(1, first.secs)
    for i = 1, n do
        local a = list[i]
        local cx = pad + floor((i - 0.5) * slot)
        -- each book's share of the pile, the most-read at the bottom
        local books = {}
        for _, b in ipairs(a.list or {}) do books[#books + 1] = b end
        table.sort(books, function(p, q) return (p.secs or 0) > (q.secs or 0) end)
        -- (a book thicker than a real one is shown as its volumes)
        local thick = {}
        local cap = px(34)
        local secs_list = {}
        for _, b in ipairs(books) do secs_list[#secs_list + 1] = b.secs or 0 end
        if #secs_list == 0 then secs_list[1] = a.secs end
        for k, v in ipairs(secs_list) do
            local t = max(px(10), floor(v * scale))
            local cloth = clothOf(L, k, i * 13)
            while t > cap * 1.5 do thick[#thick + 1] = { cap, cloth }; t = t - cap end
            thick[#thick + 1] = { t, cloth }
        end
        local topy = pile(c, L, cx, base, pw, thick, i * 13)
        -- the shelf under them all
        local t_h = c:text(hoursText(a.secs), fpx(22), { bold = true, color = i == 1 and tone.accent or tone.fg })
        c:put(t_h, cx, topy - px(8), "c", "base")
        local t_n = c:textbox(a.name, fpx(20), floor(slot) - px(10), 2, { bold = true, color = i == 1 and tone.accent or tone.fg, align = "center" })
        c:put(t_n, cx - floor(t_n.w / 2), base + px(14))
    end
    c:rrect(pad - px(6), base, inner + px(12), max(4, px(10)), L.sq and 0 or px(3), A.mix(tone.fg, tone.bg, 0.25), tone.bg)
end

-- Series: the one binged, its covers in a row, and the others
RECAP_DRAW.series = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local list = r.more.series
    local first = list[1]
    local head = first.books >= 2 and A.tr(T("You binged %1"), first.name) or A.tr(T("Your series: %1"), first.name)
    local top = headline(c, L, T("On repeat"), head, L.top)
    -- the covers of its books, in series order
    local books = first.list
    local rows_left = min(3, #list - 1)
    local row_h = px(72)
    local cover_h = min(px(300), L.bottom - top - px(90) - (rows_left > 0 and (rows_left * row_h + px(50)) or 0))
    if cover_h >= px(110) then
        local cw = round(cover_h * 2 / 3)
        local n = min(#books, 8)
        local step = cw + px(14)
        if n * step - px(14) > inner then step = floor((inner - cw) / max(1, n - 1)) end
        local span = cw + (n - 1) * step
        local x = pad + floor((inner - span) / 2)
        for i = 1, n do
            local b = books[i]
            c:cover(b.fp, x + (i - 1) * step, top, cw, cover_h, { title = b.title, edge = tone.fg, border = max(1, px(2)) })
            if b.fp then c:region("sbook:" .. i, x + (i - 1) * step, top, (i == n) and cw or step, cover_h) end
        end
        top = top + cover_h + px(16)
    end
    -- "4 books · 38 h · in 5 weeks"
    local days = max(1, floor((first.last - first.first) / 86400) + 1)
    local line = A.plural(first.books, "book", "books") .. "  \xC2\xB7  " .. hoursText(first.secs)
    if first.books >= 2 then line = line .. "  \xC2\xB7  " .. A.tr(T("in %1"), spanText(days)) end
    local t_line = c:text(line, fpx(28), { bold = true, color = tone.fg, max_w = inner })
    c:put(t_line, L.w / 2, top, "c")
    top = top + t_line.h + px(30)
    if rows_left > 0 and top + row_h <= L.bottom then
        local t_also = c:label(T("Also in series"), fpx(20), pad, top, { bold = true, caps = true, color = tone.muted })
        top = top + t_also.h + px(8)
        local cols = rankColours(tone)
        for i = 1, rows_left do
            if top + row_h > L.bottom then break end
            local e = list[i + 1]
            rankRow(c, L, pad, top, inner, row_h, i + 1, e.name, e.secs / first.secs, hoursText(e.secs),
                cols[i + 1] or tone.fg, A.plural(e.books, "book", "books"))
            top = top + row_h
        end
    end
    r.series_files = {}
    for i, b in ipairs(books) do r.series_files[i] = b.fp end
end

-- Books: the five you spent most time in, with their covers
RECAP_DRAW.books = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local list = r.more.books
    local top = headline(c, L, T("Where you lived"), T("The books you spent the most time in"), L.top)
    local n = #list
    local gap = px(16)
    local t1 = c:text("X", fpx(26), { bold = true })
    local t2 = c:text("X", fpx(20))
    local need = t1.h + t2.h + px(10) + max(3, px(10))
    local rh = min(px(190), floor((L.bottom - top - (n - 1) * gap) / n))
    rh = max(rh, need)
    n = min(n, floor((L.bottom - top + gap) / (rh + gap)))
    local maxs = list[1].secs
    local cols = rankColours(tone)
    for i = 1, n do
        local b = list[i]
        local y = top + (i - 1) * (rh + gap)
        local ch = rh
        local cw = round(ch * 2 / 3)
        c:cover(b.fp, pad, y, cw, ch, { title = b.title, edge = tone.fg, border = max(1, px(2)) })
        -- the rank on the cover's corner
        local d = max(px(30), floor(cw * 0.32))
        c:disc(pad + cw, y + px(4), d / 2, cols[i] or tone.fg)
        local t_rank = c:text(tostring(i), max(L.minFont, floor(d * 0.55)), { bold = true, color = inkOn(cols[i] or tone.fg, tone) })
        c:put(t_rank, pad + cw, y + px(4), "c", "mid")
        local x = pad + cw + d / 2 + px(18)
        local w = pad + inner - x
        local bar_h = max(3, px(10))
        local t_f = c:text(hoursText(b.secs), fpx(26), { bold = true, color = cols[i] or tone.fg })
        local t_t = c:text(b.title or "?", fpx(26), { bold = true, color = tone.fg, max_w = w - t_f.w - px(16) })
        local by_line = (b.author and (b.author .. "  \xC2\xB7  ") or "") .. A.plural(b.pages or 0, "page", "pages")
        local t_a = c:text(by_line, fpx(20), { color = tone.muted, max_w = w })
        local block = t_t.h + t_a.h + px(10) + bar_h
        local ty = y + floor((ch - block) / 2)
        c:put(t_t, x, ty)
        c:put(t_f, x + w, ty + t_t.base, "r", "base")
        c:put(t_a, x, ty + t_t.h)
        local by = ty + t_t.h + t_a.h + px(10)
        c:rrect(x, by, w, bar_h, L.sq and 0 or bar_h / 2, tone.track, tone.bg)
        c:rrect(x, by, max(bar_h, round(w * b.secs / maxs)), bar_h, L.sq and 0 or bar_h / 2, cols[i] or tone.fg, tone.track)
        if b.fp then c:region("lbook:" .. i, pad, y, inner, ch) end
    end
end

-- Covers: every book finished in the year, cover to cover, in order
RECAP_DRAW.covers = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local list = {}
    for _, it in ipairs(r.finished or {}) do list[#list + 1] = it end
    table.sort(list, function(a, b)
        local ka, kb = (a.month or 0) * 100 + (a.day or 0), (b.month or 0) * 100 + (b.day or 0)
        if ka ~= kb then return ka < kb end
        return (a.title or "") < (b.title or "")
    end)
    local n = #list
    local top = headline(c, L, T("Every book finished"),
        n == 1 and T("One book, cover to cover") or A.tr(T("%1 books, cover to cover"), n), L.top)
    local avail_h = L.bottom - top
    -- the biggest covers that fit them all (at least a thumbnail)
    local gap = px(12)
    local best_cols, best_w = 1, 0
    for cols = 1, 14 do
        local cw = floor((inner - (cols - 1) * gap) / cols)
        local rows = ceil(n / cols)
        local ch = round(cw * 1.5)
        if rows * ch + (rows - 1) * gap <= avail_h and cw > best_w then best_cols, best_w = cols, cw end
    end
    if best_w == 0 then
        best_cols = 14
        best_w = floor((inner - 13 * gap) / 14)
    end
    local cw = min(best_w, px(220))
    local ch = round(cw * 1.5)
    local cols = best_cols
    local rows_fit = max(1, floor((avail_h + gap) / (ch + gap)))
    local shown = min(n, rows_fit * cols)
    local grid_w = cols * cw + (cols - 1) * gap
    local x0 = pad + floor((inner - grid_w) / 2)
    local files = {}
    for i = 1, shown do
        local it = list[i]
        local ci, ri = (i - 1) % cols, floor((i - 1) / cols)
        local x, y = x0 + ci * (cw + gap), top + ri * (ch + gap)
        if i == shown and shown < n then
            c:rrect(x, y, cw, ch, L.sq and 0 or px(8), tone.soft or tone.track)
            local t = c:text("+" .. (n - shown + 1), max(L.minFont, floor(cw * 0.3)), { bold = true, color = tone.fg })
            c:put(t, x + cw / 2, y + ch / 2, "c", "mid")
            c:region("books", x, y, cw, ch)
        else
            c:cover(it.fp, x, y, cw, ch, { title = it.title, edge = tone.fg, border = max(1, px(2)) })
            files[#files + 1] = it.fp
            c:region("cover:" .. i, x, y, cw, ch)
        end
    end
    r.cover_files = files
    r.cover_list = list
end

-- Rhythm: your day hour by hour (morning, afternoon, evening and night
-- shaded behind), how it splits between them, the days of the week, and the
-- whole year day by day
RECAP_DRAW.rhythm = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local kind = readerKind(r.top_hour) or T("Reader")
    local top = headline(c, L, T("When you read"), kind, L.top)
    local bottom = L.bottom
    -- the year, day by day, along the bottom: a column a week
    local days = r.days or {}
    local jan1 = os.time{ year = r.year, month = 1, day = 1, hour = 12 }
    local wd0 = tonumber(os.date("%w", jan1))
    local ndays = os.date("*t", os.time{ year = r.year, month = 12, day = 31, hour = 12 }).yday
    local weeks = floor((wd0 + ndays - 1) / 7) + 1
    local cell = floor(inner / weeks)
    if cell >= 4 then
        local gapc = max(1, floor(cell * 0.18))
        local hy = bottom - cell * 7
        local t_lbl = c:text(T("Every day of the year"), fpx(20), { bold = true, caps = true, color = tone.muted })
        c:put(t_lbl, pad, hy - t_lbl.h - px(8))
        local maxv = 0
        for _, v in pairs(days) do if v.secs > maxv then maxv = v.secs end end
        local hx = pad + floor((inner - weeks * cell) / 2)
        for d = 0, ndays - 1 do
            local t = os.date("*t", jan1 + d * 86400)
            local v = days[string.format("%04d-%02d-%02d", t.year, t.month, t.day)]
            local col = tone.track
            if v and v.secs > 0 and maxv > 0 then
                col = A.mix(A.mix(tone.track, tone.accent, 0.35), tone.accent, math.sqrt(v.secs / maxv))
            end
            c:rect(hx + floor((wd0 + d) / 7) * cell, hy + ((wd0 + d) % 7) * cell, cell - gapc, cell - gapc, col)
        end
        bottom = hy - t_lbl.h - px(8) - px(28)
    end
    local hours = r.hours or {}
    local maxh, total = 0, 0
    for hr = 0, 23 do maxh = max(maxh, hours[hr] or 0); total = total + (hours[hr] or 0) end
    if maxh == 0 then return end
    -- the parts of the day: when each starts and ends
    local PARTS = {
        { from = 5, to = 12, label = T("Morning") },
        { from = 12, to = 17, label = T("Afternoon") },
        { from = 17, to = 21, label = T("Evening") },
        { from = 21, to = 29, label = T("Night") },
    }
    local function partOf(hr)
        local h2 = hr < 5 and hr + 24 or hr
        for i, p in ipairs(PARTS) do if h2 >= p.from and h2 < p.to then return i end end
        return 4
    end
    local share = { 0, 0, 0, 0 }
    for hr = 0, 23 do local i = partOf(hr); share[i] = share[i] + (hours[hr] or 0) end
    local best_part = 1
    for i = 2, 4 do if share[i] > share[best_part] then best_part = i end end

    -- the split: one long bar in four, the part you read most in the accent
    local t_pp = c:text("100%", fpx(30), { bold = true })
    local t_pl = c:text("X", fpx(19), { bold = true, caps = true })
    local split_h = t_pp.h + t_pl.h + px(10) + max(6, px(16))
    local week_h = px(124)
    local chart_h = bottom - top - split_h - px(30) - week_h - px(30)
    if chart_h < px(140) then week_h = 0; chart_h = bottom - top - split_h - px(30) end
    -- the day, hour by hour, from 5 in the morning round to 5 the next
    local t_x = c:text("12", fpx(18), { bold = true })
    local bars_h = chart_h - t_x.h - px(8)
    -- room above the bars for the parts' names and the peak's time
    local t_band = c:text("X", fpx(17), { bold = true, caps = true })
    local t_peak = c:text("0", fpx(19), { bold = true })
    local head_room = t_band.h + px(8) + t_peak.h + px(8)
    -- and for the style's crown on the busiest hour (a heart, a flame)
    local look = recapLook()
    if look == "cute" then head_room = head_room + px(26) elseif look == "academia" then head_room = head_room + px(40) end
    local slot = inner / 24
    local bw = max(2, floor(slot * 0.66))
    local base_y = top + bars_h
    for k = 0, 23 do
        local hr = (k + 5) % 24
        local i = partOf(hr)
        -- the part of the day it's in, as a faint band behind
        if k == 0 or partOf((k + 4) % 24) ~= i then
            local span = 0
            for j = k, 23 do if partOf((j + 5) % 24) == i then span = span + 1 else break end end
            if i % 2 == 0 then
                c:rect(pad + floor(k * slot), top, floor(span * slot), bars_h, tone.soft or A.mix(tone.bg, tone.track, 0.5))
            end
            local t_p = c:text(PARTS[i].label, fpx(17), { bold = true, caps = true, color = tone.muted, max_w = floor(span * slot) - px(10) })
            c:put(t_p, pad + floor(k * slot) + px(6), top + px(6))
        end
        local v = hours[hr] or 0
        local x = pad + floor(k * slot + (slot - bw) / 2)
        if v > 0 then
            local bh = max(px(4), floor((bars_h - head_room) * v / maxh + 0.5))
            local col = (hr == r.top_hour) and tone.accent or A.mix(tone.bg, tone.fg, tone.dark and 0.6 or 0.5)
            local extra = recapBar(c, x, base_y - bh, bw, bh, L.sq and 0 or min(px(6), floor(bw / 3)), col, tone,
                { current = hr == r.top_hour, best = hr == r.top_hour, i = k + 1, px = px })
            bh = bh + (extra or 0)
            if hr == r.top_hour then
                local t_v = c:text(hourText(hr), fpx(19), { bold = true, color = tone.accent })
                c:put(t_v, A.clamp(x + bw / 2, pad + t_v.w / 2, pad + inner - t_v.w / 2), base_y - bh - px(6), "c", "base")
            end
        end
        if hr % 6 == 0 then
            local t_h = c:text(hourText(hr), fpx(18), { bold = true, color = tone.muted })
            c:put(t_h, A.clamp(x + bw / 2, pad + t_h.w / 2, pad + inner - t_h.w / 2), base_y + px(8), "c")
        end
    end
    c:rect(pad, base_y, inner, max(1, px(2)), tone.track)
    local y = top + chart_h + px(30)
    -- the split: four columns (a swatch, the share, the part), then one
    -- bar cut in their proportions
    local bar_h = max(6, px(16))
    local cols = { A.mix(tone.bg, tone.fg, 0.3), A.mix(tone.bg, tone.fg, 0.45), A.mix(tone.bg, tone.fg, 0.62), A.mix(tone.bg, tone.fg, 0.8) }
    local colw = inner / 4
    local sw = max(8, px(16))
    for i = 1, 4 do
        local f = total > 0 and share[i] / total or 0
        local col = (i == best_part) and tone.accent or cols[i]
        local x = pad + floor((i - 1) * colw)
        local t_pc = c:text(floor(f * 100 + 0.5) .. "%", fpx(30), { bold = true, color = (i == best_part) and tone.accent or tone.fg })
        local t_lb = c:text(PARTS[i].label, fpx(19), { bold = true, caps = true, color = tone.muted, max_w = colw - sw - px(18) })
        c:rrect(x, y + floor((t_pc.h - sw) / 2), sw, sw, L.sq and 0 or sw / 4, col, tone.bg)
        c:put(t_pc, x + sw + px(10), y)
        c:put(t_lb, x + sw + px(10), y + t_pc.h)
    end
    local x = pad
    local by = y + t_pp.h + t_pl.h + px(10)
    for i = 1, 4 do
        local f = total > 0 and share[i] / total or 0
        local w = (i == 4) and (pad + inner - x) or round(inner * f)
        if w > 0 then c:rect(x, by, w, bar_h, (i == best_part) and tone.accent or cols[i]) end
        x = x + w
    end
    y = y + split_h + px(30)
    -- the week: a column a day, the favourite in the accent
    if week_h > 0 and r.days then
        local wd = { 0, 0, 0, 0, 0, 0, 0 }
        for key, v in pairs(r.days) do
            local yy, mo, d = key:match("^(%d+)-(%d+)-(%d+)$")
            if yy then
                local i = tonumber(os.date("%w", os.time{ year = tonumber(yy), month = tonumber(mo), day = tonumber(d), hour = 12 })) + 1
                wd[i] = wd[i] + v.secs
            end
        end
        local maxw = 0
        for i = 1, 7 do maxw = max(maxw, wd[i]) end
        local first = A.firstWeekday and A.firstWeekday() or 2
        local t_d0 = c:text("Mon", fpx(19), { bold = true })
        local colw = inner / 7
        local cbw = floor(colw * 0.62)
        local cb = y + week_h - t_d0.h - px(6)
        for k = 0, 6 do
            local i = ((first - 1 + k) % 7) + 1
            local cx = pad + floor(k * colw + colw / 2)
            local f = maxw > 0 and wd[i] / maxw or 0
            local crown = 0
            local lk = recapLook()
            if lk == "cute" then crown = min(max(cbw * 1.25, px(14)), px(30)) + px(4)
            elseif lk == "academia" then crown = min(floor(cbw * 1.7), px(46)) end
            local bh = max(px(4), floor((cb - y - px(4) - crown) * f))
            local best = (i == r.top_weekday)
            recapBar(c, cx - cbw / 2, cb - bh, cbw, bh, L.sq and 0 or min(px(8), floor(cbw / 4)),
                best and tone.accent or A.mix(tone.bg, tone.fg, tone.dark and 0.6 or 0.5), tone, { current = best, best = best, i = k + 1, px = px })
            local name = A.date("%a", os.time{ year = 2024, month = 1, day = 6 + i, hour = 12 })
            local t_d = c:text(name, fpx(19), { bold = true, color = best and tone.accent or tone.fg })
            c:put(t_d, cx, cb + px(6), "c")
        end
    end
end


-- ─── more pages: highlights, the shelf, pace, milestones, last year ─────────

local function median(list)
    local t = {}
    for _, v in ipairs(list or {}) do if v >= 60 then t[#t + 1] = v end end
    if #t == 0 then return nil end
    table.sort(t)
    return t[floor((#t + 1) / 2)], #t
end

-- "Mar 4"
local function shortDate(y, m, d)
    return (A.date("%b %d", os.time{ year = y, month = m, day = d or 1, hour = 12 }):gsub(" 0(%d)$", " %1"))
end

-- Highlights: the podium of your most-highlighted books, and one of the
-- lines, framed
RECAP_DRAW.highlights = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local n = r.highlights or 0
    local top = headline(c, L, T("Your highlights"),
        n == 1 and T("One line worth keeping") or A.tr(T("%1 lines worth keeping"), A.thousands(n)), L.top)
    local books = r.hl_books or {}
    local avail = L.bottom - top
    -- the quote card at the bottom
    local quote_h = r.quote and min(px(280), floor(avail * 0.32)) or 0
    local months_h = 0
    local podium_h = avail - quote_h - months_h - (quote_h > 0 and px(30) or 0) - px(30)
    -- the podium: second, first, third; covers standing on blocks
    if #books > 0 and podium_h >= px(200) then
        local order = { 2, 1, 3 }
        local slot = inner / 3
        local cols = rankColours(tone)
        local t_cnt = c:text("0", fpx(26), { bold = true })
        for k, rank in ipairs(order) do
            local b = books[rank]
            if b then
                local block_h = ({ floor(podium_h * 0.17), floor(podium_h * 0.24), floor(podium_h * 0.11) })[k]
                local bx = pad + floor((k - 1) * slot) + px(10)
                local bw = floor(slot) - px(20)
                local by = top + podium_h - block_h
                local cy_look = recapLook() == "cyber"
                if cy_look then cyberPanel(c, L, bx, by, bw, block_h, cols[rank] or tone.fg)
                else c:rrect(bx, by, bw, block_h, L.sq and 0 or px(10), cols[rank] or tone.fg, tone.bg) end
                local t_r = c:text(cy_look and string.format("[%02d]", rank) or tostring(rank), max(L.minFont, min(fpx(40), floor(block_h * 0.6))),
                    { bold = true, color = cy_look and (cols[rank] or tone.fg) or inkOn(cols[rank] or tone.fg, tone) })
                c:put(t_r, bx + bw / 2, by + block_h / 2, "c", "mid")
                -- the cover on top, and the count over it
                local ch = by - top - px(12) - t_cnt.h - px(6)
                if rank ~= 1 then ch = floor(ch * 0.86) end
                local cw = min(round(ch * 2 / 3), bw - px(20))
                ch = round(cw * 1.5)
                local cx = bx + floor((bw - cw) / 2)
                local cy = by - px(10) - ch
                c:cover(b.fp, cx, cy, cw, ch, { title = b.title or (b.fp and (D.info(b.fp) or {}).title), edge = tone.fg, border = max(1, px(2)) })
                local t_c = c:text(A.plural(b.n, "highlight", "highlights"), fpx(rank == 1 and 26 or 22), { bold = true, color = rank == 1 and tone.accent or tone.fg, max_w = bw })
                c:put(t_c, bx + bw / 2, cy - px(6), "c", "base")
                if b.fp and not D.isGone(b.fp) then c:region("hbook:" .. rank, bx, cy, bw, by + block_h - cy) end
            end
        end
        top = top + podium_h + px(30)
    else
        top = top + max(0, podium_h) + px(30)
    end
    -- the line, framed like a card
    if quote_h > 0 and r.quote then
        local qh = min(quote_h, L.bottom - top)
        if qh >= px(120) then
            if recapLook() == "cyber" then cyberPanel(c, L, pad, top, inner, qh, tone.accent)
            else c:frame(pad, top, inner, qh, L.sq and 0 or px(18), max(2, px(3)), tone.accent, tone.soft or tone.bg) end
            local t_mark = c:text("\xE2\x80\x9C", fpx(80), { serif = true, bold = true, color = tone.accent })
            c:put(t_mark, pad + px(20), top - floor(t_mark.h * 0.18))
            local src = r.quote.fp and D.info(r.quote.fp)
            local title = (src and src.title) or r.quote.title
            local t_src = title and c:text("\xE2\x80\x94 " .. title, fpx(20), { bold = true, color = tone.muted, max_w = inner - px(100) }) or nil
            local qsize = fpx(26)
            local line_h = c:text("Xg", qsize, { serif = true, italic = true }).h
            local lines = max(1, floor((qh - px(36) - (t_src and t_src.h + px(8) or 0)) / line_h))
            local t_q = c:textbox(r.quote.text, qsize, inner - px(100), min(4, lines), { serif = true, italic = true, color = tone.fg })
            local qy = top + floor((qh - t_q.h - (t_src and t_src.h + px(8) or 0)) / 2)
            c:put(t_q, pad + px(70), qy)
            if t_src then c:put(t_src, pad + px(70), qy + t_q.h + px(8)) end
            c:region("quote", pad, top, inner, qh)
        end
    end
    r.hl_files = {}
    for i, b in ipairs(books) do r.hl_files[i] = b.fp end
end

-- The shelf: every book finished as a spine, thick as its pages, coloured
-- by its genre, on as many shelves as it takes
RECAP_DRAW.shelf = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local list = {}
    local total_pages = 0
    for _, it in ipairs(r.finished or {}) do
        list[#list + 1] = it
        total_pages = total_pages + (tonumber(it.pages) or 0)
    end
    table.sort(list, function(a, b)
        local ka, kb = (a.month or 0) * 100 + (a.day or 0), (b.month or 0) * 100 + (b.day or 0)
        if ka ~= kb then return ka < kb end
        return (a.title or "") < (b.title or "")
    end)
    local head = total_pages > 0 and A.tr(T("%1 pages on one shelf"), A.thousands(total_pages)) or T("Your year on a shelf")
    local top = headline(c, L, T("Your year on a shelf"), head, L.top)
    -- the colours: the year's top genres, then a neutral
    local gcol = {}
    local cols = rankColours(tone)
    for i, g in ipairs((r.more or {}).genres or {}) do
        if i > 5 then break end
        gcol[g.name:lower()] = { col = cols[i], name = g.name }
    end
    local neutral = A.mix(tone.bg, tone.fg, tone.dark and 0.5 or 0.38)
    -- (a book with no genre, or none of the top ones: a cloth of the
    -- style's colours, so the shelf is never grey)
    local function colourOf(it, n)
        local info = it.fp and not D.isGone(it.fp) and D.info(it.fp)
        local gs = (info and info.genres) or it.genres or {}
        for _, g in ipairs(gs) do
            local e = type(g) == "string" and gcol[g:lower()]
            if e then return e.col end
        end
        -- (a book with no genre: one of the style's colours, not grey)
        return cols[((n or 1) % #cols) + 1]
    end
    -- the facts under the shelves
    local longest, shortest
    for _, it in ipairs(list) do
        local p = tonumber(it.pages) or 0
        if p > 0 then
            if not longest or p > (tonumber(longest.pages) or 0) then longest = it end
            if not shortest or p < (tonumber(shortest.pages) or 0) then shortest = it end
        end
    end
    local facts = {}
    if longest then facts[#facts + 1] = { T("Longest"), longest.title, A.plural(tonumber(longest.pages), "page", "pages") } end
    if shortest and shortest ~= longest then facts[#facts + 1] = { T("Shortest"), shortest.title, A.plural(tonumber(shortest.pages), "page", "pages") } end
    if total_pages > 0 and #list > 1 then
        local n_p = 0
        for _, it in ipairs(list) do if (tonumber(it.pages) or 0) > 0 then n_p = n_p + 1 end end
        facts[#facts + 1] = { T("Average"), A.plural(floor(total_pages / max(1, n_p) + 0.5), "page", "pages"), nil }
    end
    local t_fl = c:text("X", fpx(18), { bold = true, caps = true })
    local t_fv = c:text("X", fpx(24), { bold = true })
    local t_fs = c:text("X", fpx(19))
    local facts_h = #facts > 0 and (t_fl.h + t_fv.h + t_fs.h + px(10)) or 0
    local bottom = L.bottom - facts_h - (facts_h > 0 and px(24) or 0)
    -- the spines' widths: by pages, between a slim and a thick one
    local minp, maxp = math.huge, 0
    for _, it in ipairs(list) do
        local p = tonumber(it.pages) or 300
        minp, maxp = min(minp, p), max(maxp, p)
    end
    local function weight(it)
        local p = tonumber(it.pages) or 300
        if maxp <= minp then return 1 end
        return 0.7 + 1.5 * (p - minp) / (maxp - minp)
    end
    local sum_w = 0
    for _, it in ipairs(list) do sum_w = sum_w + weight(it) end
    local plank = max(4, px(12))
    local gap = max(1, px(3))
    local row_gap = px(28)
    local end_w = px(16)
    local usable = inner - 2 * end_w - px(20)
    -- spines no fatter than a real one; as many shelves as it takes
    local avail_h = bottom - top
    local unit = min(px(40), (usable - #list * gap) / sum_w)
    local shelves = 1
    while shelves < 6 do
        local u = (usable * shelves - #list * gap) / sum_w
        local rh = (avail_h - (shelves - 1) * row_gap) / shelves - plank
        if min(px(40), u) <= rh * 0.2 and u >= px(9) then unit = min(px(40), u) break end
        if u < px(9) then shelves = shelves + 1 else unit = min(px(40), u) break end
    end
    local row_h = min(px(400), floor((avail_h - (shelves - 1) * row_gap) / shelves) - plank)
    local block_h = shelves * (row_h + plank) + (shelves - 1) * row_gap
    local y_start = top + max(0, floor((avail_h - block_h) / 2))
    -- lay the spines out row by row first, to centre each row
    local rows = { {} }
    local widths = { 0 }
    for _, it in ipairs(list) do
        local sw = max(px(8), floor(unit * weight(it)))
        if widths[#rows] + sw > usable and #rows[#rows] > 0 then
            if #rows >= shelves then break end
            rows[#rows + 1] = {}; widths[#rows] = 0
        end
        table.insert(rows[#rows], { it = it, w = sw })
        widths[#rows] = widths[#rows] + sw + gap
    end
    local seed = 11
    local files = {}
    for ri, rw in ipairs(rows) do
        local base = y_start + (ri - 1) * (row_h + plank + row_gap) + row_h
        local x = pad + floor((inner - widths[ri]) / 2)
        -- bookends either side
        local function bookend(bx, flip)
            local eh = floor(row_h * 0.55)
            c:rect(bx, base - eh, end_w, eh, A.mix(tone.fg, tone.bg, 0.15))
            c:rect(flip and (bx - px(10)) or bx, base - max(3, px(6)), end_w + px(10), max(3, px(6)), A.mix(tone.fg, tone.bg, 0.15))
        end
        bookend(x - end_w - px(6), false)
        for _, sp in ipairs(rw) do
            local it, sw = sp.it, sp.w
            seed = (seed * 1103515245 + 12345) % 2147483648
            local sh = floor(row_h * (0.7 + (seed % 30) / 100))
            local col = colourOf(it, seed % 97)
            c:rrect(x, base - sh, sw, sh, L.sq and 0 or min(px(4), floor(sw / 5)), col, tone.bg)
            local band = A.mix(col, tone.fg, 0.4)
            if sw >= px(10) then
                c:rect(x, base - sh + floor(sh * 0.1), sw, max(1, px(3)), band)
                c:rect(x, base - sh + floor(sh * 0.1) + px(7), sw, max(1, px(2)), band)
                c:rect(x, base - floor(sh * 0.12), sw, max(1, px(3)), band)
            end
            files[#files + 1] = it
            c:region("spine:" .. #files, x, base - sh, sw + gap, sh)
            x = x + sw + gap
        end
        bookend(x + px(6), true)
        c:rrect(pad - px(6), base, inner + px(12), plank, L.sq and 0 or px(3), A.mix(tone.fg, tone.bg, 0.25), tone.bg)
    end
    r.shelf_files = files
    -- the facts: longest, shortest, average
    if #facts > 0 then
        local fy = L.bottom - facts_h
        local fw = inner / #facts
        for i, f in ipairs(facts) do
            local fx = pad + floor((i - 1) * fw)
            local t1 = c:text(f[1], fpx(18), { bold = true, caps = true, color = tone.accent })
            local t2 = c:text(f[2] or "", fpx(24), { bold = true, color = tone.fg, max_w = fw - px(16) })
            c:put(t1, fx, fy)
            c:put(t2, fx, fy + t1.h)
            if f[3] then
                local t3 = c:text(f[3], fpx(19), { color = tone.muted, max_w = fw - px(16) })
                c:put(t3, fx, fy + t1.h + t2.h)
            end
        end
    end
end

-- Pace: a race. Each book you spent real time in runs in its own lane, as
-- far along as its pages an hour; the finish flag at the end. Then your
-- typical sitting, and all of them by length.
RECAP_DRAW.pace = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local all = (r.more or {}).all or {}
    local rated = {}
    local pg, sc = 0, 0
    for _, b in ipairs(all) do
        if (b.secs or 0) >= 1800 and (b.pages or 0) >= 20 then
            rated[#rated + 1] = { b = b, pph = b.pages / (b.secs / 3600) }
            pg, sc = pg + b.pages, sc + b.secs
        end
    end
    local avg = sc > 0 and floor(pg / (sc / 3600) + 0.5) or nil
    local top = headline(c, L, T("Your pace"), avg and A.tr(T("%1 pages an hour"), avg) or T("Your pace"), L.top)
    local med, n_sit = median(r.sittings)
    local sit_h = med and px(L.narrow and 200 or 250) or 0
    local avail = L.bottom - top - sit_h - (sit_h > 0 and px(40) or 0)
    -- the runners: the books you spent most time in (up to eight), the
    -- fastest on top
    local runners = {}
    for i = 1, #rated do runners[i] = rated[i] end
    table.sort(runners, function(a, b) return a.b.secs > b.b.secs end)
    local lanes = min(8, floor(avail / px(52)))
    while #runners > max(0, lanes) do table.remove(runners) end
    table.sort(runners, function(a, b) return a.pph > b.pph end)
    local n = #runners
    local t_title = c:text("X", fpx(18), { bold = true })
    local lane_h = min(px(110), floor(avail / max(1, n)))
    if n > 0 and lane_h >= px(46) then
        local maxp = runners[1].pph * 1.08
        local flag_w = px(26)
        local track_x = pad
        local track_w = inner - flag_w - px(10)
        local book_w = min(px(110), floor(track_w * 0.16))
        local book_h = max(px(14), min(px(28), floor((lane_h - t_title.h - px(10)) * 0.6)))
        for i, e in ipairs(runners) do
            local y = top + (i - 1) * lane_h
            -- the lane: alternate stripes, a dashed line along it
            if i % 2 == 1 then c:rect(track_x, y, track_w, lane_h, tone.soft or A.mix(tone.bg, tone.track, 0.5)) end
            local ly = y + lane_h - px(6)
            for dx = 0, track_w - px(12), px(24) do c:rect(track_x + dx, ly, px(12), max(1, px(2)), tone.track) end
            -- the book, as far along as its speed
            local f = e.pph / maxp
            local bx = track_x + floor((track_w - book_w) * f)
            local by = ly - px(4) - book_h
            local col = i == 1 and tone.accent or (i == n and tone.accent2 or A.mix(tone.bg, tone.fg, tone.dark and 0.55 or 0.5))
            -- speed lines behind it
            for k = 1, 3 do
                local lw = floor(book_w * (0.5 - k * 0.1))
                if bx - px(10) - lw > track_x then
                    c:rect(bx - px(8) - lw, by + floor(book_h * k / 4), lw, max(1, px(2)), A.mix(col, tone.bg, 0.4))
                end
            end
            flatBook(c, L, bx, by, book_w, book_h, col)
            -- its name at the lane's start, its speed past the book
            local t_n = c:text(e.b.title or "?", fpx(18), { bold = true, color = tone.fg, max_w = max(px(60), bx - track_x - px(16)) })
            if bx - track_x > px(80) then c:put(t_n, track_x + px(8), y + px(6)) end
            local t_v = c:text(tostring(floor(e.pph + 0.5)), fpx(24), { bold = true, color = i == 1 and tone.accent or tone.fg })
            local vx = bx + book_w + px(10)
            if vx + t_v.w > track_x + track_w then vx = bx - px(10) - t_v.w end
            c:put(t_v, vx, by + book_h / 2, "l", "mid")
            if bx - track_x <= px(80) then
                c:put(t_n, vx + t_v.w + px(10), by + book_h / 2, "l", "mid")
            end
            if e.b.fp then c:region("rbook:" .. i, track_x, y, track_w, lane_h) end
        end
        -- the finish: a chequered flag down the side
        local fx = track_x + track_w + px(10)
        local sq = floor(flag_w / 2)
        local rows = floor(n * lane_h / sq)
        for k = 0, rows - 1 do
            for j = 0, 1 do
                c:rect(fx + j * sq, top + k * sq, sq, sq, ((k + j) % 2 == 0) and tone.fg or tone.bg)
            end
        end
        r.race = runners
    end
    -- how long you sit: the typical sitting, and all of them in five lengths
    if med then
        local y = L.bottom - sit_h
        c:rect(pad, y - px(20), inner, max(1, px(2)), tone.track)
        local t_l = c:label(T("A typical sitting"), fpx(20), pad, y, { bold = true, caps = true, color = tone.muted })
        local t_v = c:text(hoursText(med), fpx(52), { bold = true, color = tone.accent })
        c:put(t_v, pad, y + t_l.h + px(4))
        local t_s = c:text(A.tr(T("of %1 sittings"), A.thousands(n_sit)), fpx(20), { color = tone.muted })
        c:put(t_s, pad, y + t_l.h + px(4) + t_v.h)
        local buckets = { { 0, 900, T("< 15 m") }, { 900, 1800, T("15\xE2\x80\x9330 m") }, { 1800, 3600, T("30\xE2\x80\x9360 m") },
            { 3600, 7200, T("1\xE2\x80\x932 h") }, { 7200, math.huge, T("2 h +") } }
        local counts = { 0, 0, 0, 0, 0 }
        for _, v in ipairs(r.sittings or {}) do
            if v >= 60 then
                for i, bk in ipairs(buckets) do if v >= bk[1] and v < bk[2] then counts[i] = counts[i] + 1 break end end
            end
        end
        local maxc = 0
        for i = 1, 5 do maxc = max(maxc, counts[i]) end
        local hx = pad + max(t_v.w, t_s.w, t_l.w) + px(40)
        local hw = pad + inner - hx
        local t_b = c:text("X", fpx(16), { bold = true })
        local base_y = L.bottom - t_b.h - px(6)
        local slot = hw / 5
        -- each length as a pile of books, one book for every few sittings
        local per = max(1, math.ceil(maxc / 9))
        local bh = max(px(6), floor((base_y - y - px(10)) / 9))
        for i = 1, 5 do
            local cx = hx + floor((i - 0.5) * slot)
            local is_med = med >= buckets[i][1] and med < buckets[i][2]
            local nb = counts[i] > 0 and max(1, floor(counts[i] / per + 0.5)) or 0
            local thick = {}
            for k = 1, nb do thick[k] = bh end
            if nb > 0 then
                pile(c, L, cx, base_y, floor(slot * 0.8), thick, i * 5, is_med and tone.accent or nil)
            else
                c:rect(cx - floor(slot * 0.3), base_y - px(2), floor(slot * 0.6), px(2), tone.track)
            end
            local t_x = c:text(buckets[i][3], fpx(16), { bold = true, color = is_med and tone.accent or tone.muted, max_w = slot })
            c:put(t_x, cx, base_y + px(4), "c")
        end
    end
end

-- Milestones: the year as a line of moments
RECAP_DRAW.milestones = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local y0 = r.year
    local events = {}
    local function add(m, d, prio, text, sub, icon)
        events[#events + 1] = { k = m * 100 + d, m = m, d = d, prio = prio, text = text, sub = sub, icon = icon }
    end
    -- the books: the first, and the 10th, 25th, 50th, 100th
    local fin = {}
    for _, it in ipairs(r.finished or {}) do fin[#fin + 1] = it end
    table.sort(fin, function(a, b) return ((a.month or 0) * 100 + (a.day or 0)) < ((b.month or 0) * 100 + (b.day or 0)) end)
    if fin[1] then add(fin[1].month, fin[1].day or 1, 1, T("First book of the year"), fin[1].title, "\xEF\x80\xAD") end
    for _, n in ipairs({ 10, 25, 50, 75, 100, 150, 200 }) do
        if fin[n] then add(fin[n].month, fin[n].day or 1, n >= 25 and 1 or 2, A.tr(T("Book number %1"), n), fin[n].title, "\xEF\x80\xAD") end
    end
    -- the goal
    local goal = tonumber((D.yearGoalFor(r.year)))
    if goal and goal > 0 and fin[goal] then
        add(fin[goal].month, fin[goal].day or 1, 0, T("Goal reached"), A.plural(goal, "book", "books"), "\xEF\x82\x91")
    end
    -- the pages and the hours, as they added up
    local keys = {}
    for k in pairs(r.days or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    local pages, secs = 0, 0
    local page_marks = { 1000, 5000, 10000, 20000, 30000, 50000 }
    local hour_marks = { 10, 50, 100, 200, 300, 500 }
    local pi, hi = 1, 1
    for _, k in ipairs(keys) do
        local v = r.days[k]
        pages, secs = pages + v.pages, secs + v.secs
        local m, d = tonumber(k:sub(6, 7)), tonumber(k:sub(9, 10))
        while page_marks[pi] and pages >= page_marks[pi] do
            add(m, d, page_marks[pi] >= 10000 and 1 or 2, A.tr(T("%1 pages read"), A.thousands(page_marks[pi])), nil, "\xEF\x80\xAD")
            pi = pi + 1
        end
        while hour_marks[hi] and secs >= hour_marks[hi] * 3600 do
            add(m, d, hour_marks[hi] >= 100 and 1 or 2, A.tr(T("%1 hours of reading"), hour_marks[hi]), nil, "\xEF\x80\x97")
            hi = hi + 1
        end
    end
    -- the streak and the biggest day
    if (r.streak or 0) > 2 and r.streak_end then
        local ey, em, ed = r.streak_end:match("^(%d+)-(%d+)-(%d+)$")
        local t_end = os.time{ year = tonumber(ey), month = tonumber(em), day = tonumber(ed), hour = 12 }
        local sy, sm, sd = tostring(r.streak_start or ""):match("^(%d+)-(%d+)-(%d+)$")
        local st = sy and { year = tonumber(sy), month = tonumber(sm), day = tonumber(sd) }
            or os.date("*t", t_end - (r.streak - 1) * 86400)
        if st.year == y0 then
            add(st.month, st.day, 1, A.tr(T("A %1-day streak begins"), r.streak), A.tr(T("until %1"), shortDate(tonumber(ey), tonumber(em), tonumber(ed))), "\xEF\x81\xAD")
        end
    end
    if r.best_day then
        local _, bm, bd = r.best_day.ymd:match("^(%d+)-(%d+)-(%d+)$")
        add(tonumber(bm), tonumber(bd), 1, T("Your biggest day"), hoursText(r.best_day.secs) .. "  \xC2\xB7  " .. A.plural(r.best_day.pages, "page", "pages"), "\xEF\x81\xB3")
    end
    local top = headline(c, L, T("Milestones"), T("Your year, moment by moment"), L.top)
    -- as many as fit: the smaller ones go first
    local t_a = c:text("X", fpx(24), { bold = true })
    local t_b = c:text("X", fpx(19))
    local row_h = t_a.h + t_b.h + px(10)
    local fit = max(1, floor((L.bottom - top) / row_h))
    table.sort(events, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.k < b.k
    end)
    while #events > fit do table.remove(events) end
    table.sort(events, function(a, b) return a.k < b.k end)
    row_h = min(floor((L.bottom - top) / max(1, #events)), px(130))
    local date_w = px(130)
    local lx = pad + date_w + px(20)
    local dot = px(26)
    if #events > 0 then
        c:rect(lx - max(1, px(2)), top + row_h / 2, max(2, px(4)), (#events - 1) * row_h, tone.track)
    end
    for i, e in ipairs(events) do
        local y = top + (i - 1) * row_h
        local cy = y + row_h / 2
        local t_d = c:text(shortDate(y0, e.m, e.d), fpx(22), { bold = true, color = tone.muted, max_w = date_w })
        c:put(t_d, lx - px(20) - dot / 2, cy, "r", "mid")
        local major = e.prio <= 1
        local look = recapLook()
        local tok = packToken()
        if tok then
            -- the style's own thing: in the accent for the big moments
            drawToken(tok, c, lx, cy, dot * 1.25, major and tone.accent or A.mix(tone.bg, tone.fg, 0.35), tone, false)
        elseif look == "cute" then
            -- hearts: full for the big moments, outlined for the others
            local fill, line = cozyHeart(tone)
            c:heart(lx, cy, dot * 1.2, dot * 1.1, { outer = major and 1 or 0, line = line, fill = fill, track = tone.bg, t = max(1, px(2)) })
        elseif look == "cyber" or look == "academia" then
            -- a diamond: filled, or an outline
            local d2 = floor(dot * 0.62)
            local pts = { lx, cy - d2, lx + d2, cy, lx, cy + d2, lx - d2, cy, lx, cy - d2 }
            if major then
                for k = 0, d2 do c:rect(lx - (d2 - k), cy - k, 2 * (d2 - k) + 1, 1, tone.accent); c:rect(lx - (d2 - k), cy + k, 2 * (d2 - k) + 1, 1, tone.accent) end
            else
                c:rect(lx - d2 + 2, cy - 1, 2 * d2 - 3, 3, tone.bg)
                c:polyline(pts, max(2, px(3)), tone.fg)
            end
        else
            c:disc(lx, cy, dot / 2, major and tone.accent or tone.bg)
            if not major then c:frame(lx - dot / 2, cy - dot / 2, dot, dot, dot / 2, max(2, px(3)), tone.fg, tone.bg) end
        end
        if e.icon and major and not recapLook() and not tok then
            local t_i = c:text(e.icon, max(L.minFont, floor(dot * 0.5)), { symbol = true, color = inkOn(tone.accent, tone) })
            c:put(t_i, lx, cy, "c", "mid")
        end
        local tx = lx + dot / 2 + px(20)
        local tw = pad + inner - tx
        local t1 = c:text(e.text, fpx(24), { bold = true, color = tone.fg, max_w = tw })
        local t2 = e.sub and c:text(e.sub, fpx(19), { color = tone.muted, max_w = tw }) or nil
        local bh = t1.h + (t2 and t2.h or 0)
        c:put(t1, tx, cy - bh / 2)
        if t2 then c:put(t2, tx, cy - bh / 2 + t1.h) end
    end
end

-- Last year: the same figures side by side, with what changed
RECAP_DRAW.compare = function(c, L, r)
    local px, fpx, tone, pad, inner = L.px, L.fpx, L.tone, L.pad, L.inner
    local p = r.prev
    local now = os.date("*t")
    local current = r.year == now.year
    -- last year up to this day, for a year still going
    local cut = current and (now.month * 100 + now.day) or 1232
    local function upto(rr, limit)
        local v = { books = 0, secs = 0, pages = 0, days = 0 }
        for _, it in ipairs(rr.finished or {}) do
            if (it.month or 0) * 100 + (it.day or 0) <= limit then v.books = v.books + 1 end
        end
        for k, d in pairs(rr.days or {}) do
            if tonumber(k:sub(6, 7)) * 100 + tonumber(k:sub(9, 10)) <= limit then
                v.secs, v.pages = v.secs + d.secs, v.pages + d.pages
                if d.secs > 0 or d.pages > 0 then v.days = v.days + 1 end
            end
        end
        return v
    end
    local a, b = upto(r, 1232), upto(p, cut)
    if not current then a = { books = r.books, secs = r.secs, pages = r.pages, days = r.days_read } end
    local ma, mb = median(r.sittings), median(p.sittings)
    local rows = {
        { T("Books"), a.books, b.books, A.thousands },
        { T("Hours"), a.secs / 3600, b.secs / 3600, function(v) return A.thousands(floor(v + 0.5)) end },
        { T("Pages"), a.pages, b.pages, A.thousands },
        { T("Reading days"), a.days, b.days, A.thousands },
    }
    if not current then rows[#rows + 1] = { T("Longest streak"), r.streak or 0, p.streak or 0, function(v) return A.plural(v, "day", "days") end } end
    if ma and mb then rows[#rows + 1] = { T("Typical sitting"), ma, mb, hoursText } end
    local up = a.secs >= b.secs
    local head = up and T("You read more than last year") or T("A quieter year than the last")
    local kick = current and A.tr(T("%1 so far, and %2 by this date"), r.year, p.year) or A.tr(T("%1 and %2"), r.year, p.year)
    local top = headline(c, L, kick, head, L.top)
    -- the key: this year in the accent, last year muted
    local sw = px(18)
    local t_k1 = c:text(tostring(r.year), fpx(20), { bold = true, color = tone.fg })
    local t_k2 = c:text(tostring(p.year), fpx(20), { bold = true, color = tone.muted })
    c:rrect(pad, top + floor((t_k1.h - sw) / 2), sw, sw, L.sq and 0 or sw / 4, tone.accent, tone.bg)
    c:put(t_k1, pad + sw + px(8), top)
    local kx = pad + sw + px(8) + t_k1.w + px(30)
    c:rrect(kx, top + floor((t_k1.h - sw) / 2), sw, sw, L.sq and 0 or sw / 4, A.mix(tone.bg, tone.fg, 0.35), tone.bg)
    c:put(t_k2, kx + sw + px(8), top)
    top = top + t_k1.h + px(26)
    -- the books as two piles, this year's and last year's, side by side
    local maxn = max(a.books, b.books, 1)
    local pile_h = min(px(380), floor((L.bottom - top) * (L.narrow and 0.26 or 0.34)))
    local t_yr = c:text("2000", fpx(22), { bold = true })
    local t_big = c:text("0", fpx(44), { bold = true })
    local base = top + pile_h + t_big.h + px(10)
    local book_t = max(px(4), min(px(30), floor(pile_h / maxn)))
    local per = 1
    if pile_h / maxn < px(6) then per = math.ceil(maxn * px(6) / pile_h); book_t = px(6) end
    local pw = min(px(260), floor(inner * 0.32))
    for k, v in ipairs({ { a.books, r.year, true }, { b.books, p.year, false } }) do
        local cx = pad + floor(inner * (k == 1 and 0.28 or 0.72))
        local nb = v[1] > 0 and max(1, math.ceil(v[1] / per)) or 0
        local thick = {}
        for i = 1, nb do thick[i] = book_t end
        local topy = nb > 0 and pile(c, L, cx, base, pw, thick, k * 31, (not v[3]) and A.mix(tone.bg, tone.fg, 0.35) or nil) or base
        local t_n = c:text(A.thousands(v[1]), fpx(44), { bold = true, color = v[3] and tone.accent or tone.muted })
        c:put(t_n, cx, topy - px(8), "c", "base")
        local t_y = c:text(tostring(v[2]), fpx(22), { bold = true, color = v[3] and tone.fg or tone.muted })
        c:put(t_y, cx, base + px(16), "c")
    end
    c:rrect(pad - px(6), base, inner + px(12), max(4, px(10)), L.sq and 0 or px(3), A.mix(tone.fg, tone.bg, 0.25), tone.bg)
    if per > 1 then
        local t_per = c:text(A.tr(T("each book here is %1 books"), per), fpx(17), { color = tone.muted })
        c:put(t_per, L.w / 2, base + px(16) + t_yr.h, "c")
    end
    top = base + px(16) + t_yr.h + px(30)
    -- (the books' figures are the piles; the table goes on from hours)
    table.remove(rows, 1)
    -- the rest as a table: this year big, last year beside it, the change
    local t_probe = c:text("0", fpx(30), { bold = true })
    local rh = min(px(90), max(t_probe.h + px(12), floor((L.bottom - top) / #rows)))
    for i, row in ipairs(rows) do
        local y = top + (i - 1) * rh
        if y + t_probe.h > L.bottom then break end
        local va, vb, fmt = row[2], row[3], row[4]
        if i > 1 then c:rect(pad, y - px(8), inner, max(1, px(2)), tone.track) end
        local cy = y + floor((rh - px(16)) / 2)
        local t_n = c:text(row[1], fpx(20), { bold = true, caps = true, color = tone.muted, max_w = floor(inner * 0.34) })
        c:put(t_n, pad, cy, "l", "mid")
        local t_a = c:text(fmt(va), fpx(30), { bold = true, color = tone.fg })
        local ax = pad + floor(inner * 0.36)
        c:put(t_a, ax, cy, "l", "mid")
        local t_b = c:text(A.tr(T("vs %1"), fmt(vb)), fpx(20), { color = tone.muted })
        c:put(t_b, ax + t_a.w + px(12), cy, "l", "mid")
        local chip
        if vb > 0 then
            local pct = floor((va - vb) / vb * 100 + 0.5)
            chip = (pct >= 0 and "\xE2\x96\xB2 " or "\xE2\x96\xBC ") .. math.abs(pct) .. "%"
        elseif va > 0 then
            chip = T("new")
        end
        if chip then
            local better = va >= vb
            local t_c = c:text(chip, fpx(22), { bold = true, color = better and inkOn(tone.accent, tone) or tone.fg })
            local cw = t_c.w + px(24)
            local ch = t_c.h + px(8)
            local cx = pad + inner - cw
            if better then c:rrect(cx, cy - ch / 2, cw, ch, L.sq and 0 or ch / 2, tone.accent, tone.bg)
            else c:frame(cx, cy - ch / 2, cw, ch, L.sq and 0 or ch / 2, max(2, px(3)), tone.fg, tone.bg) end
            c:put(t_c, cx + cw / 2, cy, "c", "mid")
        end
    end
end

-- The dots and arrows at the bottom
local function recapNav(c, L, page, n)
    local px, fpx, tone, pad = L.px, L.fpx, L.tone, L.pad
    local h = L.nav_h
    local y = L.h - h
    local cy = y + h / 2
    -- the buttons: wide pills with a drawn chevron; Next filled in the
    -- accent (Cute's pink, a neon panel in Cyber), Back outlined
    local bh = min(px(84), h - px(12))
    local bw = floor(bh * 1.7)
    local look = recapLook()
    local function button(x, dir, on, id, filled)
        local by = floor(cy - bh / 2)
        local accent = tone.accent
        if look == "cute" then accent = (cozyHeart(tone)) end
        local fg
        if not on then
            c:frame(x, by, bw, bh, L.sq and 0 or bh / 2, max(2, px(3)), tone.track, tone.bg)
            fg = tone.track
        elseif look == "cyber" then
            cyberPanel(c, L, x, by, bw, bh, filled and accent or tone.fg)
            fg = filled and accent or tone.fg
        elseif filled then
            c:rrect(x, by, bw, bh, L.sq and 0 or bh / 2, accent, tone.bg)
            fg = inkOn(accent, tone)
        else
            c:frame(x, by, bw, bh, L.sq and 0 or bh / 2, max(3, px(4)), tone.fg, tone.bg)
            fg = tone.fg
        end
        -- the chevron, drawn: two strokes meeting at the point
        local r = floor(bh * 0.2)
        local mx = x + bw / 2 + dir * r * 0.25
        c:polyline({ mx - dir * r * 0.55, cy - r, mx + dir * r * 0.45, cy, mx - dir * r * 0.55, cy + r }, max(3, px(6)), fg)
        if on then c:region(id, x, by, bw, bh, px(14)) end
    end
    button(pad, -1, page > 1, "pg_prev", false)
    button(L.w - pad - bw, 1, page < n, "pg_next", true)
    local d = px(14)
    local pill = px(46)
    local gap = px(12)
    local total = (n - 1) * (d + gap) + pill
    local x = L.w / 2 - total / 2
    for i = 1, n do
        local cute = recapLook() == "cute"
        local tok = packToken()
        local wdt = (i == page) and ((cute or tok) and d * 2 or pill) or d
        if tok and i == page then
            drawToken(tok, c, x + wdt / 2, cy, wdt * 1.1, tone.accent, tone, false)
        elseif cute and i == page then
            local fill, line = cozyHeart(tone)
            c:heart(x + wdt / 2, cy, wdt, wdt * 0.92, { outer = 1, line = line, fill = fill, track = fill, t = max(1, px(2)) })
        else
            c:rrect(x, cy - d / 2, wdt, d, d / 2, (i == page) and tone.fg or tone.track, tone.bg)
        end
        c:region("pg:" .. i, x - gap / 2, cy - bh / 2, wdt + gap, bh)
        x = x + wdt + gap
    end
end

A._recap = { pages = recapPages, draw = RECAP_DRAW, nav = recapNav }

function P.recap.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local narrow = w / h < 0.68
    local s = narrow and min(w / 620, h / 1085) or min(w / 900, h / 1170)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local year, current, base = recapYear(env)
    local r
    -- nothing is gathered until you ask: the first look at a year reads a
    -- lot, so the card waits for a tap on its button (once a session)
    local started = env.sample or A.state.recap_started
    if env.sample then
        r = sampleRecap()
        year, current, base = r.year, true, r.year
    elseif started then
        r = D.recap(env.refresh, year)
    end
    local pad = px(40)
    local inner = w - 2 * pad
    local sq = tone.square

    -- ── header: the kicker, the year in big figures, the arrows ──
    local y0 = px(30)
    local t_kick = c:label(T("Year in review"), fpx(22), pad, y0, { bold = true, caps = true, color = tone.accent })
    local big = fpx(narrow and 72 or 84)
    local t_year = c:text(tostring(year), big, { bold = true, color = tone.fg })
    local year_y = y0 + t_kick.h - floor(big * 0.08)
    c:put(t_year, pad - floor(big * 0.04), year_y)
    -- "so far" beside a year still going
    if current then
        local t_sf = c:text(T("so far"), fpx(24), { bold = true, color = tone.muted })
        c:put(t_sf, pad + t_year.w + px(14), year_y + t_year.base, "l", "base")
    end
    -- the arrows: round buttons, the later one only when there is one
    local bsz = px(64)
    local by = year_y + floor((t_year.h - bsz) / 2)
    local function arrow(x, glyph, on, id)
        local col = on and tone.fg or tone.track
        if sq then c:frame(x, by, bsz, bsz, 0, max(2, px(3)), col, tone.bg)
        else c:frame(x, by, bsz, bsz, bsz / 2, max(2, px(3)), col, tone.bg) end
        local t = c:text(glyph, fpx(30), { bold = true, color = col })
        c:put(t, x + bsz / 2, by + bsz / 2, "c", "mid")
        if on then c:region(id, x, by, bsz, bsz, px(10)) end
    end
    local can_back = year > base - RECAP_BACK
    arrow(w - pad - bsz, "\xE2\x80\xBA", year < base, "next")
    arrow(w - pad - 2 * bsz - px(16), "\xE2\x80\xB9", can_back, "prev")
    local top = year_y + t_year.h + px(10)

    if not started then
        local t1 = c:textbox(A.tr(T("Your %1 in reading is ready to unwrap"), year), fpx(narrow and 34 or 40), inner, 3,
            { bold = true, color = tone.fg, align = "center" })
        local t2 = c:textbox(T("It gathers your whole year when you start, which can take a little while the first time."),
            fpx(22), inner - px(40), 3, { color = tone.muted, align = "center" })
        local t_b = c:text(T("Start my year in review"), fpx(28), { bold = true, color = inkOn(tone.accent, tone) })
        local bw, bh = t_b.w + px(80), t_b.h + px(40)
        local block = t1.h + px(24) + t2.h + px(40) + bh
        local y = top + max(px(20), floor((h - top - block) / 2))
        c:put(t1, pad + floor((inner - t1.w) / 2), y)
        y = y + t1.h + px(24)
        c:put(t2, floor((w - t2.w) / 2), y)
        y = y + t2.h + px(40)
        local bx = floor((w - bw) / 2)
        local look = recapLook()
        if look == "cyber" then cyberPanel(c, { px = px, tone = tone }, bx, y, bw, bh, tone.accent)
        else c:rrect(bx, y, bw, bh, sq and 0 or bh / 2, tone.accent, tone.bg) end
        local ink = look == "cyber" and tone.accent or inkOn(tone.accent, tone)
        t_b = c:text(T("Start my year in review"), fpx(28), { bold = true, color = ink })
        c:put(t_b, w / 2, y + bh / 2, "c", "mid")
        c:region("start", bx, y, bw, bh, px(16))
        return c
    end
    if r == false then
        local t1 = c:text(T("No reading statistics"), fpx(30), { bold = true, color = tone.fg, max_w = inner })
        c:put(t1, w / 2, top + (h - top) / 2 - t1.h, "c")
        local t2 = c:textbox(T("Turn on KOReader's Reading statistics plugin."), fpx(22), inner, 2, { color = tone.muted, align = "center" })
        c:put(t2, (w - t2.w) / 2, top + (h - top) / 2 + px(6))
        return c
    end
    if not r then
        -- the loading screen: what it is reading now, a step of how many, and
        -- a bar that fills as the steps are done
        local t1 = c:text(T("Gathering your year\xE2\x80\xA6"), fpx(narrow and 34 or 40), { bold = true, color = tone.fg, max_w = inner })
        local t3 = c:textbox(T("This takes a few seconds. Your year shows here when it's ready."),
            fpx(22), inner - px(40), 3, { color = tone.muted, align = "center" })
        local block = t1.h + px(26) + t3.h
        local y = top + max(px(20), floor((h - top - block) / 2))
        c:put(t1, w / 2, y, "c")
        y = y + t1.h + px(26)
        c:put(t3, floor((w - t3.w) / 2), y)
        return c
    end
    if r.books == 0 and r.secs == 0 then
        local t1 = c:text(T("Nothing read in ") .. year, fpx(30), { bold = true, color = tone.fg, max_w = inner })
        c:put(t1, w / 2, top + (h - top) / 2 - t1.h, "c")
        local t2 = c:textbox(T("Step back a year with the arrows."), fpx(22), inner, 2, { color = tone.muted, align = "center" })
        if can_back then c:put(t2, (w - t2.w) / 2, top + (h - top) / 2 + px(6)) end
        return c
    end

    -- a thin rule under the header
    c:rect(pad, top, inner, max(1, px(2)), tone.track)
    top = top + px(22)

    -- last year, for the page that compares (read in the background)
    -- (only once you turn past the overview: the overview opens without it)
    local turned = (tonumber(A.state[(env.name or "recap") .. "_page"]) or 1) > 1
    if not env.sample and not r.prev and turned and year > base - RECAP_BACK - 1 then
        local prev = D.recap(env.refresh, year - 1, true)
        if prev then r.prev = prev end
    end
    -- the pages: this overview, then where the time went
    local pages = recapPages(r)
    local pkey = (env.name or "recap") .. "_page"
    local page = A.clamp(floor(tonumber(A.state[pkey]) or 1), 1, #pages)
    local nav_h = #pages > 1 and px(104) or 0
    local L = { px = px, fpx = fpx, tone = tone, pad = pad, inner = inner, w = w, h = h, sq = sq,
        narrow = narrow, top = top, bottom = h - nav_h - px(14), nav_h = nav_h, minFont = minFont() }
    if #pages > 1 then recapNav(c, L, page, #pages) end
    if not env.sample then
        A.state[(env.name or "recap") .. "_r"] = r
        A.state[(env.name or "recap") .. "_pages"] = pages
    end
    if pages[page] ~= "overview" then
        local ok, err = pcall(RECAP_DRAW[pages[page]], c, L, r)
        if not ok then A.log("Year in review page", pages[page], err) end
        return c
    end

    -- ── the big figures ──
    local figs = {
        { v = A.thousands(r.books), l = r.books == 1 and T("book") or T("books"), col = tone.accent },
        { v = A.thousands(floor(r.secs / 3600 + 0.5)), l = T("hours"), col = tone.accent2 },
        { v = A.thousands(r.pages), l = T("pages"), col = tone.fg },
        { v = A.thousands(r.days_read), l = T("reading days"), col = tone.series and tone.series[3] or tone.fg },
    }
    local cols = narrow and 2 or 4
    local fig_rows = ceil(#figs / cols)
    local cw = inner / cols
    local fig_size = fpx(narrow and 54 or 56)
    local stripe = max(3, px(8))
    local t_probe = c:text("0", fig_size, { bold = true })
    local t_lprobe = c:text("x", fpx(21), { bold = true })
    local row_h = t_probe.h + t_lprobe.h + px(12)
    for i, f in ipairs(figs) do
        local col_i, row_i = (i - 1) % cols, floor((i - 1) / cols)
        local x = pad + col_i * cw
        local y = top + row_i * (row_h + px(10))
        local room = cw - stripe - px(22)
        local t_v = c:text(f.v, fig_size, { bold = true, color = tone.fg })
        if t_v.w > room then t_v = c:text(f.v, max(minFont(), floor(fig_size * room / t_v.w)), { bold = true, color = tone.fg }) end
        local t_l = c:text(f.l, fpx(21), { bold = true, color = tone.muted, max_w = room })
        c:rrect(x, y + round(t_v.h * 0.16), stripe, t_v.h + t_l.h - round(t_v.h * 0.3), sq and 0 or stripe / 2, f.col, tone.bg)
        c:put(t_v, x + stripe + px(16), y)
        c:put(t_l, x + stripe + px(16), y + t_v.h - round(t_v.h * 0.1))
        if i == 1 then c:region("books", x, y, cw, row_h) end
    end
    top = top + fig_rows * row_h + (fig_rows - 1) * px(10) + px(22)

    -- ── what fits below: covers, the months, the standouts, the quote ──
    local bottom = h - px(30) - nav_h
    local facts = recapFacts(r)
    local tcols = narrow and 2 or 3
    local gap = px(22)
    -- a tile's height from its own text: the word, the figure, the line under
    local t_a = c:text("X", fpx(narrow and 16 or 17), { bold = true, caps = true })
    local t_b = c:text("X", fpx(28), { bold = true })
    local t_c = c:text("X", fpx(20))
    local tile_h = px(12) + t_a.h + px(4) + t_b.h + t_c.h + px(6) + px(14)
    local max_rows = ceil(#facts / tcols)
    -- each section: the least it can be drawn in, and what it would like
    local t_sec = c:text("X", fpx(20), { bold = true, caps = true })
    local t_mn = c:text("M", fpx(19), { bold = true })
    local MIN = { covers = t_sec.h + px(10) + px(96), months = t_sec.h + px(14) + t_mn.h + px(8) + px(115), quote = px(150) }
    local PREF = { covers = t_sec.h + px(10) + px(190), months = t_sec.h + px(14) + t_mn.h + px(8) + px(160), quote = px(170) }
    local want = { covers = 0, months = 0, quote = 0 }
    local rows = 0
    local function used()
        local t = rows * tile_h
        for _, k in ipairs({ "covers", "months", "quote" }) do if want[k] > 0 then t = t + want[k] + gap end end
        return t
    end
    local avail = bottom - top
    -- most wanted first; each goes in only if it still fits at its smallest
    local order = { "row", "row", "months", "covers", "quote", "row", "row", "row", "row" }
    for _, k in ipairs(order) do
        if k == "row" then
            if rows < max_rows then
                rows = rows + 1
                if used() > avail then rows = rows - 1 end
            end
        elseif (k ~= "covers" or (#(r.finished or {}) > 0 and #pages == 1)) and (k ~= "quote" or r.quote) then
            want[k] = MIN[k]
            if used() > avail then want[k] = 0 end
        end
    end
    -- room to spare: the covers and the months grow towards their best size
    for _, k in ipairs({ "covers", "quote", "months" }) do
        if want[k] > 0 then
            want[k] = want[k] + max(0, min(PREF[k] - MIN[k], avail - used()))
        end
    end
    local sections = rows > 0 and 1 or 0
    for _, k in ipairs({ "covers", "months", "quote" }) do if want[k] > 0 then sections = sections + 1 end end
    local between = sections > 1 and min(px(40), floor(max(0, avail - used()) / sections)) or 0

    -- covers: every book finished, in the order finished, overlapping like a
    -- hand of cards when there are many
    if want.covers > 0 then
        local list = r.finished
        local ch = want.covers - px(34)
        local cwid = round(ch * 2 / 3)
        local n = #list
        local t_lbl = c:label(T("Every book finished"), fpx(20), pad, top, { bold = true, caps = true, color = tone.muted })
        local cy = top + t_lbl.h + px(10)
        local step = cwid + px(12)
        local fit = n
        if n * step - px(12) > inner then
            step = max(floor(cwid * 0.28), floor((inner - cwid) / max(1, n - 1)))
            fit = min(n, floor((inner - cwid) / step) + 1)
        end
        local shown_more = n - fit
        local order = {}
        for i = 1, n do order[i] = list[i] end
        table.sort(order, function(a, b)
            local ka, kb = (a.month or 0) * 100 + (a.day or 0), (b.month or 0) * 100 + (b.day or 0)
            if ka ~= kb then return ka < kb end
            return (a.title or "") < (b.title or "")
        end)
        local files = {}
        local last_fit = fit
        if shown_more > 0 then last_fit = fit - 1 end
        for i = 1, last_fit do
            local b = order[i]
            local x = pad + (i - 1) * step
            c:cover(b.fp, x, cy, cwid, ch, { title = b.title, edge = tone.fg, border = max(1, px(2)) })
            files[i] = b.fp
            c:region("cover:" .. i, x, cy, (i == last_fit) and cwid or step, ch)
        end
        if shown_more > 0 then
            -- the rest as a count where the last cover would be
            local x = pad + (last_fit) * step
            c:rrect(x, cy, cwid, ch, sq and 0 or px(10), tone.soft or tone.track)
            local t_n = c:text("+" .. (shown_more + 1), fpx(40), { bold = true, color = tone.fg })
            c:put(t_n, x + cwid / 2, cy + ch / 2, "c", "mid")
            c:region("books", x, cy, cwid, ch)
        end
        if not env.sample then A.state[(env.name or "recap") .. "_files"] = files end
        top = top + want.covers + gap + between
    end

    -- the months: a bar of hours each, the best in the accent, the quietest
    -- in the second one, the names under them
    if want.months > 0 then
        local t_lbl = c:label(T("Hours each month"), fpx(20), pad, top, { bold = true, caps = true, color = tone.muted })
        local area_y = top + t_lbl.h + px(14)
        local t_m = c:text("M", fpx(19), { bold = true })
        local area_h = want.months - t_lbl.h - px(14) - t_m.h - px(8)
        local maxv = 0
        for m = 1, 12 do maxv = max(maxv, r.months[m].secs) end
        local slot = inner / 12
        local bw = floor(slot * 0.62)
        local base_y = area_y + area_h
        c:rect(pad, base_y, inner, max(1, px(2)), tone.track)
        local short = true
        for m = 1, 12 do
            if c:text(shortMonth(m), fpx(19), { bold = true }).w > slot * 0.95 then short = false break end
        end
        for m = 1, 12 do
            local mo = r.months[m]
            local x = pad + floor((m - 1) * slot + (slot - bw) / 2)
            local col = tone.track
            if m == r.top_month then col = tone.accent
            elseif m == r.low_month then col = tone.accent2
            elseif mo.secs > 0 then col = A.mix(tone.bg, tone.fg, tone.dark and 0.55 or 0.45) end
            local bh = maxv > 0 and floor((area_h - t_m.h - px(6)) * mo.secs / maxv + 0.5) or 0
            if m <= (r.months_gone or 12) then
                bh = max(px(4), bh)
                local extra = recapBar(c, x, base_y - bh, bw, bh, sq and 0 or min(px(8), floor(bw / 3)), col, tone,
                    { current = m == r.top_month, best = m == r.top_month, i = m, px = px })
                bh = bh + (extra or 0)
            end
            if m == r.top_month then
                local t_v = c:text(hoursText(mo.secs), fpx(19), { bold = true, color = tone.accent })
                c:put(t_v, A.clamp(x + bw / 2, pad + t_v.w / 2, pad + inner - t_v.w / 2), base_y - bh - px(6), "c", "base")
            end
            local t_ml = c:text(short and shortMonth(m) or monthLetter(m), fpx(19),
                { bold = true, color = (m == r.top_month or m == r.low_month) and tone.fg or tone.label or tone.muted })
            c:put(t_ml, x + bw / 2, base_y + px(8), "c")
            c:region("month:" .. m, pad + floor((m - 1) * slot), area_y, floor(slot), area_h + t_m.h + px(8))
        end
        top = top + want.months + gap + between
    end

    -- the standouts: a tile each, an icon, a word, the figure
    if rows > 0 then
        local twid = (inner - (tcols - 1) * px(14)) / tcols
        for i = 1, min(#facts, rows * tcols) do
            local f = facts[i]
            local ci, ri = (i - 1) % tcols, floor((i - 1) / tcols)
            local x = pad + round(ci * (twid + px(14)))
            local y = top + ri * tile_h
            local th = tile_h - px(14)
            if recapLook() == "cyber" then
                cyberPanel(c, L, x, y, floor(twid), th, rankColours(tone)[(i - 1) % 3 + 1])
            else
                c:rrect(x, y, floor(twid), th, sq and 0 or px(18), tone.soft or tone.track)
            end
            local ix = x + px(18)
            local t_icon = c:text(f.icon, fpx(24), { symbol = true, color = tone.accent })
            local t_lab = c:text(f.label, fpx(narrow and 16 or 17), { bold = true, caps = true, color = tone.muted, max_w = twid - px(36) - t_icon.w - px(10) })
            local iy = y + px(12)
            c:put(t_icon, ix, iy + t_lab.h / 2, "l", "mid")
            c:put(t_lab, ix + t_icon.w + px(10), iy)
            local room = twid - px(36)
            local t_val = c:text(f.value, fpx(28), { bold = true, color = tone.fg, max_w = room })
            local vy = iy + t_lab.h + px(4)
            c:put(t_val, ix, vy)
            if f.sub then
                local t_sub = c:text(f.sub, fpx(20), { color = tone.muted, max_w = room })
                if vy + t_val.h + t_sub.h <= y + th - px(4) then c:put(t_sub, ix, vy + t_val.h - px(2)) end
            end
            if f.region then c:region(f.region, x, y, floor(twid), th) end
        end
        top = top + rows * tile_h + between
    end

    -- a line of their own from the year, to close on
    if want.quote > 0 and r.quote then
        local qh = want.quote
        local bar = max(3, px(6))
        c:rrect(pad, top + px(6), bar, qh - px(30), sq and 0 or bar / 2, tone.accent, tone.bg)
        local t_mark = c:text("\xE2\x80\x9C", fpx(64), { serif = true, bold = true, color = tone.accent })
        local qx = pad + bar + px(22)
        local qw = inner - bar - px(22)
        local src = r.quote.fp and D.info(r.quote.fp)
        local title = (src and src.title) or r.quote.title
        local t_src = title and c:text("\xE2\x80\x94 " .. title, fpx(20), { bold = true, color = tone.muted, max_w = qw }) or nil
        local qsize = fpx(26)
        local line_h = c:text("Xg", qsize, { serif = true, italic = true }).h
        local lines = max(1, floor((qh - px(24) - (t_src and t_src.h + px(6) or 0)) / line_h))
        local t_q = c:textbox(r.quote.text, qsize, qw - px(30), min(4, lines), { serif = true, italic = true, color = tone.fg })
        local qy = top + floor((qh - px(24) - t_q.h - (t_src and t_src.h + px(6) or 0)) / 2)
        c:put(t_mark, qx - px(4), qy - floor(t_mark.h * 0.42))
        c:put(t_q, qx + px(30), qy)
        if t_src then c:put(t_src, qx + px(30), qy + t_q.h + px(6)) end
        c:region("quote", pad, top, inner, qh)
        if not env.sample then A.state[(env.name or "recap") .. "_quote"] = r.quote end
    end
    if not env.sample then A.state[(env.name or "recap") .. "_r"] = r end
    return c
end

function P.recap.tap(env, region)
    if not region then return end
    local name = env.name or "recap"
    local key = name .. "_yoff"
    if region == "start" then
        A.state.recap_started = true
        A.note("Year in review: started")
        A.epoch = (A.epoch or 0) + 1
        return
    end
    -- turning the pages
    local pages = A.state[name .. "_pages"] or { "overview" }
    local pkey = name .. "_page"
    local cur = A.clamp(floor(tonumber(A.state[pkey]) or 1), 1, #pages)
    local to = region == "pg_prev" and cur - 1 or (region == "pg_next" and cur + 1 or tonumber(region:match("^pg:(%d+)$")))
    if to then
        A.state[pkey] = A.clamp(to, 1, #pages)
        A.epoch = (A.epoch or 0) + 1
        return
    end
    do
        local rr = A.state[name .. "_r"]
        local si = tonumber(region:match("^sbook:(%d+)$"))
        local li = tonumber(region:match("^lbook:(%d+)$"))
        local fp
        if si and rr and rr.series_files then fp = rr.series_files[si] end
        if li and rr and rr.more and rr.more.books[li] then fp = rr.more.books[li].fp end
        local hi = tonumber(region:match("^hbook:(%d+)$"))
        if hi and rr and rr.hl_files then fp = rr.hl_files[hi] end
        local sp = tonumber(region:match("^spine:(%d+)$"))
        if sp and rr and rr.shelf_files then return A.recapBook(env, rr, rr.shelf_files, sp) end
        local ri = tonumber(region:match("^rbook:(%d+)$"))
        if ri and rr and rr.race and rr.race[ri] then fp = rr.race[ri].b.fp end
        local pg_g, pg_i = region:match("^pbook:(%d+):(%d+)$")
        if pg_g and rr and rr.pace_groups then
            local g = rr.pace_groups[tonumber(pg_g)]
            local e = g and g.list[tonumber(pg_i)]
            fp = e and e.b.fp
        end
        if fp then return D.openBook(env.ctx, fp) end
    end
    if region == "prev" or region == "next" then
        local off = floor(tonumber(A.state[key]) or 0) + (region == "prev" and -1 or 1)
        A.state[key] = A.clamp(off, -RECAP_BACK, 0)
        A.epoch = (A.epoch or 0) + 1
        return
    end
    local r = A.state[name .. "_r"]
    local m = tonumber(region:match("^month:(%d+)$"))
    if m and r then return A.listFinished(env, r.year, m) end
    if region == "books" and r then
        local S = A.S
        return S.open(env.ctx, T("Finished in ") .. r.year, function(api)
            local rows = {}
            local list = {}
            for _, it in ipairs(r.finished or {}) do list[#list + 1] = it end
            table.sort(list, function(a, b) return (a.month * 100 + (a.day or 0)) < (b.month * 100 + (b.day or 0)) end)
            for _, it in ipairs(list) do
                local when = A.date("%b %d", os.time{ year = r.year, month = it.month, day = it.day or 1, hour = 12 })
                rows[#rows + 1] = { { text = (it.title or "?") .. "  \xC2\xB7  " .. when, callback = function()
                    api.close()
                    if not D.isGone(it.fp) then D.openBook(env.ctx, it.fp) end
                end } }
            end
            return rows
        end)
    end
    local i = tonumber(region:match("^cover:(%d+)$"))
    local fp
    local rr2 = A.state[name .. "_r"]
    if i and rr2 and rr2.cover_list then
        return A.recapBook(env, rr2, rr2.cover_list, i)
    end
    if i then
        local files = (rr2 and rr2.cover_files) or A.state[name .. "_files"]
        fp = files and files[i]
    elseif r and region == "book:quick" and r.quickest then fp = r.quickest.item.fp
    elseif r and region == "book:slow" and r.slowest then fp = r.slowest.item.fp
    elseif r and region == "book:first" and r.first_book then fp = r.first_book.fp
    elseif r and region == "book:last" and r.last_book then fp = r.last_book.fp
    elseif region == "quote" then
        local q = A.state[name .. "_quote"]
        if q and q.fp then return D.openQuote(env.ctx, q.fp, q.text) end
    end
    if fp and not D.isGone(fp) then D.openBook(env.ctx, fp) end
end

-- A finished book of the recap tapped: its card (as on the cover calendar)
-- with its year in figures, and buttons to take it out of the recap or to
-- delete its reading statistics. list = the books in order, i = the one.
function A.recapBook(env, r, list, i)
    local view = A.dayView and A.dayView()
    local stats = {}
    for _, b in ipairs((r.more or {}).all or {}) do
        stats[D.recapKey(b) or ""] = b
        if b.title then stats["t:" .. b.title:lower()] = stats["t:" .. b.title:lower()] or b end
    end
    local function statOf(e)
        return stats[D.recapKey(e) or ""] or (e.title and stats["t:" .. e.title:lower()]) or {}
    end
    local entries = {}
    for k, it in ipairs(list) do
        local b = statOf(it)
        entries[k] = { fp = (it.fp and not D.isGone(it.fp)) and it.fp or nil, title = it.title, author = it.author,
            md5 = it.md5 or b.md5, year = it.year, month = it.month, day = it.day, secs = b.secs or 0, pages = b.pages or 0,
            first = b.first, last = b.last }
    end
    local function refreshCard()
        A.epoch = (A.epoch or 0) + 1
        D.gen = (D.gen or 0) + 1
        if env.refresh then pcall(env.refresh) end
    end
    local opts = {
        i = i,
        header = A.tr(T("Finished in %1"), r.year),
        cells = function(e)
            local cells = {
                { hoursText(e.secs or 0), A.tr(T("Read in %1"), r.year) },
                { A.thousands(e.pages or 0), T("Pages read") },
            }
            if e.month then cells[#cells + 1] = { shortDate(r.year, e.month, e.day or 1), T("Finished") } end
            if e.first and e.first > 0 and e.month then
                local done = os.time{ year = r.year, month = e.month, day = e.day or 1, hour = 12 }
                local days = max(1, math.floor((done - e.first) / 86400 + 0.5) + 1)
                cells[#cells + 1] = { spanText(days), T("To finish") }
            end
            return cells
        end,
        actions = {
            { T("Hide from the recap"), function(e, v)
                D.recapHide(e, true)
                v:close()
                refreshCard()
            end },
            { T("Delete its statistics"), function(e, v)
                local UIManager = require("ui/uimanager")
                local ConfirmBox = require("ui/widget/confirmbox")
                UIManager:show(ConfirmBox:new{
                    -- (over the book's card, which stays on top of others)
                    modal = true,
                    text = A.tr(T("Delete all the reading statistics of \xE2\x80\x9C%1\xE2\x80\x9D?\n\nIts time and pages go from every card, as with KOReader's Reset statistics per book. This can't be undone."), e.title or "?"),
                    ok_text = T("Delete"),
                    ok_callback = function()
                        local ok, err = pcall(D.deleteBookStats, e.md5, e.title)
                        if not ok then A.log("Year in review: could not delete statistics", err) end
                        v:close()
                        refreshCard()
                    end,
                })
            end, danger = true },
        },
    }
    if view and pcall(view, env.ctx, "", entries, opts) then return end
    -- (no card: open the book)
    local e = entries[i]
    if e and e.fp then D.openBook(env.ctx, e.fp) end
end

function P.recap.keep(region)
    return region == "prev" or region == "next" or region == "pg_prev" or region == "pg_next" or region == "start"
        or (type(region) == "string" and region:match("^pg:") ~= nil)
end
end)()

-- ════════════════════════════════════════════════════════════════════════════
-- Log reading: reading done away from KOReader (a paper book, another app),
-- logged as a session or a book; it then counts on every card
-- ════════════════════════════════════════════════════════════════════════════
P.logreading = {
    does = T("logs a session or adds a book"),
    title = T("Log reading"), tone = "paper", ratio = 0.5, ratio_narrow = 0.7,
    summary = T("Log reading done on paper or in another app, as a session or a book; it counts on every card. Works offline."),
}
P.logreading.weight = function() return 0.3 end

function P.logreading.state()
    local today = os.date("%Y-%m-%d")
    local secs, pages, last = 0, 0, nil
    for _, x in ipairs(D.sessions()) do
        if x.day == today then
            secs = secs + (tonumber(x.secs) or 0)
            pages = pages + (tonumber(x.pages) or 0)
        end
        -- (the same day and minute: the one logged after)
        if not last or ((x.day or "") .. (x.at or "")) >= ((last.day or "") .. (last.at or "")) then last = x end
    end
    return { secs = secs, pages = pages, last = last }
end

function P.logreading.build(env)
    local w, h, tone = env.w, env.h, env.tone
    local s = min(w / 546, h / 273)
    local px, fpx = scaler(s, env.ts)
    local c = card(env, s)
    local st
    if env.sample then
        st = { secs = 45 * 60, pages = 32, last = { book = { title = "Piranesi" }, secs = 45 * 60, pages = 32, day = os.date("%Y-%m-%d") } }
    else
        st = P.logreading.state()
    end
    local pad = px(28)
    local t_head = c:label(T("Log reading"), fpx(22), pad, px(22), { bold = true, caps = true, color = tone.accent, max_w = w - 2 * pad })
    -- what's logged: today's, or the last session
    local line, sub
    if st.secs > 0 or st.pages > 0 then
        line = A.tr(T("Today: %1"), table.concat((function()
            local b = {}
            if st.secs > 0 then b[#b + 1] = hoursText(st.secs) end
            if st.pages > 0 then b[#b + 1] = (st.pages == 1 and A.plural(1, "page", "pages") or A.tr(T("%1 pages"), A.thousands(st.pages))) end
            return b
        end)(), "  \xC2\xB7  "))
        sub = st.last and st.last.book and st.last.book.title or nil
    elseif st.last then
        local y, m, d = tostring(st.last.day or ""):match("^(%d+)-(%d+)-(%d+)$")
        line = (st.last.book and st.last.book.title) or "?"
        local b = {}
        if y then
            local lt = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }
            local yest = os.date("%Y-%m-%d", os.time() - 86400)
            b[#b + 1] = (st.last.day == yest) and T("Yesterday") or (A.date("%b", lt) .. " " .. tonumber(d))
        end
        if (tonumber(st.last.secs) or 0) > 0 then b[#b + 1] = hoursText(st.last.secs) end
        if (tonumber(st.last.pages) or 0) > 0 then b[#b + 1] = A.plural(tonumber(st.last.pages) or 0, "page", "pages") end
        sub = T("Logged") .. "  \xC2\xB7  " .. table.concat(b, "  \xC2\xB7  ")
    else
        line = T("Read away from KOReader?")
        sub = T("Log it here: it counts on every card.")
    end
    local pill_h = fpx(50)
    local pill_y = h - px(24) - pill_h
    local top = px(22) + t_head.h + px(6)
    local room = pill_y - px(12) - top
    local t_line = c:text(line, fpx(27), { bold = true, color = tone.fg, max_w = w - 2 * pad })
    local t_sub = sub and c:text(sub, fpx(20), { color = tone.muted, max_w = w - 2 * pad }) or nil
    -- (a short card: the line alone)
    if t_sub and t_line.h + px(4) + t_sub.h > room then t_sub = nil end
    local block = t_line.h + (t_sub and (t_sub.h + px(4)) or 0)
    local ty = top + max(0, floor((room - block) / 2))
    c:put(t_line, pad, ty)
    if t_sub then c:put(t_sub, pad, ty + t_line.h + px(4)) end
    if st.last and not env.sample then c:region("last", pad, ty, w - 2 * pad, block, px(6)) end
    -- the two buttons
    local gap = px(16)
    local bw = floor((w - 2 * pad - gap) / 2)
    for i, it in ipairs({ { "session", "+ " .. T("Session") }, { "book", "+ " .. T("Book") } }) do
        local x = pad + (i - 1) * (bw + gap)
        c:rrect(x, pill_y, bw, pill_h, pill_h / 2, tone.btn)
        c:label(it[2], fpx(24), x + bw / 2, pill_y + pill_h / 2,
            { bold = true, color = tone.btn_fg, anchor = "c", valign = "mid", max_w = bw - px(20) })
        c:region(it[1], x, pill_y, bw, pill_h, px(8))
    end
    return c
end

function P.logreading.tap(env, region)
    local S = A.S
    if region == "book" then return S.addBook(env.ctx) end
    if region == "last" then
        local st = P.logreading.state()
        if st.last then return S.sessionForm(env.ctx, st.last.book or {}, st.last) end
    end
    return S.logSession(env.ctx)
end

-- for ornaments.lua
A.panelEmpty = emptyState
A.panelCard, A.minFont, A.cozyHeart, A.statsFor, A.yearFor = card, minFont, cozyHeart, statsFor, yearFor

return P
