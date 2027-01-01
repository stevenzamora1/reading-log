--[[
dayview.lua — a day of the calendar, tapped.

A card over the screen with the day's date and one book read that day: its
cover, title, author and status, and what the day did (time read, pages, how
far through the book it got). With more than one book, arrows (or a swipe)
go through them. Tap the book to open it; tap the X, outside the card, or
Back to close it. Read the first time a day is tapped (see A.dayView in
init.lua).
]]

local A = ...
local T = A._
local D = A.D

local floor, max, min = math.floor, math.max, math.min

local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange = require("ui/gesturerange")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local Device = require("device")
local Screen = Device.screen

local STATUS = { reading = T("Reading"), finished = T("Finished"), on_hold = T("On hold") }

local View = InputContainer:extend{
    name = "readinglog_day",
    modal = true,
    -- (covers: dithered, and a flashing refresh going in, turning and
    -- closing; a plain one left the calendar ghosted under it, worst on a
    -- colour screen)
    dithered = true,
    ctx = nil,
    key = nil, -- "YYYY-MM-DD"
    list = nil,
    i = 1,     -- the book shown
    -- (for other uses, such as a book of the Year in review: a heading in
    -- place of the date, the figures for a book, and buttons under them,
    -- { label, function(entry, view) })
    header = nil,
    cells = nil,
    actions = nil,
    -- on_log: + Log a session at the foot of the card (that day's)
    on_log = nil,
    -- Show all: every book as a cover grid, a page at a time (gpage)
    grid = false,
    gpage = nil,
}

-- An arrow, < (dir -1) or > (dir 1), centred on cx, cy.
local function chevron(c, cx, cy, r, dir, lw, col)
    c:polyline({ cx - dir * r * 0.5, cy - r, cx + dir * r * 0.5, cy, cx - dir * r * 0.5, cy + r }, lw, col)
end

-- The card, w wide, showing book self.i; returns the canvas. Every book is
-- drawn at the same height, so the card doesn't jump when turning.
local function draw(self, w)
    local s = w / 900
    local function px(v) return max(1, floor(v * s + 0.5)) end
    local tone = A.tone("ink")
    local list = self.list or {}
    local n = #list
    local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
    local rule = A.mix(tone.fg, tone.bg, 0.8)
    local pad = px(34)
    local head_h = px(96)
    local cov_w = floor(w * 0.26)
    local cov_h = floor(cov_w * 1.5)
    local info_h = px(230)
    local stats_h = px(130)
    local pager_h = n > 1 and px(100) or 0
    local acts = self.actions or {}
    local act_h = #acts > 0 and px(110) or 0
    local log_h = self.on_log and px(116) or 0
    -- with more than one book: Show all / Show one at a time, under the heading
    local tog_h = n > 1 and px(84) or 0
    local h
    if n == 0 then
        h = head_h + px(140) + log_h
    else
        h = head_h + tog_h + pad + cov_h + px(24) + info_h + stats_h + pager_h + act_h + log_h + px(16)
    end
    local c = A.canvas{ w = w, h = h, tone = tone, radius = px(28), border_w = max(2, px(3)) }

    -- the date, and the X
    local heading = self.header
    if not heading then
        local y, m, d = self.key:match("^(%d+)-(%d+)-(%d+)$")
        local when = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }
        heading = A.date("%A", when) .. " " .. tonumber(d) .. " " .. A.date("%B", when)
    end
    c:label(heading, px(34), w / 2, head_h / 2,
        { bold = true, anchor = "c", valign = "mid", max_w = w - 2 * px(110) })
    local xr = px(20)
    local xc, yc = w - pad - xr, head_h / 2
    local lw = max(2, px(4))
    c:polyline({ xc - xr, yc - xr, xc + xr, yc + xr }, lw, tone.fg)
    c:polyline({ xc - xr, yc + xr, xc + xr, yc - xr }, lw, tone.fg)
    c:region("close", xc - xr * 2.5, 0, xr * 5, head_h)
    c:rect(pad, head_h - 1, w - 2 * pad, max(1, px(2)), rule)

    -- + Log a session, at the foot
    local function logButton()
        if not self.on_log then return end
        local bh = px(76)
        local by = h - log_h + floor((log_h - bh) / 2) - (n > 0 and px(8) or px(4))
        c:frame(pad, by, w - 2 * pad, bh, bh / 2, max(2, px(3)), tone.fg, tone.fg)
        c:label("+ " .. T("Log a session"), px(28), w / 2, by + bh / 2,
            { bold = true, anchor = "c", valign = "mid", color = tone.bg, max_w = w - 2 * pad - px(30) })
        c:region("log", pad, by, w - 2 * pad, bh)
    end
    if n == 0 then
        c:label(T("Nothing read that day"), px(28), w / 2, head_h + px(70), { anchor = "c", valign = "mid", color = muted })
        logButton()
        return c
    end

    if n > 1 then
        local bh = px(60)
        local label = self.grid and T("Show one at a time") or A.tr(T("Show all %1 books"), n)
        local t = c:text(label, px(24), { bold = true, max_w = w - 2 * pad - px(40) })
        local bw = t.w + px(56)
        local bx, by = floor((w - bw) / 2), head_h + floor((tog_h - bh) / 2)
        c:frame(bx, by, bw, bh, bh / 2, max(2, px(3)), tone.fg, self.grid and tone.fg or tone.bg)
        c:label(label, px(24), w / 2, by + bh / 2, { bold = true, anchor = "c", valign = "mid",
            color = self.grid and tone.bg or tone.fg, max_w = w - 2 * pad - px(40) })
        c:region("toggle", pad, head_h, w - 2 * pad, tog_h)
        head_h = head_h + tog_h
        c:rect(pad, head_h - 1, w - 2 * pad, max(1, px(2)), rule)
    end

    if self.grid then
        -- the covers, four across; as many rows as the single view's height holds
        local top = head_h + pad
        local bottom = h - log_h - px(16) - px(100) -- room for ‹ 1 of 2 ›
        local cols = 5
        local g = px(20)
        local gw = floor((w - 2 * pad - (cols - 1) * g) / cols)
        local gh = floor(gw * 1.5)
        local cap = px(40)
        local rows = max(1, floor((bottom - top + g) / (gh + cap + g)))
        local per = rows * cols
        local pages = math.ceil(n / per)
        self.gpage = A.clamp(self.gpage or math.ceil(self.i / per), 1, pages)
        self._gpages = pages
        local first = (self.gpage - 1) * per
        for k = 1, per do
            local idx = first + k
            local b = list[idx]
            if not b then break end
            local col, row = (k - 1) % cols, floor((k - 1) / cols)
            local x = pad + col * (gw + g)
            local y = top + row * (gh + cap + g)
            -- (the book being shown: a frame round it, under the cover)
            if idx == self.i then c:frame(x - px(8), y - px(8), gw + px(16), gh + px(16), px(10), max(2, px(4)), tone.fg, tone.fg) end
            c:cover(b.fp, x, y, gw, gh, { title = b.title, edge = tone.border or tone.bg })
            c:label(b.title or "", px(20), x + gw / 2, y + gh + px(8), { anchor = "c", color = muted, max_w = gw })
            c:region("pick:" .. idx, x, y, gw, gh + cap)
        end
        local py = h - log_h - px(16) - px(100)
        if pages > 1 then
            c:rect(pad, py, w - 2 * pad, max(1, px(2)), rule)
            local mid = py + px(50)
            c:label(A.tr("%1 of %2", self.gpage, pages), px(28), w / 2, mid, { bold = true, anchor = "c", valign = "mid" })
            local bw, bh = px(120), px(64)
            for _, b in ipairs({ { "gprev", pad, -1, self.gpage > 1 }, { "gnext", w - pad - bw, 1, self.gpage < pages } }) do
                local col = b[4] and tone.fg or A.mix(tone.fg, tone.bg, 0.7)
                c:frame(b[2], mid - bh / 2, bw, bh, bh / 2, max(1, px(2)), col, tone.bg)
                chevron(c, b[2] + bw / 2, mid, px(16), b[3], max(2, px(5)), col)
                c:region(b[1], b[2] - px(10), py, bw + px(20), px(100))
            end
        end
        logButton()
        return c
    end

    local e = list[self.i]
    -- the cover, in the middle (dressed by a downloaded style, as on Continue reading)
    local cy0 = head_h + pad
    local cx0 = floor((w - cov_w) / 2)
    c:cover(e.fp, cx0, cy0, cov_w, cov_h, { title = e.title, edge = tone.border or tone.bg })
    if A.packHas and A.packHas("bookCover") then
        A.packCall("bookCover", c, cx0, cy0, cov_w, cov_h, tone, { pct = e.pct or 0 })
    end
    -- title, author, status
    local iy = cy0 + cov_h + px(24)
    local tw = w - 2 * pad - px(40)
    local t_title = c:textbox(e.title or "", px(38), tw, 2, { bold = true, align = "center" })
    local t_author = e.author and e.author ~= "" and c:text(e.author, px(28), { color = muted, max_w = tw }) or nil
    local _, status = D.progress(e.fp)
    local st = status and STATUS[status] or nil
    local t_st = st and c:text(st, px(24), { max_w = tw - px(40) }) or nil
    local gap = px(10)
    local block = t_title.h + (t_author and (gap + t_author.h) or 0) + (t_st and (gap * 1.8 + t_st.h + px(16)) or 0)
    local ty = iy + max(0, (info_h - block) / 2)
    c:put(t_title, w / 2 - t_title.w / 2, ty)
    ty = ty + t_title.h
    if t_author then
        ty = ty + gap
        c:put(t_author, w / 2, ty, "c")
        ty = ty + t_author.h
    end
    if t_st then
        ty = ty + gap * 1.8
        local pw, ph = t_st.w + px(36), t_st.h + px(16)
        c:frame(w / 2 - pw / 2, ty, pw, ph, ph * 0.35, max(1, px(2)), tone.fg, tone.bg)
        c:put(t_st, w / 2, ty + ph / 2, "c", "mid")
    end
    c:region("book", pad, cy0, w - 2 * pad, cov_h + px(24) + info_h)

    -- what the day did
    local sy = iy + info_h
    c:rect(pad, sy, w - 2 * pad, max(1, px(2)), rule)
    local cells
    if self.cells then
        cells = self.cells(e)
    else
        cells = {
            { A.fmtMinutes((e.secs or 0) / 60), T("Time read") },
            { A.thousands(e.pages or 0), T("Pages read") },
        }
        if e.pct then cells[#cells + 1] = { floor(e.pct * 100 + 0.5) .. "%", T("of the book") } end
    end
    local cw = (w - 2 * pad) / #cells
    for k, cell in ipairs(cells) do
        local ccx = pad + cw * (k - 0.5)
        local t_v = c:text(cell[1], px(42), { bold = true, max_w = cw - px(16) })
        local t_l = c:text(cell[2], px(24), { color = muted, max_w = cw - px(16) })
        local vy = sy + (stats_h - t_v.h - px(6) - t_l.h) / 2
        c:put(t_v, ccx, vy, "c")
        c:put(t_l, ccx, vy + t_v.h + px(6), "c")
        if k > 1 then c:rect(floor(pad + cw * (k - 1)), sy + px(22), max(1, px(2)), stats_h - px(44), rule) end
    end

    -- with more than one book: ‹  2 of 3  ›
    if n > 1 then
        local py = sy + stats_h
        c:rect(pad, py, w - 2 * pad, max(1, px(2)), rule)
        local mid = py + pager_h / 2
        c:label(A.tr("%1 of %2", self.i, n), px(28), w / 2, mid, { bold = true, anchor = "c", valign = "mid" })
        local bw, bh = px(120), px(64)
        local r = px(16)
        local alw = max(2, px(5))
        for _, b in ipairs({ { "prev", pad, -1, self.i > 1 }, { "next", w - pad - bw, 1, self.i < n } }) do
            local id, bx, dir, on = b[1], b[2], b[3], b[4]
            local col = on and tone.fg or A.mix(tone.fg, tone.bg, 0.7)
            c:frame(bx, mid - bh / 2, bw, bh, bh / 2, max(1, px(2)), col, tone.bg)
            chevron(c, bx + bw / 2, mid, r, dir, alw, col)
            c:region(id, bx - px(10), py, bw + px(20), pager_h)
        end
    end

    -- the buttons, side by side
    if #acts > 0 then
        local ay = sy + stats_h + pager_h
        c:rect(pad, ay, w - 2 * pad, max(1, px(2)), rule)
        local gapb = px(16)
        local bw = (w - 2 * pad - (#acts - 1) * gapb) / #acts
        local bh = px(70)
        for k, a in ipairs(acts) do
            local bx = floor(pad + (k - 1) * (bw + gapb))
            local by = ay + floor((act_h - bh) / 2)
            local danger = a.danger
            c:frame(bx, by, floor(bw), bh, bh / 2, max(2, px(3)), danger and (tone.accent or tone.fg) or tone.fg, tone.bg)
            c:label(a[1], px(24), bx + bw / 2, by + bh / 2, { bold = true, anchor = "c", valign = "mid", max_w = bw - px(24),
                color = danger and (tone.accent or tone.fg) or tone.fg })
            c:region("act:" .. k, bx, by, floor(bw), bh)
        end
    end
    logButton()
    return c
end

local function hit(regions, x, y)
    for _, r in ipairs(regions or {}) do
        if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then return r.id end
    end
    return nil
end

function View:layout()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local w = min(floor(sw * 0.7), floor(sh * 0.5))
    local old = self.card
    self.card = draw(self, w)
    -- (a very small screen: a narrower card until it fits)
    while self.card.h > sh * 0.95 and w > sw * 0.5 do
        w = floor(w * 0.9)
        local too_big = self.card
        self.card = draw(self, w)
        if too_big and too_big.free and too_big ~= self.card then pcall(too_big.free, too_big) end
    end
    -- (the card it replaces: its text's memory back)
    if old and old ~= self.card and old.free then pcall(old.free, old) end
    local ch = min(self.card.h, sh - 10)
    self.cx, self.cy = floor((sw - w) / 2), floor((sh - ch) / 2)
    self.card_dimen = Geom:new{ x = self.cx, y = self.cy, w = w, h = ch }
    self[1] = self.card
end

function View:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.i = A.clamp(self.i or 1, 1, math.max(1, #(self.list or {})))
    self:layout()
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    local function all() return self.dimen end
    self.ges_events = {
        ReadingLogDayTap = { GestureRange:new{ ges = "tap", range = all } },
        ReadingLogDayHold = { GestureRange:new{ ges = "hold", range = all } },
        ReadingLogDaySwipe = { GestureRange:new{ ges = "swipe", range = all } },
        -- KOReader's screenshot (two fingers on opposite corners)
        ReadingLogDayShot = { GestureRange:new{ ges = "two_finger_tap", range = all } },
    }
    if Device:hasKeys() then
        self.key_events = {
            Close = { { Device.input.group.Back } },
            DayNext = { { Device.input.group.PgFwd } },
            DayPrev = { { Device.input.group.PgBack } },
        }
    end
end

function View:paintTo(bb, x, y)
    self.card:paintTo(bb, (x or 0) + self.cx, (y or 0) + self.cy)
end

-- Drawn again: the old card's area too (a card that got shorter, when a
-- book left it, mustn't leave its old edges on the screen), and what's under it.
function View:redraw()
    local old = self.card_dimen
    self:layout()
    local area = old and old:combine(self.card_dimen) or self.card_dimen
    UIManager:setDirty("all", "flashui", area, true)
end

-- Show another book of the day (step -1 or 1); in the grid, another page.
function View:turn(step)
    if self.grid then
        local to = (self.gpage or 1) + step
        if to < 1 or to > (self._gpages or 1) then return false end
        self.gpage = to
        self:redraw()
        return true
    end
    local n = #(self.list or {})
    local to = self.i + step
    if n < 2 or to < 1 or to > n then return false end
    self.i = to
    self:redraw()
    return true
end

function View:close()
    if self._closed then return end
    self._closed = true
    UIManager:close(self, "flashui", self.card_dimen, true)
end
function View:onClose() self:close() return true end
-- gone from the screen: its card's memory back
function View:onCloseWidget()
    local c = self.card
    if c and c.free then pcall(c.free, c) end
end
function View:onDayNext() self:turn(1) return true end
function View:onDayPrev() self:turn(-1) return true end
function View:onReadingLogDayHold() return true end

function View:onReadingLogDayShot(_, ges)
    if A.isScreenshotGesture(ges) then return A.screenshot() end
end
function View:onReadingLogDaySwipe(_, ges)
    if A.isScreenshotGesture(ges) then return A.screenshot() end
    local dir = ges and ges.direction
    if dir == "west" then self:turn(1)
    elseif dir == "east" then self:turn(-1)
    elseif dir == "south" then self:close() end
    return true
end

function View:onReadingLogDayTap(_, ges)
    local p = ges and ges.pos
    local region
    if p then region = hit(self.card.regions, p.x - self.cx, p.y - self.cy) end
    if region == "toggle" then
        self.grid = not self.grid
        -- the grid opens on the page with the book being shown
        if self.grid then self.gpage = false end
        self:redraw()
        return true
    end
    local pick = region and tonumber(region:match("^pick:(%d+)$"))
    if pick then
        self.i, self.grid = pick, false
        self:redraw()
        return true
    end
    if region == "gprev" then self:turn(-1) return true end
    if region == "gnext" then self:turn(1) return true end
    if region == "prev" then self:turn(-1) return true end
    if region == "next" then self:turn(1) return true end
    if region == "log" and self.on_log then
        local fn = self.on_log
        self:close()
        UIManager:nextTick(fn)
        return true
    end
    local k = region and tonumber(region:match("^act:(%d+)$"))
    if k and self.actions and self.actions[k] then
        local e = self.list[self.i]
        pcall(self.actions[k][2], e, self)
        return true
    end
    -- a tap inside the card that isn't on anything: leave it open
    if p and not region and self.card_dimen and self.card_dimen:contains(p) then return true end
    local e = region == "book" and self.list[self.i] or nil
    self:close()
    if e and e.fp then
        local ctx = self.ctx
        UIManager:nextTick(function() D.openBook(ctx, e.fp) end)
    end
    return true
end

-- Status (issue #7): the book's status set here, with KOReader's own
-- Reading / On hold / Finished buttons (as its book menu does, keeping the
-- book's note and rating); then every card worked out again.
local function setStatus(e, v)
    if not (e and e.fp and D.fileExists(e.fp)) then
        local added = e and tostring(e.fp):sub(1, 6) == "added:"
        UIManager:show(require("ui/widget/infomessage"):new{ timeout = 3,
            text = added and T("A book you added by hand: its dates are in Tools > Reading Log > Your books.") or T("That file is no longer on the device") })
        return
    end
    local ok_ds, DocSettings = pcall(require, "docsettings")
    local ok_fm, FMU = pcall(require, "apps/filemanager/filemanagerutil")
    if not (ok_ds and ok_fm and FMU.genStatusButtonsRow) then return end
    local dlg
    local row = FMU.genStatusButtonsRow(DocSettings:open(e.fp), function()
        if dlg then UIManager:close(dlg) end
        A.note("Book status changed:", tostring(e.title))
        D.booksChanged()
        v:close()
    end)
    dlg = require("ui/widget/buttondialog"):new{
        -- (over this card, which stays on top of others)
        modal = true,
        title = e.title or T("Status"),
        buttons = { row, { { text = T("Cancel"), callback = function() UIManager:close(dlg) end } } },
    }
    UIManager:show(dlg)
end

--- Show the books read on day `key` ("YYYY-MM-DD"): list = that day's entries.
return function(ctx, key, list, opts)
    opts = opts or {}
    -- every book card has Status first, then the caller's own buttons
    local actions = { { T("Status"), setStatus } }
    for _, a in ipairs(opts.actions or {}) do actions[#actions + 1] = a end
    local v = View:new{ ctx = ctx, key = key, list = list or {}, i = opts.i or 1,
        header = opts.header, cells = opts.cells, actions = actions, on_log = opts.on_log }
    UIManager:show(v, "flashui", v.card_dimen, nil, nil, true)
    return v
end
