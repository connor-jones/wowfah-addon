-- The other pages of the wowfah auction house tab: My auctions (are yours still the cheapest, with a one-click
-- cancel) and Buy (a shopping list priced against the live listings and the market). Buttons along the top of the
-- tab's page switch between them and the Sell page. Every search here follows a button press; every cancel is one
-- press for one auction; buying is always done in the game's own screens.

local _, ns = ...

local ROWS = 14

-- ---------------------------------------------------------------------------------------------
-- My auctions
-- ---------------------------------------------------------------------------------------------
local checked = {}          -- item id -> { other = cheapest listing that is not yours (or nil), at = when }
ns._checked = function() return checked end

-- your auctions as the game last gave them, with what the last check found for each
-- -> { { auctionID, id, name, qty, each, left, state = "cheapest" | "beaten" | "alone" | nil, other, relist } } beaten first
function ns.MyAuctionRows()
  local out = {}
  for auctionID, a in pairs(ns.ownedNow or {}) do
    if not a.sold then
      local c = checked[a.id]
      local r = { auctionID = auctionID, id = a.id, name = a.name, qty = a.qty, each = a.each, left = a.left, key = a.key }
      if c then
        r.other = c.other
        if not c.other then r.state = "alone"
        elseif c.other < a.each then r.state, r.relist = "beaten", math.max(1, c.other - 1)
        else r.state = "cheapest" end
      end
      out[#out + 1] = r
    end
  end
  local rank = { beaten = 1, cheapest = 3, alone = 3 }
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
    if not a.sold and a.id and a.id > 0 and not seen[a.id] then
      seen[a.id] = true
      local id = a.id
      if ns.LookKey(id, a.key, function(ladder)
        if ladder then checked[id] = { other = ladder.other and ladder.other.price or nil, at = time() } end
        if tick then pcall(tick) end
      end) then n = n + 1 end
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
  C_AuctionHouse.CancelAuction(auctionID)
  return "cancelled"
end

-- ---------------------------------------------------------------------------------------------
-- Buy: one shopping list
-- ---------------------------------------------------------------------------------------------
local found = {}            -- item id -> the ladder from the last search of the list
ns._found = function() return found end

function ns.ShopList()
  ns.db.shop = ns.db.shop or {}
  return ns.db.shop
end

-- add by name, by link or by item number. -> the entry, or nil and why
function ns.ShopAdd(text, qty)
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local id = tonumber(text:match("item:(%d+)")) or tonumber(text)
  local name
  if not id then
    if #text < 2 then return nil, "Type at least two letters of a name." end
    local hit = ns.FindItems and ns.FindItems(text, 1)[1]
    if not hit then return nil, "No item called that in the price list." end
    id, name = hit.id, hit.name
  end
  local list = ns.ShopList()
  for _, e in ipairs(list) do
    if e.id == id then e.qty = e.qty + math.max(1, qty or 1); return e end
  end
  if #list >= 60 then return nil, "The list is full (60 items)." end
  local e = { id = id, qty = math.max(1, math.floor(qty or 1)), name = name or (ns.ItemName and ns.ItemName(id)) or ("item " .. id) }
  list[#list + 1] = e
  return e
end

function ns.ShopRemove(index)
  local list = ns.ShopList()
  if list[index] then found[list[index].id] = nil; table.remove(list, index) end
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

-- one line of the list as it reads after a search
-- -> { name, qty, lowest, market, change, mark = "cheap" | "usual" | "dear" | nil, cost, got }
function ns.ShopRow(e)
  local market = ns.SitePrice(e.id)
  local r = { id = e.id, name = e.name, qty = e.qty, market = market, change = ns.WeekChange and ns.WeekChange(e.id) or nil }
  local ladder = found[e.id]
  if ladder then
    r.searched = true
    r.lowest = ladder.other and ladder.other.price or nil
    r.cost, r.got = ns.BuyCost(ladder, e.qty)
    if r.lowest and market then
      r.mark = (r.lowest <= market * 0.9 and "cheap") or (r.lowest >= market * 1.15 and "dear") or "usual"
    end
  end
  return r
end

-- -> rows, what the whole list costs at today's cheapest listings, how many lines are short of stock
function ns.ShopView()
  local rows, total, short = {}, 0, 0
  for _, e in ipairs(ns.ShopList()) do
    local r = ns.ShopRow(e)
    rows[#rows + 1] = r
    if r.searched then
      total = total + (r.cost or 0)
      if (r.got or 0) < e.qty then short = short + 1 end
    end
  end
  return rows, total, short
end

function ns.ShopSearch(tick)
  local n = 0
  for _, e in ipairs(ns.ShopList()) do
    local id = e.id
    if ns.LookKey(id, nil, function(ladder)
      if ladder then found[id] = ladder end
      if tick then pcall(tick) end
    end) then n = n + 1 end
  end
  return n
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
local MARK = { cheap = "cheap", usual = "usual price", dear = "dear" }

local function overlay(page)
  local C = ns.C
  local f = CreateFrame("Frame", nil, page)
  f:SetPoint("TOPLEFT", 1, -1)
  f:SetPoint("BOTTOMRIGHT", -1, 1)
  if f.SetFrameLevel and page.GetFrameLevel then f:SetFrameLevel((page:GetFrameLevel() or 1) + 5) end
  ns.Flat(f, C.bg, C.bg)
  f:EnableMouse(true)
  f:Hide()
  f.title = ns.Text(f, "label")
  f.title:SetPoint("TOPLEFT", 10, -9)
  f.note = ns.Text(f, "small", C.dim)
  f.note:SetPoint("TOPLEFT", 10, -26)
  f.status = ns.Text(f, "small", C.brass)
  f.status:SetPoint("BOTTOMLEFT", 10, 9)
  ns.Rule(f, -46)
  f.rows, f.offset = {}, 0
  for i = 1, ROWS do
    local y = -52 - (i - 1) * 24
    local row = CreateFrame("Button", nil, f)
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
  function f.paint()
    local rows = ns.MyAuctionRows()
    f.offset = math.max(0, math.min(f.offset, #rows - ROWS))
    for i = 1, ROWS do
      local row, r = f.rows[i], rows[f.offset + i]
      if r then
        local icon = ns.RowIcon and ns.RowIcon(r)
        if icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
        row.name:SetText(r.name .. (r.qty > 1 and (" x" .. r.qty) or ""))
        local state = ""
        if r.state == "beaten" then state = "beaten: lowest is " .. ns.Coins(r.other) .. ", relist at " .. ns.Coins(r.relist)
        elseif r.state == "cheapest" then state = "still the cheapest"
        elseif r.state == "alone" then state = "only yours are listed" end
        row.mid:SetText(left(r.left) .. (state ~= "" and ("   " .. state) or ""))
        ns.Colour(row.mid, r.state == "beaten" and C.down or (r.state and C.up or C.dim))
        row.right:SetText(ns.Coins(r.each) .. " each")
        row.act.label:SetText("Cancel")
        row.act:SetScript("OnClick", function()               -- one press cancels this one auction
          local ok, result, why = pcall(ns.CancelNow, r.auctionID, true)
          f.status:SetText(ok and result == "cancelled" and ("Cancelled " .. r.name .. ". It comes back by mail.") or tostring(why or result))
        end)
        row.act:Show(); row:Show()
      else
        row:Hide()
      end
    end
    if #rows == 0 then f.status:SetText("You have no auctions up.") end
  end
  f.check = ns.Button(f, "Check prices", 120, function()
    local n = ns.CheckAuctions(function() pcall(f.paint) end)
    f.status:SetText(n > 0 and ("Looking up " .. n .. " item" .. (n == 1 and "" or "s")) or "Nothing to look up.")
  end, true)
  f.check:SetPoint("BOTTOMRIGHT", -8, 6)
  return f
end

local function buildBuy(page)
  local C = ns.C
  local f = overlay(page)
  f.title:SetText("SHOPPING LIST")
  f.note:SetText("Add what you want to buy, then Search list. Click a line to open it in the game's Buy tab.")
  function f.paint()
    local rows, total, short = ns.ShopView()
    f.offset = math.max(0, math.min(f.offset, #rows - ROWS))
    for i = 1, ROWS do
      local row, r = f.rows[i], rows[f.offset + i]
      local index = f.offset + i
      if r then
        local icon = ns.RowIcon and ns.RowIcon(r)
        if icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
        row.name:SetText(r.name .. "  x" .. r.qty)
        local parts = {}
        if r.searched then
          parts[#parts + 1] = r.lowest and ("lowest " .. ns.Coins(r.lowest)) or "none listed"
          if r.mark then parts[#parts + 1] = MARK[r.mark] end
          if (r.got or 0) < r.qty and r.lowest then parts[#parts + 1] = "only " .. r.got .. " listed" end
        end
        if r.market then parts[#parts + 1] = "market " .. ns.Coins(r.market) end
        if r.change then parts[#parts + 1] = ns.WeekText(r.change) end
        row.mid:SetText(table.concat(parts, "   "))
        ns.Colour(row.mid, r.mark == "cheap" and C.up or (r.mark == "dear" and C.down or C.dim))
        row.right:SetText(r.searched and r.cost and r.cost > 0 and ns.Coins(r.cost) or "")
        row.act.label:SetText("Remove")
        row.act:SetScript("OnClick", function() ns.ShopRemove(index); pcall(f.paint) end)
        row:SetScript("OnClick", function() if not ns.OpenBuy(r.name) then f.status:SetText("Could not open the Buy tab for that.") end end)
        row.act:Show(); row:Show()
      else
        row:Hide()
      end
    end
    if #rows == 0 then f.total:SetText("The list is empty.")
    else f.total:SetText(total > 0 and ("The list costs " .. ns.Coins(total) .. " at the cheapest listings" .. (short > 0 and (", " .. short .. " short of stock") or "")) or "") end
  end
  f.total = ns.Text(f, "small")
  f.total:SetPoint("BOTTOMLEFT", 10, 26)
  f.name = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  f.name:SetSize(190, 20)
  f.name:SetPoint("TOPRIGHT", -330, -6)
  f.name:SetAutoFocus(false)
  f.count = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  f.count:SetSize(40, 20)
  f.count:SetPoint("LEFT", f.name, "RIGHT", 10, 0)
  f.count:SetAutoFocus(false)
  if f.count.SetNumeric then f.count:SetNumeric(true) end
  local function add()
    local e, why = ns.ShopAdd(f.name:GetText(), tonumber(f.count:GetText()) or 1)
    f.status:SetText(e and ("Added " .. e.name .. ".") or (why or ""))
    if e then f.name:SetText(""); f.count:SetText("") end
    pcall(f.paint)
  end
  for _, e in ipairs({ f.name, f.count }) do
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) add(); self:ClearFocus() end)
  end
  local hint = ns.Text(f, "small", C.dim)
  hint:SetPoint("RIGHT", f.name, "LEFT", -8, 0)
  hint:SetText("Name or link, and how many")
  local addButton = ns.Button(f, "Add", 50, add)
  addButton:SetPoint("LEFT", f.count, "RIGHT", 8, 0)
  f.search = ns.Button(f, "Search list", 120, function()
    local n = ns.ShopSearch(function() pcall(f.paint) end)
    f.status:SetText(n > 0 and ("Looking up " .. n .. " item" .. (n == 1 and "" or "s")) or "Nothing to look up.")
  end, true)
  f.search:SetPoint("BOTTOMRIGHT", -8, 6)
  return f
end

-- the row of page buttons, and the two pages behind them. `page` is the tab's page with the Sell page built on it.
function ns.BuildPages(page)
  local C = ns.C
  page.pages = { Buy = buildBuy(page), ["My auctions"] = buildMine(page) }
  page.navs = {}
  local names = { "Sell", "Buy", "My auctions" }
  local function show(name)
    page.current = name
    for key, f in pairs(page.pages) do
      if key == name then f:Show(); pcall(f.paint) else f:Hide() end
    end
    for _, b in ipairs(page.navs) do
      ns.SetBorder(b, b.page == name and C.brass or C.line)
      ns.Colour(b.label, b.page == name and C.brass or C.text)
    end
  end
  page.ShowPage = show
  local nav = CreateFrame("Frame", nil, page)
  nav:SetSize(3 * 84, 22)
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
