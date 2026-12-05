-- (0.16.0) BiS 6단계: 캐릭터별 진행 기록(가진 적 있는 BiS 후보)과 상태 계산, /전리품 목표
--   저장: LootAssistDB.chars["이름-서버"].bis = { got = { [번호] = 시각 }, manual = { [번호] = "skip" | "done" } }
--   기록할 것이 생길 때만 만든다(로드 때는 아무것도 쓰지 않음). 상태는 저장하지 않고 그때 계산한다.
local _, NS = ...

local Plan = {}
NS.BiSPlan = Plan

Plan.TIERS = { "pre", "final", "raid" }
Plan.NEED = { [11] = 2, [13] = 2 } -- 반지·장신구는 두 개를 채워야 확보
Plan.TOP = 3 -- 이 순위 안에서 목표를 고름(주사위·툴팁 BiS와 같은 기준)
Plan.DELAY = 1 -- 가방·장비 변화를 모아서 훑는 시간(초)

local function rank() return NS.BiSRank end

-- 저장 표: create 가 없으면 있을 때만 돌려줌
local function store(create)
  if not (NS.db and NS.Char) then return nil end
  local c = NS.Char()
  if type(c.bis) ~= "table" then
    if not create then return nil end
    c.bis = {}
  end
  local b = c.bis
  if create then
    if type(b.got) ~= "table" then b.got = {} end
    if type(b.manual) ~= "table" then b.manual = {} end
  end
  return b
end

local function num(v)
  if v == nil or (NS.IsSecret and NS.IsSecret(v)) then return nil end
  return tonumber(v)
end

-- 지금 낀 것: { [번호] = 칸 수 }
local function equippedIDs()
  local out = {}
  local getID = rawget(_G, "GetInventoryItemID")
  for slot = 1, 19 do
    local id
    if getID then
      local ok, v = pcall(getID, "player", slot)
      if ok then id = num(v) end
    end
    if id then out[id] = (out[id] or 0) + 1 end
  end
  return out
end

-- 가방(0~4)에 있는 것: { [번호] = 개수(칸 기준) }
local function bagIDs()
  local out = {}
  local C = C_Container
  local numSlots = (C and C.GetContainerNumSlots) or rawget(_G, "GetContainerNumSlots")
  local getID = (C and C.GetContainerItemID) or rawget(_G, "GetContainerItemID")
  local getLink = (C and C.GetContainerItemLink) or rawget(_G, "GetContainerItemLink")
  if not numSlots then return out end
  for bag = 0, 4 do
    local ok, n = pcall(numSlots, bag)
    for s = 1, (ok and type(n) == "number") and n or 0 do
      local id
      if getID then
        local ok2, v = pcall(getID, bag, s)
        if ok2 then id = num(v) end
      elseif getLink then
        local ok2, l = pcall(getLink, bag, s)
        if ok2 and type(l) == "string" and not NS.IsSecret(l) then id = tonumber(l:match("item:(%d+)")) end
      end
      if id then out[id] = (out[id] or 0) + 1 end
    end
  end
  return out
end

-- 은행: 비서(AzerothCompanion)가 있을 때만 앎. 모르면 nil
local function bankCount(id)
  local AC = rawget(_G, "AzerothCompanion")
  local C = type(AC) == "table" and AC.Character
  if not (type(C) == "table" and type(C.CountItem) == "function") then return nil end
  local ok, per = pcall(C.CountItem, id)
  if not ok or type(per) ~= "table" then return nil end
  local rec = per[NS.CharKey()]
  return type(rec) == "table" and num(rec.bank) or 0
end

-- 계산해 둔 순위에 든 아이템 번호들(칸별 10위 안): { [번호] = true }
local function candidates()
  local out, any = {}, false
  local R = rank()
  if not R then return out, false end
  for _, tier in ipairs(Plan.TIERS) do
    local r = R.Get(tier)
    for _, list in pairs((r and r.groups) or {}) do
      for _, e in ipairs(list) do out[e.id] = true; any = true end
    end
  end
  return out, any
end

