# wowfah Ledger

An addon for World of Warcraft: Forever that records your auction house sales, purchases, expired and
cancelled auctions, so you can see your profit and loss in game and on [wowfah.com](https://wowfah.com/ledger).
With the optional wowfah Sync app it also shows market prices for your auction house on item tooltips.

## Prices in game

These need the wowfah Sync app (Windows and Mac, [wowfah.com/sync](https://wowfah.com/sync)), which saves a price list
for your own auction house about every half hour. Type `/reload` to load the newest list.

- **Tooltips:** market price, lowest listing, roughly how many sell a day and the sell-through (the share that
  sells, once the auction house has been scanned or looked at), with "Vendor pays more" when a vendor
  beats the auction house after its cut.
- **Vendor flips:** something bought on the auction house and sold to a vendor leaves your Holding list and
  counts in your profit, without you doing anything.
- **When you post:** the same figures beside the price box, next to what you sold and paid before.
- **Deals** view in the ledger window: listings well under the market price on items that sell every day.
- `/wowfah bags` adds up what your bags would fetch and lists what is better sold to a vendor.
- **Crafting profit** on the profession window for the recipe you pick, and `/wowfah crafts` for the most profitable
  recipes you know.
- **Guild price answers**, off by default (`/wowfah guild on`): a guild member types a question mark and an item link
  and gets one line with the price.

Without the app, tooltips still show your own sale and purchase prices and the lowest price you last browsed.

## The wowfah tab at the auction house

A tab at the bottom of the auction house window, beside the game's own, with five pages:

- **Sell:** your bags, best sellers first. Pick an item and the price to beat, the quantity and the length are filled
  in from the live listings, with what you keep after the cut and the deposit. One press posts it. When nothing is
  listed it fills in a guide price and says where it is from. Quick buttons set the price for a fast sale or a long
  one, move it up or down, and halve or double the quantity.
- **Buy:** type a name and the matches show their lowest live price. An open item says whether today is cheap or
  dear against the market price, what any quantity would cost, and has quick picks (all under market, the cheapest
  price only, everything up to a price you type). Its listings are read again every ten seconds, and there is a
  Refresh button.
- **Lists:** up to six shopping lists, priced with one request and again twice a minute while open. It counts what
  you already hold in your bags and bank, and Buy next walks the list.
- **My auctions:** what has sold, what has been undercut and the price to relist at. One press cancels one auction, and "Cancel next undercut" walks down the beaten ones a press at a time.
- **Deals:** Scan the auction house reads every auction on your house (the game allows it every 15 minutes) and
  lists what is on sale at least a fifth under the market price on things that sell every day.

Nothing is posted, bought or cancelled unless you press the button for it: one press, one action. The one thing that runs on from a single press is collecting auction mail at the mailbox. Reading prices is
the only thing the addon does by itself. Scans and bank contents stay on your computer, and sellers' names are never
kept.

## Gold in and out

Every change in the gold you carry is filed under a heading (vendor sales, repairs, quests, looted coin, flights,
training, mail, trades, auction sales, purchases and deposits). A small panel on screen shows what came in and went out
for this sitting, today or the last seven days; `/wowfah overlay` shows and hides it, and the ledger window has a Gold
tab with the same figures. It needs nothing else installed.

## What to do with an item

With the Sync app's prices, tooltips say whether an item is better auctioned or sold to a vendor and what each leaves
you. The ledger window sorts your bags the same way, the Sell page of the wowfah tab lists what is worth posting, and
an Unsold tab says what to do with what came back.

## What it records

| Event | Where it comes from | What is kept |
|---|---|---|
| Sale | Auction house mail | Item, quantity, sale price, auction house cut |
| Purchase | Auction house mail | Item, quantity, price paid |
| Expired or cancelled | Auction house mail | Item and the deposit you lost |
| Posted | When you post an auction | Item, quantity, asking price, deposit |

It also notes the ids of your own auctions and the prices you browse past while the auction house is open.
Other players' names are never stored.

## Install

Unzip the download, then:

- **Windows:** double click `Windows - wowfah Ledger.bat` and choose 1.
- **Mac:** double click `Mac - wowfah Ledger.command` and choose 1.

The installer finds World of Warcraft, copies the `WowfahLedger` folder into
`_forever_/Interface/AddOns/` and tells you what to do next. Both installers are plain text scripts.
Run it again and choose 2 to find your saved ledger file and open the upload page.

By hand: copy the `WowfahLedger` folder into `World of Warcraft/_forever_/Interface/AddOns/`,
then restart the game or type `/reload`.

## Use

- Click the wowfah button on the minimap to open the ledger. There is also a button on the auction house and the
  mailbox. `/wowfah` does the same.
- **Manual upload** in the ledger window shows a code to paste at wowfah.com/ledger/upload. It needs nothing else.
- **Save and sync** (or `/sync`) is for people who run the optional wowfah Sync app for Windows and Mac (wowfah.com/sync): it
  reloads the interface so the game saves your ledger, and the app uploads it a few seconds later. The button is
  greyed out until the app is set up on the computer.
- `/wowfah export` shows a code to paste at wowfah.com/ledger/upload.
- `/wowfah path` tells you which saved file to upload.
- `/wowfah share on` or `/wowfah share off` controls whether your uploads add anonymous sale prices to the site.
- `/wowfah debug` saves technical details that help with bug reports.

The game only writes the saved file when you log out or the interface reloads (`/reload`), so do one of those before uploading the
saved file by hand.

## Getting your data onto wowfah.com

An addon cannot use the internet, so nothing is sent automatically. Either upload
`WTF/Account/YOUR_ACCOUNT/SavedVariables/WowfahLedger.lua`, or paste the export code.

## Development

The addon's files are at the top of this repository, which is the layout the addon sites expect.

- `luajit tests/run.lua` runs the logic against a fake mailbox, auction house and loot window.
- `tools/package.sh` builds two zips: the addon alone, and the addon with the installers from `installer/`.
- Pushing a tag such as `v0.6.0` publishes a release (see `.github/workflows/release.yml`).
- `Libs/` holds four small standard libraries, unchanged; see `Libs/README.md`.

Licence: MIT. Not affiliated with Blizzard Entertainment.
