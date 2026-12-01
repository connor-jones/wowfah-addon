-- The gold panel: a small box you can leave on screen that says what came in and what went out, by heading,
-- for this sitting, today or the last seven days. Drag it anywhere. Click the top line to change the period,
-- right-click to fold it down to one line. /wowfah overlay shows and hides it.

local _, ns = ...

local W, LINE, MAX_LINES = 214, 15, 9
local PERIODS = {
  { key = "session", label = "This sitting", since = function() return "session" end },
  { key = "today", label = "Today", since = function() return ns.StartOfDay(time()) end },
  { key = "week", label = "7 days", since = function() return ns.StartOfDay(time()) - 6 * 86400 end },
}

local panel

local function opts()
  local o = ns.db.overlay
  if o.period == nil then o.period = 2 end
  if o.scale == nil then o.scale = 1 end
  if o.alpha == nil then o.alpha = 1 end
  if o.combat == nil then o.combat = true end      -- out of the way in a fight
  return o
end

local function period()
  return PERIODS[opts().period] or PERIODS[2]
end

local function signed(copper)
  return (copper >= 0 and "+" or "") .. ns.FormatMoney(copper)
end

-- the latest changes under one heading, as a tooltip on its line
local function showChanges(self)
  if not (GameTooltip and self.key) then return end
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine(self.title or "")
  local rows = ns.MoneyLog(self.key, 8)
  for _, r in ipairs(rows) do
    local good = r.delta > 0
    GameTooltip:AddDoubleLine(date("%d %b %H:%M", r.ts), signed(r.delta), 0.6, 0.65, 0.6, good and 0.5 or 0.87, good and 0.77 or 0.39, good and 0.42 or 0.31)
  end
  if #rows == 0 then GameTooltip:AddLine("Nothing recent.", 0.6, 0.65, 0.6) end
  GameTooltip:Show()
end

local function hideTip() if GameTooltip then GameTooltip:Hide() end end

local function breakdown(tt, since)
  local v = ns.MoneyView(since)
  for _, r in ipairs(v.income) do tt:AddDoubleLine(r.label, "+" .. ns.FormatMoney(r.amount), 1, 1, 1, 0.5, 0.77, 0.42) end
  for _, r in ipairs(v.spending) do tt:AddDoubleLine(r.label, "-" .. ns.FormatMoney(r.amount), 1, 1, 1, 0.87, 0.39, 0.31) end
  if #v.income + #v.spending == 0 then tt:AddLine("No gold in or out yet.", 0.6, 0.65, 0.6) end
end
ns.MoneyTooltip = breakdown

