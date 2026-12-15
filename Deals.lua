-- Deals, live: one press reads every auction on this house (the game allows it every fifteen minutes) and lists what
-- is on sale well under the market price right now, with what one would leave you after the cut if resold at market.
-- The read is spread over many frames so the game does not stall. Nothing from the scan is uploaded, and sellers'
-- names are never kept.

local _, ns = ...

local GAP = 15 * 60            -- the game's own limit between whole-house reads
local STEP = 2500              -- auctions read each frame
local UNDER, MIN_SOLD = 0.8, 1 -- a deal is at least a fifth under the market price, on something that sells daily

local scan                     -- the read in hand: { n, at, items, tick, done }
local last                     -- the newest finished read: { at, auctions, items = { [id] = { low, qtyLow, qty } } }
ns._scan = function() return scan, last end

-- seconds until the game will allow another read (0 when it would now)
function ns.ScanWait()
  local at = ns.db and ns.db.scanAt or 0
  return math.max(0, GAP - (time() - at))
end

-- a read is trusted for ten minutes: after that the cheap ones have usually been bought
local FRESH = 10 * 60
function ns.ScanStale(at)
  at = at or (last and last.at)
  return at ~= nil and time() - at > FRESH
end

-- fold one auction into the per-item summary: price each, how many
function ns.ScanAdd(items, id, count, buyout)
  if not (id and id > 0 and buyout and buyout > 0 and count and count > 0) then return end
  local each = buyout / count
  local it = items[id]
  if not it then items[id] = { low = each, qtyLow = count, qty = count }; return end
  it.qty = it.qty + count
  if each < it.low then it.low, it.qtyLow = each, count
  elseif each == it.low then it.qtyLow = it.qtyLow + count end
end

-- what in a read is a deal against the Sync list's market prices
-- -> { { id, name, low, qty (at that price), market, off (percent under), profit (each, after the cut), sold } } best first
function ns.ScanDeals(items)
  local out = {}
  for id, it in pairs(items or {}) do
    local market, _, _, sold = ns.SitePrice(id)
    if market and (sold or 0) >= MIN_SOLD and it.low <= market * UNDER then
      local profit = math.floor(market * ns.Keep()) - math.ceil(it.low)
      if profit > 0 then
        out[#out + 1] = { id = id, name = ns.ItemName(id), low = math.ceil(it.low), qty = it.qtyLow, market = market,
          off = math.floor((1 - it.low / market) * 100 + 0.5), profit = profit, sold = sold,
          worth = profit * math.min(it.qtyLow, math.max(1, math.floor(sold))) }
      end
    end
  end
  table.sort(out, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return a.id < b.id end)
  return out
end

local function finish()
  local s = scan
  scan = nil
  last = { at = time(), auctions = s.n, items = s.items }
  for id, it in pairs(s.items) do ns.NoteLive(id, math.ceil(it.low), it.qty) end
  if ns.db and ns.db.debug then ns.db.debug.lastScan = time() .. " " .. s.n end
  if ns.ScanAlerts then pcall(ns.ScanAlerts, last) end      -- something on your lists is cheap: say so
  if s.done then pcall(s.done, last) end
end

local function step()
  local s = scan
  if not s then return end
  local stop = math.min(s.n, s.at + STEP)
  for i = s.at, stop - 1 do                     -- the game numbers these from nought
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = C_AuctionHouse.GetReplicateItemInfo(i)
    ns.ScanAdd(s.items, id, count, buyout)
  end
  s.at = stop
  if s.tick then pcall(s.tick, s.at, s.n) end
  if s.at >= s.n then finish()
  elseif C_Timer and C_Timer.After then C_Timer.After(0, function() pcall(step) end)
  else step() end
end

-- Start a whole-house read: from a click, or by itself ("auto") when the player has switched that on. A scan only
-- reads; the game does not ask for a click for it. tick(read so far, of how many), done(the finished read).
function ns.StartScan(clicked, tick, done)
  if clicked ~= true and not (clicked == "auto" and ns.db and ns.db.autoScan) then return nil, "a scan needs a click" end
  if not (C_AuctionHouse and C_AuctionHouse.ReplicateItems and C_AuctionHouse.GetNumReplicateItems) then return nil, "This game does not offer a whole-house read." end
  if scan then return nil, "A scan is already running." end
  local wait = ns.ScanWait()
  if wait > 0 then return nil, string.format("The game allows one scan every 15 minutes. Wait %d min.", math.ceil(wait / 60)) end
  ns.db.scanAt = time()
  scan = { asked = time(), n = 0, at = 0, items = {}, tick = tick, done = done, waiting = true }
  C_AuctionHouse.ReplicateItems()
  return "asked"
end

