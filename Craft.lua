-- Crafting profit from the synced price list: what the result sells for after the cut, minus the materials at market
-- price. Shown on the profession window for the recipe you are looking at, and as a short list with /wowfah crafts.
-- Read only: the addon never crafts, buys or posts anything.

local _, ns = ...

-- recipe: { out = item id, qty = how many one craft makes, reagents = { { id, qty }, ... } }
-- -> { revenue, cost, profit, missing (materials with no price) } or nil when the result has no price
function ns.CraftProfit(recipe)
  if type(recipe) ~= "table" or not recipe.out then return nil end
  local price = ns.SitePrice(recipe.out)
  if not price then return nil end
  local cost, missing = 0, 0
  for _, r in ipairs(recipe.reagents or {}) do
    local p = ns.SitePrice(r.id)
    if p then cost = cost + p * (r.qty or 1) else missing = missing + 1 end
  end
  local revenue = price * (recipe.qty or 1) * ns.Keep()
  return { revenue = revenue, cost = cost, profit = revenue - cost, missing = missing }
end

-- one recipe from the game, in the shape above (or nil)
function ns.ReadRecipe(recipeID)
  local T = C_TradeSkillUI
  if not (T and T.GetRecipeSchematic and recipeID) then return nil end
  local s = ns.Try(T.GetRecipeSchematic, recipeID, false)
  if type(s) ~= "table" or type(s.outputItemID) ~= "number" or s.outputItemID <= 0 then return nil end
  local lo, hi = tonumber(s.quantityMin) or 1, tonumber(s.quantityMax) or tonumber(s.quantityMin) or 1
  local recipe = { id = recipeID, name = s.name, out = s.outputItemID, qty = math.max(1, (lo + hi) / 2), reagents = {} }
  for _, slot in ipairs(type(s.reagentSlotSchematics) == "table" and s.reagentSlotSchematics or {}) do
    -- only the materials every craft needs: optional and finishing slots are left out
    local basic = slot.reagentType == nil or slot.reagentType == 1
    local first = type(slot.reagents) == "table" and slot.reagents[1]
    if basic and slot.required ~= false and type(first) == "table" and first.itemID and (slot.quantityRequired or 0) > 0 then
      recipe.reagents[#recipe.reagents + 1] = { id = first.itemID, qty = slot.quantityRequired }
    end
  end
  return recipe
end

-- the recipes you know in the open profession, most profitable first: { name, profit, cost, revenue, sold }
function ns.Crafts(limit)
  local out = {}
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs) then return out end
  for _, id in ipairs(ns.Try(T.GetAllRecipeIDs) or {}) do
    local info = T.GetRecipeInfo and ns.Try(T.GetRecipeInfo, id)
    if type(info) ~= "table" or info.learned ~= false then
      local recipe = ns.ReadRecipe(id)
      local p = recipe and #recipe.reagents > 0 and ns.CraftProfit(recipe)
      if p and p.missing == 0 and p.profit > 0 then
        local _, _, _, sold = ns.SitePrice(recipe.out)
        out[#out + 1] = { name = recipe.name or (type(info) == "table" and info.name) or ("recipe " .. id),
          profit = p.profit, cost = p.cost, revenue = p.revenue, sold = sold or 0 }
      end
    end
  end
  table.sort(out, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return a.name < b.name end)
  for i = #out, (limit or 8) + 1, -1 do out[i] = nil end
  return out
end

