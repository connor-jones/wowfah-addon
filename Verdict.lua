-- What to do with an item: auction it or sell it to a vendor, and what each would leave you with. The market price
-- and how many sell a day come from the wowfah Sync price list; without it there is only the vendor price to go by.
-- Advice only. Nothing is sold, posted or moved for you.

local _, ns = ...

-- how quickly it sells, in a few words
function ns.Pace(sold)
  if type(sold) ~= "number" then return nil end
  if sold >= 20 then return ns.L["sells fast"] end
  if sold >= 1 then return ns.T("about {n} sell a day", { n = math.floor(sold + 0.5) }) end
  return ns.L["rarely sells"]
end

-- Sell-through: of what was on offer in a day, the share that sold. Sales a day are the site's estimate (the game
-- publishes no sales); the number listed is what this addon last saw at the auction house, in a scan or a look.
-- The same sum as the site's own sell-through. -> percent, listed, sold a day; or nil when either half is missing
function ns.SellThrough(itemID)
  local market, _, _, sold = ns.SitePrice(itemID)
  local listed = ns.ListedCount and ns.ListedCount(itemID)
  if not (market and type(sold) == "number" and sold >= 0 and listed and sold + listed > 0) then return nil end
  return math.floor(sold / (sold + listed) * 100 + 0.5), listed, sold
end

-- Your own: of everything of this item you have had back from the auction house, how much of it sold. Exact, from
-- your ledger; said only after three auctions have finished. -> percent, sold, out of
function ns.OwnSellThrough(itemID)
  local s = ns.ItemStats(itemID)
  if not s or (s.nSales or 0) + (s.nFailed or 0) < 3 then return nil end
  local all = s.soldQty + (s.backQty or 0)
  if all <= 0 then return nil end
  return math.floor(s.soldQty / all * 100 + 0.5), s.soldQty, all
end

-- { best = "auction" | "vendor" | nil, auction = what one leaves after the cut, vendor = what a vendor pays for one,
--   market, sold (a day), slow = true when under one a day sells }
function ns.Verdict(itemID)
  if not itemID then return nil end
  local market, _, _, sold = ns.SitePrice(itemID)
  local vendor = ns.VendorPrice(itemID)
  if not (market or vendor) then return nil end
  local v = { market = market, vendor = vendor, sold = sold, auction = market and math.floor(market * ns.Keep()) or nil }
  v.slow = market ~= nil and (sold or 0) < 1
  if market and vendor then
    -- something that rarely sells has to beat the vendor clearly to be worth a deposit and the wait
    local need = v.slow and vendor * 1.5 or vendor
    v.best = v.auction > need and "auction" or "vendor"
  elseif market then
    v.best = "auction"
  else
    v.best = "vendor"
  end
  return v
end

-- one line of advice for tooltips: label, text
function ns.VerdictLine(itemID)
  local v = ns.Verdict(itemID)
  if not (v and v.market) then return nil end       -- with no market price there is no choice to advise on
  if v.best == "auction" then
    local pace = ns.Pace(v.sold)
    return ns.L["Best: auction"], ns.T("you keep {price} each", { price = ns.Coins(v.auction) }) .. (pace and (", " .. pace) or "")
  end
  return ns.L["Best: vendor"], ns.T("{price} each", { price = ns.Coins(v.vendor) }) .. ", "
    .. (v.slow and ns.L["it rarely sells at auction"] or ns.T("auction leaves {price}", { price = ns.Coins(v.auction) }))
end

