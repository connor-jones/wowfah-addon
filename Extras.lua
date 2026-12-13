-- 1.4.0: what you hold on every character, a rule per item, how many to post, importing lists, a notice when a scan
-- finds something on your lists cheap, collecting auction mail in one press, and cancelling the undercut ones one
-- press each. Nothing here is uploaded. The game lets an addon post or cancel one auction for each key press or
-- click, so "the next one" is always one press; only collecting mail runs on from a single press.

local _, ns = ...

-- ---------------------------------------------------------------------------------------------
-- what you hold, on every character
-- ---------------------------------------------------------------------------------------------
-- this character's bags are remembered as its bank is, so the tooltip on another character can count them
function ns.NoteBags()
  if not (ns.db and ns.BagItems) then return end
  ns.db.bank = ns.db.bank or { chars = {} }
  ns.db.bank.bags = ns.db.bank.bags or {}
  local free = {}
  for _, it in ipairs(ns.BagItems()) do
    if (it.quality or 1) > 0 then free[it.id] = (free[it.id] or 0) + it.qty end
  end
  ns.db.bank.bags[ns.charKey or ns.CharKey()] = { at = time(), free = free }
end
ns.On("PLAYER_LOGOUT", function() pcall(ns.NoteBags) end)
ns.On("BANKFRAME_CLOSED", function() pcall(ns.NoteBags) end)
ns.On("MAIL_CLOSED", function() pcall(ns.NoteBags) end)
ns.On("AUCTION_HOUSE_CLOSED", function() pcall(ns.NoteBags) end)

local function shortName(key) return (tostring(key):match("^([^%-]+)")) or tostring(key) end

