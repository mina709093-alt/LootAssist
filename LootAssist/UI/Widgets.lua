-- 공용 위젯: 어두운 평면 스타일
local _, NS = ...

-- (0.10.3) 상수팩 공통 모양: KQuestGuide Skin.lua(KQG.Skin) 값과 같음. 값을 바꿀 때는 Skin.lua와 같이 고칩니다.
--   KQuestGuide 없이도 동작하도록 값을 이 파일에 둡니다(KQG.Skin을 부르지 않음).
local INK = {
  title = { 1, 1, 1 },
  text = { 0.949, 0.933, 0.902 },
  label = { 0.76, 0.71, 0.62 },
  off = { 0.55, 0.51, 0.45 },
}
local BG = { 0.078, 0.078, 0.090 }
local BORDER = { 0.024, 0.024, 0.027 }
local GRAD = { { 0.118, 0.565, 1 }, { 0.635, 0.369, 0.780 }, { 1, 0.604, 0.122 } }
local ACCENT = { 0.72, 0.70, 0.66 }
local FONT_R = "Interface\\AddOns\\KQuestGuide\\fonts\\MaruBuri-Regular.ttf"
local FONT_B = "Interface\\AddOns\\KQuestGuide\\fonts\\MaruBuri-Bold.ttf"

-- 바탕색 위에 c를 a만큼 섞은 색 (KQG의 반투명 흰색·강조색 덧칠과 같은 모양)
local function over(c, a)
  return { BG[1] + (c[1] - BG[1]) * a, BG[2] + (c[2] - BG[2]) * a, BG[3] + (c[3] - BG[3]) * a, 1 }
end

-- 색 표 (키는 예전과 같고 값만 KQG 모양으로 바꿨습니다)
NS.Style = {
  bg = { BG[1], BG[2], BG[3], 0.95 },
  border = { BORDER[1], BORDER[2], BORDER[3], 1 },
  panel = over({ 0, 0, 0 }, 0.3),
  btn = over({ 1, 1, 1 }, 0.06),
  btnHover = over({ 1, 1, 1 }, 0.12),
  btnEdge = { BORDER[1], BORDER[2], BORDER[3], 1 },
  selected = over(ACCENT, 0.28),
  disabled = over({ 0, 0, 0 }, 0.2),
  accent = ACCENT,
  muted = INK.off,
  title = INK.title,
  text = INK.text,
  label = INK.label,
}

-- DaylightUI가 있으면 그 강조색 (없거나 오류면 기본 강조색). KQG.Skin.Accent와 같음
function NS.Accent()
  local D = rawget(_G, "DaylightUI")
  local st = type(D) == "table" and D.Style
  if type(st) == "table" and type(st.Accent) == "function" then
    local ok, r, g, b = pcall(st.Accent)
    if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then return { r, g, b } end
  end
  return ACCENT
end

-- 마루부리 글꼴(KQuestGuide 폴더)을 쓰고, 없으면 기본 글꼴로
function NS.SetFont(fs, size, bold)
  local ok, r = pcall(fs.SetFont, fs, bold and FONT_B or FONT_R, size or 12, "")
  if not ok or r == false then
    pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, size or 12, "")
  end
  return fs
end

-- 단색 칠하기 (SetColorTexture가 없으면 흰 텍스처에 색 입히기). KQG.Skin.Solid와 같음
local function solid(tex, c, al)
  if tex.SetColorTexture then
    tex:SetColorTexture(c[1], c[2], c[3], al or 1)
  else
    tex:SetTexture("Interface\\Buttons\\WHITE8X8")
    tex:SetVertexColor(c[1], c[2], c[3], al or 1)
  end
end

local function grad(tex, a, b)
  solid(tex, { 1, 1, 1 })
  local ok = false
  if CreateColor then
    ok = pcall(tex.SetGradient, tex, "HORIZONTAL", CreateColor(a[1], a[2], a[3], 1), CreateColor(b[1], b[2], b[3], 1))
  end
  if not ok then ok = pcall(tex.SetGradientAlpha, tex, "HORIZONTAL", a[1], a[2], a[3], 1, b[1], b[2], b[3], 1) end
  if not ok then solid(tex, a) end
end

-- 창 맨 위 파랑 → 보라 → 주황 선 (KQG.Skin.TopLine과 같은 모양)
function NS.TopLine(f, h, inset)
  h, inset = h or 2, inset or 1
  local a = f:CreateTexture(nil, "ARTWORK")
  a:SetPoint("TOPLEFT", f, "TOPLEFT", inset, -inset)
  a:SetPoint("TOPRIGHT", f, "TOP", 0, -inset)
  a:SetHeight(h)
  local b = f:CreateTexture(nil, "ARTWORK")
  b:SetPoint("TOPLEFT", f, "TOP", 0, -inset)
  b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -inset, -inset)
  b:SetHeight(h)
  grad(a, GRAD[1], GRAD[2])
  grad(b, GRAD[2], GRAD[3])
  return a, b
end

local FLAT = "Interface\\Buttons\\WHITE8x8"

function NS.ApplyFlat(frame, bg, border)
  if not frame.SetBackdrop then Mixin(frame, BackdropTemplateMixin) end
  frame:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
  local b = bg or NS.Style.bg
  local e = border or NS.Style.border
  frame:SetBackdropColor(b[1], b[2], b[3], b[4] or 1)
  frame:SetBackdropBorderColor(e[1], e[2], e[3], e[4] or 1)
end

function NS.MakeText(parent, size, color, bold)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  NS.SetFont(fs, size, bold)
  local c = color or INK.text
  fs:SetTextColor(c[1], c[2], c[3])
  fs:SetJustifyH("LEFT")
  return fs
end

-- 선택형 평면 버튼
function NS.MakeButton(parent, width, height, label, onClick)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width, height)
  NS.ApplyFlat(b, NS.Style.btn, NS.Style.btnEdge)
  b.text = NS.MakeText(b, 12)
  b.text:SetPoint("CENTER")
  b.text:SetJustifyH("CENTER")
  b.text:SetText(label or "")
  b.selected, b.enabledState = false, true

  function b:Repaint()
    local c
    if not self.enabledState then c = NS.Style.disabled
    elseif self.selected then c = NS.Style.selected
    elseif self.hover then c = NS.Style.btnHover
    else c = NS.Style.btn end
    self:SetBackdropColor(c[1], c[2], c[3], c[4] or 1)
    local e = (self.hover and self.enabledState) and NS.Accent() or NS.Style.btnEdge
    self:SetBackdropBorderColor(e[1], e[2], e[3], 1)
    if self.enabledState then self.text:SetTextColor(INK.text[1], INK.text[2], INK.text[3])
    else self.text:SetTextColor(INK.off[1] * 0.75, INK.off[2] * 0.75, INK.off[3] * 0.75) end
  end
  function b:SetSelected(v) self.selected = v and true or false; self:Repaint() end
  function b:SetEnabledState(v) self.enabledState = v and true or false; self:Repaint() end
  function b:SetLabel(t) self.text:SetText(t) end

  b:SetScript("OnEnter", function(self)
    self.hover = true; self:Repaint()
    if self.tooltip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self.tooltip, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(self)
    self.hover = false; self:Repaint()
    GameTooltip:Hide()
  end)
  b:SetScript("OnClick", function(self, ...)
    if self.enabledState and onClick then NS.Safe(onClick, self, ...) end
  end)
  b:Repaint()
  return b
end

function NS.ClassColorText(classFile, text)
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile or ""]
  if c and c.colorStr then return "|c" .. c.colorStr .. text .. "|r" end
  if c then return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, text) end
  return text
end
