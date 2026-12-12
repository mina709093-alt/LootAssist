-- (0.13.0) BiS 2단계: 내 특성 기준 칸별 BiS 후보 순위
-- 획득 경로가 있는 아이템(Core/BiSSources.lua NS.Paths)을 내 주 특성 점수(NS.SpecScore, 절대 점수)로 줄 세웁니다.
--   · tier "final": 60레벨에 입을 수 있는 것 중 공격대 것을 뺀 것 (만렙, 공격대 전 세팅)
--   · tier "raid" : 60레벨, 공격대 것만 (0.13.0: 공격대 지역 퀘스트 보상, 아이템 레벨 RAID_ILVL 초과)
--   · tier "pre"  : 내 레벨 + RANGE 안에서 입을 수 있고 경로도 열린 것, 공격대 것 뺌 (지금 구간 추천)
-- 퀘스트 보상은 끝낸 것, 다른 진영·다른 직업·다른 종족 전용(0.13.0)은 뺍니다.
-- 지금 장비 대비 점수는 쓰지 않습니다(장비에 따라 순위가 바뀌지 않게). 세트·특수 효과는 점수에 없습니다.
-- 계산은 부를 때만 하고(로드 때 아무것도 안 함), 여러 프레임에 나눠 하며 전투 중에는 쉽니다.
-- 저장 자료는 쓰지 않습니다. 결과는 같은 직업·특성·레벨이면 다시 계산하지 않고, 퀘스트를 끝내면 비웁니다.
local _, NS = ...

local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

local Rank = {}
NS.BiSRank = Rank

Rank.TOP = 10          -- 칸마다 남기는 후보 수
Rank.RANGE = 3         -- "지금 구간": 내 레벨 + 이만큼까지
Rank.BATCH = 30        -- 한 프레임에 보는 아이템 수
Rank.MAX_LEVEL = 60
Rank.RETRY = 2         -- 아이템 정보가 아직 없을 때 다시 보는 횟수
Rank.RETRY_DELAY = 1.5 -- 초
Rank.RAID_ILVL = 66    -- (0.13.0) 이보다 높은 아이템 레벨은 공격대 것으로 봄(T0.5 세트가 66)

-- 갈래 이름 정리: "pre"(지금 구간) / "final"(만렙, 공격대 전) / "raid"(만렙, 공격대)
local function normTier(t)
  if t == "pre" or t == "raid" then return t end
  return "final"
end
Rank.NormTier = normTier

-- 장비 부위 → 순위 칸(대표 칸 번호). 두 칸 부위(반지·장신구)는 한 목록으로 봅니다.
local GROUP = {
  INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CLOAK = 15,
  INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WRIST = 9, INVTYPE_HAND = 10,
  INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8,
  INVTYPE_FINGER = 11, INVTYPE_TRINKET = 13,
  INVTYPE_WEAPON = 16, INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONMAINHAND = 16,
  INVTYPE_WEAPONOFFHAND = 17, INVTYPE_SHIELD = 17, INVTYPE_HOLDABLE = 17,
  INVTYPE_RANGED = 18, INVTYPE_RANGEDRIGHT = 18, INVTYPE_THROWN = 18, INVTYPE_RELIC = 18,
}
Rank.GROUP = GROUP
Rank.ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 13, 16, 17, 18 }
local LABEL = { [11] = "반지", [13] = "장신구", [16] = "주무기", [17] = "보조장비", [18] = "원거리·유물" }
function Rank.Label(group) return LABEL[group] or (NS.SLOT_LABEL and NS.SLOT_LABEL[group]) or tostring(group) end

local itemCache = {} -- [아이템 번호] = 읽은 아이템 / false(장비 아님·읽을 수 없음)
local results = {}   -- [열쇠] = 결과
local job            -- 진행 중인 계산 하나
local waiting = {}   -- 다른 조건의 계산이 도는 동안 들어온 요청 { tier, cbs }: 끝나면 차례로 시작

