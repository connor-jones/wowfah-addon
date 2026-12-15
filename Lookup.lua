-- Look any item up without leaving the game: its market price, lowest listing, sales a day, which way the price
-- has gone this week, whether to auction or vendor it, your own record with it, and what a purchase would make you.
-- Type a name, shift-click an item into the box, or pick one from your bags. Prices come from the wowfah Sync app.

local _, ns = ...

ns.views = ns.views or {}

local index, indexed = {}, false      -- item id -> lower-case name, for everything the price list holds
local named = {}                      -- item id -> its name as the Sync app wrote it
local selected, query, paid, count = nil, "", 0, 1

local function nameOf(id)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name = get and ns.Try(get, id)
  if not name and C_Item and C_Item.GetItemNameByID then name = ns.Try(C_Item.GetItemNameByID, id) end
  return name or named[id]
end
ns.ItemName = function(id) return nameOf(id) or ("item " .. tostring(id)) end

-- The game only knows an item's name once it has loaded it. Asking makes it load, so the list is walked a few
-- hundred at a time and walked again for the names that were not ready the first time.
local function fill(ids, from, step)
  local missed = 0
  for i = from, math.min(#ids, from + step - 1) do
    local name = nameOf(ids[i])
    if name then index[ids[i]] = name:lower() else missed = missed + 1 end
  end
  return missed
end

function ns.BuildNameIndex()
  if indexed then return end
  indexed = true
  local ids = {}
  local t = WowfahPrices
  if type(t) == "table" and type(t.p) == "table" then
    for id in pairs(t.p) do ids[#ids + 1] = id end
  end
  if type(t) == "table" and type(t.n) == "table" then       -- names written by the Sync app: no waiting for the game to load them
    for id, name in pairs(t.n) do
      if type(id) == "number" and type(name) == "string" and name ~= "" then index[id] = name:lower(); named[id] = name end
    end
  end
  for id, s in pairs(ns.AllItemStats and ns.AllItemStats() or {}) do
    if s.name and s.name ~= "" then index[id] = s.name:lower() end
  end
  if not (C_Timer and C_Timer.After) then fill(ids, 1, #ids); return end
  local function pass(from, again)
    fill(ids, from, 300)
    if from + 300 <= #ids then
      C_Timer.After(0.05, function() pass(from + 300, again) end)
    elseif again then
      C_Timer.After(4, function() pass(1, false) end)      -- once more for the names that have loaded since
    elseif ns.RefreshUI then
      pcall(ns.RefreshUI)
    end
  end
  pass(1, true)
end

-- which way the market price has gone in a week: whole percent, and the price it was (nil when not known)
function ns.WeekChange(itemID)
  local market, _, _, _, was = ns.SitePrice(itemID)
  if not (market and was and was > 0) then return nil end
  return math.floor((market - was) / was * 100 + 0.5), was
end

function ns.WeekText(pct)
  if not pct then return nil end
  if pct == 0 then return ns.L["level this week"] end
  return ns.T(pct > 0 and "up {pct}% this week" or "down {pct}% this week", { pct = math.abs(pct) })
end

-- the daily market prices the Sync app left for your own items, oldest first (nil for everything else)
function ns.PriceHistory(itemID)
  local t = WowfahPrices
  local h = type(t) == "table" and type(t.h) == "table" and t.h[itemID]
  if type(h) ~= "table" or #h < 2 then return nil end
  local lo, hi
  for _, v in ipairs(h) do
    if type(v) == "number" and v > 0 then lo, hi = math.min(lo or v, v), math.max(hi or v, v) end
  end
  if not lo then return nil end
  return h, lo, hi
end

-- what buying `n` at `each` would make you if they sell at market
function ns.Flip(itemID, each, n)
  local market = ns.SitePrice(itemID)
  each, n = tonumber(each) or 0, math.max(1, tonumber(n) or 1)
  local keep = ns.Keep()
  local out = { cost = each * n, breakEven = math.ceil(each / keep) }
  if market then
    out.keep = math.floor(market * keep) * n
    out.profit = out.keep - out.cost
    out.profitEach = out.profit / n
  end
  return out
end

-- items whose name holds the text, the ones that sell most first
-- a name the game has just told us (an auction house search by name): the search knows it from now on
function ns.LearnName(id, name)
  if type(id) == "number" and type(name) == "string" and name ~= "" then
    index[id] = name:lower()
    named[id] = name
  end
end

function ns.FindItems(text, limit)
  local out = {}
  text = (text or ""):lower():match("^%s*(.-)%s*$")
  if #text < 2 then return out end
  ns.BuildNameIndex()
  for id, name in pairs(index) do
    if name:find(text, 1, true) then
      local market, _, _, sold = ns.SitePrice(id)
      out[#out + 1] = { id = id, name = nameOf(id) or name, market = market, sold = sold or 0, exact = name == text }
    end
  end
  table.sort(out, function(a, b)
    if a.exact ~= b.exact then return a.exact end
    if a.sold ~= b.sold then return a.sold > b.sold end
    return a.id < b.id
  end)
  for i = #out, (limit or 60) + 1, -1 do out[i] = nil end
  return out
end

local function remember(id)
  local list = ns.db.lookups or {}
  for i = #list, 1, -1 do if list[i] == id then table.remove(list, i) end end
  table.insert(list, 1, id)
  for i = #list, 13, -1 do list[i] = nil end
  ns.db.lookups = list
end

function ns.LookupSelected() return selected end

function ns.LookupSelect(id)
  selected = tonumber(id)
  if selected then remember(selected) end
  if ns.RefreshUI then pcall(ns.RefreshUI) end
end

-- what was typed or dropped in the box: a link picks its item straight away
function ns.LookupQuery(text)
  text = tostring(text or "")
  local id = tonumber(text:match("item:(%d+)"))
  if id then
    query = ""
    ns.LookupSelect(id)
    return id
  end
  query, selected = text, nil
  if ns.RefreshUI then pcall(ns.RefreshUI) end
end

function ns.LookupPaid(each, n)
  paid, count = tonumber(each) or 0, math.max(1, tonumber(n) or 1)
  if ns.RefreshUI then pcall(ns.RefreshUI) end
end

-- "12g 50s", "3s 20c", "12.5" (gold) -> copper
function ns.ParseMoney(text)
  text = tostring(text or ""):lower()
  local g, s, c = text:match("([%d%.]+)%s*g"), text:match("(%d+)%s*s"), text:match("(%d+)%s*c")
  if g or s or c then return math.floor((tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0) + 0.5) end
  local plain = tonumber(text)
  return plain and math.floor(plain * 10000 + 0.5) or 0
end

-- the card for one item, as lines: { label, text, amount, colour of the amount }
function ns.ItemCard(id)
  local C, lines = ns.C, {}
  local function put(label, text, amount, colour) lines[#lines + 1] = { card = true, label = label, text = text or "", amount = amount or "", colour = colour } end
  put("Item", ns.ItemName(id) .. "   |cff7d8a80click here to go back to the list|r", "", nil)
  local market, at, lowest, sold = ns.SitePrice(id)
  if market then
    put("Market", "the price it has been selling at, " .. ns.Ago(at), ns.Coins(market))
    if lowest and lowest > 0 then put("Lowest", "the cheapest one listed", ns.Coins(lowest), lowest < market * 0.9 and C.up or nil) end
    put("Sells", ns.Pace(sold) or "", sold and (math.floor(sold + 0.5) .. " a day") or "")
    local through, listed = ns.SellThrough(id)
    if through then put("Sell-through", "sold in a day against the " .. listed .. " you last saw listed", "about " .. through .. "%", through >= 50 and C.up or nil) end
    local pct, was = ns.WeekChange(id)
    if pct then put("This week", "it was " .. ns.Coins(was) .. " a week ago", (pct > 0 and "+" or "") .. pct .. "%", pct > 0 and C.up or (pct < 0 and C.down or nil)) end
    local _, lo, hi = ns.PriceHistory(id)
    if lo then put("14 days", "lowest and highest daily price", ns.Coins(lo) .. " to " .. ns.Coins(hi)) end
  elseif type(WowfahPrices) ~= "table" then
    put("Market", "Market prices come from the free wowfah Sync app: wowfah.com/sync", "")
  else
    put("Market", "Not in the price list for your auction house: too few are sold", "")
  end
  local vendor = ns.VendorPrice(id)
  if vendor then put("Vendor", "what a vendor pays for one", ns.Coins(vendor)) end
  local label, text = ns.VerdictLine(id)
  if label then put(label, text, "") end
  local s = ns.ItemStats(id)
  if s and s.soldQty > 0 then put("You sold", s.soldQty .. " in " .. s.nSales .. (s.nSales == 1 and " sale" or " sales"), ns.Coins(s.soldGross / s.soldQty) .. " each") end
  if s and s.boughtQty > 0 then put("You paid", s.boughtQty .. " bought", ns.Coins(s.boughtGross / s.boughtQty) .. " each") end
  local record = ns.RecordLine(id)
  if record then put("Your record", record, "") end
  local mine, got, of = ns.OwnSellThrough(id)
  if mine then put("Your sell-through", got .. " of " .. of .. " you put up sold", mine .. "%", mine >= 50 and C.up or nil) end
  local craft = ns.CraftFor and ns.CraftFor(id)
  if craft then
    put("To craft", "materials at market price" .. (craft.missing > 0 and (", " .. craft.missing .. " without a price") or ""),
      ns.Coins(craft.cost / craft.qty) .. " each", market and craft.cost / craft.qty < market and C.up or nil)
  end
  if paid > 0 then
    local f = ns.Flip(id, paid, count)
    put("If you pay", ns.Coins(paid) .. " each for " .. count, ns.Coins(f.cost), C.down)
    if f.keep then
      put("You keep", "sold at market, after the cut", ns.Coins(f.keep))
      put(f.profit >= 0 and "Profit" or "Loss", ns.Coins(math.abs(f.profitEach)) .. " each", ns.Coins(math.abs(f.profit)), f.profit >= 0 and C.up or C.down)
    end
    put("Break even", "the price each you must sell at", ns.Coins(f.breakEven))
  end
  if not ns.PriceHistory(id) then put("History", "The full price history is on wowfah.com", "") end
  return lines
end

local function listed(id)
  local market, _, _, sold = ns.SitePrice(id)
  return { id = id, name = ns.ItemName(id), market = market, sold = sold or 0 }
end

table.insert(ns.views, { tab = "Prices", search = true, heads = { "", "", "", "" },
  empty = "Type an item's name above, or shift-click an item into the box.",
  rows = function()
    if selected then return ns.ItemCard(selected) end
    if #query >= 2 then
      local found = ns.FindItems(query)
      if #found == 0 then found[1] = { note = "Nothing by that name yet. Names load as the game learns them: try again in a moment, or shift-click the item into the box." } end
      return found
    end
    -- nothing asked for: what you looked at last, then what is in your bags
    local out, seen = {}, {}
    for _, id in ipairs(ns.db.lookups or {}) do
      if not seen[id] then seen[id] = true; local r = listed(id); r.from = "Looked at"; out[#out + 1] = r end
    end
    for _, it in ipairs(ns.BagItems()) do
      if not seen[it.id] then seen[it.id] = true; local r = listed(it.id); r.from = "In your bags"; out[#out + 1] = r end
    end
    return out
  end,
  line = function(r)
    if r.card then return "", r.label, r.text, r.amount, ns.C.brass, r.colour end
    if r.note then return "", "", r.note, "" end
    local week = ns.WeekText((ns.WeekChange(r.id)))
    return r.from or "", r.sold > 0 and (math.floor(r.sold + 0.5) .. " a day") or "", r.name .. (week and ("   " .. week) or ""),
      r.market and ns.Coins(r.market) or "no price", ns.C.dim, r.market and ns.C.text or ns.C.dim
  end,
  click = function(r)
    if r.card then ns.LookupSelect(nil) elseif r.id then ns.LookupSelect(r.id) end
  end,
})

ns._lookup = { state = function() return selected, query, paid, count end,
  reset = function() selected, query, paid, count, index, indexed, named = nil, "", 0, 1, {}, false, {} end }
