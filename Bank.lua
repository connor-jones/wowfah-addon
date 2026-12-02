-- What is in the bank. The game lets an addon read a bank only while its window is open, so this remembers what it
-- saw: the tradeable things in this character's bank and in the account bank, and when. Nothing here is uploaded and
-- nothing is moved for the player; the Bags view lists it so you can see what is worth fetching to sell.

local _, ns = ...

local open = false

-- the bags that make up one bank: its purchased tabs where the game has them, else the old bank and its bag slots
local function bagsOf(account)
  local out = {}
  local kind = Enum and Enum.BankType and (account and Enum.BankType.Account or Enum.BankType.Character)
  if C_Bank and C_Bank.FetchPurchasedBankTabData and kind ~= nil then
    local data = ns.Try(C_Bank.FetchPurchasedBankTabData, kind)
    for _, tab in ipairs(type(data) == "table" and data or {}) do
      if type(tab) == "table" and tab.ID then out[#out + 1] = tab.ID end
    end
  end
  if #out == 0 and not account and Enum and Enum.BagIndex and Enum.BagIndex.Bank then
    out[1] = Enum.BagIndex.Bank
    for i = 1, 7 do
      local id = Enum.BagIndex["BankBag_" .. i]
      if id then out[#out + 1] = id end
    end
  end
  return out
end

-- -> { at, free = { [item id] = how many can be traded }, junk = { [item id] = how many are grey } }, or nil if nothing could be read
local function read(account)
  if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then return nil end
  local bags = bagsOf(account)
  if #bags == 0 then return nil end
  local seen = { at = time(), free = {}, junk = {} }
  local slots = 0
  for _, bag in ipairs(bags) do
    local n = ns.Try(C_Container.GetContainerNumSlots, bag) or 0
    slots = slots + n
    for slot = 1, n do
      local info = ns.Try(C_Container.GetContainerItemInfo, bag, slot)
      if type(info) == "table" and info.itemID then
        local qty = tonumber(info.stackCount) or 1
        if info.quality == 0 then seen.junk[info.itemID] = (seen.junk[info.itemID] or 0) + qty
        elseif not info.isBound then seen.free[info.itemID] = (seen.free[info.itemID] or 0) + qty end
      end
    end
  end
  return slots > 0 and seen or nil
end

function ns.ScanBank()
  if not ns.db then return end
  ns.db.bank = ns.db.bank or { chars = {} }
  ns.db.bank.chars = ns.db.bank.chars or {}
  local mine, shared = read(false), read(true)
  if mine then ns.db.bank.chars[ns.charKey or ns.CharKey()] = mine end
  if shared then ns.db.bank.account = shared end
  if ns.RefreshUI then pcall(ns.RefreshUI) end
  if ns.RefreshPostPanel then pcall(ns.RefreshPostPanel) end
end

-- the remembered contents as a list like ns.BagItems gives, each marked with where it is
-- -> list, when this character's bank was last seen (or nil), when the account bank was (or nil)
function ns.BankItems()
  local list = {}
  local bank = ns.db and ns.db.bank
  if type(bank) ~= "table" then return list end
  local mine = bank.chars and bank.chars[ns.charKey or ns.CharKey()]
  for _, src in ipairs({ { mine, "bank" }, { bank.account, "account bank" } }) do
    local seen, place = src[1], src[2]
    if type(seen) == "table" then
      for id, qty in pairs(seen.free or {}) do list[#list + 1] = { id = id, qty = qty, quality = 1, bound = false, place = place } end
      for id, qty in pairs(seen.junk or {}) do list[#list + 1] = { id = id, qty = qty, quality = 0, bound = false, place = place } end
    end
  end
  return list, mine and mine.at, bank.account and bank.account.at
end

-- one line for the posting list: what in the bank would be worth auctioning
function ns.BankLine()
  local items = ns.BankItems()
  if #items == 0 or not ns.BagPlan then return "" end
  local plan = ns.BagPlan(items)
  if plan.nAuction == 0 then return "" end
  return string.format("%d more thing%s in your bank would leave %s", plan.nAuction, plan.nAuction == 1 and "" or "s", ns.Coins(plan.auction))
end

local function opened() open = true; pcall(ns.ScanBank) end
local function closed() open = false end
ns.On("BANKFRAME_OPENED", opened)
ns.On("BANKFRAME_CLOSED", closed)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(id)
  local t = Enum and Enum.PlayerInteractionType
  if t and (id == t.Banker or (t.AccountBanker and id == t.AccountBanker)) then opened() end
end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(id)
  local t = Enum and Enum.PlayerInteractionType
  if t and (id == t.Banker or (t.AccountBanker and id == t.AccountBanker)) then closed() end
end)
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "BANK_TABS_CHANGED" }) do
  ns.On(event, function() if open then pcall(ns.ScanBank) end end)
end
ns._bankOpen = function(v) open = v end
