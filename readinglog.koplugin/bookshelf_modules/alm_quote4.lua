-- Reading Log · Quote of the day 4
-- A Bookshelf micro-module from the Reading Log plugin: the card is drawn by
-- the plugin's shared code in ../readinglog/ (Simple UI uses the same code).
local A = package.loaded["almanac_kit"]
if not A then
    local dir = ... or debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
    A = assert(loadfile(dir .. "/../readinglog/init.lua"))("bookshelf")
    package.loaded["almanac_kit"] = A
end
-- offered while Duplicate modules keeps it (Quote of the day: 4 or more)
return A.dupOffered("quote4") and A.module("quote4") or {}
