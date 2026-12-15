-- Posting that works: a panel beside the auction house listing what in your bags is worth posting, a list of what
-- came back unsold with a suggestion for each, a note at the mailbox of what is waiting, and a small notice when
-- something sells. One click puts an item in the game's own sell frame; you set the price and press Post yourself.

local _, ns = ...

local ROWS = 12

-- ---- what came back unsold, and what to do about it ----
-- { id, name, failed, sold, posted, lost, advice } worst first
function ns.Unsold()
  local out = {}
  for id, s in pairs(ns.AllItemStats and ns.AllItemStats() or {}) do
    if (s.nFailed or 0) > 0 then
      local v = ns.Verdict(id)
      local _, _, lowest = ns.SitePrice(id)
      local advice
      if v and v.market and v.best == "vendor" then
        advice = "Vendor it: " .. ns.Coins(v.vendor) .. " each"
      elseif s.nFailed >= 3 and s.nSales == 0 then
        advice = "Stop posting it: never sold in " .. s.nFailed .. " tries"
      elseif v and v.slow then
        advice = "Rarely sells: post it for the longest time, or keep it"
      elseif lowest and lowest > 0 then
        advice = "Relist near " .. ns.Coins(lowest) .. ", the lowest listed"
      elseif v and v.market then
        advice = "Relist near " .. ns.Coins(v.market) .. ", the market price"
      else
        advice = "Check the price before relisting"
      end
      out[#out + 1] = { id = id, name = s.name, failed = s.nFailed, sold = s.nSales, posted = s.nPosted, lost = s.lost, advice = advice }
    end
  end
  table.sort(out, function(a, b) if a.lost ~= b.lost then return a.lost > b.lost end return a.id < b.id end)
  return out
end

-- ---- the panel beside the auction house ----
local panel

-- everything in the bags that can be traded, most of it first: the list when there are no market prices to rank by
function ns.BagTradeable()
  local by, out = {}, {}
  for _, it in ipairs(ns.BagItems(true)) do
    if not it.bound and it.quality ~= 0 then
      local r = by[it.id]
      if not r then
        r = { id = it.id, name = ns.ItemName and ns.ItemName(it.id) or ("item " .. it.id), qty = 0, act = "Auction", bag = it.bag, slot = it.slot }
        by[it.id] = r
        out[#out + 1] = r
      end
      r.qty = r.qty + it.qty
    end
  end
  table.sort(out, function(a, b) if a.qty ~= b.qty then return a.qty > b.qty end return a.id < b.id end)
  return out
end

-- why there are no market prices, in one short line
function ns.NoPricesWhy()
  local list, mine = ns.HouseMismatch()
  if list then return "Prices are for " .. list .. ", not this character." end
  local age = ns.PricesAge and ns.PricesAge()
  if age and age > 36 * 3600 then
    local days = math.floor(age / 86400 + 0.5)
    return string.format("The price list is %d day%s old, so it is not used. Open wowfah Sync, then type /reload.", days, days == 1 and "" or "s")
  end
  local app = type(WowfahSyncApp) == "table"
  if app then return "No market prices yet. wowfah Sync writes them within a minute: then type /reload." end
  return "No market prices: they come from the free wowfah Sync app. You can still post from here."
end

-- the lines of the list: what is worth auctioning by the market prices, or with no usable price list, everything
-- in the bags that can be traded. -> rows, whether there are market prices, the plan the rows came from
function ns.PostRows()
  local plan = ns.BagPlan(ns.BagItems(true))
  -- a list that is too old or for another house counts as no list: then everything tradeable is shown
  local priced = ns.PricesUsable and ns.PricesUsable() or false
  if not priced then return ns.BagTradeable(), false, plan end
  local rows, have = {}, {}
  for _, r in ipairs(plan.rows) do if r.act == "Auction" then rows[#rows + 1] = r; have[r.id] = true end end
  -- then everything else that can be traded, so nothing in the bags is ever left out: what has no market price in
  -- the list (random-stat gear, things nobody is selling), and after those what a vendor pays more for
  local extra, noPrice, vendorMore = {}, {}, {}
  for _, it in ipairs(ns.BagItems(true)) do
    if it.id and not it.bound and (it.quality or 1) ~= 0 and not have[it.id] then
      local r = extra[it.id]
      if not r then
        local unpriced = not ns.SitePrice(it.id)
        r = { id = it.id, name = ns.ItemName and ns.ItemName(it.id) or ("item " .. it.id), qty = 0, act = "Auction", bag = it.bag, slot = it.slot,
          unpriced = unpriced, vendorMore = not unpriced, pace = unpriced and "no market price" or "a vendor pays more" }
        extra[it.id] = r
        local to = unpriced and noPrice or vendorMore
        to[#to + 1] = r
      end
      r.qty = r.qty + (it.qty or 1)
    end
  end
  for _, r in ipairs(noPrice) do rows[#rows + 1] = r end
  for _, r in ipairs(vendorMore) do rows[#rows + 1] = r end
  return rows, true, plan
end

local function refresh()
  if not (panel and panel:IsShown()) then return end
  local rows, priced, plan = ns.PostRows()
  local wrongList, wrongMine = ns.HouseMismatch()
  panel.rowsData = rows
  local top = math.max(0, math.min(tonumber(panel.offset) or 0, #rows - ROWS))
  panel.offset = top
  if priced then panel.total:SetText(#rows > 0 and ("All of it leaves you " .. ns.Coins(plan.auction) .. (panel.liveAt and time() - panel.liveAt <= 600 and (". Live prices read " .. ns.AgoShort(panel.liveAt)) or "")) or "")
  else panel.total:SetText(ns.NoPricesWhy()) end
  if panel.bank then panel.bank:SetText(ns.BankLine and ns.BankLine() or "") end
  local sellBox = type(panel.sell) == "table" and panel.sell or nil
  if sellBox and sellBox.item then
    for _, t in ipairs(panel.side) do t:SetText("") end
    panel.sideTitle:SetText("")
  elseif type(panel.side) == "table" and wrongList then         -- say plainly that the price list is for somewhere else, and what to do
    panel.sideTitle:SetText("THE PRICE LIST IS FOR ANOTHER AUCTION HOUSE")
    local say = { "The wowfah Sync list on this computer is for " .. wrongList .. ".", "You are on " .. wrongMine .. ", so its market prices are not shown.",
      "To get this character's prices: press Save and sync in the ledger,", "wait a minute for the Sync app, then type /reload.",
      "Until then this page works from the live listings, which are always right." }
    for i, t in ipairs(panel.side) do t:SetText(say[i] or "") end
  elseif type(panel.side) == "table" then      -- the tab's page: the worst of what came back, each with its advice under it
    panel.sideTitle:SetText("CAME BACK UNSOLD")
    local back = ns.Unsold()
    for i = 1, #panel.side, 2 do
      local u = back[(i + 1) / 2]
      panel.side[i]:SetText(u and string.format("%s: came back %d time%s, %s in deposits lost", u.name, u.failed, u.failed == 1 and "" or "s", ns.Coins(u.lost)) or "")
      if panel.side[i + 1] then panel.side[i + 1]:SetText(u and u.advice or "") end
    end
    if #back == 0 then panel.side[1]:SetText("Nothing has come back unsold.") end
  end
  for i = 1, ROWS do
    local line, r = panel.lines[i], rows[top + i]
    line.row = r
    if r then
      line.name:SetText(r.name .. (r.qty > 1 and (" x" .. r.qty) or ""))
      ns.PaintName(line.name, r.id, r.quality)
      local low = ns.LiveKnown(r.id) and ns.LivePrice(r.id)
      if ns.LiveKnown(r.id) then
        line.value:SetText(low and ("live " .. ns.Coins(low)) or "none listed")
        ns.Colour(line.value, ns.C.brass)
      elseif r.each then
        line.value:SetText(ns.Coins(r.each))
        ns.Colour(line.value, ns.C.up)
      else                                           -- no market price: the best guide there is, marked as one
        local guess = ns.GuessPrice(r.id)
        line.value:SetText(guess and ("about " .. ns.Coins(guess)) or "")
        ns.Colour(line.value, ns.C.dim)
      end
      line.pace:SetText(r.pace or "")
      local icon = ns.RowIcon and ns.RowIcon(r)
      if icon then line.icon:SetTexture(icon); line.icon:Show() else line.icon:Hide() end
      line:Show()
    else
      line:Hide()
    end
  end
  if #rows == 0 then
    panel.empty:SetText(priced and "Nothing in your bags beats the vendor at auction right now." or "Nothing in your bags can be traded.")
    panel.empty:Show()
  else
    panel.empty:Hide()
  end
end
ns.RefreshPostPanel = refresh

-- put one of an item into the game's sell frame. The game fills in today's lowest price itself.
local function offer(row)
  if not (row and row.bag and AuctionHouseFrame and AuctionHouseFrame.SetPostItem and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return false end
  local where = ItemLocation:CreateFromBagAndSlot(row.bag, row.slot)
  AuctionHouseFrame:SetPostItem(where)
  return true
end
ns._offer = offer

local function build(parent, page)
  local C = ns.C
  local f = CreateFrame("Frame", "WowfahLedgerPostPanel", parent)
  if page then                                 -- fills the auction house below its title, like the game's own pages
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -64)
    f:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -12, 32)
  else
    f:SetSize(262, 78 + ROWS * 30)
    f:SetPoint("TOPLEFT", parent, "TOPRIGHT", 3, 0)
  end
  ns.Flat(f, C.bg, C.line)
  f:EnableMouse(true)
  local title = ns.Text(f, "label")
  title:SetPoint("TOPLEFT", 10, -9)
  title:SetText(page and "WORTH POSTING" or "WORTH POSTING FROM YOUR BAGS")
  if page then
    -- beside the list: what came back unsold and what to do about each
    f.sideTitle = ns.Text(f, "label")
    f.sideTitle:SetPoint("TOPLEFT", 284, -9)
    f.sideTitle:SetText("CAME BACK UNSOLD")
    f.side = {}
    for i = 1, 9 do
      local t = ns.Text(f, "small", i % 2 == 1 and C.text or C.dim)
      t:SetPoint("TOPLEFT", 284, -34 - (i - 1) * 17 - math.floor((i - 1) / 2) * 6)
      t:SetWidth(480)
      t:SetWordWrap(false)
      f.side[i] = t
    end
    f.help = ns.Text(f, "small", C.dim)
    f.help:SetPoint("BOTTOMLEFT", 284, 7)
    f.help:SetText("Click a line to see its listings, a price to post at and its graph.")
    f.sell = ns.BuildSell(f)
    if ns.BuildPages then pcall(ns.BuildPages, f) end
  else
    local x = ns.Button(f, "x", 22, function() ns.ShowPostPanel(false); ns.Print("The posting list is hidden. /wowfah post brings it back.") end)
    x:SetPoint("TOPRIGHT", -6, -5)
  end
  f.bank = ns.Text(f, "small", C.brass)
  f.bank:SetPoint("BOTTOMLEFT", 10, 7)
  f.bank:SetWidth(244)
  f.bank:SetWordWrap(false)
  f.total = ns.Text(f, "small", C.dim)
  f.total:SetPoint("TOPLEFT", 10, -26)
  f.total:SetWidth(250)
  f.total:SetWordWrap(false)
  if page then
    -- one request to the game prices every line of the list as it stands this minute
    f.liveButton = ns.Button(f, "Live prices", 78, function()
      local ids = {}
      for _, r in ipairs(f.rowsData or {}) do ids[#ids + 1] = r.id end
      if #ids == 0 then return end
      f.total:SetText("Asking the game")
      if not ns.PriceMany(ids, function(found)
        if found then f.liveAt = time() end
        pcall(ns.RefreshPostPanel)
        if not found then f.total:SetText("The game did not answer. Try again in a moment.") end
      end, function() pcall(ns.RefreshPostPanel) end) then f.total:SetText("The game would not price the list.") end
    end)
    f.liveButton:SetHeight(18)
    f.liveButton:SetPoint("TOPLEFT", 184, -5)
  end
  ns.Rule(f, -44)
  f.empty = ns.Text(f, "small", C.dim)
  f.empty:SetPoint("TOPLEFT", 10, -56)
  f.empty:SetWidth(240)
  f.lines = {}
  for i = 1, ROWS do
    local line = CreateFrame("Button", nil, f)
    ns.RowLine(line)
    line:SetSize(250, 28)
    line:SetPoint("TOPLEFT", 6, -48 - (i - 1) * 30)
    ns.Flat(line, C.panel, C.line)
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetSize(20, 20)
    line.icon:SetPoint("LEFT", 4, 0)
    line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    line.name = ns.Text(line, "small")
    line.name:SetPoint("TOPLEFT", 29, -3)
    line.name:SetWidth(140)
    line.name:SetWordWrap(false)
    line.pace = ns.Text(line, "small", C.dim)
    line.pace:SetPoint("BOTTOMLEFT", 29, 3)
    line.value = ns.Text(line, "small", C.up)
    line.value:SetPoint("RIGHT", -7, 0)
    line.value:SetJustifyH("RIGHT")
    line:SetScript("OnClick", function(self)
      if f.sell and self.row then pcall(ns.SellPick, f, self.row) else pcall(offer, self.row) end
    end)
    line:SetScript("OnEnter", function(self)
      ns.SetBorder(self, C.brass)
      if not (GameTooltip and self.row) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(self.row.name)
      for _, l in ipairs(ns.ItemLines(self.row.id)) do GameTooltip:AddDoubleLine(l[1], l[2], C.brass[1], C.brass[2], C.brass[3], 1, 1, 1) end
      GameTooltip:AddLine(f.sell and "Click to see its listings and a price to post at." or "Click to put it in the sell box. You set the price and post.", 0.6, 0.65, 0.6)
      GameTooltip:Show()
    end)
    line:SetScript("OnLeave", function(self) ns.SetBorder(self, C.line); if GameTooltip then GameTooltip:Hide() end end)
    f.lines[i] = line
  end
  if f.EnableMouseWheel then
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, (self.offset or 0) - delta * 3); refresh() end)
  end
  return f
end
ns._buildPost = build

-- ---- the sell box on the tab's page: one item's listings, a price and length filled in, the deposits, and Post ----
local LENGTH = { "2 hours", "8 hours", "24 hours" }

-- what the box says for a price, quantity and length: the deposit and what is kept if it all sells
function ns.SellSum(w, qty, each, duration)
  local deposit = (ns.Deposits(w, qty))[duration] or 0
  local gross = each * qty
  return { deposit = deposit, gross = gross, keep = math.floor(gross * ns.Keep()), cut = gross - math.floor(gross * ns.Keep()) }
end

local function priceOf(box)
  local function n(e) return math.max(0, math.floor(tonumber(e:GetText()) or 0)) end
  return n(box.gold) * 10000 + n(box.silver) * 100 + n(box.copper)
end

local function setPrice(box, copper)
  copper = math.max(0, math.floor((copper or 0) + 0.5))
  box.gold:SetText(copper >= 10000 and tostring(math.floor(copper / 10000)) or "")
  box.silver:SetText(copper >= 100 and tostring(math.floor(copper % 10000 / 100)) or "")
  box.copper:SetText(copper > 0 and tostring(copper % 100) or "")
end

local function sellPaint(box)
  local C = ns.C
  local w = type(box.want) == "table" and box.want or nil
  local qty = math.max(1, math.floor(tonumber(box.qty:GetText()) or 1))
  local each = priceOf(box)
  box.values = { qty = qty, each = each, duration = box.duration }
  local deposits = w and ns.Deposits(w, qty) or {}
  for d = 1, 3 do               -- exactly one length is marked, whatever the pointer is over
    box.lengths[d].label:SetText(LENGTH[d] .. (deposits[d] and ("  " .. ns.Coins(deposits[d])) or ""))
    ns.SetBorder(box.lengths[d], d == box.duration and C.brass or C.line)
    ns.Colour(box.lengths[d].label, d == box.duration and C.brass or C.text)
  end
  for _, b in ipairs(box.picks or {}) do            -- the pricing you chose last is marked, as the length is
    local on = b.pick and ns.db.sellPick == b.pick.key
    ns.SetBorder(b, on and C.brass or C.line)
    if b.label then ns.Colour(b.label, on and C.brass or C.text) end
  end
  if not w then box.keep:SetText(""); return end
  if each > 0 then
    local sum = ns.SellSum(w, qty, each, box.duration)
    local vendor = ns.VendorPrice(w.id)
    if vendor and each * ns.Keep() <= vendor then
      box.keep:SetText(string.format("|cffde644fA vendor pays %s each. At this price you keep %s each after the cut.|r", ns.Coins(vendor), ns.Coins(math.floor(each * ns.Keep()))))
    else
      box.keep:SetText(string.format("If it sells you keep %s  (cut %s, deposit %s back)", ns.Coins(sum.keep), ns.Coins(sum.cut), ns.Coins(sum.deposit)))
    end
  else
    box.keep:SetText("Set a price in gold, silver and copper")
  end
end

local function sellFill(box, ladder, w)
  box.ladder_ = ladder
  if box.item then ns.UpdateListings(box, box.item.name or ns.ItemName(box.item.id), ladder) end
  local C = ns.C
  local silent = not ladder      -- the game did not answer: the box is still filled, from what is known without it
  if silent and not w then
    box.ladder[1]:SetText("The game has not answered.")
    ns.Colour(box.ladder[1], C.brass)
    return
  end
  ladder = ladder or ns.Ladder({})
  box.want = w
  local id = w.id
  for i = 1, #box.ladder do
    local step = ladder.steps[i]
    if step then
      box.ladder[i]:SetText(string.format("%s   x%d%s%s", ns.Coins(step.price), step.qty, step.mine and "   yours" or "",
        ladder.outlier == step and "   a lone low listing, ignored" or ""))
      ns.Colour(box.ladder[i], step.mine and C.brass or (ladder.outlier == step and C.dim or C.text))
    else
      box.ladder[i]:SetText(silent and (i == 1 and "The game has not answered." or i == 2 and "Click the item again to retry." or "")
        or (i == 1 and "Nothing is listed right now." or ""))
      ns.Colour(box.ladder[i], silent and C.brass or C.dim)
    end
  end
  if #ladder.steps > #box.ladder then box.ladder[#box.ladder]:SetText(string.format("and %d more prices above", #ladder.steps - #box.ladder + 1)) end
  local deposit = (ns.Deposits(w, 1))[ns.db.sellLength or 3] or 0
  local s = ns.Suggest(id, ladder, deposit)
  box.can = math.max(1, ns.CanPost(w))
  box.picks_ = ns.PricePicks(id, ladder, deposit)
  for i, b in ipairs(box.picks or {}) do
    local pick = box.picks_[i]
    b.pick = pick
    if b.SetAlpha then b:SetAlpha(pick and pick.price and 1 or 0.35) end
  end
  local kept = tonumber(box.keepQty)
  box.qty:SetText(tostring(kept and math.max(1, math.min(kept, box.can)) or box.can))
  -- the pricing you pressed last is used for every item it can be worked out for; otherwise the suggestion
  local usual
  local wantPick, own = ns.db.sellPick, false
  if ns.PickFor then wantPick, own = ns.PickFor(id) end
  for _, pick in ipairs(box.picks_) do if pick.key == wantPick and pick.price then usual = pick end end
  local asked, raised = usual and usual.price or s and s.price or 0, false
  if ns.FloorPrice then asked, raised = ns.FloorPrice(id, asked) end       -- never under the least you set for this item
  setPrice(box, asked)
  if box.paintRule then pcall(box.paintRule) end
  if not ns.db.sellLength then box.duration = s and s.duration or 3 end      -- a length you have chosen stays, for every item
  local notes = {}
  if silent then notes[#notes + 1] = "|cffd4a44cWithout the live listings this is a guide.|r" end
  if ladder.versions == "other" then notes[#notes + 1] = "|cffd4a44cOnly other versions of this item are listed, so their prices are a guide.|r" end
  if usual then notes[#notes + 1] = usual.label .. (own and ", your pricing for this item: " or ", your usual pricing: ") .. usual.why .. "."
  elseif s then notes[#notes + 1] = (s.guess and "|cffd4a44cA guide, not a live price:|r " or "Price: ") .. s.why .. "." end
  if not usual and wantPick and s then notes[#notes + 1] = "Your usual pricing has nothing to work from here." end
  if asked < 1 then notes[#notes + 1] = "|cffd4a44cThere is no price on record for this item: type the price you want.|r" end
  if raised then notes[#notes + 1] = "|cffd4a44cHeld at " .. ns.Coins(asked) .. ", the least you set for this item.|r" end
  local fits, sold = nil, nil
  if ns.SuggestQty then fits, sold = ns.SuggestQty(id, box.can, box.duration) end
  if fits then notes[#notes + 1] = string.format("About %s sell a day, so about %d should sell while this is up; the rest may come back.", tostring(sold), fits) end
  if usual then
    local vendor = ns.VendorPrice(id)
    s = { vendorBetter = vendor and usual.price * ns.Keep() <= vendor and vendor or nil }
  end
  if s and s.vendorBetter then notes[#notes + 1] = "|cffde644fA vendor pays " .. ns.Coins(s.vendorBetter) .. " each, more than this leaves you.|r" end
  if s and s.underMarket then notes[#notes + 1] = "|cffd4a44cThe lowest is far under the market price of " .. ns.Coins(s.underMarket) .. ". It may be worth waiting.|r" end
  box.why:SetText(table.concat(notes, " "))
  local values, label = ns.GraphSeries(id)             -- the look just taken may have added a point
  box.graph:Set(values, label, (ns.SitePrice(id)))
  sellPaint(box)
end

-- what the addon already knows about the item, shown the moment it is picked
local function sellKnown(box, row)
  local id = row.id
  local market, _, _, sold = ns.SitePrice(id)
  local parts = {}
  if market then parts[#parts + 1] = "market " .. ns.Coins(market) end
  if sold then parts[#parts + 1] = (ns.Pace(sold) or "") end
  local through = ns.SellThrough(id)
  if through then parts[#parts + 1] = "sell-through about " .. through .. "%" end
  local change = ns.WeekChange and ns.WeekChange(id)
  if change then parts[#parts + 1] = ns.WeekText(change) end
  box.facts:SetText(#parts > 0 and table.concat(parts, "   ") or "No market price for this item in the Sync list")
  local values, label = ns.GraphSeries(id)
  box.graph:Set(values, label, market)
  local lines = ns.ItemLines and ns.ItemLines(id) or {}
  for i = 1, #box.own do
    local l = lines[i]
    box.own[i]:SetText(l and (l[1] .. ": " .. l[2]) or "")
  end
end

function ns.SellPick(page, row, again)
  local box = page.sell
  box.item, box.want, box.reload = row, nil, nil
  if not again then box.keepQty = nil; box.status:SetText("") end
  box.duration = ns.db.sellLength or box.duration
  box.title:SetText(row.name .. (row.qty > 1 and ("   x" .. row.qty) or ""))
  ns.PaintName(box.title, row.id, row.quality)
  local icon = ns.RowIcon and ns.RowIcon(row)
  if icon then box.icon:SetTexture(icon); box.icon:Show() else box.icon:Hide() end
  for i = 1, #box.ladder do box.ladder[i]:SetText("") end
  box.ladder_ = nil
  ns.UpdateListings(box, row.name, nil)
  box.ladder[1]:SetText("Reading the listings")
  ns.Colour(box.ladder[1], ns.C.dim)
  box.qty:SetText(""); setPrice(box, 0); box.why:SetText("")
  box.picks_ = nil                               -- the last item's prices must never be offered for this one
  for _, b in ipairs(box.picks or {}) do b.pick = false; if b.SetAlpha then b:SetAlpha(0.35) end end
  pcall(sellKnown, box, row)
  box:Show()
  if page.help then page.help:Hide() end
  pcall(sellPaint, box)
  pcall(ns.RefreshPostPanel)
  local sent = ns.LookAt(row, function(ladder, w) if box.item == row then pcall(sellFill, box, ladder, w) end end)
  if not sent then
    box.ladder[1]:SetText("The game would not look this item up. Use Open in the Sell tab.")
  end
end

-- after a post: the same item again if any is left in the bags, else the next thing worth posting, else the list
local function sellNext(page)
  local box = page.sell
  local row = box.item
  if not row then return end
  box.reload = nil
  local bag, slot, n = ns.FindInBags(row.id)
  if bag then
    ns.SellPick(page, { id = row.id, name = row.name, qty = n, bag = bag, slot = slot, each = row.each, pace = row.pace }, true)
    return
  end
  local nextRow
  for _, r in ipairs((ns.PostRows())) do
    if r.id ~= row.id and r.bag then nextRow = r; break end
  end
  if nextRow then ns.SellPick(page, nextRow, true)
  else box.item, box.want = nil, nil; box:Hide(); if page.help then page.help:Show() end; pcall(ns.RefreshPostPanel) end
end
ns._sellNext = sellNext

function ns.BuildSell(page)
  local C = ns.C
  local box = CreateFrame("Frame", nil, page)
  box:SetPoint("TOPLEFT", 276, -4)
  box:SetPoint("BOTTOMRIGHT", -4, 4)
  box:Hide()
  box.duration = ns.db.sellLength or 3
  box.icon = box:CreateTexture(nil, "ARTWORK")
  box.icon:SetSize(26, 26)
  box.icon:SetPoint("TOPLEFT", 8, -6)
  box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  box.title = ns.Text(box, "body")
  box.title:SetPoint("TOPLEFT", 42, -6)
  box.title:SetWidth(212)                    -- the three buttons to its right start where this ends
  box.title:SetWordWrap(false)
  box.facts = ns.Text(box, "small", C.dim)
  box.facts:SetPoint("TOPLEFT", 42, -24)
  box.facts:SetWidth(540)
  box.facts:SetWordWrap(false)
  local back = ns.Button(box, "Back to the list", 110, function()
    box.item, box.want, box.reload = nil, nil, nil
    ns.HideListings(box)
    box:Hide()
    if page.help then page.help:Show() end
    pcall(ns.RefreshPostPanel)
  end)
  back:SetHeight(18)
  back:SetPoint("TOPRIGHT", -6, -6)

  local head = ns.Text(box, "label")
  head:SetPoint("TOPLEFT", 8, -44)
  head:SetText("LISTED NOW")
  box.all = ns.Button(box, "All listings", 86, function()
    if box.item then ns.ToggleListings(box, box.item.name or ns.ItemName(box.item.id), box.ladder_) end
  end)
  box.all:SetHeight(18)
  box.all:SetPoint("TOPLEFT", 96, -40)
  box.ladder = {}
  for i = 1, 6 do
    box.ladder[i] = ns.Text(box, "small")
    box.ladder[i]:SetPoint("TOPLEFT", 8, -46 - i * 15)
  end
  box.graph = ns.Graph(box, 250, 96)
  box.graph:SetPoint("TOPRIGHT", -6, -44)

  local post = ns.Text(box, "label")
  post:SetPoint("TOPLEFT", 8, -156)
  post:SetText("POST IT")
  local function changed(_, user)
    if not user then return end
    box.status:SetText("")
    if box.want then box.want.confirming = nil end
    pcall(sellPaint, box)
  end
  local function field(x, width, digits)
    local e = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetPoint("TOPLEFT", x + 4, -186)
    e:SetAutoFocus(false)
    if e.SetNumeric then e:SetNumeric(true) end
    if e.SetMaxLetters then e:SetMaxLetters(digits) end
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTextChanged", changed)
    return e
  end
  local function caption(text, x)
    local t = ns.Text(box, "small", C.dim)
    t:SetPoint("TOPLEFT", x, -172)
    t:SetText(text)
  end
  caption("How many", 8)
  box.qty = field(8, 52, 5)
  local function amount(n) box.qty:SetText(tostring(n)); if box.want then box.want.confirming = nil end; pcall(sellPaint, box) end
  box.qty:SetScript("OnTextChanged", function(self, user)
    if not user then return end
    box.keepQty = tonumber(self:GetText())            -- a quantity you typed is kept for the next post of this item
    changed(self, user)
  end)
  local all = ns.Button(box, "All", 34, function() box.keepQty = nil; amount(box.can or 1) end)
  all:SetPoint("TOPLEFT", 70, -185)
  local one = ns.Button(box, "1", 24, function() box.keepQty = 1; amount(1) end)
  one:SetPoint("TOPLEFT", 106, -185)
  -- the price each, in the game's three boxes with its coin icons
  caption("Price each", 150)
  local function coin(key, x, width, digits, texture)
    box[key] = field(x, width, digits)
    local icon = box:CreateTexture(nil, "ARTWORK")
    icon:SetSize(13, 13)
    icon:SetTexture("Interface\\MoneyFrame\\" .. texture)
    icon:SetPoint("LEFT", box[key], "RIGHT", 2, 0)
  end
  coin("gold", 150, 58, 6, "UI-GoldIcon")
  coin("silver", 232, 30, 2, "UI-SilverIcon")
  coin("copper", 286, 30, 2, "UI-CopperIcon")

  -- quick changes under the boxes: the quantity, then the price in hand up or down
  local function small(label, x, width, onClick)
    local b = ns.Button(box, label, width, onClick)
    b:SetHeight(18)
    b:SetPoint("TOPLEFT", x, -211)
    return b
  end
  local function step(what)
    return function()
      local n = ns.QtyStep(box.qty:GetText(), box.can or 1, what)
      box.keepQty = n
      amount(n)
    end
  end
  small("-", 8, 22, step("-")); small("+", 32, 22, step("+")); small("half", 56, 38, step("half")); small("x2", 96, 28, step("x2"))
  local function nudge(pct, copper)
    return function()
      local now = priceOf(box)
      if now < 1 then box.status:SetText("Set a price first."); return end
      setPrice(box, ns.Nudge(now, pct, copper))
      box.status:SetText("")
      if box.want then box.want.confirming = nil end
      pcall(sellPaint, box)
    end
  end
  local moves = { { "-10%", -10 }, { "-5%", -5 }, { "-1c", 0, -1 }, { "+1c", 0, 1 }, { "+5%", 5 }, { "+10%", 10 } }
  for i, m in ipairs(moves) do small(m[1], 150 + (i - 1) * 46, 44, nudge(m[2], m[3])) end
  -- the named prices: the short game on the left, the long one on the right
  box.picks = {}
  for i, label in ipairs({ "Sell fast", "Undercut", "Match", "Market", "Hold out" }) do
    local b
    b = ns.Button(box, label, 90, function()
      local pick = b.pick
      if not (pick and pick.price) then box.status:SetText("There is nothing to work that price from for this item."); return end
      setPrice(box, pick.price)
      if ns.db.sellPick == pick.key then              -- pressed again: back to the addon's own suggestion for the next items
        ns.db.sellPick = nil
        box.why:SetText(pick.label .. ": " .. pick.why .. ". No longer your usual pricing.")
      else
        ns.db.sellPick = pick.key
        box.why:SetText(pick.label .. ": " .. pick.why .. ". Used for every item from now on; press it again to stop.")
      end
      box.status:SetText("")
      if box.want then box.want.confirming = nil end
      pcall(sellPaint, box)
    end)
    b:SetHeight(20)
    b:SetScript("OnEnter", function() end)             -- no hover mark: the border shows which pricing is your usual one
    b:SetScript("OnLeave", function() end)
    b:SetPoint("TOPLEFT", 8 + (i - 1) * 94, -235)
    box.picks[i] = b
  end

  box.lengths = {}
  for d = 1, 3 do
    local b = ns.Button(box, LENGTH[d], 148, function() box.duration, ns.db.sellLength = d, d; if box.want then box.want.confirming = nil end; pcall(sellPaint, box) end)
    b:SetPoint("TOPLEFT", 8 + (d - 1) * 154, -262)
    b:SetScript("OnEnter", function() end)             -- no hover mark: the border only ever shows which one is chosen
    b:SetScript("OnLeave", function() end)
    box.lengths[d] = b
  end
  box.keep = ns.Text(box, "small")
  box.keep:SetPoint("TOPLEFT", 8, -294)
  box.why = ns.Text(box, "small", C.dim)
  box.why:SetPoint("TOPLEFT", 8, -312)
  box.why:SetWidth(470)
  box.why:SetWordWrap(true)
  -- your own record with the item, as the tooltip has it
  box.own = {}
  for i = 1, 2 do
    box.own[i] = ns.Text(box, "small", C.dim)
    box.own[i]:SetPoint("TOPLEFT", 8, -344 - i * 15)
    box.own[i]:SetWidth(470)
    box.own[i]:SetWordWrap(false)
  end

  -- one press, one auction: the call to the game is made here, inside the click, and nowhere else
  box.post = ns.Button(box, "Post", 120, function()
    local v, w = box.values, box.want
    if not (v and w) then box.status:SetText("Wait for the listings, then press Post."); return end
    if v.each < 1 then box.status:SetText("Set a price first."); return end
    local ok, result, why = pcall(ns.PostNow, w, v.qty, v.each, v.duration, true)
    if not ok then box.status:SetText("The game refused: " .. tostring(result)); return end
    if result == "confirm" then box.status:SetText("The game asks you to confirm: press Post again.")
    elseif result == "posted" then
      box.status:SetText("Posted " .. v.qty .. " at " .. ns.Coins(v.each) .. " each.")
      box.reload = true                      -- once the bags have changed, the box moves on by itself
    else box.status:SetText(why or "Nothing was posted.") end
  end, true)
  box.post:SetPoint("BOTTOMLEFT", 8, 8)
  ns._sellBox, ns._postClick = box, function() if box.post.onClick then box.post.onClick(box.post) end end

  -- a rule for this one item: the least you will take for it, and the pricing it always gets
  box.floor = ns.Button(box, "Least: none", 106, function()
    local id = box.item and box.item.id
    if not id then return end
    local rule = ns.Rule(id)
    if rule and rule.floor then
      ns.RuleFloor(id, nil)
      box.status:SetText("The least you take for this item is no longer set.")
    else
      local now = priceOf(box)
      if now < 1 then box.status:SetText("Set a price first, then press this to make it the least you take."); return end
      ns.RuleFloor(id, now)
      box.status:SetText("You will never be offered less than " .. ns.Coins(now) .. " for this item. Press again to remove.")
    end
    pcall(box.paintRule)
  end)
  -- one row with Back to the list, above the facts line and the graph, so nothing sits on top of anything
  box.floor:SetHeight(18)
  box.floor:SetPoint("TOPRIGHT", -230, -6)
  box.rulePick = ns.Button(box, "Pricing: usual", 106, function()
    local id = box.item and box.item.id
    if not id then return end
    local key = ns.RulePickNext(id)
    box.status:SetText(key and ("This item is always priced with " .. ns.PICK_LABEL[key] .. ". Press again for the next.")
      or "This item follows your usual pricing again.")
    pcall(box.paintRule)
    if box.item then ns.SellPick(page, box.item, true) end
  end)
  box.rulePick:SetHeight(18)
  box.rulePick:SetPoint("TOPRIGHT", -120, -6)
  function box.paintRule()
    local rule = box.item and ns.Rule(box.item.id)
    box.floor.label:SetText(rule and rule.floor and ("Least: " .. ns.Coins(rule.floor)) or "Least: none")
    box.rulePick.label:SetText("Pricing: " .. (rule and rule.pick and ns.PICK_LABEL[rule.pick] or "usual"))
    ns.SetBorder(box.floor, rule and rule.floor and C.brass or C.line)
    ns.SetBorder(box.rulePick, rule and rule.pick and C.brass or C.line)
  end
  local open = ns.Button(box, "Open in the Sell tab", 150, function() if box.item then pcall(offer, box.item) end end)
  open:SetPoint("LEFT", box.post, "RIGHT", 8, 0)
  box.status = ns.Text(box, "small", C.brass)
  box.status:SetPoint("LEFT", open, "RIGHT", 10, 0)
  return box
end

-- the bags change a moment after a post: that is the cue to show what is left, or the next item
ns.On("BAG_UPDATE_DELAYED", function()
  if panel and type(panel.sell) == "table" and panel.sell.reload then pcall(sellNext, panel) end
end)

-- how many things in the bags are worth posting
function ns.PostCount()
  local n = 0
  for _, r in ipairs(ns.BagPlan(ns.BagItems(true)).rows) do if r.act == "Auction" then n = n + 1 end end
  return n
end

-- A real auction house tab, made the way Auctionator makes its own: LibAHTab builds it from the game's own tab
-- template, so it looks and behaves like Buy, Sell and Auctions and sits beside any other addon's tabs. The posting
-- list is the tab's page. Without the library (or on a client that refuses it) the list is a panel beside the
-- auction house instead, as before.
local TAB_ID = "WowfahLedger"
local tabbed = false
ns._postTabbed = function() return tabbed end

local function makeTab(ah)
  local lib = LibStub and LibStub("LibAHTab-1-0", true)
  if not (lib and lib.CreateTab) then return false end
  if lib:DoesIDExist(TAB_ID) then return true end
  panel = panel or ns._buildPost(ah, true)
  lib:CreateTab(TAB_ID, panel, "wowfah", "wowfah")
  panel:SetScript("OnShow", function() pcall(ns.RefreshPostPanel) end)
  return true
end

function ns.ShowPostPanel(show)
  ns.db.postPanel = show and true or false
  local ah = AuctionHouseFrame
  if type(ah) ~= "table" then return end
  if not tabbed and not panel then
    local ok, made = pcall(makeTab, ah)
    tabbed = ok and made or false
    if not ok then ns.db.debug.lastError = tostring(made) end
  end
  if tabbed then                              -- the tab is always there; asking for the list opens its page
    if show then
      local lib = LibStub("LibAHTab-1-0", true)
      pcall(lib.SetSelected, lib, TAB_ID)
      pcall(ns.RefreshPostPanel)
    end
    return
  end
  if show and not panel then
    local ok, made = pcall(ns._buildPost, ah, false)
    if ok then panel = made else ns.db.debug.lastError = tostring(made) end
  end
  if panel then
    if show then panel:Show(); pcall(ns.RefreshPostPanel) else panel:Hide() end
  end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  if ns.db.postPanel == nil then ns.db.postPanel = true end
  if not tabbed and not panel and type(AuctionHouseFrame) == "table" then      -- the tab first; it needs no switching on
    local ok, made = pcall(makeTab, AuctionHouseFrame)
    tabbed = ok and made or false
    if not ok then ns.db.debug.lastError = tostring(made) end
  end
  if not tabbed and ns.db.postPanel then pcall(ns.ShowPostPanel, true) end
end)
ns.On("BAG_UPDATE_DELAYED", function() pcall(refresh) end)
ns.On("OWNED_AUCTIONS_UPDATED", function() pcall(refresh) end)

-- ---- at the mailbox: what is waiting ----
local mailStrip

function ns.MailWaiting()
  local w = { sales = 0, gold = 0, back = 0, won = 0 }
  local n = ns.Try(GetInboxNumItems) or 0
  for i = 1, n do
    local _, _, _, subject, money, _, _, items = ns.Try(GetInboxHeaderInfo, i)
    local kind = ns.Try(GetInboxInvoiceInfo, i)
    if kind == "seller" then
      w.sales, w.gold = w.sales + 1, w.gold + (money or 0)
    elseif kind == "buyer" then
      w.won = w.won + 1
    elseif (items or 0) > 0 and ns.MatchSubject and (ns.MatchSubject(subject, AUCTION_EXPIRED_MAIL_SUBJECT) or ns.MatchSubject(subject, AUCTION_REMOVED_MAIL_SUBJECT)) then
      w.back = w.back + 1
    end
  end
  return w
end

function ns.MailLine()
  local w, parts = ns.MailWaiting(), {}
  if w.sales > 0 then parts[#parts + 1] = string.format("%d sale%s worth %s", w.sales, w.sales == 1 and "" or "s", ns.Coins(w.gold)) end
  if w.won > 0 then parts[#parts + 1] = w.won .. " bought" end
  if w.back > 0 then parts[#parts + 1] = w.back .. " came back unsold" end
  if #parts == 0 then return "" end
  return "Waiting here: " .. table.concat(parts, ", ")
end

local function showMail()
  if not (ns.db and ns.db.tips and MailFrame) then return end
  if not mailStrip then
    mailStrip = CreateFrame("Frame", nil, MailFrame)
    mailStrip:SetSize(330, 22)
    mailStrip:SetPoint("TOPLEFT", MailFrame, "BOTTOMLEFT", 4, -2)
    ns.Flat(mailStrip, ns.C.bg, ns.C.line)
    mailStrip.text = ns.Text(mailStrip, "small")
    mailStrip.text:SetPoint("LEFT", 8, 0)
  end
  local text = ns.MailLine()
  mailStrip.text:SetText(text)
  if text == "" then mailStrip:Hide() else mailStrip:Show() end
end
ns.On("MAIL_SHOW", function() pcall(showMail) end)
ns.On("MAIL_INBOX_UPDATE", function() pcall(showMail) end)

-- ---- a notice when something sells ----
local toast

function ns.Sold(itemName)
  if not (ns.db and ns.db.soldAlert ~= false) then return end
  ns.soldCount = (ns.soldCount or 0) + 1
  if PlaySound and SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND then ns.Try(PlaySound, SOUNDKIT.LOOT_WINDOW_COIN_SOUND) end
  if not UIParent then return end
  if not toast then
    local ok, made = pcall(function()
      local f = CreateFrame("Frame", nil, UIParent)
      f:SetSize(280, 40)
      f:SetPoint("TOP", UIParent, "TOP", 0, -150)
      f:SetFrameStrata("HIGH")
      ns.Flat(f, ns.C.bg, ns.C.brass)
      f.label = ns.Text(f, "label")
      f.label:SetPoint("TOPLEFT", 10, -6)
      f.label:SetText("SOLD")
      f.text = ns.Text(f, "body")
      f.text:SetPoint("BOTTOMLEFT", 10, 7)
      f.text:SetWidth(260)
      f.text:SetWordWrap(false)
      return f
    end)
    if not ok then return end
    toast = made
  end
  toast.text:SetText(tostring(itemName or "An auction") .. ". The gold is in your mail")
  toast:Show()
  toast.shownAt = time()
  if C_Timer and C_Timer.After then
    C_Timer.After(6, function() if toast and time() - toast.shownAt >= 5 then toast:Hide() end end)
  end
end
ns._toast = function() return toast end
