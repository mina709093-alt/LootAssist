-- (0.11.0) 아제로스 비서 코어(AzerothCompanion)에 "연결"만 합니다.
--   · 코어가 없으면 아무것도 하지 않습니다. 이 애드온은 지금처럼 혼자 동작합니다.
--   · 코어가 있으면: 모듈 "LootAssist"(옵션), /비서 상태 줄(주·부 특성),
--     서비스 "Loot"(= LootAssistAPI, 읽기 전용 공개 함수 그대로)
--   · (0.21.0) 모듈 끔 = 화면·통신만 쉼(2026-12-11 사용자 결정): 툴팁 줄·가방 표시·주사위 강조·비교 툴팁·DaylightUI 주사위 카드·
--     주사위 채팅 추천·파티 공유·테스트 기록. 계산과 공개 함수(LootAssistAPI·서비스 Loot)는 계속(다른 비서가 읽음).
--     NS.companionOff → NS.IsOff()(Core/Init.lua), 바뀌면 NS.Fire("COMPANION_OFF_CHANGED"). 코어가 없으면 항상 켬.
--   · 코어가 OptionalDeps로 LootAssist를 두고 있어서 반대 방향 OptionalDeps는 넣지 않고, PLAYER_LOGIN 때 찾습니다.
--   · 새 전역·새 저장 칸은 만들지 않습니다. 모든 코어 호출은 pcall.
--   · (0.22.0) 코어 0.4.1+면 메인 창 아이템 › 장비 목표 페이지. (0.23.0) B안으로 새로 그린 페이지(UI/MainPage.lua).
local ADDON, NS = ...

local MODULE_ID = "LootAssist"

local function core()
  local ac = rawget(_G, "AzerothCompanion")
  if type(ac) ~= "table" or type(ac.version) ~= "number" or ac.version < 1 then return nil end
  if type(ac.RegisterModule) ~= "function" then return nil end
  return ac
end

local function plain(v)
  if NS.IsSecret and NS.IsSecret(v) then return nil end
  return type(v) == "string" and v or nil
end

local function version()
  local f = (C_AddOns and C_AddOns.GetAddOnMetadata) or rawget(_G, "GetAddOnMetadata")
  local ok, v = pcall(f, ADDON, "Version")
  return (ok and plain(v)) or "?"
end

-- /비서 상태 줄: "전리품 도우미 0.11.0: 주 특성 보호 · 부 특성 신성"
local function statusLines()
  local head = "전리품 도우미 " .. version() .. (NS.IsOff and NS.IsOff() and " (꺼짐: 화면·통신 쉬는 중)" or "")
  local api = NS.API
  local ok, s = pcall(function() return api and api.GetSpec() end)
  if not ok or type(s) ~= "table" then
    return { head .. ": 주 특성을 아직 고르지 않았습니다 (/lla 에서 고름)" }
  end
  local line = head .. ": 주 특성 " .. (plain(s.primaryName) or plain(s.primary) or "?")
  local sec = plain(s.secondaryName) or plain(s.secondary)
  if sec then line = line .. " · 부 특성 " .. sec end
  return { line }
end

-- (0.20.0) 비서 창(코어 0.2.0): [열기] = 전리품 도우미 창(미니맵 단추 클릭과 같음)
local function openMain()
  if NS.ToggleMainWindow then NS.Safe(NS.ToggleMainWindow) end
end

-- (0.20.0) 옛 미니맵 단추: 코어가 "숨김"이면 숨기고, 아니면 이 애드온 설정(minimap.hide)대로(NS.UpdateMinimapButton).
--   설정 값은 바꾸지 않습니다. 옛 코어(OldMinimapHidden 없음)면 아무것도 안 합니다.
local function applyMinimap(ac)
  local b = rawget(_G, "LootAssistMinimapButton")
  if type(b) ~= "table" or not b.Hide then return end
  local ok, hide = pcall(ac.OldMinimapHidden)
  if ok and hide == true then b:Hide() return end
  if NS.UpdateMinimapButton then NS.Safe(NS.UpdateMinimapButton) end
end

local function watchMinimap(ac)
  if type(ac.OldMinimapHidden) ~= "function" then return end
  pcall(applyMinimap, ac)
  if type(ac.Subscribe) == "function" then pcall(ac.Subscribe, "OLD_MINIMAP_CHANGED", function() applyMinimap(ac) end) end
  if C_Timer and C_Timer.After then C_Timer.After(1, function() pcall(applyMinimap, ac) end) end
end

-- (0.21.0) 켬·끔 바꾸기: 바뀔 때만 알림(가방 표시·주사위 강조를 다시 그림)
local function setOff(off)
  off = off and true or nil
  if NS.companionOff == off then return end
  NS.companionOff = off
  NS.Fire("COMPANION_OFF_CHANGED", off and true or false)
end
NS.CompanionSetOff = setOff -- 시험용

local function connect()
  local ac = core()
  if not ac then return end
  pcall(ac.RegisterModule, MODULE_ID, {
    title = "전리품 도우미",
    kind = "option",
    addon = ADDON,
    onEnable = function() setOff(false) end, -- (0.21.0)
    onDisable = function() setOff(true) end,
    open = openMain, -- (0.20.0) 코어 0.2.0 비서 창 [열기]. 옛 코어는 이 칸을 무시
    slash = "/전리품",
  })
  -- 코어는 접속 때 꺼진 모듈의 onDisable을 부르지 않으므로 여기서 직접 확인
  if type(ac.IsEnabled) == "function" then
    local okE, on = pcall(ac.IsEnabled, MODULE_ID)
    if okE and on == false then setOff(true) end
  end
  if type(ac.AddStatus) == "function" then pcall(ac.AddStatus, MODULE_ID, statusLines, 75) end
  if type(ac.Provide) == "function" and type(NS.API) == "table" then pcall(ac.Provide, "Loot", NS.API) end
  watchMinimap(ac)
  -- (0.23.0) 통합 메인 창(코어 0.4.1+): 아이템 › 장비 목표 페이지를 B안으로 새로 그려 등록(UI/MainPage.lua).
  --   0.22.x는 이 창을 그대로 옮겨 붙였는데 큰 화면 가운데에 작게 떠 어색했음(사용자 2026-12-11). /전리품·미니맵 단추는 그 페이지를 엶.
  --   코어가 없거나 예전 창 스위치가 켜져 있으면 예전 창.
  if NS.MainPage and NS.MainPage.Register then pcall(NS.MainPage.Register) end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self)
  self:UnregisterEvent("PLAYER_LOGIN")
  local ok, err = pcall(connect)
  if not ok and NS.Print then NS.Print("비서 연결 중 오류: " .. tostring(err)) end
end)

-- 시험용
NS.CompanionStatus = statusLines
