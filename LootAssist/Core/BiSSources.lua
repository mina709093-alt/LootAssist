-- (0.12.0) BiS 1단계: 아이템 획득 경로 색인
-- 아이템 번호 하나로 "어디서 얻는지"를 모읍니다. 지금 모으는 경로:
--   · 던전 보스: 이 애드온의 던전 자료(NS.ItemSources)
--   · 퀘스트 보상: KQuestGuide가 있으면 그 보상 자료(KQG_REW)를 거꾸로 찾음. 퀘스트 이름·레벨·진영은 KQG.Q
-- 다른 애드온 자료는 실행 중에 읽기만 하고(rawget), 없으면 그 경로만 비웁니다.
-- 색인은 처음 부를 때 만듭니다(로드할 때는 아무것도 하지 않음). 저장 자료는 쓰지 않습니다.
--   · (0.17.0) 제작: 아제로스 비서 제작 모듈(Crafting 서비스 ForItem·CraftItems)이 있으면 그 레시피
--     (0.25.0) 제작 비서 0.31.0 이상이면 내 전문기술(hasProf·rank)과 자세히(CraftBrief: 배우는 곳·재료·비용·바로 제작)
-- 색인은 "후보 목록"입니다. 지금 받을 수 있는지는 부르는 쪽이 다시 확인합니다(완료·레벨·진영).
local _, NS = ...

local Paths = {}
NS.Paths = Paths

local questIndex, questSrc -- [아이템 번호] = { { quest, req, ilvl } }, 만들 때 쓴 KQG_REW 표

local function isSecret(v) return NS.IsSecret and NS.IsSecret(v) end

-- (0.17.0) 제작 비서 서비스(없거나 옛 버전이면 nil)
local function crafting()
  local AC = rawget(_G, "AzerothCompanion")
  if type(AC) ~= "table" or type(AC.Get) ~= "function" then return nil end
  local ok, CR = pcall(AC.Get, "Crafting")
  if not ok or type(CR) ~= "table" or type(CR.ForItem) ~= "function" or type(CR.CraftItems) ~= "function" then return nil end
  return CR
end
Paths.Crafting = crafting

-- (0.13.0) 공격대 지역 번호(KQG 퀘스트 자료의 지역 칸): 화산 심장부, 검은날개 둥지, 오닉시아 둥지,
-- 줄구룹(1977·옛 번호 19), 안퀴라즈 폐허·사원, 낙스라마스. 이 지역 퀘스트 보상 경로는 raid = true
Paths.RAID_ZONES = { [2717] = true, [2677] = true, [2159] = true, [1977] = true, [19] = true,
  [3429] = true, [3428] = true, [3456] = true }