-- every recipe you know in the open profession, the ones that pay and sell first. Losses and recipes with a material
-- that has no price are listed too, so the list is the whole profession.
-- { name, out, qty, profit, cost, revenue, sold, missing, reagents = { { id, qty, price } } }
function ns.CraftList()
  local out = {}
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs) then return out end
  for _, id in ipairs(ns.Try(T.GetAllRecipeIDs) or {}) do
    local info = T.GetRecipeInfo and ns.Try(T.GetRecipeInfo, id)
    if type(info) ~= "table" or info.learned ~= false then
      local recipe = ns.ReadRecipe(id)
      local p = recipe and #recipe.reagents > 0 and ns.CraftProfit(recipe)
      if p then
        local _, _, _, sold = ns.SitePrice(recipe.out)
        local mats = {}
        for _, r in ipairs(recipe.reagents) do mats[#mats + 1] = { id = r.id, qty = r.qty, price = ns.SitePrice(r.id) } end
        out[#out + 1] = { name = recipe.name or (type(info) == "table" and info.name) or ("recipe " .. id), out = recipe.out, qty = recipe.qty,
          profit = p.profit, cost = p.cost, revenue = p.revenue, sold = sold or 0, missing = p.missing, reagents = mats }
      end
    end
  end
  -- what pays and sells first: profit weighed by how many sell a day, up to twenty
  local function score(c) return c.missing > 0 and -1e12 or c.profit * math.min(math.max(c.sold, 0.2), 20) end
  table.sort(out, function(a, b)
    local x, y = score(a), score(b)
    if x ~= y then return x > y end
    return a.name < b.name
  end)
  return out
end

-- the recipe that makes an item, among those of the profession last opened: { cost, qty, missing } or nil
local made = {}
function ns.CraftFor(itemID)
  return made[itemID]
end

local function noteRecipes()
  for _, c in ipairs(ns.CraftList()) do made[c.out] = { cost = c.cost, qty = c.qty, missing = c.missing } end
end
ns.On("TRADE_SKILL_SHOW", function() pcall(noteRecipes) end)
ns.On("TRADE_SKILL_LIST_UPDATE", function() pcall(noteRecipes); if ns.RefreshUI then pcall(ns.RefreshUI) end end)

ns.views = ns.views or {}
table.insert(ns.views, { tab = "Crafts", prices = true, heads = { "SELLS", "", "RECIPE", "PROFIT EACH CRAFT" },
  empty = "Open a profession window to list its recipes here with what each costs and makes.",
  rows = function() return ns.CraftList() end,
  line = function(c)
    local sells = c.sold >= 1 and (math.floor(c.sold + 0.5) .. " a day") or "rarely"
    if c.missing > 0 then
      return sells, "", c.name .. "   a material has no price", "", ns.C.dim, ns.C.dim
    end
    return sells, "", c.name .. "   materials " .. ns.Coins(c.cost) .. ", sells for " .. ns.Coins(c.revenue),
      (c.profit >= 0 and "" or "-") .. ns.Coins(math.abs(c.profit)), ns.C.dim, c.profit >= 0 and ns.C.up or ns.C.down
  end,
  tip = function(c, tt)
    tt:AddLine(c.name)
    for _, r in ipairs(c.reagents) do
      tt:AddDoubleLine(r.qty .. " x " .. (ns.ItemName and ns.ItemName(r.id) or r.id), r.price and ns.Coins(r.price * r.qty) or "no price", 1, 1, 1, 1, 1, 1)
    end
    tt:AddDoubleLine("Materials", ns.Coins(c.cost), 0.83, 0.64, 0.30, 1, 1, 1)
    tt:AddDoubleLine("Sells for, after the cut", ns.Coins(c.revenue), 0.83, 0.64, 0.30, 1, 1, 1)
    tt:AddLine("Click for the item's prices", 0.6, 0.65, 0.6)
    tt:AddLine("Shift-click to add its materials to your shopping list", 0.6, 0.65, 0.6)
  end,
  click = function(c)
    if IsShiftKeyDown and IsShiftKeyDown() and ns.CraftToList then ns.Print(ns.CraftToList(c, 1))
    elseif ns.LookupSelect then ns.LookupSelect(c.out); ns.ShowTab("Prices") end
  end,
})

-- put the materials for `times` crafts of a recipe on the shopping list in view. -> a line saying what was done
function ns.CraftToList(c, times)
  if not (ns.ListAdd and type(c) == "table" and type(c.reagents) == "table") then return "That recipe has no materials listed." end
  local n = 0
  for _, r in ipairs(c.reagents) do
    if r.id and ns.ListAdd("", (r.qty or 1) * (times or 1), r.id) then n = n + 1 end
  end
  local lists, at = ns.Lists()
  return string.format("Added %d material%s for %s to the list %s.", n, n == 1 and "" or "s", tostring(c.name), lists[at].name)
end

function ns.PrintCrafts()
  if type(WowfahPrices) ~= "table" then
    ns.Print("No market prices yet. They come from the wowfah Sync app: wowfah.com/sync")
    return
  end
  local list = ns.Crafts(8)
  if #list == 0 then
    ns.Print("No profitable crafts found. Open a profession window first; recipes with a material that has no price are left out.")
    return
  end
  ns.Print("Most profitable crafts in this profession, at market prices after the cut:")
  for _, c in ipairs(list) do
    ns.Print(string.format("  %s: %s profit each craft (materials %s), about %d sold a day", c.name, ns.Coins(c.profit), ns.Coins(c.cost), c.sold))
  end
end

-- the line under a recipe on the profession window
function ns.RecipeLine(recipeID)
  local recipe = ns.ReadRecipe(recipeID)
  local p = recipe and ns.CraftProfit(recipe)
  if not p then return "" end
  local text = "Materials " .. ns.Coins(p.cost) .. "  |cff7d8a80/|r  sells for " .. ns.Coins(p.revenue) .. " after the cut  |cff7d8a80/|r  "
    .. (p.profit >= 0 and "|cff58c383profit " or "|cffe06a5closs ") .. ns.Coins(math.abs(p.profit)) .. "|r"
  if p.missing > 0 then text = text .. string.format("  (%d material%s without a price)", p.missing, p.missing == 1 and "" or "s") end
  return text
end

local label, hookedForm
local function show(form, info)
  if not label then
    label = form:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 28, 8)
    label:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", -28, 8)
    label:SetJustifyH("LEFT")
  end
  local id = type(info) == "table" and info.recipeID
  label:SetText(ns.db and ns.db.tips and id and ns.RecipeLine(id) or "")
end

ns.On("TRADE_SKILL_SHOW", function()
  local page = type(ProfessionsFrame) == "table" and ProfessionsFrame.CraftingPage
  local form = type(page) == "table" and page.SchematicForm
  if type(form) == "table" and type(form.Init) == "function" and hookedForm ~= form then
    hookedForm = form
    hooksecurefunc(form, "Init", function(self, info) pcall(show, self, info) end)
  end
end)
