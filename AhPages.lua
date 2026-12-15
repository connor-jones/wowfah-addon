-- The pages of the wowfah auction house tab and the buttons that switch between them: Sell (PostPanel.lua), Buy
-- (Buy.lua), Lists (Lists.lua) and My auctions, which is here: are yours still the cheapest, with a one-click cancel.
-- Every search follows a button press; every cancel is one press for one auction.

local _, ns = ...

local ROWS = 14

-- ---------------------------------------------------------------------------------------------
-- My auctions
-- ---------------------------------------------------------------------------------------------
local checked = {}          -- item and version -> { other = cheapest listing that is not yours (or nil), at = when }
ns._checked = function() return checked end
-- gear with a suffix is another thing with another price: each version is checked and judged apart
local function versionOf(a)
  return a.id .. ":" .. (type(a.key) == "table" and tonumber(a.key.itemSuffix) or 0)
end
ns.On("AUCTION_HOUSE_CLOSED", function() checked = {} end)

-- your auctions as the game last gave them, with what the last check found for each
-- -> { { auctionID, id, name, qty, each, left, state = "cheapest" | "beaten" | "alone" | nil, other, relist } } beaten first
function ns.MyAuctionRows()
  local out = {}
  for auctionID, a in pairs(ns.ownedNow or {}) do
    do
      local c = checked[versionOf(a)]
      local r = { auctionID = auctionID, id = a.id, name = a.name, qty = a.qty, each = a.each, left = a.left, key = a.key,
        bid = a.bid or 0, checkedAt = c and c.at or nil }
      if a.sold then r.state = "sold"
      elseif c then
        r.other = c.other
        if not c.other then r.state = "alone"
        elseif c.other < a.each then r.state, r.relist = "beaten", math.max(1, c.other - 1)
        else r.state = "cheapest" end
      end
      out[#out + 1] = r
    end
  end
  -- and what the ledger recorded as sold in the last two days, already collected from the mail
  local since = time() - 2 * 86400
  for _, e in ipairs(ns.Recent and ns.Recent(60) or {}) do
    if e.kind == "sale" and e.ts >= since then
      out[#out + 1] = { auctionID = -(#out + 1), id = e.id, name = e.name, qty = e.qty, each = e.qty > 0 and e.gross / e.qty or e.gross,
        state = "collected", gross = e.gross, cut = e.cut or 0, at = e.ts }
    end
  end
  local rank = { sold = 0, beaten = 1, cheapest = 3, alone = 3, collected = 4 }
  table.sort(out, function(a, b)
    local x, y = rank[a.state] or 2, rank[b.state] or 2
    if x ~= y then return x < y end
    if a.name ~= b.name then return a.name < b.name end
    return a.auctionID < b.auctionID
  end)
  return out
end

-- look each of your items up once. tick() is called as each answer arrives. -> how many look-ups were queued
function ns.CheckAuctions(tick)
  local seen, n = {}, 0
  for _, a in pairs(ns.ownedNow or {}) do
    local version = a.id and versionOf(a)
    if not a.sold and a.id and a.id > 0 and not seen[version] then
      seen[version] = true
      if ns.LookKey(a.id, a.key, function(ladder)
        -- listings of other versions only (ladder.versions == "other") say nothing about this one being undercut
        if ladder then checked[version] = { other = ladder.versions ~= "other" and ladder.other and ladder.other.price or nil, at = time() } end
        if tick then pcall(tick) end
      end, nil, true) then n = n + 1 end
    end
  end
  return n
end

-- Cancel one auction. Only from a click.
function ns.CancelNow(auctionID, clicked)
  if clicked ~= true then return nil, "cancelling needs a click" end
  if not (auctionID and C_AuctionHouse and C_AuctionHouse.CancelAuction) then return nil, "nothing to cancel" end
  if C_AuctionHouse.CanCancelAuction and ns.Try(C_AuctionHouse.CanCancelAuction, auctionID) == false then
    return nil, "The game will not cancel that one (it may have a bid on it)."
  end
  -- an auction with a bid costs gold to cancel, and the game's own screen asks first: that one is left to the game
  local cost = C_AuctionHouse.GetCancelCost and tonumber(ns.Try(C_AuctionHouse.GetCancelCost, auctionID)) or 0
  if cost > 0 then return nil, "That auction has a bid, so cancelling it costs gold. Cancel it in the game's own Auctions tab." end
  C_AuctionHouse.CancelAuction(auctionID)
  return "cancelled"
end

-- show an item in the game's own Buy tab, where buying is the game's own business
function ns.OpenBuy(name)
  local ah = AuctionHouseFrame
  if not (type(ah) == "table" and name and name ~= "") then return false end
  if AuctionHouseFrameDisplayMode and ah.SetDisplayMode then ns.Try(ah.SetDisplayMode, ah, AuctionHouseFrameDisplayMode.Buy) end
  local bar = ah.SearchBar
  if type(bar) ~= "table" or not bar.SetSearchText then return false end
  ns.Try(bar.SetSearchText, bar, name)
  if bar.StartSearch then ns.Try(bar.StartSearch, bar) end
  return true
end

-- ---------------------------------------------------------------------------------------------
-- the pages themselves
-- ---------------------------------------------------------------------------------------------
local function overlay(page, plain)
  local C = ns.C
  local f = CreateFrame("Frame", nil, page)
  f:SetPoint("TOPLEFT", 1, -1)
  f:SetPoint("BOTTOMRIGHT", -1, 1)
  if f.SetFrameLevel and page.GetFrameLevel then f:SetFrameLevel((page:GetFrameLevel() or 1) + 5) end
  ns.Flat(f, { C.bg[1], C.bg[2], C.bg[3], 1 }, { C.bg[1], C.bg[2], C.bg[3], 1 })
  f:EnableMouse(true)
  f:Hide()
  f.title = ns.Text(f, "label")
  f.title:SetPoint("TOPLEFT", 10, -9)
  f.note = ns.Text(f, "small", C.dim)
  f.note:SetPoint("TOPLEFT", 10, -26)
  f.status = ns.Text(f, "small", C.brass)
  f.status:SetPoint("BOTTOMLEFT", 10, 9)
  if not plain then ns.Rule(f, -46) end
  f.rows, f.offset = {}, 0
  for i = 1, ROWS do
    local y = -52 - (i - 1) * 24
    local row = CreateFrame("Button", nil, f)
    ns.RowLine(row)
    row:SetPoint("TOPLEFT", 6, y)
    row:SetPoint("TOPRIGHT", -6, y)
    row:SetHeight(22)
    ns.Flat(row, C.panel, C.line)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 4, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = ns.Text(row, "small")
    row.name:SetPoint("LEFT", 26, 0)
    row.name:SetWidth(230)
    row.name:SetWordWrap(false)
    row.mid = ns.Text(row, "small", C.dim)
    row.mid:SetPoint("LEFT", 262, 0)
    row.mid:SetWidth(300)
    row.mid:SetWordWrap(false)
    row.right = ns.Text(row, "small")
    row.right:SetPoint("RIGHT", -84, 0)
    row.right:SetJustifyH("RIGHT")
    row.act = ns.Button(row, "", 72, function() end)
    row.act:SetHeight(18)
    row.act:SetPoint("RIGHT", -3, 0)
    row:SetScript("OnEnter", function(self) ns.SetBorder(self, C.brass) end)
    row:SetScript("OnLeave", function(self) ns.SetBorder(self, C.line) end)
    f.rows[i] = row
  end
  if f.EnableMouseWheel then
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset - delta * 3); if self.paint then pcall(self.paint) end end)
  end
  return f
