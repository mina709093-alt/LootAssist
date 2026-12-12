-- (0.23.0) 아제로스 비서 통합 메인 창 아이템 › 장비 목표 페이지 (B안으로 새로 그림)
--   0.22.x에서는 전리품 도우미 창(360폭)을 그대로 옮겨 붙였더니 큰 화면 가운데에 작게 떠 있어 어색했습니다(사용자 2026-12-11).
--   이 페이지는 같은 자료·같은 함수로 화면 전체를 씁니다:
--     위: 카드 3개(현재 위치 · 내 캐릭터 · 역할) / 아래 왼쪽: 특성 카드(주·부 특성 단추, [칸별 BiS 목표 보기]) / 아래 오른쪽: 파티원 카드
--   특성 바꾸기는 NS.SetPrimarySpec·SetSecondarySpec(창과 같은 함수, SPEC_CHANGED), 파티원 특성은 NS.CyclePartySpec.
--   예전 창(UI/MainWindow.lua)은 코어가 없거나 예전 창 스위치가 켜져 있을 때 그대로 씁니다.
local _, NS = ...

local CAT, ID = "item", "bis"
local P = {}
NS.MainPage = P

local function Core()
  local ac = rawget(_G, "AzerothCompanion")
  if type(ac) ~= "table" or type(ac.RegisterPage) ~= "function" or type(ac.UsesMainWindow) ~= "function" then return nil end
  return ac
end

local function Skin()
  local ac = Core()
  local s = ac and type(ac.Get) == "function" and ac.Get("Skin") or nil
  if type(s) ~= "table" or type(s.T) ~= "table" or type(s.Card) ~= "function" then return nil end
  return s
end

local GAP = 12
local CARD_H = 76
-- (0.24.0) 코어 공통 페이지 틀(0.5.0+, Get("Kit"))이 있으면 숫자 칸·카드를 틀 부품으로 (AGENTS.md 0-0절, 대시보드형)
local function Kit()
  local ac = Core()
  if not (ac and type(ac.Get) == "function") then return nil end
  local ok, k = pcall(ac.Get, "Kit")
  return ok and type(k) == "table" and k or nil
end

local function StatCard(pg, label)
  local S = pg.S
  local c = S.Card(pg.page)
  c:SetHeight(CARD_H)
  c.label = S.Text(c, false, S.TYPE.caption, S.T.muted)
  c.label:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -12)
  c.label:SetText(label)
  c.value = S.Text(c, true, S.TYPE.titleM, S.T.text)
  c.value:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -30)
  c.value:SetPoint("RIGHT", c, "RIGHT", -14, 0)
  if c.value.SetWordWrap then c.value:SetWordWrap(false) end
  c.sub = S.Text(c, false, S.TYPE.caption, S.T.text2)
  c.sub:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -54)
  c.sub:SetPoint("RIGHT", c, "RIGHT", -14, 0)
  if c.sub.SetWordWrap then c.sub:SetWordWrap(false) end
  return c
end

local function SpecButtons(pg, parent, onPick)
  local list = {}
  for i = 1, 4 do
    local b = pg.S.NewButton(parent, "", "secondary", 80, pg.S.SIZE.button)
    b:SetScript("OnClick", function(self) if self.enabledState and self.specKey then NS.Safe(onPick, self.specKey) end end)
    b:SetScript("OnEnter", function(self)
      if self.tip and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.tip)
        GameTooltip:Show()
      end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    list[i] = b
  end
  return list
end

