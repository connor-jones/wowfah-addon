-- wowfah Ledger: records where your gold comes from and goes, and your auction house sales, purchases, expired
-- and cancelled auctions.
-- Nothing leaves your computer unless you upload the saved file or paste an export code at wowfah.com.
-- Other players' names are never stored.

local ADDON, ns = ...
ns.VERSION = "1.4.0"
ns.SEP = "|"

local MAX_SIGHTINGS, MAX_OWNED, MAX_POSTINGS, MAX_SEEN, MAX_EVENTS, MAX_GOLD = 4000, 400, 300, 400, 20000, 600

-- ---------------------------------------------------------------------------------------------
-- small helpers
-- ---------------------------------------------------------------------------------------------
function ns.Print(msg)
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cffd4a44cwowfah|r " .. tostring(msg))
  end
end

-- pcall wrapper: a missing or changed game function must never break the player's UI
function ns.Try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j, k, l = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h, i, j, k, l end
  return nil
end

-- fields are joined with "|"; item names never contain one, but strip it anyway
function ns.Clean(v)
  if v == nil then return "" end
  return (tostring(v):gsub("[|\r\n]", " "))
end

function ns.Row(...)
  local n = select("#", ...)
  local parts = {}
  for i = 1, n do parts[i] = ns.Clean((select(i, ...))) end
  return table.concat(parts, ns.SEP)
end

-- keep the newest `max` rows of a list
function ns.Trim(list, max)
  local n = #list
  local extra = n - max
  if extra <= 0 then return end
  for i = 1, max do list[i] = list[i + extra] end
  for i = n, max + 1, -1 do list[i] = nil end
end

function ns.FormatMoney(copper)
  copper = math.floor((copper or 0) + 0.5)
  local sign = ""
  if copper < 0 then sign, copper = "-", -copper end
  local g, s, c = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
  if g > 0 then return string.format("%s%dg %ds %dc", sign, g, s, c) end
  if s > 0 then return string.format("%s%ds %dc", sign, s, c) end
  return string.format("%s%dc", sign, c)
end

-- ---------------------------------------------------------------------------------------------
-- saved data
-- ---------------------------------------------------------------------------------------------
function ns.InitDB()
  WowfahLedgerDB = WowfahLedgerDB or {}
  local db = WowfahLedgerDB
  -- v2 (0.11.0): gold by heading (money, moneyLog) and the overlay's settings. Older files need nothing changed.
  db.v = 2
  db.addon = ns.VERSION
  db.money = db.money or {}        -- "day|character|heading" -> "in|out", every change in the gold you carry
  db.moneyLog = db.moneyLog or {}  -- the latest changes: "time|character|heading|amount|note"
  db.overlay = db.overlay or {}    -- the small gold panel: shown, where, which period
  if db.share == nil then db.share = true end   -- share anonymous sale prices with wowfah.com
  db.chars = db.chars or {}        -- charKey -> "region|faction|pvp|rp|hc|project|lastSeen"
  db.events = db.events or {}      -- sales, purchases, expired, cancelled, posted (one row each)
  db.postings = db.postings or {}  -- recent postings, used to find item ids and deposits for later mail
  db.owned = db.owned or {}        -- auction ids of your own auctions (confirms which house you use)
  db.sightings = db.sightings or {}-- prices seen while you browse
  db.seen = db.seen or {}          -- fingerprints of mail already recorded
  db.gold = db.gold or {}          -- your gold at login and logout: "time|character|copper"
  if db.guildReply == nil then db.guildReply = false end     -- answering price questions in guild chat is off until asked for
  if db.tips == nil then db.tips = true end     -- your own prices on item tooltips
  db.debug = db.debug or {}
  ns.db = db
  return db
end

-- ---------------------------------------------------------------------------------------------
-- who and where
-- ---------------------------------------------------------------------------------------------
local function rule(name)
  if not (C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule and Enum.GameRule[name]) then return "" end
  local v = ns.Try(C_GameRules.IsGameRuleActive, Enum.GameRule[name])
  if v == nil then return "" end
  return v and "1" or "0"
end

