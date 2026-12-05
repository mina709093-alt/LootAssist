-- (0.11.0) 아제로스 비서 코어(AzerothCompanion)에 "연결"만 합니다.
--   · 코어가 없으면 아무것도 하지 않습니다. 이 애드온은 지금처럼 혼자 동작합니다.
--   · 코어가 있으면: 모듈 "LootAssist"(옵션, 끌 수 없음 toggle = false), /비서 상태 줄(주·부 특성),
--     서비스 "Loot"(= LootAssistAPI, 읽기 전용 공개 함수 그대로)
--   · 끄기는 아직 지원하지 않습니다(기존 애드온 끄기는 나중에 한꺼번에, 2026-12-05 사용자 결정). 코어 설정 창에 [항상]으로 보입니다.
--   · 코어가 OptionalDeps로 LootAssist를 두고 있어서 반대 방향 OptionalDeps는 넣지 않고, PLAYER_LOGIN 때 찾습니다.
--   · 새 전역·새 저장 칸은 만들지 않습니다. 모든 코어 호출은 pcall.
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
  local head = "전리품 도우미 " .. version()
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

local function connect()
  local ac = core()
  if not ac then return end
  pcall(ac.RegisterModule, MODULE_ID, {
    title = "전리품 도우미",
    kind = "option",
    addon = ADDON,
    toggle = false, -- 끄기 미지원: 설정 창에 [항상] (코어 0.1.4)
  })
  if type(ac.AddStatus) == "function" then pcall(ac.AddStatus, MODULE_ID, statusLines, 75) end
  if type(ac.Provide) == "function" and type(NS.API) == "table" then pcall(ac.Provide, "Loot", NS.API) end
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