-- 아이템 하나 읽기: 아이템 / false / nil(아직 정보 없음)
local function readItem(id)
  local c = itemCache[id]
  if c ~= nil then return c end
  local loc
  if GetItemInfoInstant then
    local ok, _, _, _, l = pcall(GetItemInfoInstant, id)
    if ok then loc = l end
  end
  if loc and not GROUP[loc] then itemCache[id] = false return false end
  local it, state = NS.ReadItem("item:" .. id)
  if it then
    if not GROUP[it.equipLoc] then it = false end
    itemCache[id] = it
    return it
  end
  if state == "loading" then return nil end
  if loc then itemCache[id] = false end -- 부위도 모르면 기록하지 않음(다음에 다시 읽어 봄)
  return false
end

local function myFaction()
  local f = UnitFactionGroup and UnitFactionGroup("player")
  return (f == "Horde") and "H" or "A"
end

-- (0.13.0) 퀘스트 종족·직업 제한 비트 번호 (KQuestGuide와 같은 방식: 포에버 종족 95번부터는 -63)
local function myBits()
  local raceBit, classBit
  local ok, _, _, raceID = pcall(UnitRace, "player")
  if ok and type(raceID) == "number" then
    if raceID >= 95 then raceBit = raceID - 63 else raceBit = raceID - 1 end
  end
  local ok2, _, _, classID = pcall(UnitClass, "player")
  if ok2 and type(classID) == "number" then classBit = classID - 1 end
  return raceBit, classBit
end

-- 비트 묶음에 내 번호가 있는지 (묶음이 없거나 내 번호를 모르면 통과)
local function hasBit(mask, b)
  if not mask or mask == 0 or not b then return true end
  return math.floor(mask / (2 ^ b)) % 2 == 1
end

