-- Buying, on the wowfah tab: find an item by typing, see whether today's price is cheap or dear against the market,
-- what any quantity would cost, what you already hold, and buy it without leaving the page. Stackable goods take two
-- presses (the game quotes the exact total, you confirm); a single item takes one press for one listing. Nothing is
-- ever bought except inside a click.

local _, ns = ...

-- ---- sums over the live listings ----
-- how many could be had at or under a price, leaving your own listings out -> quantity, what they cost
function ns.QtyUnder(ladder, limit)
  local qty, cost = 0, 0
  for _, step in ipairs(ladder and ladder.steps or {}) do
    if not step.mine and step.price <= limit then qty, cost = qty + step.qty, cost + step.qty * step.price end
  end
  return qty, cost
end

-- what buying `qty` costs by taking the cheapest listings first, leaving your own out
-- -> total (copper), how many could be had, the price of the dearest one taken
function ns.BuyCost(ladder, qty)
  local total, got, top = 0, 0, nil
  for _, step in ipairs(ladder and ladder.steps or {}) do
    if got >= qty then break end
    if not step.mine then
      local take = math.min(step.qty, qty - got)
      total, got, top = total + take * step.price, got + take, step.price
    end
  end
  return total, got, top
end

-- ---- the purchase itself ----
local deal             -- the purchase in hand: { id, qty, unit, total, state = "asking" | "quoted", tell }
ns._deal = function() return deal end

local function tell(what, ...)
  local d = deal
  if d and d.tell then pcall(d.tell, what, ...) end
end

-- Ask the game what `qty` of a stackable item costs right now. Only from a click. tell(what, ...) hears "quoted"
-- (unit, total), "bought", "failed" (why).
function ns.BuyStart(id, qty, clicked, hear)
  if clicked ~= true then return nil, "buying needs a click" end
  if not (C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase and id and qty and qty >= 1) then return nil, "nothing to buy" end
  deal = { id = id, qty = math.floor(qty), state = "asking", tell = hear }
  C_AuctionHouse.StartCommoditiesPurchase(id, deal.qty)
  return "asking"
end

-- Confirm the quote the game gave. Only from a click, and only for the quantity that was quoted.
function ns.BuyConfirm(clicked)
  if clicked ~= true then return nil, "buying needs a click" end
  if not (deal and deal.state == "quoted") then return nil, "there is no price from the game to confirm" end
  if GetMoney and (ns.Try(GetMoney) or 0) < deal.total then return nil, "You do not have " .. ns.Coins(deal.total) .. "." end
  deal.state = "confirming"
  C_AuctionHouse.ConfirmCommoditiesPurchase(deal.id, deal.qty)
  return "confirming"
end

function ns.BuyCancel()
  if deal and (deal.state == "asking" or deal.state == "quoted") and C_AuctionHouse and C_AuctionHouse.CancelCommoditiesPurchase then
    ns.Try(C_AuctionHouse.CancelCommoditiesPurchase)
  end
  deal = nil
end

-- Buy one listing of a single item at its buyout. Only from a click.
function ns.BuyListing(listing, clicked, hear)
  if clicked ~= true then return nil, "buying needs a click" end
  if not (listing and listing.auctionID and listing.price and C_AuctionHouse and C_AuctionHouse.PlaceBid) then return nil, "nothing to buy" end
  if GetMoney and (ns.Try(GetMoney) or 0) < listing.price then return nil, "You do not have " .. ns.Coins(listing.price) .. "." end
  deal = { auctionID = listing.auctionID, qty = listing.qty or 1, total = listing.price, state = "bidding", tell = hear }
  C_AuctionHouse.PlaceBid(listing.auctionID, listing.price)
  return "bidding"
end

ns.On("COMMODITY_PRICE_UPDATED", function(unit, total)
  if deal and deal.state == "asking" then
    deal.unit, deal.total, deal.state = tonumber(unit) or 0, tonumber(total) or 0, "quoted"
    tell("quoted", deal.unit, deal.total)
  end
end)
ns.On("COMMODITY_PRICE_UNAVAILABLE", function()
  if deal and deal.state == "asking" then tell("failed", "The game could not price that many. Try fewer."); deal = nil end
end)
ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
  if deal and deal.state == "confirming" then local d = deal; tell("bought", d.qty, d.total); deal = nil end
