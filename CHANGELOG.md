# Changelog

## 1.4.0

- Fixed: **the Buy search found nothing without the Sync price list.** It only knew the names in that list and in
  your own ledger. Now press Enter and it asks the auction house itself for the name, so any item listed can be
  found; the names it learns are remembered for the sitting.
- Better: **item names take their rarity colour** in the auction house lists (Sell, Buy, Lists, My auctions, Deals)
  and in the Sell box, so green, blue and purple things stand out as they do in your bags.
- Fixed: in the Sell box the "Least" and "Pricing" buttons no longer sit on top of the facts line and the graph;
  they share one row with "Back to the list". The graph's two labels no longer run into each other.
- Fixed: **the line at a vendor was half hidden** behind the Merchant and Buyback tabs. It now sits under the tabs
  and is as wide as its words. It has a close button (gone until you next log in) and its own switch in Settings:
  "At a vendor, show what my junk sells for and what should go to auction".
- Safer: collecting auction mail never touches a mail that asks for payment on delivery or that a player sent,
  whatever its subject says. "Cancel next undercut" only acts on a price check made in the last ten minutes, never
  cancels an auction that has a bid, and judges gear against its own version (suffix) only. The key for the next
  action only works on the page in view. A pasted list is cut to a sensible length before it is read.
- New: **item tooltips in your game's language**. The wowfah lines on a tooltip are now in German, French, Spanish,
  Brazilian Portuguese, Korean or Traditional Chinese when the game is. The windows are still in English.
- New: **Worth**, a tab in the ledger. Everything you have on every character: gold, and what the tradeable things
  in each character's bags and bank would leave you, with the account bank. Under it, your gold day by day for the
  last two weeks. A character is counted once you have logged in on it; its bank once you have opened it.
- New: **Farm**, a tab in the ledger. What this sitting's loot is worth as you pick it up: in total, zone by zone
  and by the hour, the things worth the most, and your best hour on record.
- Better: with "Share what drops where" switched on, what you get from disenchanting an item is now recorded
  against that item, so wowfah can publish measured disenchant results once enough players have shared them.
- New: **/bagcheck** makes a short code to paste at wowfah.com/tools/bag-value, which prices your bags on your own
  auction house. The code holds item numbers and counts only. `/bagcheck bank` adds your bank.
- Fixed: **things missing from the Sell list**. When the price list on your computer was more than a day and a half
  old (wowfah Sync closed for a while), the addon still treated it as there, could not price anything from it, and
  left out every white item: herbs, meat, ore, leather and the rest. An old list now counts as no list, so
  everything you can trade is shown, and the panel says how old the list is.
- Better: with a fresh list, the Sell list now shows **everything in your bags that can be traded**. What is worth
  auctioning comes first; after it come the things with no market price and the things a vendor pays more for,
  each saying which.
- Fixed: **the price box staying empty** for gear and other items with nothing listed. When there is no live
  listing, no market price and no record of yours, the addon now falls back on what the old price list said, called
  old, and then on a vendor floor. If there is truly nothing, it says so and asks you to type a price.
- Fixed: every bag you carry is read, however many the game gives you.
- Fixed: a rare error when two gold changes were expected at once.
- New: **collect auction mail in one press**. A button under the mailbox takes everything the auction house sent you:
  gold from sales, things you bought, and what expired or was cancelled. Mail from other players is left alone. It
  keeps one bag slot free and stops when your bags are full. Every mail is recorded in the ledger as before.
- New: **cancel the undercut ones, one press each**. On My auctions, after Check prices, "Cancel next undercut"
  cancels the next beaten auction and says how many are left. The game cancels one auction for each press, so this
  is one press each, without hunting for the row.
- New: **one key for the next thing**. In the game's key bindings (AddOns, wowfah) you can set a key that posts the
  item in the Sell box, or cancels the next undercut auction on My auctions. One press, one auction.
- New: **a rule for one item**. In the Sell box, "Least" keeps the price in the box as the least you will take for
  that item: you are never offered less for it again. "Pricing" gives the item its own pricing (Sell fast, Undercut,
  Match, Market or Hold out) whatever your usual pricing is.
- New: **what you hold on every character**. The tooltip says how many of an item are in your bank, the account
  bank and on your other characters, as each was last seen. Nothing is said when it is all in your bags.
