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

-- ---- what to ask and for how long ----
-- -> { price (each), why, duration (1 short, 2 medium, 3 long), vendorBetter, underMarket } or nil with nothing to go on
function ns.Suggest(id, ladder)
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
    return nil
  end
  local vendor = ns.VendorPrice(id)
  if vendor and s.price * ns.Keep() <= vendor then s.vendorBetter = vendor end
  if market and s.price < market * 0.6 then s.underMarket = market end
  return s
end

-- ---- asking the game ----
local want                    -- the item being looked at: { id, key, loc, commodity, done }
ns._want = function() return want end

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
  local info = C_AuctionHouse.GetItemKeyInfo and ns.Try(C_AuctionHouse.GetItemKeyInfo, key)
  local w = { id = item.id, key = key, loc = loc, commodity = commodityOf(loc), done = done, bag = item.bag, slot = item.slot,
    equipment = type(info) == "table" and info.isEquipment and true or false }
  want = w
  local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 4
  local sorts = { { sortOrder = order, reverseSort = false } }
  -- as the game's own sell frames do: the by-item search is for equipment only; everything else is the ordinary search
  if w.equipment and C_AuctionHouse.SendSellSearchQuery then
    ns.Try(C_AuctionHouse.SendSellSearchQuery, key, sorts, false)
  else
    ns.Try(C_AuctionHouse.SendSearchQuery, key, sorts, false)
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(4, function() if want == w and not w.ladder and w.done then pcall(w.done, nil, w) end end)
  end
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
      rows[#rows + 1] = { price = tonumber(r.buyoutAmount), qty = tonumber(r.quantity) or 1, mine = r.containsOwnerItem and true or false }
    end
  end
  return rows
end

local function arrived()
  local ladder = ns.Ladder(want.commodity and readCommodity(want.id) or readItems(want.key))
  if ladder.base then ns.Remember(want.id, ladder.base.price) end
  want.ladder = ladder
  if want.done then pcall(want.done, ladder, want) end
end

-- ---- a line of look-ups, one at a time, for checking your auctions or pricing a shopping list ----
-- Each is the same search the game sends when you open an item. They go one after another with a pause between,
-- far under the game's limit of a hundred a minute, and only after the player pressed a button asking for them.
local line, busy = {}, nil
local PAUSE, PATIENCE = 0.35, 3
ns._looks = function() return #line, busy end

local pump
local function finish(ladder)
  local b = busy
  if not b then return end
  busy = nil
  if ladder and ladder.base then ns.Remember(b.id, ladder.base.price) end
  pcall(b.done, ladder, b)
  if C_Timer and C_Timer.After then C_Timer.After(PAUSE, pump) else pump() end
end

pump = function()
  if busy or #line == 0 then return end
  local b = table.remove(line, 1)
  busy = b
  local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 4
  ns.Try(C_AuctionHouse.SendSearchQuery, b.key, { { sortOrder = order, reverseSort = false } }, false)
  if C_Timer and C_Timer.After then C_Timer.After(PATIENCE, function() if busy == b then finish(nil) end end) end
end

-- done(ladder or nil, { id, key }) once the game answers or gives up
function ns.LookKey(id, key, done)
  if not (C_AuctionHouse and C_AuctionHouse.SendSearchQuery and id and done) then return false end
  key = key or (C_AuctionHouse.MakeItemKey and ns.Try(C_AuctionHouse.MakeItemKey, id))
  if type(key) ~= "table" then return false end
  line[#line + 1] = { id = id, key = key, done = done }
  pump()
  return true
end

function ns.ClearLooks() line, busy = {}, nil end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if busy and itemID == busy.id then finish(ns.Ladder(readCommodity(itemID))) end
end)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if busy and type(itemKey) == "table" and itemKey.itemID == busy.id then finish(ns.Ladder(readItems(itemKey))) end
end)

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if want and want.commodity and itemID == want.id then pcall(arrived) end
end)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if want and not want.commodity and type(itemKey) == "table" and itemKey.itemID == want.id then pcall(arrived) end
end)
ns.On("AUCTION_HOUSE_CLOSED", function() want = nil; ns.ClearLooks() end)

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