-- the auction house this character trades on, written the way the website and the Sync list write it: "EU PvP Horde"
local REGION = { "US", "KR", "EU", "TW", "CN" }
function ns.CharHouse()
  local region = REGION[ns.Try(GetCurrentRegion) or 0]
  local faction = ns.Try(UnitFactionGroup, "player")
  if not (region and faction and faction ~= "" and faction ~= "Neutral") then return nil end
  if rule("PvPRuleset") == "" or rule("RPRuleset") == "" then return nil end       -- the game would not say: make no claim
  local pvp, rp = rule("PvPRuleset") == "1", rule("RPRuleset") == "1"
  local ruleset = (pvp and rp and "RP-PvP") or (pvp and "PvP") or (rp and "RP") or "Normal"
  return region .. " " .. ruleset .. " " .. faction, region .. " " .. ruleset
end

-- nil when the Sync list is for this character's auction house (or names none); otherwise the two names
function ns.HouseMismatch()
  local t = WowfahPrices
  local list = type(t) == "table" and type(t.house) == "string" and t.house ~= "" and t.house or nil
  local mine, realm = ns.CharHouse()
  if not (list and mine) or list == mine then return nil end
  if list == realm .. " Blackwater" then return nil end          -- the neutral house of the same ruleset: either faction uses it
  return list, mine
end

function ns.CharKey()
  local name, realm = ns.Try(UnitFullName, "player")
  name = name or ns.Try(UnitName, "player") or "Unknown"
  realm = realm or ns.Try(GetNormalizedRealmName) or ""
  return name .. "-" .. realm
end

function ns.UpdateCharacter()
  local key = ns.CharKey()
  ns.charKey = key
  ns.db.chars[key] = ns.Row(
    ns.Try(GetCurrentRegion) or "",
    ns.Try(UnitFactionGroup, "player") or "",
    rule("PvPRuleset"), rule("RPRuleset"), rule("HardcoreRuleset"),
    WOW_PROJECT_ID or "", time())
  return key
end

-- where the player is standing: used with the auction ids to work out which auction house this is
function ns.MapID()
  if C_Map and C_Map.GetBestMapForUnit then
    return ns.Try(C_Map.GetBestMapForUnit, "player") or 0
  end
  return 0
end

-- ---------------------------------------------------------------------------------------------
-- events
-- ---------------------------------------------------------------------------------------------
-- kind: sale | purchase | expired | cancelled | posted
-- extra: one more field at the end of the row. A posting puts the auction length there (1, 2 or 3: shortest to longest).
function ns.AddEvent(kind, itemID, itemName, qty, gross, deposit, cut, net, auctionID, when, extra)
  local row = ns.Row(kind, when or time(), ns.charKey or ns.CharKey(), itemID or 0, itemName or "", qty or 1,
    gross or 0, deposit or 0, cut or 0, net or 0, auctionID or 0, ns.MapID())
  if extra ~= nil then row = row .. ns.SEP .. ns.Clean(extra) end
  table.insert(ns.db.events, row)
  if ns.InvalidateData then ns.InvalidateData() end
  if ns.RefreshUI then ns.RefreshUI() end
  return row
end

ns.handlers = {}
function ns.On(event, fn)
  ns.handlers[event] = ns.handlers[event] or {}
  table.insert(ns.handlers[event], fn)
  if ns.frame then ns.Try(ns.frame.RegisterEvent, ns.frame, event) end
end

ns.frame = CreateFrame("Frame")
ns.frame:SetScript("OnEvent", function(_, event, ...)
  local list = ns.handlers[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], ...)
    if not ok and ns.db then ns.db.debug.lastError = tostring(err) end
  end
end)
ns.frame:RegisterEvent("ADDON_LOADED")
ns.frame:RegisterEvent("PLAYER_LOGIN")
ns.frame:RegisterEvent("PLAYER_LOGOUT")

ns.handlers["ADDON_LOADED"] = { function(name)
  if name ~= ADDON then return end
  ns.InitDB()
  -- register everything the other files asked for before the frame existed
  for event in pairs(ns.handlers) do ns.Try(ns.frame.RegisterEvent, ns.frame, event) end
end }

ns.handlers["PLAYER_LOGIN"] = { function()
  if not ns.db then ns.InitDB() end
  ns.UpdateCharacter()
  if ns.InstallHooks then ns.InstallHooks() end
  if ns.NoteGold then ns.NoteGold() end
end }