-- 이 아이템을 얻는 경로 중 지금 쓸 수 있는 것
local function openPaths(id, j, it)
  local out = {}
  local ok, list = pcall(NS.Paths.For, id)
  if not ok or type(list) ~= "table" then return out end
  for _, p in ipairs(list) do
    local use = false
    if p.type == "quest" then
      use = p.done ~= true and (not p.side or p.side:find(j.side, 1, true) ~= nil)
        and hasBit(p.classes, j.classBit) and hasBit(p.races, j.raceBit)
      if use and j.tier == "pre" then
        local need = p.min or p.req or p.level
        use = (need == nil) or need <= j.cap
      end
    elseif p.type == "boss" then
      use = true
      if j.tier == "pre" and type(p.levels) == "table" and p.levels[1] then use = p.levels[1] <= j.cap end
    elseif p.type == "craft" then
      use = true -- (0.17.0) 제작품은 직접 못 만들어도 사거나 부탁할 수 있음(레벨은 아이템 요구 레벨로 거름)
      -- (0.25.0) 획득 시 귀속(bindType 1) 제작품은 내가 그 전문기술을 가져야만 얻음. 모르면(hasProf nil) 그대로 둠
      if it and it.bindType == 1 and p.hasProf == false then use = false end
    end
    if use then out[#out + 1] = p end
  end
  return out
end

-- 아이템 하나를 후보로 넣을지 보고 넣음
-- (0.13.0) 공격대 갈래: 공격대 지역 퀘스트 경로이거나 아이템 레벨이 RAID_ILVL보다 높으면 "공격대".
--   tier "raid"는 공격대 것만, 나머지 갈래는 공격대 것을 뺍니다.
local function consider(j, id, it)
  if (it.reqLevel or 0) > j.cap then return end
  if j.noTwoHand and it.equipLoc == "INVTYPE_2HWEAPON" then return end -- (0.18.0) 방패 드는 탱커는 양손 무기를 뺌
  local el = NS.CheckEligibility(it, j.class, math.min(j.cap, Rank.MAX_LEVEL))
  if not el.ok or el.nonPrimaryArmor then return end
  local score = NS.SpecScore(it, j.class, j.spec)
  if not score or score <= 0 then return end
  local raidItem = (it.itemLevel or 0) > Rank.RAID_ILVL
  local wantRaid = (j.tier == "raid")
  local paths = {}
  for _, p in ipairs(openPaths(id, j, it)) do
    if (raidItem or p.raid == true) == wantRaid then paths[#paths + 1] = p end
  end
  if #paths == 0 then return end
  local g = GROUP[it.equipLoc]
  local list = j.groups[g]
  if not list then list = {}; j.groups[g] = list end
  list[#list + 1] = { id = id, score = score, ilvl = it.itemLevel, req = it.reqLevel,
    equipLoc = it.equipLoc, name = it.name, quality = it.quality, paths = paths, raid = wantRaid or nil }
end

-- (0.18.0) 방패를 드는 탱커(전사·성기사 방어)인지. 주무기 칸이 한손·양손을 한 줄로 비교해서,
--   점수식이 무기 공격력·체력을 보는 탱커에겐 양손 지팡이가 1위로 올라왔음(2026-12-06 게임 확인)
function Rank.NoTwoHand(class, spec)
  local s = NS.GetSpec and NS.GetSpec(class, spec)
  local c = NS.Classes and NS.Classes[class]
  return (s and s.role == "TANK" and c and c.armor and c.armor.SHIELD) and true or false
end

local function keyOf(tier, class, spec, cap) return table.concat({ tier, class, spec, cap }, "|") end

local function finish(j)
  local out = { tier = j.tier, class = j.class, spec = j.spec, level = j.level, cap = j.cap,
    groups = {}, total = j.total, loading = #j.pending }
  for g, list in pairs(j.groups) do
    table.sort(list, function(a, b)
      if a.score ~= b.score then return a.score > b.score end
      return a.id < b.id
    end)
    local top = {}
    for i = 1, math.min(Rank.TOP, #list) do
      list[i].rank = i
      top[i] = list[i]
    end
    out.groups[g] = top
  end
  results[j.key] = out
  job = nil
  for _, cb in ipairs(j.callbacks) do NS.Safe(cb, out) end
  if NS.BiSPlan and NS.BiSPlan.OnRankDone then NS.Safe(NS.BiSPlan.OnRankDone) end -- (0.16.0) 진행 기록 갱신
  if NS.Fire then NS.Fire("BIS_RANK_DONE", out.tier) end -- (0.16.1) 공개 함수 쪽에 알림(LootAssistAPI.OnChange "bis")
  local q = waiting
  waiting = {}
  for _, w in ipairs(q) do
    if #w.cbs == 0 then NS.Safe(Rank.Start, w.tier) end
    for _, cb in ipairs(w.cbs) do NS.Safe(Rank.Start, w.tier, cb) end
  end
  return out
end

-- 무거운 읽기(능력치·툴팁) 전에 부위·종류만으로 거름: 순위 칸이 아니거나 못 입는(주 방어구 아닌) 것은 건너뜀
local instantCache = {} -- [아이템 번호] = { loc, class, sub } / false
local function quickSkip(j, id)
  if not GetItemInfoInstant then return false end
  local c = instantCache[id]
  if c == nil then
    local ok, _, _, _, loc, _, cls, sub = pcall(GetItemInfoInstant, id)
    c = (ok and loc and loc ~= "") and { loc, cls, sub } or false
    instantCache[id] = c
  end
  if not c then return false end -- 모르면 읽어 봄
  if not GROUP[c[1]] then return true end
  local light = { equipLoc = c[1], isWeapon = (c[2] == 2), isArmor = (c[2] == 4), subclassID = c[3] }
  local el = NS.CheckEligibility(light, j.class, math.min(j.cap, Rank.MAX_LEVEL))
  return (not el.ok) or el.nonPrimaryArmor == true
end

-- 남은 것을 n개까지 봄. 다 보면 true
local function step(j, n)
  local done = 0
  while done < n do
    local id = j.queue[j.pos]
    if not id then break end
    j.pos = j.pos + 1
    done = done + 1
    local it = (not quickSkip(j, id)) and readItem(id)
    if it == nil then
      j.pending[#j.pending + 1] = id
    elseif it then
      consider(j, id, it)
    end
  end
  if j.queue[j.pos] then return false end
  -- 한 바퀴 끝: 정보가 없던 것은 잠시 뒤 다시
  if #j.pending > 0 and j.retry < Rank.RETRY then
    if j.sync then
      j.retry = j.retry + 1
      j.queue, j.pos, j.pending = j.pending, 1, {}
      return false
    end
    if not j.waitUntil then j.waitUntil = GetTime() + Rank.RETRY_DELAY end
    if GetTime() < j.waitUntil then return false end
    j.waitUntil = nil
    j.retry = j.retry + 1
    j.queue, j.pos, j.pending = j.pending, 1, {}
    return false
  end
  return true
end

local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self)
  local j = job
  if not j then self:Hide() return end
  if InCombatLockdown and InCombatLockdown() then return end
  local ok, fin = pcall(step, j, Rank.BATCH)
  if not ok then
    job = nil
    self:Hide()
    NS.Safe(error, fin)
    return
  end
  if fin then
    self:Hide()
    local ok2, err = pcall(finish, j)
    if not ok2 then
      job = nil
      NS.Safe(error, err)
    end
  end
end)

-- 계산 조건(직업·특성·레벨). 특성이 없으면 nil, "NEED_SPEC"
local function conditions(tier)
  local info = NS.GetPlayerInfo()
  local spec = NS.GetActiveSpecs()
  if not spec then return nil, "NEED_SPEC" end
  if not NS.GetSpec(info.class, spec) then return nil, "NEED_SPEC" end
  local level = info.level or 1
  local cap = (tier == "pre") and math.min(level + Rank.RANGE, Rank.MAX_LEVEL) or Rank.MAX_LEVEL
  return { tier = tier, class = info.class, spec = spec, level = level, cap = cap }
end

-- 이미 계산한 결과(없으면 nil)
function Rank.Get(tier)
  tier = normTier(tier)
  local c = conditions(tier)
  if not c then return nil end
  return results[keyOf(tier, c.class, c.spec, c.cap)]
end

-- 순위 계산을 시작함. 결과가 있으면 바로 onDone(결과). opts.sync = 한 번에 다 계산(시험용)
-- 돌려주는 값: 결과(이미 있거나 sync일 때) 또는 nil, 이유("NEED_SPEC", "NO_PATHS", "busy")
function Rank.Start(tier, onDone, opts)
  tier = normTier(tier)
  local c, why = conditions(tier)
  if not c then return nil, why end
  if not (NS.Paths and NS.Paths.All) then return nil, "NO_PATHS" end
  local key = keyOf(tier, c.class, c.spec, c.cap)
  local have = results[key]
  if have and (have.loading or 0) > 0 then
    results[key], have = nil, nil -- 정보를 못 받은 아이템이 있던 결과는 다시 계산(읽은 아이템은 기억해 둠)
  end
  if have then
    if onDone then NS.Safe(onDone, have) end
    return have
  end
  if job then
    if job.key == key then
      if onDone then job.callbacks[#job.callbacks + 1] = onDone end
      return nil, "busy"
    end
    if not (opts and opts.sync) then
      waiting[#waiting + 1] = { tier = tier, cbs = { onDone } }
      return nil, "busy"
    end
    waiting[#waiting + 1] = { tier = job.tier, cbs = job.callbacks } -- 시험용 sync: 옛 계산은 뒤로 미룸
    job = nil
  end
  local raceBit, classBit = myBits()
  local j = { key = key, tier = tier, class = c.class, spec = c.spec, level = c.level, cap = c.cap,
    side = myFaction(), raceBit = raceBit, classBit = classBit, queue = NS.Paths.All(), pos = 1, pending = {}, retry = 0, groups = {},
    callbacks = {}, sync = opts and opts.sync }
  j.noTwoHand = Rank.NoTwoHand(c.class, c.spec)
  j.total = #j.queue
  if onDone then j.callbacks[1] = onDone end
  job = j
  if j.sync then
    while not step(j, 100000) do end
    return finish(j)
  end
  driver:Show()
  return nil, "busy"
end

-- 아이템 하나의 순위(계산해 둔 결과에서만 찾음): { tier, group, rank, score } 목록
function Rank.Info(itemID)
  itemID = tonumber(itemID)
  local out = {}
  if not itemID then return out end
  for _, tier in ipairs({ "pre", "final", "raid" }) do
    local r = Rank.Get(tier)
    for g, list in pairs((r and r.groups) or {}) do
      for _, e in ipairs(list) do
        if e.id == itemID then out[#out + 1] = { tier = tier, group = g, rank = e.rank, score = e.score, paths = e.paths } end
      end
    end
  end
  return out
end

-- 품질 색(0 하급 ~ 5 전설). 게임 전역 색 표에 기대지 않음
local QUALITY_COLOR = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }

-- 채팅용: 아이템 링크. 게임 캐시에서 밀려나 링크를 못 받으면 번호로 링크를 직접 만듦
--   (0.15.0) 예전엔 "[이름]" 글자만 찍어 마우스를 올려도 툴팁이 안 떴음
local function linkOf(e)
  if C_Item and C_Item.GetItemInfo then
    local ok, _, link = pcall(C_Item.GetItemInfo, e.id)
    if ok and type(link) == "string" and not (NS.IsSecret and NS.IsSecret(link)) then return link end
  end
  local color = QUALITY_COLOR[e.quality or 1] or "ffffff"
  return ("|cff%s|Hitem:%d|h[%s]|h|r"):format(color, e.id, tostring(e.name or e.id))
end
Rank.LinkOf = linkOf -- 시험용

Rank.SHOW = 3 -- 채팅에 칸마다 보여 주는 수

local function printResult(r)
  local spec = NS.GetSpec(r.class, r.spec)
  local head = (r.tier == "pre") and ("지금 구간(%d레벨까지)"):format(r.cap)
    or (r.tier == "raid") and "만렙 공격대" or "만렙(공격대 전)"
  NS.Print(("장비 목표 후보 - %s, %s 기준 (후보 %d개 중)"):format(head, spec and spec.name or r.spec, r.total or 0))
  local P = NS.BiSPlan -- (0.16.0) 가진 것 표시
  local any = false
  for _, g in ipairs(Rank.ORDER) do
    local list = r.groups[g]
    if list and #list > 0 then
      any = true
      local parts = {}
      for i = 1, math.min(Rank.SHOW, #list) do
        local e = list[i]
        parts[#parts + 1] = ("%d. %s %.1f%s"):format(i, linkOf(e), e.score, (P and P.Mark) and P.Mark(e.id) or "")
      end
      NS.Print(("  %s: %s"):format(Rank.Label(g), table.concat(parts, "  ")))
      local p = list[1].paths[1]
      if p and NS.Paths.Text then NS.Print("      1위 얻는 곳: " .. NS.Paths.Text(p)) end
    end
  end
  if not any then NS.Print("  찾은 후보가 없습니다.") end
  if (r.loading or 0) > 0 then
    NS.Print(("  아이템 정보를 아직 못 받은 것이 %d개 있습니다. 잠시 뒤 다시 해 보세요."):format(r.loading))
  end
  NS.Print("  점수는 능력치 가중치 합이라 세트·특수 효과는 빠져 있습니다. /전리품 경로 [번호]로 얻는 곳을 자세히 봅니다.")
end

-- /전리품 bis [지금]
function NS.ShowBiSRank(arg)
  local a = (arg or ""):lower()
  local tier = "final"
  if a:find("지금", 1, true) or a:find("pre", 1, true) then tier = "pre"
  elseif a:find("공격대", 1, true) or a:find("raid", 1, true) then tier = "raid" end
  local r, why = Rank.Start(tier, printResult)
  if r then return end -- 이미 있던 결과는 onDone에서 찍음
  if why == "NEED_SPEC" then
    NS.Print("주 특성을 먼저 골라 주세요(/전리품 창).")
  elseif why == "NO_PATHS" then
    NS.Print("경로 기능을 불러오지 못했습니다.")
  else
    NS.Print("장비 목표 후보를 계산하는 중입니다. 끝나면 여기에 보여 드립니다(전투 중에는 쉽니다).")
  end
end

-- (0.14.0) 주사위 창 BiS 표시 ---------------------------------------------------
Rank.BADGE_TOP = 3 -- 이 순위 안이면 BiS 후보로 표시
Rank.TIER_LABEL = { pre = "지금 구간", final = "만렙(공격대 전)", raid = "공격대" }
local BADGE_FINAL = { BID = true, BID_STRONG = true, YIELD = true, YIELD_MAYBE = true }

-- 이 추천에 BiS 표시를 붙일 수 있는 판정인지
function Rank.CanBadge(r) return type(r) == "table" and BADGE_FINAL[r.final] == true end

-- 세 갈래 순위가 모두 계산돼 있는지
function Rank.AllReady()
  return Rank.Get("pre") ~= nil and Rank.Get("final") ~= nil and Rank.Get("raid") ~= nil
end

-- 계산해 둔 결과에서 BADGE_TOP 안에 드는 갈래 목록(없으면 nil)
function Rank.Badge(itemID)
  local out
  for _, e in ipairs(Rank.Info(itemID)) do
    if e.rank <= Rank.BADGE_TOP then
      out = out or {}
      out[#out + 1] = e
    end
  end
  return out
end

-- 세 갈래 순위를 미리 계산해 둠(이미 있으면 그대로). onDone은 갈래 하나가 끝날 때마다 불림
function Rank.Warm(onDone)
  for _, tier in ipairs({ "pre", "final", "raid" }) do
    if not Rank.Get(tier) then Rank.Start(tier, onDone) end
  end
end

-- (0.15.0) BiS 표시 문구: "BiS 후보: 갈래 칸 N위, ..." 와 그 목록(없으면 nil). 계산해 둔 결과만 읽음
function Rank.BadgeText(itemID)
  local list = Rank.Badge(itemID)
  if not list then return nil end
  -- 만렙이면 "지금 구간"과 "만렙(공격대 전)" 순위가 같음: 같은 칸·같은 순위면 지금 구간 줄은 뺌
  local fin = {}
  for _, e in ipairs(list) do if e.tier == "final" then fin[e.group] = e.rank end end
  local kept = {}
  for _, e in ipairs(list) do
    if not (e.tier == "pre" and fin[e.group] == e.rank) then kept[#kept + 1] = e end
  end
  local parts = {}
  for _, e in ipairs(kept) do
    parts[#parts + 1] = ("%s %s %d위"):format(Rank.TIER_LABEL[e.tier] or e.tier, Rank.Label(e.group), e.rank)
  end
  return "BiS 후보: " .. table.concat(parts, ", "), kept
end

-- 최종 추천(NS.Advise 결과)에 BiS 표시를 덧씌움. 붙였으면 true
--   입찰 추천이면 "적극 입찰"로 올림. 양보 추천은 판정은 두고 표시만. 차비·장비 아님·정보 부족은 건드리지 않음
function NS.ApplyBiS(r, itemID)
  if type(r) ~= "table" or r.bis or not BADGE_FINAL[r.final] then return false end
  local text, list = Rank.BadgeText(itemID)
  if not text then return false end
  r.bis = list
  r.bisText = text
  r.reasons = r.reasons or {}
  table.insert(r.reasons, 1, r.bisText)
  if r.final == "BID" or r.final == "BID_STRONG" then
    local v = NS.FINAL.BID_STRONG
    r.final, r.label = "BID_STRONG", v.label
    r.colored = "|cff" .. v.color .. v.label .. "|r"
  end
  r.colored = "|cffffd100[BiS]|r " .. (r.colored or "")
  return true
end

-- 퀘스트를 끝내면 받을 수 있는 보상이 바뀌므로 결과를 비움
local ev = CreateFrame("Frame")
ev:RegisterEvent("QUEST_TURNED_IN")
ev:SetScript("OnEvent", function() results = {} end)

-- 시험용
function Rank.Reset()
  itemCache, results, job, instantCache, waiting = {}, {}, nil, {}, {}
  driver:Hide()
end