-- KQG_REW[퀘스트] = { { 아이템, 아이템 레벨, 요구 레벨(0 = 퀘스트 최소 레벨), 분류, 하위 분류 }, ... }
local function buildQuestIndex()
  local rew = rawget(_G, "KQG_REW")
  if type(rew) ~= "table" then return nil end
  if questIndex and questSrc == rew then return questIndex end
  local idx = {}
  for qid, items in pairs(rew) do
    if type(qid) == "number" and type(items) == "table" then
      for _, it in ipairs(items) do
        local id = type(it) == "table" and it[1]
        if type(id) == "number" then
          local list = idx[id]
          if not list then list = {}; idx[id] = list end
          local dup = false
          for _, e in ipairs(list) do
            if e.quest == qid then dup = true break end
          end
          if not dup then
            list[#list + 1] = { quest = qid, ilvl = tonumber(it[2]), req = tonumber(it[3]) }
          end
        end
      end
    end
  end
  for _, list in pairs(idx) do
    table.sort(list, function(a, b) return a.quest < b.quest end)
  end
  questIndex, questSrc = idx, rew
  return idx
end

-- KQuestGuide 퀘스트 정보(있을 때만): 이름, 레벨, 최소 레벨, 시작 진영 글, 완료 여부
local function questInfo(qid)
  local K = rawget(_G, "KQG")
  if type(K) ~= "table" or type(K.Q) ~= "table" or type(K.F) ~= "table" then return nil end
  local out = {}
  -- (0.13.0) 완료 여부는 퀘스트 자료가 없어도 확인(BiS 순위에서 끝낸 퀘스트 보상을 빼야 함)
  if type(K.IsDone) == "function" then
    local ok, d = pcall(K.IsDone, qid)
    if ok and type(d) == "boolean" then out.done = d end
  end
  local r = K.Q[qid]
  if type(r) ~= "table" then return out end
  local F = K.F
  local name = F.NAME and r[F.NAME]
  if type(name) == "string" and not isSecret(name) then out.name = name end
  if F.LVL and type(r[F.LVL]) == "number" then out.level = r[F.LVL] end
  if F.MIN and type(r[F.MIN]) == "number" then out.min = r[F.MIN] end
  local s = F.START and r[F.START]
  if type(s) == "table" and type(s[7]) == "string" and s[7] ~= "" then out.side = s[7] end
  -- (0.13.0) 종족·직업 제한(비트 묶음, 0 또는 없음 = 모두)과 지역 번호
  if F.RACES and type(r[F.RACES]) == "number" and r[F.RACES] ~= 0 then out.races = r[F.RACES] end
  if F.CLASSES and type(r[F.CLASSES]) == "number" and r[F.CLASSES] ~= 0 then out.classes = r[F.CLASSES] end
  if F.ZONE and type(r[F.ZONE]) == "number" then out.zone = r[F.ZONE] end
  return out
end

-- 아이템 번호 → 경로 목록. 퀘스트 보상 먼저(퀘스트 번호 순), 그다음 던전 보스(자료 순)
function Paths.For(itemID)
  itemID = tonumber(itemID)
  local out = {}
  if not itemID then return out end
  local idx = buildQuestIndex()
  for _, e in ipairs((idx and idx[itemID]) or {}) do
    local p = { type = "quest", quest = e.quest, ilvl = e.ilvl, req = e.req }
    local info = questInfo(e.quest)
    if info then
      p.name, p.level, p.min, p.side, p.done = info.name, info.level, info.min, info.side, info.done
      p.races, p.classes, p.zone = info.races, info.classes, info.zone
      if info.zone and Paths.RAID_ZONES[info.zone] then p.raid = true end
      if p.req == 0 and info.min then p.req = info.min end
    end
    out[#out + 1] = p
  end
  for _, s in ipairs((NS.ItemSources and NS.ItemSources[itemID]) or {}) do
    out[#out + 1] = { type = "boss", dungeon = s.dungeon.key, boss = NS.BossDisplayName(s.boss),
      npc = s.boss.npc, chance = s.chance, status = s.dungeon.status, levels = s.dungeon.levels,
      instance = s.dungeon.instance } -- (0.18.1) instance: 던전 이름(GetRealZoneText)용
  end
  local CR = crafting()
  if CR then
    local ok, list = pcall(CR.ForItem, itemID)
    for _, e in ipairs((ok and type(list) == "table") and list or {}) do
      local p = { type = "craft", recipe = e.id, name = e.name, prof = e.prof, profName = e.profName,
        learned = e.learned == true, learn = e.learn, grade = e.grade, teach = e.teach, noSource = e.sources == nil }
      -- (0.25.0) 내 전문기술(제작 비서 0.31.0 ProfState): hasProf = true/false, 모르면 nil(판단하지 않음)
      local st = Paths.ProfState(CR, e.prof)
      if st then p.hasProf, p.rank, p.max = st.has == true, st.rank, st.max end
      out[#out + 1] = p
    end
  end
  return out
end

-- (0.25.0) 제작 비서의 전문기술 상태(없거나 옛 버전이면 nil). 같은 계산 안에서 여러 번 부르므로 짧게 기억
local profMemo, profMemoAt = {}, -1
function Paths.ProfState(CR, prof)
  if type(CR) ~= "table" or type(CR.ProfState) ~= "function" or prof == nil then return nil end
  local now = (GetTime and GetTime()) or 0
  if now ~= profMemoAt then profMemo, profMemoAt = {}, now end
  local m = profMemo[prof]
  if m == nil then
    local ok, st = pcall(CR.ProfState, prof)
    m = (ok and type(st) == "table") and st or false
    profMemo[prof] = m
  end
  return m or nil
end

-- (0.25.0) 제작 경로 자세히(제작 비서 0.31.0 RecipeBrief): 배우는 곳·재료·부족분 비용·바로 제작. 없으면 nil
function Paths.CraftBrief(p)
  if type(p) ~= "table" or p.type ~= "craft" then return nil end
  local CR = crafting()
  if not (CR and type(CR.RecipeBrief) == "function") then return nil end
  local ok, b = pcall(CR.RecipeBrief, p.recipe)
  if ok and type(b) == "table" then return b end
  return nil
end

-- (0.13.0) 경로가 하나라도 있는 아이템 번호 전체(번호 순). BiS 순위 계산의 후보 목록
function Paths.All()
  local seen, out = {}, {}
  local idx = buildQuestIndex()
  for id in pairs(idx or {}) do
    if not seen[id] then seen[id] = true; out[#out + 1] = id end
  end
  for id in pairs(NS.ItemSources or {}) do
    if type(id) == "number" and not seen[id] then seen[id] = true; out[#out + 1] = id end
  end
  local CR = crafting()
  if CR then
    local ok, items = pcall(CR.CraftItems)
    for id in pairs((ok and type(items) == "table") and items or {}) do
      if type(id) == "number" and not seen[id] then seen[id] = true; out[#out + 1] = id end
    end
  end
  table.sort(out)
  return out
end

-- 채팅용 한 줄
function Paths.Text(p)
  if p.type == "quest" then
    local t = ("퀘스트 보상: %s [%d]"):format(p.name or "이름 모름", p.quest)
    if p.level then t = t .. (" %d레벨"):format(p.level) end
    if p.side then t = t .. " (" .. p.side .. ")" end
    if p.done == true then t = t .. " - 완료함" end
    if p.raid then t = t .. " [공격대]" end
    return t
  elseif p.type == "boss" then
    local t = ("던전 보스: %s - %s"):format(p.dungeon, p.boss or "?")
    if p.chance then t = t .. (" (%.1f%%)"):format(p.chance) end
    if p.status and p.status ~= "verified" then t = t .. " [" .. p.status .. "]" end
    return t
  elseif p.type == "craft" then
    local t = ("제작: %s"):format(p.profName or tostring(p.prof or "?"))
    t = t .. (type(p.learn) == "number" and (" 숙련 %d"):format(p.learn) or " (배우는 숙련: 자료에 없음)")
    -- (0.25.0) 내 숙련: "(내 20, 15 남음)" / 전문기술이 없으면 "(내 전문기술 아님)"
    if p.hasProf == true and type(p.rank) == "number" and not p.learned then
      local need = type(p.learn) == "number" and math.max(0, p.learn - p.rank) or nil
      t = t .. (need and need > 0 and (" (내 %d, %d 남음)"):format(p.rank, need) or (" (내 %d)"):format(p.rank))
    elseif p.hasProf == false then
      t = t .. " (내 전문기술 아님)"
    end
    local name = p.name
    if not name and C_Spell and C_Spell.GetSpellName and p.recipe then
      local ok, n = pcall(C_Spell.GetSpellName, p.recipe)
      if ok and type(n) == "string" and not isSecret(n) then name = n end
    end
    t = t .. " - " .. (name or ("레시피 " .. tostring(p.recipe)))
    if p.learned then
      t = t .. (p.makeable and " (배움 · 바로 제작 가능)" or " (배움)")
    elseif p.source then
      t = t .. " (안 배움 · " .. p.source .. ")"
    else
      t = t .. " (안 배움" .. (p.noSource and ", 도안 획득처: 자료에 없음" or "") .. ")"
    end
    return t
  end
  return tostring(p.type)
end

-- 시험용: 색인을 비움
function Paths.Reset() questIndex, questSrc = nil, nil end