end)
ns.On("COMMODITY_PURCHASE_FAILED", function()
  if deal then tell("failed", "The game refused the purchase. The price may have changed: look again."); deal = nil end
end)
ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
  if deal and deal.state == "bidding" and deal.auctionID == auctionID then local d = deal; tell("bought", d.qty, d.total); deal = nil end
end)
ns.On("AUCTION_HOUSE_CLOSED", function() deal = nil end)

-- ---- what the search column shows ----
function ns.BuyRecent()
  ns.db.bought = ns.db.bought or {}
  return ns.db.bought
end

local function recall(id, name)
  local list = ns.BuyRecent()
  for i = #list, 1, -1 do if list[i].id == id then table.remove(list, i) end end
  table.insert(list, 1, { id = id, name = name })
  for i = #list, 13, -1 do list[i] = nil end
end

-- rows for the search column: matches for what is typed, or what was looked at last
function ns.BuySearch(text)
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local linked = tonumber(text:match("item:(%d+)"))
  if linked then return { { id = linked, name = ns.ItemName(linked), market = (ns.SitePrice(linked)) } }, "link" end
  if #text < 2 then
    local out = {}
    for _, e in ipairs(ns.BuyRecent()) do out[#out + 1] = { id = e.id, name = e.name, market = (ns.SitePrice(e.id)) } end
    return out, "recent"
  end
  return ns.FindItems(text:lower(), 12), "found"
end

-- ---- the page ----
local SEARCH_ROWS = 13

function ns.BuildBuy(page, overlay)
  local C = ns.C
  local f = overlay(page, true)
  f.title:SetText("BUY")
  f.note:SetText("")
  for _, row in ipairs(f.rows) do row:Hide() end        -- this page lays itself out; the overlay's rows are not used
  f.paint = function() end

  -- the search column
  f.box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  f.box:SetSize(236, 20)
  f.box:SetPoint("TOPLEFT", 16, -24)
  f.box:SetAutoFocus(false)
  f.hint = ns.Text(f, "small", C.dim)
  f.hint:SetPoint("TOPLEFT", 12, -50)
  f.found = {}
  for i = 1, SEARCH_ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(250, 24)
    row:SetPoint("TOPLEFT", 8, -66 - (i - 1) * 26)
    ns.Flat(row, C.panel, C.line)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 3, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = ns.Text(row, "small")
    row.name:SetPoint("LEFT", 26, 0)
    row.name:SetWidth(140)
    row.name:SetWordWrap(false)
    row.price = ns.Text(row, "small", C.dim)
    row.price:SetPoint("RIGHT", -6, 0)
    row:SetScript("OnEnter", function(self) ns.SetBorder(self, C.brass) end)
    row:SetScript("OnLeave", function(self) ns.SetBorder(self, C.line) end)
    row:SetScript("OnClick", function(self) if self.e then f.Pick(self.e.id, self.e.name) end end)
    f.found[i] = row
  end
  local function search()
    local rows, kind = ns.BuySearch(f.box:GetText())
    f.hint:SetText(kind == "recent" and (#rows > 0 and "LOOKED AT LATELY" or "Type a name, or shift-click an item into the box.")
      or (#rows == 0 and "No item called that is known yet." or "MATCHES, BEST SELLERS FIRST"))
    for i, row in ipairs(f.found) do
      local e = rows[i]
      row.e = e
      if e then
        local icon = ns.RowIcon and ns.RowIcon(e)
        if icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
        row.name:SetText(e.name)
        if ns.LiveKnown(e.id) then                 -- the game has just said what the lowest listing is
          local low = ns.LivePrice(e.id)
          local mark = ns.PriceMark(low, e.market)
          row.price:SetText(low and ("live " .. ns.Coins(low)) or "none listed")
          ns.Colour(row.price, mark == "cheap" and C.up or (mark == "dear" and C.down or C.brass))
        else
          row.price:SetText(e.market and ns.Coins(e.market) or "")
          ns.Colour(row.price, C.dim)
        end
        row:Show()
      else
        row:Hide()
      end
    end
  end
  f.Search = search
  -- when typing pauses, one request to the game prices every match on screen
  local turn = 0
  local function live()
    turn = turn + 1
    local mine = turn
    local function ask()
      if mine ~= turn then return end                     -- more was typed since
      local ids = {}
      for _, row in ipairs(f.found) do
        if row.e and not ns.LiveKnown(row.e.id) then ids[#ids + 1] = row.e.id end
      end
      if #ids > 0 then ns.PriceMany(ids, function() pcall(search) end) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.7, ask) else ask() end
  end
  f.Live = live
  f.box:SetScript("OnTextChanged", function() pcall(search); pcall(live) end)
  f.box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  f.box:SetScript("OnEnterPressed", function(self)
    local rows = ns.BuySearch(self:GetText())
    if rows[1] then f.Pick(rows[1].id, rows[1].name) end
    self:ClearFocus()
  end)

  -- the item in hand
  local card = CreateFrame("Frame", nil, f)
  card:SetPoint("TOPLEFT", 270, -4)
  card:SetPoint("BOTTOMRIGHT", -4, 4)
  card:Hide()
  f.card = card
  card.icon = card:CreateTexture(nil, "ARTWORK")
  card.icon:SetSize(26, 26)
  card.icon:SetPoint("TOPLEFT", 8, -6)
  card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  card.title = ns.Text(card, "body")
  card.title:SetPoint("TOPLEFT", 42, -6)
  card.facts = ns.Text(card, "small", C.dim)
  card.facts:SetPoint("TOPLEFT", 42, -22)
  card.verdict = ns.Text(card, "body")
  card.verdict:SetPoint("TOPLEFT", 8, -44)
  local head = ns.Text(card, "label")
  head:SetPoint("TOPLEFT", 8, -66)
  head:SetText("LISTED NOW, CHEAPEST FIRST")
  card.ladder = {}
  for i = 1, 6 do
    card.ladder[i] = ns.Text(card, "small")
    card.ladder[i]:SetPoint("TOPLEFT", 8, -68 - i * 15)
  end
  card.graph = ns.Graph(card, 250, 96)
  card.graph:SetPoint("TOPRIGHT", -6, -42)

  local many = ns.Text(card, "label")
  many:SetPoint("TOPLEFT", 8, -176)
  many:SetText("HOW MANY")
  card.qty = CreateFrame("EditBox", nil, card, "InputBoxTemplate")
  card.qty:SetSize(56, 20)
  card.qty:SetPoint("TOPLEFT", 12, -194)
  card.qty:SetAutoFocus(false)
  if card.qty.SetNumeric then card.qty:SetNumeric(true) end
  card.sum = ns.Text(card, "small")
  card.sum:SetPoint("TOPLEFT", 8, -224)
  card.sum:SetWidth(470)
  card.yours = ns.Text(card, "small", C.dim)
  card.yours:SetPoint("TOPLEFT", 8, -244)
  card.yours:SetWidth(470)
  card.yours:SetWordWrap(true)
  card.status = ns.Text(card, "small", C.brass)
  card.status:SetPoint("BOTTOMLEFT", 8, 36)
  card.status:SetWidth(470)

  local function want() return math.max(1, math.floor(tonumber(card.qty:GetText()) or 1)) end
  local function sums()
    local L = card.ladder_
    if not L then card.sum:SetText(""); return end
    if card.single then
      local l = L.listings[1]
      card.sum:SetText(l and ("The cheapest one is " .. ns.Coins(l.price) .. ". One press buys that one.") or "None is listed with a buyout.")
      return
    end
    local n = want()
    local total, got, top = ns.BuyCost(L, n)
    if got == 0 then card.sum:SetText("Nothing is listed.")
    else
      card.sum:SetText(string.format("%d cost %s: %s each on average, the dearest at %s%s", got, ns.Coins(total), ns.Coins(total / got), ns.Coins(top),
        got < n and (". Only " .. got .. " are listed") or ""))
    end
  end
  local function setQty(n)
    ns.BuyCancel()
    card.qty:SetText(tostring(math.max(1, math.floor(n))))
    card.buy.label:SetText("Buy")
    card.status:SetText("")
    sums()
  end
  card.qty:SetScript("OnTextChanged", function(_, user) if user then ns.BuyCancel(); card.buy.label:SetText("Buy"); card.status:SetText(""); pcall(sums) end end)
  card.qty:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  card.qty:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  -- quick picks the game's own screen does not have
  local under = ns.Button(card, "All under market", 124, function()
    local market = ns.SitePrice(card.id)
    if not (market and card.ladder_) then card.status:SetText("There is no market price for this item to compare with."); return end
    local n = ns.QtyUnder(card.ladder_, market)
    if n == 0 then card.status:SetText("Nothing is listed under the market price of " .. ns.Coins(market) .. ".") else setQty(n) end
  end)
  under:SetPoint("LEFT", card.qty, "RIGHT", 10, 0)
  local cheapest = ns.Button(card, "Cheapest price only", 134, function()
    local L = card.ladder_
    local step
    for _, s in ipairs(L and L.steps or {}) do if not s.mine then step = s; break end end
    if step then setQty(step.qty) end
  end)
  cheapest:SetPoint("LEFT", under, "RIGHT", 6, 0)
  card.needs = ns.Button(card, "What my list needs", 134, function() if card.need then setQty(card.need) end end)
  card.needs:SetPoint("LEFT", cheapest, "RIGHT", 6, 0)

  local function heard(what, a, b)
    if what == "quoted" then
      card.buy.label:SetText("Confirm")
      card.status:SetText(string.format("The game quotes %s for %d (%s each). Press Confirm to buy.", ns.Coins(b), want(), ns.Coins(a)))
    elseif what == "bought" then
      card.buy.label:SetText("Buy")
      local msg = string.format("Bought %d for %s. It is in your mail.", a, ns.Coins(b))
      local nextRow
      if card.fromList then
        ns.ListBought(card.id, a)
        nextRow = ns.ListNext()
      end
      if nextRow then
        f.Pick(nextRow.id, nextRow.name, nextRow.need, true)
        card.status:SetText(msg .. " Next on the list.")
      else
        local wasList = card.fromList
        f.Pick(card.id, card.name, nil, false)
        card.status:SetText(msg .. (wasList and " That was the last thing on the list." or ""))
      end
    else
      card.buy.label:SetText("Buy")
      card.status:SetText(tostring(a or "The purchase did not go through."))
    end
  end
  -- every purchase starts here, inside a click
  card.buy = ns.Button(card, "Buy", 120, function()
    if not card.ladder_ then card.status:SetText("Wait for the listings first."); return end
    local d = ns._deal()
    local ok, result, why
    if card.single then
      local l = card.ladder_.listings[1]
      if not l then card.status:SetText("None is listed with a buyout."); return end
      ok, result, why = pcall(ns.BuyListing, l, true, heard)
      if ok and result then card.status:SetText("Buying the one at " .. ns.Coins(l.price)) end
    elseif d and d.state == "quoted" and d.id == card.id and d.qty == want() then
      ok, result, why = pcall(ns.BuyConfirm, true)
      if ok and result then card.status:SetText("Buying") end
    else
      ok, result, why = pcall(ns.BuyStart, card.id, want(), true, heard)
      if ok and result then card.status:SetText("Asking the game what that costs") end
    end
    if not ok then card.status:SetText("The game refused: " .. tostring(result))
    elseif not result then card.status:SetText(tostring(why)) end
  end, true)
  card.buy:SetPoint("BOTTOMLEFT", 8, 8)
  local toList = ns.Button(card, "Add to list", 96, function()
    local e, why = ns.ListAdd("", want(), card.id)
    if e then e.name = card.name end
    local lists, at = ns.Lists()
    card.status:SetText(e and ("Added to " .. lists[at].name .. ".") or tostring(why))
  end)
  toList:SetPoint("LEFT", card.buy, "RIGHT", 8, 0)
  local game = ns.Button(card, "Open in the game's Buy tab", 180, function() ns.OpenBuy(card.name) end)
  game:SetPoint("LEFT", toList, "RIGHT", 8, 0)

  local function fill(ladder, b)
    if not ladder then
      card.ladder[1]:SetText("The game has not answered. Click the item again to retry.")
      ns.Colour(card.ladder[1], C.brass)
      return
    end
    card.ladder_ = ladder
    card.single = b and b.commodity == false
    for i = 1, #card.ladder do
      local step = ladder.steps[i]
      if step then
        card.ladder[i]:SetText(string.format("%s   x%d%s", ns.Coins(step.price), step.qty, step.mine and "   yours" or ""))
        ns.Colour(card.ladder[i], step.mine and C.brass or C.text)
      else
        card.ladder[i]:SetText(i == 1 and "Nothing is listed right now." or "")
        ns.Colour(card.ladder[i], C.dim)
      end
    end
    if #ladder.steps > #card.ladder then card.ladder[#card.ladder]:SetText(string.format("and %d more prices above", #ladder.steps - #card.ladder + 1)) end
    local market = ns.SitePrice(card.id)
    local low = ladder.other and ladder.other.price
    local mark, pct = ns.PriceMark(low, market)
    if mark then
      local words = { cheap = "Cheap today", usual = "About the usual price", dear = "Dear today" }
      card.verdict:SetText(words[mark] .. ": lowest " .. ns.Coins(low) .. (pct ~= 0 and string.format(", %d%% %s the market price", math.abs(pct), pct < 0 and "under" or "over") or ", the market price"))
      ns.Colour(card.verdict, mark == "cheap" and C.up or (mark == "dear" and C.down or C.text))
    else
      card.verdict:SetText(low and ("Lowest " .. ns.Coins(low)) or "")
      ns.Colour(card.verdict, C.text)
    end
    if card.single then card.qty:SetText("1") end
    local values, label = ns.GraphSeries(card.id)
    card.graph:Set(values, label, market)
    sums()
  end

  -- open an item: what is known shows at once, the listings a moment later
  function f.Pick(id, name, need, fromList)
    ns.BuyCancel()
    card.id, card.name, card.need, card.fromList, card.ladder_, card.single = id, name or ns.ItemName(id), need, fromList, nil, nil
    recall(id, card.name)
    card.title:SetText(card.name)
    local icon = ns.RowIcon and ns.RowIcon({ id = id })
    if icon then card.icon:SetTexture(icon); card.icon:Show() else card.icon:Hide() end
    local market, _, _, sold = ns.SitePrice(id)
    local parts = {}
    if market then parts[#parts + 1] = "market " .. ns.Coins(market) end
    if sold then parts[#parts + 1] = ns.Pace(sold) or "" end
    local change = ns.WeekChange and ns.WeekChange(id)
    if change then parts[#parts + 1] = ns.WeekText(change) end
    card.facts:SetText(#parts > 0 and table.concat(parts, "   ") or "No market price for this item in the Sync list")
    card.verdict:SetText("")
    for i = 1, #card.ladder do card.ladder[i]:SetText("") end
    card.ladder[1]:SetText("Reading the listings")
    ns.Colour(card.ladder[1], C.dim)
    card.qty:SetText(tostring(need or 1))
    card.buy.label:SetText("Buy")
    card.status:SetText("")
    card.sum:SetText("")
    if need then card.needs:Show() else card.needs:Hide() end
    -- what it means for you
    local have, inBags, inBank = ns.Held(id)
    local mine = {}
    if have > 0 then mine[#mine + 1] = string.format("You hold %d (%d in your bags, %d in the bank).", have, inBags, inBank) end
    local s = ns.ItemStats and ns.ItemStats(id)
    if s and (s.boughtQty or 0) > 0 then mine[#mine + 1] = "You paid " .. ns.Coins(s.boughtGross / s.boughtQty) .. " each on average." end
    if market then mine[#mine + 1] = "Resold at the market price, one leaves you " .. ns.Coins(market * ns.Keep()) .. " after the cut." end
    card.yours:SetText(table.concat(mine, " "))
    local values, label = ns.GraphSeries(id)
    card.graph:Set(values, label, market)
    card:Show()
    if not ns.LookKey(id, nil, function(ladder, b) if card.id == id then pcall(fill, ladder, b) end end) then
      card.ladder[1]:SetText("The game would not look this item up.")
    end
  end
  f:SetScript("OnShow", function() pcall(search); pcall(live) end)
  return f
end
