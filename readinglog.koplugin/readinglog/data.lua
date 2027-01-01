--[[
Reading Log data: everything the cards show, read from where KOReader and
Simple UI already keep it.

  reading list    ReadHistory + each book's sidecar (Simple UI's sidecar cache)
  finished books  Simple UI's finished-books ledger, so the counts agree with
                  its Reading goals; ReadHistory + sidecars without it
  reading stats   statistics.sqlite3, opened read-only
  covers          Simple UI's cover cache (CoverBrowser's database underneath)
  collections     KOReader's ReadCollection

Nothing here writes to any of those. Slow reads (the statistics scans, the
year's finished books) run off the paint path: the card shows what it has,
the query runs on the next tick, and the card redraws when it lands.
All host calls go through A.host (host.lua).
]]

local A = ...
local T = A._
local D = {}
A.D = D

local floor, max, min = math.floor, math.max, math.min

local function lfs()
    local ok, m = pcall(require, "libs/libkoreader-lfs")
    return ok and m or nil
end

function D.fileExists(fp)
    local l = lfs()
    if not (l and type(fp) == "string") then return false end
    return l.attributes(fp, "mode") == "file"
end

-- ─── deferred, cached reads ──────────────────────────────────────────────────
-- slot(refresh) returns: a table (data), false (looked, nothing there) or nil
-- (first load still running). When stale it hands back what it has and
-- recomputes in the background, then calls every waiting refresh once.

local _slots = {}
D._slots = _slots  -- (for the tests)

