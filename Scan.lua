-- Reading the auction house for one item, when the player asks: the live listings cleaned into a price ladder, a
-- small memory of the prices seen (kept on this computer, for graphs), a suggested price and length, the deposits,
-- and the one call that posts. A search is only ever sent because the player picked something; posting only ever
-- happens inside a click.

local _, ns = ...

local HOUR0 = 1767225600                 -- 1 January 2026 UTC: remembered times are whole hours since then
local MAX_POINTS, MAX_ITEMS = 24, 1500   -- per item, and items: each item is one short line of text in the saved file

-- ---- the memory of prices seen: db.seen[item id] = "hour:price,hour:price,..." oldest first ----
function ns.Memory(id)
  local out = {}
  local text = ns.db and ns.db.seen and ns.db.seen[id]
  if type(text) ~= "string" then return out end
  for h, p in text:gmatch("(%d+):(%d+)") do out[#out + 1] = { t = HOUR0 + tonumber(h) * 3600, p = tonumber(p) } end
  return out
end

function ns.Remember(id, price, when)
  if not (ns.db and id and price and price > 0) then return end
  ns.db.seen = ns.db.seen or {}
  local hour = math.max(0, math.floor(((when or time()) - HOUR0) / 3600))
  local points = ns.Memory(id)
  local last = points[#points]
  if last and math.floor((last.t - HOUR0) / 3600) == hour then last.p = price            -- one point an hour: the newest
  else points[#points + 1] = { t = HOUR0 + hour * 3600, p = price } end
  local parts = {}
  for i = math.max(1, #points - MAX_POINTS + 1), #points do
    parts[#parts + 1] = math.floor((points[i].t - HOUR0) / 3600) .. ":" .. points[i].p
  end
  local fresh = ns.db.seen[id] == nil
  ns.db.seen[id] = table.concat(parts, ",")
  if fresh then
    ns.db.seenCount = (ns.db.seenCount or 0) + 1
    if ns.db.seenCount > MAX_ITEMS then ns.TrimMemory() end
  end
end

-- drop the items looked at longest ago, down to nine tenths of the limit
function ns.TrimMemory()
  local list = {}
  for id, text in pairs(ns.db.seen or {}) do
    list[#list + 1] = { id = id, at = tonumber(tostring(text):match("(%d+):%d+$")) or 0 }
  end
  table.sort(list, function(a, b) if a.at ~= b.at then return a.at > b.at end return a.id < b.id end)
  local keep = math.floor(MAX_ITEMS * 0.9)
  for i = keep + 1, #list do ns.db.seen[list[i].id] = nil end
  ns.db.seenCount = math.min(#list, keep)
end

-- ---- live prices: the lowest listing the game itself reported, kept for ten minutes ----
local live = {}
function ns.NoteLive(id, low, qty)
  if id then live[id] = { low = low, qty = qty or 0, at = time() } end
end
-- -> lowest listing (nil when none is listed), how many are listed, how old in seconds; or nothing if not known lately
function ns.LivePrice(id)
  local v = live[id]
  if not v or time() - v.at > 600 then return nil, nil, nil end
  return v.low, v.qty, time() - v.at
end
-- how many were listed when the game last said, for up to a day of this sitting -> count, how old in seconds
function ns.ListedCount(id)
  local v = live[id]
  if not v or time() - v.at > 86400 then return nil end
  return v.qty, time() - v.at
end
function ns.LiveKnown(id) local v = live[id]; return v ~= nil and time() - v.at <= 600 end

-- ---- the price ladder ----
-- rows: { { price = each, qty, mine = true if all of it is yours } } in any order.
-- -> { steps = { { price, qty, mine } } cheapest first, total, lowest (the cheapest listing of all), outlier (a lone
--      cheap listing far under the rest, or nil), base (the step a new auction has to beat), baseMine }
function ns.Ladder(rows)
  local by, order = {}, {}
  local total = 0
  for _, r in ipairs(rows or {}) do
    if r.price and r.price > 0 and (r.qty or 0) > 0 then
      local s = by[r.price]
      if not s then s = { price = r.price, qty = 0, mine = true }; by[r.price] = s; order[#order + 1] = s end
      s.qty = s.qty + r.qty
      s.mine = s.mine and (r.mine and true or false)
      total = total + r.qty
    end
  end
  table.sort(order, function(a, b) return a.price < b.price end)
  local out = { steps = order, total = total, lowest = order[1] and order[1].price }
  -- single listings that can be bought one at a time (items, not stackable goods), cheapest first, yours left out
  out.listings = {}
  for _, r in ipairs(rows or {}) do
    if r.auctionID and not r.mine and r.price and r.price > 0 then out.listings[#out.listings + 1] = r end
  end
  table.sort(out.listings, function(a, b) if a.price ~= b.price then return a.price < b.price end return a.auctionID < b.auctionID end)
  local first = 1
  -- one or two things listed at under half the next price are a mistake or a bait, not the market
  if order[2] and not order[1].mine and order[1].price * 2 < order[2].price and order[1].qty <= math.max(1, math.floor(total * 0.05)) then
    out.outlier = order[1]
    first = 2
  end
  out.base = order[first]
  out.baseMine = out.base and out.base.mine or false
  for i = first, #order do                      -- the cheapest listing that is somebody else's
    if not order[i].mine then out.other = order[i]; break end
  end
  return out
end

-- ---- a price when nothing is listed ----
-- the lowest price at which the auction house leaves more than a vendor would, after the cut and one lost deposit
function ns.VendorFloor(id, deposit)
  local vendor = ns.VendorPrice(id)
  if not vendor then return nil end
  return math.ceil((vendor + (tonumber(deposit) or 0)) / ns.Keep()) + 1
end

local function daysText(days)
  days = tonumber(days)
  if not days then return "" end
  if days <= 0 then return ", today" end
  return days == 1 and ", yesterday" or (", " .. days .. " days ago")
end

-- With no listing and no market price: the best figure there is, and where it came from.
-- -> price (each), why (a sentence fragment), source ("recorded", "sold", "seen", "similar", "floor"); or nil
function ns.GuessPrice(id, deposit)
  local guide, kind, days = ns.GuidePrice(id)
  if guide and kind == 1 then return guide, "nothing is listed. It was last listed at about " .. ns.Coins(guide) .. " on this auction house" .. daysText(days), "recorded" end
  local st = ns.ItemStats and ns.ItemStats(id)
  if st and st.lastSale and st.lastSale > 0 then
    local each = math.floor(st.lastSale + 0.5)
    return each, "nothing is listed. You last sold one for " .. ns.Coins(each) .. (st.lastSaleAt and (", " .. ns.Ago(st.lastSaleAt)) or ""), "sold"
  end
  local points = ns.Memory(id)
  local last = points[#points]
  if last and last.p > 0 then return last.p, "nothing is listed. The lowest you last saw was " .. ns.Coins(last.p) .. ", " .. ns.Ago(last.t), "seen" end
  if guide then return guide, "nothing like it is on record. Similar items here go for about " .. ns.Coins(guide), "similar" end
  local old, days, rough = nil, nil, nil
  if ns.OldPrice then old, days, rough = ns.OldPrice(id) end
  if old then
    return old, string.format("the price list on this computer is %d day%s old. It gave %s%s then: open wowfah Sync for today's", days, days == 1 and "" or "s",
      rough and "about " or "", ns.Coins(old)), "old"
  end
  local floor = ns.VendorFloor(id, deposit)
  if floor then
    local each = math.ceil(floor * 1.5)
    return each, "there is no price on record for it. This is a floor, not a market price: half as much again as a vendor leaves you", "floor"
  end
  return nil
end

-- ---- what to ask and for how long ----
-- -> { price (each), why, duration (1 short, 2 medium, 3 long), vendorBetter, underMarket, guess (true when the price
--      is not from live listings or the market price) } or nil with nothing to go on
function ns.Suggest(id, ladder, deposit)
  local market, _, _, sold = ns.SitePrice(id)
  local s = { duration = ((sold or 0) >= 20) and 2 or 3 }
  local base = ladder and ladder.base
  if base then
    if ladder.baseMine then
      s.price, s.why = base.price, "the lowest listed is already yours, so this matches it"
    else
      s.price, s.why = math.max(1, base.price - 1), "one copper under the lowest listed"
    end
    if ladder.outlier then s.why = s.why .. ", ignoring a lone listing at " .. ns.Coins(ladder.outlier.price) end
  elseif market then
    s.price, s.why = market, "the market price: nothing is listed right now"
  else
    local price, why, source = ns.GuessPrice(id, deposit)
    if not price then return nil end
    s.price, s.why, s.guess, s.source, s.duration = price, why, true, source, 3
  end
  if not base then                       -- with nothing listed there is nobody to undercut: never ask less than beats the vendor
    local floor = ns.VendorFloor(id, deposit)
    if floor and s.price < floor then s.price, s.why, s.raised = floor, s.why .. ". Raised to " .. ns.Coins(floor) .. ", the least that beats the vendor", true end
  end
  local vendor = ns.VendorPrice(id)
  if vendor and s.price * ns.Keep() <= vendor then s.vendorBetter = vendor end
  if market and s.price < market * 0.6 then s.underMarket = market end
  return s
end

-- ---- quick prices: the short game and the long one ----
-- -> { { key, label, price, why } } in the order the buttons stand; price is nil when there is nothing to work it from
function ns.PricePicks(id, ladder, deposit)
  local market = ns.SitePrice(id)
  local ref = market
  if not ref then ref = (ns.GuessPrice(id, deposit)) end
  local low = ladder and ladder.other and ladder.other.price or nil
  local picks = {}
  local floor = not low and ns.VendorFloor(id, deposit) or nil      -- with nobody to undercut, never ask less than beats the vendor
  local function add(key, label, price, why)
    price = price and math.max(1, math.floor(price + 0.5)) or nil
    if price and floor and price < floor then price, why = floor, why .. ". Raised to the least that beats the vendor" end
    picks[#picks + 1] = { key = key, label = label, price = price, why = why }
  end
  if low then add("fast", "Sell fast", low * 0.95, "5% under the lowest listed, to be first for a while")
  else add("fast", "Sell fast", ref and ref * 0.9, "10% under the going price: nothing is listed to undercut") end
  add("undercut", "Undercut", low and low - 1, "one copper under the lowest listed")
  add("match", "Match", low, "the lowest price itself: yours sells after the ones already there")
  add("market", "Market", ref, market and "the market price" or "the best guide there is for this item")
  -- the long game: just under the next real step up, where the cheap stock runs out
  local wall
  if low then
    for _, step in ipairs(ladder.steps) do
      if not step.mine and step.price >= low * 1.1 and step.qty >= math.max(1, (ladder.total or 0) * 0.1) then wall = step; break end
    end
  end
  if wall then add("hold", "Hold out", wall.price - 1, "just under the next step up at " .. ns.Coins(wall.price) .. ": it sells when the cheaper ones have gone")
  elseif low and market and market > low * 1.1 then add("hold", "Hold out", market, "the market price, well over today's lowest: it sells when the price comes back")
  elseif not low and ref then add("hold", "Hold out", ref * 1.1, "10% over the going price, for a buyer who needs it")
  else add("hold", "Hold out", nil) end
  return picks
end

-- move a price by a share of itself or by coppers, never under one copper
function ns.Nudge(price, pct, copper)
  price = tonumber(price) or 0
  local moved = price + price * (tonumber(pct) or 0) / 100 + (tonumber(copper) or 0)
  if pct and pct ~= 0 and math.floor(moved + 0.5) == price then moved = price + (pct > 0 and 1 or -1) end      -- a small price still moves
  return math.max(1, math.floor(moved + 0.5))
end

-- move a quantity: "-", "+", "half", "x2", "1", "all"; kept between one and what can be posted
function ns.QtyStep(now, can, what)
  now, can = math.max(1, math.floor(tonumber(now) or 1)), math.max(1, math.floor(tonumber(can) or 1))
  local n = now
  if what == "-" then n = now - 1 elseif what == "+" then n = now + 1
  elseif what == "half" then n = math.ceil(now / 2) elseif what == "x2" then n = now * 2
  elseif what == "1" then n = 1 elseif what == "all" then n = can end
  return math.max(1, math.min(can, n))
end

-- ---- asking the game ----
local want                    -- the item being looked at: { id, key, loc, commodity, done }
ns._want = function() return want end

-- Weapons and armour. The game searches these by item alone: its own sell page clears the item level and the suffix
-- from the key first ("of the Bear" and the rest are one item to it), and a key that still carries them gets no answer.
function ns.IsGear(id, key)
  local info = key and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and ns.Try(C_AuctionHouse.GetItemKeyInfo, key)
  if type(info) == "table" and info.isEquipment ~= nil then return info.isEquipment and true or false end
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not (instant and id) then return false end
  local _, _, _, _, _, class = ns.Try(instant, id)
  return class == 2 or class == 4
end

-- the key the game wants for a by-item search: the same item with no level and no suffix
function ns.PlainKey(key)
  local out = {}
  for k, v in pairs(key) do out[k] = v end
  out.itemLevel, out.itemSuffix = 0, 0
  return out
end

local function commodityOf(loc)
  local status = ns.Try(C_AuctionHouse.GetItemCommodityStatus, loc)
  local e = Enum and Enum.ItemCommodityStatus
  return status == (e and e.Commodity or 2)
end

-- item: a row with id, bag and slot. done(ladder, want) is called when the listings arrive, or done(nil, want) if the
-- game has not answered in a few seconds. -> true if a search was sent
function ns.LookAt(item, done)
  if not (C_AuctionHouse and C_AuctionHouse.SendSearchQuery and ItemLocation and item and item.bag and item.slot) then return false end
  local loc = ItemLocation:CreateFromBagAndSlot(item.bag, item.slot)
  local key = ns.Try(C_AuctionHouse.GetItemKeyFromItem, loc)
  if type(key) ~= "table" then return false end
  local w = { id = item.id, key = key, loc = loc, commodity = commodityOf(loc), done = done, bag = item.bag, slot = item.slot }
  w.equipment = not w.commodity and ns.IsGear(item.id, key)
  if w.equipment then w.plain = ns.PlainKey(key) end
  want = w
  local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 4
  local sorts = { { sortOrder = order, reverseSort = false } }
  local tries = 0
  local function send()
    if want ~= w then return end
    if not ns._ready() and tries < 8 and C_Timer and C_Timer.After then        -- wait for the game rather than lose the search
      tries = tries + 1
      C_Timer.After(0.4, send)
      return
    end
    -- as the game's own sell frames do: the by-item search is for equipment only; everything else is the ordinary search
    if w.equipment and C_AuctionHouse.SendSellSearchQuery then
      ns.Try(C_AuctionHouse.SendSellSearchQuery, w.plain, sorts, false)
    else
      ns.Try(C_AuctionHouse.SendSearchQuery, key, sorts, false)
    end
    if C_Timer and C_Timer.After then
      C_Timer.After(4, function() if want == w and not w.ladder and w.done then pcall(w.done, nil, w) end end)
    end
  end
  send()
  return true
end

-- where an item is in the bags now, and how many of it can be traded: -> bag, slot, how many (nil if none is left)
function ns.FindInBags(id)
  local bag, slot, n = nil, nil, 0
  for _, it in ipairs(ns.BagItems(true)) do
    if it.id == id and not it.bound then
      n = n + it.qty
      if not bag then bag, slot = it.bag, it.slot end
    end
  end
  if not bag then return nil end
  return bag, slot, n
end

local function readCommodity(id)
  local rows = {}
  local n = ns.Try(C_AuctionHouse.GetNumCommoditySearchResults, id) or 0
  for i = 1, math.min(n, 300) do
    local r = ns.Try(C_AuctionHouse.GetCommoditySearchResultInfo, id, i)
    if type(r) == "table" then
      rows[#rows + 1] = { price = tonumber(r.unitPrice), qty = tonumber(r.quantity) or 0, mine = (tonumber(r.numOwnerItems) or 0) >= (tonumber(r.quantity) or 1) }
    end
  end
  return rows
end

local function readItems(key)
  local rows = {}
  local n = ns.Try(C_AuctionHouse.GetNumItemSearchResults, key) or 0
  for i = 1, math.min(n, 300) do
    local r = ns.Try(C_AuctionHouse.GetItemSearchResultInfo, key, i)
    if type(r) == "table" and r.buyoutAmount and tonumber(r.buyoutAmount) > 0 then          -- bid-only auctions set no price to beat
      rows[#rows + 1] = { price = tonumber(r.buyoutAmount), qty = tonumber(r.quantity) or 1, mine = r.containsOwnerItem and true or false,
        auctionID = r.auctionID, suffix = type(r.itemKey) == "table" and r.itemKey.itemSuffix or nil }
    end
  end
  return rows
end

-- the listings of a piece of gear, read under whichever key the game filed them: the plain one it asks for, the one
-- its answer named, or the item's own
local function readGear(plain, named, own)
  local rows = plain and readItems(plain) or {}
  if #rows == 0 and type(named) == "table" then rows = readItems(named) end
  if #rows == 0 and own then rows = readItems(own) end
  return rows
end
ns._readGear = readGear

-- Gear comes back with every version of the item. Listings of the very version in hand are the ones to price against;
-- with none of those, the other versions are shown and said to be only a guide.
-- -> rows, "same" or "other" (nil when the item has no versions or nothing is listed)
function ns.SameVersion(rows, suffix)
  suffix = tonumber(suffix) or 0
  local varied = false
  for _, r in ipairs(rows) do if (tonumber(r.suffix) or 0) ~= 0 then varied = true; break end end
  if not varied and suffix == 0 then return rows, nil end
  local same = {}
  for _, r in ipairs(rows) do if (tonumber(r.suffix) or 0) == suffix then same[#same + 1] = r end end
  if #same > 0 then return same, "same" end
  return rows, (#rows > 0) and "other" or nil
end

local function arrived(named)
  local rows, versions
  if want.commodity then rows = readCommodity(want.id)
  elseif want.equipment then rows, versions = ns.SameVersion(readGear(want.plain, named, want.key), want.key.itemSuffix)
  else rows = readItems(want.key) end
  local ladder = ns.Ladder(rows)
  ladder.versions = versions
  if ladder.base then ns.Remember(want.id, ladder.base.price) end
  ns.NoteLive(want.id, ladder.other and ladder.other.price or nil, ladder.total)
  want.ladder = ladder
  if want.done then pcall(want.done, ladder, want) end
end

-- ---- a line of look-ups, one at a time, for checking your auctions or pricing a shopping list ----
-- Each is the same search the game sends when you open an item. They go one after another with a pause between,
-- far under the game's limit of a hundred a minute, and only after the player pressed a button asking for them.
local line, busy = {}, nil
local PAUSE, PATIENCE = 0.35, 4
ns._looks = function() return #line, busy end

-- a short record of what was asked and answered, sent with /wowfah debug so a failure can be read, not guessed at
local function note(text)
  if not (ns.db and ns.db.debug) then return end
  local log = ns.db.debug.looks or {}
  log[#log + 1] = time() .. " " .. text
  while #log > 30 do table.remove(log, 1) end
  ns.db.debug.looks = log
end
ns._lookNote = note

local function ready()
  if not (C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady) then return true end
  return ns.Try(C_AuctionHouse.IsThrottledMessageSystemReady) ~= false
end
ns._ready = ready

-- Which items are stackable goods, learnt from the first answer: a later look can then ask the game to refresh what
-- it already has (the call its own screen uses) in place of a whole new search.
local kinds, refreshDead = {}, false
ns._kinds = function() return kinds, refreshDead end

local pump
local function finish(ladder, commodity)
  local b = busy
  if not b then return end
  busy = nil
  b.commodity = commodity
  if ladder and commodity ~= nil then kinds[b.id] = commodity and true or false end
  note((ladder and ("answer " .. b.id .. " steps " .. #ladder.steps) or ("no answer " .. b.id)))
  if ladder and ladder.base then ns.Remember(b.id, ladder.base.price) end
  if ladder then ns.NoteLive(b.id, ladder.other and ladder.other.price or nil, ladder.total) end
  pcall(b.done, ladder, b)
  if C_Timer and C_Timer.After then C_Timer.After(PAUSE, pump) else pump() end
end

local function search(b)
  local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 4
  if b.gear == nil then b.gear = ns.IsGear(b.id, b.key) end
  if b.gear and C_AuctionHouse.SendSellSearchQuery then        -- gear is searched by item, as the game's sell page does it
    b.plain = b.plain or ns.PlainKey(b.key)
    ns.Try(C_AuctionHouse.SendSellSearchQuery, b.plain, { { sortOrder = order, reverseSort = false } }, false)
  else
    ns.Try(C_AuctionHouse.SendSearchQuery, b.key, { { sortOrder = order, reverseSort = false } }, false)
  end
  note("sent " .. b.id)
  if C_Timer and C_Timer.After then C_Timer.After(PATIENCE, function() if busy == b then finish(nil) end end) end
end

-- a refresh of an item already looked up; if the game says nothing in two seconds, the ordinary search is sent and
-- refreshes are not tried again this sitting
local function refresh(b)
  local kind = kinds[b.id]
  local fn = kind and C_AuctionHouse.RefreshCommoditySearchResults or (kind == false and C_AuctionHouse.RefreshItemSearchResults) or nil
  if refreshDead or kind == nil or not fn or not (C_Timer and C_Timer.After) then return false end
  ns.Try(fn, kind and b.id or b.plain or b.key)
  note("refresh " .. b.id)
  local tries = 0
  local function fallBack()
    if busy ~= b then return end
    if not ready() and tries < 6 then tries = tries + 1; C_Timer.After(0.5, fallBack); return end
    refreshDead = true
    note("refresh unanswered " .. b.id)
    search(b)
  end
  C_Timer.After(2, fallBack)
  return true
end

pump = function()
  if busy or #line == 0 then return end
  if not ready() then                         -- the game is still dealing with the last message: go when it says so
    if C_Timer and C_Timer.After then C_Timer.After(0.5, pump) end
    return
  end
  local b = table.remove(line, 1)
  busy = b
  if not (b.fresh and refresh(b)) then search(b) end
end
ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() pump() end)

-- done(ladder or nil, { id, key }) once the game answers or gives up. fresh: the item is on screen already and only
-- wants its listings brought up to date.
function ns.LookKey(id, key, done, fresh, version)
  if not (C_AuctionHouse and C_AuctionHouse.SendSearchQuery and id and done) then return false end
  key = key or (C_AuctionHouse.MakeItemKey and ns.Try(C_AuctionHouse.MakeItemKey, id))
  if type(key) ~= "table" then return false end
  -- version: for gear, answer with listings of this very version (suffix) when there are any; ladder.versions says which
  line[#line + 1] = { id = id, key = key, done = done, fresh = fresh and true or nil, version = version and true or nil }
  pump()
  return true
end

function ns.ClearLooks() line, busy = {}, nil end

-- ---- pricing many items in one request, the way the game prices its favourites list ----
-- ids: item ids. done({ [item id] = { low = lowest price, qty = how many are listed } }) or done(nil) if the game does
-- not answer. Items with nothing listed are simply absent from the answer.
local asking
-- each(): optional. Gear the answer left out is then looked up item by item (the list request does not find it), a
-- dozen at most, and each() is called as every one of those arrives.
function ns.PriceMany(ids, done, each)
  if not (C_AuctionHouse and C_AuctionHouse.SearchForItemKeys and C_AuctionHouse.MakeItemKey and done) then return false end
  local keys, want = {}, {}
  for _, id in ipairs(ids or {}) do
    local key = not want[id] and ns.Try(C_AuctionHouse.MakeItemKey, id)
    if type(key) == "table" then keys[#keys + 1] = key; want[id] = true end
  end
  if #keys == 0 then return false end
  local a = { want = want, done = done, each = each }
  asking = a
  local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 4
  local tries = 0
  local function send()
    if asking ~= a then return end
    if not ready() and tries < 8 and C_Timer and C_Timer.After then          -- the game is busy with the last message: wait, do not lose this one
      tries = tries + 1
      C_Timer.After(0.4, send)
      return
    end
    ns.Try(C_AuctionHouse.SearchForItemKeys, keys, { { sortOrder = order, reverseSort = false } })
    note("priced " .. #keys .. " keys after " .. tries .. " waits")
    if C_Timer and C_Timer.After then
      C_Timer.After(5, function() if asking == a then asking = nil; note("no answer to the list"); pcall(done, nil) end end)
    end
  end
  send()
  return true
end

local function listAnswer()
  local a = asking
  if not a then return end
  local results = ns.Try(C_AuctionHouse.GetBrowseResults)
  if type(results) ~= "table" then return end
  local out, n = {}, 0
  for _, r in ipairs(results) do
    local id = r.itemKey and r.itemKey.itemID
    if id and a.want[id] and r.minPrice and tonumber(r.minPrice) > 0 then
      local low = tonumber(r.minPrice)
      if not out[id] or low < out[id].low then out[id] = { low = low, qty = (out[id] and out[id].qty or 0) + (tonumber(r.totalQuantity) or 0) }
      else out[id].qty = out[id].qty + (tonumber(r.totalQuantity) or 0) end
      n = n + 1
    end
  end
  asking = nil
  note("list answered " .. n)
  for id in pairs(a.want) do
    local v = out[id]
    ns.NoteLive(id, v and v.low or nil, v and v.qty or 0)
    if v then ns.Remember(id, v.low) end
  end
  pcall(a.done, out)
  if a.each then
    local n = 0
    for id in pairs(a.want) do
      if not out[id] and n < 12 and ns.IsGear(id, nil) then
        n = n + 1
        ns.LookKey(id, nil, function() pcall(a.each) end)
      end
    end
  end
end
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() pcall(listAnswer) end)

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if busy and itemID == busy.id then finish(ns.Ladder(readCommodity(itemID)), true) end
end)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if busy and type(itemKey) == "table" and itemKey.itemID == busy.id then
    local rows, versions = busy.gear and readGear(busy.plain, itemKey, busy.key) or readItems(itemKey), nil
    if busy.gear and busy.version then rows, versions = ns.SameVersion(rows, busy.key.itemSuffix) end
    local ladder = ns.Ladder(rows)
    if ladder then ladder.versions = versions end
    finish(ladder, false)
  end
end)

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if want and want.commodity and itemID == want.id then pcall(arrived) end
end)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if want and not want.commodity and type(itemKey) == "table" and itemKey.itemID == want.id then pcall(arrived, itemKey) end
end)
ns.On("AUCTION_HOUSE_CLOSED", function() want = nil; asking = nil; ns.ClearLooks() end)

-- how many of this item can go in one posting from that slot's stack and its fellows
function ns.CanPost(w)
  w = w or want
  if not (w and C_AuctionHouse.GetAvailablePostCount) then return 0 end
  return ns.Try(C_AuctionHouse.GetAvailablePostCount, w.loc) or 0
end

-- the deposit for each length: { short, medium, long }
function ns.Deposits(w, qty)
  local out = {}
  for d = 1, 3 do
    if w.commodity then out[d] = ns.Try(C_AuctionHouse.CalculateCommodityDeposit, w.id, d, qty) or 0
    else out[d] = ns.Try(C_AuctionHouse.CalculateItemDeposit, w.loc, d, qty) or 0 end
  end
  return out
end

-- Post one auction. Call this only from a click: the game refuses it anywhere else, and so do we.
-- -> "posted", "confirm" (the game wants the same press again to confirm), or nil and why not
function ns.PostNow(w, qty, each, duration, clicked)
  if clicked ~= true then return nil, "posting needs a click" end
  if C_AuctionHouse.IsThrottledMessageSystemReady and ns.Try(C_AuctionHouse.IsThrottledMessageSystemReady) == false then
    return nil, "The game is still busy with the last one. Press Post again in a moment."
  end
  if not (w and w.loc and qty and qty >= 1 and each and each >= 1 and duration and duration >= 1 and duration <= 3) then return nil, "nothing to post" end
  local needs
  if w.commodity then
    if w.confirming then C_AuctionHouse.ConfirmPostCommodity(w.loc, duration, qty, each); w.confirming = nil; return "posted" end
    needs = C_AuctionHouse.PostCommodity(w.loc, duration, qty, each)
  else
    if w.confirming then C_AuctionHouse.ConfirmPostItem(w.loc, duration, qty, nil, each); w.confirming = nil; return "posted" end
    needs = C_AuctionHouse.PostItem(w.loc, duration, qty, nil, each)
  end
  if needs then w.confirming = true; return "confirm" end
  return "posted"
end
