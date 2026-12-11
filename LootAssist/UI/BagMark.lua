-- (0.19.0) 가방 칸에 업그레이드 표시: 왼쪽 위 초록 화살표와 등급색 테두리
-- 판정은 Engine/BagUpgrade.lua. 여기서는 그리기만 한다.
-- 다른 애드온과 게임 버튼의 부품·스크립트·값은 건드리지 않는다. 자기 자식 프레임만 만들고 마우스는 받지 않는다.
--   DaylightUI 가방: 공개 API(1.3 이상)의 "bagslot" 칸. API.Attach 가 주는 덮개 위에만 그린다.
--   게임 기본 가방 : ContainerFrame1~13, ContainerFrameCombinedBags
local _, NS = ...
local U = NS.BagUp

local slots = setmetatable({}, { __mode = "k" }) -- [가방 버튼] = { mark, bag, slot, link, quality, dui }
local duiOK, frameCount = false, 0
local ATLAS = "bags-greenarrow" -- 게임의 업그레이드 화살표 (20x22)
local GREEN = { 0.2, 1, 0.4 }
-- 등급색 (회색·흰색은 화살표와 같은 초록)
local QUALITY = { [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 } }
-- 등급별 모양: 화살표 높이(칸 크기 대비), 개수, 투명도, 테두리 두께, 빛
local LOOK = {
  BIG = { size = 0.45, count = 2, alpha = 1, border = 3, glow = true },
  UP = { size = 0.45, count = 1, alpha = 1, border = 2 },
  MINOR = { size = 0.30, count = 1, alpha = 0.6, border = 0 },
}

local function hasAtlas()
  local get = C_Texture and C_Texture.GetAtlasInfo
  if not get then return false end
  local ok, info = pcall(get, ATLAS)
  return ok and info ~= nil
end

-- 화살표 하나. 게임 그림이 없으면 글자로
local function makeArrow(mark, level)
  if hasAtlas() then
    local t = mark:CreateTexture(nil, "OVERLAY", nil, level)
    t:SetAtlas(ATLAS)
    return t
  end
  local fs = mark:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs.isText = true
  fs:SetFont(STANDARD_TEXT_FONT, 14, "OUTLINE")
  fs:SetTextColor(GREEN[1], GREEN[2], GREEN[3])
  fs:SetText("▲")
  return fs
end

local function makeRing(mark)
  local ring = CreateFrame("Frame", nil, mark)
  ring:SetAllPoints(mark)
  ring:EnableMouse(false)
  ring.edges = {}
  for i = 1, 4 do ring.edges[i] = ring:CreateTexture(nil, "ARTWORK") end
  local e = ring.edges
  e[1]:SetPoint("TOPLEFT"); e[1]:SetPoint("TOPRIGHT")
  e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT")
  e[3]:SetPoint("TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT")
  e[4]:SetPoint("TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT")
  -- 은은한 밝기 변화 (애니메이션 그룹, OnUpdate 없음)
  local ag = ring.CreateAnimationGroup and ring:CreateAnimationGroup()
  if ag then
    local fade = ag:CreateAnimation("Alpha")
    if fade then
      fade:SetFromAlpha(1)
      fade:SetToAlpha(0.35)
      fade:SetDuration(1.2)
    end
    ag:SetLooping("BOUNCE")
  end
  ring.anim = ag
  ring:Hide()
  return ring
end

local function stopGlow(mark)
  if mark.ring and mark.ring.anim then mark.ring.anim:Stop() end
end

local function hideMark(mark)
  stopGlow(mark)
  if mark.ring then mark.ring:Hide() end
  for _, a in ipairs(mark.arrows or {}) do a:Hide() end
end

-- DaylightUI 는 귀속 전 장비의 왼쪽 위에 "BoE"를 쓴다. 가리지 않게 화살표를 내린다
local function unbound(s)
  local C = C_Container
  if not (s.dui and C and C.GetContainerItemInfo) then return false end
  local ok, info = pcall(C.GetContainerItemInfo, s.bag, s.slot)
  if not ok or type(info) ~= "table" or NS.IsSecret(info.isBound) or info.isBound ~= false then return false end
  local it = C_Item and C_Item.GetItemInfo
  if not it then return false end
  local ok2, bind = pcall(function() return (select(14, it(s.link))) end)
  return ok2 and (bind == 2 or bind == 3)
end