local function Build(page, pg)
  local S = Skin()
  if not S then return end
  pg.S, pg.page = S, page
  P.last = pg -- 시험용

  local K = Kit()
  pg.K = K
  if K then
    pg.stats = K.StatRow(page, 3)
    pg.cLoc, pg.cChar, pg.cRole = pg.stats.cards[1], pg.stats.cards[2], pg.stats.cards[3]
    for i, c in ipairs(pg.stats.cards) do
      c.sub = c.note
      c.label:SetText(({ "현재 위치", "내 캐릭터", "역할" })[i])
    end
  else
    pg.cLoc = StatCard(pg, "현재 위치")
    pg.cChar = StatCard(pg, "내 캐릭터")
    pg.cRole = StatCard(pg, "역할")
  end

  -- 특성 카드
  local spec
  if K then
    spec = K.Section(page, "특성")
  else
    spec = S.Card(page)
    local t = S.Text(spec, true, S.TYPE.section, S.T.text)
    t:SetPoint("TOPLEFT", spec, "TOPLEFT", 14, -12)
    t:SetText("특성")
  end
  pg.spec = spec
  pg.pLabel = S.Text(spec, false, S.TYPE.bodyS, S.T.text2)
  pg.dy = K and -8 or 0 -- 틀 카드는 머리줄(36) 아래부터
  pg.pLabel:SetPoint("TOPLEFT", spec, "TOPLEFT", 14, -40 + pg.dy)
  pg.pLabel:SetText("주 특성")
  pg.pBtns = SpecButtons(pg, spec, NS.SetPrimarySpec)
  pg.sLabel = S.Text(spec, false, S.TYPE.bodyS, S.T.text2)
  pg.sLabel:SetPoint("TOPLEFT", spec, "TOPLEFT", 14, -104 + pg.dy)
  pg.sLabel:SetText("부 특성")
  pg.sBtns = SpecButtons(pg, spec, NS.SetSecondarySpec)
  pg.sNote = S.Text(spec, false, S.TYPE.caption, S.T.muted)
  pg.sNote:SetPoint("TOPLEFT", spec, "TOPLEFT", 14, -164 + pg.dy)
  pg.sNote:SetPoint("RIGHT", spec, "RIGHT", -14, 0)
  if pg.sNote.SetWordWrap then pg.sNote:SetWordWrap(true) end
  pg.goBis = S.NewButton(spec, "칸별 BiS 목표 보기", "primary", 180, S.SIZE.button)
  pg.goBis:SetPoint("BOTTOMLEFT", spec, "BOTTOMLEFT", 14, 14)
  pg.goBis:SetScript("OnClick", function()
    local ac = Core()
    if ac and ac.OpenMain then ac.OpenMain("item", "upgrade", "target") end
  end)
  pg.goNote = S.Text(spec, false, S.TYPE.caption, S.T.muted)
  pg.goNote:SetPoint("LEFT", pg.goBis, "RIGHT", 10, 0)
  pg.goNote:SetPoint("RIGHT", spec, "RIGHT", -14, 0)
  pg.goNote:SetText("특성을 바꾸면 업그레이드 › 칸별 목표의 BiS 계산도 이 특성 기준입니다.")
  if pg.goNote.SetWordWrap then pg.goNote:SetWordWrap(true) end

  -- 파티원 카드
  local party
  if K then
    party = K.Section(page, "파티원")
  else
    party = S.Card(page)
    local pt = S.Text(party, true, S.TYPE.section, S.T.text)
    pt:SetPoint("TOPLEFT", party, "TOPLEFT", 14, -12)
    pt:SetText("파티원")
  end
  pg.party = party
  pg.pHint = S.Text(party, false, S.TYPE.caption, S.T.muted)
  pg.pHint:SetPoint("TOPLEFT", party, "TOPLEFT", 14, K and -44 or -32)
  pg.pHint:SetPoint("RIGHT", party, "RIGHT", -14, 0)
  pg.pHint:SetText("특성 단추: 왼쪽 클릭 주 특성, 오른쪽 클릭 부 특성")
  pg.rows = {}
  for i = 1, 4 do
    local r = CreateFrame("Frame", nil, party)
    r:SetHeight(S.SIZE.row)
    local ry = (K and -64 or -52) - (i - 1) * (S.SIZE.row + 4)
    r:SetPoint("TOPLEFT", party, "TOPLEFT", 8, ry)
    r:SetPoint("TOPRIGHT", party, "TOPRIGHT", -8, ry)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints(r)
    S.Solid(r.bg, S.T.bg3, 1)
    r.name = S.Text(r, true, S.TYPE.body, S.T.text)
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 10, -5)
    r.tag = S.Text(r, false, S.TYPE.caption, S.T.muted)
    r.tag:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 10, 5)
    r.spec = S.NewButton(r, "", "secondary", 150, 26)
    r.spec:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.spec:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.spec:SetScript("OnClick", function(self, button)
      if self.enabledState and r.member then
        NS.Safe(NS.CyclePartySpec, r.member, button == "RightButton")
        P.Refresh(pg)
      end
    end)
    r:Hide()
    pg.rows[i] = r
  end
  pg.pEmpty = S.Text(party, false, S.TYPE.body, S.T.muted)
  pg.pEmpty:SetPoint("TOPLEFT", party, "TOPLEFT", 14, K and -68 or -56)
  pg.pEmpty:SetPoint("RIGHT", party, "RIGHT", -14, 0)
  if pg.pEmpty.SetWordWrap then pg.pEmpty:SetWordWrap(true) end
  pg.pEmpty:SetText("파티에 들어가면 파티원이 여기에 보입니다. 애드온을 쓰는 파티원은 특성을 자동으로 받습니다.")

  pg.footer = S.Text(page, false, S.TYPE.caption, S.T.muted)
  pg.footer:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 2, 0)
  pg.footer:SetPoint("RIGHT", page, "RIGHT", 0, 0)

  page:SetScript("OnSizeChanged", function() P.Layout(pg) end)
  P.Layout(pg)