-- -> { { who, qty } } most first, the total, and how many are somewhere other than this character's bags
function ns.HeldEverywhere(id)
  local out, total, away = {}, 0, 0
  local me = ns.charKey or ns.CharKey()
  local bank = ns.db and ns.db.bank or {}
  local function add(who, qty, here)
    if qty and qty > 0 then
      out[#out + 1] = { who = who, qty = qty }
      total = total + qty
      if not here then away = away + qty end
    end
  end
  local _, _, inBags = ns.FindInBags(id)
  add("bags", inBags or 0, true)
  local mine = bank.chars and bank.chars[me]
  add("bank", mine and mine.free and mine.free[id])
  add("account bank", bank.account and bank.account.free and bank.account.free[id])
  local others = {}
  for key, seen in pairs(bank.bags or {}) do
    if key ~= me and type(seen) == "table" then others[key] = (others[key] or 0) + ((seen.free or {})[id] or 0) end
  end
  for key, seen in pairs(bank.chars or {}) do
    if key ~= me and type(seen) == "table" then others[key] = (others[key] or 0) + ((seen.free or {})[id] or 0) end
  end
  local names = {}
  for key in pairs(others) do names[#names + 1] = key end
  table.sort(names)
  for _, key in ipairs(names) do add(shortName(key), others[key]) end
  return out, total, away
end

-- the tooltip line: only when some are somewhere you cannot see from here
function ns.HeldLine(id)
  local list, total, away = ns.HeldEverywhere(id)
  if away == 0 then return nil end
  local parts = {}
  for i, h in ipairs(list) do
    if i > 4 then parts[#parts + 1] = ns.L["more"]; break end
    local place = h.who == "bags" and "{n} in bags" or h.who == "bank" and "{n} in bank" or h.who == "account bank" and "{n} in account bank" or "{n} on {who}"
    parts[#parts + 1] = ns.T(place, { n = h.qty, who = h.who })
  end
  return total .. ": " .. table.concat(parts, ", ")
end

-- ---------------------------------------------------------------------------------------------
-- a rule for one item: the least you will take, and the pricing you want for it
-- ---------------------------------------------------------------------------------------------
local PICKS = { "fast", "undercut", "match", "market", "hold" }
local PICK_LABEL = { fast = "Sell fast", undercut = "Undercut", match = "Match", market = "Market", hold = "Hold out" }
ns.PICK_LABEL = PICK_LABEL

function ns.Rule(id)
  local rules = ns.db and ns.db.rules
  return type(rules) == "table" and rules[id] or nil
end

local function ruleFor(id)
  ns.db.rules = ns.db.rules or {}
  ns.db.rules[id] = ns.db.rules[id] or {}
  return ns.db.rules[id]
end

local function tidy(id)
  local r = ns.Rule(id)
  if r and not r.floor and not r.pick then ns.db.rules[id] = nil end
end

-- set the least you will take for one of this item (copper), or nil to take the floor away
function ns.RuleFloor(id, copper)
  if not (ns.db and id) then return end
  copper = tonumber(copper)
  ruleFor(id).floor = copper and copper >= 1 and math.floor(copper) or nil
  tidy(id)
  return ns.Rule(id)
end

-- step the item's own pricing on: your usual, then each named price in turn, then back. -> the new key or nil
function ns.RulePickNext(id)
  if not (ns.db and id) then return end
  local r = ruleFor(id)
  local at = 0
  for i, key in ipairs(PICKS) do if r.pick == key then at = i end end
  r.pick = PICKS[at + 1]
  tidy(id)
  return r.pick
end

-- the pricing that applies to an item: its own if it has one, else your usual
function ns.PickFor(id)
  local r = ns.Rule(id)
  return (r and r.pick) or (ns.db and ns.db.sellPick) or nil, r and r.pick and true or false
end

-- a price held up to the item's floor. -> price, true when it was raised
function ns.FloorPrice(id, price)
  local r = ns.Rule(id)
  if r and r.floor and price and price > 0 and price < r.floor then return r.floor, true end
  return price, false
end

-- ---------------------------------------------------------------------------------------------
-- how many to post
-- ---------------------------------------------------------------------------------------------
local HOURS = { 12, 24, 48 }
-- -> how many should sell while the auction is up (never more than you can post), or nil with nothing to go on
function ns.SuggestQty(id, can, duration)
  local _, _, _, sold = ns.SitePrice(id)
  can = math.max(1, math.floor(tonumber(can) or 1))
  if not (sold and sold > 0) or can <= 1 then return nil end
  local n = math.max(1, math.ceil(sold * (HOURS[duration or 3] or 48) / 24))
  if n >= can then return nil end
  return n, sold
end

-- ---------------------------------------------------------------------------------------------
-- lists from other addons
-- ---------------------------------------------------------------------------------------------
-- Auctionator: "List name^term^term" (a term may be "Name";more;fields). TradeSkillMaster: "i:123,i:456".
-- -> lines added, lines that could not be matched, the list's name; or nil and why
local IMPORT_CHARS, IMPORT_LINES = 8000, 60
function ns.ListImport(text)
  -- pasted text is anybody's: it is cut to a length no real list needs before anything reads it, and no more lines
  -- are taken from it than a list holds
  text = tostring(text or ""):sub(1, IMPORT_CHARS):match("^%s*(.*)$") or ""
  text = text:match("^(.*%S)") or ""
  if text == "" then return nil, "Paste a list first." end
  local name, ids, terms = "Imported", {}, {}
  if text:find("i:%d") then
    name = text:match("^group:([^,]+)") or name
    for id in text:gmatch("i:(%d+)") do
      id = tonumber(id)
      if id and id >= 1 and id < 2147483648 and #ids < IMPORT_LINES then ids[#ids + 1] = id end
    end
  else
    local line = text:match("^[^\r\n]+") or text
    local first = true
    for part in (line .. "^"):gmatch("(.-)%^") do
      if first then
        first = false
        if part ~= "" then name = part end
      else
        local term = (part:match("^([^;]*)") or part):gsub('"', ""):sub(1, 80)
        term = term:match("^%s*(.*%S)") or ""
        if term ~= "" and #terms < IMPORT_LINES then terms[#terms + 1] = term end
      end
    end
  end
  if #ids == 0 and #terms == 0 then return nil, "That does not look like an Auctionator or TradeSkillMaster list." end
  local list, why = ns.ListNew(name)
  if not list then return nil, why end
  local added, missed = 0, 0
  for _, id in ipairs(ids) do if ns.ListAdd("", 1, id) then added = added + 1 else missed = missed + 1 end end
  for _, term in ipairs(terms) do if ns.ListAdd(term, 1) then added = added + 1 else missed = missed + 1 end end
  return added, missed, list.name
end

-- a box to paste a list into: chat lines are too short for one
function ns.ShowImport()
  if not (StaticPopupDialogs and StaticPopup_Show) then return ns.Print("Paste the list after the command: /wowfah import <list>") end
  StaticPopupDialogs["WOWFAH_IMPORT"] = StaticPopupDialogs["WOWFAH_IMPORT"] or {
    text = "Paste a shopping list from Auctionator, or a TradeSkillMaster group (i:123,i:456).",
    button1 = "Import", button2 = CANCEL or "Cancel", hasEditBox = true, maxLetters = 0, editBoxWidth = 320,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    OnAccept = function(self)
      local box = self.editBox or self.EditBox
      local added, missed, name = ns.ListImport(box and box:GetText() or "")
      ns.Print(added and string.format("Made the list %s with %d line%s%s.", name, added, added == 1 and "" or "s",
        missed > 0 and (", " .. missed .. " not recognised") or "") or tostring(missed))
      if ns.RefreshLists then pcall(ns.RefreshLists) end
    end,
  }
  StaticPopup_Show("WOWFAH_IMPORT")
end

-- ---------------------------------------------------------------------------------------------
-- a notice when a scan finds something on your lists cheap
-- ---------------------------------------------------------------------------------------------
local CHEAP, QUIET = 0.9, 3600
local told = {}             -- item id -> when it was last announced
ns._told = function() return told end

-- -> { { id, name, low, market, off, need } } best first: things you still need that are a tenth or more under market
function ns.ListAlerts(read)
  local out, seen = {}, {}
  if not (read and read.items and ns.db and type(ns.db.lists) == "table") then return out end
  for _, list in ipairs(ns.db.lists) do
    for _, e in ipairs(list.items or {}) do
      local it = read.items[e.id]
      local market = ns.SitePrice(e.id)
      if it and market and not seen[e.id] and it.low <= market * CHEAP then
        local need = e.qty - (ns.Held(e.id)) - (e.pending or 0)
        if need > 0 then
          seen[e.id] = true
          out[#out + 1] = { id = e.id, name = e.name, low = math.ceil(it.low), market = market, need = need,
            off = math.floor((1 - it.low / market) * 100 + 0.5) }
        end
      end
    end
  end
  table.sort(out, function(a, b) if a.off ~= b.off then return a.off > b.off end return a.id < b.id end)
  return out
end

function ns.ScanAlerts(read)
  if not ns.db or ns.db.listAlert == false then return 0 end
  local n = 0
  for _, a in ipairs(ns.ListAlerts(read)) do
    if not told[a.id] or time() - told[a.id] > QUIET then
      told[a.id] = time()
      n = n + 1
      if n <= 4 then
        ns.Print(string.format("On your list and cheap: %s at %s, %d%% under the market price. You still need %d.",
          a.name, ns.Coins(a.low), a.off, a.need))
      end
    end
  end
  if n > 0 and PlaySound and SOUNDKIT then ns.Try(PlaySound, SOUNDKIT.AUCTION_WINDOW_OPEN or SOUNDKIT.LOOT_WINDOW_COIN_SOUND) end
  return n
end

-- ---------------------------------------------------------------------------------------------
-- collecting auction mail in one press
-- ---------------------------------------------------------------------------------------------
local KEEP_SLOTS = 1
local run                   -- { taken, tries, last, tick }

local function freeSlots()
  local n = 0
  if not (C_Container and C_Container.GetContainerNumFreeSlots) then return 99 end
  for bag = 0, 4 do n = n + (ns.Try(C_Container.GetContainerNumFreeSlots, bag) or 0) end
  return n
end

-- auction mails that still hold gold or items -> how many, and the index of the last one
function ns.AuctionMail()
  local n, at = 0, nil
  local read = ns._mail and ns._mail.readMail
  if not read then return 0 end
  for i = 1, (ns.Try(GetInboxNumItems) or 0) do
    local m = read(i)
    if m and m.kind and m.holds and (m.cod or 0) == 0 then n = n + 1; at = i end
  end
  return n, at
end

local function finishOpen(why)
  local r = run
  run = nil
  if r and r.tick then pcall(r.tick, r.taken, why) end
end

local function openStep()
  local r = run
  if not r then return end
  local left, at = ns.AuctionMail()
  if left == 0 then return finishOpen("done") end
  if r.last == left then r.tries = r.tries + 1 else r.tries, r.last = 0, left end
  if r.tries > 12 then return finishOpen("The mailbox stopped answering. Press it again in a moment.") end
  local m = ns._mail.readMail(at)
  if m and (m.cod or 0) > 0 then return finishOpen("done") end      -- never a mail that asks for payment on delivery
  if m and (r.tries == 0 or r.tries % 3 == 0) then                -- ask once, then wait for the mailbox before asking again
    if m.money > 0 then
      TakeInboxMoney(at)
      r.taken = r.taken + 1
    elseif m.itemCount > 0 then
      if freeSlots() <= KEEP_SLOTS then return finishOpen("Your bags are full. The rest stays in the mailbox.") end
      AutoLootMailItem(at)
      r.taken = r.taken + 1
    end
  end
  if r.tick then pcall(r.tick, r.taken) end
  -- the timer belongs to this run: one left over from a run that ended must not join the next
  if C_Timer and C_Timer.After then C_Timer.After(0.35, function() if run == r then pcall(openStep) end end) else finishOpen("done") end
end

-- Collect every auction mail: sold, bought, expired and cancelled. Other mail is left alone. Only from a click.
-- tick(taken so far, why it stopped or nil while running)
function ns.OpenAuctionMail(clicked, tick)
  if clicked ~= true then return nil, "collecting mail needs a click" end
  if run then return nil, "Already collecting." end
  if not (TakeInboxMoney and AutoLootMailItem and GetInboxNumItems) then return nil, "This game does not offer that." end
  local n = ns.AuctionMail()
  if n == 0 then return nil, "No auction mail is waiting." end
  run = { taken = 0, tries = 0, last = nil, tick = tick }
  openStep()
  return n
end
ns.On("MAIL_CLOSED", function() run = nil end)
ns._openRun = function() return run end

local mailButton
local function showMailButton()
  if not (ns.db and MailFrame and ns.Button) then return end
  if not mailButton then
    mailButton = ns.Button(MailFrame, "Collect auction mail", 170, function()
      local n, why = ns.OpenAuctionMail(true, function(taken, stopped)
        if stopped and stopped ~= "done" then ns.Print(stopped) end
        if stopped then pcall(showMailButton) end
      end)
      if not n and why then ns.Print(why) end
    end)
    mailButton:SetPoint("TOPLEFT", MailFrame, "BOTTOMLEFT", 340, -2)
  end
  local n = ns.AuctionMail()
  mailButton.label:SetText(n > 0 and ("Collect auction mail (" .. n .. ")") or "Collect auction mail")
  if n > 0 or run then mailButton:Show() else mailButton:Hide() end
end
ns.On("MAIL_SHOW", function() pcall(showMailButton) end)
ns.On("MAIL_INBOX_UPDATE", function() pcall(showMailButton) end)

-- ---------------------------------------------------------------------------------------------
-- cancelling the undercut ones, one press each
-- ---------------------------------------------------------------------------------------------
local CHECK_FRESH = 600
local cancelled = {}        -- auction id -> when, until the game's own list drops it
ns._cancelled = function() return cancelled end

-- your auctions that the last check found beaten and that have not been cancelled -> rows
function ns.CancelQueue()
  local out = {}
  for _, r in ipairs(ns.MyAuctionRows and ns.MyAuctionRows() or {}) do
    -- only on a check made in the last ten minutes, and never an auction somebody has bid on (cancelling that costs gold)
    if r.state == "beaten" and not cancelled[r.auctionID] and (r.bid or 0) == 0
      and r.checkedAt and time() - r.checkedAt <= CHECK_FRESH then out[#out + 1] = r end
  end
  return out
end

-- Cancel the next beaten auction. One press, one auction. -> the row cancelled and how many are left, or nil and why
function ns.CancelNext(clicked)
  if clicked ~= true then return nil, "cancelling needs a click" end
  local queue = ns.CancelQueue()
  local r = queue[1]
  if not r then return nil, "Nothing is undercut. Press Check prices first." end
  local ok, result, why = pcall(ns.CancelNow, r.auctionID, true)
  if not ok or result ~= "cancelled" then
    cancelled[r.auctionID] = time()                -- do not offer it again: the game will not cancel it
    return nil, tostring(why or result)
  end
  cancelled[r.auctionID] = time()
  return r, #queue - 1
end
ns.On("AUCTION_HOUSE_CLOSED", function() cancelled = {} end)

-- one key for the next thing: post what is in the Sell box, or cancel the next undercut auction
function WowfahLedger_Next()
  -- IsVisible, not IsShown: a page behind another tab is still "shown", and the key must only act on what is in view
  if ns._sellBox and ns._sellBox:IsVisible() and ns._postClick then return ns._postClick() end
  if ns._mineNext then return ns._mineNext() end
end
-- ---------------------------------------------------------------------------------------------
-- what the bags are worth, on the website: a short code to paste at wowfah.com/tools/bag-value
-- ---------------------------------------------------------------------------------------------
-- Only what can be traded is in it: item numbers and how many, and the auction house you are on. No character name.
-- The bank is added only when asked for. Nothing is sent by the addon: you copy the code yourself.
local MAX_CODE_ITEMS = 300
function ns.BagCode(withBank)
  local house = ns.CharHouse and ns.CharHouse()
  if not house then return nil, "The game has not said which auction house this character uses yet. Try again in a moment." end
  local function pack(items)
    local by, ids = {}, {}
    for _, it in ipairs(items) do
      if it.id and not it.bound and (it.quality or 1) ~= 0 and (it.qty or 0) > 0 then
        if not by[it.id] then ids[#ids + 1] = it.id end
        by[it.id] = (by[it.id] or 0) + it.qty
      end
    end
    table.sort(ids)
    local parts = {}
    for i, id in ipairs(ids) do
      if i > MAX_CODE_ITEMS then break end
      parts[#parts + 1] = id .. ":" .. by[id]
    end
    return table.concat(parts, ","), #parts
  end
  local bags, n = pack(ns.BagItems(true))
  local code = "WFB1;" .. house .. ";" .. bags
  local nBank = 0
  if withBank and ns.BankItems then
    local bank
    bank, nBank = pack(ns.BankItems())
    if nBank > 0 then code = code .. ";bank:" .. bank end
  end
  if n + nBank == 0 then return nil, "There is nothing in your bags that can be traded." end
  return code, n, nBank
end

local codeFrame
function ns.ShowBagCode(withBank)
  local code, n, nBank = ns.BagCode(withBank)
  if not code then return ns.Print(n) end
  if not (CreateFrame and UIParent and ns.Flat) then return ns.Print(code) end
  if not codeFrame then
    local f = CreateFrame("Frame", "WowfahLedgerBagCode", UIParent)
    f:SetSize(520, 220)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    ns.Flat(f, ns.C.bg, ns.C.brass)
    f:EnableMouse(true)
    local title = ns.Text(f, "title")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("What your bags are worth")
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 14, -34)
    hint:SetText("1. Press Ctrl+C (Cmd+C on a Mac)    2. Open wowfah.com/tools/bag-value    3. Paste")
    local scroll = CreateFrame("ScrollFrame", "WowfahLedgerBagCodeScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -54)
    scroll:SetPoint("BOTTOMRIGHT", -34, 44)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    box:SetWidth(460)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    scroll:SetScrollChild(box)
    f.box = box
    local close = ns.Button(f, CLOSE or "Close", 90, function() f:Hide() end)
    close:SetPoint("BOTTOMRIGHT", -12, 12)
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.note:SetPoint("BOTTOMLEFT", 14, 16)
    codeFrame = f
  end
  codeFrame.box:SetText(code)
  codeFrame.note:SetText(string.format("%d kind%s of item from your bags%s. Item numbers, counts and your auction house: no character name.", n, n == 1 and "" or "s",
    nBank > 0 and (" and " .. nBank .. " from the bank") or (withBank and "" or ". Add the bank with /bagcheck bank")))
  codeFrame:Show()
  codeFrame.box:SetFocus()
  codeFrame.box:HighlightText()
end
SLASH_WOWFAHBAGCHECK1 = "/bagcheck"
SlashCmdList = SlashCmdList or {}
SlashCmdList["WOWFAHBAGCHECK"] = function(msg) if not ns.db then ns.InitDB() end; ns.ShowBagCode((msg or ""):lower():match("bank") ~= nil) end

BINDING_NAME_WOWFAH_NEXT = "Post this item, or cancel the next undercut auction"
