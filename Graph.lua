-- A small line chart, drawn with the game's own line objects in the addon's colours. Used for an item's price over
-- time: the fourteen days the Sync app brings for your own items, or the prices this addon has seen for it.

local _, ns = ...

-- what there is to draw for an item -> values (oldest first), a label for them, or nil when there are under two points
function ns.GraphSeries(id)
  local days = ns.PriceHistory and ns.PriceHistory(id)
  if days then
    local out = {}
    for _, v in ipairs(days) do if type(v) == "number" and v > 0 then out[#out + 1] = v end end
    if #out >= 2 then return out, #out .. " days, market" end
  end
  local seen = ns.Memory and ns.Memory(id) or {}
  if #seen >= 2 then
    local out = {}
    for _, p in ipairs(seen) do out[#out + 1] = p.p end
    local span = math.max(1, math.floor((seen[#seen].t - seen[1].t) / 86400 + 0.5))
    return out, span .. (span == 1 and " day" or " days") .. ", lowest seen"         -- short: it shares a line with the high
  end
  return nil
end

-- where each value goes in a box w by h: -> { { x, y } }, lowest value, highest value
function ns.GraphXY(values, w, h, pad)
  pad = pad or 3
  local lo, hi
  for _, v in ipairs(values) do lo, hi = math.min(lo or v, v), math.max(hi or v, v) end
  if not lo then return {}, nil, nil end
  local span = hi - lo
  local out = {}
  for i, v in ipairs(values) do
    local x = pad + (#values == 1 and 0 or (i - 1) / (#values - 1)) * (w - 2 * pad)
    local y = span == 0 and h / 2 or pad + (v - lo) / span * (h - 2 * pad)
    out[i] = { x, y }
  end
  return out, lo, hi
end

function ns.Graph(parent, w, h)
  local C = ns.C
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, h)
  ns.Flat(f, C.panel, C.line)
  f.w, f.h, f.lines = w, h, {}
  f.low = ns.Text(f, "small", C.dim)
  f.low:SetPoint("BOTTOMLEFT", 4, 3)
  f.high = ns.Text(f, "small", C.dim)
  f.high:SetPoint("TOPLEFT", 4, -3)
  f.label = ns.Text(f, "small", C.dim)
  f.label:SetPoint("TOPRIGHT", -4, -3)
  f.none = ns.Text(f, "small", C.dim)
  f.none:SetPoint("CENTER")
  f.none:SetWidth(w - 20)
  f.none:SetWordWrap(true)
  f.none:SetJustifyH("CENTER")
  f.none:SetText("No price history yet. It builds each time you look at this item.")

  local function line(i)
    local l = f.lines[i]
    if not l and f.CreateLine then
      l = f:CreateLine(nil, "ARTWORK")
      f.lines[i] = l
    end
    return l
  end

  -- values oldest first; level: a price to mark across the chart (the market price), or nil
  function f:Set(values, label, level)
    for _, l in ipairs(self.lines) do if l.Hide then l:Hide() end end
    self.points = nil
    if not values or #values < 2 then
      self.low:SetText(""); self.high:SetText(""); self.label:SetText(""); self.none:Show()
      return
    end
    self.none:Hide()
    local all = { unpack(values) }
    if level and level > 0 then all[#all + 1] = level end
    local _, lo, hi = ns.GraphXY(all, self.w, self.h, 14)
    local span = hi - lo
    local function y(v) return span == 0 and self.h / 2 or 14 + (v - lo) / span * (self.h - 28) end
    local pts = {}
    for i, v in ipairs(values) do pts[i] = { 6 + (i - 1) / (#values - 1) * (self.w - 12), y(v) } end
    self.points = pts
    local up = values[#values] >= values[1]
    local colour = up and C.up or C.down
    local n = 0
    for i = 1, #pts - 1 do
      n = n + 1
      local l = line(n)
      if l and l.SetStartPoint then
        l:SetStartPoint("BOTTOMLEFT", self, pts[i][1], pts[i][2])
        l:SetEndPoint("BOTTOMLEFT", self, pts[i + 1][1], pts[i + 1][2])
        l:SetThickness(1.6)
        l:SetColorTexture(colour[1], colour[2], colour[3], 1)
        l:Show()
      end
    end
    if level and level > 0 then
      n = n + 1
      local l = line(n)
      if l and l.SetStartPoint then
        l:SetStartPoint("BOTTOMLEFT", self, 6, y(level))
        l:SetEndPoint("BOTTOMLEFT", self, self.w - 6, y(level))
        l:SetThickness(1)
        l:SetColorTexture(C.brass[1], C.brass[2], C.brass[3], 0.55)
        l:Show()
      end
    end
    local vlo, vhi
    for _, v in ipairs(values) do vlo, vhi = math.min(vlo or v, v), math.max(vhi or v, v) end
    self.low:SetText("low " .. ns.Coins(vlo))
    self.high:SetText("high " .. ns.Coins(vhi))
    self.label:SetText(label or "")
  end
  return f
end
