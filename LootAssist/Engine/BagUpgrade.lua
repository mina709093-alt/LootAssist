-- (0.19.0) 가방 업그레이드 판정: 가방 장비 중 바꿔 끼면 좋은 것을 찾아 등급을 매긴다
-- 점수 계산은 하지 않는다. NS.EvaluateForMe 결과(판정·상승률·점수 차이)를 등급으로 옮기기만 한다.
--   BIG   대폭       = BID_STRONG
--   UP    업그레이드 = BID 이고 상승률 3% 이상
--   MINOR 소폭       = BID_WEAK, 또는 BID 이고 3% 미만
-- 결과는 칸이 아니라 아이템 링크별로 둔다(칸만 옮기면 다시 계산하지 않음). 저장하지 않는다.
local _, NS = ...

local U = {}
NS.BagUp = U

U.UP_GAIN = 0.03   -- BID 라도 이보다 적게 좋아지면 소폭
U.MIN_DELTA = 0.05 -- 이 점수 이하로 좋아지는 것은 동급으로 본다 (툴팁이 초록색으로 바꾸는 값과 같음)
U.LABEL = { BIG = "대폭 업그레이드", UP = "업그레이드", MINOR = "소폭 업그레이드" }

local results = {}      -- [링크] = { grade, delta, gain, old, stats } 또는 false
local lastSig           -- 마지막으로 계산을 끝낸 상태 (가방 장비 + 착용 장비 + 레벨 + 특성)
local stale = true      -- 무언가 바뀌었고 아직 확인하지 않음 (툴팁은 이때 비교 줄을 넣지 않음)
local job               -- 나눠서 계산하는 중: { sig, list, i, out, incomplete }
local waiting = {}      -- 아직 못 읽은 아이템 번호
local requested = false
local driver = CreateFrame("Frame")
driver:Hide()

function U.Enabled() return NS.db ~= nil and NS.db.bagMark ~= false end

-- 설정에 따라 이 등급을 보여 주는지
function U.Wanted(grade)
  if not grade or not U.Enabled() then return false end
  if NS.db.bagBigOnly == true then return grade == "BIG" end
  if grade == "MINOR" then return NS.db.bagMinor ~= false end
  return true
end

-- 평가 결과 → 등급 (nil = 강조하지 않음). 주 특성 기준
function U.Grade(res)
  if type(res) ~= "table" or not res.item then return nil end
  if (res.item.reqLevel or 0) > NS.GetPlayerInfo().level then return nil end -- 평가는 레벨이 모자라도 입찰을 추천함
  local v = res.verdict
  if v ~= "BID_STRONG" and v ~= "BID" and v ~= "BID_WEAK" then return nil end
  if not (res.scoreP and res.gainP) then return nil end -- 비교할 점수가 없음 (양손 무기를 쓰는 중인 보조장비 등)
  if res.scoreP.delta <= U.MIN_DELTA or res.gainP <= 0 then return nil end
  if res.usedSecondary then return "MINOR" end -- 부 특성 때문에 올라간 판정. 주 특성만 보면 "입찰 고려"
  if v == "BID_STRONG" then return "BIG" end
  if v == "BID" and res.gainP >= U.UP_GAIN then return "UP" end
  return "MINOR"
end

-- 게임이 "못 낀다"고 빨간 글씨로 알려 주는 조건(직업, 무기 숙련, 평판 등) -----------------

-- 빨간색인가. nil = 알 수 없음(비밀값)
local function isRed(c)
  if NS.IsSecret(c) then return nil end
  if type(c) ~= "table" then return false end
  local r, g, b = c.r, c.g, c.b
  if NS.IsSecret(r) or NS.IsSecret(g) or NS.IsSecret(b) then return nil end
  return type(r) == "number" and type(g) == "number" and type(b) == "number" and r > 0.9 and g < 0.2 and b < 0.2
end