-- your own record with an item, in one line: "posted 8, sold 3, 2 came back"
function ns.RecordLine(itemID)
  local s = ns.ItemStats(itemID)
  if not (s and (s.nPosted or 0) > 0) then return nil end
  local parts = { ns.T("posted {n}", { n = s.nPosted }), ns.T("sold {n}", { n = s.nSales }) }
  if (s.nFailed or 0) > 0 then parts[#parts + 1] = ns.T("{n} came back", { n = s.nFailed }) end
  if (s.lost or 0) > 0 then parts[#parts + 1] = ns.T("{price} in deposits lost", { price = ns.Coins(s.lost) }) end
  return table.concat(parts, ", ")
end

-- what you made on each one you bought and sold again, after the cut
function ns.ProfitEach(itemID)
  local s = ns.ItemStats(itemID)
  local out = s and (s.soldQty + (s.vendQty or 0)) or 0          -- sold at auction, or to a vendor
  if not (s and out > 0 and s.boughtQty > 0) then return nil end
  return (s.soldGross - (s.soldCut or 0) + (s.vendGross or 0)) / out - s.boughtGross / s.boughtQty
end

local function itemName(id)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  return (get and ns.Try(get, id)) or ("item " .. id)
end

-- The bags sorted into what to auction and what to vendor.
-- items: from ns.BagItems(true). -> { rows = { { id, name, qty, act, each, total } } best first, auction, vendor (totals),
--   junk (what the grey items sell for), keep (kinds with no price either way) }
function ns.BagPlan(items)
  local plan = { rows = {}, auction = 0, vendor = 0, junk = 0, keep = 0, nAuction = 0 }
  local free, junk = {}, {}          -- item id -> how many you could auction; how many are grey junk
  local at = {}
  for _, it in ipairs(items or {}) do
    if it.id and it.qty and it.qty > 0 then
      if it.quality == 0 then junk[it.id] = (junk[it.id] or 0) + it.qty
      elseif not it.bound then
        free[it.id] = (free[it.id] or 0) + it.qty
        if (it.bag or it.place) and not at[it.id] then at[it.id] = it end       -- where one of them is, for the posting list
      else plan.keep = plan.keep + 1 end          -- bound gear is yours to keep
    end
  end
  local function row(id, qty, act, each, pace)
    local total = each * qty
    plan.rows[#plan.rows + 1] = { id = id, name = itemName(id), qty = qty, act = act, each = each, total = total, pace = pace,
      bag = at[id] and at[id].bag, slot = at[id] and at[id].slot, place = at[id] and at[id].place }
    if act == "Auction" then plan.auction, plan.nAuction = plan.auction + total, plan.nAuction + 1 else plan.vendor = plan.vendor + total end
  end
  for id, qty in pairs(junk) do
    local vendor = ns.VendorPrice(id)
    if vendor then
      plan.junk = plan.junk + vendor * qty
      row(id, qty, "Vendor", vendor)
      plan.rows[#plan.rows].junk = true
    end
  end
  for id, qty in pairs(free) do
    local v = ns.Verdict(id)
    if v and v.best == "auction" then row(id, qty, "Auction", v.auction, ns.Pace(v.sold))
    elseif v and v.vendor then row(id, qty, "Vendor", v.vendor)
    else plan.keep = plan.keep + 1 end
  end
  table.sort(plan.rows, function(a, b) if a.total ~= b.total then return a.total > b.total end return a.id < b.id end)
  return plan
end

-- ---- at a vendor: what the junk is worth, and a warning about what should go to auction instead ----
local strip

local function vendorText()
  local plan = ns.BagPlan(ns.BagItems(true))
  local parts = {}
  if plan.junk > 0 then parts[#parts + 1] = "Your junk sells for " .. ns.Coins(plan.junk) end
  if plan.nAuction > 0 then
    parts[#parts + 1] = string.format("|cffd4a44c%d thing%s in your bags would leave %s at auction|r", plan.nAuction, plan.nAuction == 1 and "" or "s", ns.Coins(plan.auction))
  end
  return table.concat(parts, "   ")
end
ns._vendorText = vendorText

-- Where the line sits: under the vendor window's own tabs (Merchant, Buyback), which hang below the window and used
-- to cover it. -> the frame to hang from, and how far below it
local function vendorAnchor()
  local tab = _G.MerchantFrameTab1
  if type(tab) == "table" and tab.IsShown and tab:IsShown() then return tab, -2 end
  return MerchantFrame, -2
end
ns._vendorAnchor = vendorAnchor

local closedFor = false          -- the player closed the line: it stays away until the next login
-- the line is wanted: hints are on, its own switch is on, and it was not closed this sitting
local function vendorWanted()
  return ns.db and ns.db.tips and ns.db.vendorLine ~= false and not closedFor and true or false
end
ns._vendorWanted = vendorWanted
ns._vendorClose = function() closedFor = true; if strip then strip:Hide() end end

local function showStrip()
  if not MerchantFrame then return end
  if not vendorWanted() then
    if strip then strip:Hide() end
    return
  end
  if not strip then
    strip = CreateFrame("Frame", nil, MerchantFrame)
    strip:SetSize(330, 22)
    ns.Flat(strip, ns.C.bg, ns.C.line)
    strip.text = ns.Text(strip, "small")
    strip.text:SetPoint("LEFT", 8, 0)
    strip.close = CreateFrame("Button", nil, strip)
    strip.close:SetSize(18, 18)
    strip.close:SetPoint("RIGHT", -2, 0)
    strip.close.label = ns.Text(strip.close, "small")
    strip.close.label:SetPoint("CENTER")
    strip.close.label:SetText("x")
    strip.close:SetScript("OnClick", ns._vendorClose)
    strip.close:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Hide this line until you next log in.\nTo switch it off for good: /wowfah, Settings.", 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    strip.close:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  local to, down = vendorAnchor()
  strip:ClearAllPoints()
  strip:SetPoint("TOPLEFT", to, "BOTTOMLEFT", to == MerchantFrame and 4 or 0, down)
  local text = vendorText()
  strip.text:SetText(text)
  local wide = strip.text.GetStringWidth and tonumber(strip.text:GetStringWidth())
  if wide and wide > 0 then strip:SetWidth(math.max(160, wide + 36)) end       -- as wide as its words, so none are cut off
  if text == "" then strip:Hide() else strip:Show() end
end
ns._vendorStrip = function() return strip end

local atVendor = false
local function opened() atVendor = true; pcall(showStrip) end
ns.On("MERCHANT_SHOW", opened)
ns.On("MERCHANT_CLOSED", function() atVendor = false end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(id)
  local t = Enum and Enum.PlayerInteractionType
  if t and id == t.Merchant then opened() end
end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(id)
  local t = Enum and Enum.PlayerInteractionType
  if t and id == t.Merchant then atVendor = false end
end)
ns.On("BAG_UPDATE_DELAYED", function()
  if atVendor then pcall(showStrip) end
  if ns.RefreshUI then pcall(ns.RefreshUI) end
end)