- New: **how many should sell**. When you hold more than sells while the auction is up, the Sell box says about how
  many should sell and that the rest may come back.
- New: **bring your lists**. `/wowfah import` opens a box to paste a shopping list from Auctionator or a
  TradeSkillMaster group, which becomes a new list.
- New: **a notice when something on your lists is cheap**. When a scan finds an item you still need at a tenth or
  more under the market price, the addon says so in chat with a sound, once an hour for each item. It can be
  switched off in Settings.

## 1.3.1

- Fixed: **weapons and armour got no live listings** on the Sell page ("The game has not answered"). The game only
  answers a search for gear when it is asked by item, with no item level or suffix, and the addon was asking with
  both. Gear is now searched the way the game's own Sell tab does it, on Sell, Buy, Lists and My auctions.
- Better: gear comes back with every version of the item ("of the Bear" and the rest). The price is set against
  listings of the version you hold. When only other versions are listed, they are shown and called a guide.
- Fixed: when the game did not answer, the quantity and price stayed empty and the quick price buttons could set a
  price left over from the item looked at before. The box is now filled from the best figure there is (the same one
  the list on the left shows) and says it is a guide.
- New: **your usual pricing**. Press Sell fast, Undercut, Match, Market or Hold out once and every item after it is
  priced that way with no press, the way the auction length already stays. The button stays marked. Press it again
  to go back to the addon's own suggestion.
- Better: Live prices on the Sell list now also looks up the gear the one request leaves out, a dozen at most.
- Better: with nothing listed, a quick price never goes under what beats the vendor.

## 1.3.0

- New: **sold to a vendor**. Things you bought on the auction house and then sold to a vendor used to stay under
  Holding for good, because the ledger only noticed an item leave when it sold at auction. The addon now sees them go
  at the vendor window, takes them off Holding and counts what the vendor paid in your profit. Only items the ledger
  says you bought and still hold are watched. Needs nothing from you.
- New: for what was vendored before this version, the Holding list says how many of a row are not in your bags.
  Shift-click the row to mark those as sold to a vendor.
- New: **All listings**. A button on the Sell and Buy pages opens every price for the item in a table beside the
  auction house window: price each, quantity, how many you would hold by that price and what they would cost.
  It follows the page as the listings are read again. Scroll for more.
- Better: a line under each row of the lists on the wowfah tab, and lines between the columns of the new table.

## 1.2.0

