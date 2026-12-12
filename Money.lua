-- Where your gold comes from and where it goes. Every change in the gold you carry is put under a heading
-- (vendor sales, repairs, quests, auction sales and so on) by what you were doing when it changed.
-- Only the balance itself is trusted: chat text is never read, so the totals always add up to the real change.
-- Saved as one total per day, character and heading, plus the last few hundred changes. No player names.

local _, ns = ...

local MAX_LOG, KEEP_DAYS, LINGER = 300, 400, 3

-- side: which half of the overlay a heading belongs to. "both" headings show what came in and what went out apart.
ns.MONEY = {
  { key = "ah_sale", side = "in", label = "Auction sales" },
  { key = "vendor_sell", side = "in", label = "Vendor sales" },
  { key = "quest", side = "in", label = "Quests" },
  { key = "loot", side = "in", label = "Looted coin" },
  { key = "mail", side = "both", label = "Mail received", out = "Mail sent" },
  { key = "trade", side = "both", label = "Trades received", out = "Trades given" },
  { key = "ah_buy", side = "out", label = "Auction purchases" },
  { key = "ah_dep", side = "out", label = "Auction deposits" },
  { key = "vendor_buy", side = "out", label = "Vendor purchases" },
  { key = "repair", side = "out", label = "Repairs" },
  { key = "train", side = "out", label = "Training" },
  { key = "flight", side = "out", label = "Flights" },
  { key = "postage", side = "out", label = "Postage" },
  { key = "bank", side = "out", label = "Bank" },
  { key = "other", side = "both", label = "Other income", out = "Other spending" },
  { key = "transfer", side = "none", label = "Moved between your characters" },
}
local KNOWN = {}
for _, m in ipairs(ns.MONEY) do KNOWN[m.key] = m end

local last            -- the balance at the last change
local open = {}       -- what is open: name -> true, or the time until which a window that has just closed still counts
local hints = {}      -- things we know are about to change the balance: { cat, sign, amount, till }
local mailbox = {}    -- inbox index -> heading for the money in that mail
local sending         -- gold put in a mail being sent: { money, own, till }
local account         -- time of the last change to the account bank's gold
local lastOther       -- the last change that could not be placed, in case the reason arrives a moment later
local session

local function day(ts) return date("%Y%m%d", ts or time()) end

local function isOpen(name)
  local v = open[name]
  if v == true then return true end
  if v and v >= time() then return true end
  open[name] = nil
  return false
end

local opened, turn = {}, 0     -- the order windows were opened in: the newest one explains a change
function ns.MoneyOpen(name)
  open[name] = true
  turn = turn + 1
  opened[name] = turn
end
function ns.MoneyClose(name) if open[name] then open[name] = time() + LINGER end end