local function paint(s)
  local mark = s.mark
  if not mark then return end
  if NS.IsOff() then hideMark(mark); return end -- (0.21.0) 비서에서 끄면 가방 표시 숨김
  local r = U.Get(s.link)
  local grade = r and r.grade
  if not U.Wanted(grade) then hideMark(mark); return end
  local look = LOOK[grade]
  -- 화살표
  if not mark.arrows then mark.arrows = { makeArrow(mark, 7), makeArrow(mark, 6) } end
  local w = mark:GetWidth()
  if type(w) ~= "number" or NS.IsSecret(w) or w < 10 then w = 36 end
  local h = w * look.size
  local top = unbound(s) and -10 or -1
  for i, a in ipairs(mark.arrows) do
    if i <= look.count then
      if a.isText then a:SetFont(STANDARD_TEXT_FONT, h, "OUTLINE") else a:SetSize(h * 20 / 22, h) end
      a:ClearAllPoints()
      a:SetPoint("TOPLEFT", mark, "TOPLEFT", 1, top - (i - 1) * h * 0.55)
      a:SetAlpha(look.alpha)
      a:Show()
    else
      a:Hide()
    end
  end
  -- 테두리
  if look.border > 0 and NS.db.bagBorder ~= false then
    if not mark.ring then mark.ring = makeRing(mark) end
    local ring, c = mark.ring, QUALITY[s.quality or 0] or GREEN
    for i, e in ipairs(ring.edges) do
      e:SetColorTexture(c[1], c[2], c[3], 1)
      if i <= 2 then e:SetHeight(look.border) else e:SetWidth(look.border) end
    end
    ring:Show()
    if look.glow and NS.db.bagAnim ~= false and mark:IsVisible() then
      if ring.anim and not ring.anim:IsPlaying() then ring.anim:Play() end
    else
      stopGlow(mark)
    end
  elseif mark.ring then
    stopGlow(mark)
    mark.ring:Hide()
  end
end

local function paintAll()
  for _, s in pairs(slots) do paint(s) end
end
NS.On("BAG_UP_DONE", paintAll)
NS.On("COMPANION_OFF_CHANGED", paintAll) -- (0.21.0)

-- 장비가 든 가방 칸이 하나라도 화면에 보이는지 (안 보이면 계산하지 않음)
function U.AnyVisible()
  for _, s in pairs(slots) do
    if s.link and s.mark and s.mark:IsVisible() then return true end
  end
  return false
end

-- 칸 하나의 내용을 기억하고 그린다. parent = 표시를 얹을 프레임을 돌려주는 함수
local function setSlot(button, parent, bag, slot, link, quality, dui)
  local s = slots[button]
  local ok = type(bag) == "number" and not NS.IsSecret(bag) and bag >= 0 and bag <= 4
    and type(slot) == "number" and U.IsGear(link)
  if not ok then
    if s then s.link = nil; if s.mark then hideMark(s.mark) end end
    return
  end
  if not s then s = {}; slots[button] = s end
  s.bag, s.slot, s.link, s.dui = bag, slot, link, dui
  s.quality = (type(quality) == "number" and not NS.IsSecret(quality)) and quality or nil
  if not s.mark then
    -- 전투 중에는 보호된 게임 버튼에 새 프레임을 붙이지 않는다 (DaylightUI 덮개는 보호된 프레임이 아님)
    if not dui and InCombatLockdown() and button.IsProtected and button:IsProtected() then return end
    local p = parent(button)
    if not p then return end
    local mark = CreateFrame("Frame", nil, p)
    mark:SetAllPoints(p)
    if not dui then mark:SetFrameLevel(p:GetFrameLevel() + 5) end
    mark:EnableMouse(false)
    -- 자기 프레임의 OnShow/OnHide 는 가방 창이 열리고 닫힐 때도 불린다
    mark:SetScript("OnShow", function()
      NS.Safe(paint, s)
      if s.link then U.Request() end
    end)
    mark:SetScript("OnHide", stopGlow)
    s.mark = mark
  end
  paint(s)
  if U.Enabled() and s.mark:IsVisible() then U.Request() end
end
NS.SetBagSlot = setSlot -- 시험용

-- DaylightUI 가방 ----------------------------------------------------------------

local function setupDUI()
  local D = rawget(_G, "DaylightUI")
  local api = type(D) == "table" and D.API
  if type(api) ~= "table" or api.major ~= 1 or (tonumber(api.minor) or 0) < 3 then return end
  if type(api.For) ~= "function" or type(api.Attach) ~= "function" then return end
  local me = api.For("LootAssist")
  if type(me) ~= "table" or type(me.Paint) ~= "function" then return end
  me.Paint("bagslot", function(button, _, info)
    if type(info) ~= "table" then info = {} end
    NS.Safe(setSlot, button, api.Attach, info.bag, info.slot, info.link, info.quality, true)
  end)
  duiOK = true
end

-- 게임 기본 가방 -----------------------------------------------------------------

local function itself(button) return button end