ns.handlers["PLAYER_LOGOUT"] = { function()
  if not ns.db then return end
  if ns.NoteGold then ns.NoteGold(true) end
  ns.Trim(ns.db.gold, MAX_GOLD)
  ns.Trim(ns.db.sightings, MAX_SIGHTINGS)
  ns.Trim(ns.db.owned, MAX_OWNED)
  ns.Trim(ns.db.postings, MAX_POSTINGS)
  ns.Trim(ns.db.seen, MAX_SEEN)
  ns.Trim(ns.db.events, MAX_EVENTS)     -- the website keeps everything you have uploaded; this only stops the file growing for ever
end }

-- ---------------------------------------------------------------------------------------------
-- slash commands
-- ---------------------------------------------------------------------------------------------
function ns.Debug()
  local d = {}
  local function put(k, v) d[k] = ns.Clean(v) end
  local version, build, _, toc = ns.Try(GetBuildInfo)
  put("build", (version or "?") .. " " .. (build or "?") .. " toc " .. (toc or "?"))
  put("project", WOW_PROJECT_ID)
  local n1, r1 = ns.Try(UnitFullName, "player")
  put("UnitFullName", (n1 or "nil") .. " / " .. (r1 or "nil"))
  local n2, r2 = ns.Try(UnitName, "player")
  put("UnitName", (n2 or "nil") .. " / " .. (r2 or "nil"))
  put("GetRealmName", ns.Try(GetRealmName))
  put("GetNormalizedRealmName", ns.Try(GetNormalizedRealmName))
  put("region", ns.Try(GetCurrentRegion))
  put("faction", ns.Try(UnitFactionGroup, "player"))
  put("rules", "pvp=" .. rule("PvPRuleset") .. " rp=" .. rule("RPRuleset") .. " hc=" .. rule("HardcoreRuleset"))
  put("map", ns.MapID())
  put("zone", (ns.Try(GetRealZoneText) or "") .. " / " .. (ns.Try(GetSubZoneText) or ""))
  put("npc", (ns.Try(UnitName, "npc") or "none") .. " / " .. (ns.Try(UnitGUID, "npc") or "none"))
  local have = {}
  local function has(label, v) table.insert(have, label .. "=" .. (v and "yes" or "no")) end
  has("C_AuctionHouse", C_AuctionHouse)
  has("PostItem", C_AuctionHouse and C_AuctionHouse.PostItem)
  has("PostCommodity", C_AuctionHouse and C_AuctionHouse.PostCommodity)
  has("GetOwnedAuctionInfo", C_AuctionHouse and C_AuctionHouse.GetOwnedAuctionInfo)
  has("GetBrowseResults", C_AuctionHouse and C_AuctionHouse.GetBrowseResults)
  has("GetInboxInvoiceInfo", GetInboxInvoiceInfo)
  has("C_EncodingUtil", C_EncodingUtil)
  has("C_GameRules", C_GameRules)
  has("legacyPostAuction", PostAuction or StartAuction)
  put("apis", table.concat(have, " "))
  put("subjects", "expired=" .. tostring(AUCTION_EXPIRED_MAIL_SUBJECT) .. " removed=" .. tostring(AUCTION_REMOVED_MAIL_SUBJECT)
    .. " sold=" .. tostring(AUCTION_SOLD_MAIL_SUBJECT) .. " won=" .. tostring(AUCTION_WON_MAIL_SUBJECT))
  put("soldMessages", ns.db.debug.soldMessages or 0)
  put("events", #ns.db.events)
  put("owned", #ns.db.owned)
  put("sightings", #ns.db.sightings)
  put("loot", tostring(ns.db.lootShare) .. " install=" .. tostring(ns.db.install))
  local hasLoot = {}
  for _, name in ipairs({ "GetLootSourceInfo", "GetLootSlotLink", "GetLootSlotInfo", "GetLootSlotType", "IsFishingLoot", "GetMerchantItemID",
    "GetMerchantItemInfo", "GetQuestItemLink", "GetInstanceInfo", "UnitClassification" }) do
    hasLoot[#hasLoot + 1] = name .. "=" .. (_G[name] and "yes" or "no")
  end
  hasLoot[#hasLoot + 1] = "C_MerchantFrame=" .. ((C_MerchantFrame and C_MerchantFrame.GetItemInfo) and "yes" or "no")
  put("lootApis", table.concat(hasLoot, " "))
  local types, seen = Enum and Enum.PlayerInteractionType, {}
  for _, name in ipairs({ "Merchant", "MailInfo", "Auctioneer", "Banker", "Trainer", "TaxiNode", "GuildBanker" }) do
    seen[#seen + 1] = name .. "=" .. tostring(types and types[name])
  end
  put("interaction", table.concat(seen, " "))
  local moneyApis = {}
  for _, name in ipairs({ "GetMoney", "RepairAllItems", "GetRepairAllCost", "InRepairMode", "TakeTaxiNode", "BuyTrainerService", "SendMail",
    "GetSendMailMoney", "GetPlayerTradeMoney" }) do
    moneyApis[#moneyApis + 1] = name .. "=" .. (_G[name] and "yes" or "no")
  end
  put("moneyApis", table.concat(moneyApis, " "))
  if ns.MoneyView then
    local v = ns.MoneyView(0)
    put("money", "in=" .. v.inTotal .. " out=" .. v.outTotal .. " other=" .. v.other .. " share=" .. string.format("%.3f", v.otherShare))
  end
  put("lastInvoice", ns.db.debug.lastInvoice or "")
  put("lastError", ns.db.debug.lastError or "")
  put("time", time())
  for k, v in pairs(d) do ns.db.debug[k] = v end
  ns.Print("debug details saved. They are included the next time you upload. Summary:")
  for _, k in ipairs({ "build", "UnitFullName", "GetRealmName", "region", "faction", "rules", "map", "zone", "apis" }) do
    ns.Print("  " .. k .. ": " .. d[k])
  end
end

-- The game writes this addon's data to disk only on logout, exit or an interface reload. Reloading on request is the
-- one way to save in the middle of a session, so the wowfah Sync app (or a manual upload) has something new to send.
-- Is the wowfah Sync app set up on this computer? The app rewrites SyncApp.lua in this folder with the time it last
-- ran; the game reads that file when it loads. A mark older than three weeks means the app has gone.
function ns.HasSyncApp()
  local m = WowfahSyncApp
  return type(m) == "table" and type(m.seen) == "number" and (time() - m.seen) < 21 * 86400
end

function ns.SaveNow()
  if not ns.HasSyncApp() then
    ns.Print("Save and sync needs the free wowfah Sync app for Windows, which uploads for you: wowfah.com/sync")
    ns.Print("Without it, click Manual upload in the ledger window (or type /wowfah export). If you have just set the app up, type /reload once.")
    return false
  end
  if InCombatLockdown and InCombatLockdown() then
    ns.Print("You are in combat. Try again when the fight is over.")
    return false
  end
  ns.Print("Reloading to save your ledger. wowfah Sync uploads it a few seconds later.")
  local reload = (C_UI and C_UI.Reload) or ReloadUI
  if reload then reload() end
  return true
end

SLASH_WOWFAHSYNC1 = "/sync"
SLASH_WOWFAHSYNC2 = "/wfsync"
SlashCmdList["WOWFAHSYNC"] = function() ns.SaveNow() end

SLASH_WOWFAH1 = "/wowfah"
SLASH_WOWFAH2 = "/wfl"
SlashCmdList["WOWFAH"] = function(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$")        -- as typed: an item link must keep its capitals
  msg = raw:lower()
  if not ns.db then ns.InitDB() end
  if msg == "debug" then
    ns.Debug()
  elseif msg == "sync" or msg == "save" then
    ns.SaveNow()
  elseif msg == "export" then
    if ns.ShowExport then ns.ShowExport() end
  elseif msg == "path" then
    ns.Print("Log out or type /reload, then upload this file at wowfah.com/ledger/upload:")
    ns.Print("World of Warcraft/_forever_/WTF/Account/YOUR_ACCOUNT/SavedVariables/WowfahLedger.lua")
  elseif msg == "share on" or msg == "share off" then
    ns.db.share = (msg == "share on")
    ns.Print("Sharing anonymous sale prices with wowfah.com is now " .. (ns.db.share and "on" or "off") .. ".")
  elseif msg == "loot on" or msg == "loot off" then
    if ns.SetLoot then ns.SetLoot(msg == "loot on") end
  elseif msg == "minimap" then
    if ns.ShowMinimapButton then
      ns.ShowMinimapButton(ns.db.minimap and ns.db.minimap.hide and true or false)
      ns.Print("The minimap button is now " .. (ns.db.minimap.hide and "hidden. Type /wowfah minimap to bring it back." or "shown."))
    end
  elseif msg == "overlay" or msg:match("^overlay ") or msg == "panel" then
    if ns.OverlayCommand then ns.OverlayCommand(msg:match("^%a+%s*(.*)$")) end
  elseif msg == "goal" or msg:match("^goal ") then
    local arg = msg:match("^goal%s+(.*)$") or ""
    local gold = tonumber(arg)
    if arg == "off" or gold == 0 then
      ns.db.goal = nil
      ns.Print("Daily gold target removed.")
    elseif gold and gold > 0 then
      ns.db.goal = math.floor(gold * 10000)
      ns.Print("Daily target set to " .. ns.FormatMoney(ns.db.goal) .. ". The gold panel shows how far today has got.")
    elseif ns.GoalProgress and ns.GoalProgress() then
      local done, net, goal = ns.GoalProgress()
      ns.Print(string.format("Today: %s of %s (%d%%). /wowfah goal off removes the target.", ns.FormatMoney(net), ns.FormatMoney(goal), math.floor(done * 100 + 0.5)))
    else
      ns.Print("Set a daily target in gold: /wowfah goal 50")
    end
    if ns.RefreshOverlay then pcall(ns.RefreshOverlay) end
  elseif msg == "price" or msg == "prices" or raw:lower():match("^pric%a+%s") then
    local what = raw:match("^%a+%s+(.+)$")
    if ns.ToggleUI and ns.ShowTab then
      if not (WowfahLedgerWindow and WowfahLedgerWindow:IsShown()) then ns.ToggleUI() end
      ns.ShowTab("Prices")
      if what and ns.LookupQuery then
        local id = ns.LookupQuery(what)
        if not id then
          local found = ns.FindItems(what, 1)
          if found[1] then ns.LookupSelect(found[1].id) end
        end
      end
    end
  elseif msg == "post" then
    if ns.ShowPostPanel then
      ns.ShowPostPanel(ns.db.postPanel == false)
      ns.Print("The posting list beside the auction house is now " .. (ns.db.postPanel and "on." or "off."))
    end
  elseif msg == "gold" then
    if ns.MoneyLine then
      ns.Print(ns.MoneyLine("session", "This sitting"))
      ns.Print(ns.MoneyLine(ns.StartOfDay(time()), "Today"))
      ns.Print(ns.MoneyLine(ns.StartOfDay(time()) - 6 * 86400, "7 days"))
    end
  elseif msg == "bags" then
    if ns.PrintBags then ns.PrintBags() end
    if ns.ToggleUI and ns.ShowTab then           -- and the full list, in the window
      if not (WowfahLedgerWindow and WowfahLedgerWindow:IsShown()) then ns.ToggleUI() end
      ns.ShowTab("Bags")
    end
  elseif msg == "crafts" or msg == "craft" then
    if ns.PrintCrafts then ns.PrintCrafts() end
  elseif msg == "guild on" or msg == "guild off" then
    ns.db.guildReply = (msg == "guild on")
    ns.Print("Answering price questions in guild chat is now " .. (ns.db.guildReply and "on. Guild members ask with a question mark and an item link." or "off."))
  elseif msg == "bagcheck" or msg == "bagcheck bank" then
    if ns.ShowBagCode then ns.ShowBagCode(msg == "bagcheck bank") end
  elseif msg == "import" or msg:match("^import ") then
    local text = raw:match("^%a+%s+(.+)$")
    if text then
      local added, missed, name = ns.ListImport(text)
      ns.Print(added and string.format("Made the list %s with %d line%s%s.", name, added, added == 1 and "" or "s",
        missed > 0 and (", " .. missed .. " not recognised") or "") or tostring(missed))
    elseif ns.ShowImport then ns.ShowImport() end
  elseif msg == "help" then
    ns.Print("/wowfah import (bring a shopping list from Auctionator or TradeSkillMaster)")
    ns.Print("/bagcheck (a code to paste at wowfah.com/tools/bag-value to see what your bags are worth; /bagcheck bank adds the bank)")
    ns.Print("/wowfah (open the ledger), /wowfah overlay (the gold panel), /wowfah gold (gold in and out, in chat), /wowfah post (the posting list at the auction house), /wowfah goal 50 (a daily gold target), /wowfah price <name or link> (look an item up), /sync (save and upload with the wowfah Sync app), /wowfah bags (what your bags are worth), /wowfah crafts (profit for the open profession), /wowfah guild on|off (answer price questions in guild chat), /wowfah export (manual upload code), /wowfah path, /wowfah share on|off, /wowfah loot on|off, /wowfah minimap, /wowfah debug")
  else
    if ns.ToggleUI then ns.ToggleUI() end
  end
end
