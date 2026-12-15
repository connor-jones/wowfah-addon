-- The look of every wowfah window: flat dark panels, thin borders, one brass accent. Kept in one place so
-- the windows match each other and the website.

local _, ns = ...

ns.C = {
  bg = { 0.045, 0.055, 0.05, 0.97 }, panel = { 0.075, 0.09, 0.08, 1 }, raised = { 0.11, 0.13, 0.115, 1 },
  line = { 0.19, 0.23, 0.20, 1 }, brass = { 0.83, 0.64, 0.30, 1 }, text = { 0.92, 0.91, 0.86, 1 },
  dim = { 0.58, 0.62, 0.58, 1 }, up = { 0.50, 0.77, 0.42, 1 }, down = { 0.87, 0.39, 0.31, 1 },
}
local C = ns.C

local function thin(tex, horizontal)
  -- one screen pixel whatever the interface scale, where the game can work that out
  if PixelUtil and PixelUtil.SetHeight then
    if horizontal then PixelUtil.SetHeight(tex, 1) else PixelUtil.SetWidth(tex, 1) end
  elseif horizontal then tex:SetHeight(1) else tex:SetWidth(1) end
end

-- a flat background and a one pixel border on any frame
function ns.Flat(f, bg, border)
  bg, border = bg or C.panel, border or C.line
  local fill = f:CreateTexture(nil, "BACKGROUND")
  fill:SetAllPoints(f)
  fill:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 1)
  f.fill = fill
  f.edges = {}
  for i, e in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
                       { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
    local t = f:CreateTexture(nil, "BORDER")
    t:SetColorTexture(border[1], border[2], border[3], border[4] or 1)
    t:SetPoint(e[1])
    t:SetPoint(e[2])
    thin(t, e[3])
    f.edges[i] = t
  end
  return f
end

function ns.SetBorder(f, colour)
  for _, t in ipairs(f.edges or {}) do t:SetColorTexture(colour[1], colour[2], colour[3], colour[4] or 1) end
end

-- a horizontal rule across a frame, `y` below its top
function ns.Rule(f, y, inset)
  local t = f:CreateTexture(nil, "BORDER")
  t:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
  t:SetPoint("TOPLEFT", inset or 0, y)
  t:SetPoint("TOPRIGHT", -(inset or 0), y)
  thin(t, true)
  return t
end

-- a faint line along the bottom of a list row, so long lists read as rows
function ns.RowLine(row)
  local t = row:CreateTexture(nil, "BORDER")
  t:SetColorTexture(C.line[1], C.line[2], C.line[3], 0.7)
  t:SetPoint("BOTTOMLEFT", 0, 0)
  t:SetPoint("BOTTOMRIGHT", 0, 0)
  thin(t, true)
  row.rowLine = t
  return t
end

local FONT = { title = "GameFontNormalLarge", big = "GameFontNormalLarge", body = "GameFontHighlight",
  small = "GameFontHighlightSmall", label = "GameFontNormalSmall", number = "NumberFontNormal" }

function ns.Text(parent, kind, colour)
  local t = parent:CreateFontString(nil, "OVERLAY", FONT[kind] or FONT.body)
  colour = colour or (kind == "label" and C.brass) or (kind == "title" and C.brass) or C.text
  t:SetTextColor(colour[1], colour[2], colour[3])
  t:SetJustifyH("LEFT")
  return t
end

-- a flat button; `primary` fills it with the accent colour
function ns.Button(parent, label, width, onClick, primary)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, 24)
  ns.Flat(b, primary and { C.brass[1] * 0.9, C.brass[2] * 0.9, C.brass[3] * 0.9, 1 } or C.raised, primary and C.brass or C.line)
  local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  t:SetPoint("CENTER")
  t:SetText(label)
  if primary then t:SetTextColor(0.08, 0.07, 0.04) else t:SetTextColor(C.text[1], C.text[2], C.text[3]) end
  b.label = t
  b:SetScript("OnEnter", function(self)
    ns.SetBorder(self, C.brass)
    if not primary then t:SetTextColor(C.brass[1], C.brass[2], C.brass[3]) end
  end)
  b:SetScript("OnLeave", function(self)
    ns.SetBorder(self, primary and C.brass or C.line)
    if not primary then t:SetTextColor(C.text[1], C.text[2], C.text[3]) end
  end)
  b:SetScript("OnClick", onClick)
  b.onClick = onClick              -- so a key binding can press it (Extras.lua)
  return b