-- say that the balance is about to change for a known reason. sign: 1 gold coming in, -1 going out.
function ns.MoneyHint(cat, sign, amount, seconds)
  hints[#hints + 1] = { cat = cat, sign = sign, amount = amount, till = time() + (seconds or 5) }
end

local function takeHint(delta)
  local now, pick = time(), nil
  for i = #hints, 1, -1 do
    local h = hints[i]
    if h.till < now then
      table.remove(hints, i)
      if pick then pick = pick - 1 end               -- the one already chosen has moved down a place
    elseif (h.sign > 0) == (delta > 0) then
      if h.amount and h.amount == math.abs(delta) then pick = i; break end   -- an exact amount wins
      pick = pick or i
    end
  end
  local h = pick and table.remove(hints, pick)
  return h and h.cat or nil
end

-- ---------------------------------------------------------------------------------------------
-- the books
-- ---------------------------------------------------------------------------------------------
local function add(store, key, delta)
  local inn, out = 0, 0
  local row = store[key]
  if row then
    local a, b = row:match("^(%-?%d+)|(%-?%d+)")
    inn, out = tonumber(a) or 0, tonumber(b) or 0
  end
  if delta > 0 then inn = inn + delta else out = out - delta end
  store[key] = inn .. "|" .. out
end

-- take a change back out of the side it was put on
local function undo(store, key, delta)
  local a, b = (store[key] or "0|0"):match("^(%-?%d+)|(%-?%d+)")
  local inn, out = tonumber(a) or 0, tonumber(b) or 0
  if delta > 0 then inn = math.max(0, inn - delta) else out = math.max(0, out + delta) end
  store[key] = inn .. "|" .. out
end

function ns.BookMoney(cat, delta, note)
  if not (ns.db and delta and delta ~= 0) then return end
  if not KNOWN[cat] then cat = "other" end
  local char = ns.charKey or ns.CharKey()
  add(ns.db.money, day() .. "|" .. char .. "|" .. cat, delta)
  if session then add(session.cats, cat, delta) end
  local log = ns.db.moneyLog
  log[#log + 1] = ns.Row(time(), char, cat, delta, note or "")
  if #log > MAX_LOG + 50 then ns.Trim(log, MAX_LOG) end
  if ns.RefreshOverlay then ns.RefreshOverlay() end
  if ns.UpdateBroker then pcall(ns.UpdateBroker) end
end

-- move the last change that could not be placed under a heading learned a moment later
local function rebook(cat)
  local o = lastOther
  lastOther = nil
  if not (o and o.till >= time()) then return false end
  local char = ns.charKey or ns.CharKey()
  undo(ns.db.money, o.day .. "|" .. char .. "|other", o.delta)
  if session then undo(session.cats, "other", o.delta) end
  local log = ns.db.moneyLog
  if log[#log] and log[#log]:match("|other|") then table.remove(log) end
  ns.BookMoney(cat, o.delta)
  return true
end

-- ---------------------------------------------------------------------------------------------
-- deciding what a change was
-- ---------------------------------------------------------------------------------------------
local function mailHeading()
  -- no take was seen for this money: go by what the inbox holds
  local auction, other = false, false
  for _, cat in pairs(mailbox) do
    if cat == "ah_sale" or cat == "ah_buy" then auction = cat else other = true end
  end
  if auction and not other then return auction end
  return "mail"
end

local function place(delta)
  local cat = takeHint(delta)
  if cat then return cat end
  if account and account >= time() - 2 then return "transfer" end
  -- of everything open (or closed a moment ago), the window opened last is the one being used
  local where, newest = nil, 0
  for _, name in ipairs({ "trade", "mail", "merchant", "auction", "trainer", "taxi", "bank", "loot" }) do
    if isOpen(name) and (opened[name] or 0) > newest then where, newest = name, opened[name] or 0 end
  end
  if where == "trade" then return "trade" end
  if where == "mail" then
    if delta > 0 then return mailHeading() end
    return "mail"
  end
  if where == "merchant" then
    if delta > 0 then return "vendor_sell" end
    if InRepairMode and ns.Try(InRepairMode) then return "repair" end
    return "vendor_buy"
  end
  if where == "auction" then return "ah_buy" end        -- a deposit announces itself with a hint when you post
  if where == "trainer" then return delta < 0 and "train" or "other" end
  if where == "taxi" then return delta < 0 and "flight" or "other" end
  if where == "bank" then return delta < 0 and "bank" or "other" end
  if where == "loot" and delta > 0 then return "loot" end
  return "other"
end

local function onMoney()
  local now = ns.Try(GetMoney)
  if not now then return end
  if not last then last = now; return end
  local delta = now - last
  last = now
  if delta == 0 then return end
  -- gold sent by mail leaves with its postage in one change: split them
  if delta < 0 and sending and sending.till >= time() then
    local s = sending
    sending = nil
    local money = math.min(s.money, -delta)
    if money > 0 then ns.BookMoney(s.own and "transfer" or "mail", -money) end
    if -delta - money > 0 then ns.BookMoney("postage", delta + money) end
    return
  end
  local cat = place(delta)
  ns.BookMoney(cat, delta)
  lastOther = cat == "other" and { delta = delta, till = time() + 2, day = day() } or nil
end

-- ---------------------------------------------------------------------------------------------
-- what the game tells us
-- ---------------------------------------------------------------------------------------------
ns.On("PLAYER_MONEY", onMoney)

-- windows open through one manager in this client; the older events are kept for the ones that still fire
local KINDS = { Merchant = "merchant", MailInfo = "mail", Auctioneer = "auction", Banker = "bank", GuildBanker = "bank",
  Trainer = "trainer", TaxiNode = "taxi", FlightMaster = "taxi" }
local function kindOf(id)
  local types = Enum and Enum.PlayerInteractionType
  if not types then return nil end
  for name, ours in pairs(KINDS) do
    if types[name] == id then return ours end
  end
end
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(id) local k = kindOf(id); if k then ns.MoneyOpen(k) end end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(id) local k = kindOf(id); if k then ns.MoneyClose(k) end end)
for event, v in pairs({
  MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
  MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
  AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
  TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
  TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi", false },
  BANKFRAME_OPENED = { "bank", true }, BANKFRAME_CLOSED = { "bank", false },
  TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
  LOOT_OPENED = { "loot", true }, LOOT_CLOSED = { "loot", false },
}) do
  ns.On(event, function() if v[2] then ns.MoneyOpen(v[1]) else ns.MoneyClose(v[1]) end end)
end

-- a quest hand-in states the gold it pays
ns.On("QUEST_TURNED_IN", function(_, _, money)
  money = tonumber(money) or 0
  if money > 0 then
    if not (lastOther and lastOther.delta == money and rebook("quest")) then ns.MoneyHint("quest", 1, money, 6) end
  end
end)

-- coin shared out by a group arrives with no window open. The line in chat is not read; that it appeared is enough.
ns.On("CHAT_MSG_MONEY", function()
  if lastOther and lastOther.delta > 0 and rebook("loot") then return end
  if not isOpen("loot") then ns.MoneyHint("loot", 1, nil, 2) end        -- with the loot window open it is placed already
end)

-- gold put into or taken out of the account-wide bank is yours either way
ns.On("ACCOUNT_MONEY", function()
  account = time()
  if lastOther then rebook("transfer") end
end)

-- the inbox, so that gold taken from a mail goes under the right heading
local function ownName(name)
  if type(name) ~= "string" or name == "" then return false end
  for key in pairs(ns.db.chars) do
    if key:match("^([^%-]+)") == name then return true end
  end
  return false
end

local function readInbox()
  mailbox = {}
  local n = ns.Try(GetInboxNumItems) or 0
  for i = 1, n do
    local _, _, sender, subject, money = ns.Try(GetInboxHeaderInfo, i)
    if money and money > 0 then
      local kind = ns.Try(GetInboxInvoiceInfo, i)
      if kind == "seller" then mailbox[i] = "ah_sale"
      elseif ns.MatchSubject and (ns.MatchSubject(subject, AUCTION_OUTBID_MAIL_SUBJECT) or ns.MatchSubject(subject, AUCTION_REMOVED_MAIL_SUBJECT)
        or ns.MatchSubject(subject, AUCTION_EXPIRED_MAIL_SUBJECT)) then mailbox[i] = "ah_buy"     -- a bid handed back
      elseif ownName(sender) then mailbox[i] = "transfer"
      else mailbox[i] = "mail" end
    end
  end
end
ns.On("MAIL_INBOX_UPDATE", function() if isOpen("mail") then readInbox() end end)
ns.On("MAIL_SHOW", readInbox)

local function onTakeItem(index)
  local _, _, _, _, _, cod = ns.Try(GetInboxHeaderInfo, index)
  if cod and cod > 0 then ns.MoneyHint("mail", -1, cod, 4) end        -- paying for a cash on delivery parcel
end

local function onTake(index)
  local cat = mailbox[index]
  if cat then ns.MoneyHint(cat, 1, nil, 4) end
  onTakeItem(index)
end

local hooked
function ns.InstallMoneyHooks()
  if hooked or not hooksecurefunc then return end
  hooked = true
  local function hook(tbl, name, fn)
    if tbl and tbl[name] then hooksecurefunc(tbl, name, function(...) pcall(fn, ...) end) end
  end
  hook(_G, "TakeInboxMoney", onTake)
  hook(_G, "AutoLootMailItem", onTake)
  hook(_G, "TakeInboxItem", onTakeItem)
  hook(_G, "SendMail", function(recipient)
    local money = ns.Try(GetSendMailMoney) or 0
    sending = { money = money, own = ownName(recipient), till = time() + 6 }
  end)
  hook(_G, "RepairAllItems", function(guild) if not guild then ns.MoneyHint("repair", -1, nil, 4) end end)
  hook(_G, "TakeTaxiNode", function() ns.MoneyHint("flight", -1, nil, 8) end)
  hook(_G, "BuyTrainerService", function() ns.MoneyHint("train", -1, nil, 4) end)
  hook(C_Bank, "PurchaseBankTab", function() ns.MoneyHint("bank", -1, nil, 6) end)
  if C_AuctionHouse then
    hook(C_AuctionHouse, "PostItem", function() ns.MoneyHint("ah_dep", -1, nil, 6) end)
    hook(C_AuctionHouse, "PostCommodity", function() ns.MoneyHint("ah_dep", -1, nil, 6) end)
  end
end

-- ---------------------------------------------------------------------------------------------
-- reading the books
-- ---------------------------------------------------------------------------------------------
local function wanted(char)
  if char == nil and ns.onlyThisCharacter then char = ns.charKey end
  return char
end

-- totals per heading: for this play session, or from a day (a time) onwards
function ns.MoneyTotals(since, char)
  local cats = {}
  local function put(cat, row)
    local a, b = row:match("^(%-?%d+)|(%-?%d+)")
    local c = cats[cat] or { inn = 0, out = 0 }
    c.inn, c.out = c.inn + (tonumber(a) or 0), c.out + (tonumber(b) or 0)
    cats[cat] = c
  end
  if since == "session" then
    for cat, row in pairs(session and session.cats or {}) do put(cat, row) end
    return cats
  end
  char = wanted(char)
  local first = day(since or 0)
  for key, row in pairs(ns.db.money) do
    local d, who, cat = key:match("^(%d+)|(.-)|([%a_]+)$")
    if d and d >= first and (not char or who == char) then put(cat, row) end
  end
  return cats
end

-- the same totals laid out for showing: income lines, spending lines, both largest first, and the sums
function ns.MoneyView(since, char)
  local cats = ns.MoneyTotals(since, char)
  local v = { income = {}, spending = {}, inTotal = 0, outTotal = 0, moved = 0, other = 0 }
  for _, m in ipairs(ns.MONEY) do
    local c = cats[m.key]
    if c then
      if m.side == "none" then
        v.moved = c.inn - c.out
      elseif m.side == "both" then
        if c.inn > 0 then v.income[#v.income + 1] = { key = m.key, label = m.label, amount = c.inn } end
        if c.out > 0 then v.spending[#v.spending + 1] = { key = m.key, label = m.out, amount = c.out } end
        if m.key == "other" then v.other = c.inn + c.out end
      else
        local net = m.side == "in" and (c.inn - c.out) or (c.out - c.inn)   -- a refund comes off the heading it belongs to
        local list = m.side == "in" and v.income or v.spending
        if net < 0 then list, net = (m.side == "in" and v.spending or v.income), -net end
        if net > 0 then list[#list + 1] = { key = m.key, label = m.label, amount = net } end
      end
    end
  end
  for _, r in ipairs(v.income) do v.inTotal = v.inTotal + r.amount end
  for _, r in ipairs(v.spending) do v.outTotal = v.outTotal + r.amount end
  table.sort(v.income, function(a, b) return a.amount > b.amount end)
  table.sort(v.spending, function(a, b) return a.amount > b.amount end)
  v.net = v.inTotal - v.outTotal
  local turnover = v.inTotal + v.outTotal
  v.otherShare = turnover > 0 and v.other / turnover or 0      -- how much could not be placed: the engine's own report card
  return v
end

-- the latest changes, newest first, optionally for one heading
function ns.MoneyLog(cat, limit)
  local out, log = {}, ns.db.moneyLog
  for i = #log, 1, -1 do
    local ts, who, c, delta = log[i]:match("^(%d+)|(.-)|([%a_]+)|(%-?%d+)")
    if ts and (not cat or c == cat) then
      out[#out + 1] = { ts = tonumber(ts), char = who, cat = c, delta = tonumber(delta), label = (KNOWN[c] or KNOWN.other).label }
      if #out >= (limit or 50) then break end
    end
  end
  return out
end

function ns.MoneyLine(since, name)
  local v = ns.MoneyView(since)
  return string.format("%s: %s%s (in %s, out %s)", name or "Today", v.net >= 0 and "+" or "", ns.FormatMoney(v.net),
    ns.FormatMoney(v.inTotal), ns.FormatMoney(v.outTotal))
end

-- one line per day, character and heading for the upload
function ns.MoneyLines(out)
  local keys = {}
  for key in pairs(ns.db.money) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do out[#out + 1] = "Y|" .. key .. "|" .. ns.db.money[key] end
end

ns.On("PLAYER_LOGIN", function()
  local db = ns.db
  db.money = db.money or {}
  db.moneyLog = db.moneyLog or {}
  ns.charKey = ns.charKey or ns.CharKey()
  last = ns.Try(GetMoney)
  -- an interface reload is the same sitting: carry the session over it
  local s = db.session
  if s and s.char == ns.charKey and type(s.cats) == "table" and (time() - (s.seen or 0)) < 300 then
    session = { start = s.start or time(), cats = s.cats, away = s.away }
  else
    session = { start = time(), cats = {} }
  end
  db.session = nil
  pcall(ns.InstallMoneyHooks)
end)

ns.On("PLAYER_LOGOUT", function()
  local db = ns.db
  if not (db and db.money) then return end
  if session then db.session = { char = ns.charKey, start = session.start, seen = time(), cats = session.cats, away = session.away } end
  ns.Trim(db.moneyLog, MAX_LOG)
  local cutoff = day(time() - KEEP_DAYS * 86400)
  for key in pairs(db.money) do
    local d = key:match("^(%d+)|")
    if not d or d < cutoff then db.money[key] = nil end
  end
end)

function ns.SessionStart() return session and session.start end

-- time spent away from the keyboard does not count towards gold an hour
local awaySince
ns.On("PLAYER_FLAGS_CHANGED", function(unit)
  if unit ~= "player" or not session then return end
  local away = UnitIsAFK and ns.Try(UnitIsAFK, "player")
  if away and not awaySince then
    awaySince = time()
  elseif not away and awaySince then
    session.away = (session.away or 0) + (time() - awaySince)
    awaySince = nil
  end
end)

-- seconds played this sitting, less the time away
function ns.SessionSeconds()
  if not session then return 0 end
  local away = (session.away or 0) + (awaySince and (time() - awaySince) or 0)
  return math.max(0, time() - session.start - away)
end

-- net gold an hour this sitting, once there are five minutes to go on (nil before that)
function ns.SessionRate()
  local secs = ns.SessionSeconds()
  if secs < 300 then return nil end
  return ns.MoneyView("session").net * 3600 / secs
end

-- today's net against the target you set with /wowfah goal: fraction from 0 to 1, net, target (nil with no target)
function ns.GoalProgress()
  local goal = ns.db and tonumber(ns.db.goal)
  if not (goal and goal > 0) then return nil end
  local net = ns.MoneyView(ns.StartOfDay(time())).net
  return math.max(0, math.min(1, net / goal)), net, goal
end
ns._money = { onMoney = onMoney, place = place, reset = function() last, hints, open, opened, mailbox, sending, account, lastOther = nil, {}, {}, {}, {}, nil, nil, nil end }
