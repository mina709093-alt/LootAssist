-- 주사위 창이 뜨면 최종 추천(개인 + 파티)을 채팅창에 미리 보여 주고, 주사위 창에도 강조한다 (UI/RollHighlight.lua)
-- 입찰/차비 버튼은 누르지 않는다.
-- (0.14.0) BiS 후보(Engine/BiSRank.lua, 지금 구간·만렙 공격대 전·공격대 중 3위 안)면 [BiS] 표시를 덧씌운다.
--   순위가 아직 계산 전이면 계산을 시작하고, 끝나는 대로 표시를 붙인다(채팅 한 줄 + 주사위 창).
local _, NS = ...

NS.lastShare = nil

local pending = {} -- [rollID] = { link, itemID, r }: BiS 순위가 늦게 나오면 다시 붙일 주사위

local function itemIDOf(link)
  return tonumber(tostring(link):match("item:(%d+)") or "")
end

-- BiS 순위 계산이 끝날 때마다: 아직 표시가 없는 주사위에 다시 붙여 봄
local function reapplyBiS()
  for rollID, e in pairs(pending) do
    if NS.ApplyBiS(e.r, e.itemID) then
      pending[rollID] = nil
      if NS.db.rollChat ~= false then NS.Print(("%s → %s - %s"):format(e.link, e.r.colored, e.r.bisText)) end
      NS.lastShare = NS.ShareText(e.r, e.link)
      if NS.SetRollAdvice then NS.Safe(NS.SetRollAdvice, rollID, e.r) end
    end
  end
end

local function report(rollID, tries)
  if NS.IsOff() then return end -- (0.21.0) 비서에서 끄면 채팅 추천·강조 안 함
  local ok, link = pcall(GetLootRollItemLink, rollID)
  if not ok or not link or NS.IsSecret(link) then return end
  local r = NS.Advise(link)
  if r.loading and tries < 6 then
    C_Timer.After(0.5, function() NS.Safe(report, rollID, tries + 1) end)
    return
  end
  local itemID = itemIDOf(link)
  local R = NS.BiSRank
  if itemID and R and not NS.ApplyBiS(r, itemID) and R.CanBadge(r) and not R.AllReady() then
    -- 아직 순위가 없을 수 있음: 계산을 걸어 두고 끝나면 다시 붙임
    local n = 0
    for _ in pairs(pending) do n = n + 1 end
    if n > 30 then pending = {} end
    pending[rollID] = { link = link, itemID = itemID, r = r }
    NS.Safe(R.Warm, function() NS.Safe(reapplyBiS) end)
  end
  if NS.db.rollChat ~= false then
    local reason = r.reasons[1] and (" - " .. r.reasons[1]) or ""
    NS.Print(("%s → %s%s"):format(link, r.colored, reason))
    for i = 2, math.min(#r.reasons, 3) do NS.Print("    " .. r.reasons[i]) end
  end
  NS.lastShare = NS.ShareText(r, link)
  if NS.SetRollAdvice then NS.Safe(NS.SetRollAdvice, rollID, r) end
  if NS.LogRoll then NS.Safe(NS.LogRoll, link, r) end
end

-- 마지막 주사위 판정 문장을 채팅 입력창에 넣어 준다 (보내기는 직접)
function NS.OpenShareText()
  if not NS.lastShare then NS.Print("공유할 판정이 없습니다. 주사위가 뜬 뒤에 사용하세요."); return end
  local text = "/p " .. NS.lastShare
  local opened = false
  if ChatFrameUtil and ChatFrameUtil.OpenChat then opened = pcall(ChatFrameUtil.OpenChat, text) end
  if not opened and ChatFrame_OpenChat then opened = pcall(ChatFrame_OpenChat, text) end
  if not opened then NS.Print("채팅창에 직접 붙여 넣어 주세요: " .. NS.lastShare) end
end

-- (0.14.0) 던전·공격대에 들어가면 잠시 뒤 BiS 순위를 미리 계산해 둠(전투 중엔 쉼, 채팅 없음)
local function warmInInstance()
  if not NS.db or not NS.BiSRank then return end
  local inInst, kind = IsInInstance()
  if inInst and (kind == "party" or kind == "raid") then
    C_Timer.After(5, function() NS.Safe(NS.BiSRank.Warm) end)
  end
end

local f = CreateFrame("Frame")
f:RegisterEvent("START_LOOT_ROLL")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("CANCEL_LOOT_ROLL")
f:SetScript("OnEvent", function(_, event, rollID)
  if not NS.db then return end
  if event == "PLAYER_ENTERING_WORLD" then NS.Safe(warmInInstance) return end
  if event == "CANCEL_LOOT_ROLL" then
    if rollID ~= nil and not NS.IsSecret(rollID) then pending[rollID] = nil end -- 끝난 주사위는 다시 붙이지 않음
    return
  end
  NS.Safe(report, rollID, 0)
end)
