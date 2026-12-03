-- Every listing of one item, in a table of its own beside the auction house window. The Sell and Buy pages have room
-- for the six cheapest prices; this shows all of them, with how many you would have bought by each price and what
-- that would have cost. It is drawn from the listings the page has already read: it asks the game nothing.

local _, ns = ...

local ROWS, ROW_H, W = 18, 17, 380
-- heading, left edge, width, which way it lines up
local COLS = { { "PRICE EACH", 8, 96, "LEFT" }, { "QTY", 110, 46, "RIGHT" }, { "UP TO HERE", 162, 70, "RIGHT" },
  { "COST TO HERE", 238, 100, "RIGHT" }, { "", 346, 30, "LEFT" } }

-- { price, qty, upTo (how many you could buy at or under this price), cost (what those cost), mine } cheapest first.
-- Your own auctions are shown and left out of the running sums: you cannot buy them.
function ns.ListingRows(ladder)
  local out, qty, cost = {}, 0, 0
  for _, s in ipairs(ladder and ladder.steps or {}) do
    if not s.mine then qty, cost = qty + s.qty, cost + s.qty * s.price end
    out[#out + 1] = { price = s.price, qty = s.qty, upTo = qty, cost = cost, mine = s.mine and true or false }
  end
  return out
end

local panel

local function paint()
  local C = ns.C
  local rows = panel.data or {}
  local most = math.max(0, #rows - ROWS)
  panel.top = math.max(0, math.min(panel.top or 0, most))
  for i = 1, ROWS do
    local r, line = rows[panel.top + i], panel.rows[i]
    if r then
      line[1]:SetText(ns.Coins(r.price))
      line[2]:SetText(r.qty)
      line[3]:SetText(r.mine and "" or r.upTo)
      line[4]:SetText(r.mine and "" or ns.Coins(r.cost))
      line[5]:SetText(r.mine and "yours" or "")
      for c = 1, 5 do ns.Colour(line[c], r.mine and C.brass or C.text) end
      line.rule:Show()
    else
      for c = 1, 5 do line[c]:SetText("") end
      line.rule:Hide()
    end
  end
  if #rows == 0 then
    panel.rows[1][1]:SetText("Nothing listed.")
    ns.Colour(panel.rows[1][1], C.dim)
  end
  local listed = 0
  for _, r in ipairs(rows) do listed = listed + r.qty end
  local foot = #rows .. (#rows == 1 and " price, " or " prices, ") .. listed .. " listed"
  if #rows > ROWS then foot = foot .. string.format(". Showing %d to %d: scroll for more", panel.top + 1, math.min(panel.top + ROWS, #rows)) end
  panel.foot:SetText(foot)
end

local function build()
  local C = ns.C
  local f = CreateFrame("Frame", "WowfahLedgerListings", UIParent)
  f:SetSize(W, 62 + ROWS * ROW_H)
  f:SetFrameStrata("HIGH")
  ns.Flat(f, C.bg, C.line)
  f:EnableMouse(true)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, way)
    panel.top = (panel.top or 0) - way * 3
    pcall(paint)
  end)
  f.title = ns.Text(f, "body")
  f.title:SetPoint("TOPLEFT", 8, -7)
  f.title:SetWidth(W - 80)
  f.title:SetJustifyH("LEFT")
  f.title:SetWordWrap(false)
  local close = ns.Button(f, "Close", 54, function() f:Hide() end)
  close:SetPoint("TOPRIGHT", -6, -4)
  close:SetHeight(18)
  for _, c in ipairs(COLS) do
    local h = ns.Text(f, "label")
    h:SetPoint("TOPLEFT", c[2], -30)
    h:SetWidth(c[3])
    h:SetJustifyH(c[4])
    h:SetText(c[1])
  end
  ns.Rule(f, -44)
  -- a line between the columns, from the headings to the foot
  for i = 2, #COLS do
    local v = f:CreateTexture(nil, "BORDER")
    v:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
    v:SetPoint("TOPLEFT", COLS[i][2] - 5, -28)
    v:SetPoint("BOTTOMLEFT", COLS[i][2] - 5, 22)
    v:SetWidth(1)
  end
  f.rows = {}
  for i = 1, ROWS do
    local y = -46 - (i - 1) * ROW_H
    local line = {}
    for c, col in ipairs(COLS) do
      local t = ns.Text(f, "small")
      t:SetPoint("TOPLEFT", col[2], y - 3)
      t:SetWidth(col[3])
      t:SetJustifyH(col[4])
      t:SetWordWrap(false)
      line[c] = t
    end
    line.rule = ns.Rule(f, y - ROW_H, 1)             -- and a line under every row
    f.rows[i] = line
  end
  f.foot = ns.Text(f, "small", C.dim)
  f.foot:SetPoint("BOTTOMLEFT", 8, 6)
  f:Hide()
  return f
end

-- Show the table for `owner` (the page that holds the listings). `ladder` is what ns.Ladder made of them.
function ns.ShowListings(owner, name, ladder)
  if not panel then
    local ok, made = pcall(build)
    if not ok then
      if ns.db and ns.db.debug then ns.db.debug.lastError = tostring(made) end
      ns.Print("could not draw the listings table.")
      return false
    end
    panel = made
  end
  if owner and not owner.listingsHooked and owner.HookScript then       -- the table goes when its page does
    owner.listingsHooked = true
    pcall(owner.HookScript, owner, "OnHide", function(self) ns.HideListings(self) end)
  end
  panel.owner, panel.top = owner, 0
  panel.title:SetText(name or "")
  panel.data = ns.ListingRows(ladder)
  panel:ClearAllPoints()
  local beside = AuctionHouseFrame or owner
  if beside then panel:SetPoint("TOPLEFT", beside, "TOPRIGHT", 6, 0) else panel:SetPoint("CENTER", UIParent, "CENTER", 300, 0) end
  panel:Show()
  pcall(paint)
  return true
end

-- The page read its listings again, or moved to another item: keep the open table in step, where it was scrolled to.
function ns.UpdateListings(owner, name, ladder)
  if not (panel and panel:IsShown() and panel.owner == owner) then return end
  if name then panel.title:SetText(name) end
  panel.data = ns.ListingRows(ladder)
  pcall(paint)
end

function ns.HideListings(owner)
  if panel and (owner == nil or panel.owner == owner) then panel:Hide() end
end

function ns.ToggleListings(owner, name, ladder)
  if panel and panel:IsShown() and panel.owner == owner then panel:Hide(); return false end
  return ns.ShowListings(owner, name, ladder)
end

ns.On("AUCTION_HOUSE_CLOSED", function() if panel then panel:Hide() end end)

ns._listings = { panel = function() return panel end, paint = function() pcall(paint) end, ROWS = ROWS }
