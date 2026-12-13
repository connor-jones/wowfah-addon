-- The addon's words in the game's other languages. The English text is the key, so a line with no translation
-- is shown in English and nothing can come out empty. So far this covers what is written on item tooltips (and
-- the short phrases those lines share with the windows); the windows themselves are still in English.
--
--   ns.L["Market price"]                      -> the label in the game's language
--   ns.T("{n} sold", { n = 5 })               -> the same, with the named parts filled in
--
-- Columns: German, French, Spanish, Brazilian Portuguese, Korean, Traditional Chinese.

local _, ns = ...

local COLUMN = { deDE = 1, frFR = 2, esES = 3, esMX = 3, ptBR = 4, ptPT = 4, koKR = 5, zhTW = 6 }

local WORDS = {
  -- tooltip labels
  ["You sold"] = { "Du hast verkauft", "Vous avez vendu", "Vendiste", "Você vendeu", "내 판매가", "你的售價" },
  ["You paid"] = { "Du hast bezahlt", "Vous avez payé", "Pagaste", "Você pagou", "내 구매가", "你的買價" },
  ["Lowest you saw"] = { "Dein niedrigster Fund", "Plus bas vu", "Mínimo que viste", "Menor que você viu", "내가 본 최저가", "你看過的最低價" },
  ["Market price"] = { "Marktpreis", "Prix du marché", "Precio de mercado", "Preço de mercado", "시세", "市價" },
  ["Lowest listed"] = { "Niedrigstes Angebot", "Offre la plus basse", "Oferta más baja", "Menor oferta", "최저 등록가", "最低上架價" },
  ["Sold a day"] = { "Verkäufe pro Tag", "Ventes par jour", "Ventas al día", "Vendas por dia", "하루 판매량", "每日售出" },
  ["Sell-through"] = { "Verkaufsquote", "Taux de vente", "Tasa de venta", "Taxa de venda", "판매율", "售出率" },
  ["Price"] = { "Preis", "Prix", "Precio", "Preço", "가격", "價格" },
  ["14 days"] = { "14 Tage", "14 jours", "14 días", "14 dias", "14일", "14 天" },
  ["You hold"] = { "Du besitzt", "Vous avez", "Tienes", "Você tem", "보유", "你持有" },
  ["Your record"] = { "Deine Bilanz", "Votre bilan", "Tu historial", "Seu histórico", "내 기록", "你的紀錄" },
  ["Your sell-through"] = { "Deine Verkaufsquote", "Votre taux de vente", "Tu tasa de venta", "Sua taxa de venda", "내 판매율", "你的售出率" },
  ["Your profit"] = { "Dein Gewinn", "Votre profit", "Tu beneficio", "Seu lucro", "내 수익", "你的利潤" },
  ["Your loss"] = { "Dein Verlust", "Votre perte", "Tu pérdida", "Seu prejuízo", "내 손실", "你的虧損" },
  ["Best: auction"] = { "Am besten: Auktion", "Le mieux : enchère", "Lo mejor: subasta", "Melhor: leilão", "추천: 경매", "建議：拍賣" },
  ["Best: vendor"] = { "Am besten: Händler", "Le mieux : marchand", "Lo mejor: vendedor", "Melhor: vendedor", "추천: 상인", "建議：商人" },

  -- tooltip values
  ["{price} each"] = { "{price} pro Stück", "{price} pièce", "{price} cada uno", "{price} cada", "개당 {price}", "每個 {price}" },
  ["{price} each ({count})"] = { "{price} pro Stück ({count})", "{price} pièce ({count})", "{price} cada uno ({count})", "{price} cada ({count})", "개당 {price} ({count})", "每個 {price}（{count}）" },
  ["{n} sold"] = { "{n} verkauft", "{n} vendus", "{n} vendidos", "{n} vendidos", "{n}개 판매", "售出 {n}" },
  ["{n} bought"] = { "{n} gekauft", "{n} achetés", "{n} comprados", "{n} comprados", "{n}개 구매", "買入 {n}" },
  ["about {n}"] = { "etwa {n}", "environ {n}", "unos {n}", "cerca de {n}", "약 {n}", "約 {n}" },
  ["about {pct}%, {n} listed"] = { "etwa {pct} %, {n} im Angebot", "environ {pct} %, {n} en vente", "aprox. {pct} %, {n} a la venta", "cerca de {pct}%, {n} à venda", "약 {pct}%, 등록 {n}개", "約 {pct}%，上架 {n}" },
  ["{lo} to {hi}"] = { "{lo} bis {hi}", "{lo} à {hi}", "{lo} a {hi}", "{lo} a {hi}", "{lo} ~ {hi}", "{lo} 到 {hi}" },
  ["{got} of {of} sold, {pct}%"] = { "{got} von {of} verkauft, {pct} %", "{got} sur {of} vendus, {pct} %", "{got} de {of} vendidos, {pct} %", "{got} de {of} vendidos, {pct}%", "{of}개 중 {got}개 판매, {pct}%", "{of} 個中售出 {got} 個，{pct}%" },
  ["{price} each after the cut"] = { "{price} pro Stück nach der Gebühr", "{price} pièce après la commission", "{price} cada uno tras la comisión", "{price} cada após a taxa", "수수료 제외 개당 {price}", "扣除手續費後每個 {price}" },
  ["you keep {price} each"] = { "dir bleiben {price} pro Stück", "il vous reste {price} pièce", "te quedan {price} cada uno", "você fica com {price} cada", "개당 {price} 남음", "每個實得 {price}" },
  ["it rarely sells at auction"] = { "wird im Auktionshaus selten verkauft", "se vend rarement aux enchères", "rara vez se vende en subasta", "raramente vende no leilão", "경매에서는 거의 안 팔림", "在拍賣場很少賣出" },
  ["auction leaves {price}"] = { "die Auktion bringt {price}", "l'enchère laisse {price}", "la subasta deja {price}", "o leilão deixa {price}", "경매 시 {price} 남음", "拍賣實得 {price}" },
  ["sells fast"] = { "verkauft sich schnell", "se vend vite", "se vende rápido", "vende rápido", "빨리 팔림", "賣得快" },
  ["about {n} sell a day"] = { "etwa {n} Verkäufe pro Tag", "environ {n} ventes par jour", "unas {n} ventas al día", "cerca de {n} vendas por dia", "하루 약 {n}개 판매", "每天約售出 {n} 個" },
  ["rarely sells"] = { "verkauft sich selten", "se vend rarement", "rara vez se vende", "raramente vende", "거의 안 팔림", "很少賣出" },
  ["posted {n}"] = { "{n} eingestellt", "{n} mis en vente", "{n} publicados", "{n} anunciados", "등록 {n}", "上架 {n}" },
  ["sold {n}"] = { "{n} verkauft", "{n} vendus", "{n} vendidos", "{n} vendidos", "판매 {n}", "售出 {n}" },
  ["{n} came back"] = { "{n} kamen zurück", "{n} revenus", "{n} devueltos", "{n} voltaram", "반환 {n}", "退回 {n}" },
  ["{price} in deposits lost"] = { "{price} an Anzahlungen verloren", "{price} de dépôts perdus", "{price} perdidos en depósitos", "{price} perdidos em depósitos", "보증금 {price} 손실", "損失保管費 {price}" },
  ["level this week"] = { "diese Woche unverändert", "stable cette semaine", "sin cambios esta semana", "estável esta semana", "이번 주 변동 없음", "本週持平" },
  ["up {pct}% this week"] = { "diese Woche {pct} % höher", "en hausse de {pct} % cette semaine", "sube un {pct} % esta semana", "alta de {pct}% nesta semana", "이번 주 {pct}% 상승", "本週上漲 {pct}%" },
  ["down {pct}% this week"] = { "diese Woche {pct} % niedriger", "en baisse de {pct} % cette semaine", "baja un {pct} % esta semana", "queda de {pct}% nesta semana", "이번 주 {pct}% 하락", "本週下跌 {pct}%" },

  -- how long ago
  ["just now"] = { "gerade eben", "à l'instant", "ahora mismo", "agora mesmo", "방금", "剛剛" },
  ["{n}s ago"] = { "vor {n} Sek.", "il y a {n} s", "hace {n} s", "há {n} s", "{n}초 전", "{n} 秒前" },
  ["{n} min ago"] = { "vor {n} Min.", "il y a {n} min", "hace {n} min", "há {n} min", "{n}분 전", "{n} 分鐘前" },
  ["{n} h ago"] = { "vor {n} Std.", "il y a {n} h", "hace {n} h", "há {n} h", "{n}시간 전", "{n} 小時前" },
  ["{n} days ago"] = { "vor {n} Tagen", "il y a {n} jours", "hace {n} días", "há {n} dias", "{n}일 전", "{n} 天前" },

  -- where your own stock is
  ["{n} in bags"] = { "{n} in den Taschen", "{n} dans les sacs", "{n} en las bolsas", "{n} nas bolsas", "가방 {n}", "背包 {n}" },
  ["{n} in bank"] = { "{n} in der Bank", "{n} en banque", "{n} en el banco", "{n} no banco", "은행 {n}", "銀行 {n}" },
  ["{n} in account bank"] = { "{n} in der Accountbank", "{n} en banque de compte", "{n} en el banco de la cuenta", "{n} no banco da conta", "계정 은행 {n}", "帳號銀行 {n}" },
  ["{n} on {who}"] = { "{n} bei {who}", "{n} sur {who}", "{n} en {who}", "{n} em {who}", "{who} {n}", "{who} {n}" },
  ["more"] = { "mehr", "plus", "más", "mais", "외 다수", "更多" },
}

local column
function ns.SetLocale(code)
  column = COLUMN[code]
  ns.locale = column and code or "enUS"
end

ns.L = setmetatable({}, { __index = function(_, key)
  local row = column and WORDS[key]
  return row and row[column] or key
end })

-- the text for `key` with each {name} replaced by args.name; a name that was not given is left as written
function ns.T(key, args)
  local s = ns.L[key]
  if args then
    s = (s:gsub("{(%w+)}", function(name)
      local v = args[name]
      if v ~= nil then return tostring(v) end
    end))
  end
  return s
end

ns._words, ns._wordColumns = WORDS, COLUMN
ns.SetLocale(type(GetLocale) == "function" and GetLocale() or "enUS")