- New: **scan by itself**. A tick box on the Deals page, off unless you tick it. With it on, the auction house is
  scanned when you open it and again every 15 minutes while it stays open (the game's own limit), so deals and live
  prices keep themselves current without pressing the button. A scan only reads. Nothing is bought or posted.
- New: **sell-through**. Beside sales a day, the tooltip, the Prices tab and the Sell page now say what share of an
  item sells: sales a day against sales a day plus the number you last saw listed, the same sum the site uses. It
  appears once a scan or a look at the auction house has counted the listings. Sales a day are an estimate, since the
  game publishes no sales, so the figure is marked "about".
- New: **your own sell-through**. Of everything of an item you have had back from the auction house, how much sold.
  Exact, from your ledger, and shown once three of your auctions have finished.

## 1.1.0

- New: **a price when nothing is listed**. The Sell page used to leave the price empty for an item nobody is selling,
  and random-stat gear never had a figure at all. It now fills in the best guide there is and says where it came
  from: what the item was last listed at on your auction house, your own last sale, the lowest you last saw, what similar
  items go for, and last of all a floor over the vendor price. A guide is marked as a guide, and is never less than
  beats the vendor. The first and fourth need the wowfah Sync app's newest build.
- New: **quick prices** on the Sell page. Sell fast, Undercut, Match, Market and Hold out set the price for the short
  game or the long one, each with its reason. Six small buttons move the price in hand by 10%, 5% or a copper.
- New: **quick quantities**: less, more, half and double beside 1 and All.
- Better: the Sell list also shows uncommon or better things in your bags that have no market price, with "about"
  and a guide where there is one.
- Better: a red line when the price you set leaves less than a vendor pays.

## 1.0.0

The first full version. The wowfah tab at the auction house now does the whole job: Sell, Buy, Lists, My auctions and
Deals, with live prices throughout.

- New: **listings that keep themselves current**. An item open on the Buy page is read again every ten seconds, with
  a Refresh button and a line saying how long ago it was checked. If the lowest price moved, it says so. The matches
  in the search column are priced again twice a minute. Reading pauses while you type a number or have a purchase in
  hand, so a quote never changes under the Confirm press.
- New: **all up to a price** on the Buy page. Type a price in gold, silver and copper and the quantity fills with
  everything listed at or under it.
- New: the price history graph beside the ledger window when you look an item up on the Prices tab.
- Better: an open shopping list prices itself again twice a minute and says when it was priced.
- Better: deals from a scan over ten minutes old are greyed, with a note to scan again before buying.
- Better: a cancelled auction is marked at once on My auctions.
- Better: after buying, the item stays open with your place kept and its listings read again.
- Fixed: a purchase the game never answered could leave the Buy page waiting for good. It is dropped after eight
  seconds and says so.

## 0.19.0

- New: a **Deals page** on the wowfah tab. Scan the auction house reads every auction on your house (the game allows
  it every 15 minutes) and lists what is on sale at least a fifth under the market price right now, on things that
  sell every day, with the profit each after the cut. Click one to open it on the Buy page. Nothing from the scan
  is uploaded and sellers' names are never kept.
- Better: after a scan, every price on the Sell, Buy and Lists pages is live for ten minutes.
- Fixed: a search sent while the game was still busy with the last one could be lost. Searches now wait their turn.
- Fixed: if the game will not say which ruleset a realm is, the price list is no longer called wrong.

## 0.18.0

- Fixed: **prices for the wrong auction house**. The Sync list is for one house. If it was for another faction or
  ruleset than the character you were on, every market price and verdict was wrong. The addon now checks, says so on
  the wowfah tab, and works from live listings until the right list arrives. The website now sends the list for the
  character you played last.
- New: **live prices**. The Buy search prices the matches on screen with one request when you stop typing; the Sell
  list has a Live prices button; lists price themselves when opened. A live price is marked "live".
- Better: the auction length you choose stays chosen for every item. The quantity you type stays for the next post
  of the same item.
- Better: My auctions shows what has sold, first, with the gold waiting in your mail.
- Better: shift-click a recipe in the Crafts tab to add its materials to your shopping list.
- Fixed: overlapping text at the top of the Buy and Lists pages; the Delete list button; the long line on the Sell
  page. The button above the auction house no longer shows a hover box.

## 0.17.0

- New: a **Buy page** on the wowfah tab that does more than the game's own. Type a name and matches appear with
  their market price. Pick one and you see whether today's lowest price is cheap, usual or dear against the market,
  the live listings, its price graph, what you already hold in bags and bank, and what you paid before.
- New: **what any quantity costs**. Type how many and it adds up the cheapest listings: the total, the average and
  the dearest price you would pay. Quick picks: everything under the market price, the cheapest price only, and
  what your list still needs.
- New: **buy without leaving the page**. For stackable goods the first press asks the game for its exact price and
  the second confirms it. For single items one press buys the cheapest one. Nothing is bought without your press.
- New: **shopping lists** on their own page: several named lists, priced with one request. Each line shows what you
  have, what is on its way by mail, what you still need, the lowest listing and what the rest costs. Buy next takes
  you through the list on the Buy page.
- Fixed: the list search of 0.16 never showed prices. Lists are now priced in a single request, and look-ups wait
  for the game to be ready for the next one.

## 0.16.1

- Fixed: the Sell page lists what is in your bags even when there are no market prices yet, so you can always post.
  It says whether prices are on their way from wowfah Sync or the app is not set up.

## 0.16.0

- New: **page buttons on the wowfah tab**: Sell, Buy and My auctions.
- New: **My auctions**. Lists your auctions with the time left. Check prices looks each item up once and marks the
  ones that are no longer the cheapest, with the price to relist at. Cancel on a line cancels that one auction.
- New: **Buy**, a shopping list. Add things by name or link with how many you want, then Search list: each line shows
  the lowest listing, whether that is cheap, usual or dear against the market price, the week's change, and what the
  quantity costs taking the cheapest listings first. The list's total is at the bottom. Click a line to open the item
  in the game's own Buy tab.

## 0.15.1

- Fixed: the Sell box on the wowfah tab now reads the listings itself for every item. Before, it only filled in after
  "Open in the Sell tab" was pressed, and picking another item left the old numbers showing.
- Better: a picked item shows its market price, graph and your record with it at once; only the live listings wait.
- Better: the price is typed in gold, silver and copper boxes, with All and 1 buttons for the quantity.
- Better: after a post the box stays on the item with what is left in your bags, so Post can be pressed again, and
  moves to the next item when none is left. It says so when the game is still busy with the last auction.
- Fixed: only the chosen length is marked.

## 0.15.0

- New: a **Sell box on the wowfah tab**. Click something in the list and the addon reads its live listings and shows
  them cheapest first, with yours marked. It fills in a price (one copper under the lowest real listing, ignoring a
  lone listing far below the rest, or matching your own if you are already lowest) and a length (8 hours for things
  that sell fast, 24 hours for the rest). You see the deposit for each length and what you keep after the cut, and
  a warning when a vendor pays more or the lowest is far under the market.
- New: a **Post button**. One press posts that one auction. Nothing is posted without your press, and the game's own
  Sell tab is one button away.
- New: a **price graph** for the item in the Sell box: the 14 days the Sync app brings for your own items, or the
  prices the addon has seen for it, with the market price marked.
- New: the addon **remembers the lowest price** each time you look an item up (one point an hour, 24 points an item),
  so any item you deal in builds its own graph. This stays on your computer.

## 0.14.0

- New: a **wowfah tab on the auction house**, beside Buy, Sell and Auctions and built from the game's own tab, the way
  Auctionator adds its tabs (it uses the same library, LibAHTab by plusmouse, MIT licence). Its page lists what in your
  bags is worth posting, with what came back unsold and what to do about each. It cannot be closed and lost.
- New: **your bank in the Bags tab**. Open your bank once and the addon remembers what in it can be traded, for this
  character and the account bank. The Bags tab lists it under your bags with what each thing would leave you, and the
  posting list says how much more is waiting in the bank. Nothing is moved for you and bank contents are not uploaded.
- New: **icons**. Every row about an item shows the item's icon, each tab has one, amounts use the game's coin icons,
  and totals sit on a tinted band so the lists read in blocks.
- Better: the Prices tab finds any item in the price list by name straight away, using names from wowfah Sync 0.3.2.

## 0.13.0

- New: a **Prices** tab to look any item up without leaving the game. Type a name, shift-click an item or a link into
  the box, or pick from your bags. The card shows the market price, the lowest listed, how many sell a day, which way
  the price has gone this week, whether to auction or vendor it, your own record with it and what it costs to craft.
  `/wowfah price <name or link>` does the same.
- New: a **profit sum** on the card. Type what you would pay and how many: it shows what you keep at market after
  the cut, the profit, and the price you must sell at to break even.
- New: **week change on tooltips** ("up 12% this week"), and for your own items the lowest and highest price of the
  last 14 days once the Sync app has them.
- New: a **Crafts** tab listing every recipe of the open profession with its material cost, what it sells for and
  the profit, what pays and sells first. Point at a recipe for its materials; click it for the item's prices.
- The window's tabs are in two rows (what to do now, then your records) and it opens on the tab you used last.
- A tab that needs market prices now says so, with where to get the wowfah Sync app, in place of an empty list.

## 0.12.0

- New: **what to do with an item**. Tooltips now say "Best: auction, you keep X each" or "Best: vendor", from the market
  price, how many sell a day and the auction house cut. Something that rarely sells has to beat the vendor clearly
  before the auction house is advised. It needs the wowfah Sync app for the market prices.
- New: **your own record on the tooltip**: how often you posted an item, how many sold, how many came back and the
  deposits lost, and what you made on each one you bought and sold again.
- New: a **Bags** tab in the ledger window: everything in your bags sorted into what to auction and what to vendor,
  with what each leaves you. `/wowfah bags` opens it.
- New: **at a vendor**, a line under the window says what your junk sells for and how much in your bags would do
  better at auction.
- New: **what is worth posting**, a list beside the auction house of the things in your bags that beat the vendor at
  auction. Click one to put it in the game's own sell box; you set the price and press Post. The list never posts,
  buys or cancels anything. `/wowfah post` hides it and brings it back.
- New: an **Unsold** tab: what came back expired or cancelled, how often, the deposits lost, and a suggestion for each
  (relist near the lowest listed, vendor it, or stop posting it).
- New: **at the mailbox**, a line says what is waiting: sales and their gold, purchases, and what came back.
- New: a **sound and a notice when an auction sells**. Settings switches it off.
- New: the gold panel shows **gold an hour** for this sitting (time away from the keyboard is left out), and a
  **daily target** with a bar: `/wowfah goal 50` sets it in gold, `/wowfah goal off` removes it.

## 0.11.0

- New: **where your gold comes from and goes**. Every change in the gold you carry is filed under a heading: vendor
  sales and purchases, repairs, quests, looted coin, flights, training, mail, trades, postage, the bank, and auction
  sales, purchases and deposits. Gold moved to your own characters or the account bank is counted as moved, not as
  income or spending. Nothing is read from chat, so the totals always add up to the real change.
- New: **the gold panel**, a small box you can leave on screen with what came in and went out for this sitting, today
  or the last seven days. Click it to change the period, right-click to fold it to one line, drag it anywhere. Point at
  a heading to see the latest changes under it. It hides during a fight. `/wowfah overlay` shows and hides it;
  `/wowfah overlay lock`, `scale`, `alpha`, `combat` and `reset` adjust it. Key bindings for the panel and the ledger are
  in the game's key binding list under AddOns.
- New: a **Gold** tab in the ledger window with the same breakdown for today, 7 days, 30 days and all time, and
  `/wowfah gold` for the totals in chat. The minimap button and bar entry show today's gold; shift-click the button for
  the panel.
- wowfah.com/ledger shows the same breakdown once you upload. It is private to your account.
- Postings now belong to the character who made them, so mail on one character no longer uses up a posting made by
  another. The item is remembered when it goes into the sell frame, so a posting is recorded even when the game has
  already taken the item out of your bags.
- The ledger's Settings panel and the game's Options page now offer the same choices.

## 0.10.0

- Postings now record the auction length you chose, so wowfah.com can work out which length pays which deposit.
- If you share what drops where, the addon also notes which auctioneer you opened the auction house at, and the
  reputation a quest gave when you handed it in. No character names are recorded. `/wowfah loot off` stops all of it.

## 0.9.0

- New: **crafting profit on the profession window**. Pick a recipe to see what the materials cost, what the result sells
  for after the cut, and the profit or loss. `/wowfah crafts` lists the most profitable recipes you know in the open
  profession. It needs the wowfah Sync app.
- New: **price answers in guild chat**, off until you switch it on in Settings or with `/wowfah guild on`. A guild member
  types a question mark and an item link, and one player running the addon answers with one line: market price, lowest
  listing and how many sell a day. It never sends anything else.
- The line beside the price box when you post now says what you keep for each one at the market price after the cut.
- Fixed: at the Blackwater auction house the cut is 15%, not 5%. Vendor verdicts, bag value, deals and crafting profit
  now use the cut of your own auction house.

## 0.8.1

- New: a **Deals** view in the ledger window. It lists items on your auction house whose lowest listing is at least a
  quarter under the market price and that sell five or more a day, with the profit each after the cut. It needs the
  wowfah Sync app, and the list is as old as the last sync, so a deal may already be gone.
- The line beside the price box when you post no longer says which listing sells first.

## 0.8.0

- New: **market prices on every item tooltip**, for your own auction house, when the wowfah Sync app is running. Each
  tooltip shows the market price, the lowest listing and roughly how many sell a day. Prices come from wowfah.com and
  refresh about every half hour; type `/reload` to load the newest list.
- New: **"Vendor pays more"** appears on a tooltip when a vendor would pay at least as much as the auction house after
  its 5% cut.
- New: `/wowfah bags` adds up what your bags would fetch at the auction house and lists what is better sold to a vendor.
- The line beside the price box when you post now shows the market price and the lowest listing.

## 0.7.0

- New: **your own prices on item tooltips**. Hover any item to see what you sold it for, what you paid, and the lowest
  price you last saw for it at the auction house. Switch it off in Settings if you prefer a clean tooltip.
- New: the same figures appear **beside the price box when you post an auction**, so you can price without leaving the
  window. The addon only shows them. It never sets a price, posts, buys or cancels anything.
- New: the ledger window has six views: Recent, **Items** (profit per item), **Days**, **Characters**, **Holding** (bought
  and not sold again) and **My auctions**. Click one of the four profit cards to choose the period, and scroll the list
  for more rows.
- New: **My auctions** compares each of your auctions with the lowest price you last browsed for that item and marks the
  ones that have been beaten. You also get one line in chat when you open the auction house.
- New: the window tells you how many records are **not on wowfah.com yet** and when you last uploaded.
- New: your gold is noted at login and logout, so wowfah.com can show it over time once you upload.
- With the wowfah Sync app, tooltips can also show the wowfah market price for the items on your watchlist and in your
  ledger (needs a newer version of the app).

## 0.6.3

- First version published on CurseForge. The addon itself is the same as 0.6.2.

## 0.6.2

- New: a **Save and sync** button in the ledger window, and the command `/sync`, for people who run the optional
  wowfah Sync app for Windows (wowfah.com/sync). The game only saves an addon's data when you log out or the interface
  reloads, so this reloads it for you and the app uploads your ledger a few seconds later, without logging out.
- The button is greyed out until wowfah Sync is set up on the computer, and it will not reload while you are in combat.
- **Upload to wowfah.com** is now called **Manual upload**: it shows a code to paste on the site and needs nothing else
  installed.

## 0.6.0

- A cleaner look: flat dark panels with thin borders in the ledger, upload and settings windows, and coin icons on
  the headline profit figures.
- The minimap button now uses the standard minimap button library, so it sits correctly on reskinned or square
  minimaps and works with button collectors. Its position and your hide setting are kept.
- Bar addons such as Titan Panel and ElvUI can show wowfah Ledger: the text is today's profit.
- wowfah Ledger has a page in the game's own Options window with the same three settings.
- The game's addon list by the minimap shows today's profit when you hover over wowfah Ledger.
- Faster: the saved records are read once and reused instead of on every refresh.

## 0.5.0

- No commands needed any more. A wowfah button on the minimap opens your ledger (drag it to move it, right-click for an
  upload code), and there is a wowfah Ledger button on the auction house and on the mailbox.
- The ledger window is redrawn: profit for today, 7 days, 30 days and all time as four cards, a tidy list of recent
  activity, an Upload button and a Settings panel with the sharing options.
- A "This character only" tick box in the window.
- `/wowfah minimap` hides or shows the minimap button.

## 0.4.0

- New, and off until you say yes: the addon can note what drops where. It asks once at login. If you agree it counts
  loot from creatures, gathering nodes, fishing, opened containers, what vendors sell and what quests reward, with the
  zone, and includes that when you upload. No character names are recorded. Turn it on or off with `/wowfah loot on`
  and `/wowfah loot off`, or the new checkbox in the ledger window.
- The saved file no longer grows for ever: it keeps your newest 20,000 records. The website keeps everything you
  have already uploaded.
- `/wowfah debug` reports which loot functions the game provides.

## 0.3.0

- A mail is now recorded when its gold or items have actually left it, not when you click. Before, a take
  that failed (full bags, a busy mail server) and was tried again could be counted twice.
- Large orders are recorded with the quantity on the invoice. Before, only the first stack in the mail
  was counted.
- Unsold auctions that come back in several stacks are recorded once, with the full quantity.
- A sale is matched to the posting at the same price, so a posting that sells in several lots keeps the
  right auction id, and the deposit lost on the unsold part is worked out from the quantity.
- The "posted" record carries the auction's id, so wowfah.com can tell which of your auctions are still up.

## 0.2.1

The installers accept the game folder under either name guides give for it (`_forever_` or `forever`).

## 0.2.0

The download now includes an installer for Windows and for Mac. It finds the game folder, copies the
addon in, and can find your saved ledger file and open the upload page. The addon itself is unchanged.

## 0.1.0

First version: sales, purchases, expired and cancelled auctions from mail, posting records, in-game
ledger window, export code, debug command.