-- 지금 낀 것·가방에 있는 순위 후보를 got 에 기록. 기록한 개수를 돌려줌
function Plan.Scan()
  local cand, any = candidates()
  if not any then return 0 end
  local eq, bag = equippedIDs(), bagIDs()
  local n, b = 0, nil
  for id in pairs(cand) do
    if eq[id] or bag[id] then
      b = b or store(true)
      if not b.got[id] then
        b.got[id] = time()
        n = n + 1
      end
    end
  end
  return n
end

-- 아이템 하나의 상태(저장하지 않음)
--   "skip"(직접 뺌) / "equipped"(착용 중) / "have"(가방·은행) / "done"(직접 완료) / "got"(가진 적 있음) / "need"(미획득)
function Plan.State(id, eq, bag)
  id = tonumber(id)
  if not id then return "need" end
  local b = store(false)
  local m = b and b.manual and b.manual[id]
  if m == "skip" then return "skip" end
  eq = eq or equippedIDs()
  if eq[id] then return "equipped" end
  bag = bag or bagIDs()
  if bag[id] or (bankCount(id) or 0) > 0 then return "have" end
  if m == "done" then return "done" end
  if b and b.got and b.got[id] then return "got" end
  return "need"
end

Plan.STATE_TEXT = {
  equipped = "|cff33ff66착용|r", have = "|cff66ccff보유|r", done = "|cff66ccff완료|r",
  got = "|cffa8a8a8가진 적 있음|r", better = "|cffa8a8a8더 좋은 것 확보|r", skip = "|cff808080뺌|r", need = "|cffff7f3f미획득|r",
}

-- /전리품 bis 결과용 짧은 표시(가진 것만)
function Plan.Mark(id, eq, bag)
  local s = Plan.State(id, eq, bag)
  if s == "equipped" then return " |cff33ff66[착용]|r" end
  if s == "have" then return " |cff66ccff[보유]|r" end
  if s == "done" then return " |cff66ccff[완료]|r" end
  return ""
end

-- 확보로 치는 상태
local SECURED = { equipped = true, have = true, done = true, got = true }

