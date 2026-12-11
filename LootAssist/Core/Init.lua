-- 전리품 도우미 (LootAssist) - 코어
local ADDON, NS = ...
NS.VERSION = "0.4.3"
NS.TAG = "|cff66ccff[전리품 도우미]|r "

function NS.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(NS.TAG .. tostring(msg))
end

---------------------------------------------------------------------------
-- 오류 격리: 어떤 오류도 기본 게임 플레이를 방해하지 않게 한다
---------------------------------------------------------------------------
NS.errors = {}
function NS.Safe(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    if #NS.errors < 30 then table.insert(NS.errors, date("%H:%M:%S") .. " " .. tostring(err)) end
    if NS.debug then NS.Print("|cffff5555오류:|r " .. tostring(err)) end
  end
  return ok, err
end

---------------------------------------------------------------------------
-- 간단한 내부 이벤트 (특성 변경 시 다른 모듈이 다시 계산하도록)
---------------------------------------------------------------------------
local listeners = {}
function NS.On(name, fn)
  listeners[name] = listeners[name] or {}
  table.insert(listeners[name], fn)
end
function NS.Fire(name, ...)
  for _, fn in ipairs(listeners[name] or {}) do NS.Safe(fn, ...) end
end

-- (0.21.0) 아제로스 비서에서 끄면(NS.companionOff, Core/Companion.lua) 화면 표시·채팅 추천·파티 통신·테스트 기록이 쉽니다.
--   계산(PersonalEval·BiSRank·BagUpgrade·BiSPlan)과 공개 함수 LootAssistAPI는 계속 돕니다(다른 비서가 읽음). 코어가 없으면 항상 켬.
function NS.IsOff() return NS.companionOff == true end

---------------------------------------------------------------------------
-- 저장 데이터
---------------------------------------------------------------------------
local DEFAULTS = {
  dbVersion = 1,
  minimap = { angle = 210, hide = false },
  window = {},
  chars = {},
}

local function copyDefaults(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      copyDefaults(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

function NS.CharKey()
  local name = UnitName("player") or "?"
  local realm = GetRealmName and GetRealmName() or "?"
  return name .. "-" .. realm
end

-- (0.19.1) 캐릭터 키 정리: 2026-11-19 패치부터 서버 이름이 빈 글이라 키가 "이름-"으로 바뀜.
-- 접속 때 한 번, 예전 키("이름-<서버>")가 딱 하나면 그 내용을 새 키의 빈 칸에만 채움.
-- 새 키 값은 그대로, 예전 키는 지우지 않음. 표마다 한 번만(db.keyFold), 예전 키가 둘 이상이면 안 합침.
local function FoldFill(dst, src, depth)
  for k, v in pairs(src) do
    if dst[k] == nil then
      if type(v) == "table" then dst[k] = {}; if depth < 12 then FoldFill(dst[k], v, depth + 1) end
      else dst[k] = v end
    elseif type(dst[k]) == "table" and type(v) == "table" and depth < 12 then
      FoldFill(dst[k], v, depth + 1)
    end
  end
end

function NS.FoldCharKey()
  local db = NS.db
  if type(db) ~= "table" or type(db.chars) ~= "table" then return nil end
  local okr, realm = pcall(function() return GetRealmName and GetRealmName() end)
  if not okr or type(realm) ~= "string" or realm ~= "" then return nil end
  local okn, name = pcall(UnitName, "player")
  if not okn or type(name) ~= "string" or name == "" then return nil end
  if issecretvalue then
    local oks, s = pcall(issecretvalue, name)
    if not oks or s then return nil end
  end
  local prefix = name .. "-"
  if type(db.keyFold) ~= "table" then db.keyFold = {} end
  local done = db.keyFold.chars
  if type(done) == "table" and done[prefix] then return nil end
  local found
  for k, v in pairs(db.chars) do
    if type(k) == "string" and #k > #prefix and k:sub(1, #prefix) == prefix and type(v) == "table" then
      if found then return "many" end
      found = k
    end
  end
  if not found then return nil end
  if type(db.chars[prefix]) ~= "table" then db.chars[prefix] = {} end
  FoldFill(db.chars[prefix], db.chars[found], 0)
  if type(done) ~= "table" then done = {}; db.keyFold.chars = done end
  done[prefix] = found
  return found
end

-- 캐릭터별 설정: primary / secondary = 특성 key (Data/Classes.lua)
function NS.Char()
  local key = NS.CharKey()
  local c = NS.db.chars[key]
  if type(c) ~= "table" then
    c = {}
    NS.db.chars[key] = c
  end
  return c
end

---------------------------------------------------------------------------
-- 내 캐릭터 / 위치 정보
---------------------------------------------------------------------------
NS.levelOverride = nil -- PLAYER_LEVEL_UP 직후 UnitLevel 이 늦게 바뀌는 경우 대비

function NS.GetPlayerInfo()
  local className, classFile = UnitClass("player")
  return {
    name = UnitName("player"),
    class = classFile,
    className = className,
    level = NS.levelOverride or UnitLevel("player") or 1,
  }
end

-- kind: DUNGEON / FIELD / INSTANCE
function NS.GetLocation()
  local name, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
  if instanceType == "party" then
    return "DUNGEON", name, instanceID
  elseif instanceType == nil or instanceType == "none" then
    local zone = GetZoneText and GetZoneText() or name
    if zone == nil or zone == "" then zone = name end
    return "FIELD", zone, nil
  else
    return "INSTANCE", name, instanceID
  end
end

NS.LOCATION_LABEL = {
  DUNGEON = "|cffff9933던전|r",
  FIELD = "|cff66dd66필드|r",
  INSTANCE = "|cff66aaff기타 인스턴스|r",
}

---------------------------------------------------------------------------
-- 이벤트
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, ...)
  local arg1 = ...
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON then return end
    if type(LootAssistDB) ~= "table" then LootAssistDB = {} end
    copyDefaults(LootAssistDB, DEFAULTS)
    NS.db = LootAssistDB
    self:UnregisterEvent("ADDON_LOADED")
    self:RegisterEvent("PLAYER_LOGIN")
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    self:RegisterEvent("PLAYER_LEVEL_UP")
  elseif event == "PLAYER_LOGIN" then
    NS.Safe(NS.FoldCharKey)
    NS.Safe(NS.CreateMainWindow)
    NS.Safe(NS.CreateMinimapButton)
    NS.Safe(NS.ValidateChar)
    -- (0.10.1) 접속할 때마다 뜨던 "불러왔습니다" 안내는 뺌(업데이트·문제가 있을 때만 알림, 2026-11-29 사용자 결정)
  elseif event == "PLAYER_LEVEL_UP" then
    NS.levelOverride = tonumber(arg1)
    NS.Safe(NS.ValidateChar)
    NS.Safe(NS.RefreshMainWindow)
    C_Timer.After(2, function() NS.levelOverride = nil end)
  else
    NS.Safe(NS.RefreshMainWindow)
  end
end)

---------------------------------------------------------------------------
-- 명령어
---------------------------------------------------------------------------
SLASH_LOOTASSIST1 = "/lla"
SLASH_LOOTASSIST2 = "/전리품"
SlashCmdList.LOOTASSIST = function(msg)
  msg = msg or ""
  local cmd = (msg:match("^%s*(%S*)") or ""):lower()
  local rest = msg:match("^%s*%S+%s+(.+)$")
  if cmd == "" or cmd == "show" then
    NS.Safe(NS.ToggleMainWindow)
  elseif cmd == "debug" then
    NS.debug = not NS.debug
    NS.Print("디버그 " .. (NS.debug and "켬" or "끔"))
    if NS.debug then
      NS.Print(("툴팁 연결 %s, 툴팁 평가 %s"):format(NS.tooltipHooked and "됨" or "|cffff5555안 됨|r",
        (NS.db and NS.db.tooltip == false) and "끔" or "켬"))
    end
  elseif cmd == "errors" then
    if #NS.errors == 0 then NS.Print("기록된 오류가 없습니다.") end
    for _, e in ipairs(NS.errors) do NS.Print(e) end
  elseif cmd == "dungeon" or cmd == "던전" then
    local desc = NS.DescribeCurrentDungeon and NS.DescribeCurrentDungeon()
    if not desc then
      NS.Print("던전 안에서 사용할 수 있습니다.")
    else
      NS.Print(desc)
      local list = NS.GetCurrentDungeons()
      for _, d in ipairs(list or {}) do
        for i, b in ipairs(d.bosses) do
          NS.Print(("  %d. %s - 아이템 %d개"):format(i, NS.BossDisplayName(b), #b.items))
        end
      end
    end
  elseif cmd == "평가" or cmd == "eval" then
    if not rest then
      NS.Print("사용법: /전리품 평가 [아이템 링크]  (채팅창에 Shift+클릭으로 링크를 넣으세요)")
    else
      local r = NS.Advise(rest)
      NS.Print(rest .. " → " .. r.colored)
      for _, line in ipairs(r.reasons) do NS.Print("  " .. line) end
      local p = r.personal
      if p and p.fitP then
        NS.Print(("  적합도 주 %.2f / 상승 %s"):format(p.fitP, p.gainP and ("%.0f%%"):format(p.gainP * 100) or "?"))
      end
      if r.Nme then NS.Print(("  필요도 나 %.2f / 파티 최대 %.2f"):format(r.Nme, r.Nrival or 0)) end
      NS.lastShare = NS.ShareText(r, rest)
    end
  elseif cmd == "툴팁" or cmd == "tooltip" then
    NS.db.tooltip = (NS.db.tooltip == false)
    NS.Print("툴팁 평가 " .. (NS.db.tooltip and "켬" or "끔"))
  elseif cmd == "채팅" or cmd == "chat" then
    NS.db.rollChat = (NS.db.rollChat == false)
    NS.Print("주사위 판정 채팅 알림 " .. (NS.db.rollChat and "켬" or "끔"))
  elseif cmd == "강조" or cmd == "highlight" then
    local on = NS.ToggleRollHighlight and NS.ToggleRollHighlight()
    NS.Print("주사위 창 강조 " .. (on and "켬" or "끔") .. " (버튼은 직접 누릅니다)")
  elseif cmd == "비교" or cmd == "compare" then
    local on = NS.ToggleRollCompare and NS.ToggleRollCompare()
    NS.Print("주사위 아이템 비교(지금 끼고 있는 아이템 같이 보기) " .. (on and "켬" or "끔"))
  elseif cmd == "가방" or cmd == "bag" then
    NS.Safe(NS.BagMarkCommand, rest)
  elseif cmd == "적중" or cmd == "hit" then
    -- 특성·종족 적중 보너스(%)를 직접 입력 (게임에서 읽지 못함). 이 캐릭터에만 저장
    local n = rest and tonumber((rest:gsub("%%", "")))
    if n and n >= 0 and n <= 20 then
      NS.Char().hitBonus = n
      NS.Fire("HIT_BONUS_CHANGED")
      NS.Print(("특성 적중 보너스 %.1f%% 로 저장했습니다. 적중 상한 계산에 씁니다."):format(n))
    elseif rest then
      NS.Print("0~20 사이 숫자를 넣어 주세요. 예: /전리품 적중 3")
    else
      local eq = NS.EquippedHitSum and NS.EquippedHitSum()
      NS.Print(("적중: 장비 %s + 특성 %.1f%% (특성 보너스는 /전리품 적중 [숫자] 로 입력)"):format(
        eq and ("%.1f%%"):format(eq) or "읽는 중", NS.HitBonus()))
    end
  elseif cmd == "공유" or cmd == "share" then
    NS.Safe(NS.OpenShareText)
  elseif cmd == "파티" or cmd == "party" then
    if #NS.Party == 0 then NS.Print("파티원이 없습니다.") end
    for _, m in ipairs(NS.Party) do
      local info = NS.MemberInfo(m)
      local ps = NS.GetSpec(m.class, info.primary)
      NS.Print(("%s %s %d - 특성: %s (%s) / 장비: %s"):format(m.name, m.className or m.class, m.level or 0,
        ps and ps.name or "미확인", info.specSource or "없음", info.gearSource or "미확인"))
    end
  elseif cmd == "기록" or cmd == "log" then
    local log = NS.db.log or {}
    local count = {}
    for _, e in ipairs(log) do count[e.k] = (count[e.k] or 0) + 1 end
    NS.Print(("테스트 기록 %d건 - 내 주사위 %d · 보스 %d · 통신 받음 %d · 통신 실패 %d"):format(
      #log, count.roll or 0, count.boss or 0, count.commRecv or 0, count.commFail or 0))
    NS.Print(("내 판정 보관 %d건 (수집자에게 보낼 것)"):format(#(NS.db.myRolls or {})))
    if NS.db.collector then
      NS.Print("|cff66dd66수집 켜짐|r - 친구별로 모은 판정:")
      for who, list in pairs(NS.db.collected or {}) do NS.Print(("  %s: %d건"):format(who, #list)) end
    end
    NS.Print("/reload 또는 로그아웃 후 WTF\\Account\\<계정>\\SavedVariables\\LootAssist.lua 파일을 보내 주세요.")
  elseif cmd == "수집" or cmd == "collect" then
    NS.db.collector = not NS.db.collector
    NS.Print("수집 " .. (NS.db.collector and "|cff66dd66켬|r - 파티원들이 보관한 판정을 받아 모읍니다" or "끔"))
    if NS.db.collector and NS.RequestPartyInfo then NS.Safe(NS.RequestPartyInfo) end
  elseif cmd == "기록지우기" then
    NS.db.log = {}
    NS.Print("테스트 기록을 지웠습니다.")
  elseif cmd == "경로" or cmd == "paths" then
    local id = rest and (tonumber(rest:match("item:(%d+)") or "") or tonumber(rest:match("^%s*(%d+)%s*$") or ""))
    if not id then
      NS.Print("사용법: /전리품 경로 [아이템 링크 또는 번호] - 그 아이템을 얻는 곳(던전 보스, 퀘스트 보상) 보기")
    NS.Print("/전리품 목표 [지금|공격대] - 칸별 BiS 확보·착용 진행과 다음 목표 (/전리품 목표 빼기|완료|되돌리기 [링크 또는 번호])")
    elseif not (NS.Paths and NS.Paths.For) then
      NS.Print("경로 기능을 불러오지 못했습니다.")
    else
      local ok, list = pcall(NS.Paths.For, id)
      if not ok or type(list) ~= "table" then
        NS.Print("경로를 읽는 중 오류가 났습니다.")
      elseif #list == 0 then
        NS.Print(("아이템 %d: 알고 있는 획득 경로가 없습니다."):format(id))
      else
        NS.Print(("아이템 %d: 획득 경로 %d곳"):format(id, #list))
        for _, p in ipairs(list) do NS.Print("  " .. NS.Paths.Text(p)) end
      end
    end
  elseif cmd == "bis" or cmd == "비스" then
    NS.Safe(NS.ShowBiSRank, rest)
  elseif cmd == "목표" or cmd == "goal" then
    NS.Safe(NS.ShowBiSPlan, rest)
  elseif cmd == "minimap" then
    NS.db.minimap.hide = not NS.db.minimap.hide
    NS.Safe(NS.UpdateMinimapButton)
    NS.Print("미니맵 버튼 " .. (NS.db.minimap.hide and "숨김" or "표시"))
  else
    NS.Print("/전리품 - 창 열기/닫기")
    NS.Print("/전리품 평가 [아이템 링크] - 내 기준 판정과 이유 보기")
    NS.Print("/전리품 툴팁 - 아이템 툴팁의 판정 표시 켜기/끄기")
    NS.Print("/전리품 채팅 - 주사위가 뜰 때 채팅창 판정 알림 켜기/끄기")
    NS.Print("/전리품 강조 - 주사위 창에 추천 글자와 버튼 빛 켜기/끄기")
    NS.Print("/전리품 비교 - 주사위 아이템에 마우스를 올리면 끼고 있는 아이템도 보여 주기 켜기/끄기")
    NS.Print("/전리품 가방 [테두리, 빛, 소폭, 비교, 대폭만, 진단 중 하나] - 가방에서 바꿔 끼면 좋은 장비에 화살표 켜기/끄기")
    NS.Print("/전리품 적중 [숫자] - 특성·종족 적중 보너스(%) 입력, 숫자 없이 쓰면 지금 적중 보기")
    NS.Print("/전리품 파티 - 파티원 특성/장비 정보 출처 보기")
    NS.Print("/전리품 공유 - 마지막 주사위 판정 문장을 채팅 입력창에 넣기 (보내기는 직접)")
    NS.Print("/전리품 던전 - 현재 던전의 보스별 전리품 데이터 보기")
    NS.Print("/전리품 경로 [아이템 링크 또는 번호] - 그 아이템을 얻는 곳 보기")
    NS.Print("/전리품 bis [지금|공격대] - 내 주 특성 기준 칸별 장비 목표 후보(기본: 만렙 공격대 전, 지금: 지금 구간, 공격대: 공격대 보상) 보기")
    NS.Print("/전리품 기록 - 테스트 기록 현황 (/전리품 기록지우기 로 비우기)")
    NS.Print("/전리품 수집 - 이 캐릭터를 수집자로 켜기/끄기 (파티원 판정을 모음)")
    NS.Print("/전리품 minimap - 미니맵 버튼 숨기기/보이기")
    NS.Print("/전리품 errors - 오류 기록 보기")
  end
end