local function updateButton(button)
  local bag
  if button.GetBagID then
    local ok, b = pcall(button.GetBagID, button)
    if ok then bag = b end
  end
  if bag == nil then
    local p = button:GetParent()
    bag = p and p.GetID and p:GetID()
  end
  local slot = button:GetID()
  local link, quality
  local C = C_Container
  if type(bag) == "number" and bag >= 0 and bag <= 4 and type(slot) == "number" and slot > 0 and C then
    local ok, l = pcall(C.GetContainerItemLink, bag, slot)
    if ok then link = l end
    if C.GetContainerItemInfo then
      local ok2, info = pcall(C.GetContainerItemInfo, bag, slot)
      if ok2 and type(info) == "table" then quality = info.quality end
    end
  end
  setSlot(button, itself, bag, slot, link, quality, false)
end

local function updateFrame(frame)
  if not (frame and frame.IsShown and frame:IsShown()) then return end
  if frame.EnumerateValidItems then
    local ok = pcall(function()
      for _, b in frame:EnumerateValidItems() do updateButton(b) end
    end)
    if ok then return end
  end
  local name = frame.GetName and frame:GetName()
  if not name then return end
  for i = 1, 40 do
    local b = rawget(_G, name .. "Item" .. i)
    if not b then break end
    updateButton(b)
  end
end

local gameFrames = {}
local function setupGame()
  local list = gameFrames
  for i = 1, 13 do list[#list + 1] = rawget(_G, "ContainerFrame" .. i) end
  list[#list + 1] = rawget(_G, "ContainerFrameCombinedBags")
  for _, f in ipairs(list) do
    frameCount = frameCount + 1
    if type(f.UpdateItems) == "function" then
      hooksecurefunc(f, "UpdateItems", function(self) NS.Safe(updateFrame, self) end)
    end
    f:HookScript("OnShow", function(self)
      C_Timer.After(0, function() NS.Safe(updateFrame, self) end)
    end)
  end
  if type(rawget(_G, "ContainerFrame_Update")) == "function" then
    hooksecurefunc("ContainerFrame_Update", function(f) NS.Safe(updateFrame, f) end)
  end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_REGEN_ENABLED" then -- 전투 중에 미룬 게임 가방 칸
    for _, g in ipairs(gameFrames) do NS.Safe(updateFrame, g) end
    return
  end
  NS.Safe(setupDUI)
  NS.Safe(setupGame)
end)

-- 명령 /전리품 가방 [테두리|빛|소폭|비교|대폭만|진단] --------------------------------------

local TOGGLES = {
  ["테두리"] = { key = "bagBorder", label = "가방 강조 테두리" },
  ["빛"] = { key = "bagAnim", label = "가방 강조 빛(대폭 업그레이드)" },
  ["소폭"] = { key = "bagMinor", label = "소폭 업그레이드 표시" },
  ["비교"] = { key = "bagTip", label = "툴팁 비교 줄" },
}

local function diagnose()
  local gear, count = 0, { BIG = 0, UP = 0, MINOR = 0 }
  for _, s in pairs(slots) do
    if s.link then
      gear = gear + 1
      local r = U.Get(s.link)
      if r then count[r.grade] = count[r.grade] + 1 end
    end
  end
  NS.Print(("가방 강조 %s · DaylightUI 연결 %s · 게임 가방 창 %d개 · 화살표 그림 %s"):format(
    U.Enabled() and "켬" or "끔", duiOK and "됨" or "안 됨", frameCount, hasAtlas() and "있음" or "없음(글자로 표시)"))
  NS.Print(("장비 칸 %d개: 대폭 %d · 업그레이드 %d · 소폭 %d"):format(gear, count.BIG, count.UP, count.MINOR))
end

function NS.BagMarkCommand(arg)
  arg = (arg or ""):match("^%s*(.-)%s*$")
  local t = TOGGLES[arg]
  if arg == "" then
    NS.db.bagMark = (NS.db.bagMark == false)
    NS.Print("가방 업그레이드 강조 " .. (NS.db.bagMark and "켬" or "끔"))
    if NS.db.bagMark then U.Invalidate() end
  elseif t then
    NS.db[t.key] = (NS.db[t.key] == false)
    NS.Print(t.label .. " " .. (NS.db[t.key] and "켬" or "끔"))
  elseif arg == "대폭만" then
    NS.db.bagBigOnly = not NS.db.bagBigOnly
    NS.Print("대폭 업그레이드만 표시 " .. (NS.db.bagBigOnly and "켬" or "끔"))
  elseif arg == "진단" then
    diagnose()
    return
  else
    NS.Print("사용법: /전리품 가방 [테두리, 빛, 소폭, 비교, 대폭만, 진단 중 하나] - 뒤에 아무것도 없으면 강조 켜기/끄기")
    return
  end
  paintAll()
end
