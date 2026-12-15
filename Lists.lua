-- Shopping lists: named lists of things to buy and how many. Pricing a list is one request to the game; each line
-- then shows what you already hold (bags and the bank as last seen), what you still need, the lowest listing, whether
-- that is cheap or dear against the market price, and what the rest would cost. Lists stay on this computer.

local _, ns = ...

local MAX_LISTS, MAX_LINES = 6, 60
local priced = {}           -- item id -> { low, qty, at } from the last pricing

function ns.Lists()
  local db = ns.db
  if type(db.lists) ~= "table" then
    db.lists = {}
    if type(db.shop) == "table" and #db.shop > 0 then          -- the single list of 0.16 becomes the first list
      db.lists[1] = { name = "Shopping list", items = db.shop }
    end
    db.shop = nil
  end
  if #db.lists == 0 then db.lists[1] = { name = "Shopping list", items = {} } end
  db.listAt = math.max(1, math.min(tonumber(db.listAt) or 1, #db.lists))
  return db.lists, db.listAt
end

function ns.ListNew(name)
  local lists = ns.Lists()
  if #lists >= MAX_LISTS then return nil, "That is the most lists there can be (" .. MAX_LISTS .. ")." end
  name = tostring(name or ""):gsub("[%c|]", ""):gsub("^%s+", ""):gsub("%s+$", ""):sub(1, 30)
  if name == "" then name = "List " .. (#lists + 1) end
  lists[#lists + 1] = { name = name, items = {} }
  ns.db.listAt = #lists
  return lists[#lists]
end

function ns.ListDelete(index)
  local lists = ns.Lists()
  if lists[index] then table.remove(lists, index) end
  ns.Lists()
end

function ns.ListPick(index)
  local lists = ns.Lists()
  if lists[index] then ns.db.listAt = index end
end

-- add by name, by link or by item number, to the list in view. -> the line, or nil and why
function ns.ListAdd(text, qty, id)
  local lists, at = ns.Lists()
  local items = lists[at].items
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  id = id or tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%d+$"))
  -- a whole item number and nothing else: "inf", "nan", "1e999" and the like are names to look up, not numbers
  if id and not (id == math.floor(id) and id >= 1 and id < 2147483648) then id = nil end
  local name
  if not id then
    if #text < 2 then return nil, "Type at least two letters of a name." end
    local hit = ns.FindItems and ns.FindItems(text, 1)[1]
    if not hit then return nil, "No item called that is known yet. Shift-click the item or a link into the box instead." end
    id, name = hit.id, hit.name
  end
  qty = math.max(1, math.floor(tonumber(qty) or 1))
  for _, e in ipairs(items) do
    if e.id == id then e.qty = e.qty + qty; return e end
  end
  if #items >= MAX_LINES then return nil, "The list is full (" .. MAX_LINES .. " lines)." end
  local e = { id = id, qty = qty, name = name or (ns.ItemName and ns.ItemName(id)) or ("item " .. id) }
  items[#items + 1] = e
  return e
end

function ns.ListRemove(index)
  local lists, at = ns.Lists()
  if lists[at].items[index] then table.remove(lists[at].items, index) end
end

function ns.ListSetQty(index, qty)
  local lists, at = ns.Lists()
  local e = lists[at].items[index]
  if e then e.qty = math.max(1, math.floor(tonumber(qty) or 1)) end
end

-- how many of an item you hold: in your bags now, and in the bank as it was last seen. -> total, bags, bank
function ns.Held(id)
  local _, _, inBags = ns.FindInBags(id)
  inBags = inBags or 0
  local inBank = 0
  for _, it in ipairs(ns.BankItems and ns.BankItems() or {}) do
    if it.id == id then inBank = inBank + it.qty end
  end
  return inBags + inBank, inBags, inBank
end

-- "cheap", "usual" or "dear" against the market price, and by how much (percent, negative is under)
function ns.PriceMark(lowest, market)
  if not (lowest and market and market > 0) then return nil end
  local pct = math.floor((lowest / market - 1) * 100 + 0.5)
  return (lowest <= market * 0.9 and "cheap") or (lowest >= market * 1.15 and "dear") or "usual", pct
end

-- the list in view as it reads now
-- -> rows { id, name, want, have, need, low, listed, mark, pct, cost, short }, total cost of what is needed, lines short of stock, lines priced
function ns.ListView()
  local lists, at = ns.Lists()
  local rows, total, short, known = {}, 0, 0, 0
  for i, e in ipairs(lists[at].items) do
    local have = ns.Held(e.id)
    -- bought through the list but still in the mail: counted until it shows up in the bags or bank
    if e.pending and have >= (e.haveAt or 0) + e.pending then e.pending, e.haveAt = nil, nil end
    local r = { index = i, id = e.id, name = e.name, want = e.qty, have = have, mail = e.pending or 0,
      need = math.max(0, e.qty - have - (e.pending or 0)), market = (ns.SitePrice(e.id)) }
    local p = priced[e.id]
    if p then
      known = known + 1
      r.priced = true
      r.low, r.listed = p.low, p.qty
      r.mark, r.pct = ns.PriceMark(p.low, r.market)
      if r.need > 0 then
        if p.low then r.cost = r.need * p.low; total = total + r.cost end
        if (p.qty or 0) < r.need then r.short = true; short = short + 1 end
      end
    end
    rows[#rows + 1] = r
  end
  return rows, total, short, known
end

-- price every line with one request. done(true) when prices arrived, done(false) if the game did not answer.
function ns.ListPrice(done)
  local lists, at = ns.Lists()
  local ids = {}
  for _, e in ipairs(lists[at].items) do ids[#ids + 1] = e.id end
  if #ids == 0 then return false end
  return ns.PriceMany(ids, function(found)
    if found then
      for _, id in ipairs(ids) do
        local f = found[id]
        priced[id] = f and { low = f.low, qty = f.qty, at = time() } or { low = nil, qty = 0, at = time() }
      end
    end
    if done then pcall(done, found ~= nil) end
  end)
end
ns._priced = function() return priced end

-- note a purchase made for the list in view, so the line stops asking for what is on its way by mail
function ns.ListBought(id, qty)
  local lists, at = ns.Lists()
  for _, e in ipairs(lists[at].items) do
    if e.id == id then
      e.haveAt = e.haveAt or (ns.Held(id))
      e.pending = (e.pending or 0) + qty
      return e
    end
  end
end

-- the first line that still needs buying and has something listed: -> row, or nil when the list is done
function ns.ListNext()
  for _, r in ipairs((ns.ListView())) do
    if r.need > 0 and (not r.priced or (r.listed or 0) > 0) then return r end
  end
  return nil
end

-- may the list in view be priced again by itself? Every half minute, and not while a line is being typed or the
-- game is in the middle of another look-up
function ns.ListMayPrice(age, typing)
  if typing or (age or 0) < 30 then return false end
  local queued, busy = ns._looks()
  return queued == 0 and not busy
end

-- ---- the page ----
local MARK = { cheap = "cheap", usual = "usual price", dear = "dear" }

function ns.BuildLists(page, overlay, ROWS)
  local C = ns.C
  local f = overlay(page)
  f.title:SetText("SHOPPING LISTS")
  f.note:SetText("")
  -- the lists themselves, as buttons along the top
  f.tabs = {}
  for i = 1, MAX_LISTS do
    local b = ns.Button(f, "", 114, function() ns.ListPick(i); f.sure = nil; pcall(f.paint); pcall(f.Open) end)
    b:SetHeight(18)
    b:SetPoint("TOPLEFT", 8 + (i - 1) * 118, -25)          -- their own row, under the heading
    b:SetScript("OnEnter", function() end)
    b:SetScript("OnLeave", function() end)
    f.tabs[i] = b
  end
  function f.paint()
    local lists, at = ns.Lists()
    for i, b in ipairs(f.tabs) do
      if lists[i] then
        b.label:SetText(lists[i].name)
        ns.SetBorder(b, i == at and C.brass or C.line)
        ns.Colour(b.label, i == at and C.brass or C.text)
        b:Show()
      else
        b:Hide()
      end
    end
    local rows, total, short, known = ns.ListView()
    f.offset = math.max(0, math.min(tonumber(f.offset) or 0, #rows - ROWS))
    for i = 1, ROWS do
      local row, r = f.rows[i], rows[f.offset + i]
      if r then
        local icon = ns.RowIcon and ns.RowIcon(r)
        if icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
        row.name:SetText(r.name .. "  x" .. r.want)
        if r.id then ns.PaintName(row.name, r.id) end
        local held = {}
        if r.have > 0 then held[#held + 1] = "have " .. r.have end
        if r.mail > 0 then held[#held + 1] = r.mail .. " in the mail" end
        held[#held + 1] = r.need == 0 and "nothing more to buy" or ("need " .. r.need)
        local parts = { table.concat(held, ", ") }
        if r.priced then
          parts[#parts + 1] = r.low and ("lowest " .. ns.Coins(r.low)) or "none listed"
          if r.mark then parts[#parts + 1] = MARK[r.mark] .. (r.pct and r.pct ~= 0 and string.format(" (%+d%%)", r.pct) or "") end
          if r.short and r.low then parts[#parts + 1] = "only " .. r.listed .. " listed" end
        elseif r.market then
          parts[#parts + 1] = "market " .. ns.Coins(r.market)
        end
        row.mid:SetText(table.concat(parts, "   "))
        ns.Colour(row.mid, r.need == 0 and C.up or (r.mark == "cheap" and C.up or (r.mark == "dear" and C.down or C.dim)))
        row.right:SetText(r.cost and ns.Coins(r.cost) or "")
        row.act.label:SetText("Remove")
        row.act:SetScript("OnClick", function() ns.ListRemove(r.index); pcall(f.paint) end)
        row:SetScript("OnClick", function() if page.ShowBuy then page.ShowBuy(r.id, r.name, r.need > 0 and r.need or nil, true) end end)
        row.act:Show(); row:Show()
      else
        row:Hide()
      end
    end
    if #rows == 0 then f.total:SetText("This list is empty. Add things by name, or shift-click an item into the box.")
    elseif known == 0 then f.total:SetText("Press Price list to see what it costs today.")
    else f.total:SetText("What you still need costs " .. ns.Coins(total) .. " at the lowest listings" .. (short > 0 and (". " .. short .. " line" .. (short == 1 and " is" or "s are") .. " short of stock") or "")
      .. (f.pricedAt and (". Priced " .. ns.AgoShort(f.pricedAt)) or "")) end
  end
  f.total = ns.Text(f, "small")
  f.total:SetPoint("BOTTOMLEFT", 10, 28)

  -- adding a line
  f.name = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  f.name:SetSize(170, 20)
  f.name:SetPoint("BOTTOMLEFT", 14, 5)
  f.name:SetAutoFocus(false)
  f.count = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  f.count:SetSize(40, 20)
  f.count:SetPoint("LEFT", f.name, "RIGHT", 10, 0)
  f.count:SetAutoFocus(false)
  if f.count.SetNumeric then f.count:SetNumeric(true) end
  local function add()
    local e, why = ns.ListAdd(f.name:GetText(), tonumber(f.count:GetText()) or 1)
    f.status:SetText(e and ("Added " .. e.name .. ".") or (why or ""))
    if e then f.name:SetText(""); f.count:SetText("") end
    pcall(f.paint)
  end
  for _, e in ipairs({ f.name, f.count }) do
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) add(); self:ClearFocus() end)
  end
  local addButton = ns.Button(f, "Add", 46, add)
  addButton:SetPoint("LEFT", f.count, "RIGHT", 6, 0)
  f.status:ClearAllPoints()
  f.status:SetPoint("LEFT", addButton, "RIGHT", 10, 0)
  f.status:SetWidth(250)
  f.status:SetWordWrap(false)
  -- opening the page, or a list, prices it once if it has not been priced in the last few minutes
  function f.Open()
    local lists, at = ns.Lists()
    local stale = false
    for _, e in ipairs(lists[at].items) do if not ns.LiveKnown(e.id) then stale = true end end
    if stale then
      ns.ListPrice(function(ok) if ok then f.pricedAt = time(); f.status:SetText("") end; pcall(f.paint) end)
    end
  end
  -- while the page is on screen the list in view is priced again twice a minute: one request, and never while typing
  local clock, since, age = CreateFrame("Frame", nil, f), 0, 0
  clock:SetScript("OnUpdate", function(_, elapsed)
    since = since + (tonumber(elapsed) or 0)
    if since < 1 then return end
    age, since = age + since, 0
    if f.pricedAt then pcall(f.paint) end
    if not ns.ListMayPrice(age, (f.name.HasFocus and f.name:HasFocus() == true) or (f.count.HasFocus and f.count:HasFocus() == true)) then return end
    age = 0
    ns.ListPrice(function(ok) if ok then f.pricedAt = time() end; pcall(f.paint) end)
  end)
  local newList = ns.Button(f, "New list", 70, function()
    local made, why = ns.ListNew(f.name:GetText())
    f.status:SetText(made and ("Made the list " .. made.name .. ". Type a name first to call it something else.") or why)
    if made then f.name:SetText("") end
    pcall(f.paint)
  end)
  newList:SetHeight(18)
  newList:SetPoint("TOPRIGHT", -96, -4)
  local drop = ns.Button(f, "Delete list", 80, function()
    local lists, at = ns.Lists()
    if #lists[at].items > 0 and f.sure ~= at then f.sure = at; f.status:SetText("Press Delete list again to delete " .. lists[at].name .. " and its lines."); return end
    f.sure = nil
    ns.ListDelete(at)
    f.status:SetText("")
    pcall(f.paint)
  end)
  drop:SetHeight(18)
  drop:SetPoint("TOPRIGHT", -8, -4)
  f.next = ns.Button(f, "Buy next", 100, function()
    local r = ns.ListNext()
    if not r then f.status:SetText("Nothing left to buy on this list."); return end
    if page.ShowBuy then page.ShowBuy(r.id, r.name, r.need, true) end
  end, true)
  f.next:SetPoint("BOTTOMRIGHT", -8, 6)
  f.price = ns.Button(f, "Price list", 100, function()
    f.status:SetText("Asking the game")
    local sent = ns.ListPrice(function(ok)
      if ok then f.pricedAt = time() end
      f.status:SetText(ok and "" or "The game did not answer. Try again in a moment.")
      pcall(f.paint)
    end)
    if not sent then f.status:SetText("Nothing to price.") end
  end)
  f.price:SetPoint("RIGHT", f.next, "LEFT", -8, 0)
  return f
end
