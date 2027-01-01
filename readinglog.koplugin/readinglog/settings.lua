--[[
Reading Log settings.

Each card's options are written once, as rows (S.header / S.radio / S.input /
S.pick / S.date), and shown two ways:
  * with Simple UI: as Simple UI menu items, in the module's long-press settings
    (S.cardMenu, S.dashboardMenu): a header and the radio row after it become
    one choice with its value on the right, an input a row that opens a text
    or number prompt, and so on;
  * as dialogs: with Bookshelf, every card's long-press "Module settings";
    with Simple UI, the few flows that are dialogs by nature (the Dashboard's
    page editor, the book club's picks, a month's books).
After the card's own options come the rows every card shares: what a tap on
it does, its colour, its height, and "Styles and colours" (theme, accents, week
start), which applies to all the cards at once.
]]

local A = ...
local T = A._
local D = A.D
local P = A.panels
local S = {}
A.S = S

local tr = T
S.tr = T

local CHECK = "\xE2\x9C\x93 "
local ELLIPSIS = "" -- (no "…" after a button's name)

-- Redraw the card these settings belong to (in a settings menu: the menu and
-- the screen it was opened on).
local function reload(ctx)
    D.invalidate()
    A.host.repaint(ctx)
end
S.reload = reload

-- Redraw every card: a theme or accent change touches all of them.
local function reloadAll(ctx)
    D.invalidate()
    A.host.redrawAll(ctx)
    if ctx and ctx.menu_refresh then pcall(ctx.menu_refresh) end
end
S.reloadAll = reloadAll

-- A look shared by several cards (all the quote cards, both cover
-- calendars, every chart): one setting, and every card redraws.
local function sharedLook(api, ctx, title, key, options)
    return S.header(title), S.radio(api, options, A.get(key, options[1][1]),
        function(v) A.set(key, v ~= options[1][1] and v or nil); reloadAll(ctx) end)
end
local function chartLook(api, ctx)
    return sharedLook(api, ctx, T("Charts, on every card"), "chart_look",
        { { "plain", T("Plain") }, { "cozy", T("Book spines and hearts") }, { "neon", T("Neon") }, { "candles", T("Candles") } })
end

-- S.open(ctx, title, rows_fn, all): rows_fn(api) returns ButtonDialog rows.
--   api.again()   show this dialog again (nothing changed)
--   api.changed() redraw the card (every card when `all`), then show this dialog again
--   api.close()
function S.open(ctx, title, rows_fn, all)
    local ButtonDialog = require("ui/widget/buttondialog")
    local UIManager = require("ui/uimanager")
    local dialog
    local api = {}
    function api.close() if dialog then UIManager:close(dialog) end end
    function api.again() api.close(); S.open(ctx, title, rows_fn, all) end
    function api.changed()
        api.close()
        if all then reloadAll(ctx) else reload(ctx) end
        S.open(ctx, title, rows_fn, all)
    end
    local rows = rows_fn(api)
    -- a list that ends in Back (to the menu it came from) needs no Close too
    local last = rows[#rows]
    local ends_back = type(last) == "table" and #last == 1 and type(last[1]) == "table" and last[1].text == T("Back")
    if not ends_back then
        rows[#rows + 1] = { { text = T("Close"), callback = function() api.close() end } }
    end
    dialog = ButtonDialog:new{
        title = title, title_align = "center", width_factor = 0.86, buttons = rows,
    }
    UIManager:show(dialog)
end

--- KOReader's file chooser, for a file: a tap on the file chooses it (a
--- long-press too). Its own long-press asks "Choose this file?" in a box
--- that isn't modal, so over one of Reading Log's forms (modal, the chooser
--- with it) the box opened behind them and nothing seemed to happen.
--- o: PathChooser's own options (path, file_filter, onConfirm, title...).
function S.chooseFile(o)
    local UIManager = require("ui/uimanager")
    local ok, PathChooser = pcall(require, "ui/widget/pathchooser")
    if not ok then return end
    local lfs = require("libs/libkoreader-lfs")
    o.select_directory, o.select_file = false, true
    o.modal = true
    o.title = o.title or T("Tap a file to choose it")
    local chooser = PathChooser:new(o)
    local function pick(item)
        local path = item and item.path
        if not path or path:sub(-2) == "/." then return false end
        local okr, ffiUtil = pcall(require, "ffi/util")
        path = (okr and ffiUtil.realpath(path)) or path
        local attr = lfs.attributes(path)
        if not (attr and attr.mode == "file") then return false end
        UIManager:close(chooser)
        if o.onConfirm then UIManager:nextTick(function() o.onConfirm(path) end) end
        return true
    end
    function chooser:onMenuSelect(item)
        if pick(item) then return true end
        return PathChooser.onMenuSelect(self, item)
    end
    function chooser:onMenuHold(item)
        if pick(item) then return true end
        return true
    end
    UIManager:show(chooser)
    return chooser
end

function S.header(text) return { { text = text, enabled = false }, _sui = { kind = "header", text = text } } end

-- A card's own settings in the same order on every card: what it shows,
-- then how it looks, then what tapping part of it does. (Each heading and the
-- rows under it move together; their order among themselves stays.)
local LOOK_HEADS = { "Look", "Look, for both cover calendars", "Look, for every quote card", "Dot colours",
    "Charts, on every card", "Style",
    "Shape, for every rings card", "Heart colours", "A broken heart when you miss", "Streak ring fills at" }
local TAP_HEADS = { "Tapping a quote opens", "Tapping a cover", "Tapping the cover" }
function S.orderRows(rows)
    local look, tap = {}, {}
    for _, h in ipairs(LOOK_HEADS) do look[T(h)] = true end
    for _, h in ipairs(TAP_HEADS) do tap[T(h)] = true end
    local parts = { {}, {}, {} }
    local into = parts[1]
    for _, r in ipairs(rows) do
        local head = type(r) == "table" and r._sui and r._sui.kind == "header" and r._sui.text
        if head then
            into = (look[head] and parts[2]) or (tap[head] and parts[3]) or parts[1]
        end
        -- (a row that says where it goes: _part 1 is with the card's own rows)
        local to = type(r) == "table" and r._part and parts[r._part] or into
        to[#to + 1] = r
    end
    local out = {}
    for _, part in ipairs(parts) do for _, r in ipairs(part) do out[#out + 1] = r end end
    return out
end

-- A row of radio buttons. options = { { value, label }, ... }
function S.radio(api, options, current, on_pick)
    local row = { _sui = { kind = "radio", options = options, current = current, on_pick = on_pick } }
    for _, opt in ipairs(options) do
        local active = opt[1] == current
        row[#row + 1] = {
            text = (active and CHECK or "") .. tostring(opt[2]),
            callback = function()
                if active then return end
                on_pick(opt[1])
                api.changed()
            end,
        }
    end
    return row
end

local function shorten(v, n)
    v = tostring(v)
    -- (by characters, not bytes: never cut a letter in two)
    local chars = {}
    for ch in v:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
    if #chars > n then return table.concat(chars, "", 1, n - 1) .. ELLIPSIS end
    return v
end

-- "Label: value" row that opens a text or number prompt.
-- o = { hint=, number=bool, min=, max=, empty_label=, description= }
function S.input(api, label, value, on_save, o)
    o = o or {}
    local shown = (value == nil or value == "") and (o.empty_label or T("not set"))
        or shorten((tostring(value):gsub("\n", " / ")), 28)
    return { _sui = { kind = "input", label = label, value = value, on_save = on_save, o = o }, {
        text = label .. ": " .. shown,
        callback = function()
            api.close()
            local UIManager = require("ui/uimanager")
            local InputDialog = require("ui/widget/inputdialog")
            local input
            input = InputDialog:new{
                title = label,
                description = o.description,
                input = value ~= nil and tostring(value) or "",
                input_hint = o.hint,
                input_type = o.number and "number" or nil,
                -- several lines (the letter board's text)
                allow_newline = o.multiline or nil,
                buttons = { {
                    { text = T("Cancel"), id = "close", callback = function()
                        UIManager:close(input)
                        api.again()
                    end },
                    { text = T("Save"), is_enter_default = true, callback = function()
                        local txt = input:getInputText() or ""
                        UIManager:close(input)
                        if o.number then
                            local n = tonumber(txt)
                            if n then
                                n = math.floor(n)
                                if o.min and n < o.min then n = o.min end
                                if o.max and n > o.max then n = o.max end
                                on_save(n)
                            end
                        else
                            on_save((txt:gsub("^%s+", ""):gsub("%s+$", "")))
                        end
                        api.changed()
                    end },
                } },
            }
            UIManager:show(input)
            input:onShowKeyboard()
        end,
    } }
end

-- "Label: 4 Oct 2026" row that opens KOReader's date picker.
function S.date(api, label, value, on_save)
    local y, m, d = A.parseYmd(value)
    local shown = y and (d .. " " .. A.date("%b", os.time{ year = y, month = m, day = d, hour = 12 }) .. " " .. y) or T("not set")
    return { _sui = { kind = "date", label = label, value = value, on_save = on_save, shown = shown }, {
        text = label .. ": " .. shown,
        callback = function()
            api.close()
            local UIManager = require("ui/uimanager")
            local DateTimeWidget = require("ui/widget/datetimewidget")
            if not y then
                local t = os.date("*t")
                y, m, d = t.year, t.month, t.day
            end
            UIManager:show(DateTimeWidget:new{
                year = y, month = m, day = d,
                ok_text = tr("Set date"),
                title_text = label,
                callback = function(t)
                    on_save(string.format("%04d-%02d-%02d", t.year, t.month, t.day))
                    api.changed()
                end,
                cancel_callback = function() api.again() end,
            })
        end,
    } }
end

-- "Label: value" row that opens a list to pick one from.
-- options = { { value, label }, ... }
function S.pick(ctx, api, label, options, current, on_pick)
    local shown = T("not set")
    for _, opt in ipairs(options) do
        if opt[1] == current then shown = shorten(opt[2], 28) end
    end
    return { _sui = { kind = "pick", label = label, options = options, current = current, on_pick = on_pick }, {
        text = label .. ": " .. shown,
        callback = function()
            api.close()
            S.open(ctx, label, function(sub)
                local rows = {}
                for _, opt in ipairs(options) do
                    rows[#rows + 1] = { {
                        text = ((opt[1] == current) and CHECK or "") .. shorten(opt[2], 44),
                        -- a font's name in that font (its file, as the third field)
                        font_face = type(opt[3]) == "string" and opt[3] or nil,
                        callback = function()
                            on_pick(opt[1])
                            sub.close()
                            reload(ctx)
                            api.again()
                        end,
                    } }
                end
                if #rows == 0 then rows[1] = S.header(T("Nothing to choose from yet")) end
                -- replace the sub-dialog's own Close with "back to the card's settings"
                rows[#rows + 1] = { { text = T("Back"), callback = function() sub.close(); api.again() end } }
                return rows
            end)
        end,
    } }
end

-- "Label: a, b" row that opens a list to tick any number from (none = any).
-- options = { { value, label }, ... }; current = list of values.
function S.multi(ctx, api, label, options, current, on_change, any_label)
    current = type(current) == "table" and current or {}
    local shown = #current == 0 and (any_label or "any") or shorten(table.concat(current, ", "), 28)
    return { _sui = { kind = "multi", label = label, options = options, current = current, on_change = on_change,
                      any_label = any_label }, {
        text = label .. ": " .. shown,
        callback = function()
            api.close()
            local function show()
                S.open(ctx, label, function(sub)
                    local on = {}
                    for _, v in ipairs(current) do on[v:lower()] = true end
                    local rows, line = {}, {}
                    rows[#rows + 1] = { { text = ((#current == 0) and CHECK or "") .. (any_label or T("Any")), callback = function()
                        current = {}
                        on_change(nil)
                        sub.close(); show()
                    end } }
                    for _, opt in ipairs(options) do
                        local v = opt[1]
                        line[#line + 1] = {
                            text = (on[v:lower()] and CHECK or "") .. shorten(opt[2], 26),
                            callback = function()
                                local list = {}
                                for _, cur in ipairs(current) do if cur:lower() ~= v:lower() then list[#list + 1] = cur end end
                                if not on[v:lower()] then list[#list + 1] = v end
                                current = list
                                on_change(#list > 0 and list or nil)
                                sub.close(); show()
                            end,
                        }
                        if #line == 2 then rows[#rows + 1] = line; line = {} end
                    end
                    if #line > 0 then rows[#rows + 1] = line end
                    if #options == 0 then rows[#rows + 1] = S.header(T("Nothing to choose from yet")) end
                    rows[#rows + 1] = { { text = T("Back"), callback = function() sub.close(); reload(ctx); api.again() end } }
                    return rows
                end)
            end
            show()
        end,
    } }
end

-- ─── per-card rows ───────────────────────────────────────────────────────────


local function collectionOptions(with_none)
    local names = D.collections()
    local out = {}
    if with_none then out[1] = { "", with_none } end
    for _, n in ipairs(names) do out[#out + 1] = { n, D.collectionLabel(n) } end
    return out
end

local ROWS = {}

ROWS.banner = function(env, api)
    return {
        S.header(T("Style")),
        S.radio(api, { { "heading", T("Heading") }, { "glance", T("At a glance") }, { "classic", T("Classic") } },
            env.cfg("style", "heading"), function(v) env.setcfg("style", v) end),
        S.input(api, T("Top line"), env.cfg("line1", ""), function(v) env.setcfg("line1", v) end,
            { hint = T("e.g. Sam's"), empty_label = T("(hidden)") }),
        S.input(api, T("Bottom line"), env.cfg("line2", ""), function(v) env.setcfg("line2", v) end,
            { hint = T("e.g. My Library"), empty_label = T("(hidden)") }),
    }
end

ROWS.continue = function(env, api)
    return {
        S.header(T("How many books to cycle through")),
        S.radio(api, { { 3, "3" }, { 5, "5" }, { 8, "8" } }, tonumber(env.cfg("count", 5)) or 5,
            function(v) env.setcfg("count", v) end),
        S.header(T("Look")),
        S.radio(api, { { "classic", T("Classic") }, { "scrapbook", T("Scrapbook") }, { "hud", T("HUD") }, { "framed", T("Framed") } }, env.cfg("look", "classic"),
            function(v) env.setcfg("look", v ~= "classic" and v or nil) end),
    }
end

ROWS.timeline = function(env, api)
    return {
        S.header(T("Look")),
        S.radio(api, { { "plain", T("Plain") }, { "sky", T("Sky") }, { "skyline", T("Skyline") }, { "celestial", T("Celestial") } }, env.cfg("look", "plain"),
            function(v) env.setcfg("look", v ~= "plain" and v or nil) end),
    }
end

ROWS.trends = function(env, api)
    return {
        S.header(T("Look")),
        S.radio(api, { { "plain", T("Plain") }, { "notes", T("Sticky notes") }, { "diagnostics", T("Diagnostics") }, { "catalogue", T("Catalogue cards") } }, env.cfg("look", "plain"),
            function(v) env.setcfg("look", v ~= "plain" and v or nil) end),
    }
end

-- Default, Cute or Cyber: every card's look of that style at once. Each card
-- can still be changed on its own afterwards. Cyber also puts on the Cyber
-- theme (black, neon accents); the theme and accents from before come back
-- when another style is chosen.
local CUTE = { { "ring_shape", "hearts" }, { "challenge_style", "flower" }, { "bookclub_look", "garden" },
    { "goal_look", "jar" }, { "quote_look", "paper" }, { "calendar_look", "polaroid" },
    { "continue_look", "scrapbook" }, { "trends_look", "notes" }, { "chart_look", "cozy" },
    { "timeline_look", "sky" }, { "forecast_look", "calendar" }, { "device_look", "hearts" },
    { "books_year_look", "heart" }, { "streak_flame_look", "heart" }, { "letter_board_look", "lightbox" },
    { "pages_today_look", "note" }, { "pages_turned_look", "worm" },
    { "total_pages_look", "worm" } }
local CYBER = { { "ring_shape", "segments" }, { "challenge_style", "neural" }, { "bookclub_look", "stream" },
    { "goal_look", "terminal" }, { "quote_look", "terminal" }, { "calendar_look", "brackets" },
    { "continue_look", "hud" }, { "trends_look", "diagnostics" }, { "chart_look", "neon" },
    { "timeline_look", "skyline" }, { "forecast_look", "countdown" }, { "device_look", "monitor" },
    { "books_year_look", "neon" }, { "streak_flame_look", "neon" }, { "letter_board_look", "led" },
    { "pages_today_look", "counter" }, { "pages_turned_look", "counter" },
    { "total_pages_look", "counter" } }
local ACADEMIA = { { "ring_shape", "watch" }, { "challenge_style", "chess" }, { "bookclub_look", "ledger" },
    { "goal_look", "globe" }, { "quote_look", "manuscript" }, { "calendar_look", "gilt" },
    { "continue_look", "framed" }, { "trends_look", "catalogue" }, { "chart_look", "candles" },
    { "timeline_look", "celestial" }, { "forecast_look", "almanac" }, { "year_covers_look", "gallery" },
    { "device_look", "candle" }, { "books_year_look", "plaque" }, { "streak_flame_look", "candle" },
    { "letter_board_look", "chalk" }, { "pages_today_look", "card" }, { "pages_turned_look", "book" },
    { "total_pages_look", "ledger" } }
A.CUTE, A.CYBER, A.ACADEMIA = CUTE, CYBER, ACADEMIA
-- Looks added to a style after it first came out. A reader who already has
-- that style on gets the new look too (once), so the style stays whole
-- rather than turning "mixed" with an update.
local ADDED_LATER = { device_look = true, books_year_look = true, streak_flame_look = true,
    letter_board_look = true, pages_today_look = true, pages_turned_look = true,
    total_pages_look = true }
local function fillAddedLooks()
    -- (2: the ornaments' looks joined after the first round; 3: Pages
    -- turned; 4: Lifetime pages)
    if (tonumber(A.get("looks_filled", 0)) or 0) >= 4 then return end
    for _, list in ipairs({ CUTE, CYBER, ACADEMIA }) do
        local all = true
        for _, kv in ipairs(list) do
            if not ADDED_LATER[kv[1]] and A.get(kv[1]) ~= kv[2] then all = false break end
        end
        if all then
            for _, kv in ipairs(list) do
                if ADDED_LATER[kv[1]] and A.get(kv[1]) == nil then A.set(kv[1], kv[2]) end
            end
        end
    end
    A.set("looks_filled", 4)
end
A.fillAddedLooks = fillAddedLooks
pcall(fillAddedLooks)
-- the styles that come with a theme of their own
local STYLE_THEME = { cyber = "cyber", academia = "academia" }
local function countOn(list)
    local on = 0
    for _, kv in ipairs(list) do if A.get(kv[1]) == kv[2] then on = on + 1 end end
    return on
end
-- A downloaded style (stylepacks.lua) is "pack:<id>".
local function packOf(v)
    local id = type(v) == "string" and v:match("^pack:(.+)$")
    return id and A.packs and A.packs.get(id) or nil
end
-- whether a theme is one a style brings (Cyber, Dark Academia, a pack's)
local function styleTheme(id)
    for _, t in pairs(STYLE_THEME) do if t == id then return true end end
    local th = A.THEMES[id]
    return th and th.pack ~= nil or false
end
-- Your mix: the looks you picked card by card (a chess board here, hearts
-- there). Choosing a style sets every card's look, so the mix is kept
-- first, and "Your mix" in Style puts it back.
local function lookKeys()
    local keys, seen = {}, {}
    local function add(list)
        for _, kv in ipairs(list or {}) do
            if not seen[kv[1]] then seen[kv[1]] = true; keys[#keys + 1] = kv[1] end
        end
    end
    add(CUTE); add(CYBER); add(ACADEMIA)
    if A.packs then
        for _, id in ipairs(A.packs.ids()) do
            local p = A.packs.get(id)
            if p then add(p.looks) end
        end
    end
    return keys
end
local function currentMix()
    local mix, any = {}, false
    for _, k in ipairs(lookKeys()) do
        local v = A.get(k)
        if v ~= nil then mix[k] = v; any = true end
    end
    return any and mix or nil
end
local function isOwnMix()
    local saved = A.get("own_looks", nil)
    if type(saved) ~= "table" or A.get("style_pack", nil) then return false end
    for _, k in ipairs(lookKeys()) do
        if A.get(k) ~= saved[k] then return false end
    end
    return true
end

function A.styleNow()
    pcall(fillAddedLooks)
    local p = A.packs and A.packs.active()
    if p then
        -- every look the pack sets, and its theme if it has one
        -- (its colours can be swapped for White, Dark or Paper in Colours:
        -- it's still the same style)
        if countOn(p.looks) == #p.looks then return "pack:" .. p.id end
        return "mixed"
    end
    local cute, cyber, acad = countOn(CUTE), countOn(CYBER), countOn(ACADEMIA)
    if cute == #CUTE then return "cute" end
    if cyber == #CYBER then return "cyber" end
    if acad == #ACADEMIA then return "academia" end
    if cute == 0 and cyber == 0 and acad == 0 and not currentMix() then return "default" end
    if isOwnMix() then return "own" end
    return "mixed"
end
function A.setStyle(v)
    -- leaving looks picked card by card: keep them as Your mix
    if v ~= "own" then
        local ok, now = pcall(A.styleNow)
        if ok and now == "mixed" then
            local mix = currentMix()
            if mix then A.set("own_looks", mix) end
        end
    end
    local pack = packOf(v)
    local list = (v == "cute" and CUTE) or (v == "cyber" and CYBER) or (v == "academia" and ACADEMIA) or (pack and pack.looks) or nil
    if v == "own" then
        local saved = A.get("own_looks", nil)
        list = {}
        if type(saved) == "table" then
            for _, k in ipairs(lookKeys()) do
                if saved[k] ~= nil then list[#list + 1] = { k, saved[k] } end
            end
        end
    end
    for _, k in ipairs(lookKeys()) do A.set(k, nil) end
    local was = A.packs and A.packs.active()
    if was then for _, kv in ipairs(was.looks) do A.set(kv[1], nil) end end
    A.set("style_pack", pack and pack.id or nil)
    if list then for _, kv in ipairs(list) do A.set(kv[1], kv[2]) end end
    local own = STYLE_THEME[v] or (pack and pack.theme_id)
    if own then
        -- the theme and accents from before (kept when going from one such
        -- style straight to another)
        if not styleTheme(A.dayThemeId()) then
            A.set("style_before", { theme = A.get("theme", nil) or false, accent = A.get("accent", nil) or false,
                accent2 = A.get("accent2", nil) or false })
        end
        A.set("theme", own)
        A.set("accent", nil)
        A.set("accent2", nil)
    else
        -- leaving a style with a theme of its own: the theme and accents
        -- from before it. A style's theme (Cyber, Dark Academia, a pack's)
        -- doesn't stay behind under another style: with nothing saved from
        -- before (the theme was picked by hand, or by an older version),
        -- it goes back to the default theme.
        local before = A.get("style_before", nil)
        if styleTheme(A.dayThemeId()) then
            if type(before) == "table" then
                A.set("theme", before.theme or nil)
                A.set("accent", before.accent or nil)
                A.set("accent2", before.accent2 or nil)
            else
                A.set("theme", nil)
                A.set("accent", nil)
                A.set("accent2", nil)
            end
        end
        if before ~= nil then A.set("style_before", nil) end
    end
end

-- Colours: the style's own (with a style that brings some: Cyber, Dark
-- Academia, a downloaded one), or White, Dark or Paper.
local PLAIN_THEMES = { "white", "dark", "paper" }
function A.styleThemeId()
    local p = A.packs and A.packs.active()
    if p then return p.theme_id end
    local ok, now = pcall(A.styleNow)
    return ok and STYLE_THEME[now] or nil
end
--- The choices, and which one is on.
function A.colourOptions()
    local out = {}
    local own = A.styleThemeId()
    if own and A.THEMES[own] then
        out[#out + 1] = { "style", T("The style's") .. " (" .. A.THEMES[own].label .. ")" }
    end
    local cur = A.dayThemeId()
    local listed = cur == own
    for _, id in ipairs(PLAIN_THEMES) do
        out[#out + 1] = { id, A.THEMES[id].label }
        if id == cur then listed = true end
    end
    -- a style's colours kept on without the style (set by an older version)
    if not listed then out[#out + 1] = { cur, A.THEMES[cur].label } end
    return out, (own and cur == own) and "style" or cur
end
-- Font: the style's serif (a style that has one), your UI font, or any font
-- on the reader ("font:<file>").
function A.fontOptions()
    local out = {}
    if A.styleSerif() then out[#out + 1] = { "style", T("The style's") } end
    out[#out + 1] = { "ui", T("Your UI font") }
    -- (each font's name is shown in that font: the third field, its file)
    for _, f in ipairs(A.fontChoices()) do out[#out + 1] = { "font:" .. f[1], f[2], f[1] } end
    return out
end
function A.fontNow()
    local f = A.get("style_font", "style")
    if f == "custom" and A.customFont() then return "font:" .. A.customFont() end
    if f == "ui" or f == "custom" or not A.styleSerif() then return "ui" end
    return "style"
end
function A.setFont(v)
    if type(v) == "string" and v:sub(1, 5) == "font:" then
        A.set("font_file", v:sub(6))
        A.set("style_font", "custom")
    elseif v == "ui" then
        A.set("style_font", "ui")
    else
        A.set("style_font", nil)
    end
end

-- In night mode, one choice: Automatic (White turns over with the screen,
-- other colours keep their look), turn over with the screen, the same as by
-- day, or other colours for the night ("c:<colours>", shown as they are).
-- Kept as night_look (auto / turn / keep) and night_theme (the colours).
function A.nightOptions()
    local out = { { "auto", T("Automatic") }, { "turn", T("Turn over with the screen") }, { "keep", T("Same as by day") } }
    local seen = {}
    for _, o in ipairs((A.colourOptions())) do
        out[#out + 1] = { "c:" .. o[1], o[2] }
        seen[o[1] == "style" and (A.styleThemeId() or "") or o[1]] = true
    end
    -- the colours of every other style too (built in, then downloaded)
    local others = { STYLE_THEME.cyber, STYLE_THEME.academia }
    if A.packs then
        for _, id in ipairs(A.packs.ids()) do
            local p = A.packs.get(id)
            if p and p.theme_id then others[#others + 1] = p.theme_id end
        end
    end
    for _, tid in ipairs(others) do
        if A.THEMES[tid] and not seen[tid] then
            seen[tid] = true
            out[#out + 1] = { "c:" .. tid, A.tr(T("%1 colours"), A.THEMES[tid].label) }
        end
    end
    return out
end
function A.nightNow()
    local n = A.get("night_theme", nil)
    if n == "style" or (n and A.THEMES[n]) then return "c:" .. n end
    return A.nightSetting()
end
function A.setNight(v)
    local colours = type(v) == "string" and v:match("^c:(.+)$")
    if colours and (colours == "style" or A.THEMES[colours]) then
        A.set("night_theme", colours)
        A.set("night_look", nil)
    else
        A.set("night_theme", nil)
        A.set("night_look", (v == "turn" or v == "keep") and v or nil)
    end
end

function A.setColours(v)
    if v == "style" then v = A.styleThemeId() end
    if v and A.THEMES[v] then A.set("theme", v) end
end

-- Every style to choose from: the four built in, then the downloaded ones.
function A.styleOptions()
    local out = { { "default", T("Default") }, { "cute", T("Cute") }, { "cyber", T("Cyber") }, { "academia", T("Dark Academia") } }
    -- the looks you picked card by card, kept when you chose a style
    if type(A.get("own_looks", nil)) == "table" then out[#out + 1] = { "own", T("Your mix") } end
    if A.packs then
        -- built-in styles taken off the list (unless one is on now)
        local now = A.styleNow()
        local kept = {}
        for _, o in ipairs(out) do
            if not (A.packs.BUILTIN[o[1]] and A.packs.hidden(o[1]) and now ~= o[1]) then kept[#kept + 1] = o end
        end
        out = kept
        for _, id in ipairs(A.packs.ids()) do out[#out + 1] = { "pack:" .. id, A.packs.get(id).name } end
    end
    return out
end

-- The Style choice as radio rows, four to a row (for Simple UI's menus,
-- one list of all of them).
function S.styleRadios(api, ctx)
    local opts = A.styleOptions()
    local now = A.styleNow()
    local rows = {}
    for i = 1, #opts, 4 do
        local chunk = {}
        for k = i, math.min(i + 3, #opts) do chunk[#chunk + 1] = opts[k] end
        local row = S.radio(api, chunk, now, function(v) A.setStyle(v); reloadAll(ctx) end)
        if i == 1 then row._sui.options = opts else row._sui = { kind = "skip" } end
        rows[#rows + 1] = row
    end
    return rows
end

-- "Get more styles..." (the list on GitHub) and "Your styles..." (the ones
-- on this reader: hide the built-in ones, delete downloaded ones).
function S.moreStylesRow(api, ctx)
    local row = { { text = T("Get more styles") .. ELLIPSIS, callback = function()
        api.close()
        if A.packs then A.packs.browse(ctx) end
    end }, { text = T("Your styles") .. ELLIPSIS, callback = function()
        api.close()
        if A.packs then A.packs.manage(ctx) end
    end } }
    return row
end

function S.styleRows(api, ctx)
    local now = A.styleNow()
    local pack = A.packs and A.packs.active()
    local rows = { S.header(T("Style")) }
    for _, row in ipairs(S.styleRadios(api, ctx)) do rows[#rows + 1] = row end
    rows[#rows + 1] = S.header((now == "mixed" and T("Some cards have a look of their own."))
        or (now == "cyber" and T("Cyber turns on every card's cyber look at once, on a black page."))
        or (now == "academia" and T("Dark Academia turns on every card's dark academia look at once, on parchment."))
        or (pack and pack.description ~= "" and pack.description)
        or T("Cute turns on every card's cute look at once."))
    rows[#rows + 1] = S.moreStylesRow(api, ctx)
    return rows
end

-- Rings or hearts: one choice for every rings card (Activity, Week and Month
-- rings and the Mini dashboard), so changing it redraws them all.
function S.shapeRows(api, ctx)
    local function all_(fn) return function(v) fn(v); reloadAll(ctx) end end
    local all = api
    local cur = A.get("ring_shape", "rings")
    local pick = all_(function(v) A.set("ring_shape", v ~= "rings" and v or nil) end)
    local first = S.radio(all, { { "rings", T("Rings") }, { "hearts", T("Hearts") }, { "segments", T("Segments") } }, cur, pick)
    local second = S.radio(all, { { "dial", T("Brass dial") }, { "watch", T("Pocket watch") } }, cur, pick)
    -- as a menu, one choice of all five
    first._sui.options = { { "rings", T("Rings") }, { "hearts", T("Hearts") }, { "segments", T("Segments") },
        { "dial", T("Brass dial") }, { "watch", T("Pocket watch") } }
    second._sui = { kind = "skip" }
    local rows = { S.header(T("Shape, for every rings card")), first, second }
    if A.hearts() then
        rows[#rows + 1] = S.header(T("Heart colours"))
        rows[#rows + 1] = S.radio(all, { { "pink", T("Pink") }, { "card", T("Card colours") } }, A.get("heart_colors", "pink"),
            all_(function(v) A.set("heart_colors", v ~= "pink" and v or nil) end))
        rows[#rows + 1] = S.header(T("A broken heart when you miss"))
        rows[#rows + 1] = S.radio(all, { { "any", T("Either goal") }, { "both", T("Both goals") } }, A.get("heart_broken", "any"),
            all_(function(v) A.set("heart_broken", v ~= "any" and v or nil) end))
    end
    return rows
end

local function addAll(rows, more)
    for _, r in ipairs(more) do rows[#rows + 1] = r end
    return rows
end

ROWS.activity = function(env, api, ctx)
    local rows = {
        S.input(api, T("Pages a day"), env.cfg("page_goal", 30), function(v) env.setcfg("page_goal", v) end,
            { number = true, min = 1, max = 2000 }),
        S.input(api, T("Minutes a day"), D.dailyMinutesGoal(), function(v) D.setDailyMinutesGoal(v) end,
            { number = true, min = 1, max = A.host.GOALS.daily_max, description = A.host.GOALS.daily_note }),
    }
    if not A.hearts() then
        rows[#rows + 1] = S.header(T("Streak ring fills at"))
        rows[#rows + 1] = S.radio(api, { { 7, T("7 days") }, { 14, T("14 days") }, { 30, T("30 days") } },
            tonumber(env.cfg("streak_goal", 7)) or 7, function(v) env.setcfg("streak_goal", v) end)
    end
    rows[#rows + 1] = S.graceHeader()
    rows[#rows + 1] = S.graceRow(api)
    return addAll(rows, S.shapeRows(api, ctx))
end

--- The goal of a year gone by, a year at a time: ‹ 2026: 40 books ›, the
--- middle to change it. Opens on the year the Yearly page shows (else last
--- year); back as far as the Yearly page goes.
function S.pastGoalRows(api)
    local cur = tonumber(os.date("%Y"))
    local oldest = cur - (D.BACK_YEARS or 10)
    local vy, current = A.viewYear()
    local py = tonumber(A.state.goal_past_year) or (current and cur - 1 or vy)
    py = math.max(oldest, math.min(cur - 1, py))
    A.state.goal_past_year = py
    local g = D.yearGoalFor(py)
    local edit = S.input(api, tostring(py), g or "", function(v)
        D.setYearGoalFor(py, tonumber(v))
    end, { number = true, min = 1, max = 10000,
        description = A.tr(T("The goal %1 had. This year's goal doesn't change it."), py) })
    local function go(d) return function() A.state.goal_past_year = py + d; api.changed() end end
    return {
        S.header(T("A year keeps the goal it had. Changing this year's doesn't change them.")),
        { { text = "\xE2\x80\xB9", enabled = py > oldest, callback = go(-1) },
          { text = py .. ":  " .. (g and A.plural(g, "book", "books") or T("not set")), callback = function() edit[1].callback() end },
          { text = "\xE2\x80\xBA", enabled = py < cur - 1, callback = go(1) } },
    }
end

ROWS.goal = function(env, api, ctx)
    local target, other = D.yearGoal()
    local coll = env.cfg("coll", nil)
    local coll_set, coll_n = D.collectionSet(coll)
    local cur = env.cfg("look", "number")
    local pick = function(v) env.setcfg("look", v ~= "number" and v or nil) end
    local first = S.radio(api, { { "number", T("Number") }, { "jar", T("Jar of hearts") }, { "shards", T("Shards") } }, cur, pick)
    local second = S.radio(api, { { "terminal", T("Terminal") }, { "globe", T("Globe") } }, cur, pick)
    -- as a menu, one choice of all five
    first._sui.options = { { "number", T("Number") }, { "jar", T("Jar of hearts") }, { "shards", T("Shards") },
        { "terminal", T("Terminal") }, { "globe", T("Globe") } }
    second._sui = { kind = "skip" }
    local rows = {
        S.pick(ctx, api, T("Collection"), collectionOptions(T("All books")), coll or "",
            function(v) env.setcfg("coll", v ~= "" and v or nil) end),
    }
    if coll_set then
        -- only that collection's books count, against this card's own number
        rows[#rows + 1] = S.input(api, T("Books to read"), A.collGoal(env.cfg, coll_n),
            function(v) env.setcfg("coll_target", v) end,
            { number = true, min = 1, max = 10000, description = A.tr("Books from %1 to finish this year.", D.collectionLabel(coll)) })
    else
        rows[#rows + 1] = S.input(api, T("Books this year"), target, function(v) D.setYearGoal(v) end,
            { number = true, min = 1, max = A.host.GOALS.year_max, description = A.host.GOALS.year_note })
        -- the years gone by: one row, a year at a time (‹ 2026: 40 books ›)
        local past = { { text = T("Goals for past years"), callback = function()
            api.close()
            S.open(ctx, T("Goals for past years"), function(sub)
                local r = S.pastGoalRows(sub)
                r[#r + 1] = { { text = T("Back"), callback = function() sub.close(); api.again() end } }
                return r
            end, true)
        end } }
        past._sui = { kind = "submenu", label = T("Goals for past years"), rows_fn = function() return S.pastGoalRows(api) end }
        rows[#rows + 1] = past
    end
    rows[#rows + 1] = S.header(T("Look"))
    rows[#rows + 1] = first
    rows[#rows + 1] = second
    if not coll_set and A.host.ownOtherBooks() then
        rows[#rows + 1] = S.input(api, T("Read outside KOReader"), other, function(v) D.setOtherBooks(v) end,
            { number = true, min = 0, max = 1000, description = T("Paper books, audiobooks or another reader. Added to this year's count.") })
    end
    return rows
end

ROWS.books_year = function(env, api)
    return {
        S.input(api, T("Title"), env.cfg("title", ""), function(v) env.setcfg("title", v ~= "" and v or nil) end,
            { hint = T("e.g. My library"), empty_label = T("(none)") }),
        S.header(T("Look")),
        S.radio(api, { { "stack", T("Book stack") }, { "heart", T("Heart sticker") }, { "neon", T("Glitch billboard") }, { "plaque", T("Brass plaque") } },
            env.cfg("look", "stack"), function(v) env.setcfg("look", v ~= "stack" and v or nil) end),
    }
end

ROWS.streak_flame = function(env, api)
    return {
        S.header(T("Look")),
        S.radio(api, { { "flame", T("Flame") }, { "heart", T("Heart on fire") }, { "neon", T("Neon flame") }, { "candle", T("Candle") } },
            env.cfg("look", "flame"), function(v) env.setcfg("look", v ~= "flame" and v or nil) end),
        S.graceHeader(),
        S.graceRow(api),
    }
end

-- Streak grace, shared with Tools > Your reading: days in a row without
-- reading before a streak breaks (0 as it comes)
function S.graceHeader() return S.header(T("Streak grace: days you can skip")) end
function S.graceRow(api)
    return S.radio(api, { { 0, T("Off") }, { 1, T("1 day") }, { 2, T("2 days") }, { 3, T("3 days") } },
        math.floor(tonumber(A.get("streak_grace", 0)) or 0), function(v)
            A.set("streak_grace", v ~= 0 and v or nil)
            pcall(D.invalidate)
            A.epoch = (A.epoch or 0) + 1
            A.setEpoch = (A.setEpoch or 0) + 1
        end)
end

ROWS.letter_board = function(env, api)
    local text = env.cfg("text", nil)
    return {
        S.input(api, T("Words"), text or T("So many books, so little time"), function(v)
            env.setcfg("text", (v ~= "" and v ~= T("So many books, so little time")) and v or nil)
        end,
            { multiline = true, description = T("Start a new line wherever you want the board to break.") }),
        S.header(T("Stars")),
        S.radio(api, { { true, T("Shown") }, { false, T("Hidden") } }, env.cfg("stars", true) ~= false,
            function(v)
                -- (false kept as false: "v and nil or false" would store nothing)
                if v == false then env.setcfg("stars", false) else env.setcfg("stars", nil) end
            end),
        S.header(T("Look")),
        S.radio(api, { { "felt", T("Felt letter board") }, { "lightbox", T("Light box") }, { "led", T("LED marquee") }, { "chalk", T("Chalkboard") } },
            env.cfg("look", "felt"), function(v) env.setcfg("look", v ~= "felt" and v or nil) end),
    }
end

ROWS.pages_today = function(env, api)
    return {
        S.header(T("Look")),
        S.radio(api, { { "receipt", T("Receipt") }, { "note", T("Sticky note") }, { "counter", T("Heart monitor") }, { "card", T("Library card") } },
            env.cfg("look", "receipt"), function(v) env.setcfg("look", v ~= "receipt" and v or nil) end),
    }
end

ROWS.pages_turned = function(env, api)
    return {
        S.header(T("Count")),
        S.radio(api, { { "all", T("All time") }, { "year", T("This year") } }, env.cfg("period", "all"),
            function(v) env.setcfg("period", v ~= "all" and v or nil) end),
        S.header(T("Look")),
        S.radio(api, { { "flip", T("Flip counter") }, { "worm", T("Pink banner") }, { "counter", T("Data counter") }, { "book", T("Open book") } },
            env.cfg("look", "flip"), function(v) env.setcfg("look", v ~= "flip" and v or nil) end),
    }
end

ROWS.total_pages = function(env, api)
    local function shown(key, label)
        return {
            S.header(label),
            S.radio(api, { { "on", T("Shown") }, { "off", T("Hidden") } }, env.cfg(key, "on"),
                function(v) env.setcfg(key, v ~= "on" and v or nil) end),
        }
    end
    local rows = {}
    for _, p in ipairs({ { "show_year", T("This year") }, { "show_month", T("This month") }, { "show_week", T("This week") } }) do
        for _, r in ipairs(shown(p[1], p[2])) do rows[#rows + 1] = r end
    end
    for _, r in ipairs({
        S.header(T("Look")),
        S.radio(api, { { "plain", T("Plain") }, { "worm", T("Hearts") }, { "counter", T("Data counter") }, { "ledger", T("Ledger") } },
            env.cfg("look", "plain"), function(v) env.setcfg("look", v ~= "plain" and v or nil) end),
    }) do rows[#rows + 1] = r end
    return rows
end

ROWS.device = function(env, api)
    return {
        S.header(T("Look")),
        S.radio(api, { { "plain", T("Plain") }, { "hearts", T("Hearts") }, { "monitor", T("System monitor") }, { "candle", T("Candle") } },
            env.cfg("look", "plain"), function(v) env.setcfg("look", v ~= "plain" and v or nil) end),
    }
end

ROWS.tbr = function(env, api, ctx)
    local coll = P.tbr.collection(env)
    return {
        S.pick(ctx, api, T("Collection"), collectionOptions(), coll, function(v) env.setcfg("coll", v) end),
        S.input(api, T("Title"), env.cfg("title", ""), function(v) env.setcfg("title", v) end,
            { hint = T("e.g. October TBR"), empty_label = T("(month) TBR") }),
        S.input(api, T("Line underneath"), env.cfg("tagline", ""), function(v) env.setcfg("tagline", v) end,
            { hint = T("e.g. It's spooky season"), empty_label = T("(none)") }),
        S.header(T("Covers in the row")),
        S.radio(api, { { 4, "4" }, { 5, "5" }, { 6, "6" }, { 8, "8" } }, tonumber(env.cfg("count", 6)) or 6,
            function(v) env.setcfg("count", v) end),
        S.header(T("Label under each cover")),
        S.radio(api, { { "auto", T("Auto") }, { "status", T("Progress") }, { "format", T("Digital / Hardcopy") }, { "none", T("None") } },
            env.cfg("labels", "auto"), function(v) env.setcfg("labels", v) end),
        S.pick(ctx, api, T("Hardcopy collection"), collectionOptions(), env.cfg("hardcopy", "Hardcopy"),
            function(v) env.setcfg("hardcopy", v) end),
        S.header(T("Tapping a cover")),
        S.radio(api, { { "open", T("Opens the book") }, { "details", T("Shows book details") } },
            env.cfg("tap", "open"), function(v) env.setcfg("tap", v) end),
    }
end

ROWS.genres = function(env, api)
    return {
        S.header(T("Genres to list")),
        S.radio(api, { { 3, "3" }, { 4, "4" }, { 5, "5" } }, tonumber(env.cfg("count", 3)) or 3,
            function(v) env.setcfg("count", v) end),
    }
end

ROWS.year_covers = function(env, api)
    return {
        S.header(T("Layout")),
        S.radio(api, { { "wall", T("Cover wall") }, { "months", T("Stacked by month") } }, env.cfg("layout", "wall"),
            function(v) env.setcfg("layout", v ~= "wall" and v or nil) end),
        S.header(T("Look")),
        S.radio(api, { { "plain", T("Plain") }, { "gallery", T("Gallery wall") } }, A.get("year_covers_look", "plain"),
            function(v) A.set("year_covers_look", v ~= "plain" and v or nil) end),
    }
end

ROWS.challenge = function(env, api)
    local metric = env.cfg("metric", "auto")
    local manual = tonumber(env.cfg("target", nil))
    local auto = D.challenge(nil, metric, nil)
    local unit = auto and T(auto.metric) or ""
    local rows = {
        S.header(T("The challenge counts")),
        S.radio(api, { { "auto", T("Auto") }, { "pages", T("Pages") }, { "minutes", T("Minutes") }, { "days", T("Reading days") } },
            metric, function(v) env.setcfg("metric", v ~= "auto" and v or nil) end),
        S.input(api, T("Target"), manual, function(v) env.setcfg("target", v) end, {
            number = true, min = 1, max = 1000000, start = auto and auto.target or nil,
            step = (auto and auto.metric == "days") and 1 or 10,
            empty_label = T("auto") .. (auto and (" (" .. A.thousands(auto.target) .. " " .. unit .. ")") or ""),
            description = A.tr("How many %1 to read this month.", unit ~= "" and unit or T("pages, minutes or days")),
        }),
    }
    if manual then
        rows[#rows + 1] = { { text = T("Use the automatic target"), callback = function()
            env.setcfg("target", nil)
            api.changed()
        end } }
    end
    rows[#rows + 1] = S.header(T("Auto takes turns month by month and aims a little above your last three months."))
    rows[#rows + 1] = S.header(T("Look"))
    local function setStyle(v) env.setcfg("style", v ~= "ring" and v or nil) end
    local cur = env.cfg("style", "ring")
    local first = S.radio(api, { { "ring", T("Ring") }, { "flower", T("Flower") }, { "reticle", T("Reticle") } }, cur, setStyle)
    local second = S.radio(api, { { "neural", T("Neural network") }, { "hourglass", T("Hourglass") }, { "chess", T("Chess board") } }, cur, setStyle)
    -- as a menu, one choice of all five
    first._sui.options = { { "ring", T("Ring") }, { "flower", T("Flower") }, { "reticle", T("Reticle") },
        { "neural", T("Neural network") }, { "hourglass", T("Hourglass") }, { "chess", T("Chess board") } }
    second._sui = { kind = "skip" }
    rows[#rows + 1] = first
    rows[#rows + 1] = second
    return rows
end

ROWS.forecast = function(env, api)
    return {
        S.header(T("Books listed")),
        S.radio(api, { { 1, "1" }, { 2, "2" }, { 3, "3" } }, tonumber(env.cfg("count", 3)) or 3,
            function(v) env.setcfg("count", v) end),
        S.header(T("Look")),
        S.radio(api, { { "plain", T("Plain") }, { "calendar", T("Desk calendar") }, { "countdown", T("Countdown") }, { "almanac", T("Almanac") } }, env.cfg("look", "plain"),
            function(v) env.setcfg("look", v ~= "plain" and v or nil) end),
    }
end

-- What a Control centre button can run: these KOReader actions (each with
-- an icon of its own) or any of Simple UI's Quick Actions. With Bookshelf, its
-- own action chooser and icon library instead (A.host.actionRows/pickIcon).
local GL = {
    wifi = "\xEE\xB2\xA8", night = "\xEE\xB2\x93", bulb = "\xEE\xB7\xA6", sun = "\xEE\x9F\x9F",
    flame = "\xEF\x92\x90", rotate = "\xEE\xAD\xB4", calendar = "\xEE\x9F\xAC", chart = "\xEE\xA0\xA7",
    sleep = "\xEE\xAE\xB1", search = "\xEE\xA9\x88", book = "\xEE\x9E\xBD", history = "\xEE\xA7\x99",
    star = "\xEE\xAF\x8D", heart = "\xEE\xA7\x90", library = "\xEE\xA8\xB0", folder = "\xEE\xA5\x8A",
    home = "\xEE\xA7\x9B", refresh = "\xEE\xAD\x8F", sync = "\xEE\xAF\xA5", power = "\xEE\xAC\xA4",
    battery = "\xEE\x9D\xB8", timer = "\xEE\xB0\x9A", bookmark = "\xEE\x9E\xBF", note = "\xEE\xAA\x9D",
    dictionary = "\xEE\xB4\x9C", translate = "\xEE\xB3\x89", tag = "\xEE\xAF\xB8", shuffle = "\xEE\xAE\x9C",
    download = "\xEE\xA1\xA1", contrast = "\xEE\xA2\x94", lock = "\xEE\xA8\xBD", eye = "\xEE\xA4\x87",
    image = "\xEE\xA7\xA8", coffee = "\xEE\xA1\xB5", headphones = "\xEE\xA7\x8A", wrench = "\xEE\xB2\xB6",
    puzzle = "\xEE\xAC\xB0",
}
S.ICON_ORDER = { "wifi", "night", "bulb", "sun", "flame", "rotate", "calendar", "chart", "sleep", "search",
    "book", "bookmark", "history", "star", "heart", "library", "folder", "home", "refresh", "sync", "power",
    "battery", "timer", "note", "dictionary", "translate", "tag", "shuffle", "download", "contrast", "lock",
    "eye", "image", "coffee", "headphones", "wrench", "puzzle" }
S.ICONS = GL

-- need = a Device check the action needs to do anything here
S.CONTROL_ACTIONS = {
    { id = "toggle_wifi", label = T("Wi-Fi"), icon = GL.wifi, need = "hasWifiToggle" },
    { id = "night_mode", label = T("Night mode"), icon = GL.night },
    { id = "toggle_frontlight", label = T("Light"), icon = GL.bulb, need = "hasFrontlight" },
    { id = "show_frontlight_dialog", label = T("Light settings"), icon = GL.sun, need = "hasFrontlight" },
    { id = "toggle_rotation", label = T("Rotate"), icon = GL.rotate },
    { id = "stats_calendar_view", label = T("Calendar"), icon = GL.calendar },
    { id = "reading_progress", label = T("Progress"), icon = GL.chart },
    { id = "suspend", label = T("Sleep"), icon = GL.sleep, need = "canSuspend" },
    { id = "file_search", label = T("Search"), icon = GL.search },
    { id = "open_previous_document", label = T("Last book"), icon = GL.book },
    { id = "history", label = T("History"), icon = GL.history },
    { id = "favorites", label = T("Favorites"), icon = GL.star },
    { id = "collections", label = T("Collections"), icon = GL.library },
    { id = "filemanager", label = T("Files"), icon = GL.folder },
    { id = "full_refresh", label = T("Refresh screen"), icon = GL.refresh },
    { id = "screenshot", label = T("Screenshot"), icon = GL.image },
    { id = "restart", label = T("Restart"), icon = GL.power, need = "canRestart" },
}

local function deviceCan(need)
    if not need then return true end
    local ok, Device = pcall(require, "device")
    if not (ok and Device and type(Device[need]) == "function") then return true end
    local ok2, yes = pcall(Device[need], Device)
    return (not ok2) or (yes and true or false)
end

--- { { entry, text } } for every action a button can be given.
function S.controlChoices()
    local out = {}
    for _, a in ipairs(S.CONTROL_ACTIONS) do
        if deviceCan(a.need) then
            out[#out + 1] = { { label = a.label, icon = a.icon, action = { [a.id] = true } }, a.icon .. "  " .. a.label }
        end
    end
    for _, qa in ipairs(A.host.quickActions()) do
        out[#out + 1] = { { label = qa.label, icon = GL.puzzle, qa = qa.id }, GL.puzzle .. "  " .. A.tr("Quick action: %1", qa.label) }
    end
    return out
end

local function sameAction(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if type(a.qa) == "string" or type(b.qa) == "string" then return a.qa == b.qa end
    local ka = type(a.action) == "table" and next(a.action)
    local kb = type(b.action) == "table" and next(b.action)
    return ka ~= nil and ka == kb
end

-- One Control centre button: its action, icon and name.
function S.controlButton(ctx, i, back)
    local function current() return A.controlButtons(8)[i] end
    local function again() S.controlButton(ctx, i, back) end
    local function changed(fields)
        local copy = {}
        for k, v in pairs(current()) do copy[k] = v end
        for k, v in pairs(fields) do copy[k] = v end
        A.setControlButton(i, copy)
        S.reload(ctx)
    end
    S.open(ctx, A.tr("Button %1", i), function(api)
        local e = current()
        local rows = {}
        rows[#rows + 1] = S.header((e.icon and (e.icon .. "  ") or "") .. tostring(e.label or T("an action")))
        -- Bookshelf: anything its action chooser offers, right here
        local bs_rows = A.host.actionRows and A.host.actionRows(
            function(fn) return function() api.close(); fn() end end,
            function(fields)
                fields.icon = fields.icon or e.icon
                A.setControlButton(i, fields)
                S.reload(ctx)
                again()
            end)
        if bs_rows then
            for _, r in ipairs(bs_rows) do rows[#rows + 1] = r end
        else
        rows[#rows + 1] = { { text = T("Action") .. ELLIPSIS, callback = function()
            api.close()
            S.open(ctx, A.tr("Button %1: action", i), function(sub)
                local list = {}
                for _, opt in ipairs(S.controlChoices()) do
                    list[#list + 1] = { {
                        text = (sameAction(opt[1], e) and CHECK or "") .. shorten(opt[2], 44),
                        callback = function()
                            sub.close()
                            -- a new action brings its own name and icon
                            local entry = {}
                            for k, v in pairs(opt[1]) do entry[k] = v end
                            A.setControlButton(i, entry)
                            S.reload(ctx)
                            again()
                        end,
                    } }
                end
                list[#list + 1] = { { text = tr("Back"), callback = function() sub.close(); again() end } }
                return list
            end)
        end } }
        end
        rows[#rows + 1] = { { text = T("Icon") .. ELLIPSIS, callback = function()
            api.close()
            -- Bookshelf: its icon library
            if A.host.pickIcon and A.host.pickIcon(function(icon)
                if icon then changed({ icon = icon }) end
                again()
            end) then return end
            S.open(ctx, A.tr("Button %1: icon", i), function(sub)
                local list, line = {}, {}
                for _, name in ipairs(S.ICON_ORDER) do
                    local g = GL[name]
                    line[#line + 1] = { text = ((e.icon == g) and CHECK or "") .. g, callback = function()
                        sub.close()
                        changed({ icon = g })
                        again()
                    end }
                    if #line == 6 then list[#list + 1] = line; line = {} end
                end
                if #line > 0 then list[#list + 1] = line end
                list[#list + 1] = { { text = tr("Back"), callback = function() sub.close(); again() end } }
                return list
            end)
        end } }
        -- one of KOReader's icons (with an icon pack such as Solar installed,
        -- its icons, which live in koreader/icons and win over KOReader's)
        local function useImage(path)
            local copy = {}
            for k, val in pairs(current()) do copy[k] = val end
            copy.image = path
            A.setControlButton(i, copy)
            S.reload(ctx)
            S.controlButton(ctx, i, back)
        end
        rows[#rows + 1] = { { text = T("KOReader's icons") .. ELLIPSIS, callback = function()
            api.close()
            local RP = A.readerPanel and A.readerPanel()
            if not RP then return S.controlButton(ctx, i, back) end
            local UIManager = require("ui/uimanager")
            local ButtonDialog = require("ui/widget/buttondialog")
            local names, seen = {}, {}
            -- your own (koreader/icons: an icon pack's) first, then KOReader's
            for _, n in ipairs(RP.ownIcons()) do if not seen[n] then seen[n] = true; names[#names + 1] = n end end
            for _, n in ipairs(RP.KO_ICONS) do if not seen[n] then seen[n] = true; names[#names + 1] = n end end
            local dialog
            local list, line = {}, {}
            for _, name in ipairs(names) do
                local path = RP.koIconPath(name)
                if path then
                    line[#line + 1] = { icon = name, callback = function()
                        UIManager:close(dialog)
                        useImage(path)
                    end }
                    if #line == 6 then list[#list + 1] = line; line = {} end
                end
            end
            if #line > 0 then list[#list + 1] = line end
            list[#list + 1] = { { text = T("Back"), callback = function()
                UIManager:close(dialog)
                S.controlButton(ctx, i, back)
            end } }
            dialog = ButtonDialog:new{ title = T("KOReader's icons"), title_align = "center", buttons = list }
            UIManager:show(dialog)
        end } }
        -- a picture of your own instead of the icon: any PNG, JPEG or SVG on the device
        local pic_name = e.image and (e.image:match("([^/]+)$") or e.image)
        rows[#rows + 1] = { { text = (pic_name and (T("Picture: ") .. pic_name) or T("Use a picture")) .. ELLIPSIS,
            callback = function()
                api.close()
                local UIManager = require("ui/uimanager")
                local okp, PathChooser = pcall(require, "ui/widget/pathchooser")
                if not okp then return S.controlButton(ctx, i, back) end
                local start = A.get("control_picture_dir", nil)
                if not start then
                    local okd, DataStorage = pcall(require, "datastorage")
                    start = okd and DataStorage:getDataDir() or "/"
                end
                S.chooseFile({
                    title = T("Pick a PNG, JPEG or SVG"),
                    select_directory = false, select_file = true, show_files = true,
                    path = start,
                    file_filter = function(name)
                        local n = name:lower()
                        return n:match("%.png$") ~= nil or n:match("%.jpe?g$") ~= nil or n:match("%.svg$") ~= nil
                    end,
                    onConfirm = function(path)
                        local copy = {}
                        for k, val in pairs(current()) do copy[k] = val end
                        copy.image = path
                        A.setControlButton(i, copy)
                        A.set("control_picture_dir", path:match("^(.*)/[^/]*$"))
                        S.reload(ctx)
                        S.controlButton(ctx, i, back)
                    end,
                })
            end } }
        if e.image then
            rows[#rows + 1] = { { text = T("Use the icon instead"), callback = function()
                local copy = {}
                for k, val in pairs(current()) do copy[k] = val end
                copy.image = nil
                A.setControlButton(i, copy)
                api.changed()
            end } }
        end
        rows[#rows + 1] = S.input(api, T("Name"), e.label or "", function(v) changed({ label = v }) end)
        rows[#rows + 1] = { { text = T("Reset this button to default"), callback = function()
            A.setControlButton(i, nil)
            api.changed()
        end } }
        if back then
            rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } }
        end
        return rows
    end)
end

ROWS.control = function(env, api, ctx)
    local count = A.clamp(tonumber(env.cfg("count", 6)) or 6, 1, 8)
    local function setCount(v) env.setcfg("count", v) end
    local four = S.radio(api, { { 1, "1" }, { 2, "2" }, { 3, "3" }, { 4, "4" } }, count, setCount)
    local eight = S.radio(api, { { 5, "5" }, { 6, "6" }, { 7, "7" }, { 8, "8" } }, count, setCount)
    -- as a menu, one choice of all eight
    four._sui.options = { { 1, "1" }, { 2, "2" }, { 3, "3" }, { 4, "4" }, { 5, "5" }, { 6, "6" }, { 7, "7" }, { 8, "8" } }
    eight._sui = { kind = "skip" }
    local rows = { S.header(T("Buttons")), four, eight }
    local list = A.controlButtons(count)
    -- from a settings menu the dialog closes back to the menu
    local back = (not api.menu) and function()
        S.card("control", ctx, function() return A.makeEnv("control", ctx, 0, 0) end)
    end or nil
    for i = 1, count do
        rows[#rows + 1] = { { text = i .. ". " .. tostring(list[i].label or T("an action")) .. ELLIPSIS, callback = function()
            api.close()
            S.controlButton(ctx, i, back)
        end } }
    end
    rows[#rows + 1] = S.header(T("Front light"))
    local bright = S.radio(api, { { true, T("Brightness shown") }, { false, T("Brightness hidden") } },
        env.cfg("brightness", true) ~= false, function(v) if v then env.setcfg("brightness", nil) else env.setcfg("brightness", false) end end)
    local warm = S.radio(api, { { true, T("Warmth shown") }, { false, T("Warmth hidden") } },
        env.cfg("warmth", true) ~= false, function(v) if v then env.setcfg("warmth", nil) else env.setcfg("warmth", false) end end)
    bright._sui.title, warm._sui.title = T("Brightness"), T("Warmth")
    rows[#rows + 1] = bright
    rows[#rows + 1] = warm
    return rows
end

ROWS.mini = function(env, api, ctx)
    local options = { { "none", T("Nothing") } }
    for _, k in ipairs(A.MINI_TILES) do options[#options + 1] = { k, A.MINI_LABEL[k] } end
    local rows = { S.header(T("Small cards, left to right (as many as fit)")) }
    for i = 1, A.MINI_MAX do
        rows[#rows + 1] = S.pick(ctx, api, T("Card ") .. i, options, env.cfg("tile" .. i, A.MINI_DEFAULT[i] or "none"),
            function(v) env.setcfg("tile" .. i, v) end)
    end
    -- three cards or more: side by side, or the first on the left and the
    -- rest on top of each other on the right
    rows[#rows + 1] = S.header(T("With three cards or more"))
    rows[#rows + 1] = S.radio(api, { { "auto", T("Auto") }, { "row", T("Side by side") }, { "stack", T("Stacked on the right") } },
        env.cfg("layout", "auto"), function(v) env.setcfg("layout", v ~= "auto" and v or nil) end)
    local control = { { text = T("Control centre buttons") .. ELLIPSIS, callback = function()
        api.close()
        S.card("control", ctx, function() return A.makeEnv("control", ctx, 0, 0) end)
    end } }
    -- as a menu: the Control centre's own settings, one level down
    control._sui = { kind = "submenu", label = T("Control centre buttons"),
        rows_fn = function() return ROWS.control(A.makeEnv("control", ctx, 0, 0), api, ctx) end }
    rows[#rows + 1] = control
    addAll(rows, S.shapeRows(api, ctx))
    rows[#rows + 1] = S.header(T("Rings goals, the challenge and the buttons are shared with their own cards."))
    return rows
end

ROWS.compare = function(env, api)
    return {
        S.header(T("Compare")),
        S.radio(api, { { "week", T("This week") }, { "month", T("This month") }, { "year", T("This year") } },
            env.cfg("period", "week"), function(v) env.setcfg("period", v ~= "week" and v or nil) end),
        S.header(T("Shows")),
        S.radio(api, { { "time", T("Time read") }, { "pages", T("Pages") }, { "both", T("Both") } },
            env.cfg("show", "time"), function(v) env.setcfg("show", v ~= "time" and v or nil) end),
    }
end

ROWS.library = function(env, api)
    return {
        S.header(T("Counts every book in your home folder, every 15 minutes at most.")),
        { { text = T("Count again now"), callback = function()
            D.recountLibrary()
            api.changed()
        end } },
    }
end

ROWS.authors = function(env, api)
    return {
        S.header(T("Most read by")),
        S.radio(api, { { "books", T("Books finished") }, { "time", T("Time read") } }, env.cfg("by", "books"),
            function(v) env.setcfg("by", v ~= "books" and v or nil) end),
        S.header(T("Authors listed")),
        S.radio(api, { { 3, "3" }, { 5, "5" }, { 8, "8" } }, tonumber(env.cfg("count", 5)) or 5,
            function(v) env.setcfg("count", v ~= 5 and v or nil) end),
    }
end

ROWS.pick = function(env, api, ctx)
    local lib = D.library() or { books = {} }
    local function values(field)
        local out = {}
        for _, v in ipairs(D.libraryValues(lib, field)) do out[#out + 1] = { v.name, v.name .. " (" .. v.n .. ")" } end
        return out
    end
    local function choose(key) return function(v) env.setcfg(key, v) end end
    return {
        S.header(T("A new pick")),
        S.radio(api, { { "day", T("Every day") }, { "week", T("Every week") }, { "month", T("Every month") }, { "tap", T("When I tap Another") } },
            env.cfg("every", "week"), function(v) env.setcfg("every", v ~= "week" and v or nil) end),
        S.pick(ctx, api, T("Pick from"), collectionOptions(T("The whole library")), env.cfg("coll", ""), choose("coll")),
        S.multi(ctx, api, T("Only these genres"), values("genres"), env.cfg("genres", nil), choose("genres"), T("Any genre")),
        S.multi(ctx, api, T("Only these authors"), values("authors"), env.cfg("authors", nil), choose("authors"), T("Any author")),
        S.header(T("Only books you haven't started. In a series, only the next one.")),
        S.header(T("Tapping the cover")),
        S.radio(api, { { "open", T("Opens the book") }, { "details", T("Shows book details") } },
            env.cfg("tap", "open"), function(v) env.setcfg("tap", v ~= "open" and v or nil) end),
    }
end

local function quoteLook(api, ctx)
    return sharedLook(api, ctx, T("Look, for every quote card"), "quote_look",
        { { "plain", T("Plain") }, { "paper", T("Notebook paper") }, { "terminal", T("Terminal") }, { "manuscript", T("Manuscript") } })
end
-- What counts as a finished book, for every card that counts them (one
-- setting; also in Tools > Reading Log).
function S.finishedRows(api, ctx)
    local rows = { sharedLook(api, ctx, T("A book counts as finished when"), "finished_by",
        { { "marked", T("Marked finished") }, { "read", T("Read to the end") }, { "either", T("Either") } }) }
    -- the same book twice in the statistics (a new copy of its file)
    rows[#rows + 1] = S.header(T("Count each book once"))
    rows[#rows + 1] = S.radio(api, { { "on", T("On") }, { "off", T("Off") } },
        A.get("merge_books", true) ~= false and "on" or "off", function(v)
            A.set("merge_books", v == "off" and false or nil)
            A.D.invalidate()
            S.reloadAll(ctx)
        end)
    return unpack(rows)
end

-- what a tap on a quote opens, for every quote card
local function quoteTap(api)
    return S.header(T("Tapping a quote opens")),
        S.radio(api, { { "book", T("The book, where you left off") }, { "highlight", T("The highlighted passage") } },
            A.get("quote_tap", "highlight"), function(v) A.set("quote_tap", v ~= "highlight" and v or nil) end)
end
-- KOReader's highlight colours, by name
local HL_COLOUR = { red = T("Red"), orange = T("Orange"), yellow = T("Yellow"), green = T("Green"),
    olive = T("Olive"), cyan = T("Cyan"), blue = T("Blue"), purple = T("Purple"), gray = T("Grey") }
local function colourName(c) return HL_COLOUR[c] or (c:sub(1, 1):upper() .. c:sub(2)) end

-- Highlight colours: a tick for each colour your highlights use; a colour
-- unticked is left out of this quote card (<name>_skip_colors).
local function quoteColours(api, ctx, name)
    local colours = D.highlightColours(name)
    local skip = D.quoteSkipColours(name) or {}
    local on, off = {}, 0
    for _, c in ipairs(colours) do
        if skip[c] then off = off + 1 else on[#on + 1] = colourName(c) end
    end
    local shown = off == 0 and T("All") or #on == 0 and T("None") or shorten(table.concat(on, ", "), 28)
    return { { text = T("Highlight colours") .. ": " .. shown, callback = function()
        api.close()
        local function show()
            S.open(ctx, T("Highlight colours"), function(sub)
                local rows = { S.header(T("Only ticked colours are quoted.")) }
                local now = D.quoteSkipColours(name) or {}
                local line = {}
                for _, c in ipairs(colours) do
                    line[#line + 1] = { text = (now[c] and "" or CHECK) .. colourName(c), callback = function()
                        local list = {}
                        for k in pairs(now) do if k ~= c then list[#list + 1] = k end end
                        if not now[c] then list[#list + 1] = c end
                        table.sort(list)
                        A.set(name .. "_skip_colors", #list > 0 and list or nil)
                        sub.close()
                        S.reloadAll(ctx)
                        show()
                    end }
                    if #line == 3 then rows[#rows + 1] = line; line = {} end
                end
                if #line > 0 then rows[#rows + 1] = line end
                if #colours == 0 then rows[#rows + 1] = S.header(T("None of your highlights has a colour yet.")) end
                rows[#rows + 1] = { { text = T("Back"), callback = function() sub.close(); api.again() end } }
                return rows
            end)
        end
        show()
    end } }
end

-- which books the quotes come from, each quote card its own (D.quoteFilter):
-- Include (only these) and Exclude (never these), each a list of collections
-- and books to tick

-- The books that could be quoted (they have highlights), and any ticked,
-- by title: { { fp, label } }
local function quoteBookList(which, name)
    local seen, out = {}, {}
    local hl = D.highlights(nil, true)
    local function add(fp)
        if seen[fp] then return end
        seen[fp] = true
        local info = D.info(fp)
        local label = info.title or fp:match("[^/]+$")
        if info.author and info.author ~= "" then label = label .. " \xE2\x80\x94 " .. info.author end
        out[#out + 1] = { fp, label, (info.title or ""):lower() }
    end
    for _, b in ipairs(hl and hl.books or {}) do add(b.fp) end
    for _, fp in ipairs(D.quoteSel(which, name).books) do add(fp) end
    table.sort(out, function(a, b) return a[3] < b[3] end)
    return out
end

local function bookRows(ctx, which, api, name)
    local rows = {}
    for _, b in ipairs(quoteBookList(which, name)) do
        local fp = b[1]
        rows[#rows + 1] = { { text = (D.quoteTicked(which, "books", fp, name) and CHECK or "") .. shorten(b[2], 48), callback = function()
            D.quoteToggle(which, "books", fp, name)
            api.changed()
        end } }
    end
    if #rows == 0 then rows[1] = S.header(T("None of your books has highlights yet.")) end
    return rows
end

local selDialog
local function selRows(ctx, which, api, back, name)
    local rows = {
        S.header(which == "inc" and T("Quote only from what's ticked. Nothing ticked: every book.")
            or T("Never quote from what's ticked.")),
        S.header(T("Collections")),
    }
    local names = D.collections()
    local line = {}
    for _, c in ipairs(names) do
        line[#line + 1] = { text = (D.quoteTicked(which, "colls", c, name) and CHECK or "") .. shorten(D.collectionLabel(c), 22), callback = function()
            D.quoteToggle(which, "colls", c, name)
            api.changed()
        end }
        if #line == 2 then rows[#rows + 1] = line; line = {} end
    end
    if #line > 0 then rows[#rows + 1] = line end
    if #names == 0 then rows[#rows + 1] = S.header(T("No collections yet. Make one in KOReader's file browser.")) end
    local n = #D.quoteSel(which, name).books
    local label = T("Books")
    local books = { { text = label .. ": " .. (n == 0 and T("None") or A.tr("%1 ticked", n)) .. ELLIPSIS, callback = function()
        api.close()
        local function reopen() selDialog(ctx, which, back, name) end
        S.open(ctx, label, function(sub)
            local r = bookRows(ctx, which, sub, name)
            r[#r + 1] = { { text = T("Back"), callback = function() sub.close(); reopen() end } }
            return r
        end)
    end } }
    -- as a menu: the books one level down
    books._sui = { kind = "submenu", label = label, rows_fn = function() return bookRows(ctx, which, api, name) end }
    rows[#rows + 1] = books
    return rows
end

selDialog = function(ctx, which, back, name)
    S.open(ctx, which == "inc" and T("Include") or T("Exclude"), function(sub)
        local rows = selRows(ctx, which, sub, back, name)
        rows[#rows + 1] = { { text = T("Back"), callback = function() sub.close(); if back then back() end end } }
        return rows
    end, true)
end

local function quoteSelRow(api, ctx, which, name)
    local label = which == "inc" and T("Include") or T("Exclude")
    local sel = D.quoteSel(which, name)
    local names = {}
    for _, c in ipairs(sel.colls) do names[#names + 1] = D.collectionLabel(c) end
    for _, fp in ipairs(sel.books) do names[#names + 1] = D.info(fp).title or fp:match("[^/]+$") end
    local shown = #names > 0 and shorten(table.concat(names, ", "), 26)
        or (which == "inc" and T("Every book") or T("Nothing"))
    local row = { { text = label .. ": " .. shown .. ELLIPSIS, callback = function()
        api.close()
        selDialog(ctx, which, function() api.again() end, name)
    end } }
    row._sui = { kind = "submenu", label = label, rows_fn = function() return selRows(ctx, which, api, nil, name) end }
    return row
end

local function quoteBooks(api, ctx, name)
    return S.header(T("This card quotes from")),
        quoteSelRow(api, ctx, "inc", name),
        quoteSelRow(api, ctx, "exc", name),
        quoteColours(api, ctx, name)
end

local function calendarLook(api, ctx)
    return sharedLook(api, ctx, T("Look, for both cover calendars"), "calendar_look",
        { { "plain", T("Plain") }, { "polaroid", T("Polaroids") }, { "brackets", T("Brackets") }, { "gilt", T("Gilt frames") } })
end

ROWS.quote = function(env, api, ctx)
    local h1, r1 = quoteLook(api, ctx)
    local h2, r2 = quoteTap(api)
    return {
        S.header(T("A new highlight from your books each day.")),
        { { text = T("Show another quote"), callback = function()
            D.nextQuote()
            api.changed()
        end } },
        h1, r1,
        h2, r2,
        quoteBooks(api, ctx, "quote"),
    }
end

for _, name in ipairs{ "quote2", "quote3", "quote4" } do
    ROWS[name] = function(_, api, ctx)
        local h1, r1 = quoteLook(api, ctx)
        local h2, r2 = quoteTap(api)
        return {
            S.header(T("A pick of its own, never the same highlight as your other quote cards.")),
            { { text = T("Show another quote"), callback = function()
                A.quoteAgain(name)
                api.changed()
            end } },
            h1, r1,
            h2, r2,
            quoteBooks(api, ctx, name),
        }
    end
end

ROWS.calendar = function(env, api, ctx)
    local h1, r1 = calendarLook(api, ctx)
    local rows = {
        S.header(T("Show")),
        S.radio(api, { { "month", T("The month") }, { "year", T("The whole year") } }, env.cfg("show", "month"),
            function(v)
                env.setcfg("show", v ~= "month" and v or nil)
                A.state["cal_view_" .. tostring(env.name or "calendar")] = nil
            end),
        S.header(T("Time on each day")),
        S.radio(api, { { true, T("Shown") }, { false, T("Hidden") } }, env.cfg("time", true) ~= false,
            function(v) if v then env.setcfg("time", nil) else env.setcfg("time", false) end end),
        h1, r1,
    }
    return rows
end
ROWS.cover_week = function(env, api, ctx)
    local h1, r1 = calendarLook(api, ctx)
    return {
        S.header(T("Time on each day")),
        S.radio(api, { { true, T("Shown") }, { false, T("Hidden") } }, env.cfg("time", true) ~= false,
            function(v) if v then env.setcfg("time", nil) else env.setcfg("time", false) end end),
        h1, r1,
    }
end
ROWS.cover_week = ROWS.calendar

ROWS.week = function(env, api)
    return {
        S.header(T("Bars show")),
        S.radio(api, { { "pages", T("Pages") }, { "minutes", T("Minutes") } }, env.cfg("metric", "pages"),
            function(v) env.setcfg("metric", v) end),
    }
end

ROWS.finished = function(env, api)
    return {
        S.header(T("Covers in the row")),
        S.radio(api, { { 4, "4" }, { 5, "5" }, { 6, "6" }, { 8, "8" } }, tonumber(env.cfg("count", 6)) or 6,
            function(v) env.setcfg("count", v) end),
    }
end

ROWS.deadline = function(env, api, ctx)
    local books = {}
    local seen = {}
    local cur = env.cfg("book", "")
    for _, b in ipairs(D.reading(8)) do
        books[#books + 1] = { b.fp, b.title }
        seen[b.fp] = true
    end
    if cur ~= "" and not seen[cur] then
        table.insert(books, 1, { cur, D.info(cur).title })
    end
    local today = A.todayYmd()
    return {
        S.pick(ctx, api, T("Book"), books, cur, function(v)
            env.setcfg("book", v)
            env.setcfg("since", today)
        end),
        S.date(api, T("Finish by"), env.cfg("due", ""), function(v)
            env.setcfg("due", v)
            if env.cfg("since", "") == "" then env.setcfg("since", today) end
        end),
        S.input(api, T("For"), env.cfg("label", T("Finish by")), function(v) env.setcfg("label", v) end,
            { hint = T("e.g. Library loan"), empty_label = T("(no label)") }),
        S.date(api, T("Counting from"), env.cfg("since", ""), function(v) env.setcfg("since", v) end),
    }
end

-- Tick which of the collection's books are the club's picks for a month.
-- The arrows step to other months, so next month's can be lined up early.
-- A month of the Book club or TBR year, for choosing its books: the books
-- (this month's own first if they've left the collection, then unplanned,
-- then the rest by month), which are chosen, and where the others are planned.
-- (order: a list of books already shown; kept as it is, so a cover tapped
-- doesn't jump to the end)
local function clubMonth(env, offset, order)
    local m = {}
    local key, when = P.bookclub.monthKey(offset)
    m.key = key
    m.label = A.date("%B", when) .. " " .. os.date("%Y", when)
    m.plan = env.name == "tbr_year"
    local st
    if m.plan then
        local list, coll = P.tbr_year.books(env)
        st = coll and { books = list } or nil
    else
        st = P.bookclub.state(env)
    end
    m.st = st
    local all = env.cfg("picks", nil)
    if type(all) ~= "table" then all = {} end
    m.all = all
    local chosen = {}
    for _, fp in ipairs(type(all[key]) == "table" and all[key] or {}) do chosen[fp] = true end
    m.chosen = chosen
    -- where each book is already planned, so it isn't put in twice
    local where, month = {}, {}
    local this_y = key:sub(1, 4)
    local keys = {}
    for k in pairs(all) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local ky, km = tostring(k):match("^(%d%d%d%d)%-(%d%d)$")
        if ky and k ~= key and type(all[k]) == "table" then
            local when_k = os.time{ year = tonumber(ky), month = tonumber(km), day = 15, hour = 12 }
            local lab = ky == this_y and A.date("%b", when_k) or (A.date("%b", when_k) .. " " .. ky)
            for _, fp in ipairs(all[k]) do where[fp] = where[fp] or lab end
        end
        -- every book's own month, this one's too (the TBR year shows it under each)
        if ky and type(all[k]) == "table" then
            local when_k = os.time{ year = tonumber(ky), month = tonumber(km), day = 15, hour = 12 }
            local lab = ky == this_y and A.date("%b", when_k) or (A.date("%b", when_k) .. " " .. ky)
            for _, fp in ipairs(all[k]) do month[fp] = month[fp] or lab end
        end
    end
    m.where, m.month = where, month
    -- (a finished book taken off the TBR stays in its month)
    local books, in_coll = {}, {}
    for _, b in ipairs(st and st.books or {}) do in_coll[b.fp] = true end
    for _, fp in ipairs(type(all[key]) == "table" and all[key] or {}) do
        if not in_coll[fp] then
            local pct, status = D.progress(fp)
            local info = D.info(fp)
            books[#books + 1] = { fp = fp, title = info and info.title or "?",
                finished = status == "finished", pct = A.clamp(tonumber(pct) or 0, 0, 1) }
        end
    end
    for _, b in ipairs(st and st.books or {}) do books[#books + 1] = b end
    -- books with no month yet first, then the planned ones by month
    -- (each keeps its place otherwise: unread before read)
    local month_of = {}
    for _, k in ipairs(keys) do
        if tostring(k):match("^%d%d%d%d%-%d%d$") and type(all[k]) == "table" then
            for _, fp in ipairs(all[k]) do month_of[fp] = month_of[fp] or k end
        end
    end
    for i, b in ipairs(books) do b._i = i end
    if order then
        local at = {}
        for i, b in ipairs(order) do at[b.fp] = i end
        table.sort(books, function(x, y)
            local ax, ay = at[x.fp] or (1e6 + x._i), at[y.fp] or (1e6 + y._i)
            return ax < ay
        end)
        m.books = books
        m.empty = st and T("No books in the collection yet")
            or (m.plan and T("No collection yet") or T("No book club collection yet"))
        return m
    end
    table.sort(books, function(x, y)
        local ma, mb = month_of[x.fp], month_of[y.fp]
        if (ma == nil) ~= (mb == nil) then return ma == nil end
        if ma and mb and ma ~= mb then return ma < mb end
        return x._i < y._i
    end)
    m.books = books
    m.empty = st and T("No books in the collection yet")
        or (m.plan and T("No collection yet") or T("No book club collection yet"))
    return m
end

-- Book b on or off the month (the picks kept in the collection's own order).
local function clubToggle(env, m, b)
    local list = {}
    for _, other in ipairs(m.books) do
        local on = m.chosen[other.fp]
        if other.fp == b.fp then on = not on end
        if on then list[#list + 1] = other.fp end
    end
    local copy = {}
    for k, v in pairs(m.all) do copy[k] = v end
    copy[m.key] = (#list > 0) and list or nil
    env.setcfg("picks", copy)
end

-- The covers, a month at a time: tap a cover to put it on the month or take
-- it off; ‹ › for the month, a swipe for the next page of covers.
local function clubPicksSheet(ctx, env, back, offset, sheet)
    local tone = A.tone("ink")
    local floor, max, min = math.floor, math.max, math.min
    local page, changed = 1, false
    local m = clubMonth(env, offset)
    local function draw(self, w)
        local H = self.page_h or floor(w * 1.6)
        local s = min(w, H / 1.35) / 900
        local function px(v) return max(1, floor(v * s + 0.5)) end
        local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
        local rule = A.mix(tone.fg, tone.bg, 0.8)
        local pad = px(34)
        local head_h = px(100)
        local c = A.canvas{ w = w, h = H, tone = tone }
        local lw = max(2, px(4))
        c:label(m.plan and T("TBR year") or T("Book club picks"), px(36), w / 2, head_h / 2,
            { bold = true, anchor = "c", valign = "mid", max_w = w - 2 * px(120) })
        local xr = px(20)
        local xc, yc = w - pad - xr, head_h / 2
        c:polyline({ xc - xr, yc - xr, xc + xr, yc + xr }, lw, tone.fg)
        c:polyline({ xc - xr, yc + xr, xc + xr, yc - xr }, lw, tone.fg)
        c:region("close", xc - xr * 2.5, 0, xr * 5, head_h)
        c:rect(pad, head_h - 1, w - 2 * pad, max(1, px(2)), rule)
        -- ‹  March 2027  ›, and how many are chosen
        local month_h = px(130)
        local my = head_h + px(50)
        c:label(m.label, px(34), w / 2, my, { bold = true, anchor = "c", valign = "mid", max_w = w - 2 * px(200) })
        local n_on = 0
        for _ in pairs(m.chosen) do n_on = n_on + 1 end
        c:label(n_on > 0 and A.plural(n_on, "book chosen", "books chosen") or T("Tap a cover to choose it"),
            px(22), w / 2, my + px(44), { anchor = "c", valign = "mid", color = muted, max_w = w - 2 * px(200) })
        local bw, bh = px(110), px(66)
        for _, b in ipairs({ { "mprev", pad, -1 }, { "mnext", w - pad - bw, 1 } }) do
            c:frame(b[2], my - bh / 2 + px(10), bw, bh, bh / 2, max(2, px(3)), tone.fg, tone.bg)
            c:polyline({ b[2] + bw / 2 - b[3] * px(8), my + px(10) - px(16), b[2] + bw / 2 + b[3] * px(8), my + px(10),
                b[2] + bw / 2 - b[3] * px(8), my + px(10) + px(16) }, max(2, px(5)), tone.fg)
            c:region(b[1], b[2] - px(10), head_h, bw + px(20), month_h)
        end
        local top = head_h + month_h
        c:rect(pad, top - 1, w - 2 * pad, max(1, px(2)), rule)
        -- the foot: ‹ 1 of 3 ›, and Done
        local foot_h = px(130)
        local foot_y = H - foot_h
        local books = m.books
        if #books == 0 then
            c:label(m.empty, px(28), w / 2, (top + foot_y) / 2, { anchor = "c", valign = "mid", color = muted })
        end
        local cols = w > H and 6 or 4
        local gap = px(24)
        local cw = floor((w - 2 * pad - (cols - 1) * gap) / cols)
        local ch = floor(cw * 1.5)
        local cap = px(70)
        local rows = max(1, floor((foot_y - top - px(24) + gap) / (ch + cap + gap)))
        local per = rows * cols
        local pages = max(1, math.ceil(#books / per))
        page = A.clamp(page, 1, pages)
        self._pages = pages
        local gx0 = floor((w - (cols * cw + (cols - 1) * gap)) / 2)
        for k = 1, per do
            local idx = (page - 1) * per + k
            local b = books[idx]
            if not b then break end
            local col, row = (k - 1) % cols, floor((k - 1) / cols)
            local x = gx0 + col * (cw + gap)
            local y = top + px(24) + row * (ch + cap + gap)
            local on = m.chosen[b.fp]
            -- chosen: a thick frame round it (under the cover) and a tick in the corner
            if on then c:frame(x - px(9), y - px(9), cw + px(18), ch + px(18), px(10), max(3, px(6)), tone.fg, tone.fg) end
            c:cover(b.fp, x, y, cw, ch, { title = b.title, edge = tone.border or tone.bg })
            if on then
                local r = px(24)
                local tx, ty = x + cw - r - px(4), y + r + px(4)
                c:frame(tx - r, ty - r, 2 * r, 2 * r, r, max(2, px(3)), tone.bg, tone.fg)
                c:polyline({ tx - r * 0.45, ty, tx - r * 0.1, ty + r * 0.38, tx + r * 0.5, ty - r * 0.35 }, max(2, px(5)), tone.bg)
            end
            local t = c:textbox(b.title or "?", px(20), cw, 1, { bold = on, align = "center" })
            c:put(t, x + cw / 2 - t.w / 2, y + ch + px(8))
            -- planned for another month, or already read
            -- TBR year: the book's month under it (and Read); Book club: where else it's planned
            local note
            if m.plan then
                local bits = {}
                if m.month[b.fp] then bits[#bits + 1] = m.month[b.fp] end
                if b.finished then bits[#bits + 1] = T("Read") end
                note = #bits > 0 and table.concat(bits, " \xC2\xB7 ") or nil
            else
                note = (not on and m.where[b.fp]) and A.tr(T("In %1"), m.where[b.fp]) or nil
            end
            if note then
                c:label(note, px(19), x + cw / 2, y + ch + px(8) + t.h + px(4), { anchor = "c", color = muted, max_w = cw })
            end
            c:region("book:" .. idx, x - px(6), y - px(6), cw + px(12), ch + cap)
        end
        c:rect(pad, foot_y, w - 2 * pad, max(1, px(2)), rule)
        local fy = foot_y + foot_h / 2
        local done_w = px(220)
        c:frame(w - pad - done_w, fy - bh / 2, done_w, bh, bh / 2, max(2, px(3)), tone.fg, tone.fg)
        c:label(T("Done"), px(26), w - pad - done_w / 2, fy, { bold = true, anchor = "c", valign = "mid", color = tone.bg })
        c:region("close", w - pad - done_w, foot_y, done_w, foot_h)
        if pages > 1 then
            local pbw = px(100)
            for _, b in ipairs({ { "prev", pad, -1, page > 1 }, { "next", pad + pbw + px(170), 1, page < pages } }) do
                local col = b[4] and tone.fg or A.mix(tone.fg, tone.bg, 0.7)
                c:frame(b[2], fy - bh / 2, pbw, bh, bh / 2, max(1, px(2)), col, tone.bg)
                c:polyline({ b[2] + pbw / 2 - b[3] * px(8), fy - px(16), b[2] + pbw / 2 + b[3] * px(8), fy,
                    b[2] + pbw / 2 - b[3] * px(8), fy + px(16) }, max(2, px(5)), col)
                c:region(b[1], b[2] - px(6), foot_y, pbw + px(12), foot_h)
            end
            c:label(A.tr("%1 of %2", page, pages), px(24), pad + pbw + px(85), fy, { bold = true, anchor = "c", valign = "mid" })
        end
        return c
    end
    local function turn(self, step)
        local to = page + step
        if to < 1 or to > (self._pages or 1) then return end
        page = to
        self:refresh()
    end
    return sheet{
        full = true,
        draw = draw,
        on_swipe = function(self, dir)
            if dir == "west" then turn(self, 1) elseif dir == "east" then turn(self, -1) end
        end,
        on_tap = function(self, region)
            if region == "prev" then return turn(self, -1) end
            if region == "next" then return turn(self, 1) end
            if region == "mprev" or region == "mnext" then
                offset = offset + (region == "mprev" and -1 or 1)
                m = clubMonth(env, offset)
                return self:refresh()
            end
            local k = tonumber(region:match("^book:(%d+)$") or "")
            if k and m.books[k] then
                clubToggle(env, m, m.books[k])
                changed = true
                m = clubMonth(env, offset, m.books)
                return self:refresh()
            end
        end,
        on_close = function()
            -- the card drawn again with the new picks, then back where it came from
            local UIManager = require("ui/uimanager")
            UIManager:nextTick(function()
                if changed then reload(ctx) end
                back()
            end)
        end,
    }
end

local function clubPicks(ctx, env, back, start)
    local offset = tonumber(start) or 0
    local sheet = A.sheet and A.sheet()
    if sheet then return clubPicksSheet(ctx, env, back, offset, sheet) end
    -- (no card: a plain list)
    local function show()
        local m = clubMonth(env, offset)
        S.open(ctx, m.plan and T("TBR year") or T("Book club picks"), function(sub)
            m = clubMonth(env, offset)
            local rows = { {
                { text = "\xE2\x80\xB9", callback = function() offset = offset - 1; sub.close(); show() end },
                { text = m.label, enabled = false },
                { text = "\xE2\x80\xBA", callback = function() offset = offset + 1; sub.close(); show() end },
            } }
            for _, b in ipairs(m.books) do
                local note
                if m.plan then
                    note = (m.month[b.fp] and ("  \xC2\xB7  " .. m.month[b.fp]) or "") .. (b.finished and ("  \xC2\xB7  " .. T("Read")) or "")
                else
                    note = (not m.chosen[b.fp] and m.where[b.fp]) and ("  \xC2\xB7  " .. m.where[b.fp]) or ""
                end
                rows[#rows + 1] = { {
                    text = (m.chosen[b.fp] and CHECK or "") .. shorten(b.title, 40) .. note,
                    callback = function() clubToggle(env, m, b); sub.changed() end,
                } }
            end
            if #m.books == 0 then rows[#rows + 1] = S.header(m.empty) end
            rows[#rows + 1] = { { text = T("Back"), callback = function() sub.close(); back() end } }
            return rows
        end)
    end
    show()
end

A.clubPicks = function(ctx, env, back, start) return clubPicks(ctx, env, back or function() end, start) end

ROWS.bookclub = function(env, api, ctx)
    local _, when = P.bookclub.monthKey(0)
    return {
        S.header(T("Show")),
        S.radio(api, { { "month", T("This month") }, { "year", T("The whole year") } }, env.cfg("view", "month"),
            function(v) env.setcfg("view", v ~= "month" and v or nil) end),
        S.pick(ctx, api, T("Collection"), collectionOptions(), P.bookclub.collection(env),
            function(v) env.setcfg("coll", v) end),
        { { text = A.tr("%1's books", A.date("%B", when)) .. ELLIPSIS, callback = function()
            api.close()
            clubPicks(ctx, env, api.again)
        end } },
        S.input(api, T("Title"), env.cfg("title", (env.name and A.panels[env.name] and A.panels[env.name].title) or T("Book club")), function(v) env.setcfg("title", v) end,
            { hint = T("e.g. Book club"), empty_label = T("Book club") }),
        S.header(T("Look")),
        S.radio(api, { { "classic", T("Classic") }, { "garden", T("Garden") }, { "stream", T("Data stream") }, { "ledger", T("Ledger") } }, env.cfg("look", "classic"),
            function(v) env.setcfg("look", v ~= "classic" and v or nil) end),
    }
end

ROWS.tbr_year = function(env, api, ctx)
    local t = os.date("*t")
    local start = env.cfg("start", "this")
    return {
        S.pick(ctx, api, T("Collection"), collectionOptions(), P.tbr.collection(env), function(v) env.setcfg("coll", v) end),
        { { text = T("Choose the books for each month") .. ELLIPSIS, callback = function()
            api.close()
            -- from January of the year the card opens on, if that's next year
            clubPicks(ctx, env, api.again, start == "next" and (13 - t.month) or 0)
        end } },
        S.input(api, T("Title"), env.cfg("title", T("TBR year")), function(v) env.setcfg("title", v) end,
            { hint = T("e.g. 2027 TBR"), empty_label = T("TBR year") }),
        S.header(T("Opens on")),
        S.radio(api, { { "this", T("This year") }, { "next", T("Next year") } }, start,
            function(v)
                env.setcfg("start", v ~= "this" and v or nil)
                A.state[(env.name or "tbr_year") .. "_yoff"] = nil
            end),
    }
end

-- Year in review: the books taken out of it, tapped to put back
ROWS.recap = function(env, api, ctx)
    local rows = { S.header(T("Hidden from the recap")) }
    local hidden = D.recapHidden()
    local list = {}
    for key, title in pairs(hidden) do list[#list + 1] = { key = key, title = tostring(title) } end
    table.sort(list, function(a, b) return a.title:lower() < b.title:lower() end)
    for _, h in ipairs(list) do
        rows[#rows + 1] = { { text = A.tr(T("Show %1 again"), h.title), callback = function()
            local all = {}
            for k, v in pairs(D.recapHidden()) do all[k] = v end
            all[h.key] = nil
            A.set("recap_hidden", next(all) and all or nil)
            api.close()
            if api.again then api.again() end
        end } }
    end
    if #list == 0 then rows[#rows + 1] = S.header(T("None: tap a book on Every book finished or the shelf to hide it")) end
    return rows
end

ROWS.week_rings = function(env, api, ctx)
    return addAll({
        S.input(api, T("Pages a day"), A.get("activity_page_goal", 30), function(v) A.set("activity_page_goal", v) end,
            { number = true, min = 1, max = 2000, description = T("Shared with the Activity rings card.") }),
        S.input(api, T("Minutes a day"), D.dailyMinutesGoal(), function(v) D.setDailyMinutesGoal(v) end,
            { number = true, min = 1, max = A.host.GOALS.daily_max, description = A.host.GOALS.daily_note }),
    }, S.shapeRows(api, ctx))
end

ROWS.month_rings = ROWS.week_rings

ROWS.longest_year = function(env, api)
    return {
        S.header(T("Longest by")),
        S.radio(api, { { "time", T("Time read") }, { "days", T("Days taken") } }, env.cfg("by", "time"),
            function(v) env.setcfg("by", v) end),
        S.header(T("How many")),
        S.radio(api, { { 2, "2" }, { 3, "3" }, { 4, "4" }, { 5, "5" } }, tonumber(env.cfg("count", 3)) or 3,
            function(v) env.setcfg("count", v) end),
    }
end
ROWS.longest_month = ROWS.longest_year

ROWS.pages_goal = function(env, api, ctx)
    local period = env.cfg("period", "year")
    local target = A.pagesGoalTarget(env.cfg, period)
    return {
        S.pick(ctx, api, T("Collection"), collectionOptions(T("All books")), env.cfg("coll", ""),
            function(v) env.setcfg("coll", v ~= "" and v or nil) end),
        S.header(T("Goal for")),
        S.radio(api, { { "year", T("This year") }, { "month", T("This month") }, { "week", T("This week") } }, period,
            function(v) env.setcfg("period", v ~= "year" and v or nil) end),
        S.input(api, T("Pages to read"), target, function(v) env.setcfg("target_" .. period, v) end,
            { number = true, min = 10, max = 1000000, description = T("How many pages to read in that time.") }),
    }
end

ROWS.finish_speed = function(env, api)
    return {
        S.header(T("Books from")),
        S.radio(api, { { "year", T("This year") }, { "12m", T("Last 12 months") } }, env.cfg("period", "year"),
            function(v) env.setcfg("period", v ~= "year" and v or nil) end),
        S.header(T("Dot colours")),
        S.radio(api, { { "theme", T("Style colours") }, { "covers", T("Book covers") }, { "accent", T("One colour") } }, env.cfg("dots", "theme"),
            function(v) env.setcfg("dots", v ~= "theme" and v or nil) end),
    }
end

ROWS.decades = function(env, api, ctx)
    return {
        S.pick(ctx, api, T("Collection"), collectionOptions(T("All books")), env.cfg("coll", ""),
            function(v) env.setcfg("coll", v ~= "" and v or nil) end),
        S.header(T("Books counted")),
        S.radio(api, { { "library", T("Every book") }, { "finished", T("Finished books") } }, env.cfg("books", "library"),
            function(v) env.setcfg("books", v ~= "library" and v or nil) end),
        S.header(T("Dot colours")),
        S.radio(api, { { "theme", T("Style colours") }, { "covers", T("Book covers") }, { "accent", T("One colour") } }, env.cfg("dots", "theme"),
            function(v) env.setcfg("dots", v ~= "theme" and v or nil) end),
    }
end

ROWS.month_chart = function(env, api)
    return {
        S.header(T("Bars show")),
        S.radio(api, { { "pages", T("Pages read") }, { "time", T("Time read") } }, env.cfg("metric", "pages"),
            function(v) env.setcfg("metric", v) end),
    }
end

ROWS.year_chart = function(env, api)
    return {
        S.header(T("Pages counted")),
        S.radio(api, { { "read", T("Read that month") }, { "books", T("Of the books finished") } },
            env.cfg("pages", "read"), function(v) env.setcfg("pages", v) end),
    }
end

S.ROWS = ROWS

-- ─── shared rows ─────────────────────────────────────────────────────────────

local function toneOptions()
    local out = {}
    for _, t in ipairs(A.TONES) do out[#out + 1] = { t, A.toneLabel(t) } end
    return out
end

-- A grid of the accent colours to pick one from. `auto_label` adds a first
-- choice that clears the setting (the second accent's "matched" option).
local function accentPicker(ctx, title, key, current, auto_label, back)
    S.open(ctx, title, function(api)
        local rows = {}
        local function choose(id)
            return function()
                A.set(key, id)
                api.close()
                reloadAll(ctx)
                back()
            end
        end
        if auto_label then
            rows[#rows + 1] = { { text = ((A.get(key, nil) == nil) and CHECK or "") .. auto_label, callback = choose(nil) } }
        end
        local row = {}
        for _, id in ipairs(A.accentOrder()) do
            row[#row + 1] = { text = ((id == current) and CHECK or "") .. A.ACCENTS[id].label, callback = choose(id) }
            if #row == 3 then rows[#rows + 1] = row; row = {} end
        end
        if #row > 0 then rows[#rows + 1] = row end
        rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } }
        return rows
    end, true)
end

--- o.tools: opened from Tools > Reading Log, which also has the Dashboard's
--- margin (left out of the quicker long-press menus).
function S.look(ctx, back, o)
    o = o or {}
    local function again() S.look(ctx, back, o) end
    S.open(ctx, T("Styles and colours"), function(api)
        local colours, colour_on = A.colourOptions()
        local a1, a2 = A.accentIds()
        local matched = A.get("accent2", nil) == nil
        local styles, style_now = A.styleOptions(), A.styleNow()
        if style_now == "mixed" then styles[#styles + 1] = { "mixed", T("Mixed") } end
        local rows = {
            -- one row each, tapped to choose (like Font)
            S.pick(ctx, api, T("Style"), styles, style_now,
                function(v) if v ~= "mixed" then A.setStyle(v); reloadAll(ctx) end end),
            S.moreStylesRow(api, ctx),
            S.pick(ctx, api, T("Colours"), colours, colour_on, function(v) A.setColours(v); reloadAll(ctx) end),
            -- Two accent colours, used for labels, rings, bars and buttons.
            -- A card's own "Card colour" setting decides which of the two leads.
            -- (side by side on one row)
            { { text = T("Accent colour: ") .. shorten(A.ACCENTS[a1].label, 16), callback = function()
                api.close()
                accentPicker(ctx, T("Accent colour"), "accent", a1, nil, again)
              end },
              { text = T("Second accent: ") .. shorten(A.ACCENTS[a2].label .. (matched and T(" (matched)") or ""), 22), callback = function()
                api.close()
                accentPicker(ctx, T("Second accent"), "accent2", (not matched) and a2 or nil,
                    T("Matched to the first"), again)
              end } },
        }
        -- Black and white: the colour pickers offer shades of grey only
        rows[#rows + 1] = S.header(T("Screen"))
        rows[#rows + 1] = S.radio(api, { { "auto", T("Automatic") }, { "color", T("Colour") }, { "bw", T("Black and white") } },
            A.screenMode(), function(v) A.set("screen_mode", v ~= "auto" and v or nil) end)
        -- Night mode: the cards keep their colours, or turn over like the rest
        rows[#rows + 1] = S.pick(ctx, api, T("In night mode"), A.nightOptions(), A.nightNow(),
            function(v) A.setNight(v); reloadAll(ctx) end)
        -- The cards' font: the style's own serif (a style that has one, on
        -- any of its colours), your UI font, or any font on the reader
        rows[#rows + 1] = S.pick(ctx, api, T("Font"), A.fontOptions(), A.fontNow(),
            function(v) A.setFont(v); S.reloadAll(ctx) end)
        -- The space around the Dashboard's page
        if o.tools then
        rows[#rows + 1] = S.header(T("Dashboard margin"))
        rows[#rows + 1] = S.radio(api, { { "none", T("None") }, { "small", T("Small") }, { "medium", T("Medium") } },
            (A.DASH_MARGINS or {})[A.get("dash_margin", "small")] and A.get("dash_margin", "small") or "small",
            function(v) A.set("dash_margin", v ~= "small" and v or nil) end)
        end
        -- A style with its own page colour: paint it behind the Dashboard's
        -- cards, or leave the home screen's own background there
        if A.theme().page and A.THEMES[A.dayThemeId()].own then
            rows[#rows + 1] = S.header(T("Behind the Dashboard's cards"))
            rows[#rows + 1] = S.radio(api, { { "style", T("The style's colour") }, { "home", T("Your home screen's") } },
                A.get("style_page", "style"), function(v) A.set("style_page", v ~= "style" and v or nil) end)
        end
        -- Cards placed on their own on the home screen (not in the
        -- Dashboard): the app's own look, or the theme's frame. Only with a
        -- style that leaves the choice (the others always frame them).
        if not A.THEMES[A.dayThemeId()].own then
            rows[#rows + 1] = S.header(T("Cards on their own"))
            rows[#rows + 1] = S.radio(api, { { "native", A.host.KIND == "bookshelf" and T("Match Bookshelf") or T("Plain, like your home screen") }, { "framed", T("Framed, in the colours") } },
                A.standaloneNative() and "native" or "framed",
                function(v) A.set("standalone", v ~= "native" and v or nil) end)
        end
        if back then
            rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } }
        end
        return rows
    end, true)
end

-- What this device and this session look like from here: the facts needed to
-- tell why something looks or refreshes the way it does on a screen nobody
-- but the reader can see. Nothing is changed by opening it.
function S.diagnostics(ctx, back)
    local function yn(v) return v and T("on") or T("off") end
    local function safe(fn, fallback)
        local ok, v = pcall(fn)
        if ok and v ~= nil then return v end
        return fallback
    end
    S.open(ctx, A.NAME .. T(" diagnostics"), function(api)
        local Screen = A.screen()
        local Device = safe(function() return require("device") end, {})
        local ko = safe(function() return require("version"):getCurrentRevision() end, "?")
        local host_v = safe(function() return A.host.version() end, "?")
        local n = A.counts
        local lines = {
            A.NAME .. " " .. A.VERSION .. "  \xC2\xB7  " .. A.HOST .. " " .. tostring(host_v),
            "KOReader " .. tostring(ko),
            tostring(Device.model or "?") .. "  \xC2\xB7  " .. Screen:getWidth() .. "x" .. Screen:getHeight()
                .. T("  \xC2\xB7  colour ") .. yn(safe(function() return Screen:isColorEnabled() end, false)),
            T("Night mode ") .. yn(Screen.night_mode) .. T("  \xC2\xB7  page looks ") .. (A.pageLooksDark() and T("dark") or T("light")),
            T("Hardware dithering ") .. yn(Screen.hw_dithering) .. T("  \xC2\xB7  avoid flashes ")
                .. yn(safe(function() return G_reader_settings:isTrue("avoid_flashing_ui") end, false)),
            "Theme " .. A.themeId() .. "  \xC2\xB7  cards on their own: " .. (A.standaloneNative() and (A.HOST .. " look") or "framed"),
            "Settings file: " .. tostring(safe(function() return require("datastorage"):getSettingsDir() end, "?")) .. "/readinglog.lua",
            "Screen cleans " .. n.cleans .. "  \xC2\xB7  stray pixels stopped " .. n.clipped,
        }
        local rows = {}
        for _, l in ipairs(lines) do rows[#rows + 1] = S.header(l) end
        rows[#rows + 1] = { { text = T("Flash the screen clean now"), callback = function()
            api.close()
            A.cleanScreen()
        end } }
        if back then
            rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } }
        end
        return rows
    end)
end

-- What a tap on a card does: the card's own thing (open the book, list a
-- month's books, the reading calendar), the reading calendar or progress,
-- or any of Simple UI's Quick Actions (with Bookshelf: anything its action
-- chooser offers).
local BUILTIN_TAPS = {
    { id = "stats_calendar_view", label = T("Reading calendar") },
    { id = "reading_progress", label = T("Reading progress") },
}
S.BUILTIN_TAPS = BUILTIN_TAPS

function S.tapLabel(name)
    local e = A.tapAction(name)
    if not e then return T("the card's own") end
    return e.label or T("an action")
end

-- The current choice as one value: "own", a dispatcher name, or "qa:<id>".
function S.tapValue(name)
    local e = A.tapAction(name)
    if not e then return "own" end
    if type(e.qa) == "string" then return "qa:" .. e.qa end
    if type(e.action) == "table" then return (next(e.action)) or "own" end
    return "own"
end

function S.setTapValue(name, v, label)
    if v == "own" or v == nil then
        A.set(name .. "_tap_action", nil)
    elseif type(v) == "string" and v:sub(1, 3) == "qa:" then
        A.set(name .. "_tap_action", { label = label, qa = v:sub(4) })
    else
        A.set(name .. "_tap_action", { label = label, action = { [v] = true }, builtin = true })
    end
end

-- { { value, label } } for every choice.
function S.tapOptions(name)
    local def = P[name]
    local out = { { "own", A.tr("The card's own: %1", def and def.does or T("as it comes")) } }
    for _, b in ipairs(BUILTIN_TAPS) do out[#out + 1] = { b.id, b.label } end
    for _, qa in ipairs(A.host.quickActions()) do
        out[#out + 1] = { "qa:" .. qa.id, A.tr("Quick action: %1", qa.label), qa.label }
    end
    return out
end

-- With Bookshelf: the card's own job, the two built-in taps, or anything its
-- action chooser offers (the one its Action module and start menu use).
local function tapChooserBookshelf(ctx, name, back)
    local def = P[name]
    S.open(ctx, A.tr("%1: when tapped", def.title), function(api)
        local cur = A.tapAction(name)
        local cur_id = cur and type(cur.action) == "table" and next(cur.action) or nil
        local function done(entry)
            A.set(name .. "_tap_action", entry)
            api.close()
            if back then back() end
        end
        local rows = {}
        rows[#rows + 1] = { { text = (cur == nil and CHECK or "") .. A.tr("The card's own: %1", def.does or T("as it comes")),
            callback = function() done(nil) end } }
        local row = {}
        for _, b in ipairs(BUILTIN_TAPS) do
            local on = cur ~= nil and cur_id == b.id and cur.builtin
            row[#row + 1] = { text = (on and CHECK or "") .. b.label, callback = function()
                done({ label = b.label, action = { [b.id] = true }, builtin = true })
            end }
        end
        rows[#rows + 1] = row
        local extra = A.host.actionRows(function(fn) return function() api.close(); fn() end end, function(fields)
            fields.builtin = nil
            A.set(name .. "_tap_action", fields)
            if back then back() end
        end)
        if extra then
            rows[#rows + 1] = S.header((cur and not cur.builtin) and (CHECK .. T("Now: ") .. tostring(cur.label or T("an action")))
                or T("Or anything else:"))
            for _, r in ipairs(extra) do rows[#rows + 1] = r end
        end
        rows[#rows + 1] = S.header(T("Buttons on the card (Continue, Details, the tabs) keep their own job."))
        if back then
            rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } }
        end
        return rows
    end)
end

--- KOReader's own list of actions (the one gestures use), in a menu of its
--- own: for home screens without an action chooser of their own (ZenOS,
--- Simple UI). on_done(entry) is called when the menu closes: { label,
--- action } for the action(s) picked, false for Nothing, nil if unchanged.
function S.pickKOAction(current, on_done)
    local okd, Dispatcher = pcall(require, "dispatcher")
    local okt, TouchMenu = pcall(require, "ui/widget/touchmenu")
    if not (okd and okt and Dispatcher and Dispatcher.addSubMenu) then return false end
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Screen = require("device").screen
    local UIManager = require("ui/uimanager")
    local copy
    if type(current) == "table" then
        copy = {}
        for k, v in pairs(current) do copy[k] = v end
    end
    local holder, caller = { action = copy }, {}
    local items = { icon = "appbar.settings" }
    local ok = pcall(Dispatcher.addSubMenu, Dispatcher, caller, items, holder, "action")
    if not ok then return false end
    local container = CenterContainer:new{ covers_header = true, ignore = "height", dimen = Screen:getSize() }
    local menu = TouchMenu:new{ width = Screen:getWidth(), tab_item_table = { items }, show_parent = container }
    menu.close_callback = function()
        UIManager:close(container)
        if not caller.updated then return on_done(nil) end
        local a = holder.action
        local okc, n = pcall(Dispatcher._itemsCount, Dispatcher, a or {})
        if type(a) == "table" and okc and (n or 0) > 0 then
            local okl, label = pcall(Dispatcher.menuTextFunc, Dispatcher, a)
            return on_done({ label = (okl and label and label ~= "") and label or T("an action"), action = a })
        end
        return on_done(false)
    end
    container[1] = menu
    UIManager:show(container)
    return true
end

-- A tap action picked from KOReader's list (not one of the built-in two,
-- not a Quick Action)?
local function customKO(name)
    local e = A.tapAction(name)
    return e and type(e.action) == "table" and not e.builtin and not e.qa and e or nil
end
S.customKO = customKO

function S.tapChooser(ctx, name, back)
    if A.host.actionRows then return tapChooserBookshelf(ctx, name, back) end
    local def = P[name]
    S.open(ctx, A.tr("%1: when tapped", def.title), function(api)
        local cur = S.tapValue(name)
        local rows = {}
        for _, opt in ipairs(S.tapOptions(name)) do
            rows[#rows + 1] = { { text = ((opt[1] == cur) and CHECK or "") .. shorten(opt[2], 44), callback = function()
                S.setTapValue(name, opt[1], opt[3] or opt[2])
                api.close()
                if back then back() end
            end } }
        end
        -- anything KOReader can do, from the same list as gestures
        local ko = customKO(name)
        rows[#rows + 1] = { { text = (ko and (CHECK .. shorten(ko.label or T("an action"), 40)) or T("Any KOReader action")) .. ELLIPSIS,
            callback = function()
                api.close()
                local shown = S.pickKOAction(ko and ko.action, function(entry)
                    if entry then A.set(name .. "_tap_action", entry)
                    elseif entry == false then A.set(name .. "_tap_action", nil) end
                    S.tapChooser(ctx, name, back)
                end)
                if not shown then S.tapChooser(ctx, name, back) end
            end } }
        rows[#rows + 1] = S.header(T("Buttons on the card (Continue, Details, the tabs) keep their own job."))
        if back then
            rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } }
        end
        return rows
    end)
end

-- The settings dialog for one card. env_fn() builds a fresh env each time the
-- dialog is shown (tone and slot can change while it is open). `back`
-- (optional) returns to a parent dialog.
function S.card(name, ctx, env_fn, back)
    local def = P[name]
    local function show()
        S.open(ctx, def.title, function(api)
            local env = env_fn()
            local own = S.orderRows(ROWS[name] and ROWS[name](env, api, ctx) or {})
            local rows = {}
            if def.slots and not env.nested and ctx and ctx.config then
                rows[#rows + 1] = S.header(T("This card shows"))
                local row = {}
                for i = 1, 3 do
                    local active = env.slot == i
                    row[#row + 1] = {
                        text = (active and CHECK or "") .. A.tr("Set %1", i),
                        callback = function()
                            if active then return end
                            api.close()
                            ctx.config:set("alm_slot", i)
                            -- Bookshelf redraws the card when the entry is saved
                            if A.host.KIND == "bookshelf" then D.invalidate() else reload(ctx) end
                            show()
                        end,
                    }
                end
                rows[#rows + 1] = row
            end
            -- what it shows, its look and what a tap on part of it does
            for _, r in ipairs(own) do rows[#rows + 1] = r end
            if name ~= "dashboard" then
                rows[#rows + 1] = { { text = T("When tapped: ") .. S.tapLabel(name) .. ELLIPSIS, callback = function()
                    api.close()
                    S.tapChooser(ctx, name, show)
                end } }
            end
            -- its colour (Plain, Tinted, accents swapped) and every card's
            -- style, side by side on one row
            local tones = toneOptions()
            local tone_label = tones[1][2]
            for _, t in ipairs(tones) do if t[1] == env.tone.name then tone_label = t[2] end end
            rows[#rows + 1] = {
                { text = T("Card colour") .. ": " .. shorten(tone_label, 22) .. ELLIPSIS, callback = function()
                    api.close()
                    S.open(ctx, T("Card colour"), function(sub)
                        local list = {}
                        local now = env_fn().tone.name
                        for _, t in ipairs(tones) do
                            list[#list + 1] = { { text = ((t[1] == now) and CHECK or "") .. t[2], callback = function()
                                A.set(name .. "_tone", t[1])
                                sub.close()
                                reload(ctx)
                                show()
                            end } }
                        end
                        list[#list + 1] = { { text = T("Back"), callback = function() sub.close(); show() end } }
                        return list
                    end)
                end },
                { text = T("Styles and colours") .. ELLIPSIS, callback = function()
                    api.close()
                    S.look(ctx, show)
                end },
            }
            if back then
                rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } }
            end
            return rows
        end)
    end
    show()
end

-- ─── Your books ──────────────────────────────────────────────────────────────
-- Tools > Reading Log > Your books: every book (the statistics, deleted ones
-- too, the reading history, and books added by hand), A to Z or most recent
-- first, all years or one; a book's page: its start and finish dates, hidden
-- from your stats or from the recap, its statistics deleted. And a book
-- added by hand.

local function ymdShown(v)
    local y, m, d = A.parseYmd(v)
    return y and (d .. " " .. A.date("%b", os.time{ year = y, month = m, day = d, hour = 12 }) .. " " .. y) or nil
end

-- the dates of a book: by hand for an added one, else Your books' dates
local function datesOf(b)
    if b.added then
        for _, e in ipairs(D.addedBooks()) do
            if e.id == b.added then return { start = e.start, finish = e.finish }, e end
        end
        return {}, nil
    end
    return D.bookDates(b.dates_key), nil
end
local function setDates(b, start, finish)
    if b.added then
        local _, e = datesOf(b)
        if e then
            local copy = {}
            for k, v in pairs(e) do copy[k] = v end
            copy.start, copy.finish = start, finish
            D.saveAddedBook(copy)
        end
    else
        D.setBookDates(b.dates_key, start, finish, b)
    end
    D.booksChanged()
end

local function confirm(text, ok_text, fn)
    local UIManager = require("ui/uimanager")
    UIManager:show(require("ui/widget/confirmbox"):new{ text = text, ok_text = ok_text, ok_callback = fn, modal = true })
end

-- ─── Logging reading done elsewhere ──────────────────────────────────────
-- "1:30", "90" or "90m" (minutes), "1h 30" or "2h": seconds, or nil.
local function parseDuration(v)
    v = tostring(v or ""):lower():gsub("%s+", "")
    if v == "" then return 0 end
    local h, m = v:match("^(%d+):(%d%d?)$")
    if h then return (tonumber(h) * 60 + tonumber(m)) * 60 end
    h, m = v:match("^(%d+)h(%d*)m?$")
    if h then return (tonumber(h) * 60 + (tonumber(m) or 0)) * 60 end
    m = v:match("^(%d+)m?i?n?$")
    if m then return tonumber(m) * 60 end
    return nil
end
local function durationText(secs)
    secs = math.floor(tonumber(secs) or 0)
    local h, m = math.floor(secs / 3600), math.floor(secs % 3600 / 60)
    if h > 0 then return string.format("%d:%02d", h, m) end
    return tostring(m)
end
-- "2026-12-23" (a real day), or nil
local function parseDay(v)
    local y, m, d = tostring(v or ""):match("^%s*(%d%d%d%d)%-(%d%d?)%-(%d%d?)%s*$")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    local t = os.time{ year = y, month = m, day = d, hour = 12 }
    local back = os.date("*t", t)
    if back.year ~= y or back.month ~= m or back.day ~= d then return nil end
    return string.format("%04d-%02d-%02d", y, m, d)
end
S.parseDuration, S.parseDay = parseDuration, parseDay

--- One sitting's form: the day, the time read, the pages read and (if you
--- like) the page you reached. bk: the book ({ fp | added, title, author,
--- pages }); e: the session to change (nil: a new one); done: after saving
--- or deleting.
local function plainSessionForm(ctx, bk, e, done)
    local UIManager = require("ui/uimanager")
    local MultiInputDialog = require("ui/widget/multiinputdialog")
    local InfoMessage = require("ui/widget/infomessage")
    local dlg
    local function finish(msg)
        UIManager:close(dlg)
        D.booksChanged()
        if msg then UIManager:show(InfoMessage:new{ text = msg, timeout = 2 }) end
        if done then done() end
    end
    local buttons = { { text = T("Cancel"), id = "close", callback = function() UIManager:close(dlg); if done then done() end end } }
    if e then
        buttons[#buttons + 1] = { text = T("Delete"), callback = function()
            confirm(T("Delete this session?"), T("Delete"), function()
                D.removeSession(e.id)
                finish(T("Session deleted"))
            end)
        end }
    end
    buttons[#buttons + 1] = { text = T("Save"), is_enter_default = true, callback = function()
        local f = dlg:getFields()
        local day = parseDay(f[1])
        local secs = parseDuration(f[2])
        local pages = tonumber((tostring(f[3] or ""):gsub("%s", ""))) or ((tostring(f[3] or ""):match("^%s*$")) and 0) or nil
        local upto = tostring(f[4] or ""):match("^%s*$") and nil or tonumber((tostring(f[4]):gsub("%s", "")))
        local bad
        if not day then bad = T("The day as year-month-day, like 2026-12-23.")
        elseif day > os.date("%Y-%m-%d") then bad = T("That day hasn't come yet.")
        elseif not secs then bad = T("The time read in minutes (45), or hours and minutes (1:30).")
        elseif not pages or pages < 0 then bad = T("The pages read, as a number.")
        elseif upto ~= nil and upto < 1 then bad = T("The page you reached, as a number.")
        elseif secs <= 0 and pages <= 0 then bad = T("Put in the time read, the pages read, or both.") end
        if bad then
            UIManager:show(InfoMessage:new{ text = bad, timeout = 3 })
            return
        end
        -- (the page reached alone: the pages read since the last session)
        if pages == 0 and upto then
            local before = 0
            for _, x in ipairs(D.sessionsOf(bk)) do
                if (not e or x.id ~= e.id) and x.upto and (x.day or "") <= day then before = math.max(before, tonumber(x.upto) or 0) end
            end
            pages = math.max(1, upto - before)
        end
        D.saveSession({
            id = e and e.id or (tostring(os.time()) .. tostring(math.random(100, 999))),
            book = { fp = bk.fp, added = bk.added, title = bk.title, author = bk.author, pages = tonumber(bk.pages) },
            day = day, at = (e and e.at) or (day == os.date("%Y-%m-%d") and os.date("%H:%M") or "20:00"),
            secs = secs, pages = pages, upto = upto,
        })
        finish(e and T("Session saved") or T("Reading logged"))
    end }
    dlg = MultiInputDialog:new{
        title = (e and T("Change a session") or T("Log a session")) .. ": " .. shorten(bk.title or "?", 30),
        fields = {
            { description = T("Day (year-month-day)"), text = e and e.day or os.date("%Y-%m-%d"), hint = "2026-12-23" },
            { description = T("Time read (minutes, or hours:minutes)"), text = e and durationText(e.secs) or "", hint = "45  " .. T("or") .. "  1:30", input_type = "string" },
            { description = T("Pages read"), text = e and tostring(e.pages or "") or "", hint = T("Pages"), input_type = "number" },
            { description = T("Page you reached (optional)"), text = e and e.upto and tostring(e.upto) or "", hint = T("Page"), input_type = "number" },
        },
        buttons = { buttons },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

-- A session saved from the form's figures: f = { day, secs, pages, upto }.
-- Returns nil, or what's wrong.
local function saveSessionFrom(bk, e, f, o)
    local day, secs, pages, upto = f.day, f.secs or 0, f.pages or 0, f.upto
    if not parseDay(day) then return T("The day as year-month-day, like 2026-12-23.") end
    if day > os.date("%Y-%m-%d") then return T("That day hasn't come yet.") end
    if secs <= 0 and pages <= 0 and not upto then return T("Put in the time read, the pages read, or both.") end
    -- (the page reached alone: the pages read since the last session)
    if pages <= 0 and upto then
        local before = 0
        for _, x in ipairs(D.sessionsOf(bk)) do
            if (not e or x.id ~= e.id) and x.upto and (x.day or "") <= day then before = math.max(before, tonumber(x.upto) or 0) end
        end
        pages = math.max(1, upto - before)
    end
    ;((o and o.hold) or D.saveSession)({
        id = e and e.id or (tostring(os.time()) .. tostring(math.random(100, 999))),
        book = { fp = bk.fp, added = bk.added, title = bk.title, author = bk.author, pages = tonumber(bk.pages) },
        day = day, at = f.at or (e and e.at) or (day == os.date("%Y-%m-%d") and os.date("%H:%M") or "20:00"),
        secs = secs, pages = pages, upto = upto,
    })
    return nil
end
S.saveSessionFrom = saveSessionFrom

--- One sitting's form, as a card like a day of the cover calendar: the
--- book, the day (‹ › or a date picker), the time read (− + and quick
--- choices, or a picker), the pages read (− +, or typed) and the page you
--- reached. bk: the book ({ fp | added, title, author, pages }); e: the
--- session to change (nil: a new one); done: after saving or deleting.
function S.sessionForm(ctx, bk, e, done, o)
    o = o or {}
    local sheet = A.sheet and A.sheet()
    if not sheet then return plainSessionForm(ctx, bk, e, done) end
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    local floor, max, min = math.floor, math.max, math.min
    local f = { day = e and e.day or o.day or os.date("%Y-%m-%d"), secs = e and tonumber(e.secs) or 0,
        pages = e and tonumber(e.pages) or 0, upto = e and tonumber(e.upto) or nil,
        at = e and e.at or nil }
    local CHIPS = { 15, 30, 45, 60, 90, 120 }
    local tone = A.tone("ink")
    local function timeText(secs)
        local h, m = floor(secs / 3600), floor(secs % 3600 / 60)
        if secs <= 0 then return "0 m" end
        if h > 0 then return m > 0 and A.tr(T("%1 h %2 m"), h, m) or (h .. " h") end
        return A.tr(T("%1 m"), m)
    end
    local function chipText(m) return m < 60 and (m .. " m") or (m % 60 == 0 and (floor(m / 60) .. " h") or (floor(m / 60) .. " h " .. (m % 60))) end
    local function dayText(day)
        local y, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
        local t = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }
        local today = os.date("%Y-%m-%d")
        local yest = os.date("%Y-%m-%d", os.time() - 86400)
        local name = A.date("%a", t) .. " " .. tonumber(d) .. " " .. A.date("%b", t)
        if day == today then return T("Today") .. "  \xC2\xB7  " .. name end
        if day == yest then return T("Yesterday") .. "  \xC2\xB7  " .. name end
        if y ~= os.date("%Y") then name = name .. " " .. y end
        return name
    end
    local function shiftDay(day, n)
        local y, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
        return os.date("%Y-%m-%d", os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d) + n, hour = 12 })
    end
    local function chevron(c, cx, cy, r, dir, lw, col)
        c:polyline({ cx - dir * r * 0.5, cy - r, cx + dir * r * 0.5, cy, cx - dir * r * 0.5, cy + r }, lw, col)
    end
    local function draw(self, w)
        local s = w / 900
        local function px(v) return max(1, floor(v * s + 0.5)) end
        local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
        local rule = A.mix(tone.fg, tone.bg, 0.8)
        local fill = A.mix(tone.bg, tone.fg, tone.dark and 0.14 or 0.07)
        local accent = tone.accent or tone.fg
        local pad = px(34)
        local head_h, book_h, sec_h, chips_h, act_h = px(96), px(170), px(162), px(84), px(120)
        local h = head_h + book_h + sec_h * 3 + chips_h + sec_h * 2 + act_h + px(10)
        local c = A.canvas{ w = w, h = h, tone = tone, radius = px(28), border_w = max(2, px(3)) }
        local lw = max(2, px(4))
        -- the heading, and the X
        c:label(e and T("Change a session") or T("Log a session"), px(34), w / 2, head_h / 2,
            { bold = true, anchor = "c", valign = "mid", max_w = w - 2 * px(110) })
        local xr = px(20)
        local xc, yc = w - pad - xr, head_h / 2
        c:polyline({ xc - xr, yc - xr, xc + xr, yc + xr }, lw, tone.fg)
        c:polyline({ xc - xr, yc + xr, xc + xr, yc - xr }, lw, tone.fg)
        c:region("close", xc - xr * 2.5, 0, xr * 5, head_h)
        c:rect(pad, head_h - 1, w - 2 * pad, max(1, px(2)), rule)
        -- the book
        local y = head_h
        local cov_h = book_h - px(40)
        local cov_w = floor(cov_h * 2 / 3)
        c:cover(bk.fp or (bk.added and ("added:" .. tostring(bk.added))), pad, y + px(20), cov_w, cov_h, { title = bk.title, edge = tone.border or tone.bg })
        local tx = pad + cov_w + px(24)
        local t_title = c:textbox(bk.title or "?", px(32), w - pad - tx, 2, { bold = true })
        local t_auth = bk.author and bk.author ~= "" and c:text(bk.author, px(24), { color = muted, max_w = w - pad - tx }) or nil
        local bh_txt = t_title.h + (t_auth and (px(6) + t_auth.h) or 0)
        local by = y + floor((book_h - bh_txt) / 2)
        c:put(t_title, tx, by)
        if t_auth then c:put(t_auth, tx, by + t_title.h + px(6)) end
        y = y + book_h
        -- a section: its name, then its controls
        local function section(name)
            c:rect(pad, y, w - 2 * pad, max(1, px(2)), rule)
            c:label(name, px(22), pad, y + px(16), { bold = true, caps = true, color = muted })
            return y + px(16) + px(44)
        end
        -- a round − / + / ‹ / › button
        local function roundBtn(id, cx, cy, kind, on)
            local r = px(36)
            local col = on == false and A.mix(tone.fg, tone.bg, 0.7) or tone.fg
            c:frame(cx - r, cy - r, 2 * r, 2 * r, r, max(2, px(3)), col, tone.bg)
            local a = px(14)
            if kind == "minus" or kind == "plus" then
                c:rect(cx - a, cy - max(1, px(2)), 2 * a, max(3, px(4)), col)
                if kind == "plus" then c:rect(cx - max(1, px(2)), cy - a, max(3, px(4)), 2 * a, col) end
            else
                chevron(c, cx, cy, px(13), kind == "prev" and -1 or 1, max(2, px(4)), col)
            end
            if on ~= false then c:region(id, cx - r - px(14), cy - r - px(10), 2 * r + px(28), 2 * r + px(20)) end
        end
        -- a value in the middle, tapped to type or pick it
        local function value(id, text, cy, faint)
            local x0, x1 = pad + px(110), w - pad - px(110)
            c:rrect(x0, cy - px(36), x1 - x0, px(72), px(36), fill)
            c:label(text, px(34), (x0 + x1) / 2, cy, { bold = not faint, anchor = "c", valign = "mid",
                color = faint and muted or tone.fg, max_w = x1 - x0 - px(30) })
            c:region(id, x0, cy - px(36), x1 - x0, px(72))
        end
        -- the day
        local cy = section(T("Day")) + px(36)
        roundBtn("day_prev", pad + px(36), cy, "prev")
        value("day_pick", dayText(f.day), cy)
        roundBtn("day_next", w - pad - px(36), cy, "next", f.day < os.date("%Y-%m-%d"))
        y = y + sec_h
        -- when you started (and so when you stopped)
        cy = section(T("Started at")) + px(36)
        roundBtn("at_minus", pad + px(36), cy, "minus")
        local at_text
        if f.at then
            local hh, mi = f.at:match("^(%d+):(%d+)$")
            local t0 = tonumber(hh) * 60 + tonumber(mi)
            local t1 = (t0 + floor(f.secs / 60)) % (24 * 60)
            at_text = f.at .. (f.secs > 0 and string.format("  \xE2\x86\x92  %02d:%02d", floor(t1 / 60), t1 % 60) or "")
        end
        value("at_pick", at_text or T("Not set"), cy, not f.at)
        roundBtn("at_plus", w - pad - px(36), cy, "plus")
        y = y + sec_h
        -- the time read, and the quick choices
        cy = section(T("Time read")) + px(36)
        roundBtn("time_minus", pad + px(36), cy, "minus", f.secs > 0)
        value("time_pick", timeText(f.secs), cy, f.secs <= 0)
        roundBtn("time_plus", w - pad - px(36), cy, "plus")
        y = y + sec_h
        local gap = px(12)
        local cw = (w - 2 * pad - (#CHIPS - 1) * gap) / #CHIPS
        local ch = px(58)
        for k, m in ipairs(CHIPS) do
            local x = floor(pad + (k - 1) * (cw + gap))
            local on = f.secs == m * 60
            c:frame(x, y + px(4), floor(cw), ch, ch / 2, max(2, px(3)), on and accent or tone.fg, on and accent or tone.bg)
            c:label(chipText(m), px(22), x + cw / 2, y + px(4) + ch / 2,
                { bold = true, anchor = "c", valign = "mid", color = on and tone.bg or tone.fg, max_w = cw - px(10) })
            c:region("chip:" .. m, x, y, floor(cw), ch + px(10))
        end
        y = y + chips_h
        -- the pages read
        cy = section(T("Pages read")) + px(36)
        roundBtn("pages_minus", pad + px(36), cy, "minus", f.pages > 0)
        value("pages_pick", f.pages > 0 and A.thousands(f.pages) or "0", cy, f.pages <= 0)
        roundBtn("pages_plus", w - pad - px(36), cy, "plus")
        y = y + sec_h
        -- the page reached
        cy = section(T("Page you reached (optional)")) + px(36)
        value("upto_pick", f.upto and A.tr(T("Page %1"), A.thousands(f.upto)) or T("Not set"), cy, not f.upto)
        if f.upto then
            local cx = w - pad - px(36)
            c:frame(cx - px(36), cy - px(36), px(72), px(72), px(36), max(2, px(3)), tone.fg, tone.bg)
            local a = px(12)
            c:polyline({ cx - a, cy - a, cx + a, cy + a }, max(2, px(4)), tone.fg)
            c:polyline({ cx - a, cy + a, cx + a, cy - a }, max(2, px(4)), tone.fg)
            c:region("upto_clear", cx - px(50), cy - px(46), px(100), px(92))
        end
        y = y + sec_h
        -- Cancel, Delete, Save
        c:rect(pad, y, w - 2 * pad, max(1, px(2)), rule)
        local acts = { { "cancel", T("Cancel") } }
        if e then acts[#acts + 1] = { "delete", T("Delete"), danger = true } end
        acts[#acts + 1] = { "save", T("Save"), main = true }
        local agap = px(16)
        local bw = (w - 2 * pad - (#acts - 1) * agap) / #acts
        local bh = px(72)
        for k, a in ipairs(acts) do
            local bx = floor(pad + (k - 1) * (bw + agap))
            local byy = y + floor((act_h - bh) / 2)
            local col = a.danger and accent or tone.fg
            c:frame(bx, byy, floor(bw), bh, bh / 2, max(2, px(3)), a.main and tone.fg or col, a.main and tone.fg or tone.bg)
            c:label(a[2], px(26), bx + bw / 2, byy + bh / 2, { bold = true, anchor = "c", valign = "mid",
                color = a.main and tone.bg or col, max_w = bw - px(24) })
            c:region(a[1], bx, byy, floor(bw), bh)
        end
        return c
    end
    local view
    local function numberInput(title, current, on_ok, hint)
        local InputDialog = require("ui/widget/inputdialog")
        local dlg
        dlg = InputDialog:new{
            title = title, input = current and tostring(current) or "", input_hint = hint,
            input_type = "number", modal = true,
            buttons = { {
                { text = T("Cancel"), id = "close", callback = function() UIManager:close(dlg) end },
                { text = T("Set"), is_enter_default = true, callback = function()
                    local v = tonumber((tostring(dlg:getInputText() or ""):gsub("%s", "")))
                    UIManager:close(dlg)
                    if v then on_ok(math.floor(v)) end
                    view:refresh()
                end },
            } },
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end
    local function picker(o)
        local ok, DateTimeWidget = pcall(require, "ui/widget/datetimewidget")
        if not ok then return false end
        o.modal = true
        UIManager:show(DateTimeWidget:new(o))
        return true
    end
    view = sheet{
        w_share = 0.86, h_share = 0.62,
        draw = draw,
        on_tap = function(self, region)
            local m = region:match("^chip:(%d+)$")
            if m then f.secs = tonumber(m) * 60
            elseif region == "day_prev" then f.day = shiftDay(f.day, -1)
            elseif region == "day_next" then
                local nx = shiftDay(f.day, 1)
                if nx <= os.date("%Y-%m-%d") then f.day = nx end
            elseif region == "day_pick" then
                local y, mo, d = f.day:match("^(%d+)-(%d+)-(%d+)$")
                picker{ year = tonumber(y), month = tonumber(mo), day = tonumber(d),
                    ok_text = T("Set"), title_text = T("Day"),
                    callback = function(t)
                        local day = string.format("%04d-%02d-%02d", t.year, t.month, t.day)
                        if parseDay(day) and day <= os.date("%Y-%m-%d") then f.day = day end
                        view:refresh()
                    end }
                return
            elseif region == "at_minus" or region == "at_plus" then
                local hh, mi = (f.at or os.date("%H:%M")):match("^(%d+):(%d+)$")
                local t = (tonumber(hh) * 60 + tonumber(mi) + (region == "at_plus" and 5 or -5)) % (24 * 60)
                f.at = string.format("%02d:%02d", floor(t / 60), t % 60)
            elseif region == "at_pick" then
                local hh, mi = (f.at or os.date("%H:%M")):match("^(%d+):(%d+)$")
                if not picker{ hour = tonumber(hh), min = tonumber(mi), ok_text = T("Set"), title_text = T("Started at"),
                    callback = function(t) f.at = string.format("%02d:%02d", t.hour or 0, t.min or 0); view:refresh() end } then
                    numberInput(T("Started at (hour)"), tonumber(hh), function(v) f.at = string.format("%02d:%s", v % 24, mi) end)
                end
                return
            elseif region == "time_minus" then f.secs = max(0, f.secs - 5 * 60)
            elseif region == "time_plus" then f.secs = f.secs + 5 * 60
            elseif region == "time_pick" then
                local hh, mm = floor(f.secs / 3600), floor(f.secs % 3600 / 60)
                if not picker{ hour = hh, min = mm, ok_text = T("Set"), title_text = T("Time read"),
                    callback = function(t) f.secs = ((t.hour or 0) * 60 + (t.min or 0)) * 60; view:refresh() end } then
                    numberInput(T("Time read (minutes)"), floor(f.secs / 60), function(v) f.secs = v * 60 end)
                end
                return
            elseif region == "pages_minus" then f.pages = max(0, f.pages - 5)
            elseif region == "pages_plus" then f.pages = f.pages + 5
            elseif region == "pages_pick" then
                return numberInput(T("Pages read"), f.pages > 0 and f.pages or nil, function(v) f.pages = max(0, v) end, T("Pages"))
            elseif region == "upto_pick" then
                return numberInput(T("Page you reached"), f.upto, function(v) f.upto = v >= 1 and v or nil end, T("Page"))
            elseif region == "upto_clear" then f.upto = nil
            elseif region == "cancel" then
                self:close()
                if done then done() end
                return
            elseif region == "delete" then
                confirm(T("Delete this session?"), T("Delete"), function()
                    if o.drop then o.drop(e) else D.removeSession(e.id); D.booksChanged() end
                    self:close()
                    UIManager:show(InfoMessage:new{ text = T("Session deleted"), timeout = 2 })
                    if done then done() end
                end)
                return
            elseif region == "save" and not o._checked then
                -- another session at the same time: say so first
                local ov = S.overlapsOf(f, e, o.replaces)
                if ov then
                    local hit = S.overlapOf(f, e, o.replaces)
                    local text
                    if #ov.list == 1 then
                        text = A.tr(T("This overlaps your %1 session (%2) by %3 minutes. Both count, so those minutes are counted twice."),
                            os.date("%H:%M", hit.start), hit.title or "?", hit.minutes)
                    else
                        local times = {}
                        for _, x in ipairs(ov.list) do times[#times + 1] = os.date("%H:%M", x.start) end
                        text = A.tr(T("This overlaps %1 other sessions (%2). They all count, so the minutes they share are counted more than once."),
                            #ov.list, table.concat(times, ", "))
                    end
                    -- the same book, and not a book's form still being filled in: they can go together
                    local can = not (o.hold and not o.replaces)
                    for _, x in ipairs(ov.list) do if not S._ofBook(x, bk) then can = false end end
                    local ButtonDialog = require("ui/widget/buttondialog")
                    local bd
                    local rows = {}
                    if can then
                        rows[#rows + 1] = { { text = A.tr(T("Combine into one (%1 to %2)"), os.date("%H:%M", ov.from), os.date("%H:%M", ov.to)),
                            callback = function()
                                UIManager:close(bd)
                                local made
                                local bad = saveSessionFrom(bk, e, f, { hold = function(x) made = x end })
                                if bad then return UIManager:show(InfoMessage:new{ text = bad, timeout = 3 }) end
                                S.combine(made, ov.list, e)
                                if o.hold then o.hold(made) else D.saveSession(made) end
                                self:close()
                                D.booksChanged()
                                UIManager:show(InfoMessage:new{ text = A.tr(T("Combined into one session: %1"),
                                    (made.secs >= 3600 and A.tr(T("%1 h %2 m"), math.floor(made.secs / 3600), math.floor(made.secs % 3600 / 60))
                                        or A.tr(T("%1 m"), math.floor(made.secs / 60)))), timeout = 2 })
                                if done then done() end
                            end } }
                    end
                    rows[#rows + 1] = { { text = T("Save anyway"), callback = function()
                        UIManager:close(bd)
                        o._checked = true
                        self.on_tap(self, "save")
                        o._checked = nil
                    end } }
                    rows[#rows + 1] = { { text = T("Go back"), callback = function() UIManager:close(bd) end } }
                    bd = ButtonDialog:new{ title = text, title_align = "center", modal = true, buttons = rows }
                    UIManager:show(bd)
                    return
                end
                o._checked = true
                self.on_tap(self, "save")
                o._checked = nil
                return
            elseif region == "save" then
                local bad = saveSessionFrom(bk, e, f, o)
                if bad then
                    UIManager:show(InfoMessage:new{ text = bad, timeout = 3 })
                    return
                end
                self:close()
                if not o.hold then
                    D.booksChanged()
                    UIManager:show(InfoMessage:new{ text = e and T("Session saved") or T("Reading logged"), timeout = 2 })
                end
                if done then done() end
                return
            end
            self:refresh()
        end,
    }
    view.form = f
    return view
end

--- Every session a form's day, start and length overlap, and the ones
--- those overlap in turn (not itself, nor the sitting it replaces):
--- { list, from, to } (from..to: all of them together), or nil.
function S.overlapsOf(f, e, replaces)
    if not (f.day and f.at and (f.secs or 0) > 0) then return nil end
    local y, m, d = A.parseYmd(f.day)
    local hh, mi = f.at:match("^(%d+):(%d+)$")
    if not (y and hh) then return nil end
    local lo = os.time{ year = y, month = m, day = d, hour = tonumber(hh), min = tonumber(mi), sec = 0 }
    local hi = lo + f.secs
    local all = {}
    for _, x in ipairs(D.pastSessions()) do
        local same = (e and x.logged and x.logged.id == e.id)
            or (replaces and not x.logged and x.start == replaces.start and x.md5 == replaces.md5)
        if not same then all[#all + 1] = x end
    end
    local hits, taken = {}, {}
    local grew = true
    while grew do
        grew = false
        for k, x in ipairs(all) do
            if not taken[k] and math.min(hi, x.start + x.secs) - math.max(lo, x.start) >= 60 then
                taken[k] = true
                hits[#hits + 1] = x
                lo, hi = math.min(lo, x.start), math.max(hi, x.start + x.secs)
                grew = true
            end
        end
    end
    if #hits == 0 then return nil end
    table.sort(hits, function(p, q) return p.start < q.start end)
    return { list = hits, from = lo, to = hi }
end
--- The first one (for a quick check): { start, title, minutes }, or nil.
function S.overlapOf(f, e, replaces)
    local o = S.overlapsOf(f, e, replaces)
    if not o then return nil end
    local x = o.list[1]
    local y, m, d = A.parseYmd(f.day)
    local hh, mi = f.at:match("^(%d+):(%d+)$")
    local t0 = os.time{ year = y, month = m, day = d, hour = tonumber(hh), min = tonumber(mi), sec = 0 }
    local over = math.min(t0 + f.secs, x.start + x.secs) - math.max(t0, x.start)
    return { start = x.start, title = x.title, minutes = math.max(1, math.floor(over / 60)) }
end
-- (a session of this book?)
local function ofBook(x, bk)
    if x.logged then return D.sessionBookKey(x.logged.book or {}) == D.sessionBookKey(bk) end
    if bk.added then return false end
    if bk.fp and x.md5 and D.fileForBook(x.md5, x.title) == bk.fp then return true end
    return x.title ~= nil and x.title == bk.title
end
--- Put a new session and the ones it overlaps together: one session from
--- the first start to the last end, each minute once, the pages added up.
--- new: the session as the form made it; hits: S.overlapsOf(...).list.
--- The ones put in are kept on it (merged), so Undo can split them again.
function S.combine(new, hits, orig)
    local y, m, d = A.parseYmd(new.day)
    local hh, mi = tostring(new.at or "20:00"):match("^(%d+):(%d+)$")
    local t0 = os.time{ year = y, month = m, day = d, hour = tonumber(hh) or 20, min = tonumber(mi) or 0, sec = 0 }
    local spans = { { t0, t0 + (tonumber(new.secs) or 0) } }
    local pages, upto = tonumber(new.pages) or 0, tonumber(new.upto)
    local merged = { logged = {}, sittings = {} }
    for _, x in ipairs(hits) do
        spans[#spans + 1] = { x.start, x.start + x.secs }
        pages = pages + (x.pages or 0)
        if x.logged then
            if x.logged.upto then upto = math.max(upto or 0, tonumber(x.logged.upto) or 0) end
            local copy = {}
            for k, v in pairs(x.logged) do copy[k] = v end
            merged.logged[#merged.logged + 1] = copy
        else
            merged.sittings[#merged.sittings + 1] = { md5 = x.md5, title = x.title, from = math.floor(x.start), to = math.floor(x.last or x.start) }
        end
    end
    -- each minute once: the time the sessions cover together
    table.sort(spans, function(p, q) return p[1] < q[1] end)
    local covered, a, b = 0, spans[1][1], spans[1][2]
    for k = 2, #spans do
        local s = spans[k]
        if s[1] <= b then b = math.max(b, s[2])
        else covered = covered + (b - a); a, b = s[1], s[2] end
    end
    covered = covered + (b - a)
    local first = spans[1][1]
    new.day, new.at = os.date("%Y-%m-%d", first), os.date("%H:%M", first)
    new.secs, new.pages, new.upto = covered, pages, upto
    -- (the one changed on the form, as it was: Undo puts it back)
    if orig then
        local copy = {}
        for k, v in pairs(orig) do copy[k] = v end
        merged.original = copy
    end
    new.merged = merged
    for _, x in ipairs(merged.logged) do if x.id ~= new.id then D.removeSession(x.id) end end
    for _, r in ipairs(merged.sittings) do
        D.hideSitting({ md5 = r.md5, title = r.title, start = r.from, last = r.to })
    end
    return new
end
--- Split a combined session again: its parts back as they were.
function S.uncombine(x)
    local m = x.merged or {}
    D.removeSession(x.id)
    if m.original and not tostring(m.original.id):match("^edit%-") then D.saveSession(m.original) end
    for _, s in ipairs(m.logged or {}) do D.saveSession(s) end
    for _, r in ipairs(m.sittings or {}) do D.unhideSitting(r) end
    if x.replaces then D.unhideSitting(x.replaces) end
end
S._ofBook = ofBook

--- A session tapped (Past reading sessions, a book's page): change it,
--- delete it, or go to its book. x: from D.pastSessions. KOReader's own
--- sittings too: Reading Log leaves them out and keeps the change itself.
function S.sessionActions(ctx, x, again, o)
    o = o or {}
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local InfoMessage = require("ui/widget/infomessage")
    local function done() D.booksChanged(); if again then again() end end
    -- the book: as logged, or KOReader's
    local bk
    if x.logged then
        bk = x.logged.book or {}
    else
        local fp = x.md5 and D.fileForBook(x.md5, x.title) or nil
        if fp and fp:sub(1, 6) == "added:" then fp = nil end
        bk = { fp = fp, title = x.title, author = x.author }
    end
    local function change()
        if x.logged then return S.sessionForm(ctx, bk, x.logged, again) end
        -- KOReader's sitting: the same values, saved as a session of its own
        local e = { id = "edit-" .. tostring(x.start) .. "-" .. tostring(math.random(1000, 9999)),
            day = os.date("%Y-%m-%d", x.start), at = os.date("%H:%M", x.start), secs = x.secs, pages = x.pages }
        S.sessionForm(ctx, bk, e, again, {
            replaces = x,
            hold = function(new)
                D.hideSitting(x)
                new.replaces = { md5 = x.md5, title = x.title, from = math.floor(x.start), to = math.floor(x.last or x.start) }
                D.saveSession(new)
                D.booksChanged()
                UIManager:show(InfoMessage:new{ text = T("Session saved"), timeout = 2 })
            end,
            drop = function()
                D.hideSitting(x)
                D.booksChanged()
            end,
        })
    end
    local function delete()
        confirm(T("Delete this session?") .. (x.logged and "" or ("\n\n" .. T("It's left out of all of Reading Log's stats. KOReader's own statistics keep it."))),
            T("Delete"), function()
                if x.logged then D.removeSession(x.logged.id) else D.hideSitting(x) end
                UIManager:show(InfoMessage:new{ text = T("Session deleted"), timeout = 2 })
                done()
            end)
    end
    local when = A.date("%a", x.start) .. " " .. tonumber(os.date("%d", x.start)) .. " " .. A.date("%b", x.start)
        .. "  \xC2\xB7  " .. os.date("%H:%M", x.start)
    local d
    local rows = {
        { { text = T("Change"), callback = function() UIManager:close(d); change() end },
          { text = T("Delete"), callback = function() UIManager:close(d); delete() end } },
    }
    -- (changed before: KOReader's own again)
    if x.logged and x.logged.merged then
        rows[#rows + 1] = { { text = T("Undo: split it back into its sessions"), callback = function()
            UIManager:close(d)
            S.uncombine(x.logged)
            done()
        end } }
    elseif x.logged and x.logged.replaces then
        rows[#rows + 1] = { { text = T("Undo my change (KOReader's own again)"), callback = function()
            UIManager:close(d)
            D.unhideSitting(x.logged.replaces)
            D.removeSession(x.logged.id)
            done()
        end } }
    end
    if not o.no_book then
        rows[#rows + 1] = { { text = T("Go to the book"), callback = function()
            UIManager:close(d)
            for _, b in ipairs(D.yourBooks()) do
                local hit = (x.logged and D.sessionBookKey(x.logged.book or {}) == D.sessionBookKey({ fp = b.fp, added = b.added, title = b.title }))
                    or (x.md5 and b.md5 == x.md5) or (b.title and x.title and b.title == x.title)
                if hit then return S.bookPage(ctx, b, again) end
            end
            if again then again() end
        end } }
    end
    rows[#rows + 1] = { { text = T("Cancel"), callback = function() UIManager:close(d); if again then again() end end } }
    d = ButtonDialog:new{ title = when .. "\n" .. (x.title or "?"), title_align = "center", modal = true, buttons = rows }
    UIManager:show(d)
    return d
end

-- The books most lately read or logged, newest first: on the device, or
-- added by hand (a paper book being logged counts as read the day it was).
local function recentBooks(n)
    local last_logged = {}
    for _, x in ipairs(D.sessions()) do
        local key = D.sessionBookKey(x.book or {})
        local y, m, d = tostring(x.day or ""):match("^(%d+)-(%d+)-(%d+)$")
        if y then
            local t = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 20 }
            if not last_logged[key] or t > last_logged[key] then last_logged[key] = t end
        end
    end
    local list = {}
    for _, b in ipairs(D.yourBooks()) do
        local bk = { fp = b.fp, added = b.added, title = b.title, author = b.author, pages = b.pages }
        if (bk.fp and D.fileExists(bk.fp)) or bk.added then
            local t = math.max(tonumber(b.last) or 0, last_logged[D.sessionBookKey(bk)] or 0)
            -- (a book only on the reading list, never opened: after the rest)
            list[#list + 1] = { bk = bk, t = t }
        end
    end
    table.sort(list, function(p, q) return p.t > q.t end)
    local out, seen = {}, {}
    for _, it in ipairs(list) do
        local key = D.sessionBookKey(it.bk)
        if not seen[key] then
            seen[key] = true
            out[#out + 1] = it.bk
            if #out >= n then break end
        end
    end
    return out
end

-- Every book file under the home folder (KOReader can open it), for the
-- search: { fp, name } up to `cap`, hidden folders and .sdr left out.
local function deviceBooks(cap)
    local lfs = require("libs/libkoreader-lfs")
    local ok, Reg = pcall(require, "document/documentregistry")
    local home = G_reader_settings and G_reader_settings:readSetting("home_dir") or "/"
    local out = {}
    local function walk(dir, depth)
        if #out >= cap or depth > 8 then return end
        local okd, iter, obj = pcall(lfs.dir, dir)
        if not okd then return end
        for name in iter, obj do
            if #out >= cap then return end
            if name ~= "." and name ~= ".." and name:sub(1, 1) ~= "." and not name:match("%.sdr$") then
                local fp = dir .. "/" .. name
                local mode = lfs.attributes(fp, "mode")
                if mode == "directory" then
                    walk(fp, depth + 1)
                elseif mode == "file" and (not ok or Reg:hasProvider(fp)) then
                    out[#out + 1] = { fp = fp, name = name }
                end
            end
        end
    end
    walk(home:gsub("/$", ""), 0)
    return out
end

--- Search the device for a book: part of its title, author or file name.
--- on_pick(bk) with the book chosen.
function S.searchBooks(ctx, on_pick, back)
    local UIManager = require("ui/uimanager")
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    local function results(q)
        local ql = q:lower()
        -- titles and authors KOReader already knows, by file
        local known = {}
        for _, b in ipairs(D.yourBooks()) do
            if b.fp then known[b.fp] = ((b.title or "") .. " " .. (b.author or "")):lower() end
        end
        local found = {}
        for _, f in ipairs(deviceBooks(8000)) do
            local hay = f.name:lower() .. " " .. (known[f.fp] or "")
            if hay:find(ql, 1, true) then found[#found + 1] = f end
            if #found >= 40 then break end
        end
        S.open(ctx, A.tr(T("Books matching \xE2\x80\x9C%1\xE2\x80\x9D"), q), function(api)
            local rows = {}
            if #found == 0 then rows[#rows + 1] = S.header(T("No books found")) end
            for _, f in ipairs(found) do
                local info = D.info(f.fp) or {}
                local title = info.title or f.name
                rows[#rows + 1] = { { text = shorten(title, 40) .. ((info.author and info.author ~= "") and ("  \xC2\xB7  " .. shorten(info.author, 20)) or ""),
                    callback = function()
                        api.close()
                        on_pick({ fp = f.fp, title = title, author = info.author })
                    end } }
            end
            if #found >= 40 then rows[#rows + 1] = S.header(T("The first 40: type more to narrow it down")) end
            rows[#rows + 1] = { { text = T("Search again") .. ELLIPSIS, callback = function() api.close(); S.searchBooks(ctx, on_pick, back) end } }
            if back then rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } } end
            return rows
        end, true)
    end
    dlg = InputDialog:new{
        title = T("Search the device"),
        input_hint = T("Part of a title, an author or a file name"),
        modal = true,
        buttons = { {
            { text = T("Cancel"), id = "close", callback = function() UIManager:close(dlg); if back then back() end end },
            { text = T("Browse folders"), callback = function()
                UIManager:close(dlg)
                local ok, PathChooser = pcall(require, "ui/widget/pathchooser")
                if not ok then return end
                local home = G_reader_settings and G_reader_settings:readSetting("home_dir") or "/"
                S.chooseFile({
                    select_directory = false, select_file = true, path = home,
                    onConfirm = function(fp)
                        local info = D.info(fp) or {}
                        on_pick({ fp = fp, title = info.title, author = info.author })
                    end,
                })
            end },
            { text = T("Search"), is_enter_default = true, callback = function()
                local q = tostring(dlg:getInputText() or ""):match("^%s*(.-)%s*$")
                if q == "" then return end
                UIManager:close(dlg)
                results(q)
            end },
        } },
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

--- Which book a session is for: up to eight of the most recent as covers
--- (four and four), then a book that isn't on the device, or a search of
--- the device.
function S.logSession(ctx, back, o)
    o = o or {}
    local sheet = A.sheet and A.sheet()
    -- (o.day: a day picked on the cover calendar, the form starts on it)
    local function form(bk) S.sessionForm(ctx, bk, nil, back, { day = o.day }) end
    local books = recentBooks(8)
    if not sheet then
        -- (no card: a plain list)
        return S.open(ctx, T("Log a session"), function(api)
            local rows = {}
            for _, bk in ipairs(books) do
                rows[#rows + 1] = { { text = shorten(bk.title or "?", 44), callback = function() api.close(); form(bk) end } }
            end
            rows[#rows + 1] = { { text = "+ " .. T("Not on the device") .. ELLIPSIS, callback = function() api.close(); S.addBook(ctx, back, { then_log = true, log_day = o.day }) end } }
            rows[#rows + 1] = { { text = T("Search the device") .. ELLIPSIS, callback = function() api.close(); S.searchBooks(ctx, form, back) end } }
            return rows
        end, true)
    end
    local tone = A.tone("ink")
    local floor, max = math.floor, math.max
    local function draw(self, w)
        local s = w / 900
        local function px(v) return max(1, floor(v * s + 0.5)) end
        local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
        local rule = A.mix(tone.fg, tone.bg, 0.8)
        local pad = px(34)
        local head_h = px(96)
        local gap = px(22)
        local cw = floor((w - 2 * pad - 3 * gap) / 4)
        local ch = floor(cw * 1.5)
        local title_h = px(62)
        local cell_h = ch + title_h
        local n = #books
        local rows_n = n > 4 and 2 or (n > 0 and 1 or 0)
        local grid_h = rows_n > 0 and (px(56) + rows_n * cell_h + (rows_n - 1) * px(14) + px(10)) or px(120)
        local act_h = px(120)
        local h = head_h + grid_h + act_h + px(14)
        local c = A.canvas{ w = w, h = h, tone = tone, radius = px(28), border_w = max(2, px(3)) }
        local lw = max(2, px(4))
        c:label(T("Log a session"), px(34), w / 2, head_h / 2, { bold = true, anchor = "c", valign = "mid", max_w = w - 2 * px(110) })
        local xr = px(20)
        local xc, yc = w - pad - xr, head_h / 2
        c:polyline({ xc - xr, yc - xr, xc + xr, yc + xr }, lw, tone.fg)
        c:polyline({ xc - xr, yc + xr, xc + xr, yc - xr }, lw, tone.fg)
        c:region("close", xc - xr * 2.5, 0, xr * 5, head_h)
        c:rect(pad, head_h - 1, w - 2 * pad, max(1, px(2)), rule)
        local y = head_h
        if n == 0 then
            c:label(T("No books read yet"), px(26), w / 2, y + grid_h / 2, { anchor = "c", valign = "mid", color = muted })
        else
            c:label(T("Pick a book"), px(22), pad, y + px(18), { bold = true, caps = true, color = muted })
            y = y + px(56)
            for k, bk in ipairs(books) do
                local col, row = (k - 1) % 4, floor((k - 1) / 4)
                local x = pad + col * (cw + gap)
                local yy = y + row * (cell_h + px(14))
                c:cover(bk.fp or (bk.added and ("added:" .. tostring(bk.added))), x, yy, cw, ch, { title = bk.title, edge = tone.border or tone.bg })
                local t = c:textbox(bk.title or "?", px(21), cw, 2, { bold = true, align = "center" })
                c:put(t, x + cw / 2 - t.w / 2, yy + ch + px(6))
                c:region("book:" .. k, x - px(6), yy - px(6), cw + px(12), cell_h + px(6))
            end
        end
        y = head_h + grid_h
        -- the two ways to another book
        c:rect(pad, y, w - 2 * pad, max(1, px(2)), rule)
        local agap = px(16)
        local bw = (w - 2 * pad - agap) / 2
        local bh = px(76)
        for k, a in ipairs({ { "new", "+ " .. T("Not on the device") }, { "search", T("Search the device") } }) do
            local bx = floor(pad + (k - 1) * (bw + agap))
            local by = y + floor((act_h - bh) / 2)
            c:frame(bx, by, floor(bw), bh, bh / 2, max(2, px(3)), tone.fg, k == 2 and tone.fg or tone.bg)
            if k == 2 then
                -- a magnifying glass before the words
                local t = c:text(a[2], px(25), { bold = true, color = tone.bg })
                local r = px(11)
                local total = 2 * r + px(14) + t.w
                local gx = bx + bw / 2 - total / 2 + r
                local gy = by + bh / 2 - px(3)
                c:frame(gx - r, gy - r, 2 * r, 2 * r, r, max(2, px(3)), tone.bg, tone.fg)
                c:polyline({ gx + r * 0.7, gy + r * 0.7, gx + r * 1.5, gy + r * 1.5 }, max(2, px(4)), tone.bg)
                c:put(t, gx + r + px(14), by + bh / 2, "l", "mid")
            else
                c:label(a[2], px(25), bx + bw / 2, by + bh / 2, { bold = true, anchor = "c", valign = "mid", max_w = bw - px(24) })
            end
            c:region(a[1], bx, by, floor(bw), bh)
        end
        return c
    end
    return sheet{
        w_share = 0.86, h_share = 0.62,
        draw = draw,
        on_tap = function(self, region)
            local k = tonumber(region:match("^book:(%d+)$") or "")
            if k and books[k] then
                self:close()
                return form(books[k])
            end
            if region == "new" then
                self:close()
                return S.addBook(ctx, back, { then_log = true, log_day = o.day })
            end
            if region == "search" then
                self:close()
                return S.searchBooks(ctx, form, function() S.logSession(ctx, back, o) end)
            end
        end,
    }
end

--- A picture for a book added by hand: any PNG, JPEG, GIF, WebP or SVG on
--- the device (copied into Reading Log's settings), or none.
function S.pickCover(ctx, b, back)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    local has = D.addedCover(b.added)
    local function choose()
        local ok, PathChooser = pcall(require, "ui/widget/pathchooser")
        if not ok then return end
        local home = G_reader_settings and G_reader_settings:readSetting("home_dir") or "/"
        S.chooseFile({
            select_directory = false, select_file = true, path = home,
            title = T("Tap a picture to use it"),
            file_filter = function(fp) return tostring(fp):lower():match("%.(png)$") or tostring(fp):lower():match("%.(jpe?g)$")
                or tostring(fp):lower():match("%.(gif)$") or tostring(fp):lower():match("%.(webp)$") or tostring(fp):lower():match("%.(svg)$") end,
            onConfirm = function(fp)
                local done, why = D.setAddedCover(b.added, fp)
                D.booksChanged()
                UIManager:show(InfoMessage:new{ text = done and T("Cover set") or (T("The picture couldn't be used") .. (why and (": " .. why) or "")), timeout = 2 })
                if back then back() end
            end,
        })
    end
    if not has then return choose() end
    S.open(ctx, T("Cover"), function(api)
        return {
            { { text = T("Choose another picture") .. ELLIPSIS, callback = function() api.close(); choose() end } },
            { { text = T("Remove the picture"), callback = function()
                api.close()
                D.setAddedCover(b.added, nil)
                D.booksChanged()
                if back then back() end
            end } },
            { { text = T("Back"), callback = function() api.close(); if back then back() end end } },
        }
    end, true)
end

--- Past reading sessions: KOReader's (a sitting with a book) and the ones
--- logged by hand, newest first, or by time read; a logged one opens to
--- change or delete, another opens its book's page.
function S.pastSessionsMenu(ctx, o)
    o = o or { sort = "recent" }
    local Menu = require("ui/widget/menu")
    local UIManager = require("ui/uimanager")
    local Screen = A.screen()
    local function again() S.pastSessionsMenu(ctx, o) end
    -- (a copy: it's sorted here, and the list is kept for everyone)
    local list = {}
    for k, x in ipairs(D.pastSessions()) do list[k] = x end
    if o.sort == "time" then
        table.sort(list, function(p, q) if p.secs ~= q.secs then return p.secs > q.secs end return p.start > q.start end)
    end
    local menu
    local items = {
        { text = "+ " .. T("Log a session") .. ELLIPSIS, callback = function()
            UIManager:close(menu)
            S.logSession(ctx, again)
        end },
        { text = T("Sort") .. ": " .. (o.sort == "time" and T("Longest first") or T("Most recent first")), callback = function()
            UIManager:close(menu)
            o.sort = (o.sort == "time") and "recent" or "time"
            o.goto_day = nil
            again()
        end, separator = o.sort == "time" },
    }
    -- most recent first: straight to a day (or the nearest one before it)
    if o.sort ~= "time" then
        items[#items + 1] = { text = T("Go to a day") .. ELLIPSIS, separator = true, callback = function()
            local y, m, d = A.parseYmd(o.goto_day or os.date("%Y-%m-%d"))
            local ok, DateTimeWidget = pcall(require, "ui/widget/datetimewidget")
            if not ok then return end
            UIManager:show(DateTimeWidget:new{ year = y, month = m, day = d, ok_text = T("Go"), title_text = T("Go to a day"),
                callback = function(t)
                    UIManager:close(menu)
                    o.goto_day = string.format("%04d-%02d-%02d", t.year, t.month, t.day)
                    again()
                end })
        end }
    end
    local function dur(secs)
        local h, m = math.floor(secs / 3600), math.floor(secs % 3600 / 60)
        if h > 0 then return A.tr(T("%1 h %2 m"), h, m) end
        return A.tr(T("%1 m"), math.max(m, secs > 0 and 1 or 0))
    end
    local last_day
    for _, x in ipairs(list) do
        local day = os.date("%Y-%m-%d", x.start)
        local bits = { dur(x.secs) }
        if x.pages > 0 then bits[#bits + 1] = A.plural(tonumber(x.pages) or 0, "page", "pages") end
        if x.logged then bits[#bits + 1] = T("logged") end
        local when = A.date("%a", x.start) .. " " .. tonumber(os.date("%d", x.start)) .. " " .. A.date("%b", x.start)
        if os.date("%Y", x.start) ~= os.date("%Y") then when = when .. " " .. os.date("%Y", x.start) end
        -- most recent: a day's heading once, then its sittings
        local text
        if o.sort ~= "time" then
            if day ~= last_day then
                items[#items + 1] = { text = when, bold = true, enabled = false, day = day }
                last_day = day
            end
            text = os.date("%H:%M", x.start) .. "  \xC2\xB7  " .. (x.title or "?")
        else
            text = when .. "  \xC2\xB7  " .. (x.title or "?")
        end
        items[#items + 1] = {
            text = text,
            mandatory = table.concat(bits, " \xC2\xB7 "),
            callback = function()
                UIManager:close(menu)
                if x.logged then
                    return S.sessionForm(ctx, x.logged.book or {}, x.logged, again)
                end
                -- its book's page in Your books
                for _, b in ipairs(D.yourBooks()) do
                    if (x.md5 and b.md5 == x.md5) or (b.title and x.title and b.title == x.title) then
                        return S.bookPage(ctx, b, again)
                    end
                end
                again()
            end,
        }
    end
    menu = Menu:new{
        title = T("Past reading sessions"),
        item_table = items,
        width = Screen:getWidth(), height = Screen:getHeight(),
        covers_fullscreen = true, is_borderless = true, is_popout = false,
    }
    -- gone to a day: its page, its heading first (none that day: the one before)
    if o.goto_day and o.sort ~= "time" then
        local at
        for k, it in ipairs(items) do
            if it.day and it.day <= o.goto_day then at = k; break end
        end
        at = at or #items
        local per = menu.perpage or 10
        local page = math.ceil(at / per)
        -- (the day's heading at the top of its page where there's room)
        if menu.onGotoPage then pcall(menu.onGotoPage, menu, page) end
        menu.goto_index = at
    end
    UIManager:show(menu)
    return menu
end

--- A book's logged sessions, newest first; tap one to change or delete it.
function S.bookSessions(ctx, b, back)
    local function again() S.bookSessions(ctx, b, back) end
    S.open(ctx, A.tr(T("Logged sessions: %1"), shorten(b.title or "?", 30)), function(api)
        local rows = {}
        local list = D.sessionsOf(b)
        if #list == 0 then rows[#rows + 1] = S.header(T("No sessions logged yet")) end
        for _, x in ipairs(list) do
            local bits = { x.day or "?" }
            local secs = tonumber(x.secs) or 0
            if secs > 0 then
                local h, m = math.floor(secs / 3600), math.floor(secs % 3600 / 60)
                bits[#bits + 1] = h > 0 and A.tr(T("%1 h %2 m"), h, m) or A.tr(T("%1 m"), m)
            end
            if (tonumber(x.pages) or 0) > 0 then bits[#bits + 1] = A.plural(tonumber(x.pages) or 0, "page", "pages") end
            if x.upto then bits[#bits + 1] = A.tr(T("to page %1"), x.upto) end
            rows[#rows + 1] = { { text = table.concat(bits, "  \xC2\xB7  "), callback = function()
                api.close()
                S.sessionForm(ctx, x.book or b, x, again)
            end } }
        end
        rows[#rows + 1] = { { text = "+ " .. T("Log a session") .. ELLIPSIS, callback = function()
            api.close()
            S.sessionForm(ctx, { fp = b.fp, added = b.added, title = b.title, author = b.author, pages = b.pages }, nil, again)
        end } }
        if back then rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } } end
        return rows
    end, true)
end

function S.bookPageMenu(ctx, b, back)
    local UIManager = require("ui/uimanager")
    local function again() S.bookPageMenu(ctx, b, back) end
    S.open(ctx, b.title or "?", function(api)
        local cur = datesOf(b)
        -- what is known of it
        local bits = {}
        if b.author then bits[#bits + 1] = b.author end
        local ys = {}
        for y in pairs(b.years or {}) do ys[#ys + 1] = y end
        table.sort(ys)
        if #ys > 0 then bits[#bits + 1] = A.tr(T("read in %1"), table.concat(ys, ", ")) end
        if b.added then bits[#bits + 1] = T("added by hand")
        elseif not b.fp then bits[#bits + 1] = T("not on this device") end
        -- logged by hand: how far, from its sessions
        local sess = D.sessionsOf(b)
        if b.added and #sess > 0 then
            local read, upto = 0, 0
            for _, x in ipairs(sess) do read = read + (tonumber(x.pages) or 0); upto = math.max(upto, tonumber(x.upto) or 0) end
            local at = math.max(read, upto)
            local pages = tonumber(b.pages)
            if pages and pages > 0 then
                bits[#bits + 1] = A.tr(T("%1% read"), math.min(100, math.floor(at * 100 / pages + 0.5)))
            else
                bits[#bits + 1] = A.tr(T("%1 pages read"), at)
            end
        end
        local rows = {}
        if #bits > 0 then rows[#rows + 1] = S.header(table.concat(bits, "  \xC2\xB7  ")) end
        -- a book added by hand: its genre and description, its details, and
        -- a cover of its own
        if b.added then
            for _, ab in ipairs(D.addedBooks()) do
                if tostring(ab.id) == tostring(b.added) then
                    if ab.genre then rows[#rows + 1] = S.header(ab.genre) end
                    if ab.description then rows[#rows + 1] = S.header(shorten(ab.description, 120)) end
                end
            end
            rows[#rows + 1] = { { text = T("Edit book (cover, details, status, dates)") .. ELLIPSIS, callback = function()
                api.close()
                S.bookDetails(ctx, b, again)
            end } }
        end
        -- its status, as KOReader's book menu sets it (a book on the device)
        if b.fp and D.fileExists(b.fp) then
            local _, status = D.progress(b.fp)
            local opts = { { "new", T("Unopened") }, { "reading", T("Reading") }, { "on_hold", T("On hold") }, { "finished", T("Finished") } }
            rows[#rows + 1] = S.pick(ctx, api, T("Status"), opts, status or "new", function(v)
                D.setStatus(b.fp, v)
                D.booksChanged()
            end)
        end
        if b.added then
            -- (set on its form; shown here)
            local d = {}
            if cur.start then d[#d + 1] = T("Started") .. " " .. ymdShown(cur.start) end
            d[#d + 1] = cur.finish and (T("Finished") .. " " .. ymdShown(cur.finish)) or T("Reading")
            rows[#rows + 1] = S.header(table.concat(d, "  \xC2\xB7  "))
        else
            -- your dates, or else the ones from your reading
            local auto = D.autoDates(b)
            local function dateRow(label, mine, from, save)
                local row = S.date(api, label, mine or from, save)
                if not mine and from then
                    local note = "  \xC2\xB7  " .. T("from your reading")
                    row[1].text = row[1].text .. note
                    if row._sui then row._sui.shown = (row._sui.shown or "") .. note end
                end
                return row
            end
            rows[#rows + 1] = dateRow(T("Started"), cur.start, auto.start, function(v) setDates(b, v, cur.finish) end)
            rows[#rows + 1] = dateRow(T("Finished"), cur.finish, auto.finish, function(v) setDates(b, cur.start, v) end)
        end
        if (cur.start or cur.finish) and not b.added then
            rows[#rows + 1] = { { text = T("Clear both dates (use the ones from your reading)"), callback = function()
                setDates(b, nil, nil)
                api.changed()
            end } }
        end
        -- reading done away from KOReader
        rows[#rows + 1] = { { text = T("Log a session") .. ELLIPSIS, callback = function()
            api.close()
            S.sessionForm(ctx, { fp = b.fp, added = b.added, title = b.title, author = b.author, pages = b.pages }, nil, again)
        end } }
        if #sess > 0 then
            rows[#rows + 1] = { { text = A.tr(T("Logged sessions (%1)"), #sess) .. ELLIPSIS, callback = function()
                api.close()
                S.bookSessions(ctx, b, again)
            end } }
        end
        -- hidden from your stats, or from the recap only
        local hid = D.isHidden(b)
        rows[#rows + 1] = { { text = hid and T("Show in your stats again") or T("Hide from your stats"), callback = function()
            D.setHidden(b, not hid)
            D.booksChanged()
            api.changed()
        end } }
        local rhid = D.recapHidden()[D.recapKey(b) or ""] ~= nil
        rows[#rows + 1] = { { text = rhid and T("Show in the yearly recap again") or T("Hide from the yearly recap only"), callback = function()
            D.recapHide(b, not rhid)
            D.booksChanged()
            api.changed()
        end } }
        if b.stats then
            rows[#rows + 1] = { { text = T("Delete its statistics") .. ELLIPSIS, callback = function()
                api.close()
                confirm(A.tr(T("Delete all the reading statistics of \xE2\x80\x9C%1\xE2\x80\x9D?\n\nIts time and pages go from every card, as with KOReader's Reset statistics per book. This can't be undone."), b.title or "?"),
                    T("Delete"), function()
                        local ok, err = pcall(D.deleteBookStats, b.md5, b.title)
                        if not ok then A.log("Your books: could not delete statistics", err) end
                        D.booksChanged()
                        if back then back() end
                    end)
            end } }
        end
        if b.added then
            rows[#rows + 1] = { { text = T("Remove this book") .. ELLIPSIS, callback = function()
                api.close()
                confirm(A.tr(T("Remove \xE2\x80\x9C%1\xE2\x80\x9D from your books?"), b.title or "?")
                    .. (#sess > 0 and ("\n\n" .. A.tr(T("Its %1 logged sessions go too."), #sess)) or "")
                    .. (S.shelfOf(b) and ("\n\n" .. T("Its EPUB on the shelves goes too.")) or ""), T("Remove"), function()
                    for _, x in ipairs(sess) do D.removeSession(x.id) end
                    -- (its shelf copy too)
                    for _, ab in ipairs(D.addedBooks()) do
                        if tostring(ab.id) == tostring(b.added) and ab.shelf then D.shelfRemove(ab) end
                    end
                    D.removeAddedBook(b.added)
                    D.booksChanged()
                    if back then back() end
                end)
            end } }
        end
        if back then
            rows[#rows + 1] = { { text = T("Back"), callback = function() api.close(); back() end } }
        end
        return rows
    end, true)
end

--- A book's page, full screen: its cover, status, dates, genres and
--- collections; hide it from your stats or the recap, or delete its
--- statistics; log a session; and every session with it, a page at a time.
function S.bookPage(ctx, b, back)
    local sheet = A.sheet and A.sheet()
    if not sheet then return S.bookPageMenu(ctx, b, back) end
    local UIManager = require("ui/uimanager")
    local floor, max, min = math.floor, math.max, math.min
    local tone = A.tone("ink")
    local function again() S.bookPage(ctx, b, back) end
    local on_device = b.fp and D.fileExists(b.fp)
    local cover_fp = (b.added and ("added:" .. tostring(b.added))) or b.fp
    -- its sessions: KOReader's sittings with it and the ones logged by hand
    local mine = {}
    for _, x in ipairs(D.sessionsOf(b)) do mine[x.id] = true end
    local sessions = {}
    for _, x in ipairs(D.pastSessions()) do
        local ok
        if x.logged then ok = mine[x.logged.id]
        elseif not b.added then
            ok = (b.md5 and x.md5 == b.md5) or (not b.md5 and b.title and x.title == b.title)
        end
        if ok then sessions[#sessions + 1] = x end
    end
    local page = 1
    local function addedBook()
        for _, a in ipairs(D.addedBooks()) do if tostring(a.id) == tostring(b.added) then return a end end
    end
    local function dur(secs)
        local hh, mm = floor(secs / 3600), floor(secs % 3600 / 60)
        if hh > 0 then return A.tr(T("%1 h %2 m"), hh, mm) end
        return A.tr(T("%1 m"), max(mm, secs > 0 and 1 or 0))
    end
    local STATUS = { new = T("Unopened"), reading = T("Reading"), on_hold = T("On hold"), finished = T("Finished") }
    local view
    local function draw(self, w)
        local h = self.page_h or A.screen():getHeight()
        local px = S.page.px(w)
        local pad = px(40)
        local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
        local rule = A.mix(tone.fg, tone.bg, 0.85)
        local fill = A.mix(tone.bg, tone.fg, tone.dark and 0.14 or 0.07)
        local accent = tone.accent or tone.fg
        local lw = max(2, px(3))
        local c = A.canvas{ w = w, h = h, tone = tone, radius = 0, border_w = 0 }
        -- the heading: ‹ Your books, and the X
        local hh = px(116)
        if back then
            local cx, cy, a = pad + px(10), hh / 2, px(14)
            c:polyline({ cx + a * 0.5, cy - a, cx - a * 0.5, cy, cx + a * 0.5, cy + a }, max(2, px(4)), tone.fg)
            c:label(T("Your books"), px(30), pad + px(36), cy, { bold = true, valign = "mid" })
            c:region("back", 0, 0, px(420), hh)
        end
        local xr = px(22)
        local xc, yc = w - pad - xr, hh / 2
        c:polyline({ xc - xr, yc - xr, xc + xr, yc + xr }, max(2, px(4)), tone.fg)
        c:polyline({ xc - xr, yc + xr, xc + xr, yc - xr }, max(2, px(4)), tone.fg)
        c:region("close", xc - xr * 3, 0, xr * 6, hh)
        c:rect(0, hh - 1, w, max(1, px(2)), A.mix(tone.fg, tone.bg, 0.8))
        -- what's known of it
        local cur = datesOf(b)
        local auto = (not b.added) and D.autoDates(b) or {}
        local ab = b.added and addedBook() or nil
        local status
        if on_device then
            local _, st = D.progress(b.fp)
            status = st or "new"
        elseif b.added then
            status = cur.finish and "finished" or "reading"
        end
        local genres, colls = {}, {}
        if on_device then
            for _, g in ipairs(D.info(b.fp).genres or {}) do genres[#genres + 1] = g end
            for _, name in ipairs((D.collections())) do
                if D.inCollection(name, b.fp) then colls[#colls + 1] = D.collectionLabel(name) end
            end
        elseif ab and ab.genre then
            genres[1] = ab.genre
        end
        -- the cover, and Open book under it
        local y0 = hh + px(30)
        local cov_w = px(230)
        local cov_h = floor(cov_w * 1.5)
        c:cover(cover_fp, pad, y0, cov_w, cov_h, { title = b.title, edge = tone.border or tone.fg })
        local left_b = y0 + cov_h
        if on_device or b.added then
            local bh = px(62)
            S.page.pill(c, px, tone, on_device and "open" or "edit", pad, left_b + px(18), cov_w, bh, on_device and T("Open book") or T("Edit book"))
            left_b = left_b + px(18) + bh
        end
        -- beside it: title, author, then its facts
        local x = pad + cov_w + px(40)
        local iw = w - pad - x
        -- how much: its time, the years read, or (added) how far
        local bits = {}
        local secs = 0
        for _, s in ipairs(sessions) do secs = secs + s.secs end
        if secs > 0 then bits[#bits + 1] = dur(secs) end
        if b.added and tonumber(b.pages) and b.pages > 0 then
            local read, upto = 0, 0
            for _, s in ipairs(D.sessionsOf(b)) do read = read + (tonumber(s.pages) or 0); upto = max(upto, tonumber(s.upto) or 0) end
            bits[#bits + 1] = A.tr(T("%1% read"), min(100, floor(max(read, upto) * 100 / b.pages + 0.5)))
        end
        local ys = {}
        for yy in pairs(b.years or {}) do ys[#ys + 1] = yy end
        table.sort(ys)
        if #ys > 0 then bits[#bits + 1] = A.tr(T("read in %1"), table.concat(ys, ", ")) end
        local tt = c:textbox(b.title or "?", px(36), iw, 3, { bold = true })
        c:put(tt, x, y0 - px(4))
        local y = y0 - px(4) + tt.h
        if b.author then
            local ta = c:text(b.author, px(26), { color = muted, max_w = iw })
            c:put(ta, x, y + px(4))
            y = y + px(4) + ta.h
        end
        if #bits > 0 then
            local tb = c:text(table.concat(bits, "  \xC2\xB7  "), px(23), { bold = true, color = tone.fg, max_w = iw })
            c:put(tb, x, y + px(8))
            y = y + px(8) + tb.h
        end
        y = y + px(18)
        local lab_w = px(170)
        local vx, vw = x + lab_w, iw - lab_w
        local fact_h = px(56)
        local function fact(name, id)
            c:label(name, px(20), x, y + fact_h / 2, { bold = true, caps = true, valign = "mid", color = muted, max_w = lab_w - px(10) })
            if id then c:region(id, x, y, iw, fact_h) end
            local cy = y + fact_h / 2
            y = y + fact_h
            return cy
        end
        -- (a value you can tap: a light box with a caret)
        local function tapValue(id, text, note, cy)
            local t = c:text(text, px(25), { bold = true, color = tone.fg, max_w = vw - px(60) })
            local bw = min(vw, max(px(200), t.w + px(64)))
            local bh = px(48)
            c:rrect(vx, cy - bh / 2, bw, bh, px(14), fill)
            c:put(t, vx + px(16), cy, nil, "mid")
            local a = px(7)
            local kx = vx + bw - px(26)
            c:polyline({ kx - a, cy - a / 2, kx, cy + a / 2, kx + a, cy - a / 2 }, max(2, px(3)), muted)
            if note then c:label(note, px(19), vx + bw + px(12), cy, { valign = "mid", color = muted, max_w = vw - bw - px(12) }) end
        end
        local function plain(text, cy, faint)
            c:label(text, px(25), vx, cy, { bold = not faint, valign = "mid", color = faint and muted or tone.fg, max_w = vw })
        end
        if status then
            tapValue("status", STATUS[status] or status, nil, fact(T("Status"), "status"))
        else
            plain(T("Not on device"), fact(T("Status")), true)
        end
        local from = T("from your reading")
        local function dateFact(name, id, mine_v, from_v, none)
            local cy = fact(name, id)
            local v = mine_v or from_v
            tapValue(id, v and ymdShown(v) or none, (not mine_v and from_v) and from or nil, cy)
        end
        dateFact(T("Started"), "start", cur.start, auto.start, T("Not set"))
        dateFact(T("Finished"), "finish", cur.finish, auto.finish, T("Not finished"))
        plain(#genres > 0 and table.concat(genres, ", ") or "\xE2\x80\x94", fact(T("Genres")), #genres == 0)
        if on_device then
            plain(#colls > 0 and table.concat(colls, ", ") or T("None"), fact(T("Collections")), #colls == 0)
        end
        -- (dates set by you: back to the ones from your reading)
        if not b.added and (cur.start or cur.finish) then
            c:label(T("Use the dates from your reading"), px(22), vx, y + px(18), { bold = true, valign = "mid", color = accent, max_w = vw })
            c:region("reset_dates", vx, y, vw, px(40))
            y = y + px(40)
        end
        y = max(y, left_b) + px(24)
        -- its description (added by hand)
        if ab and ab.description then
            local td = c:textbox(ab.description, px(24), w - 2 * pad, 3, { color = muted })
            c:put(td, pad, y)
            y = y + td.h + px(22)
        end
        -- hide it, or delete its statistics (added: remove it)
        local acts = {}
        acts[#acts + 1] = { "hide", D.isHidden(b) and T("Show in stats") or T("Hide from stats") }
        acts[#acts + 1] = { "recap", D.recapHidden()[D.recapKey(b) or ""] ~= nil and T("Show in yearly recap") or T("Hide from yearly recap") }
        if b.stats then acts[#acts + 1] = { "delete", T("Delete stats"), danger = true } end
        if b.added then acts[#acts + 1] = { "remove", T("Remove book"), danger = true } end
        local agap, ah = px(16), px(66)
        local aw = floor((w - 2 * pad - (#acts - 1) * agap) / #acts)
        for k, a in ipairs(acts) do
            local ax = pad + (k - 1) * (aw + agap)
            local col = a.danger and accent or tone.fg
            c:frame(ax, y, aw, ah, ah / 2, lw, col, tone.bg)
            c:label(a[2], px(23), ax + aw / 2, y + ah / 2, { bold = true, anchor = "c", valign = "mid", color = col, max_w = aw - px(24) })
            c:region(a[1], ax, y, aw, ah)
        end
        y = y + ah + px(20)
        -- + Log a session
        local lh = px(74)
        S.page.pill(c, px, tone, "log", pad, y, w - 2 * pad, lh, "+ " .. T("Log a session"), { filled = true })
        y = y + lh + px(26)
        -- its sessions
        local tr = c:text(#sessions > 0 and dur(secs) or "", px(22), { color = muted })
        c:put(tr, w - pad, y + px(14), "r", "mid")
        c:label(T("Sessions") .. (#sessions > 0 and ("  \xC2\xB7  " .. #sessions) or ""), px(22), pad, y + px(14),
            { bold = true, caps = true, valign = "mid", color = muted })
        y = y + px(40)
        c:rect(pad, y, w - 2 * pad, max(2, px(3)), tone.fg)
        y = y + px(6)
        local foot_h = px(116)
        local row_h = px(72)
        local per = max(1, floor((h - foot_h - y - px(6)) / row_h))
        local pages = max(1, math.ceil(#sessions / per))
        page = min(max(1, page), pages)
        self.per, self.pages = per, pages
        if #sessions == 0 then
            c:label(T("No sessions yet"), px(26), w / 2, y + row_h / 2 + px(10), { anchor = "c", valign = "mid", color = muted })
        end
        local this_year = os.date("%Y")
        for k = 1, per do
            local i = (page - 1) * per + k
            local s = sessions[i]
            if not s then break end
            local cy = y + row_h / 2
            local when = A.date("%a", s.start) .. " " .. tonumber(os.date("%d", s.start)) .. " " .. A.date("%b", s.start)
            if os.date("%Y", s.start) ~= this_year then when = when .. " " .. os.date("%Y", s.start) end
            local meta = { dur(s.secs) }
            if s.pages > 0 then meta[#meta + 1] = A.plural(tonumber(s.pages) or 0, "page", "pages") end
            local tm = c:text(table.concat(meta, "  \xC2\xB7  "), px(23), { color = muted })
            local right = w - pad - px(34)
            c:put(tm, right, cy, "r", "mid")
            local tw = c:text(when, px(25), { bold = true, color = tone.fg })
            c:put(tw, pad, cy, nil, "mid")
            c:label(os.date("%H:%M", s.start), px(23), pad + tw.w + px(16), cy, { valign = "mid", color = muted })
            if s.logged then
                local tag_w, ph = px(110), px(38)
                local tx = right - tm.w - px(20) - tag_w
                c:frame(tx, cy - ph / 2, tag_w, ph, ph / 2, max(1, px(2)), accent, tone.bg)
                c:label(s.logged.merged and T("Combined") or (s.logged.replaces and T("Changed")) or T("Logged"), px(18), tx + tag_w / 2, cy, { bold = true, anchor = "c", valign = "mid", color = accent, max_w = tag_w - px(10) })
            end
            -- (a chevron: tap to change or delete it)
            local kx, a = w - pad - px(10), px(10)
            c:polyline({ kx - a * 0.5, cy - a, kx + a * 0.5, cy, kx - a * 0.5, cy + a }, max(2, px(3)), muted)
            c:region("sess:" .. i, 0, y, w, row_h)
            if sessions[i + 1] and k < per then c:rect(pad, y + row_h - 1, w - 2 * pad, max(1, px(2)), rule) end
            y = y + row_h
        end
        S.page.pager(c, w, h - foot_h, foot_h, px, tone, page, pages)
        return c
    end
    local function turn(n)
        local p = min(max(1, page + n), view.pages or 1)
        if p ~= page then page = p; view:refresh() end
    end
    local function pickDate(title, current, on_ok)
        local y, m, d = A.parseYmd(current or os.date("%Y-%m-%d"))
        local ok, DateTimeWidget = pcall(require, "ui/widget/datetimewidget")
        if not ok then return end
        UIManager:show(DateTimeWidget:new{ year = y, month = m, day = d, modal = true, ok_text = T("Set"), title_text = title,
            callback = function(t)
                on_ok(string.format("%04d-%02d-%02d", t.year, t.month, t.day))
                view:refresh()
            end })
    end
    view = sheet{
        full = true, draw = draw,
        on_close = function(self) if self._back and back then back() end end,
        on_swipe = function(_, dir)
            if dir == "west" then turn(1) elseif dir == "east" then turn(-1) end
        end,
        on_tap = function(self, region)
            local cur = datesOf(b)
            local i = tonumber(region:match("^sess:(%d+)$"))
            if i and sessions[i] then
                self:close()
                return S.sessionActions(ctx, sessions[i], again, { no_book = true })
            elseif region == "back" then
                self._back = true
                return self:close()
            elseif region == "prev" then return turn(-1)
            elseif region == "next" then return turn(1)
            elseif region == "open" then
                self:close()
                return D.openBook(ctx, b.fp)
            elseif region == "log" then
                self:close()
                return S.sessionForm(ctx, { fp = b.fp, added = b.added, title = b.title, author = b.author, pages = b.pages }, nil, again)
            elseif region == "edit" then
                self:close()
                return S.bookDetails(ctx, b, again)
            elseif region == "status" then
                if b.added then
                    S.page.choose(T("Status"), { { "reading", T("Reading") }, { "finished", T("Finished") } }, cur.finish and "finished" or "reading",
                        function(v)
                            if v == "finished" then setDates(b, cur.start, cur.finish or os.date("%Y-%m-%d"))
                            else setDates(b, cur.start or os.date("%Y-%m-%d"), nil) end
                            view:refresh()
                        end)
                elseif on_device then
                    local _, st = D.progress(b.fp)
                    S.page.choose(T("Status"), { { "new", STATUS.new }, { "reading", STATUS.reading }, { "on_hold", STATUS.on_hold }, { "finished", STATUS.finished } },
                        st or "new", function(v) D.setStatus(b.fp, v); D.booksChanged(); view:refresh() end)
                end
            elseif region == "start" or region == "finish" then
                -- (added: its dates are on its form)
                if b.added then self:close(); return S.bookDetails(ctx, b, again) end
                local auto = D.autoDates(b)
                if region == "start" then
                    pickDate(T("Started"), cur.start or auto.start, function(v) setDates(b, v, cur.finish) end)
                else
                    pickDate(T("Finished"), cur.finish or auto.finish, function(v) setDates(b, cur.start, v) end)
                end
            elseif region == "reset_dates" then
                setDates(b, nil, nil)
                view:refresh()
            elseif region == "hide" then
                D.setHidden(b, not D.isHidden(b)); D.booksChanged(); view:refresh()
            elseif region == "recap" then
                D.recapHide(b, D.recapHidden()[D.recapKey(b) or ""] == nil); D.booksChanged(); view:refresh()
            elseif region == "delete" then
                confirm(A.tr(T("Delete all the reading statistics of \xE2\x80\x9C%1\xE2\x80\x9D?\n\nIts time and pages go from every card, as with KOReader's Reset statistics per book. This can't be undone."), b.title or "?"),
                    T("Delete"), function()
                        local ok, err = pcall(D.deleteBookStats, b.md5, b.title)
                        if not ok then A.log("Your books: could not delete statistics", err) end
                        D.booksChanged()
                        self._back = true
                        self:close()
                    end)
            elseif region == "remove" then
                local sess = D.sessionsOf(b)
                confirm(A.tr(T("Remove \xE2\x80\x9C%1\xE2\x80\x9D from your books?"), b.title or "?")
                    .. (#sess > 0 and ("\n\n" .. A.tr(T("Its %1 logged sessions go too."), #sess)) or "")
                    .. (S.shelfOf(b) and ("\n\n" .. T("Its EPUB on the shelves goes too.")) or ""), T("Remove"), function()
                    for _, x in ipairs(sess) do D.removeSession(x.id) end
                    -- (its shelf copy too)
                    for _, ab in ipairs(D.addedBooks()) do
                        if tostring(ab.id) == tostring(b.added) and ab.shelf then D.shelfRemove(ab) end
                    end
                    D.removeAddedBook(b.added)
                    D.booksChanged()
                    self._back = true
                    self:close()
                end)
            end
        end,
    }
    view.sessions = sessions
    return view
end


--- A book read elsewhere (on paper, in another app), on one sheet: its
--- cover, title, author, pages, genre and description, whether you're
--- reading it or finished it, and when you started and finished.
--- book: an added book to change (nil: a new one). o = { back, then_log }:
--- back after Cancel or Save; then_log: straight on to Log a session.
function S.bookForm(ctx, book, o)
    o = o or {}
    local sheet = A.sheet and A.sheet()
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    local floor, max = math.floor, math.max
    local back = o.back
    local id = book and book.id or (tostring(os.time()) .. tostring(math.random(100, 999)))
    local f = {
        title = book and book.title or nil, author = book and book.author or nil,
        pages = book and tonumber(book.pages) or nil, genre = book and book.genre or nil,
        description = book and book.description or nil,
        start = book and book.start or (not book and os.date("%Y-%m-%d") or nil),
        finish = book and book.finish or nil,
        cover = book and book.cover or nil,
        -- its sessions, kept here until Save
        sessions = {},
        -- a minute's session on its start and finish days (the calendar)
        mark = (book and book.mark_days) or (not book and A.get("mark_days_default", false)) or false,
        -- a small EPUB of it, so it's on the shelves too
        shelf = (book and book.shelf ~= nil) or (not book and A.get("shelf_default", false)) or false,
    }
    if book then
        for _, x in ipairs(D.sessionsOf({ added = book.id, title = book.title })) do
            if x.auto then goto continue end
            local copy = {}
            for k, v in pairs(x) do copy[k] = v end
            f.sessions[#f.sessions + 1] = copy
            ::continue::
        end
    end
    local removed = {}
    local function sortSessions()
        table.sort(f.sessions, function(p, q)
            if (p.day or "") ~= (q.day or "") then return (p.day or "") > (q.day or "") end
            return (p.at or "") > (q.at or "")
        end)
    end
    sortSessions()
    local SHOWN = 3
    local function sessionText(x)
        local bits = {}
        local y, m, d = A.parseYmd(x.day)
        if y then
            local t = os.time{ year = y, month = m, day = d, hour = 12 }
            local when = A.date("%a", t) .. " " .. d .. " " .. A.date("%b", t)
            if y ~= tonumber(os.date("%Y")) then when = when .. " " .. y end
            bits[#bits + 1] = when
        end
        local secs = tonumber(x.secs) or 0
        if secs > 0 then
            local h, mi = math.floor(secs / 3600), math.floor(secs % 3600 / 60)
            bits[#bits + 1] = h > 0 and A.tr(T("%1 h %2 m"), h, mi) or A.tr(T("%1 m"), mi)
        end
        if (tonumber(x.pages) or 0) > 0 then bits[#bits + 1] = A.plural(tonumber(x.pages) or 0, "page", "pages") end
        return table.concat(bits, "  \xC2\xB7  ")
    end
    local orig_cover = f.cover
    -- a picture picked but not kept: away with the copy
    local function dropPending()
        if f.cover and f.cover ~= orig_cover then os.remove(f.cover) end
        f.cover = orig_cover
    end
    local tone = A.tone("ink")
    local function draw(self, w)
        local s = w / 900
        local function px(v) return max(1, floor(v * s + 0.5)) end
        local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
        local rule = A.mix(tone.fg, tone.bg, 0.8)
        local fill = A.mix(tone.bg, tone.fg, tone.dark and 0.14 or 0.07)
        local accent = tone.accent or tone.fg
        local pad = px(34)
        local lw = max(2, px(4))
        local head_h, top_h, row_h, desc_h, act_h = px(96), px(290), px(140), px(150), px(120)
        local n_shown = math.min(#f.sessions, SHOWN)
        local srow_h = px(70)
        local sess_h = px(44) + n_shown * srow_h + (#f.sessions > SHOWN and px(56) or 0) + px(96)
        local mark_h = px(84)
        local h = head_h + top_h + row_h + desc_h + row_h * 2 + mark_h * 2 + sess_h + act_h + px(10)
        local c = A.canvas{ w = w, h = h, tone = tone, radius = px(28), border_w = max(2, px(3)) }
        -- the heading, and the X
        c:label(book and T("Edit book") or T("Add a book"), px(34), w / 2, head_h / 2,
            { bold = true, anchor = "c", valign = "mid", max_w = w - 2 * px(110) })
        local xr = px(20)
        local xc, yc = w - pad - xr, head_h / 2
        c:polyline({ xc - xr, yc - xr, xc + xr, yc + xr }, lw, tone.fg)
        c:polyline({ xc - xr, yc + xr, xc + xr, yc - xr }, lw, tone.fg)
        c:region("close", xc - xr * 2.5, 0, xr * 5, head_h)
        c:rect(pad, head_h - 1, w - 2 * pad, max(1, px(2)), rule)
        -- a field: its name, then a box with its value (or a faint hint)
        local function field(id_, name, x, y, fw, text, hint, lines)
            lines = lines or 1
            c:label(name, px(22), x, y, { bold = true, caps = true, color = muted, max_w = fw })
            local by = y + px(38)
            local bh = lines == 1 and px(72) or (px(20) + lines * px(40))
            c:rrect(x, by, fw, bh, px(18), fill)
            local faint = not text or text == ""
            if lines == 1 then
                c:label(faint and hint or text, px(30), x + px(22), by + bh / 2,
                    { bold = not faint, valign = "mid", color = faint and muted or tone.fg, max_w = fw - px(44) })
            else
                local t = c:textbox(faint and hint or text, px(26), fw - px(44), lines, { color = faint and muted or tone.fg })
                c:put(t, x + px(22), by + px(12))
            end
            c:region(id_, x, y, fw, by + bh - y)
            return by + bh
        end
        -- the cover: the picture, or a tile to add one
        local y = head_h + px(26)
        local cov_h = top_h - px(44)
        local cov_w = floor(cov_h * 2 / 3)
        if f.cover then
            c:cover("pic:" .. f.cover, pad, y, cov_w, cov_h, { edge = tone.border or tone.fg })
        else
            c:frame(pad, y, cov_w, cov_h, px(14), max(2, px(3)), muted, fill)
            local cx, cy = pad + cov_w / 2, y + cov_h / 2 - px(20)
            local a = px(22)
            c:rect(cx - a, cy - max(1, px(2)), 2 * a, max(3, px(5)), tone.fg)
            c:rect(cx - max(1, px(2)), cy - a, max(3, px(5)), 2 * a, tone.fg)
            c:label(T("Cover"), px(24), cx, cy + px(52), { bold = true, anchor = "c", valign = "mid", max_w = cov_w - px(16) })
        end
        c:region("cover", pad, y, cov_w, cov_h)
        -- the title and author beside it
        local fx = pad + cov_w + px(28)
        local fw = w - pad - fx
        local ny = field("title", T("Title"), fx, y, fw, f.title, T("Required"))
        field("author", T("Author"), fx, ny + px(24), fw, f.author, T("Optional"))
        y = head_h + top_h
        -- pages and genre, side by side
        local gap = px(24)
        local half = floor((w - 2 * pad - gap) / 2)
        field("pages", T("Pages"), pad, y, half, f.pages and A.thousands(f.pages) or nil, T("Optional"))
        field("genre", T("Genre"), pad + half + gap, y, half, f.genre, T("Fantasy, Romance"))
        y = y + row_h
        field("description", T("Description"), pad, y, w - 2 * pad, f.description, T("A line or two about it (optional)"), 2)
        y = y + desc_h
        -- the status: reading, or finished
        c:label(T("Status"), px(22), pad, y, { bold = true, caps = true, color = muted })
        local sy, sh = y + px(38), px(72)
        local done = f.finish ~= nil
        local seg = { { "reading", T("Reading") }, { "finished", T("Finished") } }
        local segw = floor((w - 2 * pad) / #seg)
        c:frame(pad, sy, w - 2 * pad, sh, sh / 2, max(2, px(3)), tone.fg, tone.bg)
        for k, sg in ipairs(seg) do
            local on = (sg[1] == "finished") == done
            local sx = pad + (k - 1) * segw
            if on then c:frame(sx + px(6), sy + px(6), segw - px(12), sh - px(12), (sh - px(12)) / 2, 1, tone.fg, tone.fg) end
            c:label(sg[2], px(28), sx + segw / 2, sy + sh / 2, { bold = true, anchor = "c", valign = "mid",
                color = on and tone.bg or tone.fg, max_w = segw - px(20) })
            c:region("status:" .. sg[1], sx, sy, segw, sh)
        end
        y = y + row_h
        -- the dates, side by side; × clears one
        local function dateField(id_, name, x, v, hint)
            field(id_, name, x, y, half, v and ymdShown(v) or nil, hint)
            if v then
                local cx, cy = x + half - px(40), y + px(38) + px(36)
                local a = px(11)
                c:polyline({ cx - a, cy - a, cx + a, cy + a }, max(2, px(4)), muted)
                c:polyline({ cx - a, cy + a, cx + a, cy - a }, max(2, px(4)), muted)
                c:region(id_ .. "_clear", cx - px(36), y + px(38), px(76), px(72))
            end
        end
        dateField("start", T("Started"), pad, f.start, T("Not set"))
        dateField("finish", T("Finished"), pad + half + gap, f.finish, T("Not finished"))
        y = y + row_h
        -- the checkboxes: a minute's session on those days; on the shelves
        local function checkbox(id_, on, text)
            local bs = px(44)
            local by = y + floor((mark_h - bs) / 2) - px(10)
            c:frame(pad, by, bs, bs, px(8), max(2, px(3)), tone.fg, on and tone.fg or tone.bg)
            if on then
                c:polyline({ pad + bs * 0.22, by + bs * 0.52, pad + bs * 0.42, by + bs * 0.72, pad + bs * 0.8, by + bs * 0.28 },
                    max(2, px(5)), tone.bg)
            end
            c:label(text, px(25), pad + bs + px(20), by + bs / 2, { valign = "mid", max_w = w - 2 * pad - bs - px(20) })
            c:region(id_, pad, by - px(10), w - 2 * pad, bs + px(20))
            y = y + mark_h
        end
        checkbox("mark", f.mark, T("Add a 1-minute, 1-page session on the start and finish days"))
        checkbox("shelf", f.shelf, T("Also put it on my shelves (as a small EPUB)"))
        -- its sessions: the latest few, all of them a tap away, and + Add
        c:label(T("Sessions") .. (#f.sessions > 0 and ("  \xC2\xB7  " .. #f.sessions) or ""), px(22), pad, y,
            { bold = true, caps = true, color = muted })
        local ry = y + px(44)
        for k = 1, n_shown do
            local x = f.sessions[k]
            c:rrect(pad, ry, w - 2 * pad, srow_h - px(10), px(18), fill)
            c:label(sessionText(x), px(26), pad + px(22), ry + (srow_h - px(10)) / 2,
                { valign = "mid", max_w = w - 2 * pad - px(80) })
            -- (a chevron: tap to change it)
            local cx, cy = w - pad - px(30), ry + (srow_h - px(10)) / 2
            c:polyline({ cx - px(6), cy - px(12), cx + px(6), cy, cx - px(6), cy + px(12) }, max(2, px(3)), muted)
            c:region("sess:" .. k, pad, ry, w - 2 * pad, srow_h - px(10))
            ry = ry + srow_h
        end
        if #f.sessions > SHOWN then
            c:label(A.tr(T("Show all %1"), #f.sessions), px(24), pad + px(22), ry + px(22),
                { bold = true, valign = "mid", color = accent })
            c:region("sess_all", pad, ry, w - 2 * pad, px(48))
            ry = ry + px(56)
        end
        local ah = px(72)
        c:frame(pad, ry + px(6), w - 2 * pad, ah, ah / 2, max(2, px(3)), tone.fg, tone.bg)
        c:label("+ " .. T("Add a session"), px(26), w / 2, ry + px(6) + ah / 2,
            { bold = true, anchor = "c", valign = "mid", max_w = w - 2 * pad - px(30) })
        c:region("sess_add", pad, ry + px(6), w - 2 * pad, ah)
        y = y + sess_h
        -- Cancel, Save
        c:rect(pad, y, w - 2 * pad, max(1, px(2)), rule)
        local acts = { { "cancel", T("Cancel") }, { "save", book and T("Save") or T("Add the book"), main = true } }
        local agap = px(16)
        local bw = (w - 2 * pad - (#acts - 1) * agap) / #acts
        local bh = px(72)
        for k, a in ipairs(acts) do
            local bx = floor(pad + (k - 1) * (bw + agap))
            local byy = y + floor((act_h - bh) / 2)
            c:frame(bx, byy, floor(bw), bh, bh / 2, max(2, px(3)), tone.fg, a.main and tone.fg or tone.bg)
            c:label(a[2], px(26), bx + bw / 2, byy + bh / 2, { bold = true, anchor = "c", valign = "mid",
                color = a.main and tone.bg or tone.fg, max_w = bw - px(24) })
            c:region(a[1], bx, byy, floor(bw), bh)
        end
        return c
    end
    local view
    local function clean(v) v = tostring(v or ""):match("^%s*(.-)%s*$"); return v ~= "" and v or nil end
    local function textInput(title, current, on_ok, o2)
        o2 = o2 or {}
        local InputDialog = require("ui/widget/inputdialog")
        local dlg
        dlg = InputDialog:new{
            title = title, input = current and tostring(current) or "", input_hint = o2.hint,
            input_type = o2.number and "number" or nil, allow_newline = o2.multi, modal = true,
            buttons = { {
                { text = T("Cancel"), id = "close", callback = function() UIManager:close(dlg) end },
                { text = T("Set"), is_enter_default = not o2.multi, callback = function()
                    local v = dlg:getInputText()
                    UIManager:close(dlg)
                    on_ok(v)
                    view:refresh()
                end },
            } },
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end
    local function pickDate(title, current, on_ok)
        local y, m, d = A.parseYmd(current or os.date("%Y-%m-%d"))
        local ok, DateTimeWidget = pcall(require, "ui/widget/datetimewidget")
        if ok then
            UIManager:show(DateTimeWidget:new{ year = y, month = m, day = d, modal = true,
                ok_text = T("Set"), title_text = title,
                callback = function(t)
                    local day = parseDay(string.format("%04d-%02d-%02d", t.year, t.month, t.day))
                    if day then on_ok(day) end
                    view:refresh()
                end })
        else
            textInput(title, current, function(v) local day = parseDay(v); if day then on_ok(day) end end, { hint = "2026-12-24" })
        end
    end
    local function pickPicture()
        local ok, PathChooser = pcall(require, "ui/widget/pathchooser")
        if not ok then return end
        local home = G_reader_settings and G_reader_settings:readSetting("home_dir") or "/"
        S.chooseFile({
            select_directory = false, select_file = true, path = home, modal = true,
            title = T("Tap a picture to use it"),
            file_filter = function(fp)
                local l = tostring(fp):lower()
                return l:match("%.png$") or l:match("%.jpe?g$") or l:match("%.gif$") or l:match("%.webp$") or l:match("%.svg$")
            end,
            onConfirm = function(fp)
                local dest, why = D.copyCover(id, fp)
                if not dest then
                    UIManager:show(InfoMessage:new{ text = T("The picture couldn't be used") .. (why and (": " .. why) or ""), timeout = 2 })
                    return
                end
                dropPending()
                f.cover = dest
                view:refresh()
            end,
        })
    end
    local function save()
        if not f.title then
            UIManager:show(InfoMessage:new{ text = T("Give it a title first"), timeout = 2 })
            return false
        end
        if f.start and f.finish and f.finish < f.start then
            UIManager:show(InfoMessage:new{ text = T("The finish date is before the start date"), timeout = 3 })
            return false
        end
        local b = {}
        for k, v in pairs(book or {}) do b[k] = v end
        b.id, b.title, b.author, b.pages = id, f.title, f.author, f.pages
        b.genre, b.description, b.start, b.finish, b.cover = f.genre, f.description, f.start, f.finish, f.cover
        D.saveAddedBook(b)
        if orig_cover and orig_cover ~= f.cover then os.remove(orig_cover) end
        D.forgetCover("added:" .. tostring(id))
        -- its sessions, with its title
        for rid in pairs(removed) do D.removeSession(rid) end
        local shelf_wanted = f.shelf
        -- the minute's sessions on its start and finish days: made again
        b.mark_days = f.mark or nil
        D.saveAddedBook(b)
        A.set("mark_days_default", f.mark or nil)
        for _, x in ipairs(D.sessionsOf({ added = id, title = b.title })) do
            if x.auto then D.removeSession(x.id) end
        end
        if f.mark then
            local today = os.date("%Y-%m-%d")
            local has = {}
            for _, x in ipairs(f.sessions) do if x.day then has[x.day] = true end end
            for _, day in ipairs{ f.start, f.finish } do
                if day and day <= today and not has[day] then
                    has[day] = true
                    D.saveSession({ id = "auto-" .. tostring(id) .. "-" .. day, auto = true,
                        book = { added = id, title = b.title, author = b.author, pages = b.pages },
                        day = day, at = "12:00", secs = 60, pages = 1 })
                end
            end
        end
        for _, x in ipairs(f.sessions) do
            x.book = { added = id, title = b.title, author = b.author, pages = b.pages }
            D.saveSession(x)
        end
        -- on the shelves: its EPUB written (again), or taken away
        A.set("shelf_default", shelf_wanted or nil)
        if shelf_wanted then
            local fp, why = D.shelfWrite(b)
            if not fp then
                UIManager:show(InfoMessage:new{ text = T("It couldn't be put on the shelves") .. (why and (": " .. why) or ""), timeout = 3 })
            end
            D.saveAddedBook(b)
        elseif b.shelf then
            D.shelfRemove(b)
            D.saveAddedBook(b)
        end
        D.booksChanged()
        return b
    end
    -- (a session added or changed here waits for Save, like the rest)
    local function formSession(e)
        local bk = { added = id, title = f.title or T("New book"), author = f.author, pages = f.pages }
        S.sessionForm(ctx, bk, e, function() view:refresh() end, {
            hold = function(x)
                local put = false
                for k, y in ipairs(f.sessions) do if y.id == x.id then f.sessions[k] = x; put = true end end
                if not put then f.sessions[#f.sessions + 1] = x end
                sortSessions()
                -- the first session sets when you started, if it's earlier
                if x.day and (not f.start or x.day < f.start) then f.start = x.day end
            end,
            drop = function(x)
                for k, y in ipairs(f.sessions) do if y.id == x.id then table.remove(f.sessions, k); break end end
                removed[x.id] = true
            end,
        })
    end
    local function pageOf(b)
        local yrs = {}
        local y = A.parseYmd(b.finish or b.start or os.date("%Y-%m-%d"))
        if y then yrs[y] = true end
        return { title = b.title, author = b.author, added = b.id, pages = b.pages, years = yrs }
    end
    local function onTap(self, region)
        if region == "cover" then
            if not f.cover then return pickPicture() end
            -- (over the form, so modal too)
            local ButtonDialog = require("ui/widget/buttondialog")
            local bd
            bd = ButtonDialog:new{ title = T("Cover"), modal = true, buttons = {
                { { text = T("Choose another picture") .. ELLIPSIS, callback = function() UIManager:close(bd); pickPicture() end } },
                { { text = T("Remove the picture"), callback = function()
                    UIManager:close(bd)
                    dropPending()
                    f.cover = nil
                    view:refresh()
                end } },
                { { text = T("Cancel"), callback = function() UIManager:close(bd) end } },
            } }
            UIManager:show(bd)
            return
        elseif region == "title" then
            return textInput(T("Title"), f.title, function(v) f.title = clean(v) end)
        elseif region == "author" then
            return textInput(T("Author"), f.author, function(v) f.author = clean(v) end)
        elseif region == "pages" then
            return textInput(T("Pages"), f.pages, function(v)
                local n = tonumber((tostring(v or ""):gsub("[%s,%.]", "")))
                f.pages = n and n > 0 and math.floor(n) or nil
            end, { number = true })
        elseif region == "genre" then
            return textInput(T("Genre"), f.genre, function(v) f.genre = clean(v) end, { hint = T("Fantasy, Romance") })
        elseif region == "description" then
            return textInput(T("Description"), f.description, function(v) f.description = clean(v) end, { multi = true })
        elseif region == "status:reading" then f.finish = nil
        elseif region == "status:finished" then f.finish = f.finish or os.date("%Y-%m-%d")
        elseif region == "start" then
            return pickDate(T("Started"), f.start, function(v) f.start = v end)
        elseif region == "finish" then
            return pickDate(T("Finished"), f.finish, function(v) f.finish = v end)
        elseif region == "sess_add" or region:match("^sess:%d+$") then
            local k = tonumber(region:match("^sess:(%d+)$"))
            return formSession(k and f.sessions[k] or nil)
        elseif region == "sess_all" then
            local ButtonDialog = require("ui/widget/buttondialog")
            local bd
            local rows = {}
            for k, x in ipairs(f.sessions) do
                rows[#rows + 1] = { { text = sessionText(x), callback = function()
                    UIManager:close(bd)
                    formSession(f.sessions[k])
                end } }
            end
            rows[#rows + 1] = { { text = T("Close"), callback = function() UIManager:close(bd) end } }
            bd = ButtonDialog:new{ title = T("Sessions"), modal = true, buttons = rows }
            UIManager:show(bd)
            return
        elseif region == "mark" then f.mark = not f.mark
        elseif region == "shelf" then f.shelf = not f.shelf
        elseif region == "start_clear" then f.start = nil
        elseif region == "finish_clear" then f.finish = nil
        elseif region == "cancel" then
            dropPending()
            self:close()
            if back then back() end
            return
        elseif region == "save" then
            local b = save()
            if not b then return end
            self._saved = true
            self:close()
            if o.then_log then
                S.sessionForm(ctx, pageOf(b), nil, back, { day = o.log_day })
            elseif book then
                if back then back() end
            else
                S.bookPage(ctx, pageOf(b), back)
            end
            return
        end
        self:refresh()
    end
    view = sheet{
        w_share = 0.86, h_share = 0.62,
        draw = draw,
        on_tap = onTap,
        on_close = function(self) if not self._saved then dropPending() end end,
    }
    view.form = f
    return view
end

-- a book read elsewhere: the form above, new
function S.addBook(ctx, back, o)
    o = o or {}
    return S.bookForm(ctx, nil, { back = back, then_log = o.then_log, log_day = o.log_day })
end

--- The shelf copy of a book added by hand (its path), or nil.
function S.shelfOf(b)
    if not (b and b.added) then return nil end
    for _, ab in ipairs(D.addedBooks()) do
        if tostring(ab.id) == tostring(b.added) then return ab.shelf end
    end
end

--- A book added by hand, to change on the same form.
function S.bookDetails(ctx, b, back)
    local book
    for _, a in ipairs(D.addedBooks()) do if tostring(a.id) == tostring(b.added) then book = a end end
    if not book then return back and back() end
    return S.bookForm(ctx, book, { back = function()
        for _, a in ipairs(D.addedBooks()) do
            if tostring(a.id) == tostring(book.id) then b.title, b.author, b.pages = a.title, a.author, a.pages end
        end
        if back then back() end
    end })
end

-- the list: o = { sort = "az" | "recent", year = nil | y }
function S.yourBooksMenu(ctx, o)
    o = o or { sort = "recent" }
    local Menu = require("ui/widget/menu")
    local UIManager = require("ui/uimanager")
    local Screen = A.screen()
    local all = D.yourBooks()
    local function again() S.yourBooksMenu(ctx, o) end
    -- the years there are
    local years_set = {}
    for _, b in ipairs(all) do for y in pairs(b.years or {}) do years_set[y] = true end end
    local years = {}
    for y in pairs(years_set) do years[#years + 1] = y end
    table.sort(years, function(a, b) return a > b end)
    -- which books: on this device, added by hand, or no longer on it
    local function kind(b) return b.added and "added" or (b.fp and "device") or "gone" end
    local shown = {}
    for _, b in ipairs(all) do
        if (not o.year or (b.years and b.years[o.year])) and (not o.show or kind(b) == o.show) then shown[#shown + 1] = b end
    end
    if o.sort == "az" then
        A.sortByTitle(shown, function(b) return b.title or "" end, 1)
    else
        table.sort(shown, function(a, b) return (a.last or 0) > (b.last or 0) end)
    end
    local menu
    local items = {
        { text = "+ " .. T("Add a book") .. ELLIPSIS, callback = function()
            UIManager:close(menu)
            S.addBook(ctx, again)
        end },
        { text = "+ " .. T("Log a session") .. ELLIPSIS, callback = function()
            UIManager:close(menu)
            S.logSession(ctx, again)
        end },
        { text = T("Sort") .. ": " .. (o.sort == "az" and T("A to Z") or T("Most recent first")), callback = function()
            UIManager:close(menu)
            o.sort = (o.sort == "az") and "recent" or "az"
            again()
        end },
        { text = T("Year") .. ": " .. (o.year and tostring(o.year) or T("All years")), callback = function()
            UIManager:close(menu)
            local ButtonDialog = require("ui/widget/buttondialog")
            local d
            local rows, line = {}, {}
            local function pick(y) return function() UIManager:close(d); o.year = y; again() end end
            rows[1] = { { text = T("All years"), callback = pick(nil) } }
            for _, y in ipairs(years) do
                line[#line + 1] = { text = tostring(y), callback = pick(y) }
                if #line == 4 then rows[#rows + 1] = line; line = {} end
            end
            if #line > 0 then rows[#rows + 1] = line end
            rows[#rows + 1] = { { text = T("Cancel"), callback = function() UIManager:close(d); again() end } }
            d = ButtonDialog:new{ title = T("Year"), title_align = "center", buttons = rows }
            UIManager:show(d)
        end },
    }
    local SHOW = { device = T("On this device"), added = T("Added by hand"), gone = T("No longer on the device") }
    items[#items + 1] = { text = T("Show") .. ": " .. (SHOW[o.show] or T("All books")), separator = true, callback = function()
        UIManager:close(menu)
        local ButtonDialog = require("ui/widget/buttondialog")
        local d
        local function pick(v) return function() UIManager:close(d); o.show = v; again() end end
        local n = { device = 0, added = 0, gone = 0 }
        for _, b in ipairs(all) do n[kind(b)] = n[kind(b)] + 1 end
        local rows = { { { text = T("All books") .. " (" .. #all .. ")", callback = pick(nil) } } }
        for _, k in ipairs{ "device", "added", "gone" } do
            rows[#rows + 1] = { { text = SHOW[k] .. " (" .. n[k] .. ")", callback = pick(k) } }
        end
        rows[#rows + 1] = { { text = T("Cancel"), callback = function() UIManager:close(d); again() end } }
        d = ButtonDialog:new{ title = T("Show"), title_align = "center", buttons = rows }
        UIManager:show(d)
    end }
    for _, b in ipairs(shown) do
        local marks = {}
        local dset = datesOf(b)
        if dset.start or dset.finish then marks[#marks + 1] = "\xE2\x9C\x8E" end
        if D.isHidden(b) then marks[#marks + 1] = T("hidden") end
        if b.added then marks[#marks + 1] = T("added") elseif not b.fp then marks[#marks + 1] = T("not on device") end
        items[#items + 1] = {
            text = (b.title or "?") .. (#marks > 0 and ("  \xC2\xB7  " .. table.concat(marks, " \xC2\xB7 ")) or ""),
            mandatory = b.author,
            callback = function()
                UIManager:close(menu)
                S.bookPage(ctx, b, again)
            end,
        }
    end
    menu = Menu:new{
        title = T("Your books") .. " (" .. #shown .. ")",
        item_table = items,
        width = Screen:getWidth(), height = Screen:getHeight(),
        covers_fullscreen = true, is_borderless = true, is_popout = false,
    }
    UIManager:show(menu)
    return menu
end
-- ─── full-screen pages: Your books, Past reading sessions ────────────────
-- What both draw: a heading with an X, a row of buttons, ‹ Page x of n ›.
S.page = {}
function S.page.px(w)
    local s = w / 1000
    return function(v) return math.max(1, math.floor(v * s + 0.5)) end
end
function S.page.head(c, w, px, tone, title, sub)
    local floor, max = math.floor, math.max
    local pad, hh = px(40), px(116)
    local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
    local t = c:text(title, px(42), { bold = true, color = tone.fg, max_w = w - 2 * pad - px(260) })
    c:put(t, pad, floor((hh - t.h) / 2))
    if sub then
        c:label(sub, px(28), pad + t.w + px(20), hh / 2, { valign = "mid", color = muted, max_w = px(220) })
    end
    local xr = px(22)
    local xc, yc = w - pad - xr, hh / 2
    local lw = max(2, px(4))
    c:polyline({ xc - xr, yc - xr, xc + xr, yc + xr }, lw, tone.fg)
    c:polyline({ xc - xr, yc + xr, xc + xr, yc - xr }, lw, tone.fg)
    c:region("close", xc - xr * 3, 0, xr * 6, hh)
    c:rect(0, hh - 1, w, max(1, px(2)), A.mix(tone.fg, tone.bg, 0.8))
    return hh
end
-- a round-ended button; o = { filled, caret (it opens a choice) }
function S.page.pill(c, px, tone, id, x, y, w, h, text, o)
    o = o or {}
    local max = math.max
    local fg = o.filled and tone.bg or tone.fg
    c:frame(x, y, w, h, h / 2, max(2, px(3)), tone.fg, o.filled and tone.fg or tone.bg)
    local room = w - px(36) - (o.caret and px(30) or 0)
    c:label(text, px(24), x + w / 2 - (o.caret and px(14) or 0), y + h / 2,
        { bold = true, anchor = "c", valign = "mid", color = fg, max_w = room })
    if o.caret then
        local cx, cy, a = x + w - px(34), y + h / 2, px(8)
        c:polyline({ cx - a, cy - a / 2, cx, cy + a / 2, cx + a, cy - a / 2 }, max(2, px(3)), fg)
    end
    c:region(id, x, y, w, h)
end
function S.page.pager(c, w, y, h, px, tone, page, pages)
    local max = math.max
    local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
    c:rect(0, y, w, max(1, px(2)), A.mix(tone.fg, tone.bg, 0.8))
    local pad, r = px(40), px(36)
    local cy = y + h / 2
    for _, b in ipairs{ { "prev", pad + r, -1, page > 1 }, { "next", w - pad - r, 1, page < pages } } do
        local col = b[4] and tone.fg or A.mix(tone.fg, tone.bg, 0.7)
        c:frame(b[2] - r, cy - r, 2 * r, 2 * r, r, max(2, px(3)), col, tone.bg)
        local a = px(13)
        c:polyline({ b[2] - b[3] * a * 0.5, cy - a, b[2] + b[3] * a * 0.5, cy, b[2] - b[3] * a * 0.5, cy + a }, max(2, px(4)), col)
        if b[4] then c:region(b[1], b[2] - r - px(30), y, 2 * r + px(60), h) end
    end
    c:label(A.tr(T("Page %1 of %2"), page, pages), px(26), w / 2, cy, { anchor = "c", valign = "mid", color = muted })
end
-- a choice over the page (modal, so it shows on top)
function S.page.choose(title, options, current, on_pick)
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local d
    local rows, line = {}, {}
    for _, op in ipairs(options) do
        local b = { text = (op[1] == current and "\xE2\x9C\x93 " or "") .. op[2], callback = function() UIManager:close(d); on_pick(op[1]) end }
        if options.cols then
            line[#line + 1] = b
            if #line == options.cols then rows[#rows + 1] = line; line = {} end
        else
            rows[#rows + 1] = { b }
        end
    end
    if #line > 0 then rows[#rows + 1] = line end
    rows[#rows + 1] = { { text = T("Cancel"), callback = function() UIManager:close(d) end } }
    d = ButtonDialog:new{ title = title, title_align = "center", modal = true, buttons = rows }
    UIManager:show(d)
    return d
end

--- Your books: every book you've read, deleted ones too, and the ones added
--- by hand, as covers; sorted, one year's, or one kind (on this device,
--- added by hand, no longer on it). A cover opens its book's page.
function S.yourBooks(ctx, o)
    o = o or { sort = "recent" }
    o.page = o.page or 1
    local sheet = A.sheet and A.sheet()
    if not sheet then return S.yourBooksMenu(ctx, o) end
    local floor, max, min = math.floor, math.max, math.min
    local tone = A.tone("ink")
    local function again() S.yourBooks(ctx, o) end
    local function kind(b) return b.added and "added" or (b.fp and "device") or "gone" end
    local SHOW = { device = T("On this device"), added = T("Added by hand"), gone = T("No longer on the device") }
    local all, years, shown
    local function gather()
        all = D.yourBooks()
        local set = {}
        for _, b in ipairs(all) do for y in pairs(b.years or {}) do set[y] = true end end
        years = {}
        for y in pairs(set) do years[#years + 1] = y end
        table.sort(years, function(a, b) return a > b end)
        shown = {}
        for _, b in ipairs(all) do
            if (not o.year or (b.years and b.years[o.year])) and (not o.show or kind(b) == o.show) then shown[#shown + 1] = b end
        end
        if o.sort == "az" then
            A.sortByTitle(shown, function(b) return b.title or "" end, 1)
        else
            table.sort(shown, function(a, b) return (a.last or 0) > (b.last or 0) end)
        end
    end
    gather()
    local view
    local function draw(self, w)
        local h = self.page_h or A.screen():getHeight()
        local px = S.page.px(w)
        local pad = px(40)
        local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
        local c = A.canvas{ w = w, h = h, tone = tone, radius = 0, border_w = 0 }
        local y = S.page.head(c, w, px, tone, T("Your books"), tostring(#shown))
        -- Sort, Year, Show, + Add a book
        local bh, gap = px(76), px(16)
        local by = y + px(24)
        local add_w = px(236)
        local cw = floor((w - 2 * pad - add_w - 3 * gap) / 3)
        S.page.pill(c, px, tone, "sort", pad, by, cw, bh, o.sort == "az" and T("A to Z") or T("Most recent"), { caret = true })
        S.page.pill(c, px, tone, "year", pad + cw + gap, by, cw, bh, o.year and tostring(o.year) or T("All years"), { caret = true })
        S.page.pill(c, px, tone, "show", pad + 2 * (cw + gap), by, cw, bh, SHOW[o.show] or T("All books"), { caret = true })
        S.page.pill(c, px, tone, "add", w - pad - add_w, by, add_w, bh, "+ " .. T("Add a book"), { filled = true })
        y = by + bh + px(30)
        -- the covers: as many rows as fit
        local foot_h = px(116)
        local area = h - foot_h - y - px(18)
        local cols = w > h and 7 or 5
        local cgap, rgap = px(24), px(26)
        local cell_w = floor((w - 2 * pad - (cols - 1) * cgap) / cols)
        local cov_h = floor(cell_w * 1.5)
        local t_px, s_px = px(22), px(19)
        local text_h = px(16) + floor(t_px * 2.9) + floor(s_px * 1.7)
        local cell_h = cov_h + text_h
        local rows = max(1, floor((area + rgap) / (cell_h + rgap)))
        -- (most of another row's room left: one more row, the covers a little smaller)
        local left = area + rgap - rows * (cell_h + rgap)
        if left > (cell_h + rgap) * 0.3 then
            rows = rows + 1
            cell_h = floor((area + rgap) / rows) - rgap
            cov_h = cell_h - text_h
        end
        local cov_w = math.min(cell_w, floor(cov_h * 2 / 3))
        local per = cols * rows
        local pages = max(1, math.ceil(#shown / per))
        o.page = min(max(1, o.page), pages)
        self.per, self.pages = per, pages
        if #shown == 0 then
            c:label(T("No books here"), px(30), w / 2, y + area / 2, { anchor = "c", valign = "mid", color = muted })
        end
        local first = (o.page - 1) * per
        for k = 1, per do
            local i = first + k
            local b = shown[i]
            if not b then break end
            local col, row = (k - 1) % cols, floor((k - 1) / cols)
            local x = pad + col * (cell_w + cgap)
            local cy = y + row * (cell_h + rgap)
            local fp = b.fp or (b.added and ("added:" .. tostring(b.added))) or nil
            c:cover(fp, x + floor((cell_w - cov_w) / 2), cy, cov_w, cov_h, { title = b.title, edge = tone.border or tone.fg })
            local t = c:textbox(b.title or "?", t_px, cell_w, 2, { bold = true })
            c:put(t, x, cy + cov_h + px(10))
            -- under it: added, deleted or hidden, or else its author
            local tags = {}
            if b.added then tags[#tags + 1] = T("Added") elseif not b.fp then tags[#tags + 1] = T("Not on device") end
            if D.isHidden(b) then tags[#tags + 1] = T("Hidden") end
            local sub = #tags > 0 and table.concat(tags, " \xC2\xB7 ") or b.author
            if sub then
                c:label(sub, s_px, x, cy + cov_h + px(10) + t.h + px(2),
                    { color = #tags > 0 and (tone.accent or tone.fg) or muted, bold = #tags > 0, max_w = cell_w })
            end
            c:region("book:" .. i, x, cy, cell_w, cell_h)
        end
        S.page.pager(c, w, h - foot_h, foot_h, px, tone, o.page, pages)
        return c
    end
    local function turn(n)
        local p = min(max(1, o.page + n), view.pages or 1)
        if p ~= o.page then o.page = p; view:refresh() end
    end
    view = sheet{
        full = true, draw = draw,
        on_swipe = function(_, dir)
            if dir == "west" then turn(1) elseif dir == "east" then turn(-1) end
        end,
        on_tap = function(self, region)
            local i = tonumber(region:match("^book:(%d+)$"))
            if i and shown[i] then
                self:close()
                return S.bookPage(ctx, shown[i], again)
            elseif region == "prev" then return turn(-1)
            elseif region == "next" then return turn(1)
            elseif region == "add" then
                self:close()
                return S.addBook(ctx, again)
            elseif region == "sort" then
                S.page.choose(T("Sort"), { { "recent", T("Most recent") }, { "az", T("A to Z") } }, o.sort == "az" and "az" or "recent",
                    function(v) o.sort = v; o.page = 1; gather(); view:refresh() end)
            elseif region == "year" then
                local opts = { { false, T("All years") }, cols = 3 }
                for _, y in ipairs(years) do opts[#opts + 1] = { y, tostring(y) } end
                S.page.choose(T("Year"), opts, o.year or false,
                    function(v) o.year = v or nil; o.page = 1; gather(); view:refresh() end)
            elseif region == "show" then
                local n = { device = 0, added = 0, gone = 0 }
                for _, b in ipairs(all) do n[kind(b)] = n[kind(b)] + 1 end
                local opts = { { false, T("All books") .. " (" .. #all .. ")" } }
                for _, k in ipairs{ "device", "added", "gone" } do opts[#opts + 1] = { k, SHOW[k] .. " (" .. n[k] .. ")" } end
                S.page.choose(T("Show"), opts, o.show or false,
                    function(v) o.show = v or nil; o.page = 1; gather(); view:refresh() end)
            end
        end,
    }
    view.shown = shown
    return view
end

--- Past reading sessions: every sitting, KOReader's and the ones logged by
--- hand, under each day's heading (with the day's time and pages), or the
--- longest first; each with its book's cover. A logged one opens to change
--- it; another opens its book's page.
function S.pastSessions(ctx, o)
    o = o or { sort = "recent" }
    o.page = o.page or 1
    local sheet = A.sheet and A.sheet()
    if not sheet then return S.pastSessionsMenu(ctx, o) end
    local UIManager = require("ui/uimanager")
    local floor, max, min = math.floor, math.max, math.min
    local tone = A.tone("ink")
    local function again() S.pastSessions(ctx, o) end
    -- (a copy: it's sorted here, and the list is kept for everyone)
    local list = {}
    for k, x in ipairs(D.pastSessions()) do list[k] = x end
    local function sortList()
        if o.sort == "time" then
            table.sort(list, function(p, q) if p.secs ~= q.secs then return p.secs > q.secs end return p.start > q.start end)
        else
            table.sort(list, function(p, q) return p.start > q.start end)
        end
    end
    sortList()
    -- each day's time and pages
    local totals = {}
    for _, x in ipairs(list) do
        local day = os.date("%Y-%m-%d", x.start)
        local t = totals[day] or { secs = 0, pages = 0 }
        t.secs, t.pages = t.secs + x.secs, t.pages + x.pages
        totals[day] = t
    end
    local function dur(secs)
        local hh, mm = floor(secs / 3600), floor(secs % 3600 / 60)
        if hh > 0 then return A.tr(T("%1 h %2 m"), hh, mm) end
        return A.tr(T("%1 m"), max(mm, secs > 0 and 1 or 0))
    end
    local this_year = os.date("%Y")
    local function dayName(day, long)
        local y, m, d = A.parseYmd(day)
        local t = os.time{ year = y, month = m, day = d, hour = 12 }
        local s = A.date(long and "%A" or "%a", t) .. " " .. d .. " " .. A.date(long and "%B" or "%b", t)
        if tostring(y) ~= this_year then s = s .. " " .. y end
        return s
    end
    local fps = {}
    local function coverOf(x)
        if x.logged then
            local bk = x.logged.book or {}
            return bk.fp or (bk.added and ("added:" .. tostring(bk.added))) or nil
        end
        if not x.md5 then return nil end
        if fps[x.md5] == nil then fps[x.md5] = D.fileForBook(x.md5, x.title) or false end
        return fps[x.md5] or nil
    end
    -- the pages: rows that fit, a day's heading again at the top of a page
    local function paginate(day_h, row_h, avail)
        local pages, cur, used, last = {}, {}, 0, nil
        for i, x in ipairs(list) do
            local day = os.date("%Y-%m-%d", x.start)
            local head = o.sort ~= "time" and (day ~= last or #cur == 0)
            if #cur > 0 and used + row_h + (head and day_h or 0) > avail then
                pages[#pages + 1] = cur
                cur, used = {}, 0
                head = o.sort ~= "time"
            end
            if head then cur[#cur + 1] = { day = day }; used = used + day_h end
            cur[#cur + 1] = { i = i, day = day }
            used = used + row_h
            last = day
        end
        if #cur > 0 then pages[#pages + 1] = cur end
        if #pages == 0 then pages[1] = {} end
        return pages
    end
    local view
    local function draw(self, w)
        local h = self.page_h or A.screen():getHeight()
        local px = S.page.px(w)
        local pad = px(40)
        local muted = tone.muted or A.mix(tone.fg, tone.bg, 0.45)
        local rule = A.mix(tone.fg, tone.bg, 0.85)
        local c = A.canvas{ w = w, h = h, tone = tone, radius = 0, border_w = 0 }
        local y = S.page.head(c, w, px, tone, T("Past reading sessions"), tostring(#list))
        -- Sort, Go to a day, + Log a session
        local bh, gap = px(76), px(16)
        local by = y + px(24)
        local log_w = px(290)
        local cw = floor((w - 2 * pad - log_w - 2 * gap) / 2)
        S.page.pill(c, px, tone, "sort", pad, by, cw, bh, o.sort == "time" and T("Longest first") or T("Most recent first"), { caret = true })
        if o.sort ~= "time" then
            S.page.pill(c, px, tone, "goto", pad + cw + gap, by, cw, bh, T("Go to a day"))
        end
        S.page.pill(c, px, tone, "log", w - pad - log_w, by, log_w, bh, "+ " .. T("Log a session"), { filled = true })
        y = by + bh + px(20)
        local foot_h = px(116)
        local day_h, row_h = px(68), px(104)
        local pages = paginate(day_h, row_h, h - foot_h - y - px(10))
        self.pages_list = pages
        -- gone to a day: the page with it (or the nearest day before it)
        if o.goto_day then
            local at
            for p, pg in ipairs(pages) do
                for _, r in ipairs(pg) do
                    if r.i and r.day <= o.goto_day then at = p; break end
                end
                if at then break end
            end
            o.page = at or #pages
            o.goto_day = nil
        end
        o.page = min(max(1, o.page), #pages)
        if #list == 0 then
            c:label(T("No reading sessions yet"), px(30), w / 2, (y + h - foot_h) / 2, { anchor = "c", valign = "mid", color = muted })
        end
        for k, r in ipairs(pages[o.page]) do
            if not r.i then
                -- the day: its name, and its time and pages
                local t = totals[r.day]
                local right = dur(t.secs) .. (t.pages > 0 and ("  \xC2\xB7  " .. A.plural(tonumber(t.pages) or 0, "page", "pages")) or "")
                local tr = c:text(right, px(24), { color = muted })
                local cy = y + day_h / 2 + px(8)
                c:put(tr, w - pad, cy, "r", "mid")
                c:label(A.upper(dayName(r.day, true)), px(25), pad, cy, { bold = true, valign = "mid",
                    color = tone.fg, max_w = w - 2 * pad - tr.w - px(20) })
                c:rect(pad, y + day_h - px(6), w - 2 * pad, max(2, px(3)), tone.fg)
                y = y + day_h
            else
                local x = list[r.i]
                local th = row_h - px(20)
                local tw = floor(th * 2 / 3)
                c:cover(coverOf(x), pad, y + px(10), tw, th, { title = x.title, edge = tone.border or tone.fg })
                local tx = pad + tw + px(26)
                local tag_w = x.logged and px(120) or 0
                local tt = c:text(x.title or "?", px(26), { bold = true, color = tone.fg, max_w = w - pad - tx - tag_w - px(10) })
                local bits = {}
                if o.sort == "time" then bits[#bits + 1] = dayName(os.date("%Y-%m-%d", x.start)) end
                bits[#bits + 1] = os.date("%H:%M", x.start)
                bits[#bits + 1] = dur(x.secs)
                if x.pages > 0 then bits[#bits + 1] = A.plural(tonumber(x.pages) or 0, "page", "pages") end
                local ts = c:text(table.concat(bits, "  \xC2\xB7  "), px(22), { color = muted, max_w = w - pad - tx })
                local top = y + floor((row_h - tt.h - px(6) - ts.h) / 2)
                c:put(tt, tx, top)
                c:put(ts, tx, top + tt.h + px(6))
                if x.logged then
                    local ph = px(40)
                    c:frame(w - pad - tag_w, top, tag_w, ph, ph / 2, max(1, px(2)), tone.accent or tone.fg, tone.bg)
                    c:label(x.logged.merged and T("Combined") or (x.logged.replaces and T("Changed")) or T("Logged"), px(19), w - pad - tag_w / 2, top + ph / 2, { bold = true, anchor = "c", valign = "mid",
                        color = tone.accent or tone.fg, max_w = tag_w - px(12) })
                end
                local nxt = pages[o.page][k + 1]
                if nxt and nxt.i then c:rect(tx, y + row_h - 1, w - pad - tx, max(1, px(2)), rule) end
                c:region("sess:" .. r.i, 0, y, w, row_h)
                y = y + row_h
            end
        end
        S.page.pager(c, w, h - foot_h, foot_h, px, tone, o.page, #pages)
        return c
    end
    local function turn(n)
        local p = min(max(1, o.page + n), #(view.pages_list or { 1 }))
        if p ~= o.page then o.page = p; view:refresh() end
    end
    view = sheet{
        full = true, draw = draw,
        on_swipe = function(_, dir)
            if dir == "west" then turn(1) elseif dir == "east" then turn(-1) end
        end,
        on_tap = function(self, region)
            local i = tonumber(region:match("^sess:(%d+)$"))
            if i and list[i] then
                self:close()
                return S.sessionActions(ctx, list[i], again)
            elseif region == "prev" then return turn(-1)
            elseif region == "next" then return turn(1)
            elseif region == "log" then
                self:close()
                return S.logSession(ctx, again)
            elseif region == "sort" then
                S.page.choose(T("Sort"), { { "recent", T("Most recent first") }, { "time", T("Longest first") } }, o.sort == "time" and "time" or "recent",
                    function(v) o.sort = v; o.page = 1; sortList(); view:refresh() end)
            elseif region == "goto" then
                local y, m, d = A.parseYmd(os.date("%Y-%m-%d"))
                local ok, DateTimeWidget = pcall(require, "ui/widget/datetimewidget")
                if not ok then return end
                UIManager:show(DateTimeWidget:new{ year = y, month = m, day = d, modal = true,
                    ok_text = T("Go"), title_text = T("Go to a day"),
                    callback = function(t)
                        o.goto_day = string.format("%04d-%02d-%02d", t.year, t.month, t.day)
                        view:refresh()
                    end })
            end
        end,
    }
    view.list = list
    return view
end

-- (the name it had before)
S.pickBookForDates = function(ctx) return S.yourBooks(ctx) end

-- what counts as finished, on the cards that count finished books: one row
-- that opens both settings (they're shared with Tools > Your reading)
local FINISHED_BY = { marked = T("Marked finished"), read = T("Read to the end"), either = T("Either") }
local function finishedRow(api, ctx)
    local label = T("What counts as finished")
    local shown = FINISHED_BY[A.get("finished_by", "marked")] or FINISHED_BY.marked
    local row = { { text = label .. ": " .. shorten(shown, 24) .. ELLIPSIS, callback = function()
        api.close()
        S.open(ctx, label, function(sub)
            local rows = { S.finishedRows(sub, ctx) }
            rows[#rows + 1] = { { text = T("Back"), callback = function() sub.close(); api.again() end } }
            return rows
        end)
    end } }
    -- as a menu: the two settings one level down
    row._sui = { kind = "submenu", label = label, rows_fn = function() return { S.finishedRows(api, ctx) } end }
    row._part = 1
    return row
end
for _, name in ipairs{ "goal", "finished", "year_covers", "finish_speed" } do
    local own = ROWS[name]
    ROWS[name] = function(env, api, ctx)
        local rows = own and own(env, api, ctx) or {}
        rows[#rows + 1] = finishedRow(api, ctx)
        return rows
    end
end

-- the chart look, on every card with a chart
for _, name in ipairs{ "year_time", "month_chart", "when_read", "week", "compare", "year_chart", "challenge" } do
    local own = ROWS[name]
    ROWS[name] = function(env, api, ctx)
        local rows = own and own(env, api, ctx) or {}
        local h1, r1 = chartLook(api, ctx)
        rows[#rows + 1] = h1
        rows[#rows + 1] = r1
        return rows
    end
end

-- (menu builders follow: settings_menu)

return S