end

-- 페이지 폭에 맞춰 카드 자리 정하기 (창 크기를 바꾸면 다시)
function P.Layout(pg)
  if not (pg and pg.S) then return end
  local page = pg.page
  local w = tonumber(page:GetWidth()) or 0
  if w <= 0 then w = 696 end
  local gap, top
  if pg.stats then
    gap = pg.K.GAP
    pg.stats:ClearAllPoints()
    pg.stats:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    pg.stats:SetWidth(w)
    pg.stats:Layout()
    top = -(pg.K.STAT_H + gap)
  else
    gap = GAP
    local cw = (w - GAP * 2) / 3
    for i, c in ipairs({ pg.cLoc, pg.cChar, pg.cRole }) do
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", page, "TOPLEFT", (i - 1) * (cw + GAP), 0)
      c:SetWidth(cw)
    end
    top = -(CARD_H + GAP)
  end
  local lw = math.floor((w - gap) * 0.52)
  pg.spec:ClearAllPoints()
  pg.spec:SetPoint("TOPLEFT", page, "TOPLEFT", 0, top)
  pg.spec:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 20)
  pg.spec:SetWidth(lw)
  pg.party:ClearAllPoints()
  pg.party:SetPoint("TOPLEFT", page, "TOPLEFT", lw + gap, top)
  pg.party:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 20)
  pg.specW = lw
  for _, set in ipairs({ { pg.pBtns, -60 + (pg.dy or 0) }, { pg.sBtns, -124 + (pg.dy or 0) } }) do
    set[1][1]:ClearAllPoints()
    set[1][1]:SetPoint("TOPLEFT", pg.spec, "TOPLEFT", 14, set[2])
    for i = 2, #set[1] do
      set[1][i]:ClearAllPoints()
      set[1][i]:SetPoint("LEFT", set[1][i - 1], "RIGHT", 6, 0)
    end
  end
end

