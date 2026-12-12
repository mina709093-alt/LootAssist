-- (0.10.0) 다른 상수팩 애드온이 읽는 공개 함수 LootAssistAPI (읽기 전용)
-- KQuestGuide 추천 장비가 "내 직업·특성 기준 평가"를 쓰려고 만들었습니다.
-- 규칙: 내부 표(NS)를 그대로 넘기지 않고 항상 복사본을 돌려줍니다. 받는 쪽이 고쳐도 이 애드온은 바뀌지 않습니다.
--       호출하는 쪽은 rawget(_G, "LootAssistAPI")로 찾고, version을 확인한 뒤 pcall로 부릅니다.
-- 함수
--   API.version                    = 1 (함수나 결과 모양이 바뀌면 올림. 칸을 더하는 것만으로는 올리지 않음)
--   API.GetSpec()                  → { class, primary, primaryName, role, secondary, secondaryName, sim } 또는 nil(주 특성 미선택)
--   API.Evaluate(아이템번호|링크, { ignoreEquipped = true })
--                                  → { verdict, label, delta, new, cur, gain, fit, reasons = {...}, swapSlot, swapLabel,
--                                      needLevel, eligible, notGear, loading, spec, sim, usedSecondary, deltaP, curP } 또는 nil
--                                    deltaP·curP = 주 특성 기준 점수 차·지금 점수 (부 특성으로 판정해도 주 특성 기준)
--                                    deltaS·curS = (0.10.2) 부 특성 기준 점수 차·지금 점수 (부 특성을 안 골랐으면 nil)
--                                    deltaS·curS = (0.10.2) 부 특성 기준 점수 차·지금 점수 (부 특성을 안 골랐으면 nil)
--   API.Sources(아이템번호)         → { { dungeon = 던전 key, boss = 보스 이름(한글 우선), npc, chance, status }, ... }
--   API.DungeonBosses(던전 key)     → { status, bosses = { { npc, name, ko, rare, items = {...} }, ... } } 또는 nil
--   API.OnChange(fn)               → 특성·적중 보너스·장비·가방·레벨이 바뀌면 fn(이유)를 부름(pcall)
--   API.ItemPaths(아이템번호)       → (0.12.0) 획득 경로 후보 목록(Core/BiSSources.lua). 퀘스트 보상 먼저, 그다음 던전 보스
--                                    { type = "quest", quest, name, level, min, req, ilvl, side, done }  (KQuestGuide가 있을 때만)
--                                    { type = "boss", dungeon, boss, npc, chance, status, levels, instance(0.18.1) }
--                                    지금 받을 수 있는지는 부르는 쪽이 다시 확인. 잘못된 번호면 빈 표
--   API.BiS(아이템번호)            → (0.16.1) 계산해 둔 BiS 순위에서 칸별 3위 안이면 { text = "BiS 후보: 만렙(공격대 전) 머리 1위", list = { { tier, group, label, rank }, ... } }
--                                    아니면 nil. 계산을 걸지 않음(/전리품 bis·목표, 던전 입장 때 계산). 계산이 끝나면 OnChange("bis")
--   API.BiSList(갈래)              → (0.18.0) 갈래("final"|"raid"|"pre") 하나의 칸별 상위 3위. 상황 비서 [장비] 화면용
--                                    { tier, label, ready, cap, spec, class, total, loading, secured, worn, need,
--                                      groups = { { group, label, need, secured, worn, target, equipped = {번호...},
--                                                   items = { { id, rank, score, name, quality, state, stateText,
--                                                               paths = { { type, text, ...ItemPaths 칸 } } } } } }  (0.18.1) 경로 칸 전부 복사
--                                    계산 전이면 ready = false, groups = {}. 계산을 걸지 않음
--                                    (0.25.0) 제작 경로 칸: hasProf·rank(내 숙련)·need(남은 숙련)·source(배우는 곳 한 줄)·reagents
--                                             { { id, n, name, have, short } }·cost·costText(Auctionator)·makeable·makeN, 아이템 칸 makeable
--                                             (제작 비서 0.31.0 이상일 때만. 없으면 예전 칸만)
--   API.BiSStart(갈래)             → (0.18.0) 순위 계산 시작(화면 단추용). "ready" | "busy" | "NEED_SPEC" | "NO_PATHS"
--                                    결과는 메모리에만 두고 저장하지 않음. 끝나면 OnChange("bis")
local _, NS = ...

local API = { version = 1 }
local cache = {}     -- [링크..":"..ignoreEquipped] = 결과 복사본 (분석 중 결과는 넣지 않음)
local watchers = {}

local function copy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copy(v) end
  return o
end

local function Changed(why)
  cache = {}
  for _, fn in ipairs(watchers) do pcall(fn, why) end
end

local function Ready() return NS.db ~= nil end

function API.GetSpec()
  if not Ready() then return nil end
  local info = NS.GetPlayerInfo()
  local p, s = NS.GetActiveSpecs()
  local ps = NS.GetSpec(info.class, p)
  if not ps then return nil end
  local ss = NS.GetSpec(info.class, s)
  local wi = NS.WeightInfo(info.class, ps.key) or {}
  return { class = info.class, primary = ps.key, primaryName = ps.name, role = ps.role,
    secondary = ss and ss.key or nil, secondaryName = ss and ss.name or nil, sim = wi.sim and true or false }
end

local function LinkOf(x)
  if type(x) == "number" then return "item:" .. x end
  if type(x) == "string" and not NS.IsSecret(x) then return x end
  return nil
end

function API.Evaluate(x, opts)
  if not Ready() then return nil end
  local link = LinkOf(x)
  if not link then return nil end
  local ign = opts and opts.ignoreEquipped and true or false
  local key = link .. ":" .. tostring(ign)
  if cache[key] then return copy(cache[key]) end
  local ok, res = pcall(NS.EvaluateForMe, link, { ignoreEquipped = ign })
  if not ok or type(res) ~= "table" then return nil end
  local el = res.eligibility or {}
  local out = {
    verdict = res.verdict, label = res.label,
    delta = res.score and res.score.delta, new = res.score and res.score.new, cur = res.score and res.score.cur,
    spec = res.score and res.score.spec, sim = res.score and res.score.info and res.score.info.sim or false,
    gain = res.usedSecondary and res.gainS or res.gainP, fit = res.usedSecondary and res.fitS or res.fitP,
    usedSecondary = res.usedSecondary and true or false,
    deltaP = res.scoreP and res.scoreP.delta, curP = res.scoreP and res.scoreP.cur, -- 주 특성 기준
    deltaS = res.scoreS and res.scoreS.delta, curS = res.scoreS and res.scoreS.cur, -- (0.10.2) 부 특성 기준(부 특성을 골랐을 때만)
    reasons = copy(res.reasons or {}),
    swapSlot = res.swap and res.swap.slot, swapLabel = res.swap and res.swap.label,
    eligible = el.ok and true or false, notGear = el.notGear and true or false,
    needLevel = el.needLevel or ((res.item and res.item.reqLevel or 0) > NS.GetPlayerInfo().level and res.item.reqLevel or nil),
    loading = res.verdict == "LOADING",
  }
  if not out.loading then cache[key] = out end
  return copy(out)
end

function API.Sources(itemID)
  local list = NS.ItemSources and NS.ItemSources[itemID]
  local out = {}
  for _, s in ipairs(list or {}) do
    out[#out + 1] = { dungeon = s.dungeon.key, boss = NS.BossDisplayName(s.boss), npc = s.boss.npc,
      chance = s.chance, status = s.dungeon.status }
  end
  return out
end

function API.DungeonBosses(key)
  for _, d in ipairs(NS.DungeonData or {}) do
    if d.key == key then
      local bosses = {}
      for _, b in ipairs(d.bosses or {}) do
        bosses[#bosses + 1] = { npc = b.npc, name = b.name, ko = b.ko, rare = b.rare and true or false,
          items = copy(b.items or {}), drops = copy(b.drops) }
      end
      return { status = d.status, bosses = bosses }
    end
  end
  return nil
end

function API.ItemPaths(itemID)
  if not (NS.Paths and NS.Paths.For) then return {} end
  local ok, list = pcall(NS.Paths.For, itemID)
  if not ok or type(list) ~= "table" then return {} end
  return copy(list)
end

function API.BiS(itemID)
  local R = NS.BiSRank
  itemID = tonumber(itemID)
  if not (itemID and R and R.BadgeText) then return nil end
  local ok, text, list = pcall(R.BadgeText, itemID)
  if not ok or not text then return nil end
  local out = { text = text, list = {} }
  for _, e in ipairs(list or {}) do
    out.list[#out.list + 1] = { tier = e.tier, group = e.group, label = R.Label(e.group), rank = e.rank }
  end
  return out
end

-- (0.18.0) BiS 화면용 ------------------------------------------------------------
-- 칸(group) → 장비 칸 번호. 반지·장신구는 두 칸
local GROUP_SLOTS = { [11] = { 11, 12 }, [13] = { 13, 14 } }

local function equippedIn(g)
  local out = {}
  if type(GetInventoryItemID) ~= "function" then return out end
  for _, slot in ipairs(GROUP_SLOTS[g] or { g }) do
    local ok, id = pcall(GetInventoryItemID, "player", slot)
    if ok and type(id) == "number" and not (NS.IsSecret and NS.IsSecret(id)) then out[#out + 1] = id end
  end
  return out
end

-- 갈래 하나의 칸별 상위 3위·상태·얻는 곳(복사본). 계산 전이면 ready = false (계산은 걸지 않음)
function API.BiSList(tier)
  local R, P = NS.BiSRank, NS.BiSPlan
  tier = (R and R.NormTier) and R.NormTier(tier) or "final"
  local out = { tier = tier, label = (R and R.TIER_LABEL and R.TIER_LABEL[tier]) or tier, ready = false,
    secured = 0, worn = 0, need = 0, groups = {} }
  if not (R and R.Get) then return out end
  local ok, r = pcall(R.Get, tier)
  if not ok or type(r) ~= "table" or type(r.groups) ~= "table" then return out end
  out.ready, out.cap, out.spec, out.class, out.total, out.loading = true, r.cap, r.spec, r.class, r.total, r.loading
  local pr
  if P and P.Progress then
    local okP, v = pcall(P.Progress, r)
    if okP and type(v) == "table" then pr = v end
  end
  if pr then out.secured, out.worn, out.need = pr.secured or 0, pr.worn or 0, pr.total or 0 end
  local top = R.BADGE_TOP or 3
  for _, g in ipairs(R.ORDER or {}) do
    local list = r.groups[g]
    if type(list) == "table" and #list > 0 then
      local p = pr and pr.groups and pr.groups[g]
      local state = {}
      for _, it in ipairs((p and p.items) or {}) do state[it.e.id] = it.state end
      local row = { group = g, label = R.Label(g), need = (p and p.need) or 1, secured = (p and p.secured) or 0,
        worn = (p and p.worn) or 0, target = p and p.target and p.target.e and p.target.e.id or nil,
        equipped = equippedIn(g), items = {} }
      for i = 1, math.min(top, #list) do
        local e = list[i]
        local paths, makeable = {}, false
        for _, path in ipairs(e.paths or {}) do
          local c = copy(path) -- (0.18.1) 경로 칸 전부(quest·level·dungeon·boss·levels·recipe·learned·learn 등) + text
          -- (0.25.0) 제작 경로 자세히(제작 비서 0.31.0): source·need·reagents·cost·costText·makeable·makeN
          local b = NS.Paths and NS.Paths.CraftBrief and NS.Paths.CraftBrief(path)
          if b then
            c.source, c.need, c.reagents, c.cost, c.costText = b.source, b.need, b.reagents, b.cost, b.costText
            c.makeable, c.makeN, c.learned, c.hasProf, c.rank = b.makeable == true, b.makeN, b.learned == true, b.has, b.rank
            if c.learn == nil then c.learn = b.learnAt end
            if c.makeable then makeable = true end
          end
          local text
          if NS.Paths and NS.Paths.Text then
            local okT, s = pcall(NS.Paths.Text, c)
            if okT and type(s) == "string" then text = s end
          end
          c.text = text
          paths[#paths + 1] = c
        end
        local s = state[e.id] or "need"
        row.items[#row.items + 1] = { id = e.id, rank = e.rank or i, score = e.score, name = e.name, quality = e.quality,
          state = s, stateText = P and P.STATE_TEXT and P.STATE_TEXT[s] or s, paths = paths,
          makeable = makeable or nil } -- (0.25.0) 배운 레시피 + 재료가 있어 지금 만들 수 있음
      end
      out.groups[#out.groups + 1] = row
    end
  end
  return out
end

-- 순위 계산을 시작함(사용자가 화면에서 누를 때만). 결과는 메모리에만 둠, 끝나면 OnChange("bis")
--   → "ready"(이미 있음) | "busy"(계산 중) | "NEED_SPEC" | "NO_PATHS"
function API.BiSStart(tier)
  local R = NS.BiSRank
  if not (R and R.Start) then return "NO_PATHS" end
  local ok, r, why = pcall(R.Start, tier)
  if not ok then return "NO_PATHS" end
  if r then return "ready" end
  return why or "busy"
end

function API.OnChange(fn)
  if type(fn) == "function" then watchers[#watchers + 1] = fn end
end

NS.On("SPEC_CHANGED", function() Changed("spec") end)
NS.On("HIT_BONUS_CHANGED", function() Changed("hit") end)
NS.On("BIS_RANK_DONE", function() Changed("bis") end) -- (0.16.1)
do
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP" }) do
    pcall(f.RegisterEvent, f, e)
  end
  f:SetScript("OnEvent", function(_, e) Changed(e == "PLAYER_LEVEL_UP" and "level" or "gear") end)
end
-- 아이템 정보를 늦게 받으면 "분석 중"만 남으므로 따로 알리지 않음(분석 중 결과는 캐시하지 않음)

NS.API = API
LootAssistAPI = API
