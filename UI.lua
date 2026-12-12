-- The in-game ledger window: your auction profit for today, 7 days, 30 days and all time, then one list with
-- twelve views in two rows of tabs. First what to do now: gold in and out, price lookup, your bags, crafts and deals.
-- Then your records: recent activity, items, days, characters, what you are still holding, your auctions and what
-- came back unsold.

local _, ns = ...

local window
local ROWS = 10
local W, H = 724, 514
local LIST_Y = -214

local VIEWS
local KIND = { sale = { "Sold", "up" }, purchase = { "Bought", "down" }, expired = { "Expired", "dim" }, cancelled = { "Cancelled", "dim" },
  vendor = { "Vendored", "up" } }


local function left(seconds)
  if not seconds then return "" end
  if seconds < 3600 then return math.floor(seconds / 60) .. " min left" end
  return math.floor(seconds / 3600) .. " h left"
end

local function signed(profit)
  return ns.Coins(profit), nil, profit >= 0 and ns.C.up or ns.C.down
end

-- each view: its tab label, the four column headings, the rows for a period and how one row reads.
-- line(e) -> first, second, third, fourth column, colour of the second, colour of the fourth
VIEWS = {
  { tab = "Gold", period = true, heads = { "", "IN OR OUT", "WHERE", "GOLD" }, empty = "No gold in or out in this period. Every change in your gold is listed here from now on.",
    rows = function(since)
      local v, out = ns.MoneyView(since), {}
      if #v.income + #v.spending == 0 then return out end
      out[1] = { kind = "Net", label = "Everything in, less everything out", amount = v.net, net = true }
      for _, r in ipairs(v.income) do out[#out + 1] = { kind = "In", label = r.label, amount = r.amount, good = true } end
      for _, r in ipairs(v.spending) do out[#out + 1] = { kind = "Out", label = r.label, amount = r.amount } end
      if v.moved ~= 0 then out[#out + 1] = { kind = "Moved", label = "Between your characters and the account bank", amount = v.moved, net = true } end
      return out
    end,
    line = function(r)
      local good = r.good or (r.net and r.amount >= 0)
      local text = r.net and ((r.amount >= 0 and "+" or "") .. ns.Coins(r.amount)) or ns.Coins(r.amount)
      local colour = r.kind == "Moved" and ns.C.dim or (good and ns.C.up or ns.C.down)
      return "", r.kind, r.label, text, colour, colour
    end },
  { tab = "Bags", heads = { "HOW MANY", "DO", "ITEM", "LEAVES YOU" }, empty = "Nothing in your bags has a price. Market prices come from the wowfah Sync app.",
    rows = function()
      local out = {}
      local function section(title, plan)
        if #plan.rows == 0 then return end
        out[#out + 1] = { head = true, section = true, name = title }
        if plan.auction > 0 then out[#out + 1] = { head = true, act = "Auction", name = "Worth auctioning, after the cut", total = plan.auction } end
        if plan.vendor > 0 then out[#out + 1] = { head = true, act = "Vendor", name = "Better sold to a vendor", total = plan.vendor } end
        for _, r in ipairs(plan.rows) do out[#out + 1] = r end
      end
      local _, priced = ns.PostRows()
      if not priced then        -- no usable market prices: say so, and list only the junk, which a vendor is right for either way
        out[#out + 1] = { head = true, section = true, name = string.upper(ns.NoPricesWhy()) }
        local plan = ns.BagPlan(ns.BagItems(true))
        for _, r in ipairs(plan.rows) do if r.junk then out[#out + 1] = r end end
        return out
      end
      section("IN YOUR BAGS", ns.BagPlan(ns.BagItems(true)))
      local bank, mine, shared = {}, nil, nil
      if ns.BankItems then bank, mine, shared = ns.BankItems() end
      local seen = mine or shared
      if seen then
        section("IN YOUR BANK, SEEN " .. string.upper(ns.Ago(seen)), ns.BagPlan(bank))
      elseif #out > 0 then
        out[#out + 1] = { head = true, section = true, name = "YOUR BANK: OPEN IT ONCE AND WHAT IS WORTH SELLING IS LISTED HERE" }
      end
      return out
    end,
    line = function(r)
      if r.section then return "", "", r.name, "", ns.C.brass, ns.C.brass end
      local colour = r.act == "Auction" and ns.C.up or ns.C.dim
      if r.head then return "", r.act, r.name, ns.Coins(r.total), ns.C.brass, colour == ns.C.dim and ns.C.text or colour end
      local where = r.place and ("   in the " .. r.place) or ""
      return "x" .. r.qty, r.act, r.name .. (r.pace and ("   " .. r.pace) or "") .. where, ns.Coins(r.total), colour, ns.C.text
    end },
  { tab = "Recent", heads = { "WHEN", "WHAT", "ITEM", "AMOUNT" }, empty = "Nothing recorded yet. Collect auction house mail and it will appear here.",
    rows = function() return ns.Recent(200) end,
    line = function(e)
      local k = KIND[e.kind] or { e.kind, "dim" }
      local amount = ""
      if e.kind == "sale" or e.kind == "purchase" or e.kind == "vendor" then amount = ns.Coins(e.gross)
      elseif e.deposit > 0 then amount = ns.Coins(e.deposit) .. " lost" end
      return date("%d %b %H:%M", e.ts), k[1], e.qty .. " x " .. e.name, amount, ns.C[k[2]]
    end },
  { tab = "Items", period = true, heads = { "SOLD", "BOUGHT", "ITEM", "PROFIT" }, empty = "No sales or purchases in this period.",
    rows = function(since) return ns.ByItem(since) end,
    line = function(s)
      local text, _, colour = signed(s.profit)
      return s.sold > 0 and (s.sold .. " sold") or "", s.boughtQty > 0 and (s.boughtQty .. " in") or "", s.name, text, nil, colour
    end },
  { tab = "Days", heads = { "DAY", "SALES", "SOLD AND BOUGHT", "PROFIT" }, empty = "Nothing recorded in the last 30 days.",
    rows = function()
      local out, days = {}, ns.ByDay(30)
      for i = #days, 1, -1 do
        local d = days[i]
        if d.nSales + d.nBought + d.failed > 0 then out[#out + 1] = d end
      end
      return out
    end,
    line = function(d)
      local text, _, colour = signed(d.profit)
      return date("%a %d %b", d.day), d.nSales .. (d.nSales == 1 and " sale" or " sales"),
        "Sold " .. ns.Coins(d.sales) .. "   Bought " .. ns.Coins(d.bought), text, nil, colour
    end },
  { tab = "Characters", period = true, heads = { "", "SALES", "CHARACTER", "PROFIT" }, empty = "No sales or purchases in this period.",
    rows = function(since) return ns.ByCharacter(since) end,
    line = function(s)
      local text, _, colour = signed(s.profit)
      return "", s.nSales .. (s.nSales == 1 and " sale" or " sales"), s.char, text, nil, colour
    end },
  { tab = "Holding", heads = { "LEFT", "", "ITEM", "COST" }, empty = "Nothing bought that you have not sold again.",
    rows = function() return ns.Holding() end,
    line = function(h)
      local away = ns.HoldingMissing(h)
      return h.qty .. " left", "", h.name .. "   paid " .. ns.Coins(h.each) .. " each" .. (away > 0 and ("   |cff7d8a80" .. away .. " not in your bags|r") or ""),
        ns.Coins(h.cost)
    end,
    tip = function(h, tt)
      local away = ns.HoldingMissing(h)
      tt:AddLine(h.name)
      tt:AddLine("Bought on the auction house and not sold there since.", 0.86, 0.87, 0.81, true)
      if away > 0 then
        tt:AddLine(away .. " of them are not in this character's bags.", 0.6, 0.65, 0.6, true)
        tt:AddLine("Shift-click: mark those " .. away .. " as sold to a vendor", 0.83, 0.64, 0.3, true)
        tt:AddLine("Leave them if they are in the bank, the mail or on another character.", 0.6, 0.65, 0.6, true)
      else
        tt:AddLine("Sell them to a vendor and the ledger notes it by itself.", 0.6, 0.65, 0.6, true)
      end
    end,
    click = function(h)
      if not (IsShiftKeyDown and IsShiftKeyDown()) then return end
      local n, gold = ns.RecordVendor(h.id, ns.HoldingMissing(h))
      if n > 0 then ns.Print(n .. " x " .. h.name .. " marked as sold to a vendor" .. (gold > 0 and (" for " .. ns.Coins(gold)) or "") .. ".") end
    end },
  { tab = "Auctions", heads = { "TIME LEFT", "", "AUCTION", "LOWEST YOU SAW" }, empty = "Open the auction house to list your auctions here.",
    rows = function() return ns.MyAuctions() end,
    line = function(a)
      local low = a.low and (ns.Coins(a.low) .. ", " .. ns.Ago(a.lowAt)) or "not browsed"
      return left(a.left), a.beaten and "Beaten" or (a.low and "Lowest" or ""),
        a.qty .. " x " .. a.name .. "   " .. ns.Coins(a.each) .. " each", low, a.beaten and ns.C.down or ns.C.up,
        a.beaten and ns.C.down or ns.C.text
    end },
  { tab = "Unsold", heads = { "CAME BACK", "SOLD", "ITEM", "DEPOSITS LOST" }, empty = "Nothing has come back unsold. Expired and cancelled auctions are listed here with what to do next.",
    rows = function() return ns.Unsold() end,
    line = function(u)
      return u.failed .. " time" .. (u.failed == 1 and "" or "s"), u.sold .. " of " .. math.max(u.posted, u.sold + u.failed),
        u.name .. "   " .. u.advice, ns.Coins(u.lost), ns.C.down, u.lost > 0 and ns.C.down or ns.C.dim
    end },
  { tab = "Deals", heads = { "BELOW", "", "ITEM", "PROFIT EACH" }, empty = "No deals in the price list. It comes from the wowfah Sync app; /reload loads the newest.",
    rows = function() return ns.Deals() end,
    line = function(d)
      return d.off .. "%", "", d.name .. "   lowest " .. ns.Coins(d.low) .. ", market " .. ns.Coins(d.market) .. ", " .. d.sold .. " sold a day",
        ns.Coins(d.profit), ns.C.up, ns.C.up
    end },
}

for _, v in ipairs(ns.views or {}) do VIEWS[#VIEWS + 1] = v end
local function LIST_ROW_Y(i) return -13 - i * 18 end

-- the icon for a row that is about one item: its id is in a different place in different views
function ns.RowIcon(e)
  if type(e) ~= "table" or e.head or e.card then return nil end
  local id = e.out or e.id or e.itemID          -- a craft row is about what it makes
  if type(id) ~= "number" or id <= 0 then return nil end
  local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  return get and ns.Try(get, id) or nil
end

-- a stock icon for each tab, by the game's own file number (each is the icon of an item traded in WoW Forever)
local TAB_ICON = { Gold = "Interface\\MoneyFrame\\UI-GoldIcon", Prices = 134440, Bags = 133634, Crafts = 133057, Deals = 134134, Recent = 134414,
  Items = 132889, Days = 134377, Characters = 135026, Holding = 133633, Auctions = 134938, Unsold = 135435 }

-- two rows of tabs: what to do now, then your records
local TAB_ROWS = { { "Gold", "Worth", "Farm", "Prices", "Bags", "Crafts", "Deals" }, { "Recent", "Items", "Days", "Characters", "Holding", "Auctions", "Unsold" } }
local NEEDS_PRICES = { Prices = false, Bags = true, Crafts = true, Deals = true }
local NO_SYNC = "Market prices come from the free wowfah Sync app: wowfah.com/sync. Install it, then type /reload."

local function tabIndex(name)
  if type(name) == "number" then return name end
  for i, v in ipairs(VIEWS) do if v.tab == name then return i end end
  return 1
end

function ns.RefreshUI()
  if ns.UpdateBroker then ns.UpdateBroker() end
  if not (window and window:IsShown()) then return end
  local C = ns.C
  for i, p in ipairs(ns.Periods()) do
    local s = ns.Summarise(p[2])
    local card = window.cards[i]
    card.value:SetText(ns.Coins(s.profit))
    ns.Colour(card.value, s.profit >= 0 and C.up or C.down)
    card.sold:SetText(string.format("Sold %s (%d)", ns.Coins(s.sales), s.nSales))
    card.bought:SetText(string.format("Bought %s (%d)", ns.Coins(s.bought), s.nBought))
    card.fees:SetText("Fees " .. ns.Coins(s.fees + s.lost))
  end
  for i, card in ipairs(window.cards) do ns.SetBorder(card, i == window.period and C.brass or C.line) end
  local view = VIEWS[window.tab] or VIEWS[1]
  local rows = view.rows(ns.Periods()[window.period][2])
  local top = math.max(0, math.min(window.offset[window.tab] or 0, #rows - ROWS))
  window.offset[window.tab] = top
  for i = 1, 4 do window.heads[i]:SetText(view.heads[i]) end
  if window.search then
    for _, box in ipairs(window.search) do if view.search then box:Show() else box:Hide() end end
  end
  if window.graph then                 -- the picked item's price history, beside the window so it covers nothing
    local id = view.search and ns.LookupSelected and ns.LookupSelected() or nil
    if id and ns.GraphSeries then
      local values, label = ns.GraphSeries(id)
      window.graph:Set(values, label, (ns.SitePrice(id)))
      window.graph:Show()
    else
      window.graph:Hide()
    end
  end
  if ns.db then ns.db.tab = view.tab end
  for i, b in ipairs(window.tabs) do
    local on = i == window.tab
    ns.SetBorder(b, on and C.brass or C.line)
    b.on = on
    ns.Colour(b.label, on and C.brass or C.text)
  end
  for i = 1, ROWS do
    local line, e = window.rows[i], rows[top + i]
    if e then
      local a, b, c, d, bc, dc = view.line(e)
      line.when:SetText(a); line.kind:SetText(b); line.item:SetText(c); line.amount:SetText(d)
      ns.Colour(line.kind, bc or C.text)
      ns.Colour(line.amount, dc or C.text)
      local icon = ns.RowIcon(e)
      if icon then line.icon:SetTexture(icon); line.icon:Show() else line.icon:Hide() end
      line.item:SetPoint("TOPLEFT", icon and 197 or 178, LIST_ROW_Y(i))
      ns.Colour(line.item, type(e) == "table" and e.section and C.brass or C.text)
      if type(e) == "table" and (e.head or e.net) then line.band:Show() else line.band:Hide() end
    else
      line.when:SetText(""); line.kind:SetText(""); line.item:SetText(""); line.amount:SetText("")
      line.icon:Hide(); line.band:Hide()
    end
    if line.hit then line.hit.e, line.hit.view = e, view end
  end
  if #rows == 0 then
    window.rows[1].item:SetText((NEEDS_PRICES[view.tab] and type(WowfahPrices) ~= "table") and NO_SYNC or view.empty)
  end
  if view.search then
    window.count:SetText("")           -- the boxes sit where the count would be
  elseif #rows > ROWS then
    window.count:SetText(string.format("%d to %d of %d. Scroll for more", top + 1, math.min(top + ROWS, #rows), #rows))
  else
    window.count:SetText(view.period and ns.Periods()[window.period][1] or "")
  end
  local fresh, last = ns.NotUploaded()
  if fresh > 0 then
    window.hint:SetText(string.format("%d new record%s not on wowfah.com yet%s", fresh, fresh == 1 and "" or "s",
      last and (". Last upload " .. ns.Ago(last)) or ""))
    ns.Colour(window.hint, C.brass)
  else
    window.hint:SetText(last and ("Everything is uploaded. More at wowfah.com/ledger") or "More at wowfah.com/ledger")
    ns.Colour(window.hint, C.dim)
  end
  ns.SyncChecks(window.checks)
  if window.scope then window.scope:SetChecked(ns.onlyThisCharacter and true or false) end
end

local function build()
  local C = ns.C
  local f = CreateFrame("Frame", "WowfahLedgerWindow", UIParent)
  f:SetSize(W, H)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  ns.Flat(f, C.bg, C.line)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  if UISpecialFrames then table.insert(UISpecialFrames, "WowfahLedgerWindow") end   -- Escape closes it

  -- header
  local icon = f:CreateTexture(nil, "ARTWORK")
  icon:SetSize(22, 22)
  icon:SetPoint("TOPLEFT", 14, -11)
  icon:SetTexture(ns.ICON)
  local title = ns.Text(f, "title")
  title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  title:SetText("wowfah Ledger")
  local sub = ns.Text(f, "small", C.dim)
  sub:SetPoint("LEFT", title, "RIGHT", 10, -1)
  sub:SetText("your gold and auction house profit")
  local x = ns.Button(f, "x", 24, function() f:Hide() end)
  x:SetPoint("TOPRIGHT", -10, -10)
  ns.Rule(f, -44)

  -- four cards: today, 7 days, 30 days, all time
  f.cards = {}
  local cw = (W - 28 - 3 * 8) / 4
  for i, p in ipairs(ns.Periods()) do
    local c = CreateFrame("Frame", nil, f)
    c:SetSize(cw, 92)
    c:SetPoint("TOPLEFT", 14 + (i - 1) * (cw + 8), -56)
    ns.Flat(c)
    c:EnableMouse(true)          -- click a card to make it the period for the Items and Characters views
    c:SetScript("OnMouseUp", function() f.period = i; ns.RefreshUI() end)
    local label = ns.Text(c, "label")
    label:SetPoint("TOPLEFT", 10, -9)
    label:SetText(string.upper(p[1]))
    c.value = ns.Text(c, "big")
    c.value:SetPoint("TOPLEFT", 10, -26)
    c.sold = ns.Text(c, "small")
    c.sold:SetPoint("TOPLEFT", 10, -48)
    c.bought = ns.Text(c, "small")
    c.bought:SetPoint("TOPLEFT", 10, -61)
    c.fees = ns.Text(c, "small", C.dim)
    c.fees:SetPoint("TOPLEFT", 10, -74)
    f.cards[i] = c
  end

  -- one tab per view, in two rows; the window opens on the one used last
  f.period, f.tab, f.offset, f.tabs = 3, tabIndex(ns.db and ns.db.tab or "Gold"), {}, {}
  for r, names in ipairs(TAB_ROWS) do
    local tw = (W - 28 - (#names - 1) * 4) / #names
    for n, name in ipairs(names) do
      local i = tabIndex(name)
      if VIEWS[i].tab == name then
        local b = ns.Button(f, name, tw, function() f.tab = i; ns.RefreshUI() end)
        b:SetPoint("TOPLEFT", 14 + (n - 1) * (tw + 4), -156 - (r - 1) * 28)
        b:SetScript("OnLeave", function(self) ns.SetBorder(self, self.on and C.brass or C.line); ns.Colour(self.label, self.on and C.brass or C.text) end)
        if TAB_ICON[name] then                 -- a small icon before the name; the name moves over to make room
          local icon = b:CreateTexture(nil, "ARTWORK")
          icon:SetSize(14, 14)
          icon:SetTexture(TAB_ICON[name])
          icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
          icon:SetPoint("RIGHT", b.label, "LEFT", -5, 0)
          b.label:ClearAllPoints()
          b.label:SetPoint("CENTER", 9, 0)
          b.icon = icon
        end
        f.tabs[i] = b
      end
    end
  end

  -- the list
  local list = CreateFrame("Frame", nil, f)
  list:SetSize(W - 28, 28 + ROWS * 18 + 6)
  list:SetPoint("TOPLEFT", 14, LIST_Y)
  ns.Flat(list)
  f.heads = {}
  for i, x in ipairs({ 10, 106, 178 }) do
    f.heads[i] = ns.Text(list, "label")
    f.heads[i]:SetPoint("TOPLEFT", x, -9)
  end
  f.heads[4] = ns.Text(list, "label")
  f.heads[4]:SetPoint("TOPRIGHT", -12, -9)
  f.count = ns.Text(list, "small", C.dim)
  f.count:SetPoint("TOPRIGHT", -150, -9)
  ns.Rule(list, -26)
  if list.EnableMouseWheel then
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
      f.offset[f.tab] = math.max(0, (f.offset[f.tab] or 0) - delta * 3)
      ns.RefreshUI()
    end)
  end
  f.rows = {}
  for i = 1, ROWS do
    local y = -13 - i * 18
    if i % 2 == 0 then
      local stripe = list:CreateTexture(nil, "BACKGROUND", nil, 1)
      stripe:SetColorTexture(1, 1, 1, 0.025)
      stripe:SetPoint("TOPLEFT", 1, y + 3)
      stripe:SetSize(W - 30, 18)
    end
    local row = {}
    row.when = ns.Text(list, "small", C.dim)
    row.when:SetPoint("TOPLEFT", 10, y)
    row.when:SetWidth(92)
    row.kind = ns.Text(list, "small")
    row.kind:SetPoint("TOPLEFT", 106, y)
    row.kind:SetWidth(70)
    row.band = list:CreateTexture(nil, "BACKGROUND", nil, 2)       -- behind a heading row, so the list reads in blocks
    row.band:SetColorTexture(ns.C.brass[1], ns.C.brass[2], ns.C.brass[3], 0.09)
    row.band:SetPoint("TOPLEFT", 1, y + 3)
    row.band:SetSize(W - 30, 18)
    row.band:Hide()
    row.icon = list:CreateTexture(nil, "ARTWORK")                  -- the item's own icon
    row.icon:SetSize(14, 14)
    row.icon:SetPoint("TOPLEFT", 178, y + 1)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon:Hide()
    row.item = ns.Text(list, "small")
    row.item:SetPoint("TOPLEFT", 178, y)
    row.item:SetWidth(390)
    row.item:SetWordWrap(false)
    row.amount = ns.Text(list, "small")
    row.amount:SetPoint("TOPRIGHT", -12, y)
    row.amount:SetWidth(120)
    row.amount:SetJustifyH("RIGHT")
    -- the whole row can be pointed at and clicked, for the views that have more to say about a row
    local hit = CreateFrame("Button", nil, list)
    hit:SetPoint("TOPLEFT", 1, y + 3)
    hit:SetSize(W - 30, 18)
    hit:SetScript("OnClick", function(self)
      if self.e and self.view and self.view.click then pcall(self.view.click, self.e) end
    end)
    hit:SetScript("OnEnter", function(self)
      if not (GameTooltip and self.e and self.view) then return end
      local id = type(self.e) == "table" and (self.e.id or self.e.out)
      if self.view.tip then
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        pcall(self.view.tip, self.e, GameTooltip)
        GameTooltip:Show()
      elseif type(id) == "number" and id > 0 and not self.e.card and self.view.search then
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:AddLine("Click for its prices", 0.6, 0.65, 0.6)
        GameTooltip:Show()
      end
    end)
    hit:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row.hit = hit
    f.rows[i] = row
  end

  -- the Prices view: a box to type or drop an item in, and two for the profit sum
  local function box(width, x, hint, onText)
    local e = CreateFrame("EditBox", nil, list, "InputBoxTemplate")
    e:SetSize(width, 18)
    e:SetPoint("TOPLEFT", x, -5)
    e:SetAutoFocus(false)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTextChanged", function(self, user) if user ~= false then pcall(onText, self:GetText() or "") end end)
    local label = ns.Text(list, "small", C.dim)
    label:SetPoint("BOTTOMLEFT", e, "TOPLEFT", 0, -1)
    e.hint = hint
    e:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(self.hint, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    e:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    e:Hide()
    return e
  end
  local find = box(250, 16, "Type an item's name, or shift-click an item or a link into this box.", function(text) ns.LookupQuery(text) end)
  local each, many
  local function sum() ns.LookupPaid(ns.ParseMoney(each:GetText()), tonumber(many:GetText()) or 1) end
  each = box(90, 430, "What you would pay for one, to see the profit: 12g 50s, or 12.5 for gold.", sum)
  many = box(50, 560, "How many you would buy.", sum)
  f.search = { find, each, many }
  if ns.Graph then
    f.graph = ns.Graph(f, 250, 110)
    f.graph:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, -96)
    f.graph:Hide()
  end
  f.find = find
  -- an item shift-clicked while the box has the cursor goes into the box
  local function drop(link)
    if find:IsShown() and find.HasFocus and find:HasFocus() and type(link) == "string" then
      ns.LookupQuery(link)
      find:SetText("")
    end
  end
  if hooksecurefunc then
    if type(ChatEdit_InsertLink) == "function" then hooksecurefunc("ChatEdit_InsertLink", function(link) pcall(drop, link) end) end
    if type(ChatFrameUtil) == "table" and type(ChatFrameUtil.InsertLink) == "function" then
      hooksecurefunc(ChatFrameUtil, "InsertLink", function(link) pcall(drop, link) end)
    end
  end

  -- footer: what to do next, without typing anything
  f.scope = ns.Check(f, "This character only", function(on) ns.onlyThisCharacter = on; ns.RefreshUI() end)
  f.scope:SetPoint("BOTTOMLEFT", 12, 38)
  local hint = ns.Text(f, "small", C.dim)
  hint:SetPoint("BOTTOMLEFT", 16, 16)
  hint:SetText("More at wowfah.com/ledger")
  f.hint = hint
  local settings
  -- two ways to get the ledger onto the site: by hand (always there), or with the wowfah Sync app when it is set up
  local hasApp = ns.HasSyncApp and ns.HasSyncApp()
  local function tip(button, title, text)
    if not (button.HookScript and GameTooltip) then return end
    button:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(title)
      GameTooltip:AddLine(text, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    button:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end
  local up = ns.Button(f, "Manual upload", 120, function() if ns.ShowExport then ns.ShowExport() end end, not hasApp)
  up:SetPoint("BOTTOMRIGHT", -14, 14)
  tip(up, "Manual upload", "Shows a code to copy and paste at wowfah.com/ledger/upload. Works on any computer, with nothing else installed.")
  local save = ns.Button(f, "Save and sync", 120, function() if ns.SaveNow then ns.SaveNow() end end, hasApp)
  save:SetPoint("RIGHT", up, "LEFT", -6, 0)
  if hasApp then
    tip(save, "Save and sync", "Reloads the interface so the game saves your ledger. The wowfah Sync app uploads it a few seconds later. Typing /sync does the same.")
  else
    if save.SetAlpha then save:SetAlpha(0.4) end
    tip(save, "Save and sync (needs wowfah Sync)", "Uploads for you, with no copying and pasting. It needs the free wowfah Sync app for Windows: wowfah.com/sync. If you have just set the app up, type /reload once. Until then, use Manual upload.")
  end
  f.save = save
  local set = ns.Button(f, "Settings", 90, function() if settings:IsShown() then settings:Hide() else settings:Show() end end)
  set:SetPoint("RIGHT", save, "LEFT", -6, 0)

  -- settings: a small panel over the list, so nobody needs a slash command
  settings = CreateFrame("Frame", nil, f)
  settings:SetSize(W - 28, 28 + ROWS * 18 + 6)
  settings:SetPoint("TOPLEFT", 14, LIST_Y)
  settings:SetFrameLevel((f:GetFrameLevel() or 1) + 10)
  ns.Flat(settings, C.bg, C.brass)
  settings:EnableMouse(true)
  settings:Hide()
  local sh = ns.Text(settings, "label")
  sh:SetPoint("TOPLEFT", 10, -9)
  sh:SetText("SETTINGS")
  ns.Rule(settings, -26)
  f.checks = ns.SettingChecks(settings, 8, -30, 21)
  local done = ns.Button(settings, "Done", 80, function() settings:Hide() end)
  done:SetPoint("BOTTOMRIGHT", -10, 10)
  f.settings = settings
  return f
end

-- open the window on one of its views, by its tab name ("Gold", "Prices", "Bags" ...) or its number
function ns.ShowTab(tab)
  if not window then return end
  window.tab = tabIndex(tab)
  local ok, err = pcall(ns.RefreshUI)
  if not ok then ns.Print("could not show that view (" .. tostring(err) .. ")") end
end

function ns.ToggleUI()
  if not window then
    local ok, made = pcall(build)
    if not ok then
      ns.Print("could not open the window (" .. tostring(made) .. "). Your data is still being recorded.")
      local s = ns.Summarise(0)
      ns.Print("All time profit " .. ns.Coins(s.profit) .. " from " .. s.nSales .. " sales.")
      return
    end
    window = made
    window:Hide()
  end
  if window:IsShown() then window:Hide() else window:Show(); ns.RefreshUI() end
end
