-- 아이템 툴팁에 내 기준 평가 한 줄 추가
local _, NS = ...

-- 이 클라이언트는 전역 GetItemInfo 가 없고 C_Item 쪽에만 있다 (2026-11-29 게임 진단)
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")

-- 툴팁은 자주 다시 그려지므로 같은 아이템은 잠깐 결과를 재사용
local cache = { link = nil, time = 0, result = nil }
NS.On("SPEC_CHANGED", function() cache.link = nil end)
NS.On("HIT_BONUS_CHANGED", function() cache.link = nil end)
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("PLAYER_LEVEL_UP")
ev:SetScript("OnEvent", function() cache.link = nil end)

-- 캐릭터 창의 장비 칸에 마우스를 올린 경우 (지금 끼고 있는 바로 그 아이템)
local function onCharacterSlot(tooltip)
  if not tooltip.GetOwner then return false end
  local ok, owner = pcall(tooltip.GetOwner, tooltip)
  if not ok or not owner or not owner.GetName then return false end
  local ok2, name = pcall(owner.GetName, owner)
  if not ok2 or type(name) ~= "string" or NS.IsSecret(name) then return false end
  return name:find("^Character.+Slot$") ~= nil
end

local function itemName(it)
  if not it then return nil end
  return it.link or it.name
end

