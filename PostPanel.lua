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
        advice = "Vendor it: " .. ns.FormatMoney(v.vendor) .. " each"
      elseif s.nFailed >= 3 and s.nSales == 0 then
        advice = "Stop posting it: never sold in " .. s.nFailed .. " tries"
      elseif v and v.slow then
        advice = "Rarely sells: post it for the longest time, or keep it"
      elseif lowest and lowest > 0 then
        advice = "Relist near " .. ns.FormatMoney(lowest) .. ", the lowest listed"
      elseif v and v.market then
        advice = "Relist near " .. ns.FormatMoney(v.market) .. ", the market price"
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
  panel.total:SetText(#rows > 0 and ("All of it leaves you " .. ns.FormatMoney(plan.auction)) or "")
  for i = 1, ROWS do
    local line, r = panel.lines[i], rows[top + i]
    line.row = r
    if r then
      line.name:SetText(r.name .. (r.qty > 1 and (" x" .. r.qty) or ""))
      line.value:SetText(ns.FormatMoney(r.each))
      line.pace:SetText(r.pace or "")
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

local function build(parent)
  local C = ns.C
  local f = CreateFrame("Frame", "WowfahLedgerPostPanel", parent)
  f:SetSize(262, 62 + ROWS * 30)
  f:SetPoint("TOPLEFT", parent, "TOPRIGHT", 3, 0)
  ns.Flat(f, C.bg, C.line)
  f:EnableMouse(true)
  local title = ns.Text(f, "label")
  title:SetPoint("TOPLEFT", 10, -9)
  title:SetText("WORTH POSTING")
  local x = ns.Button(f, "x", 22, function() ns.db.postPanel = false; f:Hide(); ns.Print("The posting list is hidden. /wowfah post brings it back.") end)
  x:SetPoint("TOPRIGHT", -6, -5)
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
    line.name = ns.Text(line, "small")
    line.name:SetPoint("TOPLEFT", 7, -3)
    line.name:SetWidth(160)
    line.name:SetWordWrap(false)
    line.pace = ns.Text(line, "small", C.dim)
    line.pace:SetPoint("BOTTOMLEFT", 7, 3)
    line.value = ns.Text(line, "small", C.up)
    line.value:SetPoint("RIGHT", -7, 0)
    line.value:SetJustifyH("RIGHT")
    line:SetScript("OnClick", function(self) pcall(offer, self.row) end)
    line:SetScript("OnEnter", function(self)
      ns.SetBorder(self, C.brass)
      if not (GameTooltip and self.row) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(self.row.name)
      for _, l in ipairs(ns.ItemLines(self.row.id)) do GameTooltip:AddDoubleLine(l[1], l[2], C.brass[1], C.brass[2], C.brass[3], 1, 1, 1) end
      GameTooltip:AddLine("Click to put it in the sell box. You set the price and post.", 0.6, 0.65, 0.6)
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

function ns.ShowPostPanel(show)
  ns.db.postPanel = show and true or false
  local ah = AuctionHouseFrame
  if show and not panel and type(ah) == "table" then
    local ok, made = pcall(build, ah)
    if ok then panel = made else ns.db.debug.lastError = tostring(made) end
  end
  if panel then
    if show then panel:Show(); pcall(refresh) else panel:Hide() end
  end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  if ns.db.postPanel == nil then ns.db.postPanel = true end
  if ns.db.postPanel then pcall(ns.ShowPostPanel, true) end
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
