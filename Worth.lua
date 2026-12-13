-- Two views for the ledger window (1.4.0):
--   Worth: what you have on every character, gold and tradeable items together, and your gold day by day.
--   Farm:  what this sitting's loot is worth, zone by zone and by the hour, with your best hour on record.
-- Everything here is worked out on this computer from what the addon already remembers. Nothing is uploaded.

local _, ns = ...

local function short(key) return (tostring(key):match("^([^%-]+)")) or tostring(key) end

-- ---------------------------------------------------------------------------------------------
-- net worth
-- ---------------------------------------------------------------------------------------------
-- the newest gold figure for each character, from the log kept at login and logout: -> { [charKey] = copper }
local function goldNow()
  local out = {}
  for _, row in ipairs(ns.db and ns.db.gold or {}) do
    local _, char, copper = row:match("^([^|]*)|([^|]*)|([^|]*)")
    copper = tonumber(copper)
    if char and char ~= "" and copper then out[char] = copper end
  end
  local me = ns.charKey or (ns.CharKey and ns.CharKey())
  local live = GetMoney and ns.Try(GetMoney)
  if me and type(live) == "number" then out[me] = live end
  return out
end

local function listOf(free)
  local out = {}
  for id, qty in pairs(free or {}) do out[#out + 1] = { id = id, qty = qty } end
  return out
end

-- -> { total, gold, items, rows = { { who, gold, items, total } } richest first, priced (true when market prices were usable) }
-- Items count for what they would leave you: the market price after the cut, or a vendor's price where that is more.
function ns.NetWorth()
  local bank = ns.db and ns.db.bank or {}
  local me = ns.charKey or (ns.CharKey and ns.CharKey())
  local gold = goldNow()
  local items = {}                    -- charKey -> list of { id, qty }
  local function add(key, list)
    items[key] = items[key] or {}
    for _, it in ipairs(list) do items[key][#items[key] + 1] = it end
  end
  if me then
    local mine = {}
    for _, it in ipairs(ns.BagItems and ns.BagItems() or {}) do
      if (it.quality or 1) ~= 0 then mine[#mine + 1] = { id = it.id, qty = it.qty } end
    end
    add(me, mine)
  end
  for key, seen in pairs(bank.bags or {}) do if key ~= me and type(seen) == "table" then add(key, listOf(seen.free)) end end
  for key, seen in pairs(bank.chars or {}) do if type(seen) == "table" then add(key, listOf(seen.free)) end end
  local out = { total = 0, gold = 0, items = 0, rows = {}, priced = ns.PricesUsable and ns.PricesUsable() or false }
  local keys = {}
  for key in pairs(gold) do keys[key] = true end
  for key in pairs(items) do keys[key] = true end
  for key in pairs(keys) do
    local worth = ns.Appraise(items[key] or {}).market
    local row = { who = short(key), key = key, gold = gold[key] or 0, items = math.floor(worth + 0.5) }
    row.total = row.gold + row.items
    out.rows[#out.rows + 1] = row
  end
  if type(bank.account) == "table" then
    local worth = math.floor(ns.Appraise(listOf(bank.account.free)).market + 0.5)
    if worth > 0 then out.rows[#out.rows + 1] = { who = "Account bank", gold = 0, items = worth, total = worth, shared = true } end
  end
  table.sort(out.rows, function(a, b) if a.total ~= b.total then return a.total > b.total end return a.who < b.who end)
  for _, r in ipairs(out.rows) do out.gold, out.items = out.gold + r.gold, out.items + r.items end
  out.total = out.gold + out.items
  return out
end

-- your gold on every character at the end of each of the last `days` days: -> { { day (time), gold, change } } newest first.
-- A character counts from the day it was first seen; a day with no reading carries the last one on.
function ns.GoldByDay(days)
  days = days or 14
  local log = {}
  for _, row in ipairs(ns.db and ns.db.gold or {}) do
    local ts, char, copper = row:match("^([^|]*)|([^|]*)|([^|]*)")
    ts, copper = tonumber(ts), tonumber(copper)
    if ts and copper and char and char ~= "" then log[#log + 1] = { ts, char, copper } end
  end
  table.sort(log, function(a, b) return a[1] < b[1] end)
  if #log == 0 then return {} end
  local today = ns.StartOfDay and ns.StartOfDay(time()) or (time() - time() % 86400)
  local out, last, at = {}, {}, 1
  for d = days - 1, 0, -1 do
    local stop = today - d * 86400 + 86400
    while log[at] and log[at][1] < stop do last[log[at][2]] = log[at][3]; at = at + 1 end
    local sum, any = 0, false
    for _, copper in pairs(last) do sum, any = sum + copper, true end
    if any then out[#out + 1] = { day = today - d * 86400, gold = sum } end
  end
  for i = #out, 1, -1 do out[i].change = out[i - 1] and (out[i].gold - out[i - 1].gold) or nil end
  local newest = {}
  for i = #out, 1, -1 do newest[#newest + 1] = out[i] end
  return newest
end

ns.views = ns.views or {}
table.insert(ns.views, { tab = "Worth", heads = { "", "", "WHERE", "WORTH" },
  empty = "Nothing to count yet. Log in on each character once and open its bank, and it is added here.",
  rows = function()
    local w = ns.NetWorth()
    if #w.rows == 0 then return {} end
    local out = { { head = true, name = "EVERYTHING YOU HAVE", total = w.total, act = "" },
      { label = "Gold on " .. #w.rows .. (#w.rows == 1 and " character" or " characters and the account bank"), amount = w.gold },
      { label = w.priced and "Items you could sell, after the cut" or "Items, at vendor prices: the price list is missing or old", amount = w.items } }
    for _, r in ipairs(w.rows) do
      out[#out + 1] = { who = r.who, label = (r.shared and "items " or ("gold " .. ns.Coins(r.gold) .. "   items ")) .. ns.Coins(r.items), amount = r.total }
    end
    local days = ns.GoldByDay(14)
    if #days >= 2 then
      out[#out + 1] = { head = true, name = "YOUR GOLD, DAY BY DAY", total = days[1].gold, act = "" }
      for _, d in ipairs(days) do out[#out + 1] = { day = d.day, change = d.change, amount = d.gold } end
    end
    return out
  end,
  line = function(r)
    if r.head then return "", "", r.name, ns.Coins(r.total), ns.C.brass, ns.C.brass end
    if r.day then
      local c = r.change
      return date("%a %d %b", r.day), c and ((c >= 0 and "+" or "") .. ns.Coins(c)) or "", "", ns.Coins(r.amount),
        c and (c >= 0 and ns.C.up or ns.C.down) or ns.C.dim, ns.C.text
    end
    return "", r.who or "", r.label, ns.Coins(r.amount), ns.C.brass, ns.C.text
  end })

-- ---------------------------------------------------------------------------------------------
-- farm: what this sitting's loot is worth
-- ---------------------------------------------------------------------------------------------
local farm                         -- { start, zones = { [zone] = { value, n, secs } }, items = { [id] = qty }, value, zone, since }

local function zoneNow() return ns.Try(GetRealZoneText) or "" end

-- one of an item is worth what it would leave you: market after the cut, or the vendor's price where that is more
local function worthEach(id)
  local market = ns.SitePrice(id)
  local vendor = ns.VendorPrice(id) or 0
  return math.max(market and math.floor(market * ns.Keep()) or 0, vendor)
end

local function settle()               -- add the time since the last look to the zone you were in
  if not farm then return end
  local now = time()
  local away = ns.SessionAway and ns.SessionAway() or 0
  local z = farm.zones[farm.zone or ""]
  if z then z.secs = z.secs + math.max(0, (now - farm.since) - math.max(0, away - (farm.awayAt or 0))) end
  farm.since, farm.awayAt = now, away
end

local function begin()
  local start = ns.SessionStart and ns.SessionStart() or time()
  if farm and farm.start == start then return farm end
  local kept = ns.db and ns.db.farm and ns.db.farm.cur
  if type(kept) == "table" and kept.start == start then farm = kept        -- an interface reload is the same sitting
  else farm = { start = start, zones = {}, items = {}, value = 0 } end
  farm.zone, farm.since, farm.awayAt = zoneNow(), time(), ns.SessionAway and ns.SessionAway() or 0
  farm.zones[farm.zone] = farm.zones[farm.zone] or { value = 0, n = 0, secs = 0 }
  if ns.db then ns.db.farm = ns.db.farm or {}; ns.db.farm.cur = farm end
  return farm
end

-- something was looted: count what it is worth to the zone you are in. -> what was added (copper)
function ns.FarmLoot(id, qty)
  if not (ns.db and id and id > 0) then return 0 end
  qty = math.max(1, math.floor(tonumber(qty) or 1))
  local f = begin()
  settle()
  local z = f.zones[f.zone]
  local value = worthEach(id) * qty
  z.value, z.n = z.value + value, z.n + qty
  f.items[id] = (f.items[id] or 0) + qty
  f.value = f.value + value
  return value
end

local function zoneChanged()
  if not farm then return end
  settle()
  farm.zone = zoneNow()
  farm.zones[farm.zone] = farm.zones[farm.zone] or { value = 0, n = 0, secs = 0 }
end

-- -> { value, secs, perHour, zones = { { zone, value, n, secs, perHour } } richest first, top = { { id, name, qty, value } },
--      best = { perHour, zone, at } or nil }
function ns.FarmView()
  local f = begin()
  settle()
  local secs = ns.SessionSeconds and ns.SessionSeconds() or (time() - f.start)
  local out = { value = f.value, secs = secs, perHour = secs >= 300 and math.floor(f.value * 3600 / secs) or nil, zones = {}, top = {} }
  for zone, z in pairs(f.zones) do
    if z.value > 0 or z.secs >= 60 then
      out.zones[#out.zones + 1] = { zone = zone ~= "" and zone or "Unknown", value = z.value, n = z.n, secs = z.secs,
        perHour = z.secs >= 300 and math.floor(z.value * 3600 / z.secs) or nil }
    end
  end
  table.sort(out.zones, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.zone < b.zone end)
  for id, qty in pairs(f.items) do
    out.top[#out.top + 1] = { id = id, name = ns.ItemName and ns.ItemName(id) or ("item " .. id), qty = qty, value = worthEach(id) * qty }
  end
  table.sort(out.top, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.id < b.id end)
  -- the best hour on record: a zone counts once it has had twenty minutes in one sitting
  local best = ns.db.farm and ns.db.farm.best
  for _, z in ipairs(out.zones) do
    if z.secs >= 1200 and z.perHour and (not best or z.perHour > (best.perHour or 0)) then
      best = { perHour = z.perHour, zone = z.zone, at = time() }
      ns.db.farm.best = best
    end
  end
  out.best = best
  return out
end

-- "You receive loot: [Item]x3." in the game's own words, whatever its language
local function lootPatterns()
  local out = {}
  -- only what was looted: the "pushed" lines (You receive item) are also what a vendor, a quest or a trade gives
  local formats = { LOOT_ITEM_SELF_MULTIPLE, LOOT_ITEM_SELF }
  for i = 1, 2 do                    -- by number: one the game does not have must not hide the ones after it
    local fmt = formats[i]
    if type(fmt) == "string" and fmt ~= "" then
      -- some languages number their parts (%1$s): the number is dropped before the line becomes a pattern
      local p = fmt:gsub("%%%d+%$", "%%"):gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
      out[#out + 1] = "^" .. p .. "$"
    end
  end
  return out
end
local patterns

function ns.FarmChat(msg)
  if type(msg) ~= "string" then return nil end
  patterns = patterns or lootPatterns()
  for _, p in ipairs(patterns) do
    local link, qty = msg:match(p)
    if link then
      local id = tonumber(link:match("item:(%d+)"))
      if id then return ns.FarmLoot(id, tonumber(qty) or 1), id end
    end
  end
  return nil
end

ns.On("CHAT_MSG_LOOT", function(msg) pcall(ns.FarmChat, msg) end)
ns.On("ZONE_CHANGED_NEW_AREA", function() pcall(zoneChanged) end)
ns.On("PLAYER_LOGOUT", function() if farm then pcall(settle) end end)
ns._farm = function() return farm end
ns._farmReset = function() farm = nil; if ns.db then ns.db.farm = nil end end

local function clock(secs)
  secs = math.floor(secs or 0)
  if secs < 3600 then return math.floor(secs / 60) .. " min" end
  return math.floor(secs / 3600) .. " h " .. math.floor(secs % 3600 / 60) .. " min"
end

table.insert(ns.views, { tab = "Farm", heads = { "TIME", "AN HOUR", "WHERE", "LOOT WORTH" },
  empty = "Nothing looted this sitting. What you pick up is priced here as you go: by zone, and by the hour.",
  rows = function()
    local v = ns.FarmView()
    if v.value == 0 and #v.zones == 0 then return {} end
    local out = { { head = true, name = "THIS SITTING", total = v.value, act = "" } }
    out[#out + 1] = { time = v.secs, perHour = v.perHour, label = "Everything you looted, at what it would leave you", amount = v.value }
    if ns.MoneyView then
      local net = ns.MoneyView("session").net
      out[#out + 1] = { label = "Gold in, less gold out, this sitting", amount = net, signed = true }
    end
    for _, z in ipairs(v.zones) do out[#out + 1] = { time = z.secs, perHour = z.perHour, label = z.zone .. "   " .. z.n .. " looted", amount = z.value } end
    if #v.top > 0 then
      out[#out + 1] = { head = true, name = "WORTH THE MOST", total = v.top[1].value, act = "" }
      for i = 1, math.min(8, #v.top) do out[#out + 1] = { label = v.top[i].qty .. " x " .. v.top[i].name, amount = v.top[i].value } end
    end
    if v.best then
      out[#out + 1] = { head = true, name = "YOUR BEST HOUR ON RECORD", total = v.best.perHour, act = "" }
      out[#out + 1] = { label = v.best.zone .. ", " .. (ns.Ago and ns.Ago(v.best.at) or ""), amount = v.best.perHour, hour = true }
    end
    return out
  end,
  line = function(r)
    if r.head then return "", "", r.name, ns.Coins(r.total), ns.C.brass, ns.C.brass end
    local amount = r.signed and ((r.amount >= 0 and "+" or "") .. ns.Coins(r.amount)) or ns.Coins(r.amount)
    return r.time and clock(r.time) or "", r.perHour and ns.Coins(r.perHour) or "", r.label, amount .. (r.hour and " an hour" or ""),
      ns.C.brass, r.signed and (r.amount >= 0 and ns.C.up or ns.C.down) or ns.C.text
  end })