-- o.ttl   seconds a result stays fresh (default 60)
-- o.key   optional function: the result is also stale once key() changes
-- o.sig   optional function(value) -> string: waiting cards are only asked
--         to redraw when this changes, so a recheck that finds nothing new
--         does not repaint the screen
-- o.heavy never worked out in a hurry (see D.hurry): it can take seconds
--
-- D.hurry(seconds): for that long, a read that is needed is worked out on the
-- spot instead of in the background (when it took less than the time left
-- last time), so a page that was just turned to is drawn whole, once,
-- rather than drawn with gaps and then again when the reads land: less
-- waiting, and one screen update instead of two.
--
-- Times are wall-clock seconds (KOReader's monotonic clock): reading the
-- statistics database or a sidecar waits on the disk, which CPU time misses.
local _wall
local function wall()
    if not _wall then
        local ok, time = pcall(require, "ui/time")
        if ok and type(time) == "table" and time.now and time.to_s then
            _wall = function() return time.to_s(time.now()) end
        else
            _wall = os.clock
        end
    end
    return _wall()
end
D.wall = wall
function D.hurry(secs) D._hurry_until = wall() + (secs or 0.3) end

--- Work out these figures ahead, one at a time while the screen is idle, so
--- the pages that need them open at once (the full-screen dashboard calls it
--- after it opens). Ones already worked out are skipped.
function D.warm(names, gap)
    local UIManager = require("ui/uimanager")
    local i = 0
    local function step()
        i = i + 1
        local name = names[i]
        if not name then return end
        -- (not while the Year in review is read: it goes first, alone)
        if D.recapLoading and D.recapLoading() then
            i = i - 1
            UIManager:scheduleIn(2, step)
            return
        end
        local s = _slots[name]
        if s and s.get and not s.busy then pcall(s.get, nil, true) end
        UIManager:scheduleIn(gap or 0.5, step)
    end
    UIManager:scheduleIn(gap or 0.5, step)
end

local function deferred(name, o, compute)
    local s = { at = 0, value = nil, busy = false, waiters = {}, key = nil, sig = nil, sticky = o.sticky, cost = nil }
    _slots[name] = s
    local ttl = o.ttl or 60
    local function fresh()
        return s.value ~= nil and os.time() - s.at < ttl and (not o.key or o.key() == s.key)
    end
    local function run()
        local key = o.key and o.key() or nil
        local t0 = wall()
        if o.heavy then A.note("job", name, "started", string.format("memory %.0f KB", collectgarbage("count"))) end
        local ok, v = pcall(compute)
        s.cost = wall() - t0
        if o.heavy or s.cost > 1 then
            A.note("job", name, string.format("%.2fs memory %.0f KB", s.cost, collectgarbage("count")))
        end
        if not ok then A.log(name, "failed:", v) end
        local first = s.value == nil
        s.value = (ok and v) or false
        s.at, s.key = os.time(), key
        local sig = (o.sig and s.value) and o.sig(s.value) or tostring(s.value)
        local changed = first or sig ~= s.sig or not o.sig
        s.sig = sig
        -- (a count of the times anything changed: a page already drawn with
        -- older figures is drawn again, see the Dashboard's page cache)
        if changed then D.gen = (D.gen or 0) + 1 end
        return changed
    end
    local function get(refresh, sync)
        if fresh() then return s.value end
        if sync then run() return s.value end
        local until_ = D._hurry_until
        if until_ and not o.heavy then
            local left = until_ - wall()
            if left > 0 and (s.cost or 0.05) < left then
                run()
                return s.value
            end
        end
        if refresh then
            local seen = false
            for _, r in ipairs(s.waiters) do if r == refresh then seen = true break end end
            if not seen then s.waiters[#s.waiters + 1] = refresh end
        end
        if not s.busy then
            s.busy = true
            require("ui/uimanager"):scheduleIn(0, function()
                -- (already worked out meanwhile, in a hurry: just tell the waiters)
                local changed = true
                if not fresh() then changed = run() end
                s.busy = false
                local ws = s.waiters
                s.waiters = {}
                if changed then
                    for _, r in ipairs(ws) do pcall(r) end
                end
            end)
        end
        return s.value
    end
    s.get = get
    return get
end

-- Drop everything cached (after a setting changed, or on request).
function D.invalidate()
    for _, s in pairs(_slots) do if not s.sticky then s.at = 0 end end
    D._reading = nil
    D._info_reset()
end

-- ─── per-book facts ──────────────────────────────────────────────────────────

local _info = {}
function D._info_reset() _info = {} end

-- Books finished whose file is gone (deleted, or not on this reader): they
-- go into the lists under a name of their own, "gone:<md5 or title|author>",
-- with what the statistics or the finished log remember of them.
local _gone = {}
function D.isGone(fp) return type(fp) == "string" and _gone[fp] ~= nil end

-- Title / author / genres / series for a file (custom metadata applied).
function D.info(fp)
    local g = _gone[fp]
    if g then return g end
    local c = _info[fp]
    if c then return c end
    local ok, rec = pcall(A.host.bookMeta, fp)
    if not ok or type(rec) ~= "table" then rec = {} end
    local name = (fp:match("([^/]+)$") or fp):gsub("%.[^.]+$", "")
    c = {
        title = (rec.title and rec.title ~= "" and rec.title) or name,
        author = rec.author,
        genres = type(rec.genres) == "table" and rec.genres or {},
        series = rec.series,
    }
    _info[fp] = c
    return c
end

-- pct (0..1), status ("reading" | "finished" | "on_hold" | "new" (not
-- started) | nil), pages, opened
function D.progress(fp)
    local ok, pct, status, pages, opened = pcall(A.host.progress, fp)
    if ok then return pct, status, pages, opened end
    return nil
end

-- The date a book was marked finished ("YYYY-MM-DD", or a timestamp), or nil.
function D.finishedOn(fp)
    local ok, d = pcall(A.host.finishedOn, fp)
    return ok and d or nil
end

local function ymOf(d)
    if type(d) == "string" then
        local y, m, dd = d:match("^(%d%d%d%d)%-(%d%d)%-?(%d?%d?)")
        if y then return tonumber(y), tonumber(m), tonumber(dd) end
        return nil
    end
    if type(d) == "number" then
        local t = os.date("*t", d)
        return t.year, t.month, t.day
    end
    if type(d) == "table" and tonumber(d.year) then
        return tonumber(d.year), tonumber(d.month), tonumber(d.day)
    end
    return nil
end

local function history()
    local ok, rh = pcall(require, "readhistory")
    if ok and rh and type(rh.hist) == "table" then return rh.hist end
    return {}
end

-- ─── currently reading ───────────────────────────────────────────────────────
-- Newest first. A book counts while its status is "reading", or it has no
-- status yet but has been started and not finished. The book you have open
-- (or opened last) counts too, even at 0%, unless it's marked finished or
-- on hold: it's the one Bookshelf's and Simple UI's own top card show.

-- The list is kept until the reading history changes (a book opened), a
-- setting changes, or two minutes pass; rescanning the history (and each
-- book's progress) on every redraw and every minute cost battery for nothing.
local READING_TTL = 120
local READING_SCAN = 80

-- Changes whenever a book is opened (it moves to the top of the history).
local function historySig()
    local h = history()
    local e = h[1]
    return #h .. ":" .. tostring(e and e.file) .. ":" .. tostring(e and e.time)
end
D.historySig = historySig

local STATUS = { complete = "finished", abandoned = "on_hold" }

-- The book open in the reader, as the reader has it now: Bookshelf 6 keeps
-- a book open behind the shelf for a while after you go home, and its
-- sidecar (where the progress and status are read from otherwise) is only
-- written when it really closes. { fp, pct, status } or nil.
local function liveBook()
    local RUI = package.loaded["apps/reader/readerui"]
    local ui = type(RUI) == "table" and RUI.instance or nil
    if not (type(ui) == "table" and type(ui.document) == "table" and not ui.tearing_down) then return nil end
    local fp = ui.document.file
    if type(fp) ~= "string" then return nil end
    local out = { fp = fp }
    pcall(function()
        local ds = ui.doc_settings
        local summary = ds and ds.readSetting and ds:readSetting("summary")
        local st = type(summary) == "table" and summary.status or nil
        out.status = STATUS[st] or st
    end)
    pcall(function()
        local pct
        if ui.rolling and ui.rolling.getLastPercent then pct = ui.rolling:getLastPercent()
        elseif ui.paging and ui.paging.getLastPercent then pct = ui.paging:getLastPercent() end
        if not tonumber(pct) then
            local cur = ui.getCurrentPage and ui:getCurrentPage()
            local total = ui.document.getPageCount and ui.document:getPageCount()
            if tonumber(cur) and tonumber(total) and total > 0 then pct = cur / total end
        end
        out.pct = tonumber(pct) and A.clamp(tonumber(pct), 0, 1) or nil
    end)
    return out
end
D.liveBook = liveBook

-- The book being read now: the one open in the reader, else the last one
-- opened (KOReader's "lastfile").
local function currentFile(live)
    if live then return live.fp end
    local gs = rawget(_G, "G_reader_settings")
    local ok, lf = pcall(function() return gs and gs:readSetting("lastfile") end)
    return ok and type(lf) == "string" and lf or nil
end

function D.reading(limit)
    limit = limit or 5
    local want = max(limit, 10) -- one scan serves every card (and the day counts)
    local now = os.time()
    local c = D._reading
    local live = liveBook()
    local cur_fp = currentFile(live)
    local sig = historySig() .. "|" .. tostring(cur_fp) .. "|" .. tostring(live and live.status)
        .. "|" .. tostring(live and live.pct and live.pct >= 0.995)
    if c and now - c.at < READING_TTL and c.epoch == A.epoch and c.limit >= limit and c.sig == sig then
        -- the open book's progress as it is now (it moves on as you read)
        if live and live.pct then
            for _, item in ipairs(c.list) do
                if item.fp == live.fp then item.pct = live.pct end
            end
        end
        if #c.list <= limit then return c.list end
        local cut = {}
        for i = 1, limit do cut[i] = c.list[i] end
        return cut
    end
    local list, seen = {}, {}
    local hist = history()
    for i = 1, min(#hist, READING_SCAN) do
        local fp = hist[i] and hist[i].file
        if fp and not seen[fp] and D.fileExists(fp) then
            seen[fp] = true
            local pct, status, pages = D.progress(fp)
            if live and fp == live.fp then
                pct = live.pct or pct
                status = live.status or status
            end
            pct = tonumber(pct)
            local done = status == "finished" or status == "on_hold"
                or ((status == nil or fp == cur_fp) and pct and pct >= 0.995 and status ~= "reading")
            local in_progress = status == "reading"
                or (status == nil and pct and pct > 0 and pct < 0.995)
                or (fp == cur_fp and not done)
            if in_progress then
                local info = D.info(fp)
                local item = {
                    fp = fp, title = info.title, author = info.author,
                    pct = pct or 0, pages = tonumber(pages),
                }
                local okl, left = pcall(A.host.timeLeft, fp, item.pct)
                item.left_min = okl and tonumber(left) or nil
                list[#list + 1] = item
                if #list >= want then break end
            end
        end
    end
    D._reading = { at = now, list = list, epoch = A.epoch, limit = want, sig = sig }
    if #list <= limit then return list end
    local cut = {}
    for i = 1, limit do cut[i] = list[i] end
    return cut
end

-- ─── finished this year ──────────────────────────────────────────────────────
-- With Simple UI: its finished-books ledger, so this year's count is the one
-- its Reading goals module shows (books it lists by hand, or whose file is
-- gone, count towards the totals; books it leaves out of goals do not).
-- Without it: a book counts in the year it was MARKED finished (the sidecar's
-- date_finished, else summary.modified); the date it was last opened stands
-- in when there is none.

-- ─── dates you set by hand ──────────────────────────────────────────────────
-- Tools > Reading Log > Change a book's dates: when you started a book and
-- when you finished it, for when the statistics or the home screen have it
-- wrong. Kept in Reading Log's settings by file (book_dates); a finish date
-- set here makes the book count as finished on that day, whatever "a book
-- counts as finished when" says, and goes into the book's own settings file
-- too when it is marked finished, so Simple UI shows the same date.

local function bookDatesAll()
    local v = A.get("book_dates", nil)
    return type(v) == "table" and v or {}
end

--- { start = "YYYY-MM-DD" | nil, finish = "YYYY-MM-DD" | nil } for a book.
function D.bookDates(fp)
    local e = bookDatesAll()[fp]
    if type(e) ~= "table" then return {} end
    return { start = type(e.start) == "string" and e.start or nil, finish = type(e.finish) == "string" and e.finish or nil }
end

--- The dates a book read on the device has without any set by hand: the
--- day it was first read (its statistics) and the day it counted as
--- finished (as the cards count it). b: a book from D.yourBooks.
function D.autoDates(b)
    local out = {}
    if tonumber(b.first) then out.start = os.date("%Y-%m-%d", b.first) end
    local log = A.get("finished_log", nil)
    if type(log) == "table" then
        local key = b.md5 or D.bookKey(b.title, b.author)
        local e = key and log[key]
        if type(e) ~= "table" and type(b.title) == "string" then
            local want = b.title:lower()
            for _, x in pairs(log) do
                if type(x) == "table" and type(x.t) == "string" and x.t:lower() == want then e = x; break end
            end
        end
        if type(e) == "table" and tonumber(e.y) and tonumber(e.m) then
            out.finish = string.format("%04d-%02d-%02d", e.y, e.m, tonumber(e.d) or 1)
        end
    end
    if not out.finish and b.fp and D.fileExists(b.fp) then
        local y, m, d = ymOf(D.finishedOn(b.fp))
        if y and m then out.finish = string.format("%04d-%02d-%02d", y, m, d or 1) end
    end
    -- (never finished before it was started)
    if out.start and out.finish and out.finish < out.start then out.start = out.finish end
    return out
end

--- Set (or clear, with nil) a book's start and finish dates. book: for a
--- book whose file is gone (fp "gone:..."), its title, author and checksum,
--- so a finish date set for it counts it even if nothing else did.
function D.setBookDates(fp, start, finish, book)
    local all = {}
    for k, v in pairs(bookDatesAll()) do all[k] = v end
    if start or finish then
        local e = { start = start, finish = finish }
        if type(book) == "table" and fp:sub(1, 5) == "gone:" then
            e.title, e.author, e.md5, e.pages = book.title, book.author, book.md5, book.pages
        end
        all[fp] = e
    else
        all[fp] = nil
    end
    A.set("book_dates", next(all) and all or nil)
    -- the book's own settings file: its finish date, when it is marked finished
    if finish and D.fileExists(fp) then
        pcall(function()
            local ds = require("docsettings"):open(fp)
            local summary = ds:readSetting("summary")
            if type(summary) == "table" and summary.status == "complete" and summary.date_finished ~= finish then
                summary.date_finished = finish
                ds:saveSetting("summary", summary)
                ds:flush()
            end
        end)
    end
    D.invalidate()
    if _slots.lengths then _slots.lengths.at = 0 end
    if _slots.started then _slots.started.at = 0 end
end

local function ymdParts(s)
    local y, m, d = tostring(s or ""):match("^(%d+)%-(%d+)%-(%d+)")
    return tonumber(y), tonumber(m), tonumber(d)
end
D.ymdParts = ymdParts

-- ─── Your books: hidden from your stats, and added by hand ──────────────────
-- Tools > Reading Log > Your books. A book hidden there is left out of the
-- books you've read (the counts, covers, lists and the Year in review); its
-- reading time stays in the days it was read (KOReader's statistics keep
-- time by day). Kept by its checksum and by its title (key -> title).
function D.hiddenBooks()
    local h = A.get("hidden_books", nil)
    return type(h) == "table" and h or {}
end
function D.isHidden(b)
    if type(b) ~= "table" then return false end
    local h = D.hiddenBooks()
    if b.md5 and b.md5 ~= "" and h[b.md5] then return true end
    return type(b.title) == "string" and h["t:" .. b.title:lower()] ~= nil
end
function D.setHidden(b, on)
    local h = {}
    for k, v in pairs(D.hiddenBooks()) do h[k] = v end
    local keys = {}
    if b.md5 and b.md5 ~= "" then keys[#keys + 1] = b.md5 end
    if type(b.title) == "string" then keys[#keys + 1] = "t:" .. b.title:lower() end
    for _, k in ipairs(keys) do h[k] = on and (b.title or "?") or nil end
    A.set("hidden_books", next(h) and h or nil)
end

-- Books added by hand (read on paper, or on another reader): { id, title,
-- author, pages, start, finish }. One with a finish date counts as read in
-- its month, as a plain cover with its title.
function D.addedBooks()
    local l = A.get("added_books", nil)
    return type(l) == "table" and l or {}
end
function D.saveAddedBook(b)
    local list, done = {}, false
    for _, e in ipairs(D.addedBooks()) do
        if e.id == b.id then list[#list + 1] = b; done = true else list[#list + 1] = e end
    end
    if not done then list[#list + 1] = b end
    A.set("added_books", list)
end
function D.removeAddedBook(id)
    local list = {}
    for _, e in ipairs(D.addedBooks()) do if e.id ~= id then list[#list + 1] = e end end
    A.set("added_books", #list > 0 and list or nil)
end

-- ─── On the shelves: a small EPUB for a book added by hand ───────────────
-- Bookshelf (and KOReader's file browser) only list files, so a book added
-- by hand can have one: a real, small EPUB in a "Reading Log books" folder
-- of the library, with its title, author, description, genres and cover.
-- Its progress and status go in its KOReader settings (its .sdr), as for any
-- book, so the shelves show them. book.shelf = its path.

local SHELF_FOLDER = "Reading Log books"

local function xmlEsc(s)
    return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

--- The folder the shelf copies go in (made if need be), or nil.
function D.shelfDir()
    local ok_d, Device = pcall(require, "device")
    local home = (G_reader_settings and G_reader_settings:readSetting("home_dir")) or (ok_d and Device and Device.home_dir)
    if type(home) ~= "string" or home == "" then return nil end
    local dir = home:gsub("/+$", "") .. "/" .. SHELF_FOLDER
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(dir, "mode") ~= "directory" then lfs.mkdir(dir) end
    return lfs.attributes(dir, "mode") == "directory" and dir or nil
end

--- How far a book added by hand is (0..1): its pages read, or the page it
--- reached, over its pages; finished: all of it.
function D.addedProgress(book)
    if book.finish then return 1 end
    local pages = tonumber(book.pages)
    if not pages or pages <= 0 then return 0 end
    local read, upto = 0, 0
    for _, s in ipairs(D.sessionsOf({ added = book.id, title = book.title })) do
        if not s.auto then
            read = read + (tonumber(s.pages) or 0)
            upto = math.max(upto, tonumber(s.upto) or 0)
        end
    end
    return math.min(1, math.max(read, upto) / pages)
end

-- (Bookshelf and the file browser keep what they read of a file: forget it)
local function forgetBookInfo(fp)
    pcall(function()
        local BIM = package.loaded["bookinfomanager"] or require("bookinfomanager")
        if BIM and BIM.deleteBookInfo then BIM:deleteBookInfo(fp) end
    end)
    pcall(function()
        local BookList = require("ui/widget/booklist")
        if BookList.resetBookInfoCache then BookList.resetBookInfoCache(fp) end
    end)
end

--- Its progress and status, in its KOReader settings, as the shelves read
--- them (only when they've changed).
function D.shelfSync(book)
    local fp = book.shelf
    if not (fp and D.fileExists(fp)) then return false end
    local pct = D.addedProgress(book)
    local status = book.finish and "complete" or "reading"
    local ok = pcall(function()
        local DocSettings = require("docsettings")
        local ds = DocSettings:open(fp)
        local summary = ds:readSetting("summary") or {}
        if summary.status == status and math.abs((tonumber(ds:readSetting("percent_finished")) or -1) - pct) < 0.0005 then return end
        summary.status = status
        summary.modified = os.date("%Y-%m-%d")
        ds:saveSetting("summary", summary)
        ds:saveSetting("percent_finished", pct)
        ds:flush()
        pcall(function()
            local BookList = require("ui/widget/booklist")
            if BookList.setBookInfoCacheProperty then
                BookList.setBookInfoCacheProperty(fp, "status", status)
                BookList.setBookInfoCacheProperty(fp, "percent_finished", pct)
            end
        end)
    end)
    return ok
end
--- Every book on the shelves, brought up to date (after any change).
function D.shelfSyncAll()
    for _, b in ipairs(D.addedBooks()) do
        if b.shelf then pcall(D.shelfSync, b) end
    end
end

--- Take its shelf copy away: the EPUB and its KOReader settings.
function D.shelfRemove(book)
    local fp = book and book.shelf
    if not fp then return end
    pcall(function()
        local DocSettings = require("docsettings")
        local ds = DocSettings:open(fp)
        if ds.purge then ds:purge() end
    end)
    os.remove(fp)
    forgetBookInfo(fp)
    book.shelf = nil
end

--- Write (or write again) its EPUB: its path, or nil and why. A new title
--- gives it a new name (the old one goes).
function D.shelfWrite(book)
    local dir = D.shelfDir()
    if not dir then return nil, "no library folder" end
    local name = tostring(book.title or "Book")
    if book.author then name = name .. " - " .. tostring(book.author) end
    name = name:gsub('[/\\:%*%?"<>|%c]', ""):gsub("^%.+", ""):gsub("%s+", " "):sub(1, 120)
    if name == "" then name = "Book" end
    local fp = dir .. "/" .. name .. ".epub"
    -- (another book has that name already: add its id)
    local taken = false
    for _, b in ipairs(D.addedBooks()) do
        if b.shelf == fp and tostring(b.id) ~= tostring(book.id) then taken = true end
    end
    if taken or (fp ~= book.shelf and D.fileExists(fp)) then fp = dir .. "/" .. name .. " (" .. tostring(book.id) .. ").epub" end
    local Archiver = require("ffi/archiver")
    local epub = Archiver.Writer:new{}
    local tmp = fp .. ".tmp"
    if not epub:open(tmp, "epub") then return nil, "can't write in " .. dir end
    local mtime = os.time()
    epub:setZipCompression("store")
    epub:addFileFromMemory("mimetype", "application/epub+zip", mtime)
    epub:setZipCompression("deflate")
    epub:addFileFromMemory("META-INF/container.xml", [[
<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>]], mtime)
    -- its cover, if it has one
    local cover_item, cover_meta = "", ""
    local cover = D.addedCover(book.id)
    if cover then
        local f = io.open(cover, "rb")
        local data = f and f:read("*a")
        if f then f:close() end
        local ext = (cover:match("%.(%w+)$") or "jpg"):lower()
        local mime = ({ jpg = "image/jpeg", jpeg = "image/jpeg", png = "image/png", gif = "image/gif", webp = "image/webp", svg = "image/svg+xml" })[ext]
        if data and mime then
            epub:addFileFromMemory("OEBPS/cover." .. ext, data, mtime)
            cover_item = string.format('    <item id="cover-image" href="cover.%s" media-type="%s"/>\n', ext, mime)
            cover_meta = '<meta name="cover" content="cover-image"/>'
        end
    end
    local subjects = {}
    for g in tostring(book.genre or ""):gmatch("[^,;]+") do
        g = g:match("^%s*(.-)%s*$")
        if g ~= "" then subjects[#subjects + 1] = "    <dc:subject>" .. xmlEsc(g) .. "</dc:subject>" end
    end
    epub:addFileFromMemory("OEBPS/content.opf", string.format([[
<?xml version='1.0' encoding='utf-8'?>
<package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" unique-identifier="bookid" version="2.0">
  <metadata>
    <dc:title>%s</dc:title>
    %s
    <dc:identifier id="bookid">readinglog-added-%s</dc:identifier>
    <dc:language>en</dc:language>
    <dc:publisher>Reading Log</dc:publisher>
    %s
%s
    %s
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="content" href="content.html" media-type="application/xhtml+xml"/>
%s  </manifest>
  <spine toc="ncx">
    <itemref idref="content"/>
  </spine>
</package>
]], xmlEsc(book.title or "Book"),
        book.author and ("<dc:creator>" .. xmlEsc(book.author) .. "</dc:creator>") or "",
        xmlEsc(book.id),
        book.description and ("<dc:description>" .. xmlEsc(book.description) .. "</dc:description>") or "",
        table.concat(subjects, "\n"), cover_meta, cover_item), mtime)
    epub:addFileFromMemory("OEBPS/toc.ncx", string.format([[
<?xml version='1.0' encoding='utf-8'?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="readinglog-added-%s"/></head>
  <docTitle><text>%s</text></docTitle>
  <navMap><navPoint id="p1" playOrder="1"><navLabel><text>%s</text></navLabel><content src="content.html"/></navPoint></navMap>
</ncx>
]], xmlEsc(book.id), xmlEsc(book.title or "Book"), xmlEsc(book.title or "Book")), mtime)
    epub:addFileFromMemory("OEBPS/content.html", string.format([[
<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>%s</title></head>
<body>
<h1>%s</h1>
%s
<p><i>%s</i></p>
%s
</body>
</html>
]], xmlEsc(book.title or "Book"), xmlEsc(book.title or "Book"),
        book.author and ("<p>" .. xmlEsc(book.author) .. "</p>") or "",
        xmlEsc(T("A book you read away from this device, added in Reading Log. Its reading is logged there: Tools > Reading Log > Your reading.")),
        book.description and ("<p>" .. xmlEsc(book.description) .. "</p>") or ""), mtime)
    epub:close()
    -- (the new one in place, then the old name away)
    local old = book.shelf
    if old and old ~= fp then D.shelfRemove({ shelf = old }) end
    os.remove(fp)
    if not os.rename(tmp, fp) then os.remove(tmp); return nil, "can't save it" end
    forgetBookInfo(fp)
    book.shelf = fp
    D.shelfSync(book)
    return fp
end

-- ─── Reading sessions logged by hand ─────────────────────────────────────
-- Reading done away from KOReader (a paper book, another app): { id, book =
-- { fp | added, title, author, pages }, day = "YYYY-MM-DD", at = "HH:MM",
-- secs, pages, upto (the page reached, or nil) }. Kept in Reading Log's own
-- settings, never in KOReader's statistics: each connection to the
-- statistics gets them as a temporary overlay (D.openStats), so every card
-- counts them and deleting one can't touch a real reading session.
function D.sessions()
    local l = A.get("reading_sessions", nil)
    return type(l) == "table" and l or {}
end
local function sessionsChanged(list)
    A.set("reading_sessions", #list > 0 and list or nil)
    A.set("reading_sessions_rev", (tonumber(A.get("reading_sessions_rev", 0)) or 0) + 1)
end
-- KOReader's own sittings changed or deleted here: { md5, title, from, to }
-- (the first and last page's start times). Their pages are left out of
-- every count (D.openStats), and KOReader's file is never written; a
-- changed one comes back as a logged session (replaces = that sitting).
function D.hiddenSittings()
    local l = A.get("reading_hidden", nil)
    return type(l) == "table" and l or {}
end
function D.hideSitting(x)
    local l = {}
    for _, h in ipairs(D.hiddenSittings()) do l[#l + 1] = h end
    l[#l + 1] = { md5 = x.md5, title = x.title, from = math.floor(x.start), to = math.floor(x.last or x.start) }
    A.set("reading_hidden", l)
    A.set("reading_sessions_rev", (tonumber(A.get("reading_sessions_rev", 0)) or 0) + 1)
end
--- Bring a hidden sitting back (and drop the session that replaced it).
function D.unhideSitting(r)
    local l = {}
    for _, h in ipairs(D.hiddenSittings()) do
        if not (h.from == r.from and h.to == r.to and h.md5 == r.md5) then l[#l + 1] = h end
    end
    A.set("reading_hidden", #l > 0 and l or nil)
    A.set("reading_sessions_rev", (tonumber(A.get("reading_sessions_rev", 0)) or 0) + 1)
end

function D.saveSession(e)
    local list, done = {}, false
    for _, x in ipairs(D.sessions()) do
        if x.id == e.id then list[#list + 1] = e; done = true else list[#list + 1] = x end
    end
    if not done then list[#list + 1] = e end
    sessionsChanged(list)
end
function D.removeSession(id)
    local list = {}
    for _, x in ipairs(D.sessions()) do if x.id ~= id then list[#list + 1] = x end end
    sessionsChanged(list)
end
-- the key a session's book goes by: a book added by hand, a file, a title
function D.sessionBookKey(bk)
    bk = bk or {}
    if bk.added then return "added:" .. tostring(bk.added) end
    if bk.fp then return bk.fp end
    return "t:" .. tostring(bk.title or "?"):lower()
end
--- A book's logged sessions, newest first. b: a book of Your books ({ added
--- | fp, title }).
function D.sessionsOf(b)
    local want = {}
    if b.added then want["added:" .. tostring(b.added)] = true end
    if b.fp then want[b.fp] = true end
    if b.title then want["t:" .. tostring(b.title):lower()] = true end
    local out = {}
    for _, x in ipairs(D.sessions()) do
        local bk = x.book or {}
        if want[D.sessionBookKey(bk)] or (not bk.added and bk.title and want["t:" .. tostring(bk.title):lower()]) then
            out[#out + 1] = x
        end
    end
    table.sort(out, function(p, q) return (p.day or "") .. (p.at or "") > (q.day or "") .. (q.at or "") end)
    return out
end

-- (books only the overlay knows get ids from here on, clear of real ones)
local OVERLAY_ID = 2000000000
D.OVERLAY_ID = OVERLAY_ID

local function installOverlay(conn, list, hidden)
    -- the statistics' own books, to put a session on its book's real row
    local by_md5, by_title, real_pages = {}, {}, {}
    local st = conn:prepare("SELECT id, md5, lower(title), pages FROM main.book")
    local row = st:step()
    while row do
        local id = tonumber(row[1])
        if type(row[2]) == "string" and row[2] ~= "" then by_md5[row[2]] = id end
        if type(row[3]) == "string" then by_title[row[3]] = by_title[row[3]] or id end
        real_pages[id] = tonumber(row[4])
        row = st:step()
    end
    st:close()
    local sorted = {}
    for _, x in ipairs(list) do sorted[#sorted + 1] = x end
    table.sort(sorted, function(p, q) return (p.day or "") .. (p.at or "") < (q.day or "") .. (q.at or "") end)
    local ids, books, n = {}, {}, 0
    local rows, upto = {}, {}
    -- (each logged book's file, by its checksum, for the covers: a book
    -- KOReader never opened isn't in its history)
    D._sessionFiles = D._sessionFiles or {}
    for _, x in ipairs(sorted) do
        local bk = x.book or {}
        local key = D.sessionBookKey(bk)
        local id = ids[key]
        if not id then
            local md5
            if bk.fp and D.fileExists(bk.fp) then
                md5 = D.bookMd5 and D.bookMd5(bk.fp) or nil
                -- (a book never opened has no settings yet: its checksum, as
                -- KOReader works it out)
                if not md5 then
                    local ok, util = pcall(require, "util")
                    if ok and util.partialMD5 then md5 = util.partialMD5(bk.fp) end
                end
                if md5 then D._sessionFiles[md5] = bk.fp end
            end
            id = (md5 and by_md5[md5]) or ((not bk.added and bk.title) and by_title[tostring(bk.title):lower()]) or nil
            if not id then
                n = n + 1
                id = OVERLAY_ID + n
                books[#books + 1] = { id = id, title = bk.title or "?", authors = bk.author or "",
                    pages = tonumber(bk.pages) or 0, md5 = md5 or ("rl:" .. key) }
            end
            ids[key] = id
        end
        local y, m, d = tostring(x.day or ""):match("^(%d+)-(%d+)-(%d+)$")
        if y then
            local hh, mm = tostring(x.at or "20:00"):match("^(%d+):(%d+)$")
            local t0 = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d),
                hour = tonumber(hh) or 20, min = tonumber(mm) or 0, sec = 0 }
            local pages = math.max(1, math.floor(tonumber(x.pages) or 0))
            local secs = math.max(0, math.floor(tonumber(x.secs) or 0))
            local first = tonumber(x.upto) and (math.floor(x.upto) - pages + 1) or ((upto[id] or 0) + 1)
            if first < 1 then first = 1 end
            upto[id] = math.max(upto[id] or 0, first + pages - 1)
            local step = math.floor(secs / pages)
            for i = 0, pages - 1 do
                local dur = (i == pages - 1) and (secs - step * (pages - 1)) or step
                rows[#rows + 1] = { id, first + i, t0 + step * i, dur }
            end
        end
    end
    -- each row's total_pages as the book's own page count, so KOReader's
    -- page_stat view maps a logged page to one page, not a stretch of them
    local total = {}
    for id, p in pairs(real_pages) do total[id] = p end
    for _, b in ipairs(books) do total[b.id] = b.pages end
    conn:exec("CREATE TEMP TABLE rl_sess (id_book INTEGER, page INTEGER, start_time INTEGER, duration INTEGER, total_pages INTEGER)")
    -- KOReader's sittings changed or deleted here: left out
    conn:exec("CREATE TEMP TABLE rl_hide (id_book INTEGER, t0 INTEGER, t1 INTEGER)")
    local insh = conn:prepare("INSERT INTO temp.rl_hide VALUES (?, ?, ?)")
    for _, h in ipairs(hidden or {}) do
        local id = (h.md5 and by_md5[h.md5]) or (type(h.title) == "string" and by_title[h.title:lower()]) or nil
        if id and tonumber(h.from) then insh:reset():bind(id, math.floor(h.from), math.floor(tonumber(h.to) or h.from)):step() end
    end
    insh:close()
    conn:exec("CREATE TEMP VIEW rl_real AS SELECT p.id_book AS id_book, p.page AS page, p.start_time AS start_time, p.duration AS duration, p.total_pages AS total_pages FROM main.page_stat_data p WHERE NOT EXISTS (SELECT 1 FROM temp.rl_hide h WHERE h.id_book = p.id_book AND p.start_time BETWEEN h.t0 AND h.t1)")
    conn:exec("CREATE TEMP TABLE rl_book (id INTEGER, title TEXT, authors TEXT, notes INTEGER, last_open INTEGER, highlights INTEGER, pages INTEGER, series TEXT, language TEXT, md5 TEXT, total_read_time INTEGER, total_read_pages INTEGER)")
    local ins = conn:prepare("INSERT INTO temp.rl_sess VALUES (?, ?, ?, ?, ?)")
    for _, r in ipairs(rows) do
        local tp = math.max(total[r[1]] or 0, upto[r[1]] or 0)
        ins:reset():bind(r[1], r[2], r[3], r[4], tp):step()
    end
    ins:close()
    local insb = conn:prepare("INSERT INTO temp.rl_book VALUES (?, ?, ?, 0, ?, 0, ?, 'N/A', '', ?, 0, 0)")
    for _, b in ipairs(books) do
        insb:reset():bind(b.id, b.title, b.authors, os.time(), math.max(b.pages, upto[b.id] or 0), b.md5):step()
    end
    insb:close()
    -- the sessions on top of the real tables, under the same names
    conn:exec("CREATE TEMP VIEW page_stat_data AS SELECT id_book, page, start_time, duration, total_pages FROM temp.rl_real UNION ALL SELECT id_book, page, start_time, duration, total_pages FROM temp.rl_sess")
    conn:exec("CREATE TEMP VIEW book AS SELECT b.id AS id, b.title AS title, b.authors AS authors, b.notes AS notes, b.last_open AS last_open, b.highlights AS highlights, b.pages AS pages, b.series AS series, b.language AS language, b.md5 AS md5, max(0, b.total_read_time + IFNULL(s.secs, 0) - IFNULL(x.secs, 0)) AS total_read_time, max(0, b.total_read_pages + IFNULL(s.n, 0) - IFNULL(x.n, 0)) AS total_read_pages FROM main.book b LEFT JOIN (SELECT id_book, SUM(duration) AS secs, COUNT(*) AS n FROM temp.rl_sess GROUP BY id_book) s ON s.id_book = b.id LEFT JOIN (SELECT p.id_book AS id_book, SUM(p.duration) AS secs, COUNT(*) AS n FROM main.page_stat_data p JOIN temp.rl_hide h ON h.id_book = p.id_book AND p.start_time BETWEEN h.t0 AND h.t1 GROUP BY p.id_book) x ON x.id_book = b.id UNION ALL SELECT r.id, r.title, r.authors, r.notes, r.last_open, r.highlights, r.pages, r.series, r.language, r.md5, IFNULL(s.secs, 0), IFNULL(s.n, 0) FROM temp.rl_book r LEFT JOIN (SELECT id_book, SUM(duration) AS secs, COUNT(*) AS n FROM temp.rl_sess GROUP BY id_book) s ON s.id_book = r.id")
    -- KOReader's page_stat view, made again over those
    local def = conn:rowexec("SELECT sql FROM main.sqlite_master WHERE type = 'view' AND name = 'page_stat'")
    if type(def) == "string" then
        local temp_def = def:gsub("^%s*[Cc][Rr][Ee][Aa][Tt][Ee]%s+[Vv][Ii][Ee][Ww]", "CREATE TEMP VIEW", 1)
        conn:exec(temp_def)
    end
end

--- The statistics database, read-only, with the logged sessions on top.
function D.openStats(path)
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = SQ3.open(path, "ro")
    local list, hidden = D.sessions(), D.hiddenSittings()
    if #list > 0 or #hidden > 0 then
        local ok, err = pcall(installOverlay, conn, list, hidden)
        if not ok then
            A.log("Logged sessions: could not add them to the statistics", err)
            -- a half-made overlay: start again without it
            pcall(conn.close, conn)
            conn = SQ3.open(path, "ro")
        end
    end
    return conn
end

-- ─── a cover of your own, for a book added by hand ─────────────────────────
-- The picture is copied into settings/readinglog_covers, so it stays when the
-- one picked is moved; the book keeps its path (cover = ...).
function D.coversDir()
    local ok, DataStorage = pcall(require, "datastorage")
    local dir = (ok and DataStorage:getSettingsDir() or ".") .. "/readinglog_covers"
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(dir, "mode") ~= "directory" then lfs.mkdir(dir) end
    return dir
end
function D.addedCover(id)
    for _, a in ipairs(D.addedBooks()) do
        if tostring(a.id) == tostring(id) then
            if a.cover and D.fileExists(a.cover) then return a.cover end
            return nil
        end
    end
    return nil
end
--- Give a book added by hand the picture at `src` (nil: take it away).
--- Returns true, or nil and why.
function D.setAddedCover(id, src)
    local book
    for _, a in ipairs(D.addedBooks()) do if tostring(a.id) == tostring(id) then book = a end end
    if not book then return nil, "no such book" end
    local old = book.cover
    if src then
        local ext = (src:match("%.([%w]+)$") or "jpg"):lower()
        local dest
        repeat
            dest = D.coversDir() .. "/" .. tostring(id) .. "-" .. os.time() .. "-" .. math.random(1000, 9999) .. "." .. ext
        until dest ~= old and not D.fileExists(dest)
        local fin = io.open(src, "rb")
        if not fin then return nil, "can't read it" end
        local data = fin:read("*a")
        fin:close()
        local fout = io.open(dest, "wb")
        if not fout then return nil, "can't save it" end
        fout:write(data)
        fout:close()
        book.cover = dest
    else
        book.cover = nil
    end
    D.saveAddedBook(book)
    if old and old ~= book.cover then os.remove(old) end
    D.forgetCover("added:" .. tostring(id))
    return true
end

--- A book's status, set as KOReader's book menu does ("new": unopened, no
--- status; "reading"; "on_hold"; "finished"), keeping the rest of its
--- settings (its note, rating, highlights).
function D.setStatus(fp, v)
    local ok = pcall(function()
        local DocSettings = require("docsettings")
        local ds = DocSettings:open(fp)
        local summary = ds:readSetting("summary") or {}
        local ko = ({ reading = "reading", on_hold = "abandoned", finished = "complete" })[v]
        summary.status = ko
        summary.modified = os.date("%Y-%m-%d")
        ds:saveSetting("summary", summary)
        if v == "new" then
            -- as never opened: no place in it either
            ds:delSetting("percent_finished")
            ds:delSetting("last_xpointer")
            ds:delSetting("last_page")
        end
        ds:flush()
        pcall(function()
            local BookList = require("ui/widget/booklist")
            if BookList.setBookInfoCacheProperty then
                BookList.setBookInfoCacheProperty(fp, "status", ko or "new")
                if v == "new" then BookList.setBookInfoCacheProperty(fp, "percent_finished", nil) end
            end
        end)
    end)
    A.note("Book status set:", tostring(fp), v, ok and "" or "failed")
    return ok
end

--- After a change in Your books (or a book's status): every copy of Reading
--- Log (Simple UI's and Bookshelf's) works its figures out again and redraws.
function D.booksChanged()
    -- (the books on the shelves: their progress and status)
    pcall(D.shelfSyncAll)
    for _, k in ipairs({ "readinglog_kit", "almanac_kit" }) do
        local K = package.loaded[k]
        if type(K) == "table" and K.D then
            pcall(K.D.invalidate)
            pcall(K.D.recapReload)
            K.setEpoch = (K.setEpoch or 0) + 1
            K.epoch = (K.epoch or 0) + 1
            K.D.gen = (K.D.gen or 0) + 1
            pcall(K.host.redrawAll)
        end
    end
end

-- The first month the Monthly page can go back to: twelve before this one.
local BACK_MONTHS = 12
D.BACK_MONTHS = BACK_MONTHS

local function ymKey(y, m) return string.format("%04d-%02d", y, m) end
D.ymKey = ymKey

local function computeYear(want_year)
    local t = os.date("*t")
    -- a year gone by (the Yearly page's year switcher): as seen on its last day
    if want_year and want_year ~= t.year then t = { year = want_year, month = 12, day = 31 } end
    local year_start = os.time{ year = t.year, month = 1, day = 1, hour = 0, min = 0, sec = 0 }
    local back_start = os.time{ year = t.year, month = t.month - BACK_MONTHS, day = 1, hour = 0, min = 0, sec = 0 }
    local since = math.min(year_start, back_start)
    local first_key = os.date("%Y-%m", back_start)
    local months = {}
    for m = 1, 12 do months[m] = {} end
    -- every month back to back_start, this year's and last year's: "YYYY-MM" -> books
    local recent = {}
    local list = {}
    local extra = 0      -- counted this year, but no file or no month to place it in
    local excluded = 0   -- listed this year, but left out of the count
    local su_extra = 0   -- Simple UI's count of its finished books with no file

    -- the last time each book was opened, from the history
    local opened_at = {}
    for _, entry in ipairs(history()) do
        if entry.file and not opened_at[entry.file] then opened_at[entry.file] = entry.time or 0 end
    end

    -- KOReader stamps a new finish date when a finished book is marked
    -- finished again (say, a page turn past the end after reopening it). The
    -- date is pulled back to the last day of real reading on or before it.
    local fixer = D.finishFixer and D.finishFixer() or nil
    local overrides = bookDatesAll()
    local added, added_book, added_md5 = {}, {}, {}
    local merge = D.mergeBooks()
    local gone_this_year = 0
    -- an item into the year, the month and the Monthly page's months
    local function place(item, skip_count)
        -- hidden in Your books: not among the books read
        if D.isHidden(item) then return end
        local y, m = item.year, item.month
        local key = ymKey(y, m)
        if key >= first_key then
            recent[key] = recent[key] or {}
            recent[key][#recent[key] + 1] = item
        end
        if y == t.year then
            months[m][#months[m] + 1] = item
            list[#list + 1] = item
            if skip_count then excluded = excluded + 1 end
        end
    end
    local function add(fp, y, m, d, skip_count)
        if added[fp] then return end
        -- the same book under another file (two copies of it): once
        local info0 = D.info(fp)
        local bk = merge and info0 and D.bookKey(info0.title, info0.author) or nil
        if bk and added_book[bk] then added[fp] = true return end
        -- (dates set in Your books for it as a book whose file is gone: a
        -- file deleted with its settings folder left behind)
        local md5_0 = D.bookMd5 and D.bookMd5(fp) or nil
        local o = overrides[fp] or (md5_0 and overrides["gone:" .. md5_0])
        local oy, om, od = ymdParts(type(o) == "table" and o.finish)
        if oy then
            -- a finish date set by hand: as it is
            y, m, d = oy, om, od
        elseif y and m and fixer then
            local fy, fm, fd = fixer.fix(fp, y, m, d or 1)
            if fy then y, m, d = fy, fm, fd end
        end
        if not (y and m and m >= 1 and m <= 12) then
            if y == t.year and not skip_count then extra = extra + 1 end
            return
        end
        added[fp] = true
        if bk then added_book[bk] = true end
        local md5 = D.bookMd5 and D.bookMd5(fp) or nil
        if md5 then added_md5[md5] = true end
        -- outside both this year and the months the Monthly page goes back to
        if y ~= t.year and ymKey(y, m) < first_key then return end
        local info = D.info(fp)
        local _, _, pages = D.progress(fp)
        local item = { fp = fp, year = y, month = m, day = d or 1, title = info.title,
            author = info.author, genres = info.genres, pages = tonumber(pages) or 0,
            excluded = skip_count or nil, md5 = md5 }
        place(item, skip_count)
    end
    -- A finished book whose file is gone: g = { title, author, md5, pages,
    -- y, m, d }. Counted once, like any other (not when the same book, by
    -- its MD5 or its title and author, is counted already).
    local function addGone(g)
        if not (g and g.y and g.m and g.m >= 1 and g.m <= 12) then return end
        local bk = D.bookKey(g.title, g.author)
        if (g.md5 and added_md5[g.md5]) or (bk and added_book[bk]) then return end
        if g.md5 then added_md5[g.md5] = true end
        if bk then added_book[bk] = true end
        local fp = "gone:" .. (g.md5 or bk or tostring(g.title))
        -- a finish date set in Your books
        local o = overrides[fp]
        local oy, om, od = ymdParts(type(o) == "table" and o.finish)
        if oy then g.y, g.m, g.d = oy, om, od end
        if g.y ~= t.year and ymKey(g.y, g.m) < first_key then return end
        _gone[fp] = { title = g.title or "?", author = g.author, genres = {}, gone = true }
        local item = { fp = fp, gone = true, year = g.y, month = g.m, day = g.d or 1, title = g.title or "?",
            author = g.author, genres = {}, pages = tonumber(g.pages) or 0, md5 = g.md5 }
        place(item)
        if g.y == t.year then gone_this_year = gone_this_year + 1 end
    end
    -- a statistics entry (D.readToEnd) as a gone book
    local function goneFromStats(e)
        local et = os.date("*t", e.time or 0)
        local author = e.authors and D.authorName and D.authorName((e.authors:match("^([^\n]+)")) or e.authors) or e.authors
        return { title = e.title, author = author, md5 = e.md5, pages = e.pages, y = et.year, m = et.month, d = et.day }
    end

    local by = D.finishedBy()
    local ok_l, ledger = pcall(A.host.finishedBooks)
    -- read to the end (from the statistics): fp -> its time, for "read" and
    -- "either"; books whose file is gone count towards the year
    local ends
    if by ~= "marked" then
        local ok_e, list = pcall(D.readToEnd)
        if ok_e and type(list) == "table" then
            ends = {}
            for _, e in ipairs(list) do
                if e.fp then ends[e.fp] = e.time end
            end
        end
    end
    if ends then
        local marked = {}
        if by == "either" and ok_l and type(ledger) == "table" then
            for _, b in ipairs(ledger.books or {}) do marked[b.fp] = b end
        elseif by == "either" then
            -- without a ledger: the books marked finished in the history
            for _, entry in ipairs(history()) do
                local fp = entry.file
                if fp and not marked[fp] and (entry.time or 0) >= since then
                    local _, status = D.progress(fp)
                    if status == "finished" then
                        local y, m, d = ymOf(D.finishedOn(fp))
                        marked[fp] = { fp = fp, y = y, m = m, d = d }
                    end
                end
            end
        end
        local first_year = tonumber(first_key:sub(1, 4))
        local saved = fixer
        fixer = nil   -- these dates come from the statistics: nothing to fix
        for fp, at in pairs(ends) do
            local et = os.date("*t", at)
            local mb = marked[fp]
            if et.year >= first_year then add(fp, et.year, et.month, et.day, mb and mb.excluded) end
            marked[fp] = nil
        end
        fixer = saved
        -- marked finished, but not read to the end in the statistics
        for fp, b in pairs(marked) do
            local y, m, d = b.y, b.m, b.d
            if y and not m then
                local at = opened_at[fp]
                if at and at > 0 then
                    local et = os.date("*t", at)
                    if et.year == y then m, d = et.month, et.day end
                end
            end
            if y and y >= first_year then add(fp, y, m, d, b.excluded) end
        end
        if ok_l and type(ledger) == "table" then
            su_extra = su_extra + (tonumber((ledger.extra or {})[t.year]) or 0)
        end
    elseif ok_l and type(ledger) == "table" then
        local first_year = tonumber(first_key:sub(1, 4))
        for _, b in ipairs(ledger.books or {}) do
            local y, m, d = b.y, b.m, b.d
            if not (y and y >= first_year) then y = nil end
            if y and not m then
                -- a year but no date: place it in the month it was last opened
                local at = opened_at[b.fp]
                if at and at > 0 then
                    local et = os.date("*t", at)
                    if et.year == y then m, d = et.month, et.day end
                end
            end
            if y then add(b.fp, y, m, d, b.excluded) end
        end
        su_extra = su_extra + (tonumber((ledger.extra or {})[t.year]) or 0)
    else
        local seen = {}
        for _, entry in ipairs(history()) do
            local fp = entry.file
            if fp and not seen[fp] and (entry.time or 0) >= since then
                seen[fp] = true
                local _, status = D.progress(fp)
                if status == "finished" then
                    local y, m, d = ymOf(D.finishedOn(fp))
                    if not y then
                        local et = os.date("*t", entry.time or 0)
                        y, m, d = et.year, et.month, et.day
                    end
                    add(fp, y, m, d)
                end
            end
        end
    end
    -- books given a finish date by hand that weren't counted otherwise
    for fp, o in pairs(overrides) do
        if not added[fp] and type(o) == "table" and o.finish and D.fileExists(fp) then
            local oy, om, od = ymdParts(o.finish)
            if oy then add(fp, oy, om, od) end
        end
    end
    if fixer then fixer.close() end

    -- Books finished whose file is gone. KOReader's statistics keep every
    -- book read, deleted or not, so the pages stay; the finished books must
    -- too. Two places remember them:
    --  * Reading Log's finished log: every book it has counted as finished,
    --    kept when the file goes (so a book marked finished and then deleted
    --    still counts, in the month it was finished)
    --  * the statistics: a book read to the end whose file isn't found (a
    --    mark can't be checked once the file is gone)
    local log = A.get("finished_log", nil)
    if type(log) ~= "table" then log = {} end
    local log_changed = false
    for _, it in ipairs(list) do
        if not it.gone and not it.excluded then
            local key = it.md5 or D.bookKey(it.title, it.author)
            if key then
                local old = log[key]
                if not (type(old) == "table" and old.f == it.fp and old.y == it.year and old.m == it.month and old.d == it.day) then
                    log[key] = { f = it.fp, t = it.title, a = it.author, m5 = it.md5, p = it.pages,
                        y = it.year, m = it.month, d = it.day }
                    log_changed = true
                end
            end
        end
    end
    -- (the Monthly page's months from last year too)
    for _, l in pairs(recent) do
        for _, it in ipairs(l) do
            if not it.gone and not it.excluded and it.year ~= t.year then
                local key = it.md5 or D.bookKey(it.title, it.author)
                if key and type(log[key]) ~= "table" then
                    log[key] = { f = it.fp, t = it.title, a = it.author, m5 = it.md5, p = it.pages,
                        y = it.year, m = it.month, d = it.day }
                    log_changed = true
                end
            end
        end
    end
    if log_changed then pcall(A.set, "finished_log", log) end
    -- a gone book counts while the statistics still have it: reset its
    -- statistics (Reading statistics > Reset statistics) and it is gone
    -- from here too, and from the log
    local known = D.statsBooks and D.statsBooks() or nil
    local dropped = false
    for key, e in pairs(log) do
        if type(e) == "table" and e.f and not D.fileExists(e.f) then
            local kept = not known
                or (e.m5 and known.md5[e.m5])
                or (type(e.t) == "string" and known.title[e.t:lower()])
            if kept then
                addGone({ title = e.t, author = e.a, md5 = e.m5, pages = e.p, y = e.y, m = e.m, d = e.d })
            else
                log[key] = nil
                dropped = true
            end
        end
    end
    if dropped then pcall(A.set, "finished_log", log) end
    local ok_g, all_ends = pcall(D.readToEnd)
    if ok_g and type(all_ends) == "table" then
        for _, e in ipairs(all_ends) do
            if not e.fp and e.time then addGone(goneFromStats(e)) end
        end
    end
    -- books whose file is gone, given a finish date in Your books (and not
    -- counted otherwise)
    for fp, o in pairs(overrides) do
        if type(fp) == "string" and fp:sub(1, 5) == "gone:" and type(o) == "table" and o.finish and o.title then
            local oy, om, od = ymdParts(o.finish)
            if oy then addGone({ title = o.title, author = o.author, md5 = o.md5, pages = o.pages, y = oy, m = om, d = od }) end
        end
    end
    -- books added by hand in Your books, in the month of their finish date
    for _, b in ipairs(D.addedBooks()) do
        local y, m, d = ymdParts(b.finish)
        local bk = D.bookKey(b.title, b.author)
        if y and m and m >= 1 and m <= 12 and not (bk and added_book[bk]) then
            if bk then added_book[bk] = true end
            if not (y ~= t.year and ymKey(y, m) < first_key) then
                local fp = "added:" .. tostring(b.id)
                -- (its genres, as you gave them: "Fantasy, Romance")
                local gl = {}
                for g in tostring(b.genre or ""):gmatch("[^,;]+") do
                    g = g:match("^%s*(.-)%s*$")
                    if g ~= "" then gl[#gl + 1] = g end
                end
                _gone[fp] = { title = b.title or "?", author = b.author, genres = gl, gone = true, added = true }
                place({ fp = fp, gone = true, added = true, year = y, month = m, day = d or 1, title = b.title or "?",
                    author = b.author, genres = gl, pages = tonumber(b.pages) or 0 })
            end
        end
    end
    -- Simple UI's ledger counts its own gone books in its extra: those placed
    -- here are not counted twice
    extra = extra + math.max(0, su_extra - gone_this_year)

    for _, l in pairs(recent) do table.sort(l, function(a, b) return a.day > b.day end) end
    local function byDay(a, b)
        if a.month ~= b.month then return a.month > b.month end
        return a.day > b.day
    end
    table.sort(list, byDay) -- newest first
    for m = 1, 12 do table.sort(months[m], function(a, b) return a.day > b.day end) end

    local tally, order = {}, {}
    for _, it in ipairs(list) do
        local counted = {}
        for _, g in ipairs(it.genres or {}) do
            g = type(g) == "string" and g:match("^%s*(.-)%s*$") or nil
            if g and g ~= "" and not counted[g] then
                counted[g] = true
                if not tally[g] then tally[g] = 0; order[#order + 1] = g end
                tally[g] = tally[g] + 1
            end
        end
    end
    local genres = {}
    for _, g in ipairs(order) do genres[#genres + 1] = { name = g, n = tally[g] } end
    table.sort(genres, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name < b.name
    end)

    return { year = t.year, month = t.month, months = months, list = list,
             total = #list - excluded + extra, genres = genres, recent = recent }
end

D.year = deferred("year", {
    -- worked out again when a book is opened or the day changes, and at
    -- most every five minutes otherwise (was: every minute)
    ttl = 300,
    key = function() return historySig() .. "|" .. os.date("%Y-%m-%d") end,
    sig = function(v)
        local parts = { v.year, v.total }
        for m = 1, 12 do parts[#parts + 1] = #v.months[m] end
        parts[#parts + 1] = v.list[1] and v.list[1].fp or ""
        local keys = {}
        for k, l in pairs(v.recent or {}) do keys[#keys + 1] = k .. "=" .. #l end
        table.sort(keys)
        parts[#parts + 1] = table.concat(keys, ";")
        return table.concat(parts, ",")
    end,
}, computeYear)

-- A year gone by, for the Yearly page's year switcher: worked out the same
-- way, once per year shown (and again when the history changes).
local _past_years = {}
function D.yearOf(refresh, y, sync)
    local now_y = tonumber(os.date("%Y"))
    y = tonumber(y) or now_y
    if y >= now_y then return D.year(refresh, sync) end
    local f = _past_years[y]
    if not f then
        f = deferred("year_" .. y, {
            ttl = 3600,
            key = function() return historySig() end,
            sig = function(v) return v.year .. "," .. v.total .. "," .. (v.list[1] and v.list[1].fp or "") end,
        }, function() return computeYear(y) end)
        _past_years[y] = f
    end
    return f(refresh, sync)
end

--- The pages and seconds read in each month of year y, from the stats' days.
function D.yearMonths(st, y)
    local pages, secs = {}, {}
    for m = 1, 12 do pages[m], secs[m] = 0, 0 end
    if type(st) ~= "table" or type(st.days) ~= "table" then return pages, secs end
    local prefix = string.format("%04d-", y)
    for key, rec in pairs(st.days) do
        if key:sub(1, 5) == prefix then
            local m = tonumber(key:sub(6, 7))
            if m and pages[m] then
                pages[m] = pages[m] + (rec.pages or 0)
                secs[m] = secs[m] + (rec.secs or 0)
            end
        end
    end
    return pages, secs
end

-- How far back the Yearly page's year switcher goes.
D.BACK_YEARS = 10

-- Yearly target (books) and daily target (minutes): Simple UI's Reading
-- goals, read and written through the host, so changing a goal in either
-- place changes both. `other` (books read outside KOReader) is 0 with Simple
-- UI: books it lists by hand are already in the year's count.

function D.yearGoal()
    local ok, target, other = pcall(A.host.yearGoal)
    if not ok then target, other = 24, 0 end
    target = max(1, floor(tonumber(target) or 24))
    -- (kept as this year's: the year keeps it when it's gone by)
    pcall(D.recordYearGoal, tonumber(os.date("%Y")), target)
    return target, max(0, floor(tonumber(other) or 0))
end

-- Each year's goal. Simple UI and Bookshelf keep one goal, this year's; a
-- year gone by keeps the one it had here: recorded while it was this year,
-- or set for it in the goal card's settings. { ["2026"] = 40, ... }
function D.yearGoals()
    local t = A.get("year_goals", nil)
    return type(t) == "table" and t or {}
end
function D.recordYearGoal(y, n)
    local t = D.yearGoals()
    local key = tostring(y)
    if t[key] == n then return end
    local copy = {}
    for k, v in pairs(t) do copy[k] = v end
    -- (the first time: last year's goal was this one too, as far as we know)
    if next(t) == nil and y == tonumber(os.date("%Y")) then copy[tostring(y - 1)] = n end
    copy[key] = n
    A.set("year_goals", copy)
end
--- A year's goal (books) and books read outside KOReader: this year's from
--- Simple UI or Bookshelf; a year gone by, the one it kept, or nil if none.
function D.yearGoalFor(y)
    y = tonumber(y) or tonumber(os.date("%Y"))
    if y >= tonumber(os.date("%Y")) then return D.yearGoal() end
    local n = tonumber(D.yearGoals()[tostring(y)])
    return n and max(1, floor(n)) or nil, 0
end
--- Set a year's goal: this year's in Simple UI or Bookshelf, a year gone by
--- here (nil: none).
function D.setYearGoalFor(y, n)
    y = tonumber(y) or tonumber(os.date("%Y"))
    if y >= tonumber(os.date("%Y")) then return D.setYearGoal(n) end
    local t = D.yearGoals()
    local copy = {}
    for k, v in pairs(t) do copy[k] = v end
    copy[tostring(y)] = tonumber(n) and max(1, floor(tonumber(n))) or nil
    A.set("year_goals", copy)
    A.epoch = A.epoch + 1
    A.setEpoch = (A.setEpoch or 0) + 1
end

function D.setYearGoal(target)
    if tonumber(target) and tonumber(target) > 0 then
        pcall(A.host.setYearGoal, floor(tonumber(target)))
        pcall(D.recordYearGoal, tonumber(os.date("%Y")), floor(tonumber(target)))
        A.epoch = A.epoch + 1
        A.setEpoch = (A.setEpoch or 0) + 1
    end
end

function D.setOtherBooks(n)
    if tonumber(n) and tonumber(n) >= 0 then
        pcall(A.host.setOtherBooks, floor(tonumber(n)))
        A.epoch = A.epoch + 1
        A.setEpoch = (A.setEpoch or 0) + 1
    end
end

function D.dailyMinutesGoal()
    local ok, v = pcall(A.host.dailyMinutesGoal)
    if ok and tonumber(v) and tonumber(v) > 0 then return max(1, floor(tonumber(v))) end
    return 30
end

function D.setDailyMinutesGoal(v)
    if tonumber(v) and tonumber(v) > 0 then
        pcall(A.host.setDailyMinutesGoal, floor(tonumber(v)))
        A.epoch = A.epoch + 1
        A.setEpoch = (A.setEpoch or 0) + 1
    end
end

-- ─── reading statistics ──────────────────────────────────────────────────────

-- Thirteen months, so the Monthly page can go back a year.
local WINDOW_DAYS = 400

local function statsPath()
    local DataStorage = require("datastorage")
    return DataStorage:getSettingsDir() .. "/statistics.sqlite3"
end

-- First day of the week, 1 = Sunday .. 7 = Saturday. Follows the statistics
-- plugin's calendar setting unless overridden in Look and colours.
function D.weekStart()
    local v = tonumber(A.get("week_start"))
    if v and v >= 1 and v <= 7 then return v end
    local st = G_reader_settings and G_reader_settings:readSetting("statistics")
    v = type(st) == "table" and tonumber(st.calendar_start_day_of_week) or nil
    if v and v >= 1 and v <= 7 then return v end
    return 2
end

local function ymdAt(t) return os.date("%Y-%m-%d", t) end

-- The statistics plugin only writes while a book is open, so the file's
-- modification time says whether there is anything new to read. Sitting on
-- the home screen, the per-minute clock redraw then costs one stat() here
-- rather than two scans of the database.
local function statsKey()
    return D._statsKey()
end
local _stats_books = { key = nil }
--- The books the statistics hold: { md5 = { [md5] = true }, title = {
--- [lower-case title] = true } }, or nil without a statistics database.
function D.statsBooks()
    local key = statsKey()
    if _stats_books.key == key then return _stats_books.value end
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return nil end
    local out = { md5 = {}, title = {} }
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local ok = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        local stmt = conn:prepare("SELECT md5, title FROM book")
        local row = stmt:step()
        while row do
            if type(row[1]) == "string" and row[1] ~= "" then out.md5[row[1]] = true end
            if type(row[2]) == "string" and row[2] ~= "" then out.title[row[2]:lower()] = true end
            row = stmt:step()
        end
        stmt:close()
    end)
    pcall(conn.close, conn)
    if not ok then return nil end
    _stats_books = { key = key, value = out }
    return out
end
function D._statsKey()
    local l = lfs()
    if not l then return os.date("%Y-%m-%d") end
    local path = statsPath()
    -- With write-ahead logging on (KOReader's default where the storage
    -- allows it) new rows land in the -wal file first.
    return table.concat({
        tostring(l.attributes(path, "modification") or 0),
        tostring(l.attributes(path .. "-wal", "modification") or 0),
        tostring(l.attributes(path .. "-wal", "size") or 0),
        os.date("%Y-%m-%d"),
        -- (and when the reading logged by hand does)
        tostring(A.get("reading_sessions_rev", 0)),
    }, "@")
end

-- Raw read: per-day pages/seconds for the recent window, and the day number
-- of every day with any reading (for streaks).
-- Where the figures' read starts: January last year (the year-on-year
-- comparison), or WINDOW_DAYS ago if that's earlier, at midnight. The pages
-- before it never change, so Pages turned counts them once (D.pagesTurned).
local function windowStart()
    local t = os.date("*t")
    local jan1 = os.time{ year = t.year - 1, month = 1, day = 1, hour = 0, min = 0, sec = 0 }
    local since = math.min(os.time() - WINDOW_DAYS * 86400, jan1)
    local d = os.date("*t", since)
    return os.time{ year = d.year, month = d.month, day = d.day, hour = 0, min = 0, sec = 0 }
end

-- What was read before today, kept (in memory, and in
-- settings/readinglog_statscache.lua across restarts) so that the next read
-- only goes over the days since: after a sitting that's today alone, the
-- morning after it's yesterday and today. It's only used while nothing before
-- that day could have changed: the same number of saved pages before it, the
-- same books and page counts (a book's pages are rescaled when its page count
-- changes) and the same database.
local STATS_CACHE_V = 1
local _before = nil
local _disk = nil

local function diskCache()
    if _disk == nil then
        local ok, s = pcall(function()
            local dir = require("datastorage"):getSettingsDir()
            return require("luasettings"):open(dir .. "/readinglog_statscache.lua")
        end)
        _disk = (ok and s and type(s.data) == "table") and s or false
    end
    return _disk or nil
end

local function diskSave(key, value)
    local c = diskCache()
    if not c then return end
    c.data[key] = value
    pcall(function() c:flush() end)
end

local function dayMidnight()
    local t = os.date("*t")
    return os.time{ year = t.year, month = t.month, day = t.day, hour = 0, min = 0, sec = 0 }
end

local function loadStats()
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return false end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local days, all_days, hours = {}, {}, {}
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        -- The recent window, and never less than this year so far (the
        -- year chart adds up every month since January), back to January
        -- last year for the year-on-year comparison.
        local since = windowStart()
        local midnight = dayMidnight()
        local since_ymd = os.date("%Y-%m-%d", since)
        -- What's kept, if it still holds: the books haven't changed and the
        -- pages saved before its day are the ones it was worked out from.
        -- (A few milliseconds off the indexes, even on a big database.)
        local base, b
        pcall(function()
            local n_books, sum_pages = conn:rowexec("SELECT count(*), total(pages) FROM book")
            base = table.concat({ path, tostring(tonumber(n_books)), tostring(tonumber(sum_pages)) }, "|")
            b = _before
            if not b then
                local c = diskCache()
                b = c and c.data.before or nil
            end
            if type(b) == "table" and b.v == STATS_CACHE_V and b.base == base and (b.since or 0) <= since
                    and (b.cut or math.huge) <= midnight and type(b.days) == "table" and type(b.hours) == "table"
                    and type(b.all_days) == "table" then
                local n = conn:rowexec("SELECT count(*) FROM page_stat_data WHERE start_time < " .. b.cut)
                if tonumber(n) ~= b.n then b = nil end
            else
                b = nil
            end
        end)
        local reuse = b ~= nil
        local from = reuse and b.cut or since
        -- Same shape as the statistics plugin's own per-day query (page_stat
        -- rescales pages to the book's current pagination); falls back to
        -- the raw table on a database old enough not to have the view.
        local function window(tbl)
            local stmt = conn:prepare(
                "SELECT dates, count(*), sum(sum_duration) FROM ("
                .. " SELECT strftime('%Y-%m-%d', start_time, 'unixepoch', 'localtime') AS dates,"
                .. " sum(duration) AS sum_duration FROM " .. tbl
                .. " WHERE start_time >= ? GROUP BY id_book, page, dates)"
                .. " GROUP BY dates ORDER BY dates")
            local row = stmt:reset():bind(from):step()
            while row do
                days[row[1]] = { pages = tonumber(row[2]) or 0, secs = tonumber(row[3]) or 0 }
                row = stmt:step()
            end
            stmt:close()
        end
        if not pcall(window, "page_stat") then
            days = {}
            window("page_stat_data")
        end
        -- Every day with any reading (for the streaks): all of them on a full
        -- read; on a short one, the ones kept from before and today's.
        local stmt
        if reuse then
            for i, d in ipairs(b.all_days) do all_days[i] = d end
            stmt = conn:prepare(
                "SELECT DISTINCT strftime('%Y-%m-%d', start_time, 'unixepoch', 'localtime')"
                .. " FROM page_stat_data WHERE start_time >= ? ORDER BY 1")
            stmt:reset():bind(from)
        else
            stmt = conn:prepare(
                "SELECT DISTINCT strftime('%Y-%m-%d', start_time, 'unixepoch', 'localtime')"
                .. " FROM page_stat_data ORDER BY 1")
        end
        local row = stmt:step()
        local last = all_days[#all_days]
        while row do
            if not last or row[1] > last then all_days[#all_days + 1] = row[1] end
            row = stmt:step()
        end
        stmt:close()
        -- The time of day the reading happened, hour by hour, for every day
        -- in the window (the When you read card adds up whichever span it shows).
        stmt = conn:prepare(
            "SELECT strftime('%Y-%m-%d', start_time, 'unixepoch', 'localtime'),"
            .. " CAST(strftime('%H', start_time, 'unixepoch', 'localtime') AS INTEGER), sum(duration)"
            .. " FROM page_stat_data WHERE start_time >= ? GROUP BY 1, 2")
        row = stmt:reset():bind(from):step()
        while row do
            local d, hr, secs = row[1], tonumber(row[2]), tonumber(row[3]) or 0
            if d and hr and hr >= 0 and hr <= 23 then
                local rec = hours[d]
                if not rec then rec = {}; hours[d] = rec end
                rec[hr] = (rec[hr] or 0) + secs
            end
            row = stmt:step()
        end
        stmt:close()
        local today = os.date("%Y-%m-%d", midnight)
        if reuse then
            -- put back the days kept (those still in the window)
            for d, rec in pairs(b.days) do if days[d] == nil and d >= since_ymd then days[d] = rec end end
            for d, rec in pairs(b.hours) do if hours[d] == nil and d >= since_ymd then hours[d] = rec end end
        end
        if base and not (reuse and b.cut == midnight and b.since == since) then
            -- keep the days before today for the next read
            local kd, kh, ka = {}, {}, {}
            for d, rec in pairs(days) do if d < today then kd[d] = rec end end
            for d, rec in pairs(hours) do if d < today then kh[d] = rec end end
            for _, d in ipairs(all_days) do if d < today then ka[#ka + 1] = d end end
            local n = conn:rowexec("SELECT count(*) FROM page_stat_data WHERE start_time < " .. midnight)
            _before = { v = STATS_CACHE_V, base = base, since = since, cut = midnight, n = tonumber(n) or -1,
                days = kd, hours = kh, all_days = ka }
            diskSave("before", _before)
        else
            _before = b
        end
    end)
    conn:close()
    if not ok then _before = nil; error(err) end
    local nums = {}
    for _, d in ipairs(all_days) do
        local y, m, dd = A.parseYmd(d)
        if y then nums[#nums + 1] = A.dayNumber(y, m, dd) end
    end
    return { days = days, nums = nums, hours = hours }
end

--- A stamp that changes when anything a card shows may have: the reading
--- statistics, the history (a book opened or closed), the date, a setting.
--- Cheap (a few file dates): a card a home screen keeps on screen looks at it
--- when it's painted, to know it should draw itself again.
function D.changeKey()
    local l = lfs()
    local hist
    if l then
        local ok, dir = pcall(function() return require("datastorage"):getDataDir() end)
        hist = ok and dir and l.attributes(dir .. "/history.lua", "modification") or nil
    end
    -- (night mode too: the cards can have other colours then)
    local night = A.night() and ("n" .. tostring(A.nightThemeId()) .. A.nightLook()) or "d"
    return table.concat({ statsKey(), tostring(hist or 0), tostring(A.epoch or 0), night }, "|")
end

local rawStats = deferred("stats", {
    ttl = 900, key = statsKey,
    sig = function(v)
        local last = v.nums[#v.nums] or 0
        local today = v.days[os.date("%Y-%m-%d")]
        return table.concat({ #v.nums, last, today and today.pages or 0, today and today.secs or 0 }, ",")
    end,
}, loadStats)

--- Streak grace (Tools > Your reading): how many days in a row can go by
--- without reading before a streak breaks. 0 (as it comes): one whole day
--- without reading breaks it. A streak counts the days you read; the days
--- let off don't add to it.
function D.streakGrace()
    local g = math.floor(tonumber(A.get("streak_grace", 0)) or 0)
    return math.max(0, math.min(7, g))
end

--- The longest streak in a sorted list of day numbers (with the grace):
--- its length in days read, its first and its last day.
function D.longestStreak(nums, grace)
    local step = (grace or D.streakGrace()) + 1
    local best, best_first, best_last = 0, nil, nil
    local run, first = 0, nil
    for i, n in ipairs(nums) do
        if i > 1 and n - nums[i - 1] <= step then run = run + 1 else run, first = 1, n end
        if run > best then best, best_first, best_last = run, first, n end
    end
    return best, best_first, best_last
end

-- Today, this week and the streaks, worked out from the raw read.
local function deriveStats(raw)
    local days, nums = raw.days, raw.nums
    local t = os.date("*t")
    local today_n = A.dayNumber(t.year, t.month, t.day)
    local grace = D.streakGrace()
    local best = D.longestStreak(nums, grace)
    -- still going: read today, or (today not read yet) at most `grace` days
    -- missed since the last day read
    local streak = 0
    if #nums > 0 and nums[#nums] >= today_n - 1 - grace then
        streak = 1
        for i = #nums - 1, 1, -1 do
            if nums[i + 1] - nums[i] <= grace + 1 then streak = streak + 1 else break end
        end
    end
    local ws = D.weekStart()
    local back = (t.wday - ws) % 7
    local week = {}
    local wp, wsx = 0, 0
    for i = 0, 6 do
        local dt = os.time{ year = t.year, month = t.month, day = t.day - back + i, hour = 12 }
        local key = ymdAt(dt)
        local rec = days[key] or { pages = 0, secs = 0 }
        week[i + 1] = { key = key, pages = rec.pages, secs = rec.secs,
            wday = tonumber(os.date("%w", dt)) + 1, today = (i == back), future = (i > back) }
        wp, wsx = wp + rec.pages, wsx + rec.secs
    end
    local today = days[ymdAt(os.time())] or { pages = 0, secs = 0 }
    -- this year, month by month
    local month_pages, month_secs = {}, {}
    for m = 1, 12 do month_pages[m], month_secs[m] = 0, 0 end
    local prefix = string.format("%04d-", t.year)
    for key, rec in pairs(days) do
        if key:sub(1, 5) == prefix then
            local m = tonumber(key:sub(6, 7))
            if m and month_pages[m] then
                month_pages[m] = month_pages[m] + (rec.pages or 0)
                month_secs[m] = month_secs[m] + (rec.secs or 0)
            end
        end
    end
    -- the hour of day the reading happened: this month, the last 30 days, this year
    local hours = { month = {}, days30 = {}, year = {} }
    for _, k in pairs(hours) do for hr = 0, 23 do k[hr] = 0 end end
    local month_prefix = string.format("%04d-%02d-", t.year, t.month)
    local cut30 = ymdAt(os.time{ year = t.year, month = t.month, day = t.day - 29, hour = 12 })
    for key, rec in pairs(raw.hours or {}) do
        local in_year = key:sub(1, 5) == prefix
        local in_month = key:sub(1, 8) == month_prefix
        local in_30 = key >= cut30
        for hr, secs in pairs(rec) do
            if in_year then hours.year[hr] = hours.year[hr] + secs end
            if in_month then hours.month[hr] = hours.month[hr] + secs end
            if in_30 then hours.days30[hr] = hours.days30[hr] + secs end
        end
    end
    return {
        days = days, today = today, streak = streak, best = best,
        week = week, week_pages = wp, week_secs = wsx,
        month_pages = month_pages, month_secs = month_secs,
        hours = hours, hours_by_day = raw.hours or {},
    }
end

-- ─── reading not saved yet ───────────────────────────────────────────────────
-- KOReader's statistics plugin keeps the pages of a sitting in memory and
-- saves them when the book closes. Bookshelf 6 leaves the book open behind
-- the shelf after you go home (it closes it once you've been idle a while),
-- so the database has nothing of that sitting yet. These put in what the
-- open reader holds and hasn't saved: a walk over that sitting's pages.

local function dayStart()
    local t = os.date("*t")
    return os.time{ year = t.year, month = t.month, day = t.day, hour = 0, min = 0, sec = 0 }
end

--- Pages and seconds read since `since` (today, by default) that an open
--- reader holds and hasn't saved: 0, 0 when no book is open.
function D.unsaved(since)
    since = since or dayStart()
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    local ui = ok and type(ReaderUI) == "table" and ReaderUI.instance or nil
    local ps = ui and ui.statistics and ui.statistics.page_stat
    if type(ps) ~= "table" then return 0, 0 end
    local pages, secs = 0, 0
    for _, list in pairs(ps) do
        local counted = false
        if type(list) == "table" then
            for _, tup in ipairs(list) do
                local ts, dur = tonumber(tup[1]), tonumber(tup[2])
                if ts and dur and dur > 0 and ts >= since then
                    secs = secs + dur
                    if not counted then pages, counted = pages + 1, true end
                end
            end
        end
    end
    return pages, secs
end

-- The figures with today's unsaved reading put in. When the book has just
-- closed (its pages now in the database, which hasn't been read again yet),
-- the last ones are kept in until it has, so the numbers never dip back.
local _live = { raw = nil, p = 0, s = 0 }
local function withLive(st, raw)
    local p, s = D.unsaved()
    if p == 0 and s == 0 and _live.raw == raw then p, s = _live.p, _live.s end
    _live.raw, _live.p, _live.s = raw, p, s
    if p == 0 and s == 0 then return st end
    if _live.base == st and _live.vp == p and _live.vs == s then return _live.value end
    local v = {}
    for k, x in pairs(st) do v[k] = x end
    local had = st.today or { pages = 0, secs = 0 }
    v.today = { pages = (had.pages or 0) + p, secs = (had.secs or 0) + s }
    if (had.pages or 0) == 0 and p > 0 then
        v.streak = (st.streak or 0) + 1
        v.best = max(st.best or 0, v.streak)
    end
    local key = os.date("%Y-%m-%d")
    local days = {}
    for k, x in pairs(st.days or {}) do days[k] = x end
    days[key] = v.today
    v.days = days
    local week = {}
    for i, d in ipairs(st.week or {}) do
        if d.today then
            local d2 = {}
            for k, x in pairs(d) do d2[k] = x end
            d2.pages, d2.secs = (d.pages or 0) + p, (d.secs or 0) + s
            week[i] = d2
        else
            week[i] = d
        end
    end
    v.week = week
    v.week_pages, v.week_secs = (st.week_pages or 0) + p, (st.week_secs or 0) + s
    local m = os.date("*t").month
    if st.month_pages then
        local mp, ms = {}, {}
        for i = 1, 12 do mp[i], ms[i] = st.month_pages[i], st.month_secs and st.month_secs[i] or 0 end
        mp[m], ms[m] = (mp[m] or 0) + p, (ms[m] or 0) + s
        v.month_pages, v.month_secs = mp, ms
    end
    _live.base, _live.vp, _live.vs, _live.value = st, p, s, v
    return v
end

local _derived
--- Reading figures: a table, false (no statistics database) or nil (loading).
--- Today's figures take in what an open book hasn't saved yet.
function D.stats(refresh, sync)
    local raw = rawStats(refresh, sync)
    if not raw then return raw end
    local stamp = os.date("%Y-%m-%d") .. ":" .. tostring(D.weekStart())
    if not (_derived and _derived.raw == raw and _derived.stamp == stamp) then
        _derived = { raw = raw, stamp = stamp, value = deriveStats(raw) }
    end
    return withLive(_derived.value, raw)
end

-- ─── every page ever turned ──────────────────────────────────────────────────

-- The pages turned before the figures' window (and the first day read), read
-- once: they never change. Read again only when the window moves on.
local function loadPagesBefore()
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return false end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local out = { pages = 0, secs = 0 }
    local before = windowStart()
    local key
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        -- worked out before (this or an earlier start) and nothing it counts
        -- has changed: the same pages saved before the window, the same books
        pcall(function()
            local n = conn:rowexec("SELECT count(*) FROM page_stat_data WHERE start_time < " .. before)
            local n_books, sum_pages = conn:rowexec("SELECT count(*), total(pages) FROM book")
            key = table.concat({ STATS_CACHE_V, path, before, tostring(tonumber(n)), tostring(tonumber(n_books)),
                tostring(tonumber(sum_pages)) }, "|")
        end)
        local c = diskCache()
        local kept = c and c.data.pages_before
        if key and type(kept) == "table" and kept.key == key and type(kept.out) == "table" then
            out = kept.out
            return
        end
        local function count(tbl)
            local p, s2, first = conn:rowexec(string.format(
                "SELECT count(*), sum(s), min(dates) FROM ("
                .. " SELECT strftime('%%Y-%%m-%%d', start_time, 'unixepoch', 'localtime') AS dates,"
                .. " sum(duration) AS s FROM %s WHERE start_time < %d GROUP BY id_book, page, dates);", tbl, before))
            out.pages, out.secs, out.first = tonumber(p) or 0, tonumber(s2) or 0, first
        end
        if not pcall(count, "page_stat") then count("page_stat_data") end
        if key then diskSave("pages_before", { key = key, out = out }) end
    end)
    conn:close()
    if not ok then error(err) end
    return out
end
local pagesBefore = deferred("pages_before", {
    ttl = 86400, heavy = true, sticky = true,
    key = function() return statsPath() .. "|" .. os.date("%Y-%m-%d", windowStart()) end,
}, loadPagesBefore)

--- Every page turned (or this year's, period "year"): { pages =, first =
--- "YYYY-MM-DD" (the first day read) }, nil while loading, false without
--- statistics. Today's unsaved reading counts too (see D.stats).
function D.pagesTurned(refresh, period)
    local year = period == "year"
    -- (both asked for before either is waited on, so they load together;
    -- nil = still loading, so not `x and f() or false`, which turns nil into false)
    local b = false
    if not year then b = pagesBefore(refresh) end
    local st = D.stats(refresh)
    if not st then return st end
    local base, first = 0, nil
    if not year then
        if b == nil then return nil end
        if b then base, first = b.pages or 0, b.first end
    end
    local prefix = os.date("%Y-")
    local sum, first_w = 0, nil
    for k, rec in pairs(st.days or {}) do
        local p = rec.pages or 0
        if p > 0 and (not year or k:sub(1, 5) == prefix) then
            sum = sum + p
            if not first_w or k < first_w then first_w = k end
        end
    end
    return { pages = base + sum, first = first or first_w, year = year }
end

--- What the reading figures depend on, cheaply: the statistics file and
--- the day, and what an open book hasn't saved. A card that polls redraws
--- when this changes.
function D.statsSig()
    local p, s = D.unsaved()
    return statsKey() .. "|" .. p .. "," .. s
end

--- The reading figures as last worked out, without reading the database
--- again (nil if they never were). The reader panel uses these, so opening
--- the menu never starts a full read.
function D.statsCached()
    local s = _slots.stats
    local raw = s and s.value
    if type(raw) ~= "table" then return nil end
    local stamp = os.date("%Y-%m-%d") .. ":" .. tostring(D.weekStart())
    if not (_derived and _derived.raw == raw and _derived.stamp == stamp) then
        _derived = { raw = raw, stamp = stamp, value = deriveStats(raw) }
    end
    return _derived.value
end

-- ─── any one month ───────────────────────────────────────────────────────────

--- The books finished in month m of year y (newest first), from the twelve
--- months the Monthly page can show. nil while loading.
function D.finishedIn(refresh, y, m)
    local yr = D.year(refresh)
    if not yr then return nil end
    return (yr.recent or {})[ymKey(y, m)] or {}
end

--- A month's reading from the statistics: days in it, the days so far (all
--- of them for a past month), pages and seconds per day, the totals, and the
--- seconds read in each hour of the day.
function D.monthStats(st, y, m)
    local now = os.date("*t")
    local n_days = tonumber(os.date("%d", os.time{ year = y, month = m + 1, day = 0, hour = 12 })) or 30
    local current = (y == now.year and m == now.month)
    local out = { year = y, month = m, n_days = n_days, current = current,
        elapsed = current and min(now.day, n_days) or n_days, days = {}, pages = 0, secs = 0, hours = {} }
    for hr = 0, 23 do out.hours[hr] = 0 end
    if type(st) ~= "table" then return out end
    local prefix = ymKey(y, m) .. "-"
    for d = 1, n_days do
        local rec = st.days and st.days[prefix .. string.format("%02d", d)]
        if rec then
            out.days[d] = rec
            out.pages, out.secs = out.pages + (rec.pages or 0), out.secs + (rec.secs or 0)
        end
    end
    for key, rec in pairs(st.hours_by_day or {}) do
        if key:sub(1, 8) == prefix then
            for hr, secs in pairs(rec) do out.hours[hr] = out.hours[hr] + secs end
        end
    end
    return out
end

-- ─── how long each finished book took ───────────────────────────────────────
-- For every book finished this year: the reading time KOReader's statistics
-- recorded for it, the days it was read on, and how many calendar days it
-- took from the first session to the day it was marked finished. One pass
-- over the database for the whole list. Books are matched the way the
-- statistics plugin matches them: by the partial MD5 kept in the sidecar
-- (worked out from the file when the sidecar lacks it); when one MD5 has two
-- rows, the one opened last is the one being read into.

local _md5_cache = {}
local function bookMd5(fp)
    if _md5_cache[fp] then return _md5_cache[fp] end
    local md5
    pcall(function()
        md5 = require("docsettings"):open(fp):readSetting("partial_md5_checksum")
    end)
    if not md5 then
        pcall(function() md5 = require("util").partialMD5(fp) end)
    end
    _md5_cache[fp] = md5
    return md5
end
D.bookMd5 = bookMd5

-- ─── real reading days ───────────────────────────────────────────────────────
-- The finish-date correction, after the one in BrownTigerz's (TK's) Reading
-- Log for SimpleUI (AGPL-3.0): a day only counts as a reading day for a book
-- when something was actually read, at least READ_MIN_SECS seconds or
-- READ_MIN_PAGES different pages. Opening a finished book for a few seconds
-- is not reading it.
local READ_MIN_SECS, READ_MIN_PAGES = 60, 2
D.READ_MIN_SECS, D.READ_MIN_PAGES = READ_MIN_SECS, READ_MIN_PAGES

local SQL_BOOK_DAYS =
    "SELECT strftime('%Y-%m-%d', start_time, 'unixepoch', 'localtime') AS d,"
    .. " sum(duration), count(DISTINCT page), min(start_time)"
    .. " FROM page_stat_data WHERE id_book = ? GROUP BY d ORDER BY d"

-- Opens the statistics read-only and returns
--   { days(fp)     real reading days, oldest first: { ymd, secs, pages, first }
--                  (nil when the book is not in the statistics),
--     all_secs(fp) every second recorded, token opens included,
--     fix(fp, y, m, d) the corrected finish date, or nil to keep it,
--     close() }
-- or nil without a statistics database. Per-book days are kept until the
-- statistics change.
function D.finishFixer()
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return nil end
    local conn, q_id, q_days, broken
    local function open()
        if conn or broken then return conn ~= nil end
        local ok = pcall(function()
            local SQ3 = require("lua-ljsqlite3/init")
            conn = D.openStats(path)
            conn:exec("PRAGMA busy_timeout=200;")
            q_id = conn:prepare("SELECT id FROM book WHERE md5 = ? ORDER BY last_open DESC LIMIT 1")
            q_days = conn:prepare(SQL_BOOK_DAYS)
        end)
        if not ok then
            broken = true
            if conn then pcall(conn.close, conn) end
            conn = nil
        end
        return conn ~= nil
    end
    local key = statsKey()
    if D._days_key ~= key then D._days_key, D._days_cache = key, {} end
    local cache = D._days_cache
    local F = {}
    local function load(fp)
        local c = cache[fp]
        if c ~= nil then return c end
        c = false
        if not open() then return c end
        pcall(function()
            local md5 = bookMd5(fp)
            local row = md5 and q_id:reset():bind(md5):step()
            local id = row and tonumber(row[1])
            if not id then return end
            local real, total = {}, 0
            local r = q_days:reset():bind(id):step()
            while r do
                local secs, pages = tonumber(r[2]) or 0, tonumber(r[3]) or 0
                total = total + secs
                if secs >= READ_MIN_SECS or pages >= READ_MIN_PAGES then
                    real[#real + 1] = { ymd = r[1], secs = secs, pages = pages, first = tonumber(r[4]) }
                end
                r = q_days:step()
            end
            c = { real = real, total = total }
        end)
        cache[fp] = c
        return c
    end
    function F.days(fp) local c = load(fp); return c and c.real or nil end
    function F.all_secs(fp) local c = load(fp); return c and c.total or 0 end
    function F.fix(fp, y, m, d)
        local c = load(fp)
        if not c or #c.real == 0 then return nil end
        local stamped = string.format("%04d-%02d-%02d", y, m, d or 1)
        local last
        for _, day in ipairs(c.real) do
            if day.ymd <= stamped then last = day.ymd else break end
        end
        -- nothing read on or before that date: keep the date as saved
        if not last or last == stamped then return nil end
        local ly, lm, ld = last:match("^(%d+)%-(%d+)%-(%d+)$")
        return tonumber(ly), tonumber(lm), tonumber(ld)
    end
    function F.close()
        if not conn then return end
        pcall(function() q_id:close(); q_days:close() end)
        pcall(conn.close, conn)
        conn = nil
    end
    return F
end

local function computeLengths()
    local yr = D.year(nil, true)
    -- this year's books and the twelve months before, and the year the
    -- Yearly page is showing
    local list, seen = {}, {}
    for _, it in ipairs(yr and yr.list or {}) do seen[it.fp] = true; list[#list + 1] = it end
    local vy = A.viewYear and A.viewYear() or nil
    if vy and vy ~= (yr and yr.year) then
        local past = D.yearOf(nil, vy)
        if not past then
            -- not worked out yet: now
            past = _past_years[vy] and _past_years[vy](nil, true)
        end
        for _, it in ipairs(past and past.list or {}) do
            if not seen[it.fp] then seen[it.fp] = true; it.year = it.year or past.year; list[#list + 1] = it end
        end
    end
    for _, l in pairs(yr and yr.recent or {}) do
        for _, it in ipairs(l) do
            if not seen[it.fp] then seen[it.fp] = true; list[#list + 1] = it end
        end
    end
    local F = D.finishFixer()
    if not F then return false end
    local out = {}
    local ok, err = pcall(function()
        for _, it in ipairs(list) do
            local days = F.days(it.fp)
            if days then
                -- the reading up to the (corrected) finish day: token opens
                -- and any rereading afterwards don't stretch the book
                local end_ymd = string.format("%04d-%02d-%02d", it.year or yr.year, it.month, it.day or 1)
                local secs, read_days, first = 0, 0, nil
                for _, day in ipairs(days) do
                    if day.ymd <= end_ymd then
                        secs = secs + day.secs
                        read_days = read_days + 1
                        first = first or day.first
                    end
                end
                if read_days == 0 then
                    -- all of it after the saved date: count everything
                    secs = F.all_secs(it.fp)
                    read_days = #days
                    first = days[1] and days[1].first
                end
                local span
                local sy, sm, sd = ymdParts(D.bookDates(it.fp).start)
                if sy then first = os.time{ year = sy, month = sm, day = sd, hour = 12 } end
                if first then
                    local ft = os.date("*t", first)
                    local start_n = A.dayNumber(ft.year, ft.month, ft.day)
                    local end_n = A.dayNumber(it.year or yr.year, it.month, it.day or 1)
                    span = max(1, end_n - start_n + 1)
                end
                out[it.fp] = { secs = secs, read_days = read_days, span = span or read_days }
            end
        end
    end)
    F.close()
    if not ok then error(err) end
    return out
end

local rawLengths = deferred("lengths", {
    ttl = 900,
    key = function() return statsKey() .. "|" .. A.epoch .. "|" .. tostring(A.viewYear and A.viewYear()) end,
    sig = function(v)
        local n, secs = 0, 0
        for _, rec in pairs(v) do n = n + 1; secs = secs + (rec.secs or 0) end
        return n .. ":" .. secs
    end,
}, computeLengths)

--- The books finished this year (or, with month, in that month: of `year`,
--- this year when nil), each with secs / span / read_days, longest first by
--- `by` ("time" or "days"). nil while loading, false without a statistics
--- database.
function D.longest(refresh, month, by, year)
    local yr = (year and not month) and D.yearOf(refresh, year) or D.year(refresh)
    if not yr then return nil end
    local lengths = rawLengths(refresh)
    if lengths == nil then return nil end
    if lengths == false then return false end
    local rows = {}
    local src = yr.list or {}
    if month then src = (yr.recent or {})[ymKey(year or yr.year, month)] or {} end
    for _, it in ipairs(src) do
        local rec = lengths[it.fp]
        if rec and (rec.secs > 0 or (rec.span or 0) > 0) then
            rows[#rows + 1] = { fp = it.fp, title = it.title, author = it.author, month = it.month, day = it.day,
                secs = rec.secs, span = rec.span or 0, read_days = rec.read_days }
        end
    end
    local function key(r) if by == "days" then return r.span, r.secs end return r.secs, r.span end
    table.sort(rows, function(a, b)
        local a1, a2 = key(a)
        local b1, b2 = key(b)
        if a1 ~= b1 then return a1 > b1 end
        if a2 ~= b2 then return a2 > b2 end
        return (a.title or "") < (b.title or "")
    end)
    return rows
end

--- How long each finished book took, first reading day to finish day (span,
--- in days), for the Finish speed card: this year's books (or year y's, a
--- year the Yearly page stepped back to), or with period "12m" the last
--- twelve months'. Quickest first. nil while loading, false without a
--- statistics database.
function D.finishSpeeds(refresh, period, y)
    local yr
    if y and period ~= "12m" and y ~= tonumber(os.date("%Y")) then yr = D.yearOf(refresh, y) else yr = D.year(refresh) end
    if not yr then return nil end
    local lengths = rawLengths(refresh)
    if lengths == nil then return nil end
    if lengths == false then return false end
    local src = yr.list or {}
    if period == "12m" then
        local t = os.date("*t")
        local fy, fm = t.year - 1, t.month + 1
        if fm > 12 then fy, fm = fy + 1, fm - 12 end
        local from = ymKey(fy, fm)
        local seen = {}
        src = {}
        for key, l in pairs(yr.recent or {}) do
            if key >= from then
                for _, it in ipairs(l) do
                    if not seen[it.fp] then seen[it.fp] = true; src[#src + 1] = it end
                end
            end
        end
    end
    local rows = {}
    for _, it in ipairs(src) do
        local rec = lengths[it.fp]
        if rec and (rec.span or 0) > 0 then
            rows[#rows + 1] = { fp = it.fp, title = it.title, author = it.author, span = rec.span, secs = rec.secs,
                year = it.year, month = it.month, day = it.day }
        end
    end
    table.sort(rows, function(a, b)
        if a.span ~= b.span then return a.span < b.span end
        return (a.title or "") < (b.title or "")
    end)
    return rows
end

-- ─── when each book in progress was started ─────────────────────────────────
-- The first session the statistics recorded for each book on the Continue
-- reading list, and the reading time recorded for it so far, so the card can
-- say "4 days of reading, 2 h 14 m".

local STARTED_LIST = 10

local function readingKey()
    local fps = {}
    for _, it in ipairs(D.reading(STARTED_LIST)) do fps[#fps + 1] = it.fp end
    return table.concat(fps, "\n")
end

local function computeStarted()
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return false end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local out = {}
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        local q_id = conn:prepare("SELECT id FROM book WHERE md5 = ? ORDER BY last_open DESC LIMIT 1")
        local q_first = conn:prepare("SELECT min(start_time), sum(duration) FROM page_stat_data WHERE id_book = ?")
        for _, it in ipairs(D.reading(STARTED_LIST)) do
            local md5 = bookMd5(it.fp)
            local row = md5 and q_id:reset():bind(md5):step()
            local id = row and tonumber(row[1])
            local r = id and q_first:reset():bind(id):step()
            local first = r and tonumber(r[1])
            if first then out[it.fp] = { first = first, secs = tonumber(r[2]) or 0 } end
        end
        q_id:close(); q_first:close()
    end)
    conn:close()
    if not ok then error(err) end
    return out
end

local rawStarted = deferred("started", {
    ttl = 900,
    key = function() return statsKey() .. "|" .. readingKey() end,
    sig = function(v)
        local parts = {}
        for fp, t in pairs(v) do parts[#parts + 1] = fp .. "=" .. t.first .. ":" .. t.secs end
        table.sort(parts)
        return table.concat(parts, ",")
    end,
}, computeStarted)

--- How many days this book has been on the go (1 = started today), when it
--- was started, and the seconds spent reading it so far. nil when the
--- statistics have no session for it (or are still loading).
function D.dayOfBook(refresh, fp)
    local v = rawStarted(refresh)
    local rec = type(v) == "table" and v[fp]
    local sy, sm, sd = ymdParts(D.bookDates(fp).start)
    if sy then
        rec = { first = os.time{ year = sy, month = sm, day = sd, hour = 12 }, secs = rec and rec.secs or 0 }
    end
    if not rec then return nil end
    local ft, t = os.date("*t", rec.first), os.date("*t")
    local n = A.dayNumber(t.year, t.month, t.day) - A.dayNumber(ft.year, ft.month, ft.day) + 1
    return max(1, n), rec.first, rec.secs
end

-- ─── reading sessions ───────────────────────────────────────────────────────
-- A session is a run of page turns with no break longer than SESSION_GAP.
-- One row per session (start time, seconds read) for the trends window. The
-- grouping runs inside SQLite where window functions are available, and in
-- Lua over the raw rows where they are not.

local SESSION_GAP = 600
local TREND_DAYS, TREND_RECENT = 365, 90

local _sessions_kept

local function computeSessions()
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return false end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local since = os.time() - (TREND_DAYS + 2) * 86400
    local out = {}
    -- The sessions found last time (this start or an earlier one), all but
    -- the last, which may still be going on: only the pages from its start on
    -- are read again, as long as none before it changed. (Ones from before
    -- the window are dropped whole, not cut short; they're older than any
    -- trend looks at.)
    local kept
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        pcall(function()
            local c = diskCache()
            local k = _sessions_kept or (c and c.data.sessions)
            if type(k) == "table" and k.v == STATS_CACHE_V and k.path == path and type(k.list) == "table"
                    and (k.cut or 0) > since then
                local n = conn:rowexec("SELECT count(*) FROM page_stat_data WHERE start_time < " .. k.cut)
                if tonumber(n) == k.n then kept = k end
            end
        end)
        if kept then
            for _, ss in ipairs(kept.list) do
                if ss.start >= since then out[#out + 1] = ss end
            end
            since = kept.cut
        end
        local first_new = #out + 1
        local grouped = pcall(function()
            local stmt = conn:prepare(
                "WITH r AS (SELECT start_time AS s, duration AS d,"
                .. " LAG(start_time + duration) OVER (ORDER BY start_time) AS pe"
                .. " FROM page_stat_data WHERE start_time >= ?),"
                .. " g AS (SELECT s, d, CASE WHEN pe IS NULL OR s - pe > " .. SESSION_GAP .. " THEN 1 ELSE 0 END AS n FROM r),"
                .. " h AS (SELECT s, d, SUM(n) OVER (ORDER BY s ROWS UNBOUNDED PRECEDING) AS id FROM g)"
                .. " SELECT min(s), sum(d) FROM h GROUP BY id ORDER BY 1")
            local row = stmt:reset():bind(since):step()
            while row do
                out[#out + 1] = { start = tonumber(row[1]) or 0, secs = tonumber(row[2]) or 0 }
                row = stmt:step()
            end
            stmt:close()
        end)
        if not grouped then
            for i = #out, first_new, -1 do out[i] = nil end
            local stmt = conn:prepare("SELECT start_time, duration FROM page_stat_data WHERE start_time >= ? ORDER BY start_time")
            local row = stmt:reset():bind(since):step()
            local cur, last_end
            while row do
                local st, d = tonumber(row[1]) or 0, tonumber(row[2]) or 0
                if not cur or st - last_end > SESSION_GAP then
                    cur = { start = st, secs = 0 }
                    out[#out + 1] = cur
                end
                cur.secs = cur.secs + d
                last_end = max(last_end or 0, st + d)
                row = stmt:step()
            end
            stmt:close()
        end
        -- keep all but the last for next time
        local last = out[#out]
        if last and not (kept and kept.cut == last.start) then
            local list = {}
            for i = 1, #out - 1 do list[i] = out[i] end
            local n = conn:rowexec("SELECT count(*) FROM page_stat_data WHERE start_time < " .. last.start)
            _sessions_kept = { v = STATS_CACHE_V, path = path, cut = last.start, n = tonumber(n) or -1, list = list }
            diskSave("sessions", _sessions_kept)
        end
    end)
    conn:close()
    if not ok then _sessions_kept = nil; error(err) end
    return out
end

local rawSessions = deferred("sessions", {
    ttl = 900, key = statsKey,
    sig = function(v)
        local last = v[#v]
        return #v .. ":" .. (last and (last.start .. "+" .. last.secs) or "")
    end,
}, computeSessions)

-- ─── reading trends ─────────────────────────────────────────────────────────
-- Like the trends in Apple's Fitness app: each figure over the last 90 days
-- against the last 365, both ending yesterday so a half-read today does not
-- drag them down. Up (or within 3 %) = keep it going; further down = worth a
-- look; too little history = needs more data.

D.TREND_RECENT, D.TREND_DAYS = TREND_RECENT, TREND_DAYS

local TREND_DEFS = {
    { id = "time",    name = T("Time read"),      unit = T("min/day"),
      hint = T("A short session before bed would bring this back up.") },
    { id = "pages",   name = T("Pages"),          unit = T("pages/day"),
      hint = T("A few extra pages a day adds up fast.") },
    { id = "days",    name = T("Reading days"),   unit = T("days/week"),
      hint = T("Try ten minutes on the days you usually skip.") },
    { id = "session", name = T("Session length"), unit = T("min/session"),
      hint = T("Your sittings are shorter lately. One long read a week helps.") },
    { id = "speed",   name = T("Reading speed"),  unit = T("pages/hr"),
      hint = T("Slower pages can just mean a denser book.") },
    { id = "books",   name = T("Books finished"), unit = T("books/month"),
      hint = T("A couple of shorter reads would bring this back up.") },
}
D.TREND_DEFS = TREND_DEFS

--- Pure: the trends from the figures. days = { ["YYYY-MM-DD"] = {pages, secs} },
--- first_n = day number of the first day ever read, sessions = { {start, secs} },
--- finished = finish dates as day numbers, now = os.date("*t") for today.
function D.trendsFrom(days, first_n, sessions, finished, now)
    now = now or os.date("*t")
    local today_n = A.dayNumber(now.year, now.month, now.day)
    local span = first_n and (today_n - first_n) or 0
    -- session day numbers, worked out once
    local sess = {}
    for _, ss in ipairs(sessions or {}) do
        if (ss.secs or 0) >= 60 then
            local t = os.date("*t", ss.start)
            sess[#sess + 1] = { n = A.dayNumber(t.year, t.month, t.day), secs = ss.secs }
        end
    end
    -- the n_days ending yesterday, less any before the first day ever read
    local function window(n_days)
        local w = { len = 0, pages = 0, secs = 0, read_days = 0, sessions = 0, session_secs = 0, books = 0 }
        local lo = today_n - n_days
        if first_n and first_n > lo then lo = first_n end
        for k = 1, n_days do
            local n = today_n - k
            if n < lo then break end
            w.len = w.len + 1
            local key = os.date("%Y-%m-%d", os.time{ year = now.year, month = now.month, day = now.day - k, hour = 12 })
            local rec = days[key]
            if rec then
                w.pages, w.secs = w.pages + (rec.pages or 0), w.secs + (rec.secs or 0)
                if (rec.secs or 0) > 0 or (rec.pages or 0) > 0 then w.read_days = w.read_days + 1 end
            end
        end
        for _, ss in ipairs(sess) do
            if ss.n >= lo and ss.n < today_n then
                w.sessions, w.session_secs = w.sessions + 1, w.session_secs + ss.secs
            end
        end
        for _, fn in ipairs(finished or {}) do
            if fn >= lo and fn < today_n then w.books = w.books + 1 end
        end
        return w
    end
    local r, b = window(TREND_RECENT), window(TREND_DAYS)
    local enough = span >= 120 and b.read_days >= 30
    local function val(w, id)
        if w.len <= 0 then return nil end
        if id == "time" then return w.secs / 60 / w.len end
        if id == "pages" then return w.pages / w.len end
        if id == "days" then return w.read_days / (w.len / 7) end
        if id == "session" then return w.sessions > 0 and (w.session_secs / w.sessions / 60) or nil end
        if id == "speed" then return w.secs > 0 and (w.pages / (w.secs / 3600)) or nil end
        if id == "books" then return w.books / (w.len / 30.44) end
    end
    local function ready(id)
        if not enough then return false end
        if id == "session" then return r.sessions >= 5 and b.sessions >= 10 end
        if id == "speed" then return r.secs >= 3 * 3600 and b.secs >= 6 * 3600 end
        if id == "books" then return b.books >= 3 end
        return true
    end
    local out = {}
    for _, def in ipairs(TREND_DEFS) do
        local rv, bv = val(r, def.id), val(b, def.id)
        local item = { id = def.id, name = def.name, unit = def.unit, hint = def.hint, recent = rv, base = bv }
        if not ready(def.id) or not rv or not bv or bv <= 0 then
            item.group = "more"
        else
            item.ratio = rv / bv
            item.group = item.ratio >= 0.97 and "keep" or "look"
        end
        out[#out + 1] = item
    end
    return out, { history = span, enough = enough }
end

--- The trends (see D.trendsFrom), nil while loading, false without a
--- statistics database.
-- (worked out once for the same figures on the same day: a few hundred
-- days walked through, which a page turn shouldn't pay for every time)
local _trends = {}
function D.trends(refresh)
    local raw = rawStats(refresh)
    if raw == false then return false end
    local sessions = rawSessions(refresh)
    local yr = D.year(refresh)
    if not raw or sessions == nil or not yr then return nil end
    local today = os.date("%Y-%m-%d")
    if _trends.raw == raw and _trends.sessions == sessions and _trends.yr == yr and _trends.day == today then
        return _trends.v
    end
    local finished = {}
    for _, l in pairs(yr.recent or {}) do
        for _, it in ipairs(l) do
            if it.year and it.month then finished[#finished + 1] = A.dayNumber(it.year, it.month, it.day or 1) end
        end
    end
    local v = D.trendsFrom(raw.days, raw.nums[1], sessions or {}, finished, os.date("*t"))
    _trends = { raw = raw, sessions = sessions, yr = yr, day = today, v = v,
        inputs = { days = raw.days, first_n = raw.nums[1], sessions = sessions or {}, finished = finished } }
    return v
end

--- Pure: trend `id` block by block, oldest first, ending yesterday: 52 weeks
--- (books: 12 blocks of 30 days), each as trendsFrom works the figure out
--- ({ v, len, from_t }; v nil for a block before the first day read).
function D.trendSeriesFrom(inp, id, now)
    now = now or os.date("*t")
    local today_n = A.dayNumber(now.year, now.month, now.day)
    local first_n = inp.first_n
    local blk, nb = 7, 52
    if id == "books" then blk, nb = 30, 12 end
    local sess = {}
    for _, ss in ipairs(inp.sessions or {}) do
        if (ss.secs or 0) >= 60 then
            local t = os.date("*t", ss.start)
            sess[#sess + 1] = { n = A.dayNumber(t.year, t.month, t.day), secs = ss.secs }
        end
    end
    local out = {}
    for b = nb, 1, -1 do
        local k0 = (b - 1) * blk -- the block is days k0+1 .. k0+blk back
        local hi_n, lo_n = today_n - k0 - 1, today_n - k0 - blk
        local w = { len = 0, pages = 0, secs = 0, read_days = 0, sessions = 0, session_secs = 0, books = 0 }
        for k = k0 + 1, k0 + blk do
            local n = today_n - k
            if not first_n or n >= first_n then
                w.len = w.len + 1
                local key = os.date("%Y-%m-%d", os.time{ year = now.year, month = now.month, day = now.day - k, hour = 12 })
                local rec = inp.days and inp.days[key]
                if rec then
                    w.pages, w.secs = w.pages + (rec.pages or 0), w.secs + (rec.secs or 0)
                    if (rec.secs or 0) > 0 or (rec.pages or 0) > 0 then w.read_days = w.read_days + 1 end
                end
            end
        end
        local lo = first_n and math.max(lo_n, first_n) or lo_n
        for _, ss in ipairs(sess) do
            if ss.n >= lo and ss.n <= hi_n then w.sessions, w.session_secs = w.sessions + 1, w.session_secs + ss.secs end
        end
        for _, fn in ipairs(inp.finished or {}) do
            if fn >= lo and fn <= hi_n then w.books = w.books + 1 end
        end
        local v
        if w.len > 0 then
            if id == "time" then v = w.secs / 60 / w.len
            elseif id == "pages" then v = w.pages / w.len
            elseif id == "days" then v = w.read_days / (w.len / 7)
            elseif id == "session" then v = w.sessions > 0 and (w.session_secs / w.sessions / 60) or 0
            elseif id == "speed" then v = w.secs > 0 and (w.pages / (w.secs / 3600)) or 0
            elseif id == "books" then v = w.books / (w.len / 30.44) end
        end
        out[#out + 1] = { v = v, len = w.len,
            from_t = os.time{ year = now.year, month = now.month, day = now.day - k0 - blk, hour = 12 } }
    end
    return out, blk
end

--- Trend `id` block by block (see D.trendSeriesFrom), from the figures the
--- trends were last worked out from; nil before they have been.
function D.trendSeries(id)
    local inp = _trends.inputs
    if not inp then return nil end
    return D.trendSeriesFrom(inp, id, os.date("*t"))
end

-- ─── this week against last week ────────────────────────────────────────────
-- Like Apple Health's highlights: your average a day so far this week (month,
-- year) against the whole of last week (month, year). A today with no reading
-- yet is left out, so the morning does not drag the average down.

local PERIOD_WORDS = {
    week = { T("this week"), T("last week") }, month = { T("this month"), T("last month") }, year = { T("this year"), T("last year") },
}

--- Pure. days = { ["YYYY-MM-DD"] = {pages, secs} }, period "week"|"month"|"year",
--- metric "time"|"pages", now = os.date("*t"), ws = first weekday (1 = Sunday),
--- first_n = day number of the first day ever read (or nil).
function D.compareFrom(days, period, metric, now, ws, first_n)
    now = now or os.date("*t")
    now = os.date("*t", os.time{ year = now.year, month = now.month, day = now.day, hour = 12 }) -- fills in the weekday
    ws = ws or 2
    if not PERIOD_WORDS[period] then period = "week" end
    if metric ~= "pages" then metric = "time" end
    local today_n = A.dayNumber(now.year, now.month, now.day)
    local function at(k) -- the date k days before today
        return os.date("%Y-%m-%d", os.time{ year = now.year, month = now.month, day = now.day - k, hour = 12 })
    end
    local function value(rec)
        if not rec then return 0 end
        return metric == "pages" and (rec.pages or 0) or (rec.secs or 0) / 60
    end
    -- the current period: k = 0 (today) back to `back`
    local back, last_from, last_len
    if period == "week" then
        back = (now.wday - ws) % 7
        last_from, last_len = back + 1, 7
    elseif period == "month" then
        back = now.day - 1
        local prev_len = tonumber(os.date("%d", os.time{ year = now.year, month = now.month, day = 0, hour = 12 })) or 30
        last_from, last_len = back + 1, prev_len
    else
        back = (tonumber(os.date("%j", os.time{ year = now.year, month = now.month, day = now.day, hour = 12 })) or 1) - 1
        local prev_len = tonumber(os.date("%j", os.time{ year = now.year - 1, month = 12, day = 31, hour = 12 })) or 365
        last_from, last_len = back + 1, prev_len
    end
    -- the days gone by; today joins them once it has lifted the average (a
    -- half-read today never drags it down)
    local sum, n = 0, 0
    for k = back, 1, -1 do
        sum, n = sum + value(days[at(k)]), n + 1
    end
    local today_v = value(days[at(0)])
    if n > 0 and today_v > sum / n then
        sum, n = sum + today_v, n + 1
    end
    local lsum, ln = 0, 0
    for k = last_from, last_from + last_len - 1 do
        if not first_n or today_n - k >= first_n then
            lsum, ln = lsum + value(days[at(k)]), ln + 1
        end
    end
    local last = ln > 0 and lsum / ln or nil
    -- the first day of the period: today counts once it beats last time's average
    if n == 0 and last and today_v > last then sum, n = today_v, 1 end
    local this = n > 0 and sum / n or nil
    local words = PERIOD_WORDS[period]
    local unit = T(metric == "pages" and "pages" or "minutes")
    local sentence, dir
    if not this then
        sentence = ({ week = T("This week has only just started."),
            month = T("This month has only just started."), year = T("This year has only just started.") })[period]
    elseif not last then
        sentence = A.tr("Nothing to compare with %1 yet.", words[2])
    elseif last == 0 and this == 0 then
        sentence = A.tr("Nothing read %1 or %2 yet.", words[1], words[2])
    elseif this > last * 1.03 then
        dir = "up"
        sentence = A.tr("You're averaging more %1 a day %2 than %3.", unit, words[1], words[2])
    elseif this < last * 0.97 then
        dir = "down"
        sentence = A.tr("You're averaging fewer %1 a day %2 than %3.", unit, words[1], words[2])
    else
        dir = "same"
        sentence = A.tr("You're averaging about as many %1 a day %2 as %3.", unit, words[1], words[2])
    end
    -- what to call the two bars
    local label_this, label_last
    if period == "year" then
        label_this, label_last = tostring(now.year), tostring(now.year - 1)
    elseif period == "month" then
        label_this = A.date("%B", os.time{ year = now.year, month = now.month, day = 1, hour = 12 })
        label_last = A.date("%B", os.time{ year = now.year, month = now.month - 1, day = 1, hour = 12 })
    else
        label_this, label_last = T("This week"), T("Last week")
    end
    return { period = period, metric = metric, this = this, last = last, dir = dir, sentence = sentence,
        label_this = label_this, label_last = label_last, days_this = n, days_last = ln }
end

--- The comparison from the statistics, nil while loading, false without them.
function D.compare(refresh, period, metric)
    local raw = rawStats(refresh)
    if not raw then return raw end
    return D.compareFrom(raw.days, period, metric, os.date("*t"), D.weekStart(), raw.nums[1])
end

-- ─── monthly challenge ──────────────────────────────────────────────────────
-- One goal for the month. As it comes it is picked like Apple's monthly
-- challenge: the measure takes turns month by month (pages, then minutes,
-- then reading days) and the target is a tenth above your daily rate over
-- the last three months, for this month's length. Either can be set by hand.

D.CHALLENGE_METRICS = { "pages", "minutes", "days" }

local function monthTotals(days, y, m)
    local n_days = tonumber(os.date("%d", os.time{ year = y, month = m + 1, day = 0, hour = 12 })) or 30
    local tot = { pages = 0, minutes = 0, days = 0, n_days = n_days, by_day = {} }
    local prefix = ymKey(y, m) .. "-"
    for d = 1, n_days do
        local rec = days[prefix .. string.format("%02d", d)]
        local day = { pages = 0, minutes = 0, days = 0 }
        if rec then
            day.pages, day.minutes = rec.pages or 0, (rec.secs or 0) / 60
            if (rec.secs or 0) > 0 or (rec.pages or 0) > 0 then day.days = 1 end
            tot.pages = tot.pages + day.pages
            tot.minutes = tot.minutes + day.minutes
            tot.days = tot.days + day.days
        end
        tot.by_day[d] = day
    end
    return tot
end

local function roundTarget(metric, v, n_days)
    if metric == "days" then return A.clamp(math.ceil(v), 1, n_days) end
    if metric == "minutes" then
        local step = v >= 600 and 60 or 30
        return max(step, floor(v / step + 0.5) * step)
    end
    local step = v >= 2000 and 100 or 50
    return max(step, floor(v / step + 0.5) * step)
end

local CHALLENGE_DEFAULT = { pages = 300, minutes = 600, days = 12 }

--- Pure: this month's challenge. metric_pref "auto" or one of the metrics,
--- target_pref a number or nil (auto). now = os.date("*t") for this month.
function D.challengeFrom(days, metric_pref, target_pref, now)
    now = now or os.date("*t")
    local y, m = now.year, now.month
    local metric = metric_pref
    local auto_metric = not (metric == "pages" or metric == "minutes" or metric == "days")
    if auto_metric then metric = D.CHALLENGE_METRICS[(m - 1) % 3 + 1] end
    local cur = monthTotals(days or {}, y, m)
    local n_days = cur.n_days
    -- the last three whole months
    local sum, len = 0, 0
    for back = 1, 3 do
        local t = os.date("*t", os.time{ year = y, month = m - back, day = 1, hour = 12 })
        local mt = monthTotals(days or {}, t.year, t.month)
        sum, len = sum + mt[metric], len + mt.n_days
    end
    local target = tonumber(target_pref)
    local auto_target = not (target and target > 0)
    if auto_target then
        if sum > 0 and len > 0 then
            target = roundTarget(metric, sum / len * n_days * 1.1, n_days)
        else
            target = CHALLENGE_DEFAULT[metric]
        end
    end
    target = max(1, floor(target + 0.5))
    if metric == "days" then target = min(target, n_days) end
    local done = metric == "minutes" and floor(cur.minutes + 0.5) or cur[metric]
    local day = min(now.day, n_days)
    local left_days = n_days - day
    local remaining = max(0, target - done)
    -- what each day still to come (today counts) needs to bring
    local per_day = remaining > 0 and (remaining / max(1, left_days + 1)) or 0
    -- the running total, day by day, up to today
    local series, run = {}, 0
    for d = 1, day do
        run = run + (cur.by_day[d] and cur.by_day[d][metric] or 0)
        series[d] = run
    end
    return {
        series = series,
        metric = metric, target = target, done = done, frac = done / target,
        n_days = n_days, day = day, left_days = left_days, remaining = remaining,
        per_day = per_day, complete = done >= target,
        on_pace = done >= target * day / n_days,
        auto_metric = auto_metric, auto_target = auto_target, year = y, month = m,
    }
end

--- This month's challenge, nil while loading, false without statistics.
function D.challenge(refresh, metric_pref, target_pref)
    local raw = rawStats(refresh)
    if not raw then return raw end
    return D.challengeFrom(raw.days, metric_pref, target_pref)
end

-- ─── finish forecast ────────────────────────────────────────────────────────
-- When each book in progress will be done at the rate you have been reading
-- lately: its time left (worked out from your speed in that book, as Simple
-- UI's Currently reading shows it) over your average reading time a day across the last 30 days, or, for
-- a book with no time left on record, its pages left over your pages a day.

local FORECAST_DAYS = 30

--- Pure: the forecast for one book. avg = { secs = per day, pages = per day }.
function D.forecastFor(item, avg, now_t)
    now_t = now_t or os.time()
    local days
    if tonumber(item.left_min) and avg.secs > 0 then
        days = item.left_min * 60 / avg.secs
    elseif tonumber(item.pages) and avg.pages > 0 then
        days = item.pages * (1 - (item.pct or 0)) / avg.pages
    end
    if not days then return nil end
    days = max(0, math.ceil(days - 1e-9))
    local t = os.date("*t", now_t)
    local when = os.time{ year = t.year, month = t.month, day = t.day + days, hour = 12 }
    return { days = days, when = when }
end

--- Your reading a day over the last 30 days (today included).
function D.recentAverage(st)
    local out = { secs = 0, pages = 0, days = FORECAST_DAYS }
    if type(st) ~= "table" or type(st.days) ~= "table" then return out end
    local t = os.date("*t")
    for i = 0, FORECAST_DAYS - 1 do
        local rec = st.days[os.date("%Y-%m-%d", os.time{ year = t.year, month = t.month, day = t.day - i, hour = 12 })]
        if rec then out.secs, out.pages = out.secs + (rec.secs or 0), out.pages + (rec.pages or 0) end
    end
    out.secs, out.pages = out.secs / FORECAST_DAYS, out.pages / FORECAST_DAYS
    return out
end

--- Books finished this year so far, and where the year is heading at that rate.
function D.yearPace(yr)
    if type(yr) ~= "table" then return nil end
    local t = os.date("*t")
    local done = (yr.total or 0) + (select(2, D.yearGoal()) or 0)
    local days_in_year = tonumber(os.date("%j", os.time{ year = t.year, month = 12, day = 31, hour = 12 })) or 365
    local doy = tonumber(os.date("%j")) or 1
    local projected = doy >= 14 and floor(done / doy * days_in_year + 0.5) or nil
    return { done = done, projected = projected, goal = (D.yearGoal()) }
end

-- ─── the front light ────────────────────────────────────────────────────────
-- Brightness and warmth as 0..100, read from and set through KOReader's own
-- power device, the way its front light dialog does it.

local function powerd()
    local ok, Device = pcall(require, "device")
    if not (ok and Device) then return nil end
    local okp, pd = pcall(Device.getPowerDevice, Device)
    return okp and pd or nil, Device
end

function D.light()
    local pd, Device = powerd()
    local out = { has_light = false, has_warmth = false, level = 0, warmth = 0 }
    if not (pd and Device) then return out end
    local ok_fl, has = pcall(Device.hasFrontlight, Device)
    out.has_light = ok_fl and has and true or false
    if out.has_light then
        local lo, hi = tonumber(pd.fl_min) or 0, tonumber(pd.fl_max) or 100
        local cur = tonumber((pcall(pd.frontlightIntensity, pd)) and pd:frontlightIntensity()) or 0
        out.level = hi > lo and A.clamp(floor((cur - lo) / (hi - lo) * 100 + 0.5), 0, 100) or 0
        out.on = (pcall(pd.isFrontlightOn, pd)) and pd:isFrontlightOn() or cur > lo
    end
    local ok_nl, nl = pcall(Device.hasNaturalLight, Device)
    out.has_warmth = ok_nl and nl and true or false
    if out.has_warmth then
        out.warmth = tonumber((pcall(pd.frontlightWarmth, pd)) and pd:frontlightWarmth()) or 0
    end
    return out
end

--- Set the brightness to pct (1..100) of the light's range.
function D.setLight(pct)
    local pd = powerd()
    if not pd then return false end
    local lo, hi = tonumber(pd.fl_min) or 0, tonumber(pd.fl_max) or 100
    local v = lo + floor((hi - lo) * A.clamp(pct, 1, 100) / 100 + 0.5)
    v = A.clamp(max(v, lo + 1), lo, hi)
    pcall(pd.setIntensity, pd, v)
    if (pcall(pd.isFrontlightOff, pd)) and pd:isFrontlightOff() then pcall(pd.turnOnFrontlight, pd) end
    pcall(pd.updateResumeFrontlightState, pd)
    return true
end

--- Set the warmth to pct (0..100).
function D.setWarmth(pct)
    local pd = powerd()
    if not pd then return false end
    pcall(pd.setWarmth, pd, A.clamp(floor(pct + 0.5), 0, 100))
    return true
end

-- ─── the device: battery, storage, memory, Wi-Fi ─────────────────────────────
-- For the Device card. The battery, light and Wi-Fi are read each time (the
-- power device keeps them at hand); storage and memory mean a system call and
-- a file read, so they are read at most once a minute.

local _slow = { at = -1e9 }

-- Free and total space where the books are, in bytes, without starting `df`
-- (util.diskUsage forks the whole of KOReader to run it): statvfs, as df
-- itself does. f_bavail is what df calls Available.
local function diskSpace(path)
    local ok, total, free = pcall(function()
        local ffi = require("ffi")
        require("ffi/posix_h")
        local st = ffi.new("struct statvfs")
        if ffi.C.statvfs(path, st) ~= 0 then return nil end
        local unit = tonumber(st.f_frsize) or 0
        if unit <= 0 then unit = tonumber(st.f_bsize) or 0 end
        return tonumber(st.f_blocks) * unit, tonumber(st.f_bavail) * unit
    end)
    if ok and type(total) == "number" and total > 0 then return total, free end
    local ok_u, util = pcall(require, "util")
    if ok_u and util and util.diskUsage then
        local ok2, u = pcall(util.diskUsage, path)
        if ok2 and type(u) == "table" and tonumber(u.total) and tonumber(u.available) then
            return tonumber(u.total), tonumber(u.available)
        end
    end
    return nil
end

local function readSlow()
    local now = os.time()
    if now - _slow.at < 60 then return _slow end
    local out = { at = now }
    local ok_d, Device = pcall(require, "device")
    local home = ok_d and Device and Device.home_dir
    if type(home) ~= "string" or home == "" then
        home = G_reader_settings and G_reader_settings:readSetting("home_dir") or "."
    end
    out.disk_total, out.disk_free = diskSpace(home)
    -- the whole device's memory: how much is in use, of how much
    local ok_u, util = pcall(require, "util")
    if ok_u and util and util.calcFreeMem then
        local ok2, free, total = pcall(util.calcFreeMem)
        if ok2 and tonumber(free) and tonumber(total) and total > 0 then
            out.mem_total, out.mem_free = tonumber(total), tonumber(free)
        end
    end
    -- what KOReader itself takes (as Bookshelf's status line shows it)
    local fh = io.open("/proc/self/status", "r")
    if fh then
        local kb = (fh:read("*a") or ""):match("VmRSS:%s+(%d+)%s+kB")
        fh:close()
        if kb then out.mem_own = tonumber(kb) * 1024 end
    end
    _slow = out
    return out
end

--- { battery = { pct, charging, charged } | nil, light = D.light(),
---   wifi = { on, connected } | nil, disk_total, disk_free, mem_total, mem_free,
---   mem_own } (sizes in bytes; any of them nil when the device can't say)
function D.device()
    local out = {}
    local pd = powerd()
    if pd and pd.getCapacity then
        local ok, cap = pcall(pd.getCapacity, pd)
        if ok and type(cap) == "number" then
            local function call(name)
                if type(pd[name]) ~= "function" then return nil end
                local okv, v = pcall(pd[name], pd)
                return okv and v or nil
            end
            out.battery = { pct = A.clamp(floor(cap + 0.5), 0, 100),
                charging = call("isCharging") and true or false, charged = call("isCharged") and true or false }
        end
    end
    out.light = D.light()
    local ok_n, NM = pcall(require, "ui/network/manager")
    if ok_n and type(NM) == "table" and NM.isWifiOn then
        local ok1, on = pcall(NM.isWifiOn, NM)
        local ok2, conn = false, false
        if NM.isConnected then ok2, conn = pcall(NM.isConnected, NM) end
        if ok1 then out.wifi = { on = on and true or false, connected = (on and ok2 and conn) and true or false } end
    end
    local slow = readSlow()
    out.disk_total, out.disk_free = slow.disk_total, slow.disk_free
    out.mem_total, out.mem_free, out.mem_own = slow.mem_total, slow.mem_free, slow.mem_own
    return out
end

--- A short string that changes when what the Device card shows changes
--- (checked once a minute, so the card is only redrawn when it must be).
function D.deviceSig(d)
    d = d or D.device()
    local b, l, wf = d.battery or {}, d.light or {}, d.wifi or {}
    -- coarse steps for the sizes, which move a little all the time
    local function step(n, mib) return n and floor(n / 1048576 / mib) or "-" end
    return table.concat({ b.pct or "-", tostring(b.charging), tostring(b.charged), tostring(l.on), l.level or "-",
        l.warmth or "-", tostring(wf.on), tostring(wf.connected), step(d.disk_free, 100), step(d.mem_own, 16),
        d.mem_total and d.mem_free and floor((1 - d.mem_free / d.mem_total) * 20) or "-" }, "|")
end

--- Whether a toggle action is on right now: true / false, or nil when it is
--- not a toggle we can read.
function D.toggleState(entry)
    local action = type(entry) == "table" and type(entry.action) == "table" and entry.action or nil
    if not action then return nil end
    local id = next(action)
    if id == "toggle_wifi" or id == "wifi_on" then
        local ok, NM = pcall(require, "ui/network/manager")
        if ok and NM and NM.isWifiOn then
            local ok2, on = pcall(NM.isWifiOn, NM)
            if ok2 then return on and true or false end
        end
        return nil
    end
    if id == "night_mode" or id == "set_night_mode" then
        return G_reader_settings and G_reader_settings:isTrue("night_mode") or false
    end
    if id == "toggle_frontlight" then
        return D.light().on and true or false
    end
    return nil
end

-- ─── collections ─────────────────────────────────────────────────────────────

function D.collections()
    local ok, RC = pcall(require, "readcollection")
    if not (ok and RC and type(RC.coll) == "table") then return {} end
    local names = {}
    for name in pairs(RC.coll) do names[#names + 1] = name end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    return names, RC.default_collection_name
end

function D.collectionLabel(name)
    local ok, RC = pcall(require, "readcollection")
    if ok and RC and name == RC.default_collection_name then return T("Favorites") end
    return name
end

-- Files of a collection in the reader's own order.
function D.collection(name)
    local ok, RC = pcall(require, "readcollection")
    if not (ok and RC and type(RC.coll) == "table" and type(RC.coll[name]) == "table") then return nil end
    local items = {}
    for fp, item in pairs(RC.coll[name]) do
        items[#items + 1] = { fp = fp, order = type(item) == "table" and tonumber(item.order) or 0 }
    end
    table.sort(items, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.fp < b.fp
    end)
    local out = {}
    for _, it in ipairs(items) do out[#out + 1] = it.fp end
    return out
end

function D.inCollection(name, fp)
    local ok, RC = pcall(require, "readcollection")
    if not (ok and RC and type(RC.coll) == "table" and type(RC.coll[name]) == "table") then return false end
    return RC.coll[name][fp] ~= nil
end

-- ─── the library ─────────────────────────────────────────────────────────────
-- Every book under KOReader's home folder (Simple UI's library scan; see
-- A.host.libraryFiles), with its status. Titles, authors, series and genres
-- come from CoverBrowser's database in one read (A.host.libraryMeta), the
-- status from each book's sidecar. A book with no sidecar has never been
-- opened, which costs one file check.

local function statusFrom(fp)
    local pct, status, _, opened = D.progress(fp)
    if status == "reading" or status == "finished" or status == "on_hold" then return status end
    -- not started, by its status (Bookshelf: no status, or marked New)
    if status == "new" then return "unread" end
    pct = tonumber(pct)
    if opened and pct and pct > 0 then return pct >= 0.995 and "finished" or "reading" end
    return "unread"
end

-- Kept per book with its sidecar's modification time: a sidecar only changes
-- when its book is opened, so a recount re-reads only the books opened since.
local _status_memo = {}
local function bookStatus(fp)
    local ok, DocSettings = pcall(require, "docsettings")
    local l = lfs()
    if not (ok and DocSettings and DocSettings.findSidecarFile and l) then return statusFrom(fp) end
    local ok_f, sidecar = pcall(DocSettings.findSidecarFile, DocSettings, fp)
    if not ok_f then return statusFrom(fp) end
    if not sidecar then
        _status_memo[fp] = nil
        return "unread"
    end
    local mtime = l.attributes(sidecar, "modification") or 0
    local m = _status_memo[fp]
    if m and m.mtime == mtime then return m.status end
    local st = statusFrom(fp)
    _status_memo[fp] = { mtime = mtime, status = st }
    return st
end
D.bookStatus = bookStatus

-- "King, Stephen" -> "Stephen King"; anything else as it is.
local function authorName(a)
    if type(a) ~= "string" then return nil end
    a = a:match("^%s*(.-)%s*$")
    if a == "" then return nil end
    local last, first = a:match("^([^,]+),%s*([^,]+)$")
    if last and first then a = first .. " " .. last end
    return a
end
D.authorName = authorName

-- One book as the library cards use it, from CoverBrowser's record (or just
-- the file name when the book has not been indexed yet).
local function libBook(fp, meta, status)
    local name = (fp:match("([^/]+)$") or fp):gsub("%.[^.]+$", "")
    local authors = {}
    if type(meta) == "table" then
        local list = type(meta.authors) == "table" and meta.authors or { meta.author }
        for _, a in ipairs(list) do
            local n = authorName(a)
            if n then authors[#authors + 1] = n end
        end
    end
    local genres = {}
    if type(meta) == "table" and type(meta.genres) == "table" then
        for _, g in ipairs(meta.genres) do
            if type(g) == "string" and g:match("%S") then genres[#genres + 1] = g:match("^%s*(.-)%s*$") end
        end
    end
    local series = type(meta) == "table" and type(meta.series_name) == "string" and meta.series_name ~= "" and meta.series_name or nil
    return {
        fp = fp, status = status,
        title = (type(meta) == "table" and type(meta.title) == "string" and meta.title ~= "" and meta.title) or name,
        authors = authors, genres = genres, series = series,
        num = series and tonumber(type(meta) == "table" and meta.series_num) or nil,
    }
end
D.libBook = libBook

local function computeLibrary()
    local ok, paths = pcall(A.host.libraryFiles)
    if not ok or type(paths) ~= "table" then return false end
    local ok_m, all_meta = pcall(A.host.libraryMeta)
    if not (ok_m and type(all_meta) == "table") then all_meta = {} end
    local books, counts = {}, { unread = 0, reading = 0, on_hold = 0, finished = 0 }
    for _, fp in ipairs(paths) do
        if type(fp) == "string" then
            local meta = all_meta[fp]
            local st = bookStatus(fp)
            counts[st] = counts[st] + 1
            books[#books + 1] = libBook(fp, meta, st)
        end
    end
    return { books = books, counts = counts, total = #books }
end

-- Recounted at most every 15 minutes, and only while a card that needs it is
-- on screen; a settings change does not trigger a recount.
D.library = deferred("library", {
    ttl = 900, sticky = true, heavy = true,
    sig = function(v)
        local c = v.counts
        return table.concat({ v.total, c.unread, c.reading, c.on_hold, c.finished }, ",")
    end,
}, computeLibrary)

-- Count the library again on the next look.
function D.recountLibrary()
    if _slots.library then _slots.library.at = 0 end
end

-- Distinct genres or authors in the library, most books first: { {name, n} }.
function D.libraryValues(lib, field)
    local tally, order = {}, {}
    for _, b in ipairs(lib and lib.books or {}) do
        local seen = {}
        for _, v in ipairs(b[field] or {}) do
            local k = v:lower()
            if not seen[k] then
                seen[k] = true
                if not tally[k] then tally[k] = { name = v, n = 0 }; order[#order + 1] = k end
                tally[k].n = tally[k].n + 1
            end
        end
    end
    local out = {}
    for _, k in ipairs(order) do out[#out + 1] = tally[k] end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name:lower() < b.name:lower()
    end)
    return out
end

-- ─── most-read authors ───────────────────────────────────────────────────────
-- By books: finished books in the library, per author. By time: hours in the
-- statistics, per author (every book KOReader has timed, kept or not).

function D.authorsByBooks(lib)
    local tally, order = {}, {}
    for _, b in ipairs(lib and lib.books or {}) do
        if b.status == "finished" then
            for _, a in ipairs(b.authors) do
                local k = a:lower()
                if not tally[k] then tally[k] = { name = a, n = 0, books = 0 }; order[#order + 1] = k end
                tally[k].n = tally[k].n + 1
                tally[k].books = tally[k].books + 1
            end
        end
    end
    local out = {}
    for _, k in ipairs(order) do out[#out + 1] = tally[k] end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name:lower() < b.name:lower()
    end)
    return out
end

local function computeAuthorTime()
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return false end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local tally, order = {}, {}
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        local stmt = conn:prepare("SELECT authors, total_read_time FROM book WHERE total_read_time > 0")
        local row = stmt:step()
        while row do
            local secs = tonumber(row[2]) or 0
            local raw = type(row[1]) == "string" and row[1] or ""
            local names, seen = {}, {}
            for part in raw:gmatch("[^\n]+") do
                local n = authorName(part)
                if n and not seen[n:lower()] then seen[n:lower()] = true; names[#names + 1] = n end
            end
            for _, n in ipairs(names) do
                local k = n:lower()
                if not tally[k] then tally[k] = { name = n, n = 0, books = 0 }; order[#order + 1] = k end
                tally[k].n = tally[k].n + secs
                tally[k].books = tally[k].books + 1
            end
            row = stmt:step()
        end
        stmt:close()
    end)
    conn:close()
    if not ok then error(err) end
    local out = {}
    for _, k in ipairs(order) do out[#out + 1] = tally[k] end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name:lower() < b.name:lower()
    end)
    return out
end

D.authorTime = deferred("author_time", {
    ttl = 900, key = statsKey,
    sig = function(v) return #v .. ":" .. (v[1] and (v[1].name .. v[1].n) or "") end,
}, computeAuthorTime)

--- The most-read authors: { {name, n, books} } with n = books finished or
--- seconds read. nil while loading, false without the data.
function D.authors(refresh, by)
    if by == "time" then return D.authorTime(refresh) end
    local lib = D.library(refresh)
    if not lib then return lib end
    return D.authorsByBooks(lib)
end

-- ─── random pick ─────────────────────────────────────────────────────────────
-- A book you haven't started, from the whole library or one collection, and
-- only the genres or authors you choose. A book in a series stands in for the
-- series, and the series offers only its next book: the first one in order
-- that isn't finished, and only if that one isn't started yet either (if
-- you're in the middle of book 7, the series sits this one out).

D.PICK_EVERY = { "day", "week", "month", "tap" }

local function lowerSet(list)
    if type(list) ~= "table" or #list == 0 then return nil end
    local set = {}
    for _, v in ipairs(list) do if type(v) == "string" then set[v:lower()] = true end end
    return set
end

local function anyIn(list, set)
    for _, v in ipairs(list or {}) do if set[v:lower()] then return true end end
    return false
end

--- Pure: the books the pick can land on, sorted by file.
--- o = { coll = { [fp] = true } or nil, genres = { names } or nil, authors = { names } or nil }
function D.pickCandidates(books, o)
    o = o or {}
    local genres, authors = lowerSet(o.genres), lowerSet(o.authors)
    local series = {}
    for _, b in ipairs(books) do
        if b.series then
            local k = b.series:lower()
            series[k] = series[k] or {}
            table.insert(series[k], b)
        end
    end
    for _, list in pairs(series) do
        table.sort(list, function(a, b)
            if (a.num ~= nil) ~= (b.num ~= nil) then return a.num ~= nil end
            if a.num and b.num and a.num ~= b.num then return a.num < b.num end
            return a.title:lower() < b.title:lower()
        end)
    end
    local out, seen = {}, {}
    for _, b in ipairs(books) do
        if b.status == "unread"
                and (not o.coll or o.coll[b.fp])
                and (not genres or anyIn(b.genres, genres))
                and (not authors or anyIn(b.authors, authors)) then
            local pick = b
            if b.series then
                pick = nil
                for _, s in ipairs(series[b.series:lower()]) do
                    if s.status ~= "finished" then
                        if s.status == "unread" then pick = s end
                        break
                    end
                end
            end
            if pick and not seen[pick.fp] then
                seen[pick.fp] = true
                out[#out + 1] = pick
            end
        end
    end
    table.sort(out, function(a, b) return a.fp < b.fp end)
    return out
end

-- Where in the series a book sits: "Book 7 of 8", or nil.
function D.seriesPlace(books, b)
    if not (b and b.series) then return nil end
    local n, top = 0, 0
    for _, o in ipairs(books) do
        if o.series and o.series:lower() == b.series:lower() then
            n = n + 1
            if o.num and o.num > top then top = o.num end
        end
    end
    return b.num, max(n, floor(top))
end

-- The stretch of time one pick lasts: "2026-10-19", "w2026-10-19" (the
-- week's first day), "2026-10" or "tap".
function D.pickPeriod(every, now)
    now = now or os.time()
    if every == "tap" then return "tap" end
    if every == "month" then return os.date("%Y-%m", now) end
    if every == "week" then
        local t = os.date("*t", now)
        local back = (t.wday - D.weekStart()) % 7
        return "w" .. os.date("%Y-%m-%d", os.time{ year = t.year, month = t.month, day = t.day - back, hour = 12 })
    end
    return os.date("%Y-%m-%d", now)
end

local function hash(str)
    local h = 5381
    for i = 1, #str do h = (h * 33 + str:byte(i)) % 2147483647 end
    return h
end

--- Pure: which candidate a period lands on. n = how many times "Another"
--- was tapped this period; skip = a file to step over when there is a choice.
function D.pickAt(cands, period, n, skip)
    if #cands == 0 then return nil end
    local i = (hash(period .. "#" .. tostring(n or 0)) % #cands) + 1
    if skip and #cands > 1 and cands[i].fp == skip then i = i % #cands + 1 end
    return cands[i]
end

-- ─── today's reading, sitting by sitting ─────────────────────────────────────

--- Pure: rows = { {start, secs, book, title} } in time order -> sittings
--- { {start, stop, secs, title} } (a break of more than ten minutes ends one;
--- a sitting is named after the book it spent longest on).
function D.timelineFrom(rows, gap)
    gap = gap or SESSION_GAP
    local out, cur, last_end = {}, nil, nil
    for _, r in ipairs(rows) do
        if not cur or r.start - last_end > gap then
            cur = { start = r.start, stop = r.start, secs = 0, by_book = {} }
            out[#out + 1] = cur
        end
        cur.secs = cur.secs + r.secs
        cur.stop = max(cur.stop, r.start + r.secs)
        local k = r.book or 0
        local e = cur.by_book[k]
        if not e then e = { secs = 0, title = r.title }; cur.by_book[k] = e end
        e.secs = e.secs + r.secs
        last_end = max(last_end or 0, r.start + r.secs)
    end
    for _, s in ipairs(out) do
        local best
        for k, e in pairs(s.by_book) do
            if not best or e.secs > best.secs or (e.secs == best.secs and tostring(k) < tostring(best.k)) then
                best = { secs = e.secs, title = e.title, k = k }
            end
        end
        s.title = best and best.title or nil
        s.book = best and best.k or nil
        s.by_book = nil
    end
    return out
end

local function computeToday()
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return false end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local t = os.date("*t")
    local since = os.time{ year = t.year, month = t.month, day = t.day, hour = 0, min = 0, sec = 0 }
    local rows = {}
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        local stmt = conn:prepare("SELECT p.start_time, p.duration, p.id_book, b.title FROM page_stat_data p"
            .. " LEFT JOIN book b ON b.id = p.id_book WHERE p.start_time >= ? ORDER BY p.start_time")
        local row = stmt:reset():bind(since):step()
        while row do
            rows[#rows + 1] = { start = tonumber(row[1]) or 0, secs = tonumber(row[2]) or 0,
                book = tonumber(row[3]), title = type(row[4]) == "string" and row[4] or nil }
            row = stmt:step()
        end
        stmt:close()
    end)
    conn:close()
    if not ok then error(err) end
    return { day = os.date("%Y-%m-%d"), since = since, sittings = D.timelineFrom(rows) }
end

local rawToday = deferred("today", {
    ttl = 120, key = statsKey,
    sig = function(v)
        local last = v.sittings[#v.sittings]
        return v.day .. #v.sittings .. ":" .. (last and (last.start .. "+" .. last.secs) or "")
    end,
}, computeToday)

--- Today's sittings, nil while loading, false without statistics.
function D.today(refresh)
    local v = rawToday(refresh)
    if v and v.day ~= os.date("%Y-%m-%d") then return { day = os.date("%Y-%m-%d"), sittings = {} } end
    return v
end

-- ─── cover calendar ──────────────────────────────────────────────────────────
-- Which books were read on each day, from the statistics, and the file each
-- one is (for its cover). The statistics know a book by its checksum, and so
-- does its sidecar, so the reading history is matched by checksum: newest
-- first, each sidecar read once a session, stopping at the first match. A
-- book not found that way is matched by title against the library if it has
-- been counted already; failing that the day shows the title instead.

local _fp_md5, _md5_fp = {}, {}

local function sidecarMd5(fp)
    local v = _fp_md5[fp]
    if v == nil then
        v = false
        pcall(function()
            v = require("docsettings"):open(fp):readSetting("partial_md5_checksum") or false
        end)
        _fp_md5[fp] = v
        if v and not _md5_fp[v] then _md5_fp[v] = fp end
    end
    return v or nil
end

--- "The same book" for counting it once: its title and author, in lower case
--- with spaces and punctuation left out. nil without a title.
function D.bookKey(title, author)
    if type(title) ~= "string" or title == "" then return nil end
    local function norm(v) return type(v) == "string" and v:lower():gsub("[%s%p]", "") or "" end
    local t = norm(title)
    if t == "" then return nil end
    return t .. "|" .. norm(author)
end

local function fileForBook(md5, title)
    if md5 then
        -- a book logged by hand: its file, or (added by hand) its own key
        local logged = D._sessionFiles and D._sessionFiles[md5]
        if logged and D.fileExists(logged) then return logged end
        if md5:sub(1, 9) == "rl:added:" then return "added:" .. md5:sub(10) end
        local known = _md5_fp[md5]
        if known and D.fileExists(known) then return known end
        for _, e in ipairs(history()) do
            local fp = e.file
            if fp and _fp_md5[fp] == nil and D.fileExists(fp) and sidecarMd5(fp) == md5 then return fp end
        end
    end
    local lib = _slots.library and _slots.library.value
    if lib and type(title) == "string" and title ~= "" then
        local want = title:lower()
        for _, b in ipairs(lib.books) do
            if b.title:lower() == want then return b.fp end
        end
    end
    return nil
end
D.fileForBook = fileForBook

-- ─── finished: read to the end ───────────────────────────────────────────────
-- What "finished" means is the reader's choice (D.finishedBy):
--   marked  (the default) the book is marked finished, as the home screen
--           counts it (Simple UI's or Bookshelf's finished books)
--   read    the reading statistics show you reached the last 1% of the book;
--           the day you got there is the day it was finished
--   either  one or the other
-- KOReader's statistics plugin keeps a row for every page you read: which
-- page, out of how many pages the book had then, and when. So "when did I
-- reach the end" is a question for the statistics: the first page read past
-- 99% of the book since you last began it (a page in its first 10%). A book
-- read twice counts in the year of its latest read-through.

--- Count a book once when it's in the statistics twice (or there are two
--- copies of its file): the same title and author. On unless turned off.
function D.mergeBooks()
    return A.get("merge_books", true) ~= false
end

function D.finishedBy()
    local v = A.get("finished_by", "marked")
    if v ~= "read" and v ~= "either" then v = "marked" end
    return v
end

local END_AT, START_BELOW = 0.99, 0.10
local _ends = { key = nil, list = nil }

--- Every book the statistics show was read to the end:
--- { { fp, md5, title, time } }, fp nil when its file isn't found. false
--- without a statistics database.
function D.readToEnd()
    local merge = D.mergeBooks()
    local key = statsKey() .. (merge and "|m" or "")
    if _ends.key == key and _ends.list then return _ends.list end
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return false end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local per = {}   -- id -> { md5, title, restart, done_after, done_any }
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        local stmt = conn:prepare("SELECT p.id_book, p.start_time, CAST(p.page AS REAL) / p.total_pages, b.md5, b.title, b.authors, b.pages"
            .. " FROM page_stat_data p JOIN book b ON b.id = p.id_book"
            .. " WHERE p.total_pages > 0 AND (CAST(p.page AS REAL) / p.total_pages >= ?"
            .. " OR CAST(p.page AS REAL) / p.total_pages < ?)"
            .. " ORDER BY p.id_book, p.start_time")
        local row = stmt:reset():bind(END_AT, START_BELOW):step()
        while row do
            local id, t, frac = tonumber(row[1]), tonumber(row[2]) or 0, tonumber(row[3]) or 0
            local b = per[id]
            if not b then
                b = { md5 = row[4], title = row[5], authors = row[6], pages = tonumber(row[7]) }
                per[id] = b
            end
            if frac >= END_AT then
                -- the first time at the end in this read-through
                if not b.done_after then b.done_after = t end
                b.done_any = b.done_any or t
            else
                -- begun again: a later finish belongs to this read-through
                b.restart = t
                if b.done_after then b.prev, b.done_after = b.done_after, nil end
            end
            row = stmt:step()
        end
        stmt:close()
    end)
    pcall(conn.close, conn)
    if not ok then
        A.log("read-to-the-end query failed:", err)
        return false
    end
    -- One entry per book. KOReader's statistics can hold the same book twice
    -- (its file changed: Calibre rewrote its metadata, a new download, a
    -- converted copy, statistics synced from another reader), and both rows
    -- may reach the end: the same title and author are one book, finished at
    -- its latest read-through, with whichever file is found.
    local list, seen = {}, {}
    for id, b in pairs(per) do
        -- finished in this read-through, or (being read again now) the last one
        local t = b.done_after or b.prev
        if t then
            local md5 = type(b.md5) == "string" and b.md5 ~= "" and b.md5 or nil
            local title = type(b.title) == "string" and b.title or nil
            local e = { fp = fileForBook(md5, title), md5 = md5, title = title, time = t,
                authors = type(b.authors) == "string" and b.authors or nil, pages = b.pages }
            local k = merge and D.bookKey(title, b.authors) or nil
            if not k then k = "id:" .. tostring(id) end
            local o = seen[k]
            if not o then
                seen[k] = e
                list[#list + 1] = e
            else
                if t > o.time then o.time = t; o.md5 = md5 or o.md5; o.fp = e.fp or o.fp
                else o.fp = o.fp or e.fp end
            end
        end
    end
    _ends.key, _ends.list = key, list
    return list
end

-- The days from..to (times, to not included): { ["YYYY-MM-DD"] = { book, ... } },
-- each day's books read longest first: { title, author, secs, pages, fp }.
local function readDays(from_t, to_t)
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return false end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = D.openStats(path)
    local days, books = {}, {}
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=200;")
        local stmt = conn:prepare("SELECT strftime('%Y-%m-%d', p.start_time, 'unixepoch', 'localtime'), p.id_book,"
            .. " sum(p.duration), count(DISTINCT p.page), b.title, b.authors, b.md5,"
            -- how far through the book the day got (the furthest page)
            .. " max(CAST(p.page AS REAL) / NULLIF(p.total_pages, 0))"
            .. " FROM page_stat_data p JOIN book b ON b.id = p.id_book"
            .. " WHERE p.start_time >= ? AND p.start_time < ? GROUP BY 1, 2")
        local row = stmt:reset():bind(from_t, to_t):step()
        while row do
            local id = tonumber(row[2]) or 0
            local bk = books[id]
            if not bk then
                local author = type(row[6]) == "string" and row[6]:match("^[^\n]+") or nil
                bk = { title = type(row[5]) == "string" and row[5] or "", author = author,
                    md5 = type(row[7]) == "string" and row[7] or nil }
                books[id] = bk
            end
            local d = tostring(row[1])
            days[d] = days[d] or {}
            table.insert(days[d], { book = bk, secs = tonumber(row[3]) or 0, pages = tonumber(row[4]) or 0,
                pct = tonumber(row[8]) })
            row = stmt:step()
        end
        stmt:close()
    end)
    conn:close()
    if not ok then error(err) end
    for _, bk in pairs(books) do bk.fp = fileForBook(bk.md5, bk.title) end
    local out = {}
    for d, list in pairs(days) do
        table.sort(list, function(a, b) return a.secs > b.secs end)
        local day = {}
        for i, e in ipairs(list) do
            day[i] = { title = e.book.title, author = e.book.author, fp = e.book.fp, secs = e.secs, pages = e.pages,
                pct = e.pct and A.clamp(e.pct, 0, 1) or nil }
        end
        out[d] = day
    end
    return out
end

local function monthRange()
    local y, m = A.viewMonth()
    return os.time{ year = y, month = m, day = 1, hour = 0 }, os.time{ year = y, month = m + 1, day = 1, hour = 0 }, y .. "-" .. m
end

local function weekRange()
    local t = os.date("*t")
    local back = (t.wday - D.weekStart()) % 7
    local from = os.time{ year = t.year, month = t.month, day = t.day - back, hour = 0 }
    local to = os.time{ year = t.year, month = t.month, day = t.day - back + 7, hour = 0 }
    return from, to, os.date("%Y-%m-%d", from)
end

local function daysSig(v)
    local keys = {}
    for d, list in pairs(v) do
        local secs = 0
        for _, e in ipairs(list) do secs = secs + e.secs end
        keys[#keys + 1] = d .. "=" .. #list .. ":" .. secs .. ":" .. tostring(list[1] and list[1].fp)
    end
    table.sort(keys)
    return table.concat(keys, ";")
end

local coverMonth = deferred("cover_month", {
    ttl = 600, sig = daysSig,
    key = function() local _, _, k = monthRange(); return statsKey() .. "|" .. k end,
}, function() local from, to = monthRange(); return readDays(from, to) end)

local coverWeek = deferred("cover_week", {
    ttl = 600, sig = daysSig,
    key = function() local _, _, k = weekRange(); return statsKey() .. "|" .. k .. "|" .. D.weekStart() end,
}, function() local from, to = weekRange(); return readDays(from, to) end)

--- The books read each day of the month the Monthly page shows ("month") or
--- of this week ("week"). nil while loading, false without statistics.
function D.coverDays(refresh, which, sync)
    if which == "week" then return coverWeek(refresh, sync) end
    return coverMonth(refresh, sync)
end
D.readDays = readDays

-- Pages read in each book this year, this month or this week, for a goal that
-- counts one collection: { [file] = pages }. A book the statistics can't tie
-- to a file isn't counted (it can't be in a collection anyway).
local function periodRange(period)
    local t = os.date("*t")
    if period == "week" then
        local from, to, k = weekRange()
        return from, to, "w" .. k
    elseif period == "month" then
        return os.time{ year = t.year, month = t.month, day = 1, hour = 0 },
            os.time{ year = t.year, month = t.month + 1, day = 1, hour = 0 }, "m" .. t.year .. "-" .. t.month
    end
    return os.time{ year = t.year, month = 1, day = 1, hour = 0 },
        os.time{ year = t.year + 1, month = 1, day = 1, hour = 0 }, "y" .. t.year
end

local function bookSig(v)
    local keys = {}
    for fp, n in pairs(v) do keys[#keys + 1] = fp .. "=" .. n end
    table.sort(keys)
    return table.concat(keys, ";")
end

local _pages_by_book = {}
--- nil while loading, false without statistics.
function D.pagesByBook(refresh, period, sync)
    if period ~= "week" and period ~= "month" then period = "year" end
    local slot = _pages_by_book[period]
    if not slot then
        slot = deferred("pages_by_book_" .. period, {
            ttl = 600, sig = bookSig,
            key = function() local _, _, k = periodRange(period); return statsKey() .. "|" .. k .. "|" .. D.weekStart() end,
        }, function()
            local from, to = periodRange(period)
            local days = readDays(from, to)
            if not days then return days end
            local out = {}
            for _, list in pairs(days) do
                for _, e in ipairs(list) do
                    if e.fp then out[e.fp] = (out[e.fp] or 0) + (e.pages or 0) end
                end
            end
            return out
        end)
        _pages_by_book[period] = slot
    end
    return slot(refresh, sync)
end

--- The files of a collection as a set, or nil when there's no such collection.
function D.collectionSet(name)
    if not name or name == "" then return nil end
    local ok, RC = pcall(require, "readcollection")
    if not (ok and RC and type(RC.coll) == "table" and type(RC.coll[name]) == "table") then return nil end
    local set, n = {}, 0
    for fp in pairs(RC.coll[name]) do set[fp] = true; n = n + 1 end
    return set, n
end

--- Which books a quote card picks from, as the reader ticked them, each quote
--- card its own (`name`: "quote" for Quote of the day, "quote2"… for the
--- others; nil is Quote of the day):
---   <name>_inc = { colls = { names }, books = { files } }: only these (none
---     ticked: every book)
---   <name>_exc = the same: never these (they win over <name>_inc)
--- (1.5.1's first test builds had quote_from = "only"/"except" and one
--- quote_coll; that becomes the same thing here.)
local function quoteSelRaw(key)
    local v = A.get(key, nil)
    local out = { colls = {}, books = {} }
    if type(v) == "table" then
        for _, c in ipairs(type(v.colls) == "table" and v.colls or {}) do
            if type(c) == "string" then out.colls[#out.colls + 1] = c end
        end
        for _, f in ipairs(type(v.books) == "table" and v.books or {}) do
            if type(f) == "string" then out.books[#out.books + 1] = f end
        end
    end
    return out
end

local function migrateQuoteFrom()
    local mode, coll = A.get("quote_from", nil), A.get("quote_coll", nil)
    if mode == nil and coll == nil then return end
    if (mode == "only" or mode == "except") and type(coll) == "string" and coll ~= "" then
        local key = mode == "only" and "quote_inc" or "quote_exc"
        local sel = quoteSelRaw(key)
        sel.colls[#sel.colls + 1] = coll
        A.set(key, sel)
    end
    A.set("quote_from", nil)
    A.set("quote_coll", nil)
end

local function selKey(which, name)
    return (name or "quote") .. (which == "exc" and "_exc" or "_inc")
end

--- What's ticked under Include ("inc") or Exclude ("exc") for card `name`.
function D.quoteSel(which, name)
    migrateQuoteFrom()
    return quoteSelRaw(selKey(which, name))
end

--- Tick or untick a collection (kind "colls") or a book ("books").
function D.quoteToggle(which, kind, value, name)
    local key = selKey(which, name)
    local sel = D.quoteSel(which, name)
    local list, found = {}, false
    for _, v in ipairs(sel[kind]) do
        if v == value then found = true else list[#list + 1] = v end
    end
    if not found then list[#list + 1] = value end
    sel[kind] = list
    A.set(key, (#sel.colls + #sel.books > 0) and sel or nil)
end

--- Is it ticked?
function D.quoteTicked(which, kind, value, name)
    for _, v in ipairs(D.quoteSel(which, name)[kind]) do if v == value then return true end end
    return false
end

-- The files a selection stands for (its books and its collections' books),
-- and whether anything in it still exists.
local function selFiles(sel)
    local set, any = {}, false
    for _, f in ipairs(sel.books) do set[f] = true; any = true end
    for _, c in ipairs(sel.colls) do
        local cs = D.collectionSet(c)
        if cs then
            any = true
            for f in pairs(cs) do set[f] = true end
        end
    end
    return set, any
end

--- Returns a test fp -> true when that book may be quoted, and a key that
--- changes whenever the answer could (the ticks, or a collection's books);
--- or nil when every book may be (nothing ticked, or only collections that
--- are gone).
function D.quoteFilter(name)
    local inc, inc_any = selFiles(D.quoteSel("inc", name))
    local exc, exc_any = selFiles(D.quoteSel("exc", name))
    if not inc_any and not exc_any then return nil end
    local function keyOf(set)
        local files = {}
        for f in pairs(set) do files[#files + 1] = f end
        table.sort(files)
        return table.concat(files, "\n")
    end
    return function(fp)
        if exc[fp] then return false end
        if inc_any then return inc[fp] == true end
        return true
    end, (inc_any and ("+" .. keyOf(inc)) or "") .. "|" .. (exc_any and ("-" .. keyOf(exc)) or "")
end

--- A highlight's colour as KOReader names it ("yellow", "gray"…), or nil for
--- one without (made before KOReader had colours: never left out).
function D.hlColour(c)
    if type(c) ~= "string" or not c:match("%S") then return nil end
    c = c:lower():match("^%s*(.-)%s*$")
    if c == "grey" then c = "gray" end
    return c
end

--- The highlight colours card `name` leaves out (<name>_skip_colors, a list
--- of names): a set and a key that changes with it, or nil for none.
function D.quoteSkipColours(name)
    local list = A.get((name or "quote") .. "_skip_colors", nil)
    if type(list) ~= "table" or #list == 0 then return nil end
    local set, names = {}, {}
    for _, c in ipairs(list) do
        c = D.hlColour(c)
        if c and not set[c] then set[c] = true; names[#names + 1] = c end
    end
    if #names == 0 then return nil end
    table.sort(names)
    return set, table.concat(names, ",")
end

--- May this highlight be quoted? (its colour isn't left out)
function D.quoteColourOk(h, skip)
    if skip == nil then skip = D.quoteSkipColours() end
    return not (skip and h and h.color and skip[h.color])
end

--- The colours of the highlights in the books the quote cards draw from,
--- in KOReader's order (others after): for the settings.
local KO_COLOURS = { "red", "orange", "yellow", "green", "olive", "cyan", "blue", "purple", "gray" }
function D.highlightColours(name)
    local seen = {}
    local hl = D.highlights(nil, true)
    for _, b in ipairs(hl and hl.books or {}) do
        for _, e in ipairs(b.list) do if e.color then seen[e.color] = true end end
    end
    -- (a colour left out stays on the list, to be put back)
    local skip = D.quoteSkipColours(name)
    for c in pairs(skip or {}) do seen[c] = true end
    local out = {}
    for _, c in ipairs(KO_COLOURS) do if seen[c] then out[#out + 1] = c; seen[c] = nil end end
    local rest = {}
    for c in pairs(seen) do rest[#rest + 1] = c end
    table.sort(rest)
    for _, c in ipairs(rest) do out[#out + 1] = c end
    return out
end

-- ─── your highlights ─────────────────────────────────────────────────────────
-- Read from each book's sidecar (KOReader's "annotations", or the older
-- "highlight" table), once per sidecar version: a sidecar only changes when
-- its book is opened, so a re-read touches only the books opened since.

local _hl_memo = {}
local HL_TEXT_MAX = 700

local function clipText(s)
    s = s:gsub("%s+", " "):match("^%s*(.-)%s*$")
    if #s > HL_TEXT_MAX then
        s = (s:sub(1, HL_TEXT_MAX):match("^(.-)%s+%S*$") or s:sub(1, HL_TEXT_MAX)) .. "\xE2\x80\xA6"
    end
    return s
end

--- A book's highlights: { {text, note, chapter, datetime}, ... } in the order made.
function D.highlightsOf(fp)
    local okd, DocSettings = pcall(require, "docsettings")
    local l = lfs()
    if not (okd and DocSettings and DocSettings.findSidecarFile and l and type(fp) == "string") then return {} end
    local ok, sidecar = pcall(DocSettings.findSidecarFile, DocSettings, fp)
    if not ok or not sidecar then _hl_memo[fp] = nil; return {} end
    local mtime = l.attributes(sidecar, "modification") or 0
    local m = _hl_memo[fp]
    if m and m.mtime == mtime then return m.list end
    local list = {}
    pcall(function()
        local ds = DocSettings:open(fp)
        local ann = ds:readSetting("annotations")
        if type(ann) == "table" and #ann > 0 then
            for _, a in ipairs(ann) do
                -- a highlight has a drawer; a plain page bookmark does not
                if type(a) == "table" and a.drawer and type(a.text) == "string" and a.text:match("%S") then
                    local note = type(a.note) == "string" and a.note:match("%S") and clipText(a.note) or nil
                    list[#list + 1] = { text = clipText(a.text), note = note,
                        chapter = type(a.chapter) == "string" and a.chapter or nil,
                        color = D.hlColour(a.color),
                        datetime = type(a.datetime) == "string" and a.datetime or nil }
                end
            end
        else
            local hl = ds:readSetting("highlight")
            if type(hl) == "table" then
                local pages = {}
                for page in pairs(hl) do pages[#pages + 1] = page end
                table.sort(pages, function(a, b) return tostring(a) < tostring(b) end)
                for _, page in ipairs(pages) do
                    for _, h in ipairs(type(hl[page]) == "table" and hl[page] or {}) do
                        if type(h) == "table" and type(h.text) == "string" and h.text:match("%S") then
                            list[#list + 1] = { text = clipText(h.text),
                                datetime = type(h.datetime) == "string" and h.datetime or nil }
                        end
                    end
                end
            end
        end
    end)
    _hl_memo[fp] = { mtime = mtime, list = list }
    return list
end

local HL_SCAN = 300

-- Every book in the reading history that has highlights: { {fp, list}, ... }.
local function computeHighlights()
    local out, seen, total = {}, {}, 0
    local hist = history()
    for i = 1, min(#hist, HL_SCAN) do
        local fp = hist[i] and hist[i].file
        if fp and not seen[fp] and D.fileExists(fp) then
            seen[fp] = true
            local list = D.highlightsOf(fp)
            if #list > 0 then
                out[#out + 1] = { fp = fp, list = list }
                total = total + #list
            end
        end
    end
    return { books = out, total = total }
end

D.highlights = deferred("highlights", {
    ttl = 1800, sticky = true, heavy = true,
    sig = function(v) return v.total .. ":" .. #v.books end,
}, computeHighlights)

--- Pure: 1..n in an order of their own for `day`, the same all day (the
--- quote cards walk through it).
local _order = {}
function D.dayOrder(n, day)
    local key = n .. "|" .. tostring(day)
    if _order.key == key then return _order.list end
    local h = 5381
    for i = 1, #key do h = (h * 33 + key:byte(i)) % 2147483647 end
    local seed = h > 0 and h or 1
    local list = {}
    for i = 1, n do list[i] = i end
    for i = n, 2, -1 do
        seed = (seed * 48271) % 2147483647
        local j = (seed % i) + 1
        list[i], list[j] = list[j], list[i]
    end
    _order.key, _order.list = key, list
    return list
end

-- ─── quote of the day ────────────────────────────────────────────────────────
-- One of your highlights a day, from the books in your history (see
-- A.host.quoteOfTheDay). It keeps a count of each book's highlights and opens
-- only the sidecar it picks from.

D.hasQuotes = function() return true end

local quoteSlot = deferred("quote", {
    ttl = 600,
    -- (a new pick when the books it may quote change; see D.quoteFilter)
    key = function()
        local _, fkey = D.quoteFilter()
        local _, ckey = D.quoteSkipColours()
        return os.date("%Y-%m-%d") .. (fkey and ("|" .. fkey) or "") .. (ckey and ("|" .. ckey) or "")
    end,
    sig = function(v) return v and tostring(v.text) .. tostring(v.filepath) or "" end,
}, function()
    return A.host.quoteOfTheDay() or false
end)

function D.quote(refresh, sync) return quoteSlot(refresh, sync) end

--- The quote Quote of the day showed last, without looking for one.
function D.quotePeek()
    local slot = _slots.quote
    return slot and slot.value or nil
end

-- Step to another quote (and show it straight away).
function D.nextQuote()
    pcall(A.host.rerollQuote)
    _slots.quote.at = 0
    quoteSlot(nil, true)
end

-- ─── covers ──────────────────────────────────────────────────────────────────
-- Through Simple UI's cover cache: the cover cropped to fill exactly w x h,
-- cached there, and queued for extraction when CoverBrowser has not indexed
-- the book yet (the card is redrawn when it lands; see modules.lua). Without
-- Simple UI, from CoverBrowser's database directly, scaled here.
--
-- Scaled covers kept here are only ever DROPPED (never freed): a card still on
-- screen may be holding that bitmap, and Blitbuffer frees the memory itself
-- once nothing refers to it.

local _covers, _cover_order, _cover_bytes = {}, {}, 0
local COVER_BUDGET = 12 * 1024 * 1024
local _cover_miss = {}

-- Files whose cover was asked for while it was still being extracted, by
-- module: modules.lua checks them and redraws the card when they arrive.
D.cover_owner = nil
D.cover_pending = {}

local function bbBytes(bb)
    local ok, n = pcall(function() return tonumber(bb.stride) * bb:getHeight() end)
    return ok and n or 0
end

-- A light unsharp mask (3 x 3) for a small cover, so it stays crisp on
-- e-ink after shrinking. Works on the 8-bit grey and 32-bit colour bitmaps;
-- any other kind is left as it is.
local function sharpen(bb, amount)
    local ffi = require("ffi")
    local BB = require("ffi/blitbuffer")
    local t = bb:getType()
    local bpp = (t == BB.TYPE_BB8 and 1) or (t == BB.TYPE_BBRGB32 and 4) or nil
    if not bpp or bb:getRotation() ~= 0 or bb:getInverse() ~= 0 then return end
    local w, h = bb:getWidth(), bb:getHeight()
    local stride = tonumber(bb.stride)
    if w < 3 or h < 3 or not stride or stride < w * bpp then return end
    local dst = ffi.cast("uint8_t*", bb.data)
    local n = stride * h
    local src = ffi.new("uint8_t[?]", n)
    ffi.copy(src, dst, n)
    local chans = bpp == 1 and 1 or 3
    for y = 1, h - 2 do
        local row = y * stride
        for x = 1, w - 2 do
            local base = row + x * bpp
            for ch = 0, chans - 1 do
                local i = base + ch
                local around = src[i - stride - bpp] + src[i - stride] + src[i - stride + bpp]
                    + src[i - bpp] + src[i + bpp]
                    + src[i + stride - bpp] + src[i + stride] + src[i + stride + bpp]
                local c = src[i]
                local v = c + amount * (c - around / 8)
                dst[i] = v < 0 and 0 or (v > 255 and 255 or floor(v + 0.5))
            end
        end
    end
end
D._sharpen = sharpen

local function keepCover(key, bb)
    _covers[key] = bb
    _cover_order[#_cover_order + 1] = key
    _cover_bytes = _cover_bytes + bbBytes(bb)
    while _cover_bytes > COVER_BUDGET and #_cover_order > 1 do
        local old = table.remove(_cover_order, 1)
        local obb = _covers[old]
        if obb then _cover_bytes = _cover_bytes - bbBytes(obb) end
        _covers[old] = nil
    end
end

--- A bitmap at least w x h, scaled so the cover fills that box (the caller
--- crops the overhang). align = "top" crops from the top where it can.
--- sharp: sharpened a little (small covers that are also turned, like the
--- polaroids), as a copy of our own. nil when the book has no cover (or it
--- is not extracted yet).
-- A cover handed over for one book (the reader panel gives the open book's,
-- which no cover cache may hold yet). Kept until another replaces it.
local _seed = {}
function D.seedCover(fp, bb)
    if _seed.bb and _seed.bb ~= bb then pcall(_seed.bb.free, _seed.bb) end
    _seed = { fp = fp, bb = bb }
end

function D.cover(fp, w, h, align, sharp)
    if type(fp) ~= "string" or w < 2 or h < 2 then return nil end
    w, h = floor(w), floor(h)
    local key = fp .. "\0" .. w .. "x" .. h .. (sharp and "\0s" or "")
    if sharp and _covers[key] then return _covers[key] end
    -- a book added by hand: its own picture, if it has one
    local custom
    if fp:sub(1, 6) == "added:" then
        custom = D.addedCover(fp:sub(7))
        if not custom then return nil end
    elseif fp:sub(1, 4) == "pic:" then
        -- (a picture on its own: the Add a book form, before it's saved)
        custom = fp:sub(5)
        if not D.fileExists(custom) then return nil end
    end
    local seeded = (_seed.fp == fp) and _seed.bb or nil
    local handled, bb, pending
    if not seeded and not custom then handled, bb, pending = A.host.cover(fp, w, h, align) end
    if handled then
        if not bb and pending and D.cover_owner then
            local set = D.cover_pending[D.cover_owner]
            if not set then set = {}; D.cover_pending[D.cover_owner] = set end
            set[fp] = true
        end
        if bb and sharp then
            -- Simple UI's bitmap belongs to its cache: sharpen a copy
            local ok, cp = pcall(function() return bb:copy() end)
            if ok and cp then
                pcall(sharpen, cp, 0.6)
                keepCover(key, cp)
                return cp
            end
        end
        return bb
    end
    local hit = _covers[key]
    if hit then return hit end
    local miss = _cover_miss[fp]
    if not seeded and miss and os.time() - miss < 120 then return nil end
    local src = seeded
    if not src and custom then
        local okr, img = pcall(function() return require("ui/renderimage"):renderImageFile(custom, false) end)
        src = okr and img or nil
    elseif not src then
        src = A.host.rawCover(fp)
    end
    if not src then
        _cover_miss[fp] = os.time()
        return nil
    end
    -- Scaled into a bitmap of our own. KOReader's scaler frees the bitmap it
    -- was given unless told not to (and hands the same one back when no
    -- scaling is needed): the seeded cover must outlive this call, so it is
    -- never freed here and is copied when it's already the right size. A
    -- cover read for this call alone (rawCover decodes a fresh one) is ours
    -- to free once scaled.
    local ok, scaled = pcall(function()
        local sw, sh = src:getWidth(), src:getHeight()
        local k = max(w / sw, h / sh)
        local tw, th = max(w, floor(sw * k + 0.5)), max(h, floor(sh * k + 0.5))
        local out = require("ui/renderimage"):scaleBlitBuffer(src, tw, th, false)
        if out == src then
            if seeded then out = src:copy() end
        elseif not seeded then
            src:free()
        end
        return out
    end)
    if ok and scaled and sharp then pcall(sharpen, scaled, 0.6) end
    if not ok or not scaled then
        _cover_miss[fp] = os.time()
        return nil
    end
    keepCover(key, scaled)
    return scaled
end

--- Forget a cover drawn before (a book's picture changed).
--- A copy of a picture in Reading Log's covers folder, for book id: its
--- path, or nil and why.
function D.copyCover(id, src)
    local ext = (tostring(src):match("%.([%w]+)$") or "jpg"):lower()
    local dest
    repeat
        dest = D.coversDir() .. "/" .. tostring(id) .. "-" .. os.time() .. "-" .. math.random(1000, 9999) .. "." .. ext
    until not D.fileExists(dest)
    local fin = io.open(src, "rb")
    if not fin then return nil, "can't read it" end
    local data = fin:read("*a")
    fin:close()
    local fout = io.open(dest, "wb")
    if not fout then return nil, "can't save it" end
    fout:write(data)
    fout:close()
    return dest
end

function D.forgetCover(fp)
    for k in pairs(_covers) do
        if type(k) == "string" and k:sub(1, #fp + 1) == fp .. "\0" then
            _cover_bytes = _cover_bytes - bbBytes(_covers[k])
            _covers[k] = nil
        end
    end
    _cover_miss[fp] = nil
end

-- ─── past reading sessions ───────────────────────────────────────────────
--- Sittings from KOReader's statistics (a book's pages read with no gap over
--- 10 minutes), newest first (all of them, or up to `limit`), plus the
--- sessions logged by hand: { start, secs, pages, title, author, md5,
--- logged = session | nil }.
local _past = { key = nil }
function D.pastSessions(limit)
    -- (kept until the statistics or the sessions logged here change: the
    -- pages, the book pages and the overlap check all ask for it)
    local key = D._statsKey()
    if not limit and _past.key == key and _past.list then return _past.list end
    local list = D._pastSessions(limit)
    if not limit then _past.key, _past.list = key, list end
    return list
end
function D._pastSessions(limit)
    local out = {}
    local path = statsPath()
    if path and D.fileExists(path) then
        local SQ3 = require("lua-ljsqlite3/init")
        local ok, err = pcall(function()
            local conn = D.openStats(path)
            -- (KOReader's own rows, less any changed or deleted here)
            local real = conn:rowexec("SELECT count(*) FROM sqlite_temp_master WHERE name = 'rl_real'")
            local src = (tonumber(real) or 0) > 0 and "temp.rl_real" or "main.page_stat_data"
            local stmt = conn:prepare("WITH r AS (SELECT id_book AS b, start_time AS s, duration AS d, page AS p,"
                .. " LAG(start_time + duration) OVER (PARTITION BY id_book ORDER BY start_time) AS pe FROM " .. src .. "),"
                .. " g AS (SELECT b, s, d, p, CASE WHEN pe IS NULL OR s - pe > 600 THEN 1 ELSE 0 END AS n FROM r),"
                .. " h AS (SELECT b, s, d, p, SUM(n) OVER (PARTITION BY b ORDER BY s ROWS UNBOUNDED PRECEDING) AS id FROM g)"
                .. " SELECT h.b, min(h.s), sum(h.d), count(DISTINCT h.p), bk.title, bk.authors, bk.md5, max(h.s) FROM h"
                .. " LEFT JOIN main.book bk ON bk.id = h.b GROUP BY h.b, h.id ORDER BY 2 DESC"
                .. (limit and (" LIMIT " .. math.floor(limit)) or ""))
            local row = stmt:step()
            while row do
                out[#out + 1] = { start = tonumber(row[2]) or 0, secs = tonumber(row[3]) or 0, pages = tonumber(row[4]) or 0,
                    title = row[5], author = type(row[6]) == "string" and row[6] ~= "" and row[6] or nil, md5 = row[7],
                    last = tonumber(row[8]) }
                row = stmt:step()
            end
            stmt:close()
            conn:close()
        end)
        if not ok then A.log("past sessions:", err) end
    end
    for _, x in ipairs(D.sessions()) do
        local y, m, d = tostring(x.day or ""):match("^(%d+)-(%d+)-(%d+)$")
        local hh, mm = tostring(x.at or "20:00"):match("^(%d+):(%d+)$")
        if y then
            out[#out + 1] = { start = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = tonumber(hh) or 20, min = tonumber(mm) or 0 },
                secs = tonumber(x.secs) or 0, pages = tonumber(x.pages) or 0,
                title = x.book and x.book.title, author = x.book and x.book.author, logged = x }
        end
    end
    table.sort(out, function(p, q) return p.start > q.start end)
    return out
end


-- ─── actions ─────────────────────────────────────────────────────────────────

function D.openBook(ctx, fp)
    if not D.fileExists(fp) then
        pcall(function()
            require("ui/uimanager"):show(require("ui/widget/notification"):new{
                text = tostring(fp):sub(1, 6) == "added:" and T("A book you added by hand (Your books)")
                    or T("That file is no longer on the device"),
            })
        end)
        return
    end
    A.host.openBook(ctx, fp)
end

-- The book's menu (Simple UI's book dialog: status, collections, book
-- information, ...), or KOReader's book information without Simple UI.
function D.showDetails(ctx, fp)
    if not D.fileExists(fp) then return D.openBook(ctx, fp) end
    A.host.showDetails(ctx, fp)
end

-- Open a book at one of its highlights (a quote card, with "When tapped: Go
-- to the highlight"). The place is left for the plugin, which turns to it
-- once the book is open (main.lua, onReaderReady); a highlight that can't be
-- found any more just opens the book where you left off.
function D.openAtHighlight(ctx, fp, text)
    local ok, pos = pcall(A.host.highlightPos, fp, text)
    if ok and type(pos) == "table" and pos.page then
        package.loaded["readinglog_goto"] = { fp = fp, page = pos.page, pos0 = pos.pos0, at = os.time() }
    end
    D.openBook(ctx, fp)
end

-- What a tap on a quote card opens: the book where you left off, or the
-- highlight itself.
function D.openQuote(ctx, fp, text)
    if not fp then return end
    if A.get("quote_tap", "highlight") == "highlight" and text then
        return D.openAtHighlight(ctx, fp, text)
    end
    D.openBook(ctx, fp)
end

-- Run a KOReader action by its dispatcher name.
function D.dispatch(name)
    local ok, Dispatcher = pcall(require, "dispatcher")
    if ok and Dispatcher then pcall(Dispatcher.execute, Dispatcher, { [name] = true }) end
end

-- Is a plugin with this name loaded? (FileManager or Reader instance.)
function D.hasPlugin(name)
    for _, mod in ipairs{ "apps/filemanager/filemanager", "apps/reader/readerui" } do
        local ok, UI = pcall(require, mod)
        if ok and UI and UI.instance and UI.instance[name] then return true end
    end
    return false
end

-- ─── a year in review ────────────────────────────────────────────────────────
-- Everything the Year in review card says about one year, from the
-- statistics database read straight (the figures kept for the other cards
-- only go back to January last year) and the year's finished books.
--
--   days   "YYYY-MM-DD" -> { pages, secs }      hours  0..23 -> secs
--   books  { { title, author, md5, secs } }     most read first (time)
--   sitting { start, secs }                     the longest session
--   firsts md5 -> { first = time, secs }        for how long each book took
-- The year's statistics are read a step at a time, with the screen drawn
-- between the steps, so the Year in review can show where it has got to
-- (a big library takes a while, and a still screen looks frozen). Each step
-- is in the log with its time.
local function recapSteps(y)
    local from = os.time{ year = y, month = 1, day = 1, hour = 0 }
    local to = os.time{ year = y + 1, month = 1, day = 1, hour = 0 }
    local function withDb(f)
        local l = lfs()
        local path = statsPath()
        if not (l and l.attributes(path, "mode") == "file") then error("no statistics") end
        local SQ3 = require("lua-ljsqlite3/init")
        local conn = D.openStats(path)
        local ok, err = pcall(function()
            conn:exec("PRAGMA busy_timeout=200;")
            f(conn)
        end)
        conn:close()
        if not ok then error(err) end
    end
    local by_id = {}
    return {
        { T("Your reading days"), function(out)
            withDb(function(conn)
                local function days(tbl)
                    local stmt = conn:prepare(
                        "SELECT dates, count(*), sum(sd) FROM ("
                        .. " SELECT strftime('%Y-%m-%d', start_time, 'unixepoch', 'localtime') AS dates,"
                        .. " sum(duration) AS sd FROM " .. tbl
                        .. " WHERE start_time >= ? AND start_time < ? GROUP BY id_book, page, dates)"
                        .. " GROUP BY dates")
                    local row = stmt:reset():bind(from, to):step()
                    while row do
                        out.days[row[1]] = { pages = tonumber(row[2]) or 0, secs = tonumber(row[3]) or 0 }
                        row = stmt:step()
                    end
                    stmt:close()
                end
                -- The days are already worked out for the other cards (back to
                -- January last year): taken from there. Otherwise read from
                -- the saved pages themselves, never KOReader's page_stat view,
                -- which re-paginates every page read and on a year of reading
                -- took minutes and all a Kobo's memory.
                local slot = _slots.stats
                local raw = slot and slot.value
                if type(raw) == "table" and type(raw.days) == "table" and windowStart() <= from then
                    local pre = string.format("%04d-", y)
                    for d, v in pairs(raw.days) do
                        if type(d) == "string" and d:sub(1, 5) == pre and type(v) == "table" then
                            out.days[d] = { pages = tonumber(v.pages) or 0, secs = tonumber(v.secs) or 0 }
                        end
                    end
                    A.note("Year in review: reading days from the figures already read")
                else
                    days("page_stat_data")
                end
            end)
        end },
        { T("The hours you read at"), function(out)
            withDb(function(conn)
                local stmt = conn:prepare(
                    "SELECT CAST(strftime('%H', start_time, 'unixepoch', 'localtime') AS INTEGER), sum(duration)"
                    .. " FROM page_stat_data WHERE start_time >= ? AND start_time < ? GROUP BY 1")
                local row = stmt:reset():bind(from, to):step()
                while row do
                    local hr = tonumber(row[1])
                    if hr and out.hours[hr] then out.hours[hr] = tonumber(row[2]) or 0 end
                    row = stmt:step()
                end
                stmt:close()
            end)
        end },
        { T("The books you read"), function(out)
            withDb(function(conn)
                -- every book read in the year: its time, pages, series, and
                -- the first and last day it was read
                local stmt = conn:prepare(
                    "SELECT b.id, b.title, b.authors, b.md5, sum(p.duration) AS s, count(DISTINCT p.page),"
                    .. " min(p.start_time), max(p.start_time), b.series FROM page_stat_data p"
                    .. " JOIN book b ON b.id = p.id_book WHERE p.start_time >= ? AND p.start_time < ?"
                    .. " GROUP BY p.id_book ORDER BY s DESC LIMIT 400")
                local row = stmt:reset():bind(from, to):step()
                while row do
                    local a = row[3]
                    if type(a) == "string" then a = authorName((a:match("^([^\n]+)")) or a) else a = nil end
                    local series = type(row[9]) == "string" and row[9] ~= "N/A" and row[9] ~= "" and row[9] or nil
                    local num
                    if series then
                        local name, n = series:match("^(.-)%s*#%s*([%d%.]+)%s*$")
                        if name and name ~= "" then series, num = name, tonumber(n) end
                    end
                    local b = { title = row[2], author = a, md5 = row[4], secs = tonumber(row[5]) or 0,
                        pages = tonumber(row[6]) or 0, first = tonumber(row[7]) or 0, last = tonumber(row[8]) or 0,
                        series = series, num = num, months = {} }
                    out.books[#out.books + 1] = b
                    by_id[tonumber(row[1]) or -1] = b
                    row = stmt:step()
                end
                stmt:close()
                -- and their time month by month (what grew over the year)
                stmt = conn:prepare(
                    "SELECT id_book, CAST(strftime('%m', start_time, 'unixepoch', 'localtime') AS INTEGER), sum(duration)"
                    .. " FROM page_stat_data WHERE start_time >= ? AND start_time < ? GROUP BY 1, 2")
                row = stmt:reset():bind(from, to):step()
                while row do
                    local b = by_id[tonumber(row[1]) or -1]
                    local m = tonumber(row[2])
                    if b and m then b.months[m] = (b.months[m] or 0) + (tonumber(row[3]) or 0) end
                    row = stmt:step()
                end
                stmt:close()
            end)
        end },
        { T("When each book began"), function(out)
            withDb(function(conn)
                -- (only the books read in the year: the whole table is a long
                -- read on a reader with years of statistics)
                local stmt = conn:prepare("SELECT b.md5, min(p.start_time), sum(p.duration) FROM page_stat_data p"
                    .. " JOIN book b ON b.id = p.id_book WHERE p.id_book IN"
                    .. " (SELECT DISTINCT id_book FROM page_stat_data WHERE start_time >= ? AND start_time < ?)"
                    .. " GROUP BY b.md5")
                local row = stmt:reset():bind(from, to):step()
                while row do
                    if row[1] then out.firsts[row[1]] = { first = tonumber(row[2]) or 0, secs = tonumber(row[3]) or 0 } end
                    row = stmt:step()
                end
                stmt:close()
            end)
        end },
        { T("Your sittings"), function(out)
            withDb(function(conn)
                -- every sitting (reading with no break over ten minutes):
                -- their lengths, and the longest
                pcall(function()
                    local q = conn:prepare(
                        "WITH r AS (SELECT start_time AS s, duration AS d,"
                        .. " LAG(start_time + duration) OVER (ORDER BY start_time) AS pe"
                        .. " FROM page_stat_data WHERE start_time >= ? AND start_time < ?),"
                        .. " g AS (SELECT s, d, CASE WHEN pe IS NULL OR s - pe > " .. SESSION_GAP .. " THEN 1 ELSE 0 END AS n FROM r),"
                        .. " h AS (SELECT s, d, SUM(n) OVER (ORDER BY s ROWS UNBOUNDED PRECEDING) AS id FROM g)"
                        .. " SELECT min(s), sum(d) AS t FROM h GROUP BY id")
                    out.sittings = {}
                    local r = q:reset():bind(from, to):step()
                    while r do
                        local secs = tonumber(r[2]) or 0
                        out.sittings[#out.sittings + 1] = secs
                        if not out.sitting or secs > out.sitting.secs then
                            out.sitting = { start = tonumber(r[1]) or 0, secs = secs }
                        end
                        r = q:step()
                    end
                    q:close()
                end)
            end)
        end },
        { T("The books you finished"), function() D.yearOf(nil, y, true) end },
        { T("Your books' genres and series"), function() D.recapIndex(nil, true) end },
        { T("Your highlights"), function(out)
            -- the books opened since the year began (not the 300 of the
            -- Quote cards), each sidecar let go of before the next
            local books, seen, total, looked = {}, {}, 0, 0
            for _, e in ipairs(history()) do
                local fp = type(e) == "table" and e.file
                if type(fp) == "string" and not seen[fp] and (tonumber(e.time) or from) >= from then
                    seen[fp] = true
                    looked = looked + 1
                    if D.fileExists(fp) then
                        local list = D.highlightsOf(fp)
                        if #list > 0 then
                            books[#books + 1] = { fp = fp, list = list }
                            total = total + #list
                        end
                    end
                    if looked >= 200 then break end
                end
            end
            out.hl = { books = books, total = total }
        end },
    }
end

-- year -> { out, step (done so far), total, label (the step running), done,
-- failed, key (the statistics it was read from), waiters }
local _recap_load = {}

local function runRecapStep(lk)
    local L = _recap_load[lk]
    local y = L and L.out and L.out.year
    if not L or L.done then return end
    local UIManager = require("ui/uimanager")
    local i = L.step + 1
    local st = L.steps[i]
    local t0 = os.clock()
    A.note("Year in review", y, "step", i, "of", #L.steps, st[1], string.format("memory %.0f KB", collectgarbage("count")))
    local ok, err = pcall(st[2], L.out)
    A.note("Year in review", y, st[1], ok and "" or ("failed: " .. tostring(err)), string.format("%.2fs", os.clock() - t0),
        string.format("memory %.0f KB", collectgarbage("count")))
    if not ok and i == 1 then
        -- no statistics at all
        L.failed, L.done = true, true
    end
    L.step = i
    if i >= #L.steps then L.done = true end
    L.label = (not L.done) and L.steps[i + 1][1] or nil
    -- (only the Recap page drawn again for a step; everything once at the end)
    D.recapTick = (D.recapTick or 0) + 1
    if L.done then D.gen = (D.gen or 0) + 1 end
    -- The card is drawn again once, when all the steps are done: a redraw
    -- in between, through Bookshelf's full-screen view, ran a Kobo out of
    -- memory. (Each step is quick; the steps follow one another with a
    -- moment between them for taps.)
    if L.done then
        -- the list taken and emptied first: a redraw that asks again must
        -- not add to the list being gone through (in Bookshelf each redraw
        -- hands over a new refresh, and that went on for ever)
        local ws = L.waiters
        L.waiters = {}
        for _, r in ipairs(ws) do pcall(r) end
    else
        UIManager:scheduleIn(0.05, function() runRecapStep(lk) end)
    end
end

--- Where reading year y has got to: nil (not started), or { step, total,
--- label, done, failed }
function D.recapProgress(y) return _recap_load[y] end

--- Is a year in review being read step by step right now?
function D.recapLoading()
    for _, L in pairs(_recap_load) do if not L.done then return true end end
    return false
end

-- The steps of a light read (last year beside this one, on the page that
-- compares): the reading days, the books, the sittings and the books
-- finished. Not the hours, first reads, genres or highlights.
local LIGHT_STEPS = { 1, 3, 5, 6 }

local function recapStats(refresh, y, light)
    -- a full read of the year does for a light one too
    local full = _recap_load[y]
    if light and full and full.done and not full.failed then light = false end
    local lk = light and ("light:" .. y) or y
    local L = _recap_load[lk]
    local key = statsKey()
    if L and L.done and L.key ~= key and not L.again and os.time() - (L.at or 0) > 600 then
        -- read again in the background when there has been more reading
        -- since; the old figures stay until then
        L.again = true
    end
    if not L or (L.again and L.done) then
        local out = { year = y, days = {}, hours = {}, books = {}, firsts = {} }
        for hr = 0, 23 do out.hours[hr] = 0 end
        local steps = recapSteps(y)
        if light then
            local some = {}
            for _, i in ipairs(LIGHT_STEPS) do some[#some + 1] = steps[i] end
            steps = some
        end
        local old = L
        L = { out = out, steps = steps, step = 0, total = #steps, label = steps[1][1], done = false, at = os.time(),
            key = key, waiters = {}, prev = old and old.done and not old.failed and old.out or nil }
        _recap_load[lk] = L
        require("ui/uimanager"):scheduleIn(0.05, function() runRecapStep(lk) end)
    end
    -- (waiting only while it is being read: once done there is nothing to
    -- wait for)
    if refresh and not L.done then
        local seen = false
        for _, r in ipairs(L.waiters) do if r == refresh then seen = true break end end
        if not seen then L.waiters[#L.waiters + 1] = refresh end
    end
    if L.done then return (not L.failed) and L.out or false, L end
    -- still reading: last time's figures if there are any
    return L.prev, L
end

local function dayNum(ymd)
    local y, m, d = ymd:match("^(%d+)-(%d+)-(%d+)$")
    if not y then return nil end
    return floor(os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 } / 86400)
end

--- Pure: the year's figures and standouts from its statistics (st, as
--- computeRecapStats returns) and its finished books (list of year items),
--- with highlights (D.highlights' books) when there are any.
function D.recapFrom(y, st, list, hl, now)
    now = now or os.time()
    local r = { year = y, books = #(list or {}), pages = 0, secs = 0, days_read = 0,
        months = {}, finished = list or {} }
    for m = 1, 12 do r.months[m] = { secs = 0, pages = 0, books = 0 } end
    for _, it in ipairs(list or {}) do
        local mo = r.months[it.month]
        if mo then mo.books = mo.books + 1 end
    end
    local nums = {}
    local best_day
    for ymd, d in pairs(st and st.days or {}) do
        local m = tonumber(ymd:sub(6, 7))
        if m and r.months[m] then
            r.months[m].secs = r.months[m].secs + d.secs
            r.months[m].pages = r.months[m].pages + d.pages
        end
        r.pages, r.secs = r.pages + d.pages, r.secs + d.secs
        if d.secs > 0 or d.pages > 0 then
            r.days_read = r.days_read + 1
            local n = dayNum(ymd)
            if n then nums[#nums + 1] = n end
            if not best_day or d.secs > best_day.secs then best_day = { ymd = ymd, secs = d.secs, pages = d.pages } end
        end
    end
    r.best_day = best_day
    -- the longest run of days in a row (with the streak grace)
    table.sort(nums)
    local best, best_start, best_end = D.longestStreak(nums)
    r.streak = best
    if best_end then r.streak_end = os.date("%Y-%m-%d", best_end * 86400 + 43200) end
    if best_start then r.streak_start = os.date("%Y-%m-%d", best_start * 86400 + 43200) end
    -- the months: the busiest and the quietest (of the ones gone by, read in)
    local cur = os.date("*t", now)
    local last_m = (y < cur.year) and 12 or (y == cur.year and cur.month or 0)
    local top, low
    for m = 1, last_m do
        local mo = r.months[m]
        if not top or mo.secs > r.months[top].secs then top = m end
        if mo.secs > 0 and (not low or mo.secs < r.months[low].secs) then low = m end
    end
    if top and r.months[top].secs > 0 then r.top_month = top end
    if low and low ~= r.top_month then r.low_month = low end
    r.months_gone = last_m
    -- the time of day
    local hr_best, total_h = nil, 0
    for hr = 0, 23 do
        local v = st and st.hours and st.hours[hr] or 0
        total_h = total_h + v
        if v > 0 and (not hr_best or v > st.hours[hr_best]) then hr_best = hr end
    end
    r.top_hour = hr_best
    r.hours = st and st.hours or nil
    r.days = st and st.days or nil
    -- the weekday
    local wd = { 0, 0, 0, 0, 0, 0, 0 }
    for ymd, d in pairs(st and st.days or {}) do
        local n = dayNum(ymd)
        if n then
            local w = tonumber(os.date("%w", n * 86400 + 43200)) + 1
            wd[w] = wd[w] + d.secs
        end
    end
    local wd_best
    for i = 1, 7 do if wd[i] > 0 and (not wd_best or wd[i] > wd[wd_best]) then wd_best = i end end
    r.top_weekday = wd_best
    -- books: first and last finished, the quickest and the slowest to finish
    local sorted = {}
    for _, it in ipairs(list or {}) do sorted[#sorted + 1] = it end
    local function when(it) return (it.month or 0) * 100 + (it.day or 0) end
    table.sort(sorted, function(a, b)
        if when(a) ~= when(b) then return when(a) < when(b) end
        return (a.title or "") < (b.title or "")
    end)
    r.first_book, r.last_book = sorted[1], sorted[#sorted]
    local quick, slow
    for _, it in ipairs(sorted) do
        local f = it.md5 and st and st.firsts and st.firsts[it.md5]
        if f and f.first > 0 then
            local done = os.time{ year = it.year, month = it.month, day = it.day or 1, hour = 12 }
            local span = floor((done - f.first) / 86400 + 0.5) + 1
            if span >= 1 and span < 3650 then
                local rec = { item = it, days = span, secs = f.secs }
                if not quick or span < quick.days then quick = rec end
                if not slow or span > slow.days then slow = rec end
            end
        end
    end
    r.quickest = quick
    if slow and quick and slow.item ~= quick.item then r.slowest = slow end
    -- the book read for longest this year, and the top author
    r.most_read = st and st.books and st.books[1] or nil
    local by_author, author_n = {}, {}
    for _, it in ipairs(list or {}) do
        if it.author and it.author ~= "" then
            by_author[it.author] = (by_author[it.author] or 0) + 1
        end
    end
    for name, n in pairs(by_author) do author_n[#author_n + 1] = { name = name, books = n } end
    table.sort(author_n, function(a, b)
        if a.books ~= b.books then return a.books > b.books end
        return a.name < b.name
    end)
    if author_n[1] and author_n[1].books >= 2 then
        r.top_author = author_n[1]
    elseif st and st.books then
        -- nobody with two books: the author read for longest
        local secs = {}
        for _, b in ipairs(st.books) do
            if b.author and b.author ~= "" then secs[b.author] = (secs[b.author] or 0) + b.secs end
        end
        local best_a
        for name, v in pairs(secs) do if not best_a or v > secs[best_a] then best_a = name end end
        if best_a then r.top_author = { name = best_a, secs = secs[best_a] } end
    end
    r.sitting = st and st.sitting or nil
    r.sittings = st and st.sittings or nil
    -- highlights made this year, the book with most, and one of them
    if type(hl) == "table" and type(hl.books) == "table" then
        local prefix = tostring(y)
        local count, best_b, pool = 0, nil, {}
        for _, b in ipairs(hl.books) do
            local n = 0
            for _, h in ipairs(b.list or {}) do
                if type(h.datetime) == "string" and h.datetime:sub(1, 4) == prefix then
                    n = n + 1
                    if #h.text >= 40 and #h.text <= 240 then pool[#pool + 1] = { fp = b.fp, text = h.text } end
                end
            end
            count = count + n
            if n > 0 and (not best_b or n > best_b.n) then best_b = { fp = b.fp, n = n } end
        end
        r.highlights = count
        r.top_highlighted = best_b
        -- the quote: a line from the book you highlighted most this year
        if best_b then
            local mine, any = {}, {}
            for _, b in ipairs(hl.books) do
                if b.fp == best_b.fp then
                    for _, h in ipairs(b.list or {}) do
                        if type(h.datetime) == "string" and h.datetime:sub(1, 4) == prefix and type(h.text) == "string" then
                            any[#any + 1] = { fp = b.fp, text = h.text }
                            if #h.text >= 40 and #h.text <= 240 then mine[#mine + 1] = any[#any] end
                        end
                    end
                end
            end
            local from = #mine > 0 and mine or any
            if #from > 0 then
                local k = (y == cur.year) and (cur.yday or 1) or y
                pool = from
                r.quote = from[(k * 7919) % #from + 1]
            end
        end
        -- every book highlighted this year with its count, most first, and
        -- the count month by month
        local hl_books, hl_months = {}, {}
        for m = 1, 12 do hl_months[m] = 0 end
        for _, b in ipairs(hl.books) do
            local n = 0
            for _, h in ipairs(b.list or {}) do
                if type(h.datetime) == "string" and h.datetime:sub(1, 4) == prefix then
                    n = n + 1
                    local mo = tonumber(h.datetime:sub(6, 7))
                    if mo and hl_months[mo] then hl_months[mo] = hl_months[mo] + 1 end
                end
            end
            if n > 0 then hl_books[#hl_books + 1] = { fp = b.fp, n = n } end
        end
        table.sort(hl_books, function(a, b2) return a.n > b2.n end)
        r.hl_books, r.hl_months = hl_books, hl_months
        if #pool > 0 then
            -- the same one all year long for a past year, a new one each day this year
            local k = (y == cur.year) and (cur.yday or 1) or y
            r.quote = pool[(k * 7919) % #pool + 1]
        end
    end
    return r
end

--- Pure: where the year's time went, from its books read (st.books) and
--- the library (for genres, series and files; matched by title): the
--- genres, the authors, the series and the books with most time, and the
--- genre that grew most over the year.
function D.recapMore(st, lib, months_gone, finished)
    local more = { genres = {}, authors = {}, series = {}, books = {} }
    if not (st and st.books) then return more end
    -- the finished books know their files: matched by their checksum first
    local by_md5 = {}
    for _, it in ipairs(finished or {}) do
        if it.md5 and it.fp and not D.isGone(it.fp) then by_md5[it.md5] = it.fp end
    end
    local by_title, by_fp = {}, {}
    for _, b in ipairs(lib and lib.books or {}) do
        local k = type(b.title) == "string" and b.title:lower() or nil
        if k and not by_title[k] then by_title[k] = b end
        if b.fp then by_fp[b.fp] = b end
    end
    local total = 0
    local half = max(1, floor((months_gone or 12) / 2))
    local genres, authors, series = {}, {}, {}
    local function into(tbl, key, name, b)
        local e = tbl[key]
        if not e then e = { name = name, secs = 0, books = 0, early = 0, late = 0, list = {}, first = b.first, last = b.last }; tbl[key] = e end
        e.secs = e.secs + b.secs
        e.books = e.books + 1
        e.list[#e.list + 1] = b
        if b.first < e.first then e.first = b.first end
        if b.last > e.last then e.last = b.last end
        for m, v in pairs(b.months or {}) do
            if m <= half then e.early = e.early + v else e.late = e.late + v end
        end
    end
    local early_all, late_all = 0, 0
    for _, b in ipairs(st.books) do
        total = total + b.secs
        local lb = type(b.title) == "string" and by_title[b.title:lower()] or nil
        local fp_md5 = b.md5 and by_md5[b.md5]
        if fp_md5 and not (lb and lb.fp == fp_md5) then
            -- the file by checksum; its metadata when the library has it
            lb = by_fp[fp_md5]
            if not lb then
                local info = D.info(fp_md5)
                lb = { fp = fp_md5, genres = info.genres or {}, series = info.series }
            end
        end
        b.fp = lb and lb.fp or nil
        if lb and lb.series then b.series, b.num = lb.series, lb.num or b.num end
        b.genres = lb and lb.genres or {}
        for m, v in pairs(b.months or {}) do
            if m <= half then early_all = early_all + v else late_all = late_all + v end
        end
        for _, g in ipairs(b.genres) do into(genres, g:lower(), g, b) end
        if b.author then into(authors, b.author:lower(), b.author, b) end
        if b.series then into(series, b.series:lower(), b.series, b) end
        if #more.books < 5 then more.books[#more.books + 1] = b end
    end
    more.total = total
    more.all = st.books
    local function sorted(tbl)
        local list = {}
        for _, e in pairs(tbl) do list[#list + 1] = e end
        table.sort(list, function(a, b)
            if a.secs ~= b.secs then return a.secs > b.secs end
            return a.name < b.name
        end)
        return list
    end
    more.genres = sorted(genres)
    more.authors = sorted(authors)
    -- series: the binge is the one with most time among those with two or
    -- more books read; the books in series order
    local all_series = sorted(series)
    local multi = {}
    for _, e in ipairs(all_series) do
        table.sort(e.list, function(a, b)
            if (a.num or 1e9) ~= (b.num or 1e9) then return (a.num or 1e9) < (b.num or 1e9) end
            return a.first < b.first
        end)
        if e.books >= 2 then multi[#multi + 1] = e end
    end
    more.series = #multi > 0 and multi or all_series
    -- the genre that grew: a bigger share of the later months than of the
    -- earlier ones, by the most, with some real time in it
    if early_all > 0 and late_all > 0 and (months_gone or 12) >= 4 then
        local best, gain = nil, 0
        for i, e in ipairs(more.genres) do
            if i > 1 and e.late >= 3600 then
                local g = e.late / late_all - e.early / early_all
                if g > gain + 1e-9 then best, gain = e, g end
            end
        end
        if best and gain >= 0.05 then more.rising = best end
    end
    return more
end

-- The books' titles, genres and series for the recap, from CoverBrowser's
-- database in one read: not the Library's count, which opens every book's
-- sidecar for its status (a long wait on a big library, and the recap has
-- no use for statuses). The Library's own list is used when it is there.
D.recapIndex = deferred("recap_index", { ttl = 1800, heavy = true, sticky = true }, function()
    local slot = _slots.library
    if slot and type(slot.value) == "table" and slot.value.books then return slot.value end
    local t0 = os.clock()
    local ok_m, all_meta = pcall(A.host.libraryMeta)
    if not (ok_m and type(all_meta) == "table") then return false end
    A.note("Year in review: books' metadata read", string.format("%.2fs", os.clock() - t0))
    local books = {}
    if getmetatable(all_meta) then
        -- (Bookshelf hands its records over one book at a time, and asking
        -- for one has it put together its whole library's first: too much
        -- for a Kobo on a big library. The recap only needs the books you
        -- read, so it asks for the ones in your reading history opened
        -- since the start of last year, each on its own.)
        local since = os.time{ year = tonumber(os.date("%Y")) - 1, month = 1, day = 1, hour = 0 }
        local seen = {}
        for _, e in ipairs(history()) do
            local fp = type(e) == "table" and e.file
            if type(fp) == "string" and not seen[fp] and (tonumber(e.time) or since) >= since and #books < 300 then
                seen[fp] = true
                if not D.isGone(fp) then
                    local info = D.info(fp)
                    books[#books + 1] = libBook(fp, { title = info.title, authors = { info.author },
                        genres = info.genres, series_name = info.series }, nil)
                end
            end
        end
    else
        for fp, meta in pairs(all_meta) do
            if type(fp) == "string" then books[#books + 1] = libBook(fp, meta, nil) end
        end
    end
    A.note("Year in review:", #books, "books with metadata")
    return { books = books }
end)

--- The year in review: D.recapFrom for year y, nil while it is read,
--- false without statistics.
-- Books you took out of the Year in review: key -> title (the key is the
-- book's checksum, or its title when there is none)
function D.recapKey(b)
    if type(b) ~= "table" then return nil end
    if b.md5 and b.md5 ~= "" then return b.md5 end
    return type(b.title) == "string" and ("t:" .. b.title:lower()) or nil
end
function D.recapHidden()
    local h = A.get("recap_hidden", nil)
    return type(h) == "table" and h or {}
end
--- Hidden from the recap, or hidden from your stats altogether.
function D.recapLeftOut(b)
    return D.isHidden(b) or (D.recapHidden()[D.recapKey(b) or ""] ~= nil)
end
function D.recapHide(b, on)
    local key = D.recapKey(b)
    if not key then return end
    local h = {}
    for k, v in pairs(D.recapHidden()) do h[k] = v end
    h[key] = on and (b.title or "?") or nil
    A.set("recap_hidden", next(h) and h or nil)
end

--- Read year y again (after its statistics changed here).
function D.recapReload(y)
    if y then _recap_load[y] = nil; _recap_load["light:" .. y] = nil else _recap_load = {} end
    D.gen = (D.gen or 0) + 1
end

--- Delete one book's reading statistics, as KOReader's Reset statistics
--- per book does: its row in the statistics and all its page records. By
--- checksum (or title, when there is none). Returns how many books matched.
function D.deleteBookStats(md5, title)
    local l = lfs()
    local path = statsPath()
    if not (l and l.attributes(path, "mode") == "file") then return 0 end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = SQ3.open(path)
    local n = 0
    local ok, err = pcall(function()
        conn:exec("PRAGMA busy_timeout=2000;")
        local ids = {}
        local stmt
        if md5 and md5 ~= "" then
            stmt = conn:prepare("SELECT id FROM book WHERE md5 = ?")
            local row = stmt:reset():bind(md5):step()
            while row do ids[#ids + 1] = tonumber(row[1]); row = stmt:step() end
            stmt:close()
        end
        if #ids == 0 and title then
            stmt = conn:prepare("SELECT id FROM book WHERE title = ?")
            local row = stmt:reset():bind(title):step()
            while row do ids[#ids + 1] = tonumber(row[1]); row = stmt:step() end
            stmt:close()
        end
        for _, id in ipairs(ids) do
            stmt = conn:prepare("DELETE FROM page_stat_data WHERE id_book = ?")
            stmt:reset():bind(id):step()
            stmt:close()
            stmt = conn:prepare("DELETE FROM book WHERE id = ?")
            stmt:reset():bind(id):step()
            stmt:close()
            n = n + 1
        end
    end)
    conn:close()
    A.note("Year in review: deleted the statistics of", tostring(title), n, ok and "" or tostring(err))
    if not ok then error(err) end
    D.invalidate()
    D.recapReload()
    return n
end

-- (y or "light:"..y) -> the year worked out last, with what it came from
local _recap_made = {}

--- The year in review for year y. light: only what the page comparing
--- with this year needs (for last year beside this one).
function D.recap(refresh, y, light)
    local st, L = recapStats(refresh, y, light)
    -- (nothing else started while the year is read step by step)
    if st == nil or (L and not L.done and not L.prev) then return nil end
    local yr = D.yearOf(refresh, y)
    if yr == nil then return nil end
    light = light and L and L.out and L.out.hl == nil
    local lib = (not light) and D.recapIndex(refresh) or nil
    -- worked out again only when something it comes from has changed (it
    -- was worked out on every page turned)
    local mk = light and ("light:" .. y) or y
    local m = _recap_made[mk]
    local today = os.date("%Y-%m-%d")
    if m and m.st == st and m.yr == yr and m.lib == lib and m.sepoch == A.setEpoch and m.gen == D.gen and m.day == today then
        return m.r
    end
    local r = D.recapWork(y, st, yr, lib, light)
    _recap_made[mk] = { st = st, yr = yr, lib = lib, sepoch = A.setEpoch, gen = D.gen, day = today, r = r }
    return r
end

function D.recapWork(y, st, yr, lib, light)
    local hl = (type(st) == "table" and st.hl) or (light and { books = {}, total = 0 }) or D.highlights(nil)
    local list = {}
    for _, it in ipairs(yr and yr.list or {}) do
        if it.year == y and not it.excluded then list[#list + 1] = it end
    end
    if st == false and #list == 0 then return false end
    -- the books taken out of the recap: out of its lists (the totals keep
    -- the time read)
    local hidden = D.recapHidden()
    if next(hidden) or next(D.hiddenBooks()) then
        local kept = {}
        for _, it in ipairs(list) do if not D.recapLeftOut(it) then kept[#kept + 1] = it end end
        list = kept
        if st then
            local st2 = {}
            for k, v in pairs(st) do st2[k] = v end
            st2.books = {}
            for _, b in ipairs(st.books or {}) do
                if not D.recapLeftOut(b) then st2.books[#st2.books + 1] = b end
            end
            st = st2
        end
    end
    local r = D.recapFrom(y, st or nil, list, hl or nil)
    -- where the time went (genres and series need the books' metadata: until
    -- it is read, the rest is there and they come on the next draw)
    if light then
        r.more = { genres = {}, authors = {}, series = {}, books = {}, all = {} }
    else
        r.more = D.recapMore(st or nil, lib or nil, r.months_gone, list)
        r.more_pending = lib == nil
    end
    return r
end

--- Every book for Tools > Reading Log > Your books: the books in KOReader's
--- statistics (deleted ones too), the books in the reading history, and
--- the books added by hand. Each: { key, title, author, md5, fp (the file,
--- when it is on the device), dates_key (where its dates are kept), first,
--- last (times read), years ({ [y] = true }), stats (in the statistics),
--- added (its id) }.
function D.yourBooks()
    local out, by_md5, by_title = {}, {}, {}
    local function yearsOf(first, last)
        local ys = {}
        local a = tonumber(os.date("%Y", first or last or 0))
        local b = tonumber(os.date("%Y", last or first or 0))
        if a and b and b >= a and b - a < 50 then for y = a, b do ys[y] = true end end
        return ys
    end
    -- the files on the device, by their title (from the history) and, for
    -- books counted as finished, by their checksum (from the finished log)
    local fp_by_title, fp_by_md5 = {}, {}
    for _, e in ipairs(history()) do
        local fp = type(e) == "table" and e.file
        if type(fp) == "string" and D.fileExists(fp) then
            local t = D.info(fp).title
            if type(t) == "string" and not fp_by_title[t:lower()] then fp_by_title[t:lower()] = fp end
        end
    end
    local log = A.get("finished_log", nil)
    for _, e in pairs(type(log) == "table" and log or {}) do
        if type(e) == "table" and e.m5 and e.f and D.fileExists(e.f) then fp_by_md5[e.m5] = e.f end
    end
    -- (the shelf copies of books added by hand: opened, they're still that book)
    local shelf_fp, shelf_title = {}, {}
    for _, ab in ipairs(D.addedBooks()) do
        if ab.shelf then
            shelf_fp[ab.shelf] = true
            if type(ab.title) == "string" then shelf_title[ab.title:lower()] = true end
        end
    end
    -- the statistics
    local l = lfs()
    local path = statsPath()
    if l and l.attributes(path, "mode") == "file" then
        local SQ3 = require("lua-ljsqlite3/init")
        local conn = D.openStats(path)
        pcall(function()
            conn:exec("PRAGMA busy_timeout=500;")
            local stmt = conn:prepare([[SELECT b.title, b.authors, b.md5, b.pages, b.last_open,
                MIN(p.start_time), MAX(p.start_time), SUM(p.duration)
                FROM book b LEFT JOIN page_stat_data p ON p.id_book = b.id GROUP BY b.id]])
            local row = stmt:step()
            while row do
                local title = type(row[1]) == "string" and row[1] ~= "" and row[1] or nil
                -- (a book added by hand is listed below, once, with its sessions)
                if type(row[3]) == "string" and row[3]:sub(1, 9) == "rl:added:" then title = nil end
                if title then
                    local md5 = type(row[3]) == "string" and row[3] ~= "" and row[3] or nil
                    local author = type(row[2]) == "string" and (row[2]:match("^([^\n]+)") or row[2]) or nil
                    if author == "N/A" or author == "" then author = nil end
                    local first, last = tonumber(row[6]), tonumber(row[7]) or tonumber(row[5])
                    -- (only logged by hand: no KOReader statistics to delete)
                    local logged_only = md5 and md5:sub(1, 3) == "rl:"
                    local b = { title = title, author = author, md5 = (not logged_only) and md5 or nil, pages = tonumber(row[4]),
                        first = first, last = last, secs = tonumber(row[8]) or 0, stats = not logged_only }
                    b.fp = (md5 and fp_by_md5[md5]) or fp_by_title[title:lower()]
                    -- (not in the history, like a book logged but never opened:
                    -- the file its sessions name, or the library's by title)
                    if not b.fp then
                        local f = fileForBook(md5, title)
                        if f and f:sub(1, 6) ~= "added:" and D.fileExists(f) then b.fp = f end
                    end
                    b.years = yearsOf(first, last)
                    if (b.fp and shelf_fp[b.fp]) or (not b.fp and shelf_title[title:lower()]) then b = nil end
                    if b then
                    out[#out + 1] = b
                    if md5 then by_md5[md5] = b end
                    by_title[title:lower()] = by_title[title:lower()] or b
                    end
                end
                row = stmt:step()
            end
            stmt:close()
        end)
        pcall(conn.close, conn)
    end
    -- the reading history: books not in the statistics
    local seen = {}
    for _, e in ipairs(history()) do
        local fp = type(e) == "table" and e.file
        if type(fp) == "string" and not seen[fp] and D.fileExists(fp) then
            seen[fp] = true
            local info = D.info(fp)
            local t = type(info.title) == "string" and info.title:lower() or fp
            -- (a title that differs from the statistics': the same book by
            -- its checksum, read from its settings file once)
            local same = not by_title[t] and D.bookMd5 and by_md5[D.bookMd5(fp) or ""] or nil
            if same then
                same.fp = same.fp or fp
            elseif not by_title[t] then
                local b = { title = info.title, author = info.author, fp = fp, last = tonumber(e.time), years = yearsOf(e.time, e.time) }
                out[#out + 1] = b
                by_title[t] = b
            end
        end
    end
    -- added by hand
    for _, a in ipairs(D.addedBooks()) do
        local fy = ymdParts(a.finish)
        local sy = ymdParts(a.start)
        local ys = {}
        if sy then ys[sy] = true end
        if fy then ys[fy] = true end
        local y, m, d = ymdParts(a.finish or a.start)
        out[#out + 1] = { title = a.title or "?", author = a.author, added = a.id, pages = tonumber(a.pages),
            years = ys, last = y and os.time{ year = y, month = m, day = d, hour = 12 } or nil }
    end
    for _, b in ipairs(out) do
        b.key = b.added and ("added:" .. tostring(b.added)) or b.md5 or ("t:" .. tostring(b.title):lower())
        -- where its dates are kept: by file, or as the finished lists name a
        -- book whose file is gone
        b.dates_key = b.fp or ("gone:" .. (b.md5 or D.bookKey(b.title, b.author) or tostring(b.title)))
    end
    return out
end

return D