-- 순위 결과 하나의 칸별 진행: { groups = { [칸] = { need, secured, worn, target, items } }, secured, worn, total }
function Plan.Progress(r)
  local out = { groups = {}, secured = 0, worn = 0, total = 0 }
  if not (r and r.groups) then return out end
  local eq, bag = equippedIDs(), bagIDs()
  local R = rank()
  for _, g in ipairs(R.ORDER) do
    local list = r.groups[g]
    if list and #list > 0 then
      local need = Plan.NEED[g] or 1
      local p = { need = need, secured = 0, worn = 0, items = {} }
      local seen = {}
      for i = 1, math.min(Plan.TOP, #list) do
        local e = list[i]
        if not seen[e.id] then -- 같은 아이템이 두 번 나오면(고유 아님) 한 번만 셈
          seen[e.id] = true
          local s = Plan.State(e.id, eq, bag)
          p.items[#p.items + 1] = { e = e, state = s }
          if SECURED[s] then
            -- 같은 것(고유 아님)을 여러 개 끼거나 가졌으면 그만큼 셈(반지·장신구 두 칸)
            local copies = (eq[e.id] or 0) + (bag[e.id] or 0)
            p.secured = p.secured + math.max(1, math.min(copies, need))
          end
          if s == "equipped" then p.worn = p.worn + math.min(eq[e.id] or 1, need) end
        end
      end
      -- 칸을 이미 채웠으면 남은 미획득은 "더 좋은 것 확보"
      if p.secured >= need then
        for _, it in ipairs(p.items) do if it.state == "need" then it.state = "better" end end
      end
      p.secured, p.worn = math.min(p.secured, need), math.min(p.worn, need)
      -- 다음 목표: 칸을 다 본 뒤, 아직 못 채웠으면 순위가 가장 높은 미획득
      if p.secured < need then
        for _, it in ipairs(p.items) do
          if it.state == "need" then p.target = { e = it.e, state = it.state }; break end
        end
      end
      out.groups[g] = p
      out.total = out.total + need
      out.secured = out.secured + p.secured
      out.worn = out.worn + p.worn
    end
  end
  return out
end

local function linkOf(e)
  local R = rank()
  return (R and R.LinkOf) and R.LinkOf(e) or ("[" .. tostring(e.name or e.id) .. "]")
end

local function printProgress(r)
  local R = rank()
  local head = (r.tier == "pre") and ("지금 구간(%d레벨까지)"):format(r.cap or 0)
    or (r.tier == "raid") and "만렙 공격대" or "만렙(공격대 전)"
  local pr = Plan.Progress(r)
  NS.Print(("장비 목표 진행 - %s: BiS 확보 %d / 착용 %d (칸 %d개 중, 칸별 %d위 안)")
    :format(head, pr.secured, pr.worn, pr.total, Plan.TOP))
  for _, g in ipairs(R.ORDER) do
    local p = pr.groups[g]
    if p then
      local parts = {}
      for _, it in ipairs(p.items) do
        parts[#parts + 1] = ("%d. %s %s"):format(it.e.rank or 0, linkOf(it.e), Plan.STATE_TEXT[it.state] or it.state)
      end
      local done = p.secured >= p.need and "|cff33ff66확보|r" or ("%d/%d"):format(p.secured, p.need)
      NS.Print(("  %s [%s]: %s"):format(R.Label(g), done, table.concat(parts, "  ")))
      if p.target then
        local path = p.target.e.paths and p.target.e.paths[1]
        if path and NS.Paths and NS.Paths.Text then NS.Print("      다음 목표 얻는 곳: " .. NS.Paths.Text(path)) end
      end
    end
  end
  NS.Print("  가진 적 있는 것은 착용·가방에서 본 것만 기록합니다(은행은 아제로스 비서가 있을 때만 확인). /전리품 목표 빼기|완료|되돌리기 [링크 또는 번호]")
end

local MANUAL = { ["빼기"] = "skip", skip = "skip", ["완료"] = "done", done = "done", ["되돌리기"] = false, undo = false }

-- /전리품 목표 [지금|공격대] | 빼기|완료|되돌리기 [링크 또는 번호]
function NS.ShowBiSPlan(arg)
  arg = arg or ""
  local word, rest = arg:match("^(%S+)%s*(.-)$")
  local mode = word and MANUAL[word:lower()]
  if mode ~= nil then
    local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)"))
    if not id then NS.Print("아이템 링크나 번호를 붙여 주세요. 예: /전리품 목표 빼기 12345"); return end
    if mode then
      store(true).manual[id] = mode
      NS.Print(("%s: %s"):format(mode == "skip" and "목표에서 뺐습니다" or "얻은 것으로 표시했습니다", id))
    else
      local b = store(false)
      if b and b.manual then b.manual[id] = nil end
      NS.Print(("직접 정한 표시를 지웠습니다: %s"):format(id))
    end
    return
  end
  local a = arg:lower()
  local tier = "final"
  if a:find("지금", 1, true) or a:find("pre", 1, true) then tier = "pre"
  elseif a:find("공격대", 1, true) or a:find("raid", 1, true) then tier = "raid" end
  local R = rank()
  if not R then return end
  local r, why = R.Start(tier, function(res) Plan.Scan(); printProgress(res) end)
  if r then return end
  if why == "NEED_SPEC" then
    NS.Print("주 특성을 먼저 골라 주세요(/전리품 창).")
  elseif why == "NO_PATHS" then
    NS.Print("경로 기능을 불러오지 못했습니다.")
  else
    NS.Print("장비 목표 후보를 계산하는 중입니다. 끝나면 여기에 보여 드립니다(전투 중에는 쉽니다).")
  end
end

-- 자동 갱신: 가방·장비가 바뀌면 잠깐 모아서 훑음. 전투 중이면 끝난 뒤
local queued, dirty = false, false
local function run()
  queued = false
  if InCombatLockdown and InCombatLockdown() then dirty = true; return end
  dirty = false
  NS.Safe(Plan.Scan)
end
function Plan.Queue()
  if queued then return end
  queued = true
  if C_Timer and C_Timer.After then C_Timer.After(Plan.DELAY, run) else run() end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_REGEN_ENABLED" then
    if dirty then Plan.Queue() end
  else
    Plan.Queue()
  end
end)

-- 순위 계산이 끝나면 한 번 훑음(BiSRank 가 부름)
function Plan.OnRankDone() Plan.Queue() end

-- 시험용
function Plan.Reset() queued, dirty = false, false end