end

local function left(seconds)
  if not seconds then return "" end
  if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. " min left" end
  return math.floor(seconds / 3600) .. " h left"
end

local function buildMine(page)
  local C = ns.C
  local f = overlay(page)
  f.title:SetText("YOUR AUCTIONS")
  f.note:SetText("Check prices looks each of your items up once and marks the ones that are no longer the cheapest.")
  local gone = {}                        -- auctions cancelled a moment ago, until the game's own list drops them
  function f.paint()
    local rows = ns.MyAuctionRows()
    f.offset = math.max(0, math.min(f.offset, #rows - ROWS))
    for i = 1, ROWS do
      local row, r = f.rows[i], rows[f.offset + i]
      if r then
        local icon = ns.RowIcon and ns.RowIcon(r)
        if icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
        row.name:SetText(r.name .. (r.qty > 1 and (" x" .. r.qty) or ""))
        ns.PaintName(row.name, r.id)
        local state = ""
        if r.state == "collected" then state = "sold " .. ns.Ago(r.at) .. ", " .. ns.Coins(r.gross - r.cut) .. " collected"
        elseif r.state == "sold" then state = "sold: " .. ns.Coins(r.each * r.qty * ns.Keep()) .. " is in your mail"
        elseif r.state == "beaten" then state = "beaten: lowest is " .. ns.Coins(r.other) .. ", relist at " .. ns.Coins(r.relist)
        elseif r.state == "cheapest" then state = "still the cheapest"
        elseif r.state == "alone" then state = "only yours are listed" end
        if r.auctionID and gone[r.auctionID] then state = "cancelled: it comes back by mail" end
        local done = r.state == "sold" or r.state == "collected" or (r.auctionID and gone[r.auctionID]) and true or false
        row.mid:SetText((done and "" or left(r.left)) .. (state ~= "" and ("   " .. state) or ""))
        ns.Colour(row.mid, r.state == "beaten" and C.down or (r.state == "sold" and C.brass or (r.state == "collected" and C.dim or (r.state and C.up or C.dim))))
        row.right:SetText(ns.Coins(r.each) .. " each")
        row.act.label:SetText("Cancel")
        row.act:SetScript("OnClick", function()               -- one press cancels this one auction
          local ok, result, why = pcall(ns.CancelNow, r.auctionID, true)
          f.status:SetText(ok and result == "cancelled" and ("Cancelled " .. r.name .. ". It comes back by mail.") or tostring(why or result))
          if ok and result == "cancelled" then gone[r.auctionID] = true; pcall(f.paint) end
        end)
        if done then row.act:Hide() else row.act:Show() end
        row:Show()
      else
        row:Hide()
      end
    end
    if #rows == 0 then f.status:SetText("You have no auctions up and nothing sold in the last two days.") end
  end
  f.check = ns.Button(f, "Check prices", 120, function()
    local n = ns.CheckAuctions(function() pcall(f.paint) end)
    f.status:SetText(n > 0 and ("Looking up " .. n .. " item" .. (n == 1 and "" or "s")) or "Nothing to look up.")
  end, true)
  f.check:SetPoint("BOTTOMRIGHT", -8, 6)
  -- the undercut ones, one press each: the game cancels one auction for each press, so this walks down the list
  local function nextOne()
    local r, left = ns.CancelNext(true)
    if r then
      gone[r.auctionID] = true
      f.status:SetText("Cancelled " .. r.name .. ". " .. (left > 0 and (left .. " more undercut: press again.") or "That was the last undercut one."))
    else
      f.status:SetText(tostring(left))
    end
    pcall(f.paint)
  end
  f.cancelNext = ns.Button(f, "Cancel next undercut", 160, nextOne)
  f.cancelNext:SetPoint("RIGHT", f.check, "LEFT", -8, 0)
  ns._mineNext = function() if f:IsVisible() then nextOne() end end
  local paint = f.paint
  function f.paint()
    paint()
    local n = #ns.CancelQueue()
    f.cancelNext.label:SetText(n > 0 and ("Cancel next undercut (" .. n .. ")") or "Cancel next undercut")
  end
  return f
end

-- the row of page buttons, and the two pages behind them. `page` is the tab's page with the Sell page built on it.
function ns.BuildPages(page)
  local C = ns.C
  page.pages = { Buy = ns.BuildBuy(page, overlay), Lists = ns.BuildLists(page, overlay, ROWS), ["My auctions"] = buildMine(page),
    Deals = ns.BuildDeals(page, overlay, ROWS) }
  page.navs = {}
  local names = { "Sell", "Buy", "Lists", "My auctions", "Deals" }
  local function show(name)
    page.current = name
    for key, f in pairs(page.pages) do
      if key == name then f:Show(); pcall(f.paint); if f.Search then pcall(f.Search) end; if f.Open then pcall(f.Open) end else f:Hide() end
    end
    for _, b in ipairs(page.navs) do
      ns.SetBorder(b, b.page == name and C.brass or C.line)
      ns.Colour(b.label, b.page == name and C.brass or C.text)
    end
    if type(page.sell) == "table" and page.sell.item then
      if name == "Sell" then page.sell:Show() else page.sell:Hide() end
    end
    if name == "My auctions" and C_AuctionHouse and C_AuctionHouse.QueryOwnedAuctions then
      ns.Try(C_AuctionHouse.QueryOwnedAuctions, {})          -- ask afresh: what has sold shows as sold until it is collected
    end
  end
  -- open an item on the Buy page from anywhere (a list line, Buy next)
  page.ShowBuy = function(id, name, need, fromList)
    show("Buy")
    page.pages.Buy.Pick(id, name, need, fromList)
  end
  page.ShowPage = show
  local nav = CreateFrame("Frame", nil, page)
  nav:SetSize(5 * 84, 22)
  nav:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", 0, 4)            -- above the page, in the window's own header strip
  if nav.SetFrameLevel and page.GetFrameLevel then nav:SetFrameLevel((page:GetFrameLevel() or 1) + 10) end
  for i, name in ipairs(names) do
    local b = ns.Button(nav, name, 80, function() show(name) end)
    b:SetHeight(20)
    b:SetPoint("LEFT", (i - 1) * 84, 0)
    b.page = name
    b:SetScript("OnEnter", function() end)
    b:SetScript("OnLeave", function() end)
    page.navs[i] = b
  end
  show("Sell")
  -- your auctions change as things sell or are cancelled: keep the page in step
  ns.On("OWNED_AUCTIONS_UPDATED", function() if page.current == "My auctions" then pcall(page.pages["My auctions"].paint) end end)
  ns.On("AUCTION_CANCELED", function() if C_AuctionHouse.QueryOwnedAuctions then ns.Try(C_AuctionHouse.QueryOwnedAuctions, {}) end end)
end