end

function ns.Check(parent, label, onClick)
  local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  c:SetSize(24, 24)
  c:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  local t = ns.Text(parent, "small")
  t:SetPoint("LEFT", c, "RIGHT", 2, 0)
  t:SetText(label)
  c.label = t
  return c
end

-- gold, silver and copper with the game's coin icons, for headline figures and tooltips
function ns.Coins(copper)
  copper = math.floor((copper or 0) + 0.5)
  local sign = ""
  if copper < 0 then sign, copper = "-", -copper end
  local fn = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
  local s = fn and ns.Try(fn, copper)
  if s and s ~= "" then return sign .. s end
  return sign .. ns.FormatMoney(copper)
end

function ns.Colour(t, colour)
  t:SetTextColor(colour[1], colour[2], colour[3])
end

-- An item's name in the colour of its rarity, as the game shows it in the bags: green, blue, purple. Common (white)
-- and unknown items keep the addon's own text colour, so the lists stay calm and the good things stand out.
-- -> { r, g, b }
function ns.QualityColour(id, quality)
  if quality == nil and id and id > 0 then
    quality = C_Item and C_Item.GetItemQualityByID and ns.Try(C_Item.GetItemQualityByID, id)
    if quality == nil then
      local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
      if get then quality = select(3, ns.Try(get, id)) end
    end
  end
  quality = tonumber(quality)
  if not quality or quality == 1 then return C.text end
  local c = type(ITEM_QUALITY_COLORS) == "table" and ITEM_QUALITY_COLORS[quality]
  if type(c) == "table" and c.r then return { c.r, c.g, c.b } end
  local own = { [0] = { 0.62, 0.62, 0.62 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 } }
  return own[quality] or C.text
end
function ns.PaintName(t, id, quality) ns.Colour(t, ns.QualityColour(id, quality)) end

-- every on and off choice the addon has, in one list, so the ledger's Settings panel and the game's Options page
-- always offer the same ones
ns.SETTINGS = {
  { label = "Show the gold panel on screen (what came in and went out)",
    get = function() return ns.db.overlay and ns.db.overlay.shown and true or false end,
    set = function(on) if ns.ShowOverlay then ns.ShowOverlay(on) end end },
  { label = "Show prices on item tooltips and when I post an auction",
    get = function() return ns.db.tips and true or false end, set = function(on) ns.db.tips = on end },
  { label = "At a vendor, show what my junk sells for and what should go to auction",
    get = function() return ns.db.vendorLine ~= false end, set = function(on) ns.db.vendorLine = on end },
  { label = "Show what is worth posting beside the auction house",
    get = function() return ns.db.postPanel ~= false end, set = function(on) if ns.ShowPostPanel then ns.ShowPostPanel(on) end end },
  { label = "A sound and a notice when one of my auctions sells",
    get = function() return ns.db.soldAlert ~= false end, set = function(on) ns.db.soldAlert = on end },
  { label = "A sound and a notice when a scan finds something on my lists cheap",
    get = function() return ns.db.listAlert ~= false end, set = function(on) ns.db.listAlert = on end },
  { label = "Show the wowfah button on the minimap",
    get = function() return not (ns.db.minimap and ns.db.minimap.hide) end,
    set = function(on) if ns.ShowMinimapButton then ns.ShowMinimapButton(on) end end },
  { label = "Answer price questions in guild chat (a question mark and an item link)",
    get = function() return ns.db.guildReply and true or false end, set = function(on) ns.db.guildReply = on end },
  { label = "Share anonymous sale prices with wowfah.com when I upload",
    get = function() return ns.db.share and true or false end, set = function(on) ns.db.share = on end },
  { label = "Share what drops where (creatures, nodes, vendors, quests). No character names",
    get = function() return ns.db.lootShare == true end, set = function(on) if ns.SetLoot then ns.SetLoot(on, true) end end },
}

-- one tick box per choice, down from `y`; returns them so the owner can set their ticks when it is shown
function ns.SettingChecks(parent, x, y, step)
  local out = {}
  for i, s in ipairs(ns.SETTINGS) do
    local c = ns.Check(parent, s.label, s.set)
    c:SetPoint("TOPLEFT", x, y - (i - 1) * (step or 26))
    c.setting = s
    out[i] = c
  end
  return out
end

function ns.SyncChecks(checks)
  for _, c in ipairs(checks or {}) do c:SetChecked(c.setting.get()) end
end