-- 특성 단추: 직업 특성 수만큼 카드 폭을 나눠 채움
local function FillSpecs(pg, btns, classData, selected, enabled, disabledKey)
  local specs = classData and classData.specs or {}
  local n = math.max(1, math.min(4, #specs))
  local bw = math.floor(((pg.specW or 360) - 28 - (n - 1) * 6) / n)
  for i, b in ipairs(btns) do
    local s = specs[i]
    if s then
      b.specKey = s.key
      b:SetLabel(s.name)
      b:SetWidth(bw)
      b.tip = s.name .. " - " .. (NS.ROLE_LABEL[s.role] or s.role)
      local ok = enabled and s.key ~= disabledKey
      b.enabledState = ok
      b:SetKind(selected == s.key and "selected" or "secondary")
      if b.cText then b.cText:SetAlpha(ok and 1 or 0.45) end
      b:Show()
    else
      b.specKey = nil
      b:Hide()
    end
  end
end

local SOURCE = { comm = "자동 공유", manual = "직접 설정" }

function P.Refresh(pg)
  if not (pg and pg.S) then return end
  local S = pg.S
  local info = NS.GetPlayerInfo()
  local classData = NS.GetClassData(info.class)
  local c = NS.Char()

  local kind, place = NS.GetLocation()
  pg.cLoc.value:SetText(place or "-")
  pg.cLoc.sub:SetText(NS.LOCATION_LABEL[kind] or kind or "")
  pg.cChar.value:SetText(NS.ClassColorText(info.class, info.name or "?"))
  pg.cChar.sub:SetText(("%s · %d레벨"):format(info.className or "?", info.level or 0))
  local p, s = NS.GetActiveSpecs()
  local ps, ss = NS.GetSpec(info.class, p), NS.GetSpec(info.class, s)
  if ps then
    pg.cRole.value:SetText(NS.ROLE_LABEL[ps.role] or ps.role)
    pg.cRole.sub:SetText(ps.name .. (ss and (" / 부: " .. ss.name .. " (" .. (NS.ROLE_LABEL[ss.role] or ss.role) .. ")") or ""))
    S.Ink(pg.cRole.value, S.T.text)
  else
    pg.cRole.value:SetText("주 특성을 골라 주세요")
    pg.cRole.sub:SetText("아래 특성 카드에서 고르면 BiS 계산 기준이 됩니다")
    S.Ink(pg.cRole.value, S.T.warning)
  end

  local dualOK = (info.level or 0) >= NS.DUAL_SPEC_LEVEL
  P.Layout(pg)
  FillSpecs(pg, pg.pBtns, classData, c.primary, true, nil)
  FillSpecs(pg, pg.sBtns, classData, dualOK and c.secondary or nil, dualOK, c.primary)
  pg.sNote:SetText(dualOK and "한 번 더 누르면 부 특성을 해제합니다."
    or ("부 특성은 %d레벨(이중 특성)부터 고를 수 있습니다."):format(NS.DUAL_SPEC_LEVEL))

  local n = #NS.Party
  pg.pEmpty:SetShown(n == 0)
  for i, r in ipairs(pg.rows) do
    local m = NS.Party[i]
    r.member = m
    if m then
      local mi = NS.MemberInfo(m)
      r.name:SetText(("%s  %d"):format(NS.ClassColorText(m.class, m.name or "?"), m.level or 0))
      local sp = NS.GetSpec(m.class, mi.primary)
      local s2 = NS.GetSpec(m.class, mi.secondary)
      local label = sp and sp.name or "특성 미확인"
      if s2 then label = label .. " / " .. s2.name end
      r.spec:SetLabel(label)
      r.spec.enabledState = mi.specSource ~= "comm"
      r.spec:SetKind(sp and "selected" or "secondary")
      local gear = (mi.gearSource == "comm" and "장비 공유") or (mi.gearSource == "inspect" and "살펴보기") or "장비 미확인"
      r.tag:SetText((SOURCE[mi.specSource] or "특성 미확인") .. " · " .. gear)
      r:Show()
    else
      r:Hide()
    end
  end
  local desc = NS.DescribeCurrentDungeon and NS.DescribeCurrentDungeon()
  pg.footer:SetText(desc or "")
end

-- 메인 창 안에 띄울지(코어가 있고 예전 창 스위치가 꺼져 있을 때)
function P.Embedded()
  local ac = Core()
  return ac ~= nil and ac.UsesMainWindow() == true and Skin() ~= nil
end

local registered = false
function P.Register()
  if registered then return true end
  local ac = Core()
  if not (ac and Skin()) then return false end
  registered = ac.RegisterPage(CAT, ID, {
    title = "장비 목표", order = 10, module = "LootAssist",
    build = function(page, pg) Build(page, pg) end,
    refresh = function(pg) P.Refresh(pg) end,
  }) == true
  if not registered then return false end
  local function Dirty() pcall(ac.MarkPageDirty, CAT, ID) end
  NS.On("SPEC_CHANGED", Dirty)
  NS.On("PARTY_CHANGED", Dirty)
  -- /전리품·미니맵 단추: 메인 창이면 이 페이지 열기·닫기, 아니면 예전 창
  local orig = NS.ToggleMainWindow
  NS.ToggleMainWindow = function(...)
    if P.Embedded() then
      local shown, cat, id = ac.MainState()
      if shown and cat == CAT and id == ID then ac.CloseMain() else ac.OpenMain(CAT, ID) end
      return
    end
    return orig(...)
  end
  return true
end
