--[[
Duplicate modules: more than one of a card, each with settings of its own.

Tools > Reading Log > Duplicate modules sets how many of each:

  Quote of the day  1 to 4 (4 as it comes: Quote of the day 2, 3 and 4 were
                    always there)
  Book club         1 to 4 (1 as it comes): a club per card, each with its
                    collection, its book each month, its title and look
  Decades           1 to 4 (1 as it comes): a collection per card

A copy is the same card under its own name ("bookclub2"), so everything it
keeps (its collection, its picks, its title) is its own: a card's settings
are stored under its name. Only as many as chosen are offered in the card
lists (Dashboard pages, Simple UI, Bookshelf), so the lists don't grow for
those who never use them; the rest still draw where they were placed. The
lists are read when KOReader starts, so a change needs a restart.
]]

local A = ...
local T = A._
local P = A.panels
local S = A.S

--- Sorts list[from..] A to Z by title(item): case ignored, numbers in
--- order ("Book club" < "Book club 2" < "Book club 10").
function A.sortByTitle(list, title, from)
    from = from or 1
    local key = {}
    for i = from, #list do
        local t = tostring(title(list[i]) or ""):lower()
        key[list[i]] = t:gsub("%d+", function(d) return ("%08d"):format(tonumber(d)) end)
    end
    local part = {}
    for i = from, #list do part[#part + 1] = list[i] end
    table.sort(part, function(a, b) return key[a] < key[b] end)
    for i, v in ipairs(part) do list[from + i - 1] = v end
    return list
end

A.DUPES = {
    { base = "quote", max = 4, default = 4, label = T("Quote of the day") },
    { base = "bookclub", max = 4, default = 1, label = T("Book club"), title = T("Book club %1") },
    { base = "decades", max = 4, default = 1, label = T("Decades"), title = T("Decades %1") },
}
local BY_BASE = {}
for _, d in ipairs(A.DUPES) do BY_BASE[d.base] = d end

--- How many of a card are offered (1 .. max).
function A.dupCount(base)
    local d = BY_BASE[base]
    if not d then return 1 end
    local ok, v = pcall(A.get, "dup_" .. base, d.default)
    v = ok and tonumber(v) or d.default
    return math.max(1, math.min(d.max, math.floor(v or d.default)))
end

-- The copies themselves: all of them exist (a copy already on a page keeps
-- drawing when the count goes down), named base2 .. baseN.
for _, d in ipairs(A.DUPES) do
    if d.title and P[d.base] then
        for n = 2, d.max do
            local name = d.base .. n
            if not P[name] then
                P[name] = setmetatable({ title = A.tr(d.title, n) }, { __index = P[d.base] })
                if S.ROWS[d.base] then S.ROWS[name] = S.ROWS[d.base] end
                if A.DASH_WEIGHT then A.DASH_WEIGHT[name] = A.DASH_WEIGHT[d.base] end
            end
        end
    end
end

-- Is this card offered with the counts chosen?
local function offered(name)
    for _, d in ipairs(A.DUPES) do
        local n = tonumber(name:match("^" .. d.base .. "(%d)$"))
        if n then return n <= A.dupCount(d.base) end
    end
    return true
end
A.dupOffered = offered

-- A card list with the copies chosen (each after its first) and without
-- those not chosen.
local function withCopies(list)
    if type(list) ~= "table" then return list end
    local out, seen = {}, {}
    for _, name in ipairs(list) do
        if offered(name) and not seen[name] then out[#out + 1] = name; seen[name] = true end
        local d = BY_BASE[name]
        if d and d.title then
            for n = 2, A.dupCount(d.base) do
                local copy = d.base .. n
                if not seen[copy] then out[#out + 1] = copy; seen[copy] = true end
            end
        end
    end
    return out
end
A.DASH_CARDS = withCopies(A.DASH_CARDS)
if A.MODULE_ORDER then A.MODULE_ORDER = withCopies(A.MODULE_ORDER) end

--- Bookshelf's module files: the cards a base offers ({} for none).
function A.dupModules(base)
    local out = {}
    if offered(base) then out[#out + 1] = A.module(base) end
    local d = BY_BASE[base]
    if d and d.title then
        for n = 2, A.dupCount(base) do out[#out + 1] = A.module(base .. n) end
    end
    return out
end

return true
