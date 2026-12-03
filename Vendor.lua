-- Things bought on the auction house and then sold to a vendor. Without this the ledger only knew an item had left
-- when it sold on the auction house, so a vendor flip stayed under "Holding" for good and never showed its profit.
-- Only items the ledger says you bought and still hold are watched: nothing else in your bags is counted or recorded.

local _, ns = ...

local open          -- { held = { [id] = { qty, name } }, have = { [id] = count in the bags } } while a vendor window is up

-- what the ledger says is bought and not yet sold, on any character (things get mailed to the one who vendors them)
local function held()
  local map, any = {}, false
  for _, h in ipairs(ns.Holding(false)) do
    if h.id and h.id > 0 then map[h.id] = { qty = h.qty, name = h.name }; any = true end
  end
  return map, any
end

-- how many of each of those are in this character's bags
function ns.BagCounts(ids)
  local have = {}
  for _, it in ipairs(ns.BagItems(true)) do
    if ids[it.id] then have[it.id] = (have[it.id] or 0) + it.qty end
  end
  return have
end

-- Write down that `qty` of an item you were holding went to a vendor. Never more than the ledger says you hold.
-- -> the quantity recorded, the gold it made (0 when the game does not know a vendor price)
function ns.RecordVendor(id, qty, when)
  local map = held()
  local h = map[id]
  qty = math.floor(math.min(tonumber(qty) or 0, h and h.qty or 0))
  if qty < 1 then return 0, 0 end
  local gross = qty * (ns.VendorPrice(id) or 0)
  ns.AddEvent("vendor", id, h.name, qty, gross, 0, 0, gross, 0, when)
  return qty, gross
end

ns.On("MERCHANT_SHOW", function()
  local map, any = held()
  open = any and { held = map, have = ns.BagCounts(map) } or nil
end)

-- Counted when the window closes, so selling something and buying it back comes to nothing.
ns.On("MERCHANT_CLOSED", function()
  local was = open
  open = nil
  if not was then return end
  local now = ns.BagCounts(was.held)
  for id in pairs(was.held) do
    local gone = (was.have[id] or 0) - (now[id] or 0)
    if gone > 0 then ns.RecordVendor(id, gone) end
  end
end)

-- For the Holding list: how many of a row are not in this character's bags (they may be in the bank, the mail or on
-- another character, so marking them sold is the player's call and takes a deliberate click).
function ns.HoldingMissing(h)
  if not (h and h.id and h.id > 0) then return 0 end
  local have = ns.BagCounts({ [h.id] = true })[h.id] or 0
  return math.max(0, h.qty - have)
end

ns._vendor = { open = function() return open end }