ns.On("REPLICATE_ITEM_LIST_UPDATE", function()
  if not (scan and scan.waiting) then return end
  scan.waiting = nil
  scan.n = ns.Try(C_AuctionHouse.GetNumReplicateItems) or 0
  if scan.n == 0 then finish() else step() end
end)
-- ---- scanning by itself: when the auction house opens and every fifteen minutes while it stays open ----
local open, turn = false, 0
local function auto()
  turn = turn + 1
  local mine = turn
  if not (open and ns.db and ns.db.autoScan and C_Timer and C_Timer.After) then return end
  local function again() if mine == turn then auto() end end
  local wait = ns.ScanWait()
  if scan then C_Timer.After(30, again); return end
  if wait > 0 then C_Timer.After(wait + 1, again); return end
  local started = ns.StartScan("auto", ns._dealsTick, function(read) if ns._dealsDone then pcall(ns._dealsDone, read) end end)
  C_Timer.After(started and 15 * 60 + 1 or 60, again)
end
ns.AutoScan = auto
ns.On("AUCTION_HOUSE_SHOW", function()
  open = true
  if ns.db and ns.db.autoScan and C_Timer and C_Timer.After then C_Timer.After(3, auto) end       -- let the window settle first
end)
ns.On("AUCTION_HOUSE_CLOSED", function() scan = nil; open = false; turn = turn + 1 end)

-- ---- the page ----
function ns.BuildDeals(page, overlay, ROWS)
  local C = ns.C
  local f = overlay(page)
  f.title:SetText("DEALS RIGHT NOW")
  f.note:SetText("Listed at least a fifth under the market price, on things that sell every day. Profit is each, after the cut, resold at market.")
  function f.paint()
    local rows = last and ns.ScanDeals(last.items) or {}
    local stale = ns.ScanStale()
    f.offset = math.max(0, math.min(tonumber(f.offset) or 0, #rows - ROWS))
    for i = 1, ROWS do
      local row, r = f.rows[i], rows[f.offset + i]
      if r then
        local icon = ns.RowIcon and ns.RowIcon(r)
        if icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
        row.name:SetText(r.name .. "  x" .. r.qty)
        if r.id then ns.PaintName(row.name, r.id) end
        row.mid:SetText(string.format("%s each, market %s (%d%% under), %s", ns.Coins(r.low), ns.Coins(r.market), r.off, ns.Pace(r.sold) or ""))
        ns.Colour(row.mid, C.dim)
        ns.Colour(row.name, stale and C.dim or C.text)
        row.right:SetText("+" .. ns.Coins(r.profit))
        ns.Colour(row.right, stale and C.dim or C.up)
        row.act.label:SetText("Look")
        local open = function() if page.ShowBuy then page.ShowBuy(r.id, r.name, r.qty, false) end end
        row.act:SetScript("OnClick", open)
        row:SetScript("OnClick", open)
        row.act:Show(); row:Show()
      else
        row:Hide()
      end
    end
    local wait = ns.ScanWait()
    if scan then f.scan.label:SetText("Scanning")
    else f.scan.label:SetText(wait > 0 and ("Scan in " .. math.ceil(wait / 60) .. " min") or "Scan the auction house") end
    if not last then
      if ns.HouseMismatch() then f.status:SetText(ns.NoPricesWhy() .. " Deals need this house's market prices.")
      elseif not scan then f.status:SetText("Press Scan to read every auction on this house. It takes a few seconds.") end
    elseif not scan then
      f.status:SetText(string.format("%d deals in %s auctions, read %s.", #rows, tostring(last.auctions), ns.Ago(last.at))
        .. (stale and " Prices have moved since: scan again before you buy." or ""))
    end
    if last and not scan then
      f.title:SetText("DEALS, SCANNED " .. string.upper(ns.Ago(last.at)))
    else
      f.title:SetText("DEALS RIGHT NOW")
    end
  end
  f.scan = ns.Button(f, "Scan the auction house", 170, function()
    local ok, result, why = pcall(ns.StartScan, true,
      function(at, n) f.status:SetText(string.format("Read %d of %d auctions", at, n)) end,
      function() pcall(f.paint) end)
    if not ok then f.status:SetText("The game refused: " .. tostring(result))
    elseif not result then f.status:SetText(tostring(why))
    else f.status:SetText("Asking the game for every auction") end
    pcall(f.paint)
  end, true)
  f.scan:SetPoint("BOTTOMRIGHT", -8, 6)
  -- off unless you tick it: a scan can make the game hitch for a moment on a big auction house
  f.auto = ns.Check(f, "Scan by itself every 15 minutes", function(on)
    ns.db.autoScan = on and true or nil
    if on then open = true; auto() end
    pcall(f.paint)
  end)
  f.auto:SetPoint("TOPRIGHT", -206, -1)                 -- on the heading's line, clear of the status text at the bottom
  if f.auto.SetChecked then f.auto:SetChecked(ns.db.autoScan and true or false) end
  ns._dealsTick = function(at, n) if f:IsShown() then f.status:SetText(string.format("Read %d of %d auctions", at, n)) end end
  ns._dealsDone = function() if f:IsShown() then pcall(f.paint) end end
  f.Open = function() pcall(f.paint) end
  -- the wait on the button and the age of the read tick over while the page is on screen
  local clock, since = CreateFrame("Frame", nil, f), 0
  clock:SetScript("OnUpdate", function(_, elapsed)
    since = since + (tonumber(elapsed) or 0)
    if since < 15 then return end
    since = 0
    if not scan then pcall(f.paint) end
  end)
  return f
end
