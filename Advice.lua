-- BagWorth: sell to a vendor, or list on the auction house?
-- For every bag slot:
--   vendor   the vendor pays at least about as much: auction net (price minus the 5% cut) <= vendor x ratio,
--            or all of them together would fetch less than cfg.minTotal on the auction house (not worth a listing),
--            or the item can't be auctioned (bound) but a vendor buys it, or it is junk with no auction price
--   auction  the auction house pays clearly more AND the bag total is worth a listing
--            (or vendors refuse it and it has an auction price)
--   unknown  never priced, or never seen on sale
--   none     nothing to do: vendors refuse it and it can't be auctioned, or you hid it
-- The auction price is the last one known (Prices.lua keeps it until a newer one comes in).
local ADDON, ns = ...
local A = {}
ns.Advice = A

local AH_CUT = 0.05
A.bySlot = {}    -- ["bag:slot"] = record
A.byItem = {}    -- [itemID] = record with the bag total in .count
A.lists = { vendor = {}, auction = {}, unknown = {} }

function A.ForItem(itemID, count, bound, hasNoValue, quality)
    local status, vendorEach = ns.Vendor.Status(itemID, hasNoValue)
    local r = { itemID = itemID, count = count, status = status, vendorEach = vendorEach, bound = bound }
    if ns.cfg.ignore[itemID] then r.advice = "none"; return r end
    if bound then
        r.advice = vendorEach > 0 and "vendor" or "none"
        return r
    end
    local ah, kind, age, none = ns.Prices.Get(itemID)
    r.ahEach, r.kind, r.age, r.none = ah, kind, age, none
    if ah == nil or ah == 0 then
        if vendorEach > 0 and quality == 0 then
            r.advice = "vendor"            -- junk: always the vendor's
        elseif ah == 0 and vendorEach == 0 then
            r.advice = "none"              -- checked: nobody sells it, and vendors don't buy it
        else
            r.advice = "unknown"
        end
        return r
    end
    r.ahNet = ah * (1 - AH_CUT)
    A.Decide(r)
    return r
end

-- Vendor or auction house, for an item with an auction price; depends on how many you have (r.count).
-- r.why: "margin" (the auction house doesn't pay enough more), "small" (the whole lot is worth too little)
function A.Decide(r)
    if not r.ahNet then return end
    local vendorEach = r.vendorEach or 0
    r.why = nil
    if vendorEach > 0 and r.ahNet <= vendorEach * ns.cfg.ratio then
        r.advice, r.why = "vendor", "margin"
    elseif vendorEach > 0 and r.ahNet * math.max(r.count or 1, 1) < (ns.cfg.minTotal or 0) then
        r.advice, r.why = "vendor", "small"
    else
        r.advice = "auction"
    end
end

local function byValue(a, b) return (a.total or 0) > (b.total or 0) end

function A.Compute()
    local bySlot, byItem = {}, {}
    for _, s in ipairs(ns.Bags.Slots()) do
        local t = byItem[s.itemID]
        if not t then
            t = A.ForItem(s.itemID, 0, s.bound, s.hasNoValue, s.quality)
            byItem[s.itemID] = t
        end
        t.count = t.count + s.count
        bySlot[s.bag .. ":" .. s.slot] = t
    end
    local lists = { vendor = {}, auction = {}, unknown = {} }
    for _, t in pairs(byItem) do
        A.Decide(t) -- now that the bag total is known
        if t.advice == "auction" then
            t.total = t.ahNet * t.count
        else
            t.total = (t.vendorEach or 0) * t.count
        end
        if lists[t.advice] then table.insert(lists[t.advice], t) end
    end
    for _, l in pairs(lists) do table.sort(l, byValue) end
    A.bySlot, A.byItem, A.lists = bySlot, byItem, lists
end

function A.Total(kind)
    local sum, n = 0, 0
    for _, t in ipairs(A.lists[kind]) do sum = sum + (t.total or 0); n = n + 1 end
    return sum, n
end