-- 빨갛지만 착용 조건이 아닌 줄 (내구도, 마력 추출 불가, 전투 중 교체 불가)
local function notAboutUse(t)
  if type(t) ~= "string" then return false end
  for _, k in ipairs({ "ITEM_SCRAPABLE_NOT", "CANNOT_UNEQUIP_COMBAT", "ITEM_DISENCHANT_NOT_DISENCHANTABLE" }) do
    if t == rawget(_G, k) then return true end
  end
  local d = rawget(_G, "DURABILITY_TEMPLATE")
  local prefix = type(d) == "string" and d:match("^(.-)%%")
  return prefix and prefix ~= "" and t:sub(1, #prefix) == prefix or false
end

-- true 낄 수 있음 / false 못 낌 / nil 지금은 알 수 없음
function U.CanWear(bag, slot)
  local get = C_TooltipInfo and C_TooltipInfo.GetBagItem
  if not get then return true end
  local ok, tip = pcall(get, bag, slot)
  if not ok or NS.IsSecret(tip) or type(tip) ~= "table" or NS.IsSecret(tip.lines) or type(tip.lines) ~= "table" then
    return nil
  end
  for _, line in ipairs(tip.lines) do
    if type(line) == "table" then
      local left, right = isRed(line.leftColor), isRed(line.rightColor)
      if left == nil or right == nil or NS.IsSecret(line.leftText) then return nil end
      if right or (left and not notAboutUse(line.leftText)) then return false end
    end
  end
  return true
end

-- 바뀌는 능력치 (툴팁용). 평가가 실제로 비교한 장비(res.plan)와의 차이 ------------------

local STAT_ORDER = { "STR", "AGI", "STA", "INT", "SPI", "DPS", "AP", "RAP", "SP", "SD", "HEAL", "FIRE", "FROST", "SHADOW",
  "NATURE", "ARCANE", "HOLY", "HITPCT", "CRITPCT", "EXP", "HASTE", "MP5", "HP5", "ARMOR", "DEF", "DODGE", "PARRY",
  "BLOCK", "BLOCKVAL", "SPELLPEN", "PHYS", "ARPEN" }
local PERCENT = { HITPCT = true, CRITPCT = true }

-- 빠지는 장비 목록, 들어오는 장비 목록
local function exchange(res)
  local plan = res.plan
  if not plan then return nil end
  local out, inn = {}, {}
  if plan.weaponSet then
    local function has(set, x) return set.mh == x or set.oh == x end
    for _, k in ipairs({ "mh", "oh" }) do
      local a, b = plan.curSet[k], plan.newSet[k]
      if a and not has(plan.newSet, a) then out[#out + 1] = a end
      if b and not has(plan.curSet, b) then inn[#inn + 1] = b end
    end
  else
    if plan.old then out[1] = plan.old end
    inn[1] = res.item
  end
  return out, inn
end

local function weapons(list)
  local n, dps = 0, 0
  for _, it in ipairs(list) do
    if it.isWeapon then n = n + 1; dps = dps + (it.dps or 0) end
  end
  return n, dps
end

function U.Diff(res)
  local out, inn = exchange(res)
  if not out then return {}, {} end
  local d = {}
  for _, it in ipairs(inn) do
    for k, v in pairs(it.stats or {}) do d[k] = (d[k] or 0) + v end
  end
  for _, it in ipairs(out) do
    for k, v in pairs(it.stats or {}) do d[k] = (d[k] or 0) - v end
  end
  -- 무기 공격력은 무기 하나를 하나로 바꿀 때만 (두 자루의 합은 뜻이 없음)
  local nOut, dpsOut = weapons(out)
  local nIn, dpsIn = weapons(inn)
  if nOut == 1 and nIn == 1 then d.DPS = dpsIn - dpsOut end
  local list = {}
  for _, k in ipairs(STAT_ORDER) do
    local v = d[k]
    if v and math.abs(v) >= 0.05 then
      local num = (math.abs(v - math.floor(v + 0.5)) < 0.05) and ("%+d"):format(math.floor(v + 0.5)) or ("%+.1f"):format(v)
      list[#list + 1] = ("|cff%s%s %s%s|r"):format(v > 0 and "33ff66" or "ff6666", NS.StatLabel[k] or k, num,
        PERCENT[k] and "%" or "")
    end
  end
  local bagBase = {}
  for _, b in ipairs((res.plan and res.plan.bagBase) or {}) do bagBase[b] = true end
  local names = {}
  for _, it in ipairs(out) do names[#names + 1] = (it.link or it.name or "?") .. (bagBase[it] and " (가방)" or "") end
  return list, names
end

-- 가방 훑기 --------------------------------------------------------------------

local function gearLoc(link)
  local instant = C_Item and C_Item.GetItemInfoInstant
  if not instant then return nil end
  local ok, _, _, _, loc = pcall(instant, link)
  return ok and loc and NS.SLOTS[loc] and loc or nil
end

-- 장비 아이템 링크인가
function U.IsGear(link)
  return type(link) == "string" and not NS.IsSecret(link) and gearLoc(link) ~= nil
end

local function loaded(link)
  local info = C_Item and C_Item.GetItemInfo
  if not info then return true end
  local ok, name = pcall(info, link)
  return ok and name ~= nil
end

local function idOf(link) return tonumber(link:match("item:(%d+)") or "") end

-- 지금 상태: 서명 글자, 평가할 장비 목록 { link, bag, slot }(같은 링크는 하나), 착용 장비를 다 읽었는지
local function gather()
  local C = C_Container
  local list, seen, links, worn = {}, {}, {}, true
  if C and C.GetContainerNumSlots and C.GetContainerItemLink then
    for bag = 0, 4 do
      local ok, n = pcall(C.GetContainerNumSlots, bag)
      for slot = 1, (ok and type(n) == "number") and n or 0 do
        local ok2, l = pcall(C.GetContainerItemLink, bag, slot)
        if ok2 and U.IsGear(l) then
          links[#links + 1] = l
          if not seen[l] then
            seen[l] = true
            list[#list + 1] = { link = l, bag = bag, slot = slot }
          end
        end
      end
    end
  end
  table.sort(links)
  local eq = {}
  for slot = 1, 18 do
    local l = GetInventoryItemLink("player", slot)
    if type(l) ~= "string" or NS.IsSecret(l) then l = "" end
    if l ~= "" and not loaded(l) then
      worn = false
      local id = idOf(l)
      if id then waiting[id] = true end
    end
    eq[slot] = l
  end
  local p, s = NS.GetActiveSpecs()
  local sig = table.concat({ table.concat(links, ";"), table.concat(eq, ";"), NS.GetPlayerInfo().level,
    tostring(p), tostring(s), NS.HitBonus() }, "\n")
  return sig, list, worn
end

local function evaluate(j, e)
  local ok, res = pcall(NS.EvaluateForMe, e.link)
  if not ok or type(res) ~= "table" then return false end
  if res.verdict == "LOADING" then
    local id = idOf(e.link)
    if id then waiting[id] = true end
    j.incomplete = true
    return false
  end
  local grade = U.Grade(res)
  if not grade then return false end
  local wear = U.CanWear(e.bag, e.slot)
  if wear == nil then j.incomplete = true end
  if not wear then return false end
  local stats, old = U.Diff(res)
  return { grade = grade, delta = res.scoreP.delta, gain = res.gainP, stats = stats, old = old,
    vsBag = res.plan ~= nil and res.plan.bagBase ~= nil, -- 낀 장비가 아니라 가방의 더 좋은 장비와 비교함
    swap = res.swap ~= nil, secondary = res.usedSecondary and true or false }
end

local function finish(j)
  results, job = j.out, nil
  -- 다 읽지 못했으면 서명을 남기지 않아서 다음 기회에 다시 계산한다
  lastSig = (not j.incomplete) and j.sig or nil
  stale = false
  driver:Hide()
  NS.Fire("BAG_UP_DONE")
end

local function inCombat() return InCombatLockdown and InCombatLockdown() end
local function anyVisible() return U.AnyVisible ~= nil and U.AnyVisible() end -- UI/BagMark.lua 가 채움

-- 한 프레임에 장비 하나씩. 가방을 닫거나 전투가 시작되면 멈춘다
local function step()
  local j = job
  if not j then driver:Hide(); return end
  if inCombat() or not U.Enabled() or not anyVisible() then
    job, stale = nil, true
    driver:Hide()
    return
  end
  local e = j.list[j.i]
  if not e then finish(j); return end
  j.i = j.i + 1
  j.out[e.link] = evaluate(j, e)
end
driver:SetScript("OnUpdate", function()
  local ok = NS.Safe(step)
  if not ok then job = nil; driver:Hide() end
end)

-- 확인하고 필요하면 계산을 시작한다
function U.Refresh()
  if not U.Enabled() or inCombat() or not anyVisible() then return end
  local before = waiting
  waiting = {}
  local sig, list, worn = gather()
  if sig == lastSig then
    job, stale = nil, false
    driver:Hide()
    NS.Fire("BAG_UP_DONE")
    return
  end
  if job and job.sig == sig then -- 같은 상태를 이미 계산하는 중. 그 계산이 기다리던 아이템은 그대로 둔다
    for id in pairs(before) do waiting[id] = true end
    return
  end
  job = { sig = sig, list = list, i = 1, out = {}, incomplete = not worn }
  driver:Show()
end

-- 여러 번 불려도 잠시 뒤 한 번만
function U.Request()
  if requested then return end
  requested = true
  C_Timer.After(0.1, function()
    requested = false
    NS.Safe(U.Refresh)
  end)
end

-- 지난 결과를 버리고 다시 (설정·숙련이 바뀐 때)
function U.Invalidate()
  lastSig, job, stale = nil, nil, true
  U.Request()
end

-- 이 링크의 결과. 가방 표시용(바뀌는 중이어도 깜빡이지 않게 지난 결과를 줌)
function U.Get(link) return link and results[link] or nil end

-- 툴팁용: 무언가 바뀌고 아직 확인하지 않았으면 nil
function U.ForTooltip(link)
  if stale or not U.Enabled() or NS.db.bagTip == false then return nil end
  local r = U.Get(link)
  if r and U.Wanted(r.grade) then return r end
  return nil
end

-- 최종 BiS 와의 관계 한 줄. 순위를 계산해 두지 않았으면 nil (여기서 계산을 걸지 않음)
function U.BiSLine(itemID)
  local R = NS.BiSRank
  if not (R and R.Badge and R.Get) then return nil end
  for _, e in ipairs(R.Badge(itemID) or {}) do
    if e.tier == "final" or e.tier == "raid" then return "현재 대비 업그레이드이면서 최종 BiS 후보" end
  end
  if R.Get("final") and R.Get("raid") then return "현재 대비 업그레이드 (최종 BiS와는 별개)" end
  return nil
end

local function changed() stale = true; U.Request() end
NS.On("SPEC_CHANGED", changed)
NS.On("HIT_BONUS_CHANGED", changed)

local ev = CreateFrame("Frame")
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED",
  "PLAYER_REGEN_ENABLED", "GET_ITEM_INFO_RECEIVED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e, arg1)
  if not NS.db then return end
  if e == "GET_ITEM_INFO_RECEIVED" then
    if type(arg1) == "number" and not NS.IsSecret(arg1) and waiting[arg1] then
      waiting[arg1] = nil
      U.Invalidate()
    end
  elseif e == "SKILL_LINES_CHANGED" then
    lastSig = nil -- 무기 숙련을 배우면 낄 수 있는 것이 바뀜
    changed()
  elseif e == "PLAYER_REGEN_ENABLED" then
    U.Request()
  else
    changed()
  end
end)