function ns.RefreshOverlay()
  if not (panel and panel:IsShown()) then return end
  local C, o, p = ns.C, opts(), period()
  local v = ns.MoneyView(p.since())
  panel.period:SetText(string.upper(p.label))
  panel.net:SetText(signed(v.net))
  ns.Colour(panel.net, v.net >= 0 and C.up or C.down)
  -- beside the net: gold an hour for this sitting, or how far today is towards your target
  local side, share = "", nil
  if p.key == "session" then
    local rate = ns.SessionRate()
    if rate then side = signed(math.floor(rate / 100 + 0.5) * 100) .. " an hour" end
  elseif p.key == "today" then
    local done, _, goal = ns.GoalProgress()
    if done then side, share = math.floor(done * 100 + 0.5) .. "% of " .. ns.FormatMoney(goal), done end
  end
  panel.side:SetText(side)
  if share then
    panel.bar:SetWidth(math.max(1, (W - 20) * share))
    panel.bar:Show(); panel.track:Show()
  else
    panel.bar:Hide(); panel.track:Hide()
  end
  local n = 0
  local function put(label, amount, colour, key, head)
    n = n + 1
    local line = panel.lines[n]
    if not line then return end
    line.key, line.title = key, label
    line.name:SetText(label)
    line.value:SetText(amount)
    ns.Colour(line.name, head and C.brass or C.text)
    ns.Colour(line.value, colour)
    line:Show()
  end
  if not o.compact then
    -- as many headings as fit, the largest first; whatever is left is added up on one line
    local function section(title, rows, total, sign, colour, room)
      if #rows == 0 then return end
      put(title, sign .. ns.FormatMoney(total), colour, nil, true)
      local rest = 0
      for i, r in ipairs(rows) do
        if i < room or (i == room and #rows == room) then put("  " .. r.label, ns.FormatMoney(r.amount), C.text, r.key)
        else rest = rest + r.amount end
      end
      if rest > 0 then put("  Everything else", ns.FormatMoney(rest), C.dim) end
    end
    local half = math.floor((MAX_LINES - 2) / 2)
    local inRoom = math.max(half, MAX_LINES - 2 - math.min(#v.spending, half))
    section("In", v.income, v.inTotal, "+", C.up, math.min(inRoom, MAX_LINES - 2))
    section("Out", v.spending, v.outTotal, "-", C.down, math.max(1, MAX_LINES - n - 1))
    if n == 0 then put("No gold in or out yet", "", C.dim) end
  end
  for i = n + 1, #panel.lines do panel.lines[i]:Hide() end
  panel:SetHeight(44 + math.min(n, #panel.lines) * LINE + (n > 0 and 8 or 0))
end

local function place()
  local o = opts()
  panel:ClearAllPoints()
  if o.x and o.y then
    panel:SetPoint(o.point or "CENTER", UIParent, o.point or "CENTER", o.x, o.y)
  else
    panel:SetPoint("RIGHT", UIParent, "RIGHT", -220, -120)
  end
  panel:SetScale(o.scale)
  panel:SetAlpha(o.alpha)
end

local function build()
  local C = ns.C
  local f = CreateFrame("Frame", "WowfahLedgerOverlay", UIParent)
  f:SetSize(W, 44)
  f:SetFrameStrata("MEDIUM")
  ns.Flat(f, C.bg, C.line)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) if not opts().locked then self:StartMoving() end end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local o = opts()
    local point, _, _, x, y = self:GetPoint()
    if point then o.point, o.x, o.y = point, x, y end
  end)
  f:SetScript("OnMouseUp", function(_, mouse)
    local o = opts()
    if mouse == "RightButton" then
      o.compact = not o.compact
    elseif IsShiftKeyDown and IsShiftKeyDown() then
      if ns.ToggleUI then ns.ToggleUI() end
      return
    else
      o.period = o.period % #PERIODS + 1
    end
    ns.RefreshOverlay()
  end)
  f:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    GameTooltip:AddLine("wowfah gold")
    if opts().compact then breakdown(GameTooltip, period().since()) end
    GameTooltip:AddLine("Click: this sitting, today or 7 days", 0.6, 0.65, 0.6)
    GameTooltip:AddLine("Right-click: fold or unfold", 0.6, 0.65, 0.6)
    GameTooltip:AddLine("Shift-click: open the ledger. Drag to move", 0.6, 0.65, 0.6)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", hideTip)

  f.period = ns.Text(f, "label")
  f.period:SetPoint("TOPLEFT", 10, -8)
  f.net = ns.Text(f, "big")
  f.net:SetPoint("TOPLEFT", 10, -22)
  f.side = ns.Text(f, "small", C.dim)
  f.side:SetPoint("TOPRIGHT", -10, -27)
  f.side:SetJustifyH("RIGHT")
  f.track = f:CreateTexture(nil, "ARTWORK")
  f.track:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
  f.track:SetPoint("TOPLEFT", 10, -42)
  f.track:SetSize(W - 20, 2)
  f.bar = f:CreateTexture(nil, "OVERLAY")
  f.bar:SetColorTexture(C.brass[1], C.brass[2], C.brass[3], 1)
  f.bar:SetPoint("TOPLEFT", 10, -42)
  f.bar:SetSize(1, 2)
  f.track:Hide(); f.bar:Hide()
  local mark = f:CreateTexture(nil, "ARTWORK")
  mark:SetSize(14, 14)
  mark:SetPoint("TOPRIGHT", -9, -8)
  mark:SetTexture(ns.ICON)

  f.lines = {}
  for i = 1, MAX_LINES do
    local line = CreateFrame("Frame", nil, f)
    line:SetSize(W - 16, LINE)
    line:SetPoint("TOPLEFT", 8, -34 - i * LINE)
    line:EnableMouse(true)
    line:SetScript("OnEnter", showChanges)
    line:SetScript("OnLeave", hideTip)
    line.name = ns.Text(line, "small")
    line.name:SetPoint("LEFT", 2, 0)
    line.value = ns.Text(line, "small")
    line.value:SetPoint("RIGHT", -2, 0)
    line.value:SetJustifyH("RIGHT")
    line:Hide()
    f.lines[i] = line
  end
  return f
end

function ns.ShowOverlay(show)
  local o = opts()
  o.shown = show and true or false
  if show and not panel then
    local ok, made = pcall(build)
    if not ok then
      ns.db.debug.lastError = tostring(made)
      ns.Print("could not draw the gold panel. Your gold is still being recorded: /wowfah gold")
      return
    end
    panel = made
    pcall(place)
  end
  if panel then
    if show then panel:Show(); pcall(ns.RefreshOverlay) else panel:Hide() end
  end
  if ns.RefreshUI then pcall(ns.RefreshUI) end
end

function ns.ToggleOverlay()
  ns.ShowOverlay(not opts().shown)
end

-- /wowfah overlay [lock | unlock | reset | scale 0.8 | alpha 0.6 | combat]
function ns.OverlayCommand(arg)
  local o = opts()
  local word, value = (arg or ""):match("^(%a*)%s*([%d%.]*)")
  value = tonumber(value)
  if word == "" then
    ns.ToggleOverlay()
    ns.Print("The gold panel is now " .. (o.shown and "shown. Drag it where you want it; right-click folds it." or "hidden."))
    return
  elseif word == "lock" or word == "unlock" then
    o.locked = word == "lock"
    ns.Print("The gold panel is now " .. (o.locked and "locked in place." or "free to drag."))
  elseif word == "reset" then
    o.x, o.y, o.point, o.scale, o.alpha, o.locked = nil, nil, nil, 1, 1, false
    ns.Print("The gold panel is back where it started.")
  elseif word == "scale" and value then
    o.scale = math.max(0.6, math.min(1.6, value))
  elseif word == "alpha" and value then
    o.alpha = math.max(0.2, math.min(1, value))
  elseif word == "combat" then
    o.combat = not o.combat
    ns.Print("The gold panel now " .. (o.combat and "hides" or "stays") .. " during a fight.")
  else
    ns.Print("/wowfah overlay (show or hide), then lock, unlock, reset, scale 0.6 to 1.6, alpha 0.2 to 1, combat")
    return
  end
  if panel then pcall(place); pcall(ns.RefreshOverlay) end
end

-- for a key binding (Bindings.xml)
function WowfahLedger_ToggleOverlay() if ns.db then ns.ToggleOverlay() end end
function WowfahLedger_Toggle() if ns.ToggleUI then ns.ToggleUI() end end
BINDING_HEADER_WOWFAH = "wowfah Ledger"
BINDING_NAME_WOWFAH_OVERLAY = "Show or hide the gold panel"
BINDING_NAME_WOWFAH_LEDGER = "Open the ledger"

ns.On("PLAYER_REGEN_DISABLED", function() if panel and opts().combat then panel:Hide() end end)
ns.On("PLAYER_REGEN_ENABLED", function() if panel and opts().shown then panel:Show(); pcall(ns.RefreshOverlay) end end)

ns.On("PLAYER_LOGIN", function()
  local o = opts()
  if o.shown == nil then o.shown = true end      -- on for a new install: it is the first thing the addon has to show
  if o.shown then ns.ShowOverlay(true) end
end)

ns._overlay = { periods = PERIODS, panel = function() return panel end }
