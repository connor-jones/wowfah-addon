-- Runs the addon's logic outside the game against a fake mailbox and auction house.
--   luajit tests/run.lua      (from the addon folder)
local now = 1794750000
local realTime = os.time
time = function() return now end
date = os.date

-- ---- a minimal fake of the game ----
local function frame()
  local f = { events = {}, shown = false }
  local noop = function() end
  setmetatable(f, { __index = function(t, k)
    if k == "RegisterEvent" then return function(self, e) self.events[e] = true end end
    if k == "SetScript" then return function(self, what, fn) self["on" .. what] = fn end end
    if k == "CreateFontString" or k == "CreateTexture" then return function() return frame() end end
    if k == "IsShown" then return function(self) return self.shown end end
    if k == "Show" then return function(self) self.shown = true end end
    if k == "Hide" then return function(self) self.shown = false end end
    if k == "SetText" then return function(self, s) self.text = s end end
    if k == "GetChecked" then return function(self) return self.checked end end
    if k == "SetChecked" then return function(self, v) self.checked = v end end
    return noop
  end })
  return f
end
CreateFrame = function() return frame() end
UIParent, UISpecialFrames, SlashCmdList = frame(), {}, {}
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
hooksecurefunc = function(a, b, c)
  local tbl, name, fn = _G, a, b
  if type(a) == "table" then tbl, name, fn = a, b, c end
  local orig = tbl[name]
  tbl[name] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
end
WOW_PROJECT_ID = 18
UnitFullName = function() return "Thrall", "ForeverPvE1" end
UnitName = function() return "Thrall" end
GetNormalizedRealmName = function() return "ForeverPvE1" end
GetRealmName = function() return "Forever PvE 1" end
GetCurrentRegion = function() return 3 end
UnitFactionGroup = function() return "Horde" end
GetBuildInfo = function() return "1.60.1", "70938", "Nov 2026", 16001 end
Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 }, CompressionMethod = { Deflate = 0 },
  PlayerInteractionType = { Merchant = 5, TaxiNode = 6, Trainer = 7, Banker = 8, MailInfo = 17, Auctioneer = 21 } }
-- things that move gold, so the addon can hook them
local repairMode, sendMoney = false, 0
RepairAllItems = function() end
InRepairMode = function() return repairMode end
TakeTaxiNode = function() end
BuyTrainerService = function() end
SendMail = function() end
GetSendMailMoney = function() return sendMoney end
C_Bank = { PurchaseBankTab = function() end }
C_GameRules = { IsGameRuleActive = function(r) return r == 1 end }
C_Map = { GetBestMapForUnit = function() return 1454 end }
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"
ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
RETRIEVING_DATA = "Retrieving data"

local inbox = {}
GetInboxNumItems = function() return #inbox end
local function stacks(m)
  if m.items then return m.items end
  return m.item and { m.item } or {}
end
local function nstacks(m) local n = 0; for _ in pairs(stacks(m)) do n = n + 1 end; return n end
GetInboxHeaderInfo = function(i)
  local m = inbox[i]; if not m then return nil end
  return nil, nil, m.sender or "Auction House", m.subject, m.money or 0, m.cod or 0, m.daysLeft or 29.5, nstacks(m),
    nil, nil, nil, m.sender ~= nil
end
GetInboxInvoiceInfo = function(i)
  local m = inbox[i]; if not (m and m.invoice) then return nil end
  local v = m.invoice
  return v.type, v.name, nil, v.bid, v.buyout, v.deposit, v.cut, 0, 0, 0, v.count
end
GetInboxItem = function(i, a) local m = inbox[i]; local it = m and stacks(m)[a or 1]; if it then return it.name, nil, nil, it.count end end
GetInboxItemLink = function(i, a) local m = inbox[i]; local it = m and stacks(m)[a or 1]; if it then return "|Hitem:" .. it.id .. "::::|h[" .. it.name .. "]|h" end end
local bagsFull = false
TakeInboxMoney = function(i) if inbox[i] then inbox[i].money = 0 end end
TakeInboxItem = function(i, a)
  local m = inbox[i]
  if not m or bagsFull then return end
  if m.items then m.items[a or 1] = nil else m.item = nil end
end
AutoLootMailItem = function(i) if inbox[i] and not bagsFull then inbox[i].item, inbox[i].items = nil, nil end end
DeleteInboxItem = function(i) table.remove(inbox, i) end

local created
C_Item = { GetItemID = function(loc) return loc.id end, GetItemName = function(loc) return loc.name end }
C_AuctionHouse = {
  PostItem = function() end, PostCommodity = function() end,
  CalculateItemDeposit = function() return 150 end, CalculateCommodityDeposit = function(_, _, qty) return 5 * qty end,
  GetBrowseResults = function() return { { itemKey = { itemID = 3860 }, minPrice = 1085, totalQuantity = 4652 }, { itemKey = { itemID = 4306 }, minPrice = 0, totalQuantity = 3 } } end,
  GetNumOwnedAuctions = function() return 2 end,
  GetOwnedAuctionInfo = function(i) return { auctionID = 9000 + i, itemKey = { itemID = 3860 }, status = 0, quantity = 20,
    buyoutAmount = i == 1 and 1200 or 1000, timeLeftSeconds = 7200 * i, itemLink = "|Hitem:3860::::|h[Mithril Bar]|h" } end,
  QueryOwnedAuctions = function() end,
}

-- ---- loot windows, merchants and quest rewards ----
local lootWindow, fishingLoot, targetGUID, units = {}, false, nil, {}
GetNumLootItems = function() return #lootWindow end
GetLootSlotType = function(i) return lootWindow[i].money and 2 or 1 end
GetLootSlotLink = function(i) local s = lootWindow[i]; if s.id then return "|Hitem:" .. s.id .. "::::|h[x]|h" end end
GetLootSlotInfo = function(i) local s = lootWindow[i]; return nil, s.name, s.qty or 1, nil, 1, false, s.quest or false end
GetLootSourceInfo = function(i) return unpack(lootWindow[i].src or {}) end
IsFishingLoot = function() return fishingLoot end
UnitGUID = function(u) if u == "target" then return targetGUID end; return units[u] and units[u].guid end
UnitLevel = function(u) return units[u] and units[u].level or 10 end
UnitClassification = function(u) return units[u] and units[u].class or "normal" end
GetRealZoneText = function() return "The Barrens" end
GetSubZoneText = function() return "The Crossroads" end
GetInstanceInfo = function() return "Kalimdor", "none" end
GetTime = function() return 1234.567 end
local merchant = {}
GetMerchantNumItems = function() return #merchant end
GetMerchantItemID = function(i) return merchant[i].id end
GetMerchantItemInfo = function(i) local m = merchant[i]; return m.name, nil, m.price, m.stack or 1, m.avail or -1, true, true, false end
local quest = { id = 0, rewards = {}, choices = {} }
GetQuestID = function() return quest.id end
GetTitleText = function() return quest.title end
GetNumQuestRewards = function() return #quest.rewards end
GetNumQuestChoices = function() return #quest.choices end
GetQuestItemLink = function(kind, i) local l = kind == "reward" and quest.rewards or quest.choices; return "|Hitem:" .. l[i].id .. "::::|h[x]|h" end
GetQuestItemInfo = function(kind, i) local l = kind == "reward" and quest.rewards or quest.choices; return "x", nil, l[i].qty or 1 end
local popup
StaticPopupDialogs = {}
StaticPopup_Show = function(name) popup = StaticPopupDialogs[name] end
local bagItems = {}
C_Container = { UseContainerItem = function() end, GetContainerItemID = function(bag, slot) return bagItems[bag .. ":" .. slot] end }

-- ---- load the addon the way the game does ----
local ns = {}
local toc = io.open("WowfahLedger.toc"):read("*a")
for file in toc:gmatch("\n([%w_]+%.lua)") do
  local chunk = assert(loadfile(file))
  chunk("WowfahLedger", ns)
end
local function fire(event, ...) ns.frame.onOnEvent(ns.frame, event, ...) end

local failed, passed = 0, 0
local function check(label, got, want)
  if got == want then passed = passed + 1 else
    failed = failed + 1
    print(("FAIL %s: got %s, wanted %s"):format(label, tostring(got), tostring(want)))
  end
