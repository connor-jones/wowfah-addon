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

local function refresh()
  if not (panel and panel:IsShown()) then return end
  local plan = ns.BagPlan(ns.BagItems(true))
  local rows = {}
  for _, r in ipairs(plan.rows) do if r.act == "Auction" then rows[#rows + 1] = r end end
  panel.rowsData = rows
  local top = math.max(0, math.min(panel.offset or 0, #rows - ROWS))
  panel.offset = top
  panel.total:SetText(#rows > 0 and ("All of it leaves you " .. ns.Coins(plan.auction)) or "")
  if panel.bank then panel.bank:SetText(ns.BankLine and ns.BankLine() or "") end
  if panel.sell and panel.sell.item then
    for _, t in ipairs(panel.side) do t:SetText("") end
    panel.sideTitle:SetText("")
  elseif panel.side then                       -- the tab's page: the worst of what came back, each with its advice under it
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
      line.value:SetText(ns.Coins(r.each))
      line.pace:SetText(r.pace or "")
      local icon = ns.RowIcon and ns.RowIcon(r)
      if icon then line.icon:SetTexture(icon); line.icon:Show() else line.icon:Hide() end
      line:Show()
    else
      line:Hide()
    end
  end
  if #rows == 0 then
    panel.empty:SetText(type(WowfahPrices) == "table" and "Nothing in your bags beats the vendor at auction right now." or
      "This list needs market prices. They come from the free wowfah Sync app: wowfah.com/sync")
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
  title:SetText("WORTH POSTING FROM YOUR BAGS")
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
  ns.Rule(f, -44)
  f.empty = ns.Text(f, "small", C.dim)
  f.empty:SetPoint("TOPLEFT", 10, -56)
  f.empty:SetWidth(240)
  f.lines = {}
  for i = 1, ROWS do
    local line = CreateFrame("Button", nil, f)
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

local function sellPaint(box)
  local w = box.want
  if not w then return end
  local qty = math.max(1, math.floor(tonumber(box.qty:GetText()) or 1))
  local each = ns.ParseMoney(box.price:GetText())
  box.values = { qty = qty, each = each, duration = box.duration }
  local deposits = ns.Deposits(w, qty)
  for d = 1, 3 do
    box.lengths[d].label:SetText(LENGTH[d] .. "  " .. ns.Coins(deposits[d] or 0))
    ns.SetBorder(box.lengths[d], d == box.duration and ns.C.brass or ns.C.line)
    ns.Colour(box.lengths[d].label, d == box.duration and ns.C.brass or ns.C.text)
  end
  if each > 0 then
    local sum = ns.SellSum(w, qty, each, box.duration)
    box.keep:SetText(string.format("If it sells you keep %s  (cut %s, deposit %s back)", ns.Coins(sum.keep), ns.Coins(sum.cut), ns.Coins(sum.deposit)))
  else
    box.keep:SetText("Type a price, for example 12g 50s")
  end
end

local function sellFill(box, ladder, w)
  local C = ns.C
  box.want = w
  local id = w.id
  local market, _, _, sold = ns.SitePrice(id)
  local parts = {}
  if market then parts[#parts + 1] = "market " .. ns.Coins(market) end
  if sold then parts[#parts + 1] = (ns.Pace(sold) or "") end
  local change = ns.WeekChange and ns.WeekChange(id)
  if change then parts[#parts + 1] = ns.WeekText(change) end
  box.facts:SetText(table.concat(parts, "   "))
  for i = 1, #box.ladder do
    local step = ladder.steps[i]
    if step then
      box.ladder[i]:SetText(string.format("%s   x%d%s%s", ns.Coins(step.price), step.qty, step.mine and "   yours" or "",
        ladder.outlier == step and "   a lone low listing, ignored" or ""))
      ns.Colour(box.ladder[i], step.mine and C.brass or (ladder.outlier == step and C.dim or C.text))
    else
      box.ladder[i]:SetText(i == 1 and "Nothing is listed right now." or "")
    end
  end
  if #ladder.steps > #box.ladder then box.ladder[#box.ladder]:SetText(string.format("and %d more prices above", #ladder.steps - #box.ladder + 1)) end
  local s = ns.Suggest(id, ladder)
  local can = math.max(1, ns.CanPost(w))
  box.qty:SetText(tostring(math.min(can, math.max(1, box.item.qty or 1))))
  box.price:SetText(s and ns.FormatMoney(s.price) or "")
  box.duration = s and s.duration or 3
  local notes = {}
  if s then notes[#notes + 1] = "Price: " .. s.why .. "." end
  if s and s.vendorBetter then notes[#notes + 1] = "|cffde644fA vendor pays " .. ns.Coins(s.vendorBetter) .. " each, more than this leaves you.|r" end
  if s and s.underMarket then notes[#notes + 1] = "|cffd4a44cThe lowest is far under the market price of " .. ns.Coins(s.underMarket) .. ". It may be worth waiting.|r" end
  box.why:SetText(table.concat(notes, " "))
  local values, label = ns.GraphSeries(id)
  box.graph:Set(values, label, market)
  box.status:SetText("")
  sellPaint(box)
end

function ns.SellPick(page, row)
  local box = page.sell
  box.item = row
  box.want = nil
  box.title:SetText(row.name .. (row.qty > 1 and ("   x" .. row.qty .. " in your bags") or ""))
  local icon = ns.RowIcon and ns.RowIcon(row)
  if icon then box.icon:SetTexture(icon); box.icon:Show() else box.icon:Hide() end
  box.facts:SetText("Reading the listings")
  for i = 1, #box.ladder do box.ladder[i]:SetText("") end
  box.why:SetText(""); box.keep:SetText(""); box.status:SetText("")
  box:Show()
  pcall(ns.RefreshPostPanel)
  local sent = ns.LookAt(row, function(ladder, w) if box.item == row then pcall(sellFill, box, ladder, w) end end)
  if not sent then box.facts:SetText("The game would not look this item up. Use Open in the Sell tab.") end
end

function ns.BuildSell(page)
  local C = ns.C
  local box = CreateFrame("Frame", nil, page)
  box:SetPoint("TOPLEFT", 276, -4)
  box:SetPoint("BOTTOMRIGHT", -4, 4)
  box:Hide()
  box.duration = 3
  box.icon = box:CreateTexture(nil, "ARTWORK")
  box.icon:SetSize(26, 26)
  box.icon:SetPoint("TOPLEFT", 8, -6)
  box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  box.title = ns.Text(box, "body")
  box.title:SetPoint("TOPLEFT", 42, -6)
  box.facts = ns.Text(box, "small", C.dim)
  box.facts:SetPoint("TOPLEFT", 42, -22)
  local back = ns.Button(box, "Back to the list", 110, function() box.item, box.want = nil, nil; box:Hide(); pcall(ns.RefreshPostPanel) end)
  back:SetPoint("TOPRIGHT", -6, -6)

  local head = ns.Text(box, "label")
  head:SetPoint("TOPLEFT", 8, -44)
  head:SetText("LISTED NOW, CHEAPEST FIRST")
  box.ladder = {}
  for i = 1, 6 do
    box.ladder[i] = ns.Text(box, "small")
    box.ladder[i]:SetPoint("TOPLEFT", 8, -46 - i * 15)
  end
  box.graph = ns.Graph(box, 250, 96)
  box.graph:SetPoint("TOPRIGHT", -6, -42)

  local post = ns.Text(box, "label")
  post:SetPoint("TOPLEFT", 8, -152)
  post:SetText("POST IT")
  local function field(label, x, width)
    local t = ns.Text(box, "small", C.dim)
    t:SetPoint("TOPLEFT", x, -172)
    t:SetText(label)
    local e = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetPoint("TOPLEFT", x + 4, -186)
    e:SetAutoFocus(false)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTextChanged", function(_, user) if user then box.status:SetText(""); if box.want then box.want.confirming = nil end; pcall(sellPaint, box) end end)
    return e
  end
  box.qty = field("How many", 8, 60)
  box.price = field("Price each", 92, 130)
  box.lengths = {}
  for d = 1, 3 do
    local b = ns.Button(box, LENGTH[d], 148, function() box.duration = d; if box.want then box.want.confirming = nil end; pcall(sellPaint, box) end)
    b:SetPoint("TOPLEFT", 8 + (d - 1) * 154, -216)
    b:SetScript("OnLeave", function() pcall(sellPaint, box) end)
    box.lengths[d] = b
  end
  box.keep = ns.Text(box, "small")
  box.keep:SetPoint("TOPLEFT", 8, -250)
  box.why = ns.Text(box, "small", C.dim)
  box.why:SetPoint("TOPLEFT", 8, -268)
  box.why:SetWidth(470)
  box.why:SetWordWrap(true)

  -- one press, one auction: the call to the game is made here, inside the click, and nowhere else
  box.post = ns.Button(box, "Post", 120, function()
    local v, w = box.values, box.want
    if not (v and w) then return end
    local ok, result, why = pcall(ns.PostNow, w, v.qty, v.each, v.duration, true)
    if not ok then box.status:SetText("The game refused: " .. tostring(result)); return end
    if result == "confirm" then box.status:SetText("The game asks you to confirm: press Post again.")
    elseif result == "posted" then
      box.status:SetText("Posted " .. v.qty .. " at " .. ns.Coins(v.each) .. " each.")
      box.want = nil
    else box.status:SetText(why or "Nothing was posted.") end
  end, true)
  box.post:SetPoint("BOTTOMLEFT", 8, 8)
  local open = ns.Button(box, "Open in the Sell tab", 150, function() if box.item then pcall(offer, box.item) end end)
  open:SetPoint("LEFT", box.post, "RIGHT", 8, 0)
  box.status = ns.Text(box, "small", C.brass)
  box.status:SetPoint("LEFT", open, "RIGHT", 10, 0)
  return box
end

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
  lib:CreateTab(TAB_ID, panel, "wowfah", "wowfah: worth posting")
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