local function addLines(tooltip, link)
  local dbg = NS.TooltipDebug or function() end
  if not NS.db or NS.db.tooltip == false then dbg("툴팁 평가가 꺼져 있습니다 (/전리품 툴팁)"); return end
  if onCharacterSlot(tooltip) then dbg("캐릭터 창 장비 칸이라 표시하지 않습니다"); return end
  local now = GetTime()
  local r
  if cache.link == link and now - cache.time < 1.5 and cache.result then
    r = cache.result
  else
    r = NS.EvaluateForMe(link)
    if r.verdict ~= "LOADING" then cache.link, cache.time, cache.result = link, now, r end
  end
  dbg(("%s → %s"):format(link, r and r.verdict or "nil"))
  if not r or r.verdict == "NOT_GEAR" or r.verdict == "EQUIPPED" then return end
  tooltip:AddLine(" ")
  tooltip:AddLine("|cff66ccff전리품 도우미:|r " .. r.colored)
  for i = 1, math.min(#r.reasons, 3) do
    tooltip:AddLine("  " .. r.reasons[i], 0.78, 0.78, 0.78, true)
  end
  -- 점수 차이: 현재 장비 대비 +n점과 가중치 출처
  local sc = r.score
  if sc then
    local color = (sc.delta > 0.05) and "33ff66" or "a8a8a8"
    local basis
    if sc.info and sc.info.sim then
      basis = ("%s 1 = 1점, wowsims 60레벨 기준"):format(sc.info.unit or "?")
    else
      basis = "추정 가중치"
    end
    tooltip:AddLine(("  점수: 현재 장비 대비 |cff%s%+.1f점|r (%s, %s)"):format(color, sc.delta, sc.spec or "?", basis),
      0.78, 0.78, 0.78, true)
  end
  -- 반지/장신구/쌍수 무기: 어느 칸을 바꾸는지
  local s = r.swap
  if s and s.label then
    local old = itemName(s.old)
    tooltip:AddLine(("  교체 대상: %s%s"):format(s.label, old and (" " .. old) or " (빈 칸)"), 0.78, 0.78, 0.78, true)
    local keep = itemName(s.keep)
    if keep then tooltip:AddLine("  교체 후 함께 쓰는 것: " .. keep, 0.78, 0.78, 0.78, true) end
  end
  -- 적중: 바꾼 뒤 합계(장비 + 직접 입력한 특성 보너스)와 상한. 상한을 넘는 적중은 점수에 넣지 않음
  local h = r.hit
  if h then
    local src = (h.bonus > 0) and ("장비 %.1f + 특성 %.1f"):format(h.gear, h.bonus) or "장비만, 특성 보너스는 /전리품 적중"
    tooltip:AddLine(("  적중: 바꾼 뒤 %.1f%% (%s) / 상한 %s %d%%")
      :format(h.after, src, h.spell and "주문" or "근접", h.cap), 0.78, 0.78, 0.78, true)
    if h.cut > 0.05 then
      tooltip:AddLine(("  |cffffd24d상한을 넘는 적중 %.1f%%는 점수에 넣지 않았습니다|r"):format(h.cut),
        0.78, 0.78, 0.78, true)
    end
  end
  -- (0.19.0) 가방에서 강조된 장비: 등급, 바꿀 장비, 달라지는 능력치 (Engine/BagUpgrade.lua)
  local up = NS.BagUp and NS.BagUp.ForTooltip(link)
  if up then
    local head = ("  |cff33ff66%s %s|r"):format(up.grade == "BIG" and "▲▲" or "▲", NS.BagUp.LABEL[up.grade])
    -- 두 칸 부위는 위의 "교체 대상" 줄이 이미 알려 줌
    if not up.swap then
      head = head .. (up.vsBag and " · 비교한 장비: " or " · 바꿀 장비: ") .. (#up.old > 0 and table.concat(up.old, ", ") or "빈 칸")
    end
    if up.secondary then head = head .. " (주 특성 기준)" end
    tooltip:AddLine(head, 0.78, 0.78, 0.78, true)
    if #up.stats > 0 then tooltip:AddLine("    " .. table.concat(up.stats, "  "), 0.78, 0.78, 0.78, true) end
    local line = NS.BagUp.BiSLine(link:match("item:(%d+)"))
    if line then tooltip:AddLine("    " .. line, 0.78, 0.78, 0.78, true) end
  end
  -- (0.15.0) BiS 후보: 이미 계산해 둔 순위에서만 찾음(여기서 계산을 걸지 않음)
  local Rank = NS.BiSRank
  local id = link:match("item:(%d+)")
  if Rank and Rank.BadgeText and id then
    local text, list = Rank.BadgeText(id)
    if text then
      tooltip:AddLine("  |cffffd100" .. text .. "|r", 0.78, 0.78, 0.78, true)
      -- (0.17.0) 얻는 곳 한 줄(계산 때 저장한 첫 경로). 1위가 아니어도 보이게
      local p
      for _, e in ipairs(list or {}) do
        if type(e.paths) == "table" and e.paths[1] then p = e.paths[1] break end
      end
      if p and NS.Paths and NS.Paths.Text then
        local ok, s = pcall(NS.Paths.Text, p)
        if ok and type(s) == "string" then tooltip:AddLine("    얻는 곳: " .. s, 0.78, 0.78, 0.78, true) end
      end
    end
  end
end

-- 줄을 넣은 뒤 Show 를 다시 불러 크기를 맞춘다. DaylightUI "Rich" 툴팁은 이 Show 에서 다른 애드온 줄을 카드로 가져간다
local function addAndFit(tooltip, link)
  local before = tooltip.NumLines and tooltip:NumLines()
  addLines(tooltip, link)
  local after = tooltip.NumLines and tooltip:NumLines()
  if NS.TooltipDebug then NS.TooltipDebug(("줄 수 %s → %s"):format(tostring(before), tostring(after))) end
  if before ~= after and tooltip.Show and tooltip:IsShown() then tooltip:Show() end
end

-- 디버그(/전리품 debug)일 때만 툴팁 처리 단계를 채팅에 찍는다
local function dbg(msg) if NS.debug then NS.Print("|cff999999[툴팁]|r " .. msg) end end
NS.TooltipDebug = dbg

local function onItemTooltip(tooltip, data)
  if NS.IsOff() then return end -- (0.21.0) 비서에서 끔
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  local link
  if tooltip.GetItem then
    local ok, _, l = pcall(tooltip.GetItem, tooltip)
    if ok and type(l) == "string" and not NS.IsSecret(l) then link = l end
  end
  -- GetItem 이 링크를 못 줄 때는 툴팁 데이터(hyperlink 또는 아이템 번호)에서 꺼낸다
  if not link and type(data) == "table" then
    local h = data.hyperlink
    if type(h) == "string" and not NS.IsSecret(h) then
      link = h
    elseif type(data.id) == "number" and not NS.IsSecret(data.id) and GetItemInfo then
      local ok, _, l = pcall(GetItemInfo, data.id)
      if ok and type(l) == "string" and not NS.IsSecret(l) then link = l end
    end
  end
  if not link then dbg("아이템 링크를 얻지 못했습니다"); return end
  local ok, err = NS.Safe(addAndFit, tooltip, link)
  if not ok then dbg("오류: " .. tostring(err)) end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, onItemTooltip)
  NS.tooltipHooked = true
end