end
local function events(kind)
  local out = {}
  for _, row in ipairs(WowfahLedgerDB.events) do
    local f = {}
    for part in (row .. "|"):gmatch("([^|]*)|") do f[#f + 1] = part end
    if f[1] == kind then out[#out + 1] = f end
  end
  return out
end

fire("ADDON_LOADED", "WowfahLedger")
fire("PLAYER_LOGIN")
check("character key", ns.charKey, "Thrall-ForeverPvE1")
check("character row", WowfahLedgerDB.chars["Thrall-ForeverPvE1"]:match("^3|Horde|1|0|0|18|"), "3|Horde|1|0|0|18|")
check("share defaults on", WowfahLedgerDB.share, true)
check("subject match", ns.MatchSubject("Auction expired: Linen Cloth", AUCTION_EXPIRED_MAIL_SUBJECT), "Linen Cloth")
check("subject no match", ns.MatchSubject("Hello there", AUCTION_EXPIRED_MAIL_SUBJECT), nil)

-- post two things; the game then reports each auction's id
C_AuctionHouse.PostItem({ id = 12640, name = "Lionheart Helm" }, 2, 1, 4000000, 4500000)
fire("AUCTION_HOUSE_AUCTION_CREATED", 555001)
C_AuctionHouse.PostCommodity({ id = 3860, name = "Mithril Bar" }, 2, 20, 1100)
fire("AUCTION_HOUSE_AUCTION_CREATED", 555002)
C_AuctionHouse.PostCommodity({ id = 2589, name = "Linen Cloth" }, 2, 40, 25)
fire("AUCTION_HOUSE_AUCTION_CREATED", 555003)
check("posted events", #events("posted"), 3)
check("posting carries the auction length", events("posted")[1][13], "2")
check("auction id still lands in its field", events("posted")[1][11], "555001")
check("posting keeps auction id", WowfahLedgerDB.postings[2]:match("^Mithril Bar|3860|20|100|555002|") ~= nil, true)
check("commodity total", events("posted")[2][7], "22000")

-- the mailbox an hour later
now = now + 3700
inbox = {
  { subject = "Sale Pending: Mithril Bar", invoice = { type = "seller_temp_invoice", name = "Mithril Bar", bid = 22000, deposit = 100, cut = 1100, count = 20 } },
  { subject = "Auction successful: Mithril Bar", money = 21000, invoice = { type = "seller", name = "Mithril Bar", bid = 22000, deposit = 100, cut = 1100, count = 20 } },
  { subject = "Auction won: Silk Cloth", item = { id = 4306, name = "Silk Cloth", count = 12 }, invoice = { type = "buyer", name = "Silk Cloth", bid = 2400, deposit = 0, cut = 0, count = 12 } },
  { subject = "Auction expired: Linen Cloth", item = { id = 2589, name = "Linen Cloth", count = 40 } },
  { subject = "Hello from a friend", money = 500 },
  { subject = "Retrieving data" },
}
fire("MAIL_SHOW")
local function update() fire("MAIL_INBOX_UPDATE") end
TakeInboxMoney(1); update()             -- pending notice: nothing to record
check("pending sale ignored", #events("sale"), 0)
TakeInboxMoney(2)
check("nothing recorded until the money has left the mail", #events("sale"), 0)
update()
local sale = events("sale")[1]
check("sale recorded", sale ~= nil, true)
check("sale item id from posting", sale[4], "3860")
check("sale quantity", sale[6], "20")
check("sale gross", sale[7], "22000")
check("sale cut", sale[9], "1100")
check("sale net of cut", sale[10], "20900")
check("sale auction id", sale[11], "555002")
update()                                -- the emptied mail is still listed until it is deleted
TakeInboxMoney(2); update()
check("sale not counted twice", #events("sale"), 1)
bagsFull = true
TakeInboxItem(3, 1); update()           -- bags full: the item stays in the mail
check("failed take records nothing", #events("purchase"), 0)
now = now + 80
bagsFull = false
TakeInboxItem(3, 1); update()
check("retry after a failed take counts once", #events("purchase"), 1)
local buy = events("purchase")[1]
check("purchase recorded", buy and buy[4], "4306")
check("purchase quantity", buy[6], "12")
check("purchase cost", buy[7], "2400")
AutoLootMailItem(4); update()
local exp = events("expired")[1]
check("expired recorded", exp and exp[5], "Linen Cloth")
check("expired lost deposit", exp[8], "200")
check("expired auction id", exp[11], "555003")
TakeInboxMoney(5); update()
TakeInboxMoney(6); update()
check("ordinary mail ignored", #WowfahLedgerDB.events, 6)
DeleteInboxItem(2); update()
check("deleting an emptied mail records nothing", #events("sale"), 1)

-- next session: the emptied sale mail is still in the inbox, a fresh addon state
local saved = WowfahLedgerDB
local ns2 = {}
for file in toc:gmatch("\n([%w_]+%.lua)") do assert(loadfile(file))("WowfahLedger", ns2) end
WowfahLedgerDB = saved
ns2.frame.onOnEvent(ns2.frame, "ADDON_LOADED", "WowfahLedger")
ns2.frame.onOnEvent(ns2.frame, "PLAYER_LOGIN")
local function update2() ns2.frame.onOnEvent(ns2.frame, "MAIL_INBOX_UPDATE") end
inbox = { { subject = "Auction successful: Mithril Bar", money = 0,
            invoice = { type = "seller", name = "Mithril Bar", bid = 22000, deposit = 100, cut = 1100, count = 20 } } }
ns2.frame.onOnEvent(ns2.frame, "MAIL_SHOW")
TakeInboxMoney(1); update2()
DeleteInboxItem(1); update2()
check("same mail next session not recounted", #events("sale"), 1)

-- a cancelled auction and a second identical-looking sale at a different time
now = now + 600
ns2.frame.onOnEvent(ns2.frame, "MAIL_CLOSED")
inbox = {
  { subject = "Auction cancelled: Lionheart Helm", item = { id = 12640, name = "Lionheart Helm", count = 1 } },
  { subject = "Auction successful: Mithril Bar", money = 21000, invoice = { type = "seller", name = "Mithril Bar", bid = 22000, deposit = 100, cut = 1100, count = 20 } },
}
ns2.frame.onOnEvent(ns2.frame, "MAIL_SHOW")
TakeInboxItem(1, 1); update2()
TakeInboxMoney(2); update2()
check("cancelled recorded", #events("cancelled"), 1)
check("cancelled lost deposit", events("cancelled")[1][8], "150")
check("later identical sale is a new sale", #events("sale"), 2)

-- a posting that sells in two lots, then the rest comes back in several stacks
ns2.frame.onOnEvent(ns2.frame, "MAIL_CLOSED")
ns2._posting.onPostCommodity({ id = 10940, name = "Strange Dust" }, 2, 20, 169)
ns2.frame.onOnEvent(ns2.frame, "AUCTION_HOUSE_AUCTION_CREATED", 777001)
ns2._posting.onPostCommodity({ id = 10940, name = "Strange Dust" }, 2, 83, 137)
ns2.frame.onOnEvent(ns2.frame, "AUCTION_HOUSE_AUCTION_CREATED", 777002)
local posted = events("posted")
check("posted row carries the auction id", posted[#posted][11], "777002")
check("two events of one kind are still two rows", #posted, 5)
local two = { id = 1470, name = "Murloc Skin Bag", count = 1 }
inbox = {
  { subject = "Auction successful: Strange Dust", money = 6400, invoice = { type = "seller", name = "Strange Dust", bid = 6713, deposit = 245, cut = 335, count = 49 } },
  { subject = "Auction expired: Strange Dust", items = { { id = 10940, name = "Strange Dust", count = 20 }, { id = 10940, name = "Strange Dust", count = 14 } } },
  { subject = "Auction won: Linen Cloth", invoice = { type = "buyer", name = "Linen Cloth", bid = 6715, deposit = 0, cut = 0, count = 60 },
    items = { { id = 2589, name = "Linen Cloth", count = 20 }, { id = 2589, name = "Linen Cloth", count = 20 }, { id = 2589, name = "Linen Cloth", count = 20 } } },
  { subject = "Auction won: Murloc Skin Bag", item = { id = 1470, name = "Murloc Skin Bag", count = 1 }, invoice = { type = "buyer", name = "Murloc Skin Bag", bid = 1998, deposit = 0, cut = 0, count = 1 } },
  { subject = "Auction won: Murloc Skin Bag", item = { id = 1470, name = "Murloc Skin Bag", count = 1 }, invoice = { type = "buyer", name = "Murloc Skin Bag", bid = 1998, deposit = 0, cut = 0, count = 1 } },
}
ns2.frame.onOnEvent(ns2.frame, "MAIL_SHOW")
local before = #events("purchase")
TakeInboxMoney(1); update2()
local lot = events("sale"); lot = lot[#lot]
check("part sale matched to the posting at that price", lot[11], "777002")
check("part sale quantity", lot[6], "49")
TakeInboxItem(2, 1); update2()
check("a mail with stacks left is not recorded yet", #events("expired"), 1)
TakeInboxItem(2, 2); update2()
local back = events("expired"); back = back[#back]
check("expired quantity adds up the stacks", back[6], "34")
check("expired auction id", back[11], "777002")
check("deposit lost is the unsold share", back[8], tostring(math.floor(415 * 34 / 83 + 0.5)))
TakeInboxItem(3, 1); TakeInboxItem(3, 2); TakeInboxItem(3, 3); update2()
local big = events("purchase"); big = big[#big]
check("large purchase uses the invoice quantity", big[6], "60")
bagsFull = true
TakeInboxItem(4, 1); update2()
bagsFull = false
now = now + 80
TakeInboxItem(4, 1); table.remove(inbox, 4); update2()   -- the game removes an emptied purchase mail
TakeInboxItem(4, 1); table.remove(inbox, 4); update2()
check("two identical purchases, one failed take: two rows", #events("purchase") - before, 3)
inbox[#inbox + 1] = { subject = "Retrieving data" }
update2(); update2()
check("a loading mail records nothing", #events("purchase") - before, 3)

-- summary: 2 sales of 22000, cuts 2200, lost deposits 200 + 150, purchase 2400
local s = ns2.Summarise(0)
check("summary sales", s.sales, 44000 + 6713)
check("summary fees", s.fees, 2200 + 335)
check("summary lost deposits", s.lost, 350 + 170)
check("summary bought", s.bought, 2400 + 6715 + 1998 * 2)
check("summary profit", s.profit, s.sales - s.fees - s.lost - s.bought)
check("money format", ns2.FormatMoney(1234567), "123g 45s 67c")
check("money format negative", ns2.FormatMoney(-250), "-2s 50c")

-- browsing and own auctions
ns2.frame.onOnEvent(ns2.frame, "AUCTION_HOUSE_SHOW")
ns2.frame.onOnEvent(ns2.frame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ns2.frame.onOnEvent(ns2.frame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
check("price sightings (zero price skipped, repeats skipped)", #WowfahLedgerDB.sightings, 1)
ns2.frame.onOnEvent(ns2.frame, "OWNED_AUCTIONS_UPDATED")
ns2.frame.onOnEvent(ns2.frame, "OWNED_AUCTIONS_UPDATED")
check("owned auction ids (5 posted + 2 listed, no repeats)", #WowfahLedgerDB.owned, 7)

-- 0.7.0: own auctions against the lowest price browsed, item lines, holding, gold, what is not uploaded yet
local mine = ns2.MyAuctions()
check("own auctions listed with their price", #mine, 2)
check("the dearer auction is beaten by the price browsed (1085)", mine[1].beaten and mine[1].each, 1200)
check("the cheaper auction is not", mine[2].beaten, false)
check("beaten count", ns2.BeatenCount(), 1)
check("owned row carries price and quantity", WowfahLedgerDB.owned[#WowfahLedgerDB.owned]:match("|1000|20$") ~= nil, true)
local low, lowAt = ns2.LastSeen(3860)
check("lowest price seen", low, 1085)
check("lowest price seen has its time", lowAt, time())
local st = ns2.ItemStats(3860)
check("item stats: units sold", st and st.soldQty, 20)
check("item stats: average sale each", st and st.soldGross / st.soldQty, 1100)
local labels = {}
for _, l in ipairs(ns2.ItemLines(3860)) do labels[#labels + 1] = l[1] end
check("item lines for a traded, browsed item", table.concat(labels, ","), "You sold,Lowest you saw,Your record")
check("no lines for an item you never touched", #ns2.ItemLines(123456), 0)
WowfahPrices = { at = time() - 3600, p = { [3860] = 1090 } }
check("site price shown when the Sync app left one", ns2.SitePrice(3860), 1090)
WowfahPrices.at = time() - 3 * 86400
check("a stale site price is not shown", ns2.SitePrice(3860), nil)
WowfahPrices = { at = time() - 1800, p = { [3860] = { 1090, 1000, 42 }, [2589] = { 20, 18, 900 }, [7078] = { 50000, 30000, 12 }, [7080] = { 50000, 30000, 2 } } }
do
  local d = ns2.Deals()
  check("deals: one item is well under market and sells", #d, 1)
  check("deals: it is the right one", d[1] and d[1].id, 7078)
  check("deals: percent below market", d[1] and d[1].off, 40)
  check("deals: profit each after the cut", d[1] and d[1].profit, 50000 * 0.95 - 30000)
end
do
  local m, at, low, sold = ns2.SitePrice(3860)
  check("house price list: market", m, 1090)
  check("house price list: lowest", low, 1000)
  check("house price list: sold a day", sold, 42)
end
check("vendor beats auction when the cut eats the difference", ns2.VendorBeats(20, 19), true)
check("vendor does not beat a clearly higher market", ns2.VendorBeats(1090, 500), false)
check("no vendor price, no verdict", ns2.VendorBeats(1090, nil), false)
do
  local oldVendor = ns2.VendorPrice
  ns2.VendorPrice = function(id) return ({ [3860] = 500, [2589] = 19 })[id] end
  local a = ns2.Appraise({ { id = 3860, qty = 2 }, { id = 2589, qty = 20 }, { id = 2589, qty = 20 }, { id = 99999, qty = 1 } })
  check("bags: two kinds priced", a.priced, 2)
  check("bags: one kind without a price", a.unpriced, 1)
  check("bags: cloth goes to the vendor", a.vendorBetter[1] and a.vendorBetter[1].qty, 40)
  check("bags: worth is market after the cut plus vendor for the rest", math.floor(a.market + 0.5), math.floor(1090 * 0.95 * 2 + 19 * 40 + 0.5))
  -- what to do with an item
  local v = ns2.Verdict(3860)
  check("verdict: auction when it clearly beats the vendor", v.best, "auction")
  check("verdict: what one leaves after the cut", v.auction, math.floor(1090 * 0.95))
  check("verdict: vendor when the cut eats the difference", ns2.Verdict(2589).best, "vendor")
  check("verdict: nothing known, nothing said", ns2.Verdict(99999), nil)
  local label, text = ns2.VerdictLine(3860)
  check("verdict line: label", label, "Best: auction")
  check("verdict line: says how it sells", text:match("sells fast$") ~= nil, true)
  check("verdict line: vendor", (ns2.VerdictLine(2589)), "Best: vendor")
  check("pace: slow", ns2.Pace(0.4), "rarely sells")
  check("pace: steady", ns2.Pace(6.2), "about 6 sell a day")
  local savedPrices = WowfahPrices.p[3860]
  WowfahPrices.p[3860] = { 700, 650, 0.2 }
  check("verdict: something that rarely sells must beat the vendor by half", ns2.Verdict(3860).best, "vendor")
  WowfahPrices.p[3860] = savedPrices
  local plan = ns2.BagPlan({ { id = 3860, qty = 2 }, { id = 2589, qty = 40 }, { id = 99999, qty = 1 },
    { id = 7001, qty = 3, quality = 0 }, { id = 3860, qty = 1, bound = true } })
  check("bag plan: best first", plan.rows[1].act .. " " .. plan.rows[1].id, "Auction 3860")
  check("bag plan: auction total", plan.auction, math.floor(1090 * 0.95) * 2)
  check("bag plan: vendor total", plan.vendor, 19 * 40)
  check("bag plan: nothing to say about the unpriced", plan.keep >= 1, true)
  local planBound = ns2.BagPlan({ { id = 3860, qty = 1, bound = true } })
  check("bag plan: bound things are not offered", #planBound.rows, 0)
  ns2.VendorPrice = function(id) return ({ [3860] = 500, [2589] = 19, [7001] = 25 })[id] end
  local planJunk = ns2.BagPlan({ { id = 7001, qty = 3, quality = 0, bound = true } })
  check("bag plan: junk is worth what a vendor pays", planJunk.junk, 75)
  check("bag plan: and is listed for the vendor", planJunk.rows[1] and planJunk.rows[1].act, "Vendor")
  ns2.VendorPrice = oldVendor
end
WowfahPrices = nil
local tipLines = {}
local fakeTip = { AddDoubleLine = function(_, a, b) tipLines[#tipLines + 1] = a .. "=" .. b end, Show = function() end }
ns2._tooltip.add(fakeTip, 3860)
check("tooltip gets the lines", #tipLines, 3)
WowfahLedgerDB.tips = false
ns2._tooltip.add(fakeTip, 3860)
check("tooltip lines can be switched off", #tipLines, 3)
WowfahLedgerDB.tips = true
check("posting line names your last sale", ns2.PostingLine(3860):match("^Your last sale ") ~= nil, true)
-- 0.9.0: the cut by house, what you keep when posting, crafting profit, guild price answers
WowfahPrices = { at = time() - 1800, house = "EU PvP Horde", p = { [3860] = { 1090, 1000, 42 }, [3858] = { 400, 380, 300 }, [2589] = { 20, 18, 900 } } }
check("the seller keeps 95% at a faction house", ns2.Keep(), 0.95)
check("posting line says what you keep", ns2.PostingLine(3860):find("you keep ", 1, true) ~= nil, true)
do
  local p = ns2.CraftProfit({ out = 3860, qty = 1, reagents = { { id = 3858, qty = 2 } } })
  check("craft: materials at market", p and p.cost, 800)
  check("craft: profit after the cut", p and p.profit, 1090 * 0.95 - 800)
  check("craft: nothing missing", p and p.missing, 0)
  p = ns2.CraftProfit({ out = 3860, qty = 2, reagents = { { id = 3858, qty = 2 }, { id = 4444, qty = 1 } } })
  check("craft: a material without a price is counted", p and p.missing, 1)
  check("craft: two made per craft doubles what it sells for", p and p.revenue, 1090 * 2 * 0.95)
  check("craft: no price for the result, no answer", ns2.CraftProfit({ out = 4444, reagents = {} }), nil)
  C_TradeSkillUI = {
    GetAllRecipeIDs = function() return { 1, 2, 3 } end,
    GetRecipeInfo = function(id) return { learned = id ~= 3, name = "Recipe " .. id } end,
    GetRecipeSchematic = function(id)
      if id == 1 then return { name = "Smelt Mithril", outputItemID = 3860, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
        { reagentType = 1, required = true, quantityRequired = 2, reagents = { { itemID = 3858 } } },
        { reagentType = 0, required = false, quantityRequired = 1, reagents = { { itemID = 2589 } } } } } end
      if id == 2 then return { name = "Cloth from bars", outputItemID = 2589, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
        { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 3860 } } } } } end
      return { name = "Unlearned", outputItemID = 3860, reagentSlotSchematics = { { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 2589 } } } } }
    end }
  local r = ns2.ReadRecipe(1)
  check("recipe: optional slots are left out", r and #r.reagents, 1)
  local list = ns2.Crafts()
  check("crafts: only the profitable, learned recipe", #list, 1)
  check("crafts: it is the right one", list[1] and list[1].name, "Smelt Mithril")
  check("recipe line shows a profit", ns2.RecipeLine(1):find("profit ", 1, true) ~= nil, true)
  check("recipe line shows a loss", ns2.RecipeLine(2):find("loss ", 1, true) ~= nil, true)
  C_TradeSkillUI = nil
  check("no profession functions, no crafts", #ns2.Crafts(), 0)
end
do
  local link = "|cff1eff00|Hitem:3860::::::::60:::::|h[Mithril Bar]|h|r"
  local sent = {}
  SendChatMessage = function(text, where) sent[#sent + 1] = where .. ":" .. text end
  check("guild: a question is an item link after a question mark", ns2.GuildQuestion("? " .. link), 3860)
  check("guild: ordinary chat is not a question", ns2.GuildQuestion("anyone selling " .. link .. "?"), nil)
  check("guild: a link with words tucked into it is not answered", ns2.GuildQuestion("? |cffffffff come to my site |Hitem:3860::::|h[Mithril Bar]|h|r"), nil)
  check("guild: nor one with a second link inside its name", ns2.GuildQuestion("? |cffffffff|Hitem:3860::::|h[a|Hurl:x|h b]|h|r"), nil)
  check("guild: a link with a random suffix and the newer colour form still is", ns2.GuildQuestion("? |cnIQ2:|Hitem:3860::::::-12:5:60|h[Mithril Bar]|h|r"), 3860)
  check("guild: off by default", ns2.OnGuildChat("?" .. link), nil)
  WowfahLedgerDB.guildReply = true
  local text = ns2.OnGuildChat("?" .. link)
  check("guild: one line with the prices", text, link .. ": market 10s 90c, lowest 10s 0c, about 42 sold a day, 30 min ago (wowfah)")
  check("guild: it went to guild chat", sent[1], "GUILD:" .. tostring(text))
  check("guild: no website in the answer", tostring(text):find("%.com") , nil)
  check("guild: the same question is not answered twice in a minute", ns2.OnGuildChat("?" .. link), nil)
  local other = "|cff1eff00|Hitem:3858::::|h[Mithril Ore]|h|r"
  ns2.OnGuildChat(other .. ": market 4s 0c (wowfah)")
  now = now + 10
  check("guild: quiet when another player already answered", ns2.OnGuildChat("? " .. other), nil)
  check("guild: no price, no answer", ns2.OnGuildChat("? |cffffffff|Hitem:4444::::|h[Thing]|h|r"), nil)
  check("guild: nothing else was sent", #sent, 1)
  WowfahLedgerDB.guildReply = false
end
WowfahPrices.house = "EU Normal Blackwater"
check("the seller keeps 85% at Blackwater", ns2.Keep(), 0.85)
WowfahPrices = nil
local held = ns2.Holding()
local heldIron
for _, h in ipairs(held) do if h.id == 4306 then heldIron = h end end
check("holding: bought and not sold again", heldIron and heldIron.qty, 12)
check("holding: what the unsold part cost", heldIron and heldIron.cost, 2400)
local money = 1234567
GetMoney = function() return money end
local g0 = #WowfahLedgerDB.gold
ns2.NoteGold(); ns2.NoteGold()
check("gold noted once while it has not changed", #WowfahLedgerDB.gold - g0, 1)
money = 1300000
ns2.NoteGold()
check("gold not noted again within the hour", #WowfahLedgerDB.gold - g0, 1)
ns2.NoteGold(true)
check("gold always noted at logout", WowfahLedgerDB.gold[#WowfahLedgerDB.gold]:match("|1300000$") ~= nil, true)
local fresh, last = ns2.NotUploaded()
check("everything is new before the first upload", fresh > 0 and last, nil)
ns2.ShowExport()
fresh, last = ns2.NotUploaded()
check("nothing new straight after an upload code", fresh, 0)
check("the upload time is kept", last, time())
local chatBefore = #chat
ns2.ToggleUI()
for tab = 1, 10 do ns2.ShowTab(tab) end
local broke
for i = chatBefore + 1, #chat do if chat[i]:find("could not") then broke = chat[i] end end
check("the window builds and every view fills without an error", broke, nil)

-- chat line, slash commands, export
ns2.frame.onOnEvent(ns2.frame, "CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Mithril Bar.")
check("sold message counted", WowfahLedgerDB.debug.soldMessages, 1)
SlashCmdList["WOWFAH"]("debug")
check("debug stored", WowfahLedgerDB.debug.UnitFullName, "Thrall / ForeverPvE1")
local reloads = 0
ReloadUI = function() reloads = reloads + 1 end
SlashCmdList["WOWFAH"]("sync")
check("no reload without the wowfah Sync app", reloads, 0)
WowfahSyncApp = { version = "0.2.1", seen = time() - 30 * 86400 }
SlashCmdList["WOWFAHSYNC"]("")
check("a stale app mark does not count", reloads, 0)
WowfahSyncApp = { version = "0.2.1", seen = time() }
SlashCmdList["WOWFAH"]("sync")
SlashCmdList["WOWFAHSYNC"]("")
check("sync command reloads to save", reloads, 2)
InCombatLockdown = function() return true end
SlashCmdList["WOWFAHSYNC"]("")
check("no reload in combat", reloads, 2)
InCombatLockdown = nil
WowfahSyncApp = nil
SlashCmdList["WOWFAH"]("share off")
check("share off", WowfahLedgerDB.share, false)
SlashCmdList["WOWFAH"]("")
SlashCmdList["WOWFAH"]("export")
local code = ns2.BuildExport()
check("plain export prefix when no compressor", code:sub(1, 5), "WFL0:")
check("export has events", select(2, code:gsub("\nE|", "")), #WowfahLedgerDB.events)
check("export header carries share flag", code:match("^WFL0:V|2|[%d%.]+|(%d)|"), "0")
ns2.frame.onOnEvent(ns2.frame, "PLAYER_LOGOUT")

-- ---- loot: nothing is recorded until the player says yes ----
local db = WowfahLedgerDB
local function creature(id, n) return ("Creature-0-4444-1-12-%d-%010X"):format(id, n) end
local function row(t, key) local f = {}; for part in ((t[key] or "") .. "|"):gmatch("([^|]*)|") do f[#f + 1] = part end; return f end
check("loot question asked once at login", popup ~= nil, true)
check("loot undecided at first", db.lootShare, nil)
check("install label made", #db.install, 12)
units.target = { guid = creature(3273, 1), level = 12, class = "normal" }; targetGUID = units.target.guid
UnitName = function(u) if u == "target" then return "Kolkar Stormer" end; if u == "npc" then return "Wrahk" end; return "Thrall" end
fire("PLAYER_TARGET_CHANGED")
lootWindow = { { id = 2589, name = "Linen Cloth", qty = 2, src = { creature(3273, 1), 2 } } }
fire("LOOT_READY"); fire("LOOT_OPENED"); fire("LOOT_CLOSED")
check("nothing recorded before consent", next(db.lootSrc), nil)
popup.OnAccept()
check("consent stored", db.lootShare, true)

fire("LOOT_READY"); fire("LOOT_OPENED"); fire("LOOT_CLOSED")
local key = "c:3273:1454:0"
check("creature source row", db.lootSrc[key], "Kolkar Stormer|The Barrens|The Crossroads||12|normal||1")
check("drop counted once for ready and opened", db.lootItems[key .. ":2589"], "1|2|0")
fire("LOOT_READY"); fire("LOOT_CLOSED")
check("same corpse opened again is not counted twice", row(db.lootSrc, key)[8], "1")
-- area loot: two corpses in one window, one of them a creature never targeted, plus coin
lootWindow = {
  { money = true, src = { creature(3273, 2), 1, creature(3274, 3), 1 } },
  { id = 2589, name = "Linen Cloth", qty = 3, src = { creature(3273, 2), 1, creature(3274, 3), 2 } },
  { id = 4306, name = "Silk Cloth", qty = 1, quest = true, src = { creature(3274, 3), 1 } },
}
fire("LOOT_OPENED"); fire("LOOT_CLOSED")
check("second kill of the same creature", row(db.lootSrc, key)[8], "2")
check("drops and quantity add up", db.lootItems[key .. ":2589"], "2|3|0")
check("unseen creature still recorded by id", row(db.lootSrc, "c:3274:1454:0")[8], "1")
check("quest item flagged", db.lootItems["c:3274:1454:0:4306"], "1|1|1")
-- a corpse with only coin still counts as looted
lootWindow = { { money = true, src = { creature(3273, 9), 1 } } }
fire("LOOT_OPENED"); fire("LOOT_CLOSED")
check("coin only corpse counts towards the total", row(db.lootSrc, key)[8], "3")
-- mining a node: the cast names the node and the spell
fire("UNIT_SPELLCAST_SENT", "player", "Copper Vein", "cast-1", 2575)
lootWindow = { { id = 2770, name = "Copper Ore", qty = 3, src = { "GameObject-0-4444-1-12-1731-0000000001", 3 } } }
fire("LOOT_OPENED"); fire("LOOT_CLOSED")
check("node source", db.lootSrc["o:1731:1454:2575"]:match("^Copper Vein|The Barrens|"), "Copper Vein|The Barrens|")
check("node drop", db.lootItems["o:1731:1454:2575:2770"], "1|3|0")
-- skinning: the same creature id with a spell is a different source from killing it
now = now + 60
fire("UNIT_SPELLCAST_SENT", "player", "Kolkar Stormer", "cast-2", 8613)
lootWindow = { { id = 2318, name = "Light Leather", qty = 1, src = { creature(3273, 77), 1 } } }
fire("LOOT_OPENED"); fire("LOOT_CLOSED")
check("skinning kept apart from kill loot", db.lootItems["c:3273:1454:8613:2318"], "1|1|0")
-- fishing: no source id, keyed by map; two catches are two casts
now = now + 60
fishingLoot = true
lootWindow = { { id = 6291, name = "Raw Brilliant Smallfish", qty = 1, src = {} } }
fire("LOOT_OPENED"); fire("LOOT_CLOSED"); fire("LOOT_OPENED"); fire("LOOT_CLOSED")
check("fishing counted per catch", db.lootItems["f:0:1454:0:6291"], "2|2|0")
check("fishing casts", row(db.lootSrc, "f:0:1454:0")[8], "2")
fishingLoot = false
-- opening a container from the bags
bagItems["0:3"] = 5523
C_Container.UseContainerItem(0, 3)
lootWindow = { { id = 5498, name = "Small Lustrous Pearl", qty = 1, src = { "Item-4444-0-4000000A1B2C3D4E", 1 } } }
fire("LOOT_OPENED"); fire("LOOT_CLOSED")
check("container loot credited to the item opened", db.lootItems["i:5523:1454:0:5498"], "1|1|0")
-- a vendor
units.npc = { guid = creature(3489, 5) }
merchant = { { id = 2320, name = "Coarse Thread", price = 10 }, { id = 6270, name = "Pattern: Blue Linen Vest", price = 200, avail = 1 } }
fire("MERCHANT_SHOW")
check("vendor row", db.vendors["3489:1454"]:match("^Wrahk|The Barrens|The Crossroads|"), "Wrahk|The Barrens|The Crossroads|")
check("vendor price", db.vendorItems["3489:2320"], "10|1|-1|0")
check("vendor limited stock", db.vendorItems["3489:6270"], "200|1|1|0")
-- a quest reward window
quest = { id = 870, title = "The Forgotten Pools", rewards = { { id = 4306, qty = 2 } }, choices = { { id = 2589 }, { id = 2770 } } }
fire("QUEST_COMPLETE")
check("quest rewards", db.quests["870"], "The Forgotten Pools|10|The Barrens|4306:2|2589:1,2770:1")
-- reputation said just before and just after the hand-in is credited to the quest; a later line is not
check("reputation line read", select(2, ns._rep.parse("Reputation with Orgrimmar increased by 250.")), 250)
check("other chat is not reputation", ns._rep.parse("You are now Friendly with Orgrimmar."), nil)
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Reputation with Orgrimmar increased by 250.")
fire("QUEST_TURNED_IN", 870, 1200, 0)
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Reputation with Thunder Bluff increased by 75.")
check("quest reputation", (db.questRep["870"] or ""):match("|(.*)$"), "Orgrimmar=250;Thunder Bluff=75")
fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Reputation with Orgrimmar increased by 300.")
check("same faction replaces, not repeats", (db.questRep["870"] or ""):match("|(.*)$"), "Orgrimmar=300;Thunder Bluff=75")
-- the auctioneer whose window was opened
units.npc = { guid = creature(8724, 9) }
fire("AUCTION_HOUSE_SHOW")
check("auctioneer row", db.auctioneers["8724:1454"] ~= nil, true)
-- export carries the loot only while sharing is on
local lines = table.concat(ns.BuildLines(), "\n")
check("export header has loot flag and install", lines:match("^V|2|[%d%.]+|%d|%d+|1|(%x+)"), db.install)
check("export loot line", lines:find("L|c|3273|1454|0|Kolkar Stormer|The Barrens|The Crossroads||12|normal||3", 1, true) ~= nil, true)
check("export item line", lines:find("I|c|3273|1454|0|2589|2|3|0", 1, true) ~= nil, true)
check("export vendor item line", lines:find("N|3489|2320|10|1|-1|0", 1, true) ~= nil, true)
check("export quest line", lines:find("Q|870|The Forgotten Pools|", 1, true) ~= nil, true)
SlashCmdList["WOWFAH"]("loot off")
check("loot off stops the export", table.concat(ns.BuildLines(), "\n"):find("\nL|", 1, true), nil)
lootWindow = { { id = 2589, name = "Linen Cloth", qty = 1, src = { creature(3273, 500), 1 } } }
fire("LOOT_OPENED"); fire("LOOT_CLOSED")
check("loot off stops recording", row(db.lootSrc, key)[8], "3")
SlashCmdList["WOWFAH"]("loot on")

-- ---- the data layer every view reads from ----
local base = #ns.Events()
check("events parsed once and reused", ns.Events() == ns.Events(), true)
local t0 = now + 5000
local saveNow = now
now = t0
ns.AddEvent("sale", 3860, "Mithril Bar", 10, 10000, 50, 500, 9500, 777001)
ns.AddEvent("purchase", 2589, "Linen Cloth", 40, 800, 0, 0, 800, 0)
ns.AddEvent("expired", 2589, "Linen Cloth", 20, 0, 30, 0, 0, 777002)
ns.AddEvent("posted", 2589, "Linen Cloth", 20, 600, 30, 0, 0, 777003)
check("cache refreshed by a new event", #ns.Events(), base + 4)
local s = ns.Summarise(t0 - 1, false)
check("period sales", s.sales, 10000)
check("period profit is sales minus cut, lost deposits and purchases", s.profit, 10000 - 500 - 30 - 800)
check("period counts", s.nSales .. "/" .. s.nBought .. "/" .. s.failed .. "/" .. s.posted, "1/1/1/1")
local items = ns.ByItem(t0 - 1, false)
check("items sorted by profit", items[1].name .. ">" .. items[2].name, "Mithril Bar>Linen Cloth")
check("item profit", items[1].profit, 9500)
check("item loss counts purchases and lost deposits", items[2].profit, -830)
check("item quantities", items[1].sold .. "/" .. items[2].boughtQty, "10/40")
local days = ns.ByDay(30, false)
check("thirty days", #days, 30)
check("today is last and holds today's profit", days[30].profit, ns.Summarise(days[30].day, false).profit)
check("days are a day apart", days[30].day - days[29].day, 86400)
local chars = ns.ByCharacter(0)
check("by character", chars[1].char, "Thrall-ForeverPvE1")
check("recent leaves out posted rows", ns.Recent(1, false)[1].kind, "expired")
check("recent by kind", ns.Recent(1, false, "sale")[1].name, "Mithril Bar")
check("recent search", #ns.Recent(nil, false, nil, "mithril") >= 1 and ns.Recent(1, false, nil, "MITHRIL")[1].name, "Mithril Bar")
check("recent search with no match", #ns.Recent(nil, false, nil, "zzzz"), 0)
ns.onlyThisCharacter = true
check("this character only still counts this character", ns.Summarise(t0 - 1).sales, 10000)
ns.charKey = "Someone-Else"
check("and leaves other characters out", ns.Summarise(t0 - 1).sales, 0)
ns.charKey, ns.onlyThisCharacter = "Thrall-ForeverPvE1", nil
check("coins fall back to plain text without the game's coin icons", ns.Coins(12345), "1g 23s 45c")
check("negative coins", ns.Coins(-250), "-2s 50c")
now = saveNow
-- the bundled libraries at least parse
for _, f in ipairs({ "Libs/LibStub/LibStub.lua", "Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua",
  "Libs/LibDataBroker-1.1/LibDataBroker-1.1.lua", "Libs/LibDBIcon-1.0/LibDBIcon-1.0.lua" }) do
  check(f .. " parses", loadfile(f) ~= nil, true)
end
for line in toc:gmatch("[^\r\n]+") do
  if line:match("%.lua$") then check(line .. " exists", io.open((line:gsub("\\", "/"))) ~= nil, true) end
end

-- ---- opening the ledger without commands ----
check("minimap button setting exists", type(db.minimap), "table")
check("welcome shown once", db.welcomed, true)
check("addon list entry opens the ledger", type(WowfahLedger_OnAddonCompartmentClick), "function")
WowfahLedger_OnAddonCompartmentClick("WowfahLedger", "LeftButton")
WowfahLedger_OnAddonCompartmentClick("WowfahLedger", "RightButton")
SlashCmdList["WOWFAH"]("minimap")
check("minimap button can be hidden", db.minimap.hide, true)
SlashCmdList["WOWFAH"]("minimap")
check("and shown again", db.minimap.hide, false)
check("today line", ns.TodayLine():match("^Today: profit ") ~= nil, true)
fire("AUCTION_HOUSE_SHOW"); fire("MAIL_SHOW")

-- ---- gold in and out: a scripted day, which must add up to the change in the purse ----
local purse = 500000
GetMoney = function() return purse end
local function gold(change) purse = purse + change; fire("PLAYER_MONEY") end
local function heading(cat)
  local c = ns.MoneyTotals("session")[cat]
  return c and (c.inn .. "/" .. c.out) or "0/0"
end
local PIT = Enum.PlayerInteractionType
fire("MAIL_CLOSED"); fire("AUCTION_HOUSE_CLOSED")      -- left open by the checks above
now = now + 10
fire("PLAYER_MONEY")
check("the first reading only sets the starting point", next(ns.MoneyTotals("session")), nil)
fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", PIT.Merchant)
gold(1500)
check("selling to a vendor", heading("vendor_sell"), "1500/0")
gold(-200)
check("buying from a vendor", heading("vendor_buy"), "0/200")
RepairAllItems()
gold(-800)
check("repair all", heading("repair"), "0/800")
RepairAllItems(true)
repairMode = true
gold(-60)
repairMode = false
check("repairing one piece", heading("repair"), "0/860")
fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", PIT.Merchant)
gold(40)
check("gold that lands just after the vendor closes still counts as the vendor", heading("vendor_sell"), "1540/0")
now = now + 10
fire("QUEST_TURNED_IN", 123, 0, 2500)
gold(2500)
check("quest gold, told before it arrives", heading("quest"), "2500/0")
now = now + 10
gold(700)
check("gold with no reason yet", heading("other"), "700/0")
fire("QUEST_TURNED_IN", 124, 0, 700)
check("quest gold, told after it arrived", heading("quest"), "3200/0")
check("and taken back out of other", heading("other"), "0/0")
now = now + 10
fire("LOOT_OPENED"); gold(37); fire("LOOT_CLOSED")
check("coin from a corpse", heading("loot"), "37/0")
now = now + 10
gold(12); fire("CHAT_MSG_MONEY", "hidden")
check("a share of group coin", heading("loot"), "49/0")
now = now + 10
fire("TAXIMAP_OPENED"); TakeTaxiNode(3); fire("TAXIMAP_CLOSED")
now = now + 4
gold(-110)
check("a flight", heading("flight"), "0/110")
now = now + 10
fire("TRAINER_SHOW"); BuyTrainerService(1); gold(-5000); fire("TRAINER_CLOSED")
check("training", heading("train"), "0/5000")
now = now + 10
fire("TRADE_SHOW"); gold(-400); fire("TRADE_CLOSED"); gold(90)
check("a trade, both ways", heading("trade"), "90/400")
now = now + 10
fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", PIT.Banker)
C_Bank.PurchaseBankTab(); gold(-10000)
check("a bank tab", heading("bank"), "0/10000")
now = now + 10
fire("ACCOUNT_MONEY"); gold(-20000)
check("gold put in the account bank is moved, not spent", heading("transfer"), "0/20000")
fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", PIT.Banker)
now = now + 10
gold(5)
check("what cannot be placed is other", heading("other"), "5/0")
local view = ns.MoneyView("session")
check("in, out and moved add up to the change in the purse", view.inTotal - view.outTotal + view.moved, purse - 500000)
check("largest income first", view.income[1].label, "Quests")
check("largest spending first", view.spending[1].label, "Bank")
check("other is a sliver of the total", view.otherShare < 0.01, true)
check("today holds the same as the sitting", ns.MoneyView(ns.StartOfDay(now)).net, view.net)
check("nothing before today", ns.MoneyView(0).net, view.net)
check("the list of changes, newest first", ns.MoneyLog(nil, 1)[1].cat, "other")
check("changes under one heading", #ns.MoneyLog("repair"), 2)
local mlines = table.concat(ns.BuildLines(), "\n")
check("upload carries a line per day, character and heading", mlines:match("\nY|%d+|Thrall%-ForeverPvE1|quest|3200|0") ~= nil, true)
check("gold in chat", ns.MoneyLine("session", "This sitting"):match("^This sitting: ") ~= nil, true)
SlashCmdList["WOWFAH"]("gold")
-- the panel
local panel = ns._overlay.panel()
check("the gold panel is on for a new install", panel ~= nil and panel:IsShown(), true)
check("panel: net for today", panel.net.text, (view.net >= 0 and "+" or "") .. ns.FormatMoney(view.net))
check("panel: first line is what came in", panel.lines[1].name.text, "In")
check("panel: then the largest heading", panel.lines[2].name.text, "  Quests")
local shown = 0
for _, l in ipairs(panel.lines) do if l:IsShown() then shown = shown + 1 end end
check("panel: never more lines than it has room for", shown <= 9, true)
panel.onOnMouseUp(panel, "LeftButton")
check("panel: a click moves to the next period", panel.period.text, "7 DAYS")
panel.onOnMouseUp(panel, "RightButton")
check("panel: right-click folds it to one line", panel.lines[1]:IsShown(), false)
panel.onOnMouseUp(panel, "RightButton")
ns.OverlayCommand("")
check("/wowfah overlay hides it", panel:IsShown(), false)
ns.OverlayCommand("scale 3")
check("scale is kept sensible", db.overlay.scale, 1.6)
ns.OverlayCommand("")
check("and shows it again", panel:IsShown(), true)
SlashCmdList["WOWFAH"]("overlay lock")
check("the typed command reaches the panel", db.overlay.locked, true)
SlashCmdList["WOWFAH"]("overlay unlock")
fire("PLAYER_REGEN_DISABLED")
check("hidden in a fight", panel:IsShown(), false)
fire("PLAYER_REGEN_ENABLED")
check("back after it", panel:IsShown(), true)
check("settings: one list for both screens", #ns.SETTINGS, 10)

-- write the saved file the way the game would, for the website's parser tests
local function dump(v, indent)
  if type(v) == "table" then
    local out = { "{\n" }
    local n = #v
    for i = 1, n do out[#out + 1] = indent .. "\t" .. dump(v[i], indent .. "\t") .. ", -- [" .. i .. "]\n" end
    local keys = {}
    for k in pairs(v) do if not (type(k) == "number" and k >= 1 and k <= n) then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do out[#out + 1] = indent .. '\t["' .. tostring(k) .. '"] = ' .. dump(v[k], indent .. "\t") .. ",\n" end
    out[#out + 1] = indent .. "}"
    return table.concat(out)
  elseif type(v) == "string" then return string.format("%q", v)
  else return tostring(v) end
end
local f = io.open("tests/fixture_WowfahLedger.lua", "w")
f:write("\nWowfahLedgerDB = " .. dump(WowfahLedgerDB, "") .. "\n")
f:close()
local c = io.open("tests/fixture_export.txt", "w"); c:write(code); c:close()

-- ---- gold through the mailbox and the auction house (after the saved file is written: these add ledger rows) ----
now = now + 20
inbox = {
  { subject = "Auction successful: Mithril Bar", money = 9500, invoice = { type = "seller", name = "Mithril Bar", bid = 10000, buyout = 10000, deposit = 0, cut = 500, count = 1 } },
  { subject = "hello", sender = "Bob", money = 300 },
  { subject = "for you", sender = "Thrall", money = 1000 },
  { subject = "parcel", sender = "Bob", cod = 250, item = { id = 2589, name = "Linen Cloth", count = 1 } },
}
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
TakeInboxMoney(1); gold(9500)
check("gold from a sale", heading("ah_sale"), "9500/0")
fire("MAIL_INBOX_UPDATE")
TakeInboxMoney(2); gold(300)
check("gold a player sent", heading("mail"), "300/0")
fire("MAIL_INBOX_UPDATE")
TakeInboxMoney(3); gold(1000)
check("gold from your own character is moved", heading("transfer"), "1000/20000")
fire("MAIL_INBOX_UPDATE")
TakeInboxItem(4, 1); gold(-250)
check("paying for a parcel", heading("mail"), "300/250")
sendMoney = 2000
SendMail("Bob"); gold(-2030)
check("gold sent to a player", heading("mail"), "300/2250")
check("and its postage", heading("postage"), "0/30")
sendMoney = 500
SendMail("Thrall"); gold(-530)
check("gold sent to your own character is moved", heading("transfer"), "1000/20500")
sendMoney = 0
SendMail("Bob"); gold(-30)
check("a letter costs only postage", heading("postage"), "0/90")
fire("MAIL_CLOSED")
now = now + 10
fire("AUCTION_HOUSE_SHOW")
C_AuctionHouse.PostItem({ id = 3860, name = "Mithril Bar" }, 2, 1, nil, 12000); gold(-150)
check("a deposit", heading("ah_dep"), "0/150")
now = now + 10
gold(-900)
check("a purchase", heading("ah_buy"), "0/900")
fire("AUCTION_HOUSE_CLOSED")
local posted = db.postings[#db.postings]
check("a posting says whose it is", posted:match("|Thrall%-ForeverPvE1$") ~= nil, true)
ns.charKey = "Alt-ForeverPvE1"
check("another character's mail does not use it up", ns.TakePosting("Mithril Bar", 1, 12000), 0)
ns.charKey = "Thrall-ForeverPvE1"
check("its own character's does", ns.TakePosting("Mithril Bar", 1, 12000), 3860)
local all = ns.MoneyView("session")
check("the whole day still adds up", all.inTotal - all.outTotal + all.moved, purse - 500000)
fire("PLAYER_LOGOUT")
check("the sitting is kept across a reload", db.session and db.session.char, "Thrall-ForeverPvE1")
-- ---- posting: what came back, the list beside the auction house, the mailbox note, the sold notice ----
ns.InvalidateData()
ns.AddEvent("posted", 4306, "Silk Cloth", 20, 4000, 40, 0, 0, 880001)
ns.AddEvent("expired", 4306, "Silk Cloth", 20, 0, 40, 0, 0, 880001)
ns.AddEvent("posted", 4306, "Silk Cloth", 20, 4000, 40, 0, 0, 880002)
ns.AddEvent("expired", 4306, "Silk Cloth", 20, 0, 40, 0, 0, 880002)
ns.AddEvent("posted", 4306, "Silk Cloth", 20, 4000, 40, 0, 0, 880003)
ns.AddEvent("cancelled", 4306, "Silk Cloth", 20, 0, 40, 0, 0, 880003)
local silk
for _, u in ipairs(ns.Unsold()) do if u.id == 4306 then silk = u end end
check("unsold: counts what came back", silk and silk.failed, 3)
check("unsold: and the deposits that went with it", silk and silk.lost, 120)
check("unsold: never sold in three tries", silk and silk.advice, "Stop posting it: never sold in 3 tries")
check("record line", ns.RecordLine(4306), "posted 3, sold 0, 3 came back, 1s 20c in deposits lost")
WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 300, 240, 30 }, [3860] = { 1090, 1000, 42 } } }
ns.AddEvent("sale", 4306, "Silk Cloth", 20, 5000, 0, 250, 4750, 880004)
for _, u in ipairs(ns.Unsold()) do if u.id == 4306 then silk = u end end
check("unsold: with a price list, relist near the lowest listed", silk.advice, "Relist near 2s 40c, the lowest listed")
C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 3 or 0 end
C_Container.GetContainerItemInfo = function(_, slot)
  return ({ { itemID = 4306, stackCount = 20, quality = 1 }, { itemID = 3860, stackCount = 5, quality = 1 }, { itemID = 3860, stackCount = 1, quality = 1, isBound = true } })[slot]
end
local bagNow = ns.BagItems(true)
check("bags: every slot read, bound ones marked", #bagNow .. " " .. tostring(bagNow[3].bound), "3 true")
local planNow = ns.BagPlan(bagNow)
check("bags: where to find one of them", planNow.rows[1].bag .. ":" .. planNow.rows[1].slot, "0:1")
local offered
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
AuctionHouseFrame = frame()
AuctionHouseFrame.SetPostItem = function(_, where) offered = where end
fire("AUCTION_HOUSE_SHOW")
local pp = WowfahLedgerDB.postPanel
check("the posting list is on at the auction house", pp, true)
check("clicking a line puts the item in the sell box", ns._offer(planNow.rows[1]) and (offered.bag .. ":" .. offered.slot), "0:1")
check("no bag slot, nothing offered", ns._offer({ id = 1 }), false)
-- ---- without the tab library the list is a panel beside the auction house, closed with x and reopened by command ----
check("no tab library: the list is a side panel", ns._postTabbed(), false)
ns.ShowPostPanel(false)
check("the side panel can be closed", WowfahLedgerDB.postPanel, false)
ns.ShowPostPanel(true)
check("and opened again", WowfahLedgerDB.postPanel, true)
check("how many things are worth posting", ns.PostCount(), 2)

-- ---- the bank: remembered from the last time it was open ----
Enum.BankType = { Character = 0, Account = 2 }
C_Bank.FetchPurchasedBankTabData = function(kind) return kind == 0 and { { ID = 6 }, { ID = 7 } } or { { ID = 12 } } end
local bankSlots = { [6] = { { itemID = 4306, stackCount = 40, quality = 1 }, { itemID = 3860, stackCount = 3, quality = 1, isBound = true } },
  [7] = { { itemID = 4306, stackCount = 10, quality = 1 }, { itemID = 7001, stackCount = 2, quality = 0 } },
  [12] = { { itemID = 3860, stackCount = 8, quality = 1 } } }
local bagSlots, bagInfo = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo
C_Container.GetContainerNumSlots = function(bag) return bankSlots[bag] and 2 or bagSlots(bag) end
C_Container.GetContainerItemInfo = function(bag, slot) if bankSlots[bag] then return bankSlots[bag][slot] end return bagInfo(bag, slot) end
check("bank: nothing known before it has been opened", #ns.BankItems(), 0)
fire("BANKFRAME_OPENED")
local inBank, mineAt, sharedAt = ns.BankItems()
local function held(place, id) for _, it in ipairs(inBank) do if it.place == place and it.id == id then return it.qty end end end
check("bank: every tab is read and stacks are added up", held("bank", 4306), 50)
check("bank: bound things are left out", held("bank", 3860), nil)
check("bank: the account bank is kept apart", held("account bank", 3860), 8)
check("bank: when it was seen", mineAt == time() and sharedAt == time(), true)
bankSlots[6][1].stackCount = 20
fire("BAG_UPDATE_DELAYED")
check("bank: changes are seen while it is open", select(1, held("bank", 4306)) == nil and 0 or (function() inBank = ns.BankItems(); return held("bank", 4306) end)(), 30)
fire("BANKFRAME_CLOSED")
bankSlots[6][1].stackCount = 1
fire("BAG_UPDATE_DELAYED")
inBank = ns.BankItems()
check("bank: and not read once it is shut", held("bank", 4306), 30)
local bankPlan = ns.BagPlan(inBank)
check("bank: plan rows say where the thing is", bankPlan.rows[1].place ~= nil, true)
check("bank: one line for the posting list", ns.BankLine():match("^2 more things in your bank would leave ") ~= nil, true)
local saved = WowfahLedgerDB.bank.chars[ns.charKey]
check("bank: stored under this character", saved.free[4306], 30)
ns.charKey = "Alt-ForeverPvE1"
inBank = ns.BankItems()
check("bank: another character sees only the account bank", #inBank .. " " .. inBank[1].place, "1 account bank")
ns.charKey = "Thrall-ForeverPvE1"
C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo = bagSlots, bagInfo
check("row icon: an item row has one, a heading does not", tostring(ns.RowIcon({ id = 4306 })) .. " " .. tostring(ns.RowIcon({ head = true, id = 4306 })), "nil nil")
C_Item.GetItemIconByID = function(id) return 130000 + id end
check("row icon: from the game", ns.RowIcon({ id = 4306 }), 134306)
check("row icon: a craft shows what it makes", ns.RowIcon({ id = 99, out = 3860 }), 133860)

inbox = {
  { subject = "Auction successful: Silk Cloth", money = 4750, invoice = { type = "seller", name = "Silk Cloth", bid = 5000, buyout = 5000, deposit = 0, cut = 250, count = 20 } },
  { subject = "Auction expired: Mithril Bar", item = { id = 3860, name = "Mithril Bar", count = 5 } },
  { subject = "hello", sender = "Bob", money = 5 },
}
local waiting = ns.MailWaiting()
check("mailbox: sales waiting", waiting.sales .. " " .. waiting.gold, "1 4750")
check("mailbox: what came back", waiting.back, 1)
check("mailbox: in words", ns.MailLine():match("^Waiting here: 1 sale worth ") ~= nil, true)
inbox = {}
check("mailbox: nothing to say about an empty inbox", ns.MailLine(), "")
fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Silk Cloth.")
check("a sale shows a notice", ns._toast() and ns._toast().text.text, "Silk Cloth. The gold is in your mail")
WowfahLedgerDB.soldAlert = false
local before = ns.soldCount
fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Silk Cloth.")
check("and can be switched off", ns.soldCount, before)
WowfahLedgerDB.soldAlert = nil
-- ---- looking an item up: search, the card, week change, history and the profit sum ----
local names = { [4306] = "Silk Cloth", [3860] = "Mithril Bar", [2589] = "Linen Cloth", [7078] = "Essence of Fire" }
C_Item.GetItemInfo = function(id) local n = names[id]; if n then return n, nil, 1, nil, nil, nil, nil, nil, nil, nil, ({ [4306] = 150, [3860] = 500 })[id] end end
WowfahPrices = { at = time() - 600, house = "EU PvP Horde",
  p = { [4306] = { 300, 240, 30, 250 }, [3860] = { 1090, 1000, 42, 1200 }, [7078] = { 50000, 30000, 12 }, [2589] = { 20, 18, 900, 20 } },
  h = { [4306] = { 250, 260, 255, 270, 280, 300 } } }
ns._lookup.reset()
local m4, _, _, _, was4 = ns.SitePrice(4306)
check("price list: the week-ago price comes fourth", was4, 250)
check("price list: no week-ago price, nothing returned", select(5, ns.SitePrice(7078)), nil)
check("week change: up", (ns.WeekChange(4306)), 20)
check("week change: down", (ns.WeekChange(3860)), -9)
check("week change: level", ns.WeekText((ns.WeekChange(2589))), "level this week")
check("week change in words", ns.WeekText(20), "up 20% this week")
check("week change: unknown", ns.WeekChange(7078), nil)
local _, lo, hi = ns.PriceHistory(4306)
check("history for your own items: low and high", lo .. " " .. hi, "250 300")
check("no history for the rest", ns.PriceHistory(3860), nil)
local found = ns.FindItems("cloth")
check("search: by part of a name, best seller first", #found .. " " .. found[1].id, "2 2589")
check("search: an exact name wins", ns.FindItems("silk cloth")[1].id, 4306)
check("search: too short to search", #ns.FindItems("s"), 0)
WowfahPrices.n = { [9999] = "Arcanite Bar", [4306] = "Silk Cloth" }
WowfahPrices.p[9999] = { 400000, 390000, 5 }
ns._lookup.reset()
check("search: names from the Sync app, for items the game has not loaded", ns.FindItems("arcanite")[1].id, 9999)
check("search: and the name is shown as written", ns.FindItems("arcanite")[1].name, "Arcanite Bar")
WowfahPrices.n, WowfahPrices.p[9999] = nil, nil
ns._lookup.reset()
check("a link picks its item", ns.LookupQuery("|cffffffff|Hitem:3860::::|h[Mithril Bar]|h|r"), 3860)
check("and it is remembered", WowfahLedgerDB.lookups[1], 3860)
local function cardLine(id, label)
  for _, l in ipairs(ns.ItemCard(id)) do if l.label == label then return l end end
end
check("card: market price", cardLine(3860, "Market").amount, "10s 90c")
check("card: week change", cardLine(3860, "This week").amount, "-9%")
check("card: advice", cardLine(3860, "Best: auction") ~= nil, true)
check("card: no history, so it points at the site", cardLine(3860, "History") ~= nil, true)
check("card: history where there is some", cardLine(4306, "14 days").amount, "2s 50c to 3s 0c")
check("card: your own record", cardLine(4306, "Your record") ~= nil, true)
check("money as typed: gold and silver", ns.ParseMoney("12g 50s"), 125000)
check("money as typed: a plain number is gold", ns.ParseMoney("1.5"), 15000)
check("money as typed: rubbish is nothing", ns.ParseMoney("abc"), 0)
local flip = ns.Flip(3860, 800, 10)
check("profit sum: what you keep", flip.keep, math.floor(1090 * 0.95) * 10)
check("profit sum: profit", flip.profit, math.floor(1090 * 0.95) * 10 - 8000)
check("profit sum: break even", flip.breakEven, math.ceil(800 / 0.95))
ns.LookupPaid(800, 10)
check("card: the profit sum appears once a price is typed", cardLine(3860, "Profit").amount, ns.FormatMoney(flip.profit))
ns.LookupPaid(0, 1)
check("card: and goes when it is cleared", cardLine(3860, "Profit"), nil)
WowfahLedgerDB.tips = true
local tipLabels = {}
for _, l in ipairs(ns.ItemLines(4306)) do tipLabels[l[1]] = l[2] end
check("tooltip: week change", tipLabels["Price"], "up 20% this week")
check("tooltip: 14 day range", tipLabels["14 days"] ~= nil, true)
-- crafts: the whole profession, what pays and sells first
local recipes = {
  [501] = { name = "Bolt of Silk Cloth", outputItemID = 7078, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = { { reagents = { { itemID = 4306 } }, quantityRequired = 4, required = true } } },
  [502] = { name = "Mithril Thing", outputItemID = 3860, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = { { reagents = { { itemID = 7078 } }, quantityRequired = 1, required = true } } },
  [503] = { name = "Mystery", outputItemID = 2589, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = { { reagents = { { itemID = 99999 } }, quantityRequired = 1, required = true } } },
}
C_TradeSkillUI = { GetAllRecipeIDs = function() return { 501, 502, 503 } end, GetRecipeInfo = function() return { learned = true } end,
  GetRecipeSchematic = function(id) return recipes[id] end }
local crafts = ns.CraftList()
check("crafts: every recipe is listed", #crafts, 3)
check("crafts: the one that pays first", crafts[1].name, "Bolt of Silk Cloth")
check("crafts: its profit", crafts[1].profit, 50000 * 0.95 - 4 * 300)
check("crafts: a loss is shown as a loss", crafts[2].profit < 0, true)
check("crafts: a material without a price goes last", crafts[3].missing, 1)
fire("TRADE_SKILL_SHOW")
check("card: what it costs to craft", cardLine(7078, "To craft").amount, "12s 0c each")
-- the window: tabs by name, the last one remembered, the note when there is no price list
if not (WowfahLedgerWindow and WowfahLedgerWindow.IsShown and WowfahLedgerWindow:IsShown()) then ns.ToggleUI() end
ns.ShowTab("Crafts")
check("the window remembers its tab", WowfahLedgerDB.tab, "Crafts")
ns.ShowTab("Prices")
check("tabs can be opened by name", WowfahLedgerDB.tab, "Prices")
ns._lookup.reset()
ns.LookupQuery("cloth")
ns.ShowTab("Prices")

-- ---- gold an hour and a daily target ----
local secs0 = ns.SessionSeconds()
local afk = false
UnitIsAFK = function() return afk end
afk = true; fire("PLAYER_FLAGS_CHANGED", "player")
now = now + 1000
afk = false; fire("PLAYER_FLAGS_CHANGED", "player")
check("time away is not counted", ns.SessionSeconds(), secs0)
now = now + 3600
local rate = ns.SessionRate()
check("gold an hour over the time played", rate and math.floor(rate + 0.5), math.floor(ns.MoneyView("session").net * 3600 / ns.SessionSeconds() + 0.5))
check("no target, no progress", ns.GoalProgress(), nil)
WowfahLedgerDB.goal = 100000
local done, net, goal = ns.GoalProgress()
check("target: never below nothing or above all", done >= 0 and done <= 1, true)
check("target: what it is", goal, 100000)
WowfahLedgerDB.overlay.period = 2
ns.RefreshOverlay()
check("panel: today shows the share of the target", panel.side.text:match("%% of 10g 0s 0c$") ~= nil, true)
WowfahLedgerDB.overlay.period = 1
ns.RefreshOverlay()
check("panel: this sitting shows gold an hour", panel.side.text:match(" an hour$") ~= nil, true)
WowfahLedgerDB.goal = nil
local t = { 1, 2, 3, 4, 5, 6, 7 }
ns.Trim(t, 3)
check("trim keeps the newest", table.concat(t, ","), "5,6,7")

-- ---- reading one item's listings: the ladder, a price to post at, the memory behind the graph ----
do
  local L = ns.Ladder({ { price = 500, qty = 20 }, { price = 480, qty = 5 }, { price = 500, qty = 10 }, { price = 900, qty = 3 }, { price = 0, qty = 9 } })
  check("ladder: cheapest first, equal prices merged", #L.steps .. " " .. L.steps[1].price .. " " .. L.steps[2].qty, "3 480 30")
  check("ladder: how many are listed", L.total, 38)
  check("ladder: the step to beat", L.base.price, 480)
  local bait = ns.Ladder({ { price = 100, qty = 1 }, { price = 480, qty = 40 }, { price = 500, qty = 60 } })
  check("ladder: a lone listing far under the rest is set aside", (bait.outlier and bait.outlier.price) .. " " .. bait.base.price, "100 480")
  local crash = ns.Ladder({ { price = 100, qty = 30 }, { price = 480, qty = 40 } })
  check("ladder: a real stack at a low price is the market, not a mistake", crash.outlier == nil and crash.base.price, 100)
  local mine = ns.Ladder({ { price = 480, qty = 5, mine = true }, { price = 500, qty = 9 } })
  check("ladder: your own listing at the bottom is known as yours", mine.baseMine, true)
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 520, 480, 30, 500 }, [3860] = { 1090, 1000, 42 }, [7078] = { 50000, 30000, 0.2 } } }
  local s1 = ns.Suggest(4306, L)
  check("suggest: one copper under the lowest", s1.price .. " " .. s1.duration, "479 2")
  check("suggest: yours already lowest, so match it", ns.Suggest(4306, mine).price, 480)
  check("suggest: the lone low listing is named", ns.Suggest(4306, bait).why:match("ignoring a lone listing") ~= nil, true)
  check("suggest: nothing listed, the market price", ns.Suggest(4306, ns.Ladder({})).price, 520)
  check("suggest: slow sellers get the longest time", ns.Suggest(7078, ns.Ladder({})).duration, 3)
  check("suggest: far under the market is said", ns.Suggest(4306, ns.Ladder({ { price = 200, qty = 50 } })).underMarket, 520)
  check("suggest: no listings and no price list, nothing to go on", ns.Suggest(424242, ns.Ladder({})), nil)
  -- the memory: one point an hour, the newest twenty four kept
  WowfahLedgerDB.seen, WowfahLedgerDB.seenCount = nil, nil
  ns.Remember(4306, 480, now)
  ns.Remember(4306, 470, now + 60)
  check("memory: one point an hour, the newest", #ns.Memory(4306) .. " " .. ns.Memory(4306)[1].p, "1 470")
  for i = 1, 30 do ns.Remember(4306, 400 + i, now + i * 3600) end
  local mem = ns.Memory(4306)
  check("memory: twenty four points at most, oldest dropped", #mem .. " " .. mem[#mem].p, "24 430")
  check("memory: one short line of text an item", type(WowfahLedgerDB.seen[4306]), "string")
  local series, label = ns.GraphSeries(4306)
  check("graph: what you have seen, when the Sync app brings no history", #series .. " " .. tostring(label:match("lowest seen$") ~= nil), "24 true")
  WowfahPrices.h = { [4306] = { 250, 260, 255, 270 } }
  series, label = ns.GraphSeries(4306)
  check("graph: the synced days come first", #series .. " " .. label, "4 4 days, market")
  check("graph: nothing to draw for one point", ns.GraphSeries(3860), nil)
  local xy, lo, hi = ns.GraphXY({ 10, 30, 20 }, 100, 50, 0)
  check("graph: points spread across the box", xy[1][1] .. " " .. xy[2][1] .. " " .. xy[3][1] .. " " .. xy[1][2] .. " " .. xy[2][2], "0 50 100 0 50")
  check("graph: a level line sits mid height", (ns.GraphXY({ 5, 5 }, 100, 50, 0))[1][2], 25)

  -- the game, faked: one commodity in bag 0 slot 1, three listings, a posting that wants confirming once
  local sent, posted = {}, {}
  Enum.ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 }
  ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = 4306, name = "Silk Cloth" } end }
  C_AuctionHouse.GetItemKeyFromItem = function(loc) return { itemID = loc.id } end
  C_AuctionHouse.GetItemCommodityStatus = function() return 2 end
  local equipment = {}
  C_AuctionHouse.GetItemKeyInfo = function(key) return { isEquipment = equipment[key.itemID] or false } end
  C_AuctionHouse.SendSearchQuery = function(key) sent[#sent + 1] = key.itemID end
  C_AuctionHouse.SendSellSearchQuery = function(key) sent[#sent + 1] = "by item " .. key.itemID end
  local timers = {}
  C_Timer = C_Timer or {}
  local realAfter = C_Timer.After
  C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
  C_AuctionHouse.GetNumCommoditySearchResults = function() return 3 end
  local listed = { { unitPrice = 480, quantity = 5, numOwnerItems = 0 }, { unitPrice = 500, quantity = 30, numOwnerItems = 30 }, { unitPrice = 900, quantity = 3 } }
  C_AuctionHouse.GetCommoditySearchResultInfo = function(_, i) return listed[i] end
  C_AuctionHouse.GetCommoditySearchResultsQuantity = function() return 38 end
  C_AuctionHouse.GetAvailablePostCount = function() return 20 end
  C_AuctionHouse.CalculateCommodityDeposit = function(_, d, q) return d * q end
  local confirmNext = true
  C_AuctionHouse.PostCommodity = function(loc, d, q, each) if confirmNext then return true end posted[#posted + 1] = { d, q, each } return false end
  C_AuctionHouse.ConfirmPostCommodity = function(loc, d, q, each) posted[#posted + 1] = { d, q, each } end
  local got
  check("look at: a commodity is asked for with the ordinary search, as the game does", ns.LookAt({ id = 4306, bag = 0, slot = 1 }, function(l, w) got = { l, w } end) and sent[1], 4306)
  check("look at: nothing is read before the game answers", got, nil)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3860)
  check("look at: another item's results are not ours", got, nil)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
  check("look at: the listings arrive as a ladder", got and (#got[1].steps .. " " .. got[1].base.price .. " " .. tostring(got[1].steps[2].mine)), "3 480 true")
  local w = got[2]
  check("deposits for the three lengths", table.concat(ns.Deposits(w, 10), ","), "10,20,30")
  local sum = ns.SellSum(w, 10, 479, 2)
  check("sell sum: what you keep and the deposit", sum.keep .. " " .. sum.deposit, math.floor(4790 * 0.95) .. " 20")
  check("posting outside a click is refused", select(2, ns.PostNow(w, 10, 479, 2)), "posting needs a click")
  check("and nothing reached the game", #posted, 0)
  check("a click posts; the game may ask for it again", ns.PostNow(w, 10, 479, 2, true), "confirm")
  check("the second press confirms", ns.PostNow(w, 10, 479, 2, true) .. " " .. #posted .. " " .. posted[1][3], "posted 1 479")
  confirmNext = false
  check("with no confirmation asked, one press is one auction", ns.PostNow(w, 5, 470, 3, true) .. " " .. #posted, "posted 2")
  check("a bad price posts nothing", ns.PostNow(w, 5, 0, 3, true), nil)
  C_AuctionHouse.IsThrottledMessageSystemReady = function() return false end
  check("the game busy: nothing is sent and it says so", select(2, ns.PostNow(w, 5, 470, 3, true)):match("still busy") ~= nil and #posted, 2)
  C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
  -- gear: the game answers a by-item search only for a key with no item level and no suffix, and files the listings under it
  equipment[4306] = true
  C_AuctionHouse.GetItemCommodityStatus = function() return 1 end
  C_AuctionHouse.GetItemKeyFromItem = function(loc) return { itemID = loc.id, itemLevel = 20, itemSuffix = 5 } end
  C_AuctionHouse.SendSellSearchQuery = function(key) sent[#sent + 1] = "by item " .. key.itemID .. " level " .. key.itemLevel .. " suffix " .. key.itemSuffix end
  local gearRows = { { buyoutAmount = 500, quantity = 1, auctionID = 1, itemKey = { itemID = 4306, itemSuffix = 7 } },
    { buyoutAmount = 900, quantity = 1, auctionID = 2, itemKey = { itemID = 4306, itemSuffix = 5 } } }
  C_AuctionHouse.GetNumItemSearchResults = function(key) return key.itemLevel == 0 and key.itemSuffix == 0 and #gearRows or 0 end
  C_AuctionHouse.GetItemSearchResultInfo = function(_, i) return gearRows[i] end
  local gear
  ns.LookAt({ id = 4306, bag = 0, slot = 1 }, function(l, w) gear = { l, w } end)
  check("look at: equipment is asked for by item, with the level and suffix cleared", sent[#sent], "by item 4306 level 0 suffix 0")
  check("look at: the item's own key is left as it was", gear == nil and ns._want().key.itemLevel, 20)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4306, itemLevel = 0, itemSuffix = 0 })
  check("look at: gear listings are read under the cleared key", gear and gear[1].total, 1)
  check("look at: the same version is what the price is set against", gear[1].base.price .. " " .. tostring(gear[1].versions), "900 same")
  gearRows[2].itemKey.itemSuffix = 9
  ns.LookAt({ id = 4306, bag = 0, slot = 1 }, function(l, w) gear = { l, w } end)
  fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4306, itemLevel = 0, itemSuffix = 0 })
  check("look at: with only other versions listed, they are shown and marked", gear[1].total .. " " .. gear[1].versions, "2 other")
  local plainRows, kind = ns.SameVersion({ { price = 5, suffix = 0 }, { price = 6 } }, 0)
  check("versions: an item with none is left alone", #plainRows .. " " .. tostring(kind), "2 nil")
  check("gear is known by its class when the game has no key info yet", (function()
    local keep = C_AuctionHouse.GetItemKeyInfo
    C_AuctionHouse.GetItemKeyInfo = function() return nil end
    local old = GetItemInfoInstant
    GetItemInfoInstant = function(id) return id, "Weapon", "Mace", "", 1, id == 4569 and 2 or 7 end
    local out = tostring(ns.IsGear(4569)) .. " " .. tostring(ns.IsGear(2589))
    GetItemInfoInstant, C_AuctionHouse.GetItemKeyInfo = old, keep
    return out
  end)(), "true false")
  equipment[4306] = nil
  C_AuctionHouse.GetItemCommodityStatus = function() return 2 end
  C_AuctionHouse.GetItemKeyFromItem = function(loc) return { itemID = loc.id } end
  C_AuctionHouse.SendSellSearchQuery = function(key) sent[#sent + 1] = "by item " .. key.itemID end
  local late
  timers = {}
  ns.LookAt({ id = 4306, bag = 0, slot = 1 }, function(l) late = l == nil and "no answer" or "answered" end)
  timers[#timers]()
  check("look at: no answer in time is reported, never left waiting", late, "no answer")
  C_Timer.After = realAfter
  fire("AUCTION_HOUSE_CLOSED")
  check("closing the auction house forgets the item", ns._want(), nil)
  WowfahPrices.h = nil
end

-- ---- My auctions: are yours still the cheapest, and one press to cancel ----
do
  local asked, cancelled = {}, {}
  local answers = {}
  C_Timer = C_Timer or {}
  local realAfter = C_Timer.After
  C_Timer.After = function(_, fn) end                       -- the pause between look-ups: the test moves the line on by hand
  C_AuctionHouse.SendSearchQuery = function(key) asked[#asked + 1] = key.itemID end
  C_AuctionHouse.MakeItemKey = function(id) return { itemID = id } end
  C_AuctionHouse.GetNumCommoditySearchResults = function(id) return #(answers[id] or {}) end
  C_AuctionHouse.GetCommoditySearchResultInfo = function(id, i) return answers[id][i] end
  C_AuctionHouse.CancelAuction = function(id) cancelled[#cancelled + 1] = id end
  C_AuctionHouse.CanCancelAuction = function(id) return id ~= 903 end
  ns.ClearLooks()
  ns.ownedNow = { [901] = { id = 4306, name = "Silk Cloth", qty = 20, each = 500, left = 7200, key = { itemID = 4306 } },
    [902] = { id = 3860, name = "Mithril Bar", qty = 5, each = 1000, left = 600, key = { itemID = 3860 } },
    [903] = { id = 3860, name = "Mithril Bar", qty = 2, each = 1200, left = 600, key = { itemID = 3860 } },
    [904] = { id = 2589, name = "Linen Cloth", qty = 9, each = 20, left = 600, sold = true } }
  check("my auctions: what has sold comes first", ns.MyAuctionRows()[1].state .. " " .. ns.MyAuctionRows()[1].name, "sold Linen Cloth")
  check("my auctions: nothing is claimed about the rest before a check", ns.MyAuctionRows()[2].state, nil)
  local up, collected = 0, 0
  for _, r in ipairs(ns.MyAuctionRows()) do if r.state == "collected" then collected = collected + 1 else up = up + 1 end end
  check("my auctions: every auction is listed", up, 4)
  check("my auctions: sales collected in the last two days are listed after them", collected > 0 and ns.MyAuctionRows()[#ns.MyAuctionRows()].state, "collected")
  local ticks = 0
  check("check prices: one look-up an item, not one an auction", ns.CheckAuctions(function() ticks = ticks + 1 end), 2)
  check("check prices: one search at a time", #asked, 1)
  answers[4306] = { { unitPrice = 480, quantity = 5, numOwnerItems = 0 }, { unitPrice = 500, quantity = 20, numOwnerItems = 20 } }
  answers[3860] = { { unitPrice = 1000, quantity = 5, numOwnerItems = 5 }, { unitPrice = 1200, quantity = 2, numOwnerItems = 2 } }
  local first = asked[1]
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", first)
  local n, busy = ns._looks()
  check("check prices: the answer frees the line", ticks .. " " .. tostring(busy == nil), "1 true")
  ns.LookKey(1, { itemID = 1 }, function() end)             -- the pause is over: the next goes out
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", asked[#asked - 1] == first and asked[#asked] or asked[#asked - 1])
  ns.ClearLooks()
  checked = ns._checked()
  checked["4306:0"] = checked["4306:0"] or { other = 480 }
  checked["3860:0"] = checked["3860:0"] or {}
  local rows = ns.MyAuctionRows()
  check("my auctions: beaten comes after sold, with a price to relist at", rows[2].name .. " " .. rows[2].state .. " " .. rows[2].relist, "Silk Cloth beaten 479")
  check("my auctions: only yours listed", rows[3].state, "alone")
  check("cancel: not without a click", select(2, ns.CancelNow(901)), "cancelling needs a click")
  check("cancel: one press, one auction", ns.CancelNow(901, true) .. " " .. #cancelled .. " " .. cancelled[1], "cancelled 1 901")
  check("cancel: the game's refusal is passed on", ns.CancelNow(903, true), nil)
  check("and nothing more was cancelled", #cancelled, 1)

  C_Timer.After = realAfter
  WowfahLedgerDB.shop = nil
end

-- ---- buying: sums over the listings, the purchase calls, lists priced in one request ----
do
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 520, 480, 30, 500 }, [3860] = { 1090, 1000, 42 }, [2589] = { 20, 18, 900 } },
    n = { [4306] = "Silk Cloth", [3860] = "Mithril Bar", [2589] = "Linen Cloth" } }
  ns._lookup.reset()
  local L = ns.Ladder({ { price = 400, qty = 25 }, { price = 480, qty = 10 }, { price = 450, qty = 50, mine = true }, { price = 600, qty = 100 } })
  local cost, got, top = ns.BuyCost(L, 40)
  check("buying 40: cheapest first, your own left out", cost .. " " .. got .. " " .. top, (25 * 400 + 10 * 480 + 5 * 600) .. " 40 600")
  check("buying more than is listed", select(2, ns.BuyCost(ns.Ladder({ { price = 400, qty = 3 } }), 40)), 3)
  check("quick pick: everything under the market price", table.concat({ ns.QtyUnder(L, 520) }, " "), "35 " .. (25 * 400 + 10 * 480))
  check("price mark: cheap, usual and dear", table.concat({ (ns.PriceMark(400, 520)), (ns.PriceMark(520, 520)), (ns.PriceMark(700, 520)) }, " "), "cheap usual dear")
  check("price mark: by how much", select(2, ns.PriceMark(390, 520)), -25)
  check("price mark: nothing to compare with", ns.PriceMark(400, nil), nil)
  local items = ns.Ladder({ { price = 900, qty = 1, auctionID = 71 }, { price = 700, qty = 1, auctionID = 72 }, { price = 650, qty = 1, auctionID = 73, mine = true } })
  check("single items: the listings to buy, cheapest first, yours left out", #items.listings .. " " .. items.listings[1].auctionID, "2 72")

  -- the purchase of stackable goods: ask, hear the quote, confirm. Never without a click.
  local started, confirmed, bids, heard = {}, {}, {}, {}
  local money = 100000
  GetMoney = function() return money end
  C_AuctionHouse.StartCommoditiesPurchase = function(id, qty) started[#started + 1] = id .. ":" .. qty end
  C_AuctionHouse.ConfirmCommoditiesPurchase = function(id, qty) confirmed[#confirmed + 1] = id .. ":" .. qty end
  C_AuctionHouse.CancelCommoditiesPurchase = function() end
  C_AuctionHouse.PlaceBid = function(id, amount) bids[#bids + 1] = id .. ":" .. amount end
  local function hear(what, a, b) heard[#heard + 1] = what .. " " .. tostring(a) .. " " .. tostring(b) end
  check("buy: not without a click", select(2, ns.BuyStart(4306, 40, nil, hear)), "buying needs a click")
  check("buy: nothing reached the game", #started, 0)
  check("buy: a click asks the game for its price", ns.BuyStart(4306, 40, true, hear) .. " " .. started[1], "asking 4306:40")
  check("buy: nothing can be confirmed before the game has quoted", select(2, ns.BuyConfirm(true)), "there is no price from the game to confirm")
  fire("COMMODITY_PRICE_UPDATED", 420, 16800)
  check("buy: the quote is heard", heard[1], "quoted 420 16800")
  check("buy: confirming needs its own click", select(2, ns.BuyConfirm()), "buying needs a click")
  check("buy: and nothing was bought yet", #confirmed, 0)
  money = 100
  check("buy: not enough gold is said, and nothing is sent", select(2, ns.BuyConfirm(true)):match("^You do not have") ~= nil and #confirmed, 0)
  money = 100000
  check("buy: the second click buys exactly what was quoted", ns.BuyConfirm(true) .. " " .. confirmed[1], "confirming 4306:40")
  fire("COMMODITY_PURCHASE_SUCCEEDED")
  check("buy: success is heard", heard[2], "bought 40 16800")
  check("buy: the deal is over", ns._deal(), nil)
  ns.BuyStart(4306, 5, true, hear)
  fire("COMMODITY_PRICE_UPDATED", 400, 2000)
  ns.BuyConfirm(true)
  fire("COMMODITY_PURCHASE_FAILED")
  check("buy: a refusal is heard", heard[#heard]:match("^failed The game refused") ~= nil, true)
  check("buy one listing: not without a click", select(2, ns.BuyListing(items.listings[1])), "buying needs a click")
  check("buy one listing: one press, one item, at its buyout", ns.BuyListing(items.listings[1], true, hear) .. " " .. bids[1], "bidding 72:700")
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 99)
  check("buy one listing: another auction's news is not ours", ns._deal() ~= nil, true)
  fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 72)
  check("buy one listing: bought", heard[#heard], "bought 1 700")

  -- the search column
  WowfahLedgerDB.bought = nil
  check("buy search: nothing typed and nothing looked at yet", select(2, ns.BuySearch("")) .. " " .. #ns.BuySearch(""), "recent 0")
  check("buy search: by part of a name", ns.BuySearch("cloth")[1].id, 2589)
  check("buy search: a link", ns.BuySearch("|Hitem:3860::::|h[Mithril Bar]|h")[1].id, 3860)

  -- lists
  WowfahLedgerDB.lists, WowfahLedgerDB.shop, WowfahLedgerDB.listAt = nil, { { id = 2589, qty = 5, name = "Linen Cloth" } }, nil
  local lists = ns.Lists()
  check("lists: the single list of 0.16 is kept as the first list", #lists .. " " .. lists[1].items[1].id, "1 2589")
  check("lists: a new one, named", ns.ListNew("Raid night").name .. " " .. select(2, ns.Lists()), "Raid night 2")
  check("lists: add by name", ns.ListAdd("silk", 30).id, 4306)
  check("lists: add again adds to the count", ns.ListAdd("Silk Cloth", 10).qty, 40)
  check("lists: add by link", ns.ListAdd("|Hitem:3860::::|h[Mithril Bar]|h", 4).id, 3860)
  check("lists: an unknown name is refused", select(2, ns.ListAdd("zzzz")):match("^No item called that") ~= nil, true)
  C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
  C_Container.GetContainerItemInfo = function() return { itemID = 4306, stackCount = 12, quality = 1 } end
  WowfahLedgerDB.bank = { chars = {}, account = { at = time(), free = { [4306] = 8 }, junk = {} } }
  check("held: bags and the remembered bank", table.concat({ ns.Held(4306) }, " "), "20 12 8")
  local rows = ns.ListView()
  check("lists: have and need", rows[1].have .. " " .. rows[1].need .. " " .. tostring(rows[1].priced), "20 20 nil")
  -- one request prices every line
  local asked
  C_AuctionHouse.MakeItemKey = function(id) return { itemID = id } end
  C_AuctionHouse.SearchForItemKeys = function(keys) asked = #keys end
  C_AuctionHouse.GetBrowseResults = function() return { { itemKey = { itemID = 4306 }, minPrice = 400, totalQuantity = 15 }, { itemKey = { itemID = 999 }, minPrice = 1, totalQuantity = 1 } } end
  local ok
  check("price list: one request for the whole list", ns.ListPrice(function(v) ok = v end) and asked, 2)
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  local total, short, known
  rows, total, short, known = ns.ListView()
  check("price list: answered", ok, true)
  check("price list: lowest, mark, and the cost of what is still needed", rows[1].low .. " " .. rows[1].mark .. " " .. rows[1].cost, "400 cheap 8000")
  check("price list: short of stock is said", tostring(rows[1].short) .. " " .. short, "true 2")
  check("price list: a line with nothing listed", tostring(rows[2].low) .. " " .. tostring(rows[2].priced), "nil true")
  check("price list: the total", total .. " " .. known, "8000 2")
  check("buy next: the first line that needs buying and is listed", ns.ListNext().id, 4306)
  ns.ListBought(4306, 15)
  rows = ns.ListView()
  check("bought for the list: on its way by mail, so not asked for twice", rows[1].mail .. " " .. rows[1].need, "15 5")
  C_Container.GetContainerItemInfo = function() return { itemID = 4306, stackCount = 27, quality = 1 } end
  rows = ns.ListView()
  check("and once it is in the bags the mail count is dropped", rows[1].mail .. " " .. rows[1].have .. " " .. rows[1].need, "0 35 5")
  ns.ListRemove(1)
  check("lists: remove a line", #select(1, ns.ListView()), 1)
  ns.ListDelete(2)
  check("lists: delete a list", #ns.Lists(), 1)
  ns.ListDelete(1)
  check("lists: there is always one", #ns.Lists(), 1)
  WowfahLedgerDB.lists = nil
  check("a recipe's materials go on the list", ns.CraftToList({ name = "Bolt of Silk", reagents = { { id = 4306, qty = 4 }, { id = 3860, qty = 1 } } }, 3),
    "Added 2 materials for Bolt of Silk to the list Shopping list.")
  check("times the number of crafts", ns.Lists()[1].items[1].qty .. " " .. ns.Lists()[1].items[2].qty, "12 3")
  WowfahLedgerDB.lists, WowfahLedgerDB.bank, WowfahLedgerDB.bought = nil, nil, nil
end

-- ---- the price list has to be for this character's auction house ----
do
  check("this character's house, named as the website names it", (ns.CharHouse()), "EU PvP Horde")
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 520, 480, 30, 500 } } }
  check("the right house: prices are used", (ns.SitePrice(4306)), 520)
  WowfahPrices = { at = time() - 600, house = "EU Normal Alliance", p = { [4306] = { 520, 480, 30, 500 } } }
  check("another house: said, with both names", table.concat({ ns.HouseMismatch() }, " | "), "EU Normal Alliance | EU PvP Horde")
  check("another house: its prices are not used", ns.SitePrice(4306), nil)
  check("another house: the reason is given in a line", ns.NoPricesWhy(), "Prices are for EU Normal Alliance, not this character.")
  WowfahPrices = { at = time() - 600, house = "EU PvP Blackwater", p = { [4306] = { 520, 480, 30, 500 } } }
  check("the neutral house of the same ruleset is fine", ns.HouseMismatch() == nil and (ns.SitePrice(4306)), 520)
  WowfahPrices = { at = time() - 600, p = { [4306] = { 520, 480, 30, 500 } } }
  check("a list that names no house is taken as it is", (ns.SitePrice(4306)), 520)
  -- live prices are kept for ten minutes
  ns.NoteLive(4306, 470, 90)
  check("live price: known just after the game said it", table.concat({ ns.LivePrice(4306) }, " "), "470 90 0")
  ns.NoteLive(3860, nil, 0)
  check("live price: nothing listed is also knowledge", tostring(ns.LiveKnown(3860)) .. " " .. tostring((ns.LivePrice(3860))), "true nil")
  now = now + 700
  check("live price: forgotten after ten minutes", ns.LiveKnown(4306), false)
  now = now - 700
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 520, 480, 30, 500 }, [3860] = { 1090, 1000, 42 }, [2589] = { 20, 18, 900 } },
    n = { [4306] = "Silk Cloth", [3860] = "Mithril Bar", [2589] = "Linen Cloth" } }
end

-- ---- sell-through: the market's, from sales a day and what was last seen listed; and your own, from the ledger ----
do
  local kept = WowfahPrices
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 520, 480, 30, 500 }, [3860] = { 1090, 1000, 42 }, [7078] = { 50000, 30000, 0 } } }
  ns.NoteLive(4306, 470, 90)
  check("sell-through: sold a day against sold plus listed", table.concat({ ns.SellThrough(4306) }, " "), "25 90 30")
  local function line(id, label) for _, l in ipairs(ns.ItemLines(id)) do if l[1] == label then return l[2] end end end
  local function card(id, label) for _, l in ipairs(ns.ItemCard(id)) do if l.label == label then return l.amount end end end
  check("sell-through: in the tooltip, as an estimate", line(4306, "Sell-through"), "about 25%, 90 listed")
  check("sell-through: on the Prices tab", card(4306, "Sell-through"), "about 25%")
  check("sell-through: nothing said for an item never seen listed", ns.SellThrough(2589), nil)
  check("sell-through: nor a line for it", line(2589, "Sell-through"), nil)
  ns.NoteLive(3860, nil, 0)
  check("sell-through: none listed and it sells, all of it goes", (ns.SellThrough(3860)), 100)
  ns.NoteLive(7078, nil, 0)
  check("sell-through: none listed and none sold says nothing", ns.SellThrough(7078), nil)
  now = now + 700
  check("sell-through: the count outlasts the ten-minute live price", tostring(ns.LiveKnown(4306)) .. " " .. tostring((ns.SellThrough(4306))), "false 25")
  now = now + 86400
  check("sell-through: a count over a day old is dropped", ns.SellThrough(4306), nil)
  now = now - 86400 - 700
  WowfahPrices = nil
  check("sell-through: nothing without the Sync list", ns.SellThrough(4306), nil)
  WowfahPrices = kept
  -- your own: by quantity, once three auctions have finished
  ns.AddEvent("posted", 2997, "Bolt of Woolen Cloth", 10, 2000, 20, 0, 0, 990001)
  ns.AddEvent("sale", 2997, "Bolt of Woolen Cloth", 10, 2000, 0, 100, 1900, 990001)
  ns.AddEvent("posted", 2997, "Bolt of Woolen Cloth", 10, 2000, 20, 0, 0, 990002)
  ns.AddEvent("sale", 2997, "Bolt of Woolen Cloth", 6, 1200, 0, 60, 1140, 990002)
  check("your sell-through: not said on two finished auctions", ns.OwnSellThrough(2997), nil)
  ns.AddEvent("posted", 2997, "Bolt of Woolen Cloth", 4, 800, 8, 0, 0, 990003)
  ns.AddEvent("expired", 2997, "Bolt of Woolen Cloth", 4, 0, 8, 0, 0, 990003)
  check("your sell-through: counted in items, not auctions", table.concat({ ns.OwnSellThrough(2997) }, " "), "80 16 20")
  check("your sell-through: in the tooltip", line(2997, "Your sell-through"), "16 of 20 sold, 80%")
  check("your sell-through: on the Prices tab", card(2997, "Your sell-through"), "80%")
  check("your sell-through: nothing for an item you never posted", ns.OwnSellThrough(7078), nil)
end

-- ---- deals from a whole-house read ----
do
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 520, 480, 30, 500 }, [3860] = { 1090, 1000, 42 }, [2589] = { 20, 18, 900 }, [7078] = { 50000, 30000, 0.2 } },
    n = { [4306] = "Silk Cloth", [3860] = "Mithril Bar", [2589] = "Linen Cloth", [7078] = "Essence of Fire" } }
  ns._lookup.reset()
  local items = {}
  ns.ScanAdd(items, 4306, 20, 6000)          -- 300 each
  ns.ScanAdd(items, 4306, 10, 2500)          -- 250 each: the new low
  ns.ScanAdd(items, 4306, 5, 1250)           -- 250 again
  ns.ScanAdd(items, 4306, 1, 0)              -- bid only: no price
  check("scan: lowest price each, how many at it, how many in all", items[4306].low .. " " .. items[4306].qtyLow .. " " .. items[4306].qty, "250 15 35")
  ns.ScanAdd(items, 3860, 5, 5000)           -- 1000 each against a market of 1090: not a deal
  ns.ScanAdd(items, 7078, 1, 20000)          -- far under market, but it rarely sells
  ns.ScanAdd(items, 99999, 1, 5)             -- no market price
  local deals = ns.ScanDeals(items)
  check("deals: only what is well under market and sells daily", #deals .. " " .. deals[1].id, "1 4306")
  check("deals: how far under, and the profit each after the cut", deals[1].off .. " " .. deals[1].profit .. " " .. deals[1].qty, "52 " .. (math.floor(520 * 0.95) - 250) .. " 15")
  -- the read itself: asked on a click, read in steps, at most every fifteen minutes
  local rows = {}
  for i = 1, 6000 do rows[i] = { 4306, 10, 2600 } end
  rows[6000] = { 2589, 100, 500 }
  local asked = 0
  C_AuctionHouse.ReplicateItems = function() asked = asked + 1 end
  C_AuctionHouse.GetNumReplicateItems = function() return #rows end
  C_AuctionHouse.GetReplicateItemInfo = function(i) local r = rows[i + 1]; return "n", 1, r[2], 1, true, 1, "", 0, 0, r[3], 0, nil, nil, "Somebody", nil, 0, r[1], true end
  local steps = {}
  C_Timer = C_Timer or {}
  local realAfter = C_Timer.After
  C_Timer.After = function(_, fn) steps[#steps + 1] = fn end
  WowfahLedgerDB.scanAt = nil
  check("scan: not without a click", select(2, ns.StartScan()), "a scan needs a click")
  local ticks, finished = 0, nil
  check("scan: a click asks the game once", ns.StartScan(true, function() ticks = ticks + 1 end, function(l) finished = l end) .. " " .. asked, "asked 1")
  check("scan: a second press while one runs is refused", select(2, ns.StartScan(true)), "A scan is already running.")
  fire("REPLICATE_ITEM_LIST_UPDATE")
  check("scan: read a part at a time, not all at once", ticks .. " " .. tostring(finished == nil), "1 true")
  while #steps > 0 do table.remove(steps, 1)() end
  check("scan: every auction read", finished and (finished.auctions .. " " .. finished.items[4306].qty), "6000 59990")
  check("scan: what it read counts as live prices", (ns.LivePrice(2589)), 5)
  check("scan: the game's fifteen minutes are respected", select(2, ns.StartScan(true)):match("^The game allows one scan every 15 minutes") ~= nil, true)
  now = now + 16 * 60
  check("scan: and then it is allowed again", ns.ScanWait(), 0)
  now = now - 16 * 60
  C_Timer.After = realAfter
  local seen = false
  for k in pairs(finished.items[4306]) do if k ~= "low" and k ~= "qtyLow" and k ~= "qty" then seen = true end end
  check("scan: nothing but prices and counts is kept", seen, false)
end

-- ---- with the tab library: a real auction house tab, whose page is the posting list ----
do
  local made, selected = {}, nil
  local lib = { DoesIDExist = function(_, id) return made[id] ~= nil end,
    CreateTab = function(_, id, page, text, header) made[id] = { page = page, text = text, header = header } end,
    SetSelected = function(_, id) selected = id; made[id].page:Show() end }
  LibStub = function(name, silent) if name == "LibAHTab-1-0" then return lib end end
  local ns3 = {}
  for file in toc:gmatch("\n([%w_]+%.lua)") do assert(loadfile(file))("WowfahLedger", ns3) end
  ns3.frame.onOnEvent(ns3.frame, "ADDON_LOADED", "WowfahLedger")
  ns3.frame.onOnEvent(ns3.frame, "PLAYER_LOGIN")
  AuctionHouseFrame = frame()
  ns3.frame.onOnEvent(ns3.frame, "AUCTION_HOUSE_SHOW")
  local tab = made.WowfahLedger
  check("tab library: a tab called wowfah is made", tab and tab.text, "wowfah")
  check("tab library: the list is its page, not a side panel", ns3._postTabbed(), true)
  ns3.frame.onOnEvent(ns3.frame, "AUCTION_HOUSE_SHOW")
  local n = 0
  for _ in pairs(made) do n = n + 1 end
  check("tab library: made once however often the auction house opens", n, 1)
  ns3.ShowPostPanel(true)
  check("tab library: asking for the list opens the tab", selected, "WowfahLedger")
  check("tab library: the page shows what came back unsold", tab.page.side ~= nil and tab.page.side[1].text ~= nil, true)
  local box = tab.page.sell
  check("tab library: the page has a sell box", box ~= nil, true)
  check("tab library: five pages behind the buttons", #tab.page.navs .. " " .. tab.page.current, "5 Sell")
  tab.page.navs[5].onOnClick(tab.page.navs[5])
  check("tab library: Deals opens", tab.page.current, "Deals")
  tab.page.navs[4].onOnClick(tab.page.navs[4])
  check("tab library: My auctions opens", tab.page.current .. " " .. tostring(tab.page.pages["My auctions"].shown), "My auctions true")
  tab.page.navs[2].onOnClick(tab.page.navs[2])
  check("tab library: Buy opens and the other closes", tostring(tab.page.pages.Buy.shown) .. " " .. tostring(tab.page.pages["My auctions"].shown), "true false")
  tab.page.navs[3].onOnClick(tab.page.navs[3])
  check("tab library: Lists opens", tab.page.current, "Lists")
  -- the Buy page: pick an item, see the verdict, buy with two presses
  local buyPage = tab.page.pages.Buy
  local card = buyPage.card
  card.qty.GetText = function(self) return self.text end
  C_AuctionHouse.GetNumCommoditySearchResults = function() return 3 end
  ns3.ClearLooks()
  tab.page.ShowBuy(4306, "Silk Cloth", 12, false)
  check("buy page: opens on the item with the quantity asked for", tab.page.current .. " " .. card.title.text .. " " .. card.qty.text, "Buy Silk Cloth 12")
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
  check("buy page: the verdict against the market", card.verdict.text:match("^Cheap today") ~= nil or card.verdict.text:match("usual") ~= nil or card.verdict.text:match("^Dear") ~= nil, true)
  check("buy page: what the quantity costs", card.sum.text:match("^12 cost ") ~= nil or card.sum.text:match("^5 cost ") ~= nil, true)
  local started3, confirmed3 = 0, 0
  C_AuctionHouse.StartCommoditiesPurchase = function() started3 = started3 + 1 end
  C_AuctionHouse.ConfirmCommoditiesPurchase = function() confirmed3 = confirmed3 + 1 end
  C_AuctionHouse.CancelCommoditiesPurchase = function() end
  GetMoney = function() return 10000000 end
  card.buy.onOnClick(card.buy)
  check("buy page: the first press only asks for a price", started3 .. " " .. confirmed3, "1 0")
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_PRICE_UPDATED", 480, 5760)
  check("buy page: the button turns to Confirm with the quote shown", card.buy.label.text .. " " .. tostring(card.status.text:match("^The game quotes") ~= nil), "Confirm true")
  card.buy.onOnClick(card.buy)
  check("buy page: the second press buys", confirmed3, 1)
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_PURCHASE_SUCCEEDED")
  check("buy page: and says so", card.status.text:match("^Bought 12 for ") ~= nil, true)
  tab.page.navs[1].onOnClick(tab.page.navs[1])
  for _, e in ipairs({ box.qty, box.gold, box.silver, box.copper }) do e.GetText = function(self) return self.text end end
  local bags = { { itemID = 4306, stackCount = 20, quality = 1 }, { itemID = 3860, stackCount = 5, quality = 1 } }
  C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end
  C_Container.GetContainerItemInfo = function(_, slot) return bags[slot] end
  ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot, id = bags[slot] and bags[slot].itemID or 0, name = "x" } end }
  box.qty:SetText("77"); box.gold:SetText("9")
  ns3.SellPick(tab.page, { id = 4306, name = "Silk Cloth", qty = 20, bag = 0, slot = 1 })
  check("sell box: picking an item clears what was there", box.qty.text .. "|" .. box.gold.text, "|")
  check("sell box: what is already known shows at once", box.facts.text:match("^market ") ~= nil, true)
  check("sell box: it says it is reading", box.ladder[1].text, "Reading the listings")
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
  check("sell box: the price is filled in as gold, silver and copper", box.gold.text .. "|" .. box.silver.text .. "|" .. box.copper.text, "|4|79")
  check("sell box: how many, everything that can be posted", box.qty.text, "20")
  check("sell box: the listings are shown", box.ladder[1].text:match("x5") ~= nil and box.ladder[2].text:match("yours") ~= nil, true)
  check("sell box: why that price", box.why.text:match("^Price: one copper under the lowest listed") ~= nil, true)
  box.lengths[1].onOnClick(box.lengths[1])
  local marked = 0
  for d = 1, 3 do if box.lengths[d].label.text:match("^" .. ({ "2 hours", "8 hours", "24 hours" })[d]) then marked = marked + 1 end end
  check("sell box: three lengths, each with its deposit", marked .. " " .. tostring(box.lengths[1].label.text:match("hours  ") ~= nil), "3 true")
  check("sell box: what you keep is worked out", box.keep.text:match("^If it sells you keep ") ~= nil, true)
  box.copper:SetText("50"); box.copper.onOnTextChanged(box.copper, true)
  check("sell box: typing a coin changes the price", box.values.each, 450)
  box.post.onOnClick(box.post)
  check("sell box: the Post button posts", box.status.text, "Posted 20 at 4s 50c each.")
  -- the stack is gone but another of the same item is left: the box stays on it, ready to post again
  bags[1] = { itemID = 4306, stackCount = 7, quality = 1 }
  ns3.frame.onOnEvent(ns3.frame, "BAG_UPDATE_DELAYED")
  check("post again: the same item, with what is left", box.item.id .. " " .. box.item.qty, "4306 7")
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
  box.post.onOnClick(box.post)
  check("post again: a second press posts again", box.status.text:match("^Posted ") ~= nil, true)
  -- none left: on to the next thing worth posting
  bags[1] = nil
  bags = { [2] = bags[2] }
  ns3.frame.onOnEvent(ns3.frame, "BAG_UPDATE_DELAYED")
  check("post again: nothing left, so the next item is opened", box.item and box.item.id, 3860)
  check("the length chosen earlier is still chosen on the next item", box.duration .. " " .. tostring(WowfahLedgerDB.sellLength), "1 1")
  -- a quantity that was typed stays for the next post of the same item
  bags = { { itemID = 4306, stackCount = 20, quality = 1 } }
  C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
  ns3.SellPick(tab.page, { id = 4306, name = "Silk Cloth", qty = 20, bag = 0, slot = 1 })
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
  box.qty:SetText("3"); box.qty.onOnTextChanged(box.qty, true)
  box.post.onOnClick(box.post)
  bags[1].stackCount = 17
  ns3.frame.onOnEvent(ns3.frame, "BAG_UPDATE_DELAYED")
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
  check("post again: the quantity you chose is kept, not the whole stack", box.qty.text, "3")
  -- the pricing pressed last is used for the next item too, the way the length is
  ns3.SellPick(tab.page, { id = 4306, name = "Silk Cloth", qty = 17, bag = 0, slot = 1 })
  check("sell box: the last item's quick prices are not offered before this one's arrive", box.picks[3].pick, false)
  box.picks[3].onOnClick(box.picks[3])
  check("sell box: a quick price pressed too early says so and sets nothing", box.gold.text .. box.silver.text .. box.copper.text .. " " .. tostring(box.status.text:match("^There is nothing") ~= nil), " true")
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
  box.picks[3].onOnClick(box.picks[3])
  check("usual pricing: Match sets the lowest price and is remembered", box.silver.text .. box.copper.text .. " " .. tostring(WowfahLedgerDB.sellPick), "480 match")
  ns3.SellPick(tab.page, { id = 4306, name = "Silk Cloth", qty = 17, bag = 0, slot = 1 })
  ns3.frame.onOnEvent(ns3.frame, "COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
  check("usual pricing: the next item is priced that way with no press", box.silver.text .. box.copper.text .. " " .. tostring(box.why.text:match("^Match, your usual pricing") ~= nil), "480 true")
  box.picks[3].onOnClick(box.picks[3])
  check("usual pricing: pressing it again stops it", WowfahLedgerDB.sellPick, nil)
  -- the game says nothing: the box is still filled from what is known, and can post
  do
    local waits, keepAfter = {}, C_Timer.After
    C_Timer.After = function(_, fn) waits[#waits + 1] = fn end
    ns3.SellPick(tab.page, { id = 4306, name = "Silk Cloth", qty = 17, bag = 0, slot = 1 })
    for _, fn in ipairs(waits) do fn() end
    C_Timer.After = keepAfter
    check("no answer: it says so", box.ladder[1].text .. " " .. box.ladder[2].text, "The game has not answered. Click the item again to retry.")
    check("no answer: the quantity and a price are filled in all the same", box.qty.text ~= "" and (box.gold.text .. box.silver.text .. box.copper.text) ~= "", true)
    check("no answer: the price is called a guide, and Post has what it needs", tostring(box.why.text:match("this is a guide") ~= nil) .. " " .. tostring(box.want ~= nil), "true true")
  end
  -- no price list (the addon was just reinstalled): the list still shows what can be sold, and says why prices are missing
  local keptPrices = WowfahPrices
  WowfahPrices = nil
  bags = { { itemID = 4306, stackCount = 20, quality = 1 }, { itemID = 3860, stackCount = 5, quality = 1 }, { itemID = 7001, stackCount = 9, quality = 0 }, { itemID = 2589, stackCount = 3, quality = 1, isBound = true } }
  C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end
  local can = ns3.BagTradeable()
  check("no prices: everything tradeable is listed, most first, junk and bound left out", #can .. " " .. can[1].id .. " " .. can[1].qty, "2 4306 20")
  WowfahSyncApp = { version = "0.3.2", seen = time() }
  check("no prices: the app is set up, so they are on their way", ns3.NoPricesWhy():match("within a minute") ~= nil, true)
  WowfahSyncApp = nil
  check("no prices: no app, and posting still works", ns3.NoPricesWhy():match("You can still post") ~= nil, true)
  tab.page:Show()
  ns3.RefreshPostPanel()
  check("no prices: the tab's list is filled anyway", tab.page.lines[1].row and tab.page.lines[1].row.id, 4306)
  WowfahPrices = keptPrices
  LibStub = nil
end

-- ---- 1.0.0: listings that keep themselves current ----
do
  check("ago, to the second", ns.AgoShort(time() - 6) .. ", " .. ns.AgoShort(time()) .. ", " .. ns.AgoShort(time() - 300), "6s ago, just now, 5 min ago")
  local t = time()
  check("refresh: due ten seconds after the last read", ns.BuyMayRefresh({ id = 4306, at = t - 10 }), true)
  check("refresh: not before", ns.BuyMayRefresh({ id = 4306, at = t - 9 }), false)
  check("refresh: never while a purchase is in hand", ns.BuyMayRefresh({ id = 4306, at = t - 60, deal = true }), false)
  check("refresh: never while a number is being typed", ns.BuyMayRefresh({ id = 4306, at = t - 60, typing = true }), false)
  check("refresh: waits for other look-ups", ns.BuyMayRefresh({ id = 4306, at = t - 60, queued = 2 }) or ns.BuyMayRefresh({ id = 4306, at = t - 60, busy = {} }), false)
  check("refresh: nothing before the first answer", ns.BuyMayRefresh({ id = 4306 }), false)
  check("refresh: nothing with no item open", ns.BuyMayRefresh({ at = t - 60 }), false)
  check("price moved: fell", ns.PriceMoved(480, 420), "Lowest fell from 4s 80c to 4s 20c")
  check("price moved: rose", ns.PriceMoved(420, 480), "Lowest rose from 4s 20c to 4s 80c")
  check("price moved: unchanged says nothing", ns.PriceMoved(420, 420), nil)
  check("price moved: the last one went", ns.PriceMoved(420, nil), "The last listing has gone")
  check("price moved: listed again", ns.PriceMoved(nil, 420), "Listed again, lowest 4s 20c")
  check("deals: a read is trusted for ten minutes", tostring(ns.ScanStale(t - 599)) .. " " .. tostring(ns.ScanStale(t - 601)), "false true")

  -- a purchase the game never answers is dropped after eight seconds; a quote waiting for Confirm is not
  local said
  C_AuctionHouse.StartCommoditiesPurchase = function() end
  ns.BuyStart(4306, 5, true, function(what, why) said = what .. ": " .. tostring(why) end)
  check("buy: an unanswered request is not dropped at once", ns.BuyStale(), false)
  now = now + 9
  check("buy: after eight seconds it is, and says so", tostring(ns.BuyStale()) .. " " .. tostring(said), "true failed: The game did not give a price. Try again.")
  check("buy: nothing is left in hand", ns._deal(), nil)
  ns.BuyStart(4306, 5, true, function() end)
  fire("COMMODITY_PRICE_UPDATED", 420, 2100)
  now = now + 60
  check("buy: a quote waits for your press however long", tostring(ns.BuyStale()) .. " " .. ns._deal().state, "false quoted")
  ns.BuyCancel()

  -- the look-up line: a refresh of an item already read uses the game's refresh call, and falls back to a search
  local asked, refreshed, timers, answers = {}, {}, {}, 0
  C_Timer = C_Timer or {}
  local realAfter = C_Timer.After
  C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
  C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
  C_AuctionHouse.SendSearchQuery = function(key) asked[#asked + 1] = key.itemID end
  C_AuctionHouse.RefreshCommoditySearchResults = function(id) refreshed[#refreshed + 1] = id end
  C_AuctionHouse.RefreshItemSearchResults = function(key) refreshed[#refreshed + 1] = "item " .. key.itemID end
  C_AuctionHouse.GetNumCommoditySearchResults = function() return 1 end
  C_AuctionHouse.GetCommoditySearchResultInfo = function() return { unitPrice = 480, quantity = 5, numOwnerItems = 0 } end
  ns.ClearLooks()
  local function got() answers = answers + 1 end
  ns.LookKey(2592, { itemID = 2592 }, got, true)
  check("fresh look: an item never read before is searched for", #asked .. " " .. #refreshed, "1 0")
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
  ns.LookKey(2592, { itemID = 2592 }, got, true)
  check("fresh look: after that the game is asked to refresh, not to search again", #asked .. " " .. refreshed[1], "1 2592")
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
  check("fresh look: both were answered", answers, 2)
  check("list: no pricing by itself before half a minute, or while typing", tostring(ns.ListMayPrice(29, false)) .. " " .. tostring(ns.ListMayPrice(60, true)) .. " " .. tostring(ns.ListMayPrice(30, false)), "false false true")
  ns.LookKey(2592, { itemID = 2592 }, got, true)
  check("list: no pricing while a look-up is out", ns.ListMayPrice(60, false), false)
  check("fresh look: a third goes as a refresh", #refreshed, 2)
  timers[#timers]()                                          -- two seconds pass with no word from the game
  check("fresh look: an unanswered refresh becomes a search", #asked, 2)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
  check("fresh look: and is answered", answers, 3)
  ns.LookKey(2592, { itemID = 2592 }, got, true)
  check("fresh look: refreshes are not tried again this sitting", #asked .. " " .. #refreshed, "3 2")
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
  ns.LookKey(2592, { itemID = 2592 }, got)
  check("an ordinary look is always a search", #asked, 4)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
  ns.ClearLooks()
  C_Timer.After = realAfter
end

-- ---- 1.1.0: a price when nothing is listed, and quick prices and quantities ----
do
  local kept, oldVendor, oldStats, oldMemory = WowfahPrices, ns.VendorPrice, ns.ItemStats, ns.Memory
  local vendor, stats, memory = {}, {}, {}
  ns.VendorPrice = function(id) return vendor[id] end
  ns.ItemStats = function(id) return stats[id] end
  ns.Memory = function(id) return memory[id] or {} end
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 520, 480, 30, 500 } },
    g = { [15210] = { 42000, 1, 6 }, [15211] = { 30000, 2, 0 }, [15212] = { 30000, 2, 0 } } }
  local empty = ns.Ladder({})
  check("guide price: what it last went for here", table.concat({ ns.GuidePrice(15210) }, " "), "42000 1 6")
  check("guide price: none for an item not in it", ns.GuidePrice(4306), nil)
  local s = ns.Suggest(15210, empty)
  check("nothing listed: the last recorded price here comes first", s.price .. " " .. s.source .. " " .. tostring(s.guess) .. " " .. s.duration, "42000 recorded true 3")
  check("and says where it is from", s.why, "nothing is listed. It was last listed at about 4g 20s 0c on this auction house, 6 days ago")
  stats[15211] = { lastSale = 25000.4, lastSaleAt = time() - 3 * 86400 }
  check("your own last sale beats a figure from similar items", ns.Suggest(15211, empty).price .. " " .. ns.Suggest(15211, empty).source, "25000 sold")
  stats[15211] = nil
  memory[15211] = { { t = time() - 7200, p = 27000 } }
  check("then the lowest you last saw", ns.Suggest(15211, empty).price .. " " .. ns.Suggest(15211, empty).source, "27000 seen")
  memory[15211] = nil
  check("then similar items on this house", ns.Suggest(15211, empty).price .. " " .. ns.Suggest(15211, empty).source, "30000 similar")
  vendor[15213] = 950
  local f = ns.Suggest(15213, empty, 50)
  local floor = math.ceil((950 + 50) / 0.95) + 1
  check("last of all a floor over the vendor, called a floor", f.price .. " " .. f.source .. " " .. tostring(f.why:match("a floor, not a market price") ~= nil), math.ceil(floor * 1.5) .. " floor true")
  check("vendor floor: beats the vendor after the cut and a lost deposit", ns.VendorFloor(15213, 50) .. " " .. tostring(ns.VendorFloor(15213, 50) * 0.95 - 50 > 950), floor .. " true")
  check("nothing at all to go on: no figure is invented", ns.Suggest(15299, empty), nil)
  vendor[15212] = 40000
  local r = ns.Suggest(15212, empty, 100)
  check("a guide under the vendor is raised to beat it", r.price .. " " .. tostring(r.raised), (math.ceil(40100 / 0.95) + 1) .. " true")
  local L = ns.Ladder({ { price = 480, qty = 5 } })
  check("a live listing still decides when there is one", ns.Suggest(15210, L).price .. " " .. tostring(ns.Suggest(15210, L).guess), "479 nil")
  WowfahPrices.house = "EU Normal Alliance"
  check("guide price: not from another auction house's list", ns.GuidePrice(15210), nil)
  WowfahPrices.house = "EU PvP Horde"
  WowfahPrices.at = time() - 40 * 3600
  check("guide price: not from a stale list", ns.GuidePrice(15210), nil)
  WowfahPrices.at = time() - 600

  -- quick prices
  local wall = ns.Ladder({ { price = 400, qty = 5 }, { price = 410, qty = 2 }, { price = 430, qty = 1, mine = true }, { price = 520, qty = 60 }, { price = 900, qty = 3 } })
  local picks = {}
  for _, p in ipairs(ns.PricePicks(4306, wall)) do picks[p.key] = p.price end
  check("picks: sell fast, undercut, match, market", picks.fast .. " " .. picks.undercut .. " " .. picks.match .. " " .. picks.market, "380 399 400 520")
  check("picks: hold out goes just under the next real step up", picks.hold, 519)
  picks = {}
  for _, p in ipairs(ns.PricePicks(15210, empty)) do picks[p.key] = p.price or "none" end
  check("picks with nothing listed: worked from the guide", picks.fast .. " " .. picks.undercut .. " " .. picks.match .. " " .. picks.market .. " " .. picks.hold, "37800 none none 42000 46200")
  picks = {}
  for _, p in ipairs(ns.PricePicks(15299, empty)) do picks[#picks + 1] = tostring(p.price) end
  check("picks with nothing to go on: none has a price", table.concat(picks, " "), "nil nil nil nil nil")
  check("nudge: by a share", ns.Nudge(1000, -10) .. " " .. ns.Nudge(1000, 5), "900 1050")
  check("nudge: by a copper", ns.Nudge(1000, 0, -1) .. " " .. ns.Nudge(1000, 0, 1), "999 1001")
  check("nudge: a small price still moves, and never under one copper", ns.Nudge(4, 5) .. " " .. ns.Nudge(4, -5) .. " " .. ns.Nudge(1, -10), "5 3 1")
  check("quantity: less, more, half, double", ns.QtyStep(7, 20, "-") .. " " .. ns.QtyStep(7, 20, "+") .. " " .. ns.QtyStep(7, 20, "half") .. " " .. ns.QtyStep(7, 20, "x2"), "6 8 4 14")
  check("quantity: kept between one and what can be posted", ns.QtyStep(1, 20, "-") .. " " .. ns.QtyStep(20, 20, "+") .. " " .. ns.QtyStep(15, 20, "x2") .. " " .. ns.QtyStep(1, 20, "half") .. " " .. ns.QtyStep(3, 20, "all"), "1 20 20 1 20")
  ns.VendorPrice, ns.ItemStats, ns.Memory, WowfahPrices = oldVendor, oldStats, oldMemory, kept
end

-- ---- 1.2.0: the whole-house scan can run by itself, when asked to ----
do
  local asked, timers = 0, {}
  C_Timer = C_Timer or {}
  local realAfter = C_Timer.After
  C_Timer.After = function(secs, fn) timers[#timers + 1] = { secs, fn } end
  C_AuctionHouse.ReplicateItems = function() asked = asked + 1 end
  C_AuctionHouse.GetNumReplicateItems = function() return 0 end
  fire("AUCTION_HOUSE_CLOSED")
  ns.db.scanAt, ns.db.autoScan = nil, nil
  check("auto scan: refused unless switched on", select(2, ns.StartScan("auto")), "a scan needs a click")
  fire("AUCTION_HOUSE_SHOW")
  check("auto scan: off by default, opening the auction house asks for nothing", asked .. " " .. #timers, "0 0")
  ns.db.autoScan = true
  fire("AUCTION_HOUSE_SHOW")
  check("auto scan: on, it waits a moment after the window opens", asked .. " " .. timers[1][1], "0 3")
  timers[1][2]()
  check("auto scan: then asks the game once", asked, 1)
  check("auto scan: and comes back after the game's fifteen minutes", timers[#timers][1], 15 * 60 + 1)
  fire("AUCTION_HOUSE_CLOSED")
  timers[#timers][2]()
  check("auto scan: nothing is asked with the auction house closed", asked, 1)
  fire("AUCTION_HOUSE_SHOW")
  timers[#timers][2]()
  check("auto scan: reopened inside the fifteen minutes, it waits out the rest", asked .. " " .. tostring(timers[#timers][1] > 800), "1 true")
  fire("AUCTION_HOUSE_CLOSED")
  ns.db.autoScan, ns.db.scanAt = nil, nil
  C_Timer.After = realAfter
end

-- ---- bought on the auction house, sold to a vendor ----
do
  local oldSlots, oldInfo, oldVendor, oldShift = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, ns.VendorPrice, IsShiftKeyDown
  local bag = { { itemID = 8153, stackCount = 10 }, { itemID = 8153, stackCount = 6 }, { itemID = 2318, stackCount = 40 } }
  C_Container.GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end
  C_Container.GetContainerItemInfo = function(_, slot) return bag[slot] end
  ns.VendorPrice = function(id) return ({ [8153] = 250, [2318] = 15 })[id] end
  local function holding(id) for _, h in ipairs(ns.Holding(false)) do if h.id == id then return h end end end
  local function events(kind, id) local n = 0; for _, e in ipairs(ns.Events()) do if e.kind == kind and e.id == id then n = n + 1 end end return n end
  ns.AddEvent("purchase", 8153, "Wildvine", 20, 4000, 0, 0, 4000, 991001)
  check("vendor: bought and not sold is held", holding(8153).qty, 20)
  local before = ns.OwnSellThrough(8153)
  fire("MERCHANT_SHOW")
  bag[2] = nil                                     -- six sold to the vendor
  bag[3].stackCount = 10                           -- and thirty of something never bought at auction
  fire("MERCHANT_CLOSED")
  check("vendor: what left the bags at a vendor is recorded", events("vendor", 8153), 1)
  check("vendor: and no longer held", holding(8153).qty, 14)
  check("vendor: nothing is recorded for things not bought at auction", events("vendor", 2318), 0)
  local last = ns.Recent(1)[1]
  check("vendor: at the vendor's price, with no cut", last.kind .. " " .. last.qty .. " " .. last.gross .. " " .. last.cut, "vendor 6 1500 0")
  check("vendor: it is not an auction sale", tostring(ns.ItemStats(8153).soldQty) .. " " .. tostring(ns.OwnSellThrough(8153) == before), "0 true")
  check("vendor: the profit on each counts what the vendor paid", ns.ProfitEach(8153), 250 - 200)
  local sum
  for _, it in ipairs(ns.ByItem(0)) do if it.id == 8153 then sum = it end end
  check("vendor: and so does the item's profit", sum.profit, 1500 - 4000)
  fire("MERCHANT_SHOW")
  bag[1].stackCount = 4                            -- sold six more
  bag[1].stackCount = 10                           -- and bought them back before leaving
  fire("MERCHANT_CLOSED")
  check("vendor: sold and bought back comes to nothing", events("vendor", 8153), 1)
  fire("MERCHANT_CLOSED")
  check("vendor: a second close changes nothing", events("vendor", 8153), 1)
  check("vendor: the list says how many are not in the bags", ns.HoldingMissing(holding(8153)), 4)
  check("vendor: never more than is held", (ns.RecordVendor(8153, 500)), 14)
  check("vendor: then nothing is left to hold", holding(8153), nil)
  check("vendor: and nothing more can be marked", (ns.RecordVendor(8153, 1)), 0)
  local carried = false
  for _, l in ipairs(ns.BuildLines()) do if l:find("^E|vendor|") and l:find("|8153|", 1, true) then carried = true end end
  check("vendor: the export carries the rows", carried, true)
  C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, ns.VendorPrice, IsShiftKeyDown = oldSlots, oldInfo, oldVendor, oldShift
end

-- ---- every listing of an item, in a table of its own ----
do
  local L = ns.Ladder({ { price = 120, qty = 5 }, { price = 100, qty = 10 }, { price = 110, qty = 3, mine = true }, { price = 150, qty = 2 } })
  local rows = ns.ListingRows(L)
  check("listings: one row a price, cheapest first", #rows .. " " .. rows[1].price .. " " .. rows[4].price, "4 100 150")
  check("listings: how many you would hold by each price", rows[1].upTo .. " " .. rows[3].upTo .. " " .. rows[4].upTo, "10 15 17")
  check("listings: and what that costs", rows[1].cost .. " " .. rows[3].cost .. " " .. rows[4].cost, "1000 1600 1900")
  check("listings: your own are marked and not counted", tostring(rows[2].mine) .. " " .. rows[2].upTo, "true 10")
  check("listings: nothing listed is an empty table", #ns.ListingRows(nil), 0)
  local owner = CreateFrame("Frame")
  check("listings: the table opens for the page that asked", ns.ShowListings(owner, "Silk Cloth", L), true)
  local panel = ns._listings.panel()
  check("listings: it is shown with a row for each price", tostring(panel:IsShown()) .. " " .. #panel.data, "true 4")
  ns.UpdateListings(owner, "Silk Cloth", ns.Ladder({ { price = 90, qty = 1 } }))
  check("listings: it follows the page when the listings are read again", #panel.data .. " " .. panel.data[1].price, "1 90")
  ns.UpdateListings(CreateFrame("Frame"), "Other", L)
  check("listings: another page does not write over it", #panel.data, 1)
  local many = {}
  for i = 1, 40 do many[i] = { price = 100 + i, qty = 1 } end
  ns.UpdateListings(owner, "Silk Cloth", ns.Ladder(many))
  panel.top = 999; ns._listings.paint()
  check("listings: scrolling stops at the last page", panel.top, 40 - ns._listings.ROWS)
  check("listings: pressing the button again closes it", ns.ToggleListings(owner, "Silk Cloth", L), false)
  check("listings: closed", panel:IsShown(), false)
  ns.ShowListings(owner, "Silk Cloth", L)
  fire("AUCTION_HOUSE_CLOSED")
  check("listings: it goes when the auction house closes", panel:IsShown(), false)
end

-- ---- 1.4.0: held everywhere, item rules, how many to post, list import, list alerts, auction mail, the cancel queue ----
do
  local keptPrices, keptBank, keptLists, keptAt = WowfahPrices, WowfahLedgerDB.bank, WowfahLedgerDB.lists, WowfahLedgerDB.listAt
  local keptSlots, keptInfo = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo
  C_Timer = C_Timer or {}
  local realAfter = C_Timer.After
  local timers = {}
  C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
  local function runTimers(max) local n = 0; while #timers > 0 and n < (max or 50) do n = n + 1; table.remove(timers, 1)() end; return n end
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [4306] = { 520, 480, 6, 500 }, [3860] = { 1090, 1000, 42 }, [2589] = { 20, 18, 900 } },
    n = { [4306] = "Silk Cloth", [3860] = "Mithril Bar", [2589] = "Linen Cloth" } }

  -- what you hold, on every character
  C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
  C_Container.GetContainerItemInfo = function() return { itemID = 4306, stackCount = 12, quality = 1 } end
  WowfahLedgerDB.bank = { chars = { ["Thrall-ForeverPvE1"] = { at = time(), free = { [4306] = 8 }, junk = {} },
      ["Jaina-ForeverPvE1"] = { at = time(), free = { [4306] = 30 }, junk = {} } },
    bags = { ["Jaina-ForeverPvE1"] = { at = time(), free = { [4306] = 5 } } }, account = { at = time(), free = { [4306] = 2 }, junk = {} } }
  local list, total, away = ns.HeldEverywhere(4306)
  check("held everywhere: bags, bank, account bank and the other character", total .. " " .. away .. " " .. #list, "57 45 4")
  check("held everywhere: the other character's bags and bank are one figure", list[4].who .. " " .. list[4].qty, "Jaina 35")
  check("held everywhere: the tooltip line", ns.HeldLine(4306), "57: 12 in bags, 8 in bank, 2 in account bank, 35 on Jaina")
  check("held everywhere: nothing said when it is all in your bags", ns.HeldLine(3860), nil)
  local function line(id, label) for _, l in ipairs(ns.ItemLines(id)) do if l[1] == label then return l[2] end end end
  check("held everywhere: it is on the tooltip", line(4306, "You hold"), "57: 12 in bags, 8 in bank, 2 in account bank, 35 on Jaina")
  ns.NoteBags()
  check("held everywhere: this character's bags are remembered for the others", WowfahLedgerDB.bank.bags["Thrall-ForeverPvE1"].free[4306], 12)

  -- a rule for one item
  WowfahLedgerDB.rules, WowfahLedgerDB.sellPick = nil, "undercut"
  check("rules: none to start with", ns.Rule(4306), nil)
  check("rules: your usual pricing applies", tostring((ns.PickFor(4306))) .. " " .. tostring(select(2, ns.PickFor(4306))), "undercut false")
  ns.RuleFloor(4306, 450)
  check("rules: a price under the floor is held at it", table.concat({ tostring((ns.FloorPrice(4306, 300))), tostring(select(2, ns.FloorPrice(4306, 300))) }, " "), "450 true")
  check("rules: a price over it is left alone", table.concat({ tostring((ns.FloorPrice(4306, 600))), tostring(select(2, ns.FloorPrice(4306, 600))) }, " "), "600 false")
  check("rules: another item has no floor", (ns.FloorPrice(3860, 1)), 1)
  check("rules: the item's own pricing steps through the named prices", ns.RulePickNext(4306) .. " " .. ns.RulePickNext(4306), "fast undercut")
  check("rules: and it wins over your usual", tostring((ns.PickFor(4306))) .. " " .. tostring(select(2, ns.PickFor(4306))), "undercut true")
  for _ = 1, 4 do ns.RulePickNext(4306) end
  check("rules: after the last it follows your usual again", tostring(ns.Rule(4306).pick), "nil")
  ns.RuleFloor(4306, nil)
  check("rules: an empty rule is dropped", ns.Rule(4306), nil)
  WowfahLedgerDB.sellPick = nil

  -- how many to post
  check("quantity: what sells while a long auction is up", table.concat({ ns.SuggestQty(4306, 100, 3) }, " "), "12 6")
  check("quantity: fewer for a short one", (ns.SuggestQty(4306, 100, 1)), 3)
  check("quantity: nothing said when all of it should sell", ns.SuggestQty(3860, 20, 3), nil)
  check("quantity: nothing said for a single item", ns.SuggestQty(4306, 1, 3), nil)
  check("quantity: nothing said without a sales figure", ns.SuggestQty(99999, 50, 3), nil)

  -- lists from other addons
  WowfahLedgerDB.lists, WowfahLedgerDB.listAt = { { name = "Shopping list", items = {} } }, 1
  local added, missed, name = ns.ListImport('Raid mats^"Silk Cloth";;;;;;;;;^Mithril Bar^zzzz nothing')
  check("import: an Auctionator list, with its name", added .. " " .. missed .. " " .. name, "2 1 Raid mats")
  check("import: it is the list in view", ns.Lists()[select(2, ns.Lists())].items[1].id, 4306)
  added, missed, name = ns.ListImport("group:Cloth,i:2589,i:4306")
  check("import: a TradeSkillMaster group", added .. " " .. missed .. " " .. name, "2 0 Cloth")
  check("import: rubbish is refused", select(2, ns.ListImport("^^")):match("^That does not look like") ~= nil, true)
  check("import: nothing pasted is refused", select(2, ns.ListImport("  ")), "Paste a list first.")
  do   -- pasted text is anybody's: a huge or odd one must cost nothing and add nothing odd
    local keptL, keptA = WowfahLedgerDB.lists, WowfahLedgerDB.listAt
    local t0 = os.clock()
    local a = ns.ListImport("x^" .. string.rep(" ", 400000) .. "y^Silk Cloth")
    check("import: 400,000 spaces are cut off, not chewed through", os.clock() - t0 < 1 and a == nil or a == 0, true)
    local ids = {}
    for i = 1, 5000 do ids[i] = "i:" .. (100000 + i) end
    local added, missed = ns.ListImport("i:0,i:99999999999999999999,i:2589," .. table.concat(ids, ","))
    check("import: no more lines than a list holds, and no impossible item numbers", (added or 0) + (missed or 0) <= 60, true)
    check("list add: inf, nan and the like are not item numbers", tostring(ns.ListAdd("inf", 1)) .. tostring(ns.ListAdd("nan", 1)) .. tostring(ns.ListAdd("1e999", 1)) .. tostring(ns.ListAdd("0x10", 1)), "nilnilnilnil")
    WowfahLedgerDB.lists, WowfahLedgerDB.listAt = keptL, keptA
  end

  -- a notice when a scan finds something on your lists cheap
  WowfahLedgerDB.lists, WowfahLedgerDB.listAt = { { name = "Buy", items = { { id = 3860, qty = 10, name = "Mithril Bar" }, { id = 4306, qty = 5, name = "Silk Cloth" } } } }, 1
  local read = { at = time(), items = { [3860] = { low = 900, qtyLow = 3, qty = 40 }, [4306] = { low = 300, qtyLow = 1, qty = 9 }, [2589] = { low = 1, qtyLow = 1, qty = 1 } } }
  local alerts = ns.ListAlerts(read)
  check("list alert: only what you still need and is a tenth under market", #alerts .. " " .. alerts[1].name .. " " .. alerts[1].off, "1 Mithril Bar 17")
  local before = #chat
  check("list alert: said once", ns.ScanAlerts(read), 1)
  check("list alert: in chat, with the price", chat[#chat]:match("Mithril Bar at .- 17%% under") ~= nil and #chat == before + 1, true)
  check("list alert: not again within the hour", ns.ScanAlerts(read), 0)
  now = now + 3700
  check("list alert: again after it", ns.ScanAlerts(read), 1)
  WowfahLedgerDB.listAlert = false
  now = now + 3700
  check("list alert: never when switched off", ns.ScanAlerts(read), 0)
  WowfahLedgerDB.listAlert = nil

  -- collecting auction mail in one press
  inbox = {
    { subject = "Auction successful: Silk Cloth", money = 950, invoice = { type = "seller", name = "Silk Cloth", bid = 1000, buyout = 1000, deposit = 0, cut = 50, count = 2 } },
    { subject = "Hello", sender = "Jaina", money = 500 },
    { subject = "Auction won: Linen Cloth", item = { name = "Linen Cloth", count = 4, id = 2589 }, invoice = { type = "buyer", name = "Linen Cloth", bid = 80, buyout = 80, deposit = 0, cut = 0, count = 4 } },
    { subject = "Auction expired: Mithril Bar", item = { name = "Mithril Bar", count = 3, id = 3860 } },
  }
  fire("MAIL_SHOW")
  check("auction mail: only the auction house's are counted", (ns.AuctionMail()), 3)
  -- a player can title a mail like the auction house's and ask for payment on delivery: it is never touched
  inbox[#inbox + 1] = { subject = "Auction expired: Mithril Bar", sender = "Jaina", cod = 990000, item = { name = "Rock", count = 1, id = 2589 } }
  inbox[#inbox + 1] = { subject = "Auction expired: Mithril Bar", sender = "Jaina", item = { name = "Rock", count = 1, id = 2589 } }
  inbox[#inbox + 1] = { subject = "Auction expired: Mithril Bar", cod = 5, item = { name = "Rock", count = 1, id = 2589 } }
  check("auction mail: a player's mail dressed as an expired auction is not one", (ns.AuctionMail()), 3)
  check("auction mail: nor is it read as an auction", tostring(ns._mail.readMail(#inbox - 2).kind) .. tostring(ns._mail.readMail(#inbox - 1).kind) .. tostring(ns._mail.readMail(#inbox).kind), "nilnilnil")
  inbox[#inbox], inbox[#inbox - 1], inbox[#inbox - 2] = nil, nil, nil
  check("auction mail: not without a click", select(2, ns.OpenAuctionMail()), "collecting mail needs a click")
  C_Container.GetContainerNumFreeSlots = function() return 4 end
  local stopped
  check("auction mail: one press starts it", ns.OpenAuctionMail(true, function(_, why) stopped = why or stopped end), 3)
  check("auction mail: a second press while it runs does nothing", select(2, ns.OpenAuctionMail(true)), "Already collecting.")
  for _ = 1, 20 do if #timers == 0 then break end; fire("MAIL_INBOX_UPDATE"); runTimers(1) end
  check("auction mail: everything of the auction house's is taken", (ns.AuctionMail()) .. " " .. tostring(stopped), "0 done")
  check("auction mail: other people's mail is left alone", inbox[2].money, 500)
  inbox = { { subject = "Auction expired: Mithril Bar", item = { name = "Mithril Bar", count = 3, id = 3860 } } }
  fire("MAIL_INBOX_UPDATE")
  C_Container.GetContainerNumFreeSlots = function(bag) return bag == 0 and 1 or 0 end
  stopped = nil
  ns.OpenAuctionMail(true, function(_, why) stopped = why or stopped end)
  check("auction mail: it stops with a slot to spare when the bags are full", tostring(stopped) .. " " .. (ns.AuctionMail()), "Your bags are full. The rest stays in the mailbox. 1")
  inbox = {}
  fire("MAIL_CLOSED")
  check("auction mail: none waiting says so", select(2, ns.OpenAuctionMail(true)), "No auction mail is waiting.")
  C_Container.GetContainerNumFreeSlots = nil

  -- cancelling the undercut ones, one press each
  local cancels = {}
  C_AuctionHouse.CancelAuction = function(id) cancels[#cancels + 1] = id end
  C_AuctionHouse.CanCancelAuction = function(id) return id ~= 913 end
  fire("AUCTION_HOUSE_CLOSED")
  ns.ownedNow = { [911] = { id = 4306, name = "Silk Cloth", qty = 20, each = 500, left = 7200, key = { itemID = 4306 } },
    [912] = { id = 4306, name = "Silk Cloth", qty = 5, each = 490, left = 7200, key = { itemID = 4306 } },
    [913] = { id = 4306, name = "Silk Cloth", qty = 1, each = 495, left = 7200, key = { itemID = 4306 } },
    [914] = { id = 3860, name = "Mithril Bar", qty = 5, each = 1000, left = 600, key = { itemID = 3860 } } }
  local checked = ns._checked()
  checked["4306:0"], checked["3860:0"] = { other = 480, at = time() - 3600 }, { other = 1100, at = time() }
  check("cancel queue: a check from an hour ago cancels nothing", #ns.CancelQueue(), 0)
  checked["4306:0"].at = time()
  ns.ownedNow[915] = { id = 4306, name = "Silk Cloth", qty = 2, each = 600, left = 7200, key = { itemID = 4306 }, bid = 100 }
  check("cancel queue: an auction with a bid is never in it", #ns.CancelQueue(), 3)
  ns.ownedNow[915] = nil
  -- the same item with another suffix is another thing: a cheap one of another version does not make this one beaten
  ns.ownedNow[916] = { id = 4306, name = "Silk Cloth of the Eagle", qty = 1, each = 900, left = 7200, key = { itemID = 4306, itemSuffix = 77 } }
  check("cancel queue: another version's price says nothing about this one", #ns.CancelQueue(), 3)
  checked["4306:77"] = { other = 800, at = time() }
  check("cancel queue: its own version's price does", #ns.CancelQueue(), 4)
  ns.ownedNow[916], checked["4306:77"] = nil, nil
  C_AuctionHouse.GetCancelCost = function(id) return id == 911 and 25 or 0 end
  check("cancel: one that costs gold to cancel is left to the game", select(2, ns.CancelNow(911, true)):sub(1, 25), "That auction has a bid, s")
  C_AuctionHouse.GetCancelCost = nil
  check("cancel queue: the beaten ones, and only those", #ns.CancelQueue(), 3)
  check("cancel queue: not without a click", select(2, ns.CancelNext()), "cancelling needs a click")
  local r, left = ns.CancelNext(true)
  check("cancel queue: one press cancels one and says how many are left", r.auctionID .. " " .. left .. " " .. #cancels, "911 2 1")
  r, left = ns.CancelNext(true)
  check("cancel queue: the next press takes the next", r.auctionID .. " " .. left, "912 1")
  r, left = ns.CancelNext(true)
  check("cancel queue: one the game refuses is passed over, with why", tostring(r) .. " " .. tostring(left):sub(1, 21), "nil The game will not can")
  check("cancel queue: and then there is nothing left", select(2, ns.CancelNext(true)), "Nothing is undercut. Press Check prices first.")
  check("cancel queue: two auctions were cancelled, no more", #cancels, 2)
  check("next key: it exists for a key binding", type(WowfahLedger_Next), "function")

  ns.ownedNow = {}
  C_Timer.After = realAfter
  C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo = keptSlots, keptInfo
  WowfahPrices, WowfahLedgerDB.bank, WowfahLedgerDB.lists, WowfahLedgerDB.listAt = keptPrices, keptBank, keptLists, keptAt
end

-- ---- an old price list must not hide the bags or leave the price box empty (12 December 2026) ----
do
  local keptPrices = WowfahPrices
  local keptSlots, keptInfo, keptGet = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, C_Item.GetItemInfo
  local names = { [765] = "Silverleaf", [2447] = "Peacebloom", [3712] = "Turtle Meat", [15000] = "Sentinel Cap", [2589] = "Linen Cloth", [9999] = "Old Boot" }
  C_Item.GetItemInfo = function(id) local n = names[id]; if n then return n, nil, 1, nil, nil, nil, nil, nil, nil, nil, ({ [765] = 10, [2447] = 10, [3712] = 87, [15000] = 900, [2589] = 13 })[id] end end
  -- the backpack, and a herb bag in the fourth slot
  local bags = { [0] = { { itemID = 2589, stackCount = 20, quality = 1 }, { itemID = 15000, stackCount = 1, quality = 2 }, { itemID = 9999, stackCount = 1, quality = 0 },
      { itemID = 3712, stackCount = 5, quality = 1 }, { itemID = 15000, stackCount = 1, quality = 2, isBound = true } },
    [4] = { { itemID = 765, stackCount = 20, quality = 1 }, { itemID = 2447, stackCount = 14, quality = 1 } } }
  C_Container.GetContainerNumSlots = function(bag) return bags[bag] and #bags[bag] or 0 end
  C_Container.GetContainerItemInfo = function(bag, slot) return bags[bag] and bags[bag][slot] end
  local function ids(rows) local out = {}; for _, r in ipairs(rows) do out[#out + 1] = r.id end; table.sort(out); return table.concat(out, " ") end
  local function row(rows, id) for _, r in ipairs(rows) do if r.id == id then return r end end end

  -- a fresh list: what is worth auctioning first, then everything else tradeable, each with its reason
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [765] = { 120, 110, 900 }, [2589] = { 20, 18, 900 }, [3712] = { 60, 50, 40 } } }
  local rows, priced = ns.PostRows()
  check("sell list: every tradeable thing in every bag is listed", ids(rows) .. " " .. tostring(priced), "765 2447 2589 3712 15000 true")
  check("sell list: what is worth auctioning comes first", rows[1].id .. " " .. tostring(rows[1].unpriced), "765 nil")
  check("sell list: a white item with no market price is still there, and says so", row(rows, 2447).pace, "no market price")
  check("sell list: so is one a vendor pays more for", row(rows, 3712).pace, "a vendor pays more")
  check("sell list: the herb bag is read", row(rows, 2447).bag .. " " .. row(rows, 2447).qty, "4 14")
  check("sell list: bound and grey things stay out", tostring((row(rows, 9999))) .. " " .. row(rows, 15000).qty, "nil 1")

  -- the same list three days old: it counts as no list, so nothing is left out and the reason is given
  WowfahPrices.at = time() - 3 * 86400
  check("old list: it is not usable", tostring(ns.PricesUsable()) .. " " .. tostring((ns.SitePrice(765))), "false nil")
  rows, priced = ns.PostRows()
  check("old list: everything tradeable is listed all the same", ids(rows) .. " " .. tostring(priced), "765 2447 2589 3712 15000 false")
  check("old list: the panel says why", ns.NoPricesWhy(), "The price list is 3 days old, so it is not used. Open wowfah Sync, then type /reload.")
  local price, why, source = ns.GuessPrice(765)
  check("old list: its figure is the last resort before a vendor floor, and is called old", price .. " " .. source .. " " .. tostring(why:match("3 days old") ~= nil), "120 old true")
  WowfahPrices.g = { [15000] = { 4200, 2, 0 } }
  price, why, source = ns.GuessPrice(15000)
  check("old list: gear with only a guide figure gets it, as a rough one", price .. " " .. source .. " " .. tostring(why:match("about") ~= nil), "4200 old true")
  WowfahPrices.g = nil
  price, _, source = ns.GuessPrice(15000)
  check("old list: with nothing at all, the vendor floor", source, "floor")
  WowfahPrices.at = time() - 40 * 86400
  check("old list: over a month old says nothing", ns.OldPrice(765), nil)
  WowfahPrices.at = time() - 600
  check("fresh list: nothing is called old", ns.OldPrice(765), nil)

  -- the bags the game says there are
  NUM_TOTAL_EQUIPPED_BAG_SLOTS = 7
  bags[7] = { { itemID = 2447, stackCount = 6, quality = 1 } }
  check("bags: a slot past the fifth is read when the game has one", row((ns.PostRows()), 2447).qty, 20)
  NUM_TOTAL_EQUIPPED_BAG_SLOTS = nil

  C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, C_Item.GetItemInfo = keptSlots, keptInfo, keptGet
  WowfahPrices = keptPrices
end

-- ---- the bag code for wowfah.com/tools/bag-value ----
do
  local keptSlots, keptInfo, keptBank = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, WowfahLedgerDB.bank
  local bags = { [0] = { { itemID = 2589, stackCount = 20, quality = 1 }, { itemID = 765, stackCount = 5, quality = 1 }, { itemID = 2589, stackCount = 4, quality = 1 },
    { itemID = 9999, stackCount = 1, quality = 0 }, { itemID = 15000, stackCount = 1, quality = 2, isBound = true } } }
  C_Container.GetContainerNumSlots = function(bag) return bags[bag] and #bags[bag] or 0 end
  C_Container.GetContainerItemInfo = function(bag, slot) return bags[bag] and bags[bag][slot] end
  WowfahLedgerDB.bank = { chars = { ["Thrall-ForeverPvE1"] = { at = time(), free = { [3860] = 7 }, junk = { [9999] = 2 } } } }
  local code, n, nBank = ns.BagCode()
  check("bag code: the house, then what can be traded, by item number", code, "WFB1;EU PvP Horde;765:5,2589:24")
  check("bag code: counts kinds, and no bank unless asked", n .. " " .. nBank, "2 0")
  check("bag code: the bank is added when asked for, without its junk", (ns.BagCode(true)), "WFB1;EU PvP Horde;765:5,2589:24;bank:3860:7")
  check("bag code: it names no character", code:find("Thrall", 1, true), nil)
  bags = { [0] = { { itemID = 9999, stackCount = 1, quality = 0 } } }
  check("bag code: nothing tradeable says so", select(2, ns.BagCode()), "There is nothing in your bags that can be traded.")
  check("bag code: the command exists", type(SlashCmdList["WOWFAHBAGCHECK"]), "function")
  C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, WowfahLedgerDB.bank = keptSlots, keptInfo, keptBank
end

-- ---- Worth and Farm (1.4.0) ----
do
  local keptPrices, keptBank, keptGold = WowfahPrices, WowfahLedgerDB.bank, WowfahLedgerDB.gold
  local keptSlots, keptInfo, keptGet, keptMoney, keptZone = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, C_Item.GetItemInfo, GetMoney, GetRealZoneText
  local names = { [765] = "Silverleaf", [3712] = "Turtle Meat", [2589] = "Linen Cloth" }
  C_Item.GetItemInfo = function(id) local n = names[id]; if n then return n, nil, 1, nil, nil, nil, nil, nil, nil, nil, ({ [765] = 10, [3712] = 87, [2589] = 13 })[id] end end
  WowfahPrices = { at = time() - 600, house = "EU PvP Horde", p = { [765] = { 100, 90, 900 }, [2589] = { 20, 18, 900 }, [3712] = { 60, 50, 40 } } }
  C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
  C_Container.GetContainerItemInfo = function() return { itemID = 765, stackCount = 10, quality = 1 } end
  GetMoney = function() return 50000 end
  local day = ns.StartOfDay(time())
  WowfahLedgerDB.gold = { ns.Row(day - 2 * 86400 + 100, "Thrall-ForeverPvE1", 30000), ns.Row(day - 86400 + 100, "Jaina-ForeverPvE1", 200000),
    ns.Row(day - 86400 + 200, "Thrall-ForeverPvE1", 40000), ns.Row(day + 60, "Thrall-ForeverPvE1", 45000) }
  WowfahLedgerDB.bank = { chars = { ["Jaina-ForeverPvE1"] = { at = time(), free = { [2589] = 100 }, junk = {} } },
    bags = { ["Jaina-ForeverPvE1"] = { at = time(), free = { [3712] = 2 } } }, account = { at = time(), free = { [765] = 20 }, junk = {} } }
  local w = ns.NetWorth()
  check("worth: this character's gold is read live, the other's from the log", w.gold, 50000 + 200000)
  check("worth: items count for what they leave you, a vendor's price where that is more", w.items, 950 + (1900 + 174) + 1900)
  check("worth: one line a character and one for the account bank, richest first", #w.rows .. " " .. w.rows[1].who .. " " .. w.rows[#w.rows].who, "3 Jaina Account bank")
  check("worth: the total is both together", w.total, w.gold + w.items)
  local days = ns.GoldByDay(14)
  check("gold by day: newest first, a character counts from the day it was first seen", #days .. " " .. days[1].gold .. " " .. days[2].gold .. " " .. days[3].gold, "3 245000 240000 30000")
  check("gold by day: each day says how it moved", days[1].change .. " " .. tostring(days[3].change), "5000 nil")
  local view
  for _, v in ipairs(ns.views) do if v.tab == "Worth" then view = v end end
  local rows = view.rows()
  check("worth view: a heading, the two totals, then each place", rows[1].name .. " " .. rows[2].amount .. " " .. rows[4].who, "EVERYTHING YOU HAVE 250000 Jaina")
  check("worth view: every row can be drawn", (function() for _, r in ipairs(rows) do if select("#", view.line(r)) < 4 then return false end end return true end)(), true)

  -- farm
  ns._farmReset()
  GetRealZoneText = function() return "The Barrens" end
  LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %s.", "You receive loot: %sx%d."
  check("farm: one looted", (ns.FarmChat("You receive loot: |Hitem:765::::|h[Silverleaf]|h.")), 95)
  check("farm: several, at the better of market and vendor", (ns.FarmChat("You receive loot: |Hitem:3712::::|h[Turtle Meat]|hx3.")), 261)
  check("farm: other chat is ignored", ns.FarmChat("Jaina receives loot: |Hitem:765::::|h[Silverleaf]|h."), nil)
  now = now + 1500
  GetRealZoneText = function() return "Durotar" end
  fire("ZONE_CHANGED_NEW_AREA")
  ns.FarmChat("You receive loot: |Hitem:2589::::|h[Linen Cloth]|hx10.")
  now = now + 600
  local f = ns.FarmView()
  check("farm: the sitting's total", f.value, 95 + 261 + 190)
  check("farm: by zone, richest first, with the time spent there", f.zones[1].zone .. " " .. f.zones[1].value .. " " .. f.zones[1].secs .. " | " .. f.zones[2].zone .. " " .. f.zones[2].secs, "The Barrens 356 1500 | Durotar 600")
  check("farm: an hourly figure once there is five minutes to go on", f.zones[1].perHour, math.floor(356 * 3600 / 1500))
  check("farm: the best hour needs twenty minutes in one zone", f.best.zone .. " " .. f.best.perHour, "The Barrens " .. math.floor(356 * 3600 / 1500))
  check("farm: what was worth the most", f.top[1].name .. " " .. f.top[1].value, "Turtle Meat 261")
  for _, v in ipairs(ns.views) do if v.tab == "Farm" then view = v end end
  rows = view.rows()
  check("farm view: it has rows and every one can be drawn", #rows > 4 and (function() for _, r in ipairs(rows) do if select("#", view.line(r)) < 4 then return false end end return true end)(), true)
  ns._farmReset()

  GetMoney, GetRealZoneText = keptMoney, keptZone
  C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, C_Item.GetItemInfo = keptSlots, keptInfo, keptGet
  WowfahPrices, WowfahLedgerDB.bank, WowfahLedgerDB.gold = keptPrices, keptBank, keptGold
end

-- ---- an item taken apart is recorded with its spell (for measured disenchant rates) ----
do
  local keptShare, keptInstant = WowfahLedgerDB.lootShare, C_Item.GetItemInfoInstant
  WowfahLedgerDB.lootShare = true
  WowfahLedgerDB.lootSrc, WowfahLedgerDB.lootItems = WowfahLedgerDB.lootSrc or {}, WowfahLedgerDB.lootItems or {}
  C_Item.GetItemInfoInstant = function(name) if name == "Sentinel Cap" then return 15000 end end
  fire("UNIT_SPELLCAST_SENT", "player", "Sentinel Cap", nil, 13262)
  lootWindow = { { id = 10940, name = "Strange Dust", qty = 2, src = { "Item-0-0-0-0-15000-00000ABCDE", 2 } } }
  fire("LOOT_CLOSED"); fire("LOOT_READY"); fire("LOOT_CLOSED")
  local found
  for k in pairs(WowfahLedgerDB.lootSrc) do if k:match("^i:15000:%d+:13262$") then found = k end end
  check("taken apart: the source is the item, with the spell that did it", found ~= nil, true)
  check("taken apart: what it gave is counted against it", found and WowfahLedgerDB.lootItems[found .. ":10940"], "1|2|0")
  -- a container opened with no such spell is recorded as before, with no spell
  now = now + 60
  bagItems["0:1"] = 5523
  C_Container.UseContainerItem(0, 1)
  lootWindow = { { id = 5498, name = "Small Lustrous Pearl", qty = 1, src = { "Item-0-0-0-0-5523-00000ABCDF", 1 } } }
  fire("LOOT_READY"); fire("LOOT_CLOSED")
  local box
  for k in pairs(WowfahLedgerDB.lootSrc) do if k:match("^i:5523:%d+:0$") then box = k end end
  check("taken apart: a container keeps its plain record", box ~= nil, true)
  lootWindow = {}
  WowfahLedgerDB.lootShare, C_Item.GetItemInfoInstant = keptShare, keptInstant
end


-- ---- the game's other languages: every line has all six, with the same named parts, and English is untouched ----
do
  local words, columns = ns._words, ns._wordColumns
  local bad, n = {}, 0
  local function names(text)
    local got = {}
    for name in text:gmatch("{(%w+)}") do got[#got + 1] = name end
    table.sort(got)
    return table.concat(got, ",")
  end
  for key, row in pairs(words) do
    n = n + 1
    if #row ~= 6 then bad[#bad + 1] = key .. ": not six" end
    for i = 1, 6 do
      local text = row[i]
      if type(text) ~= "string" or text == "" then bad[#bad + 1] = key .. ": empty " .. i
      elseif names(text) ~= names(key) then bad[#bad + 1] = key .. ": parts differ in " .. i
      elseif text:find("|", 1, true) or text:find("\n", 1, true) then bad[#bad + 1] = key .. ": a game escape in " .. i end
    end
  end
  check("languages: every line is complete", table.concat(bad, "; "), "")
  check("languages: there are lines to check", n > 40, true)
  check("languages: English is the text itself", ns.T("{n} sold", { n = 5 }), "5 sold")
  check("languages: an unknown line comes back as written", ns.L["No such line"], "No such line")
  check("languages: a part that was not given stays", ns.T("{n} on {who}", { n = 2 }), "2 on {who}")
  check("languages: a part with a percent sign or a colour is not read as a pattern", ns.T("{price} each", { price = "|cffffd1001%g|r" }), "|cffffd1001%g|r each")
  local english = ns.Ago(now - 7200)
  ns.SetLocale("deDE")
  check("languages: German", ns.T("{n} sold", { n = 5 }) .. " / " .. ns.L["Market price"] .. " / " .. ns.Ago(now - 7200), "5 verkauft / Marktpreis / vor 2 Std.")
  check("languages: German week line", ns.WeekText(-4), "diese Woche 4 % niedriger")
  ns.SetLocale("koKR")
  check("languages: Korean puts the parts in its own order", ns.T("{got} of {of} sold, {pct}%", { got = 3, of = 8, pct = 37 }), "8개 중 3개 판매, 37%")
  ns.SetLocale("esMX")
  check("languages: Mexican Spanish uses the Spanish lines", ns.L["Market price"], "Precio de mercado")
  ns.SetLocale("ruRU")
  check("languages: a language with no lines is English", ns.L["Market price"] .. " / " .. ns.locale, "Market price / enUS")
  ns.SetLocale("enUS")
  check("languages: back to English", ns.Ago(now - 7200), english)
  check("languages: every language named has a column", (function() for _, c in pairs(columns) do if c < 1 or c > 6 then return false end end return true end)(), true)
end


-- ---- the line at a vendor: under the window's tabs, with a switch of its own and a way to close it (14 December 2026) ----
do
  local keptTips, keptLine, keptFrame, keptTab = WowfahLedgerDB.tips, WowfahLedgerDB.vendorLine, MerchantFrame, MerchantFrameTab1
  MerchantFrame = CreateFrame("Frame")
  MerchantFrameTab1 = nil
  local to, down = ns._vendorAnchor()
  check("vendor line: with no tabs it hangs from the window", tostring(to == MerchantFrame) .. " " .. down, "true -2")
  MerchantFrameTab1 = CreateFrame("Button"); MerchantFrameTab1:Show()
  to = ns._vendorAnchor()
  check("vendor line: with tabs it hangs under them, not behind them", to == MerchantFrameTab1, true)
  MerchantFrameTab1:Hide()
  check("vendor line: hidden tabs do not count", (ns._vendorAnchor()) == MerchantFrame, true)
  WowfahLedgerDB.tips, WowfahLedgerDB.vendorLine = true, nil
  check("vendor line: on unless switched off", ns._vendorWanted(), true)
  WowfahLedgerDB.vendorLine = false
  check("vendor line: its own switch turns it off", ns._vendorWanted(), false)
  WowfahLedgerDB.vendorLine = true
  WowfahLedgerDB.tips = false
  check("vendor line: off with the other hints", ns._vendorWanted(), false)
  WowfahLedgerDB.tips = true
  local found
  for _, s in ipairs(ns.SETTINGS) do if s.label:find("At a vendor", 1, true) then found = s end end
  check("vendor line: the switch is in the settings", found ~= nil and found.get(), true)
  found.set(false)
  check("vendor line: the settings switch is the one the line reads", ns._vendorWanted(), false)
  found.set(true)
  fire("MERCHANT_SHOW")
  ns._vendorClose()
  check("vendor line: closed stays closed for the sitting", ns._vendorWanted(), false)
  fire("MERCHANT_SHOW")
  check("vendor line: opening another vendor does not bring it back", (ns._vendorStrip() and ns._vendorStrip().shown) and true or false, false)
  WowfahLedgerDB.tips, WowfahLedgerDB.vendorLine, MerchantFrame, MerchantFrameTab1 = keptTips, keptLine, keptFrame, keptTab
end


-- ---- what the player's own computer has kept must survive a new version: price history, rules, lists (15 December 2026) ----
do
  local db = WowfahLedgerDB
  db.seen = db.seen or {}
  db.seen[987654] = "10:500 11:520 12:480"
  local before = { seen = db.seen[987654], events = #(db.events or {}), lists = db.lists, rules = db.rules, gold = db.gold }
  fire("ADDON_LOADED", "WowfahLedger")
  fire("PLAYER_LOGIN")
  local after = WowfahLedgerDB
  check("kept data: the saved table is the same one after loading again", after == db, true)
  check("kept data: price history seen on this computer is untouched", after.seen[987654], before.seen)
  check("kept data: it still draws as a graph", #ns.Memory(987654) .. " " .. tostring((select(2, ns.GraphSeries(987654))):match("lowest seen$") ~= nil), "3 true")
  check("kept data: ledger events, lists and rules are the same", (#(after.events or {}) == before.events) and after.lists == before.lists and after.rules == before.rules, true)
  after.seen[987654] = nil
  -- rarity colours: common stays the addon's own text colour, better things take the game's colour
  ITEM_QUALITY_COLORS = { [2] = { r = 0.1, g = 1, b = 0 }, [4] = { r = 0.6, g = 0.2, b = 0.9 } }
  check("rarity: common keeps the text colour", ns.QualityColour(1, 1) == ns.C.text, true)
  check("rarity: uncommon is the game's green", table.concat(ns.QualityColour(1, 2), " "), "0.1 1 0")
  check("rarity: epic is the game's purple", table.concat(ns.QualityColour(1, 4), " "), "0.6 0.2 0.9")
  ITEM_QUALITY_COLORS = nil
  check("rarity: without the game's table there is still a colour", #ns.QualityColour(1, 3), 3)
  check("rarity: an unknown item keeps the text colour", ns.QualityColour(nil, nil) == ns.C.text, true)
end


-- ---- Buy: a name the price list does not know is asked of the auction house itself (15 December 2026) ----
do
  local keptSend, keptGet, keptInfo, keptAfter = C_AuctionHouse.SendBrowseQuery, C_AuctionHouse.GetBrowseResults, C_AuctionHouse.GetItemKeyInfo, C_Timer and C_Timer.After
  local sent = {}
  C_AuctionHouse.SendBrowseQuery = function(q) sent[#sent + 1] = q end
  C_AuctionHouse.GetBrowseResults = function() return {
    { itemKey = { itemID = 771001, itemSuffix = 0 }, minPrice = 2500, totalQuantity = 4 },
    { itemKey = { itemID = 771001, itemSuffix = 12 }, minPrice = 2100, totalQuantity = 1 },
    { itemKey = { itemID = 771002 }, minPrice = 90000, totalQuantity = 2 },
    { itemKey = { itemID = 0 }, minPrice = 1, totalQuantity = 1 } } end
  C_AuctionHouse.GetItemKeyInfo = function(key) return { itemName = key.itemID == 771001 and "Simple Kilt" or "Kilt of the Atoner" } end
  if C_Timer then C_Timer.After = function() end end
  check("buy search: a name nothing knows finds nothing by itself", #(ns.BuySearch("kilt")), 0)
  check("buy search: too short a name is not sent", ns.BuyAskGame("k"), false)
  local got
  check("buy search: Enter sends the name to the auction house", ns.BuyAskGame("  Kilt ", function(rows) got = rows end), true)
  check("buy search: as one browse by name", #sent .. " " .. tostring(sent[1].searchString), "1 kilt")
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  check("buy search: versions of one item are one line, at its lowest price", got and (#got .. " " .. got[1].name .. " " .. got[1].low .. " " .. got[1].qty), "2 Simple Kilt 2100 5")
  local rows, kind = ns.BuySearch("kilt")
  check("buy search: the answer fills the search column", #rows .. " " .. kind .. " " .. rows[2].name, "2 game Kilt of the Atoner")
  check("buy search: with the live price the game gave", (ns.LivePrice(771001)), 2100)
  check("buy search: the names are known from then on", #ns.FindItems("simple kilt", 5), 1)
  check("buy search: the same name is not asked twice", ns.BuyGameKnown("KILT") ~= nil, true)
  fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  check("buy search: a later browse by something else is not taken for an answer", #sent, 1)
  C_AuctionHouse.SendBrowseQuery, C_AuctionHouse.GetBrowseResults, C_AuctionHouse.GetItemKeyInfo = keptSend, keptGet, keptInfo
  if C_Timer then C_Timer.After = keptAfter end
end

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
