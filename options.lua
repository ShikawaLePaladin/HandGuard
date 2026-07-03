-- HandGuard options.lua - tabbed options panel (/hg)

local HG = HandGuard

local panel
local tabs = {}
local pages = {}
local checkCount = 0

-- ------------------------------------------------------------------ widget helpers

local function MakeCheck(parent, label, tip, x, y, get, set)
  checkCount = checkCount + 1
  local cb = CreateFrame("CheckButton", "HandGuardOptCheck" .. checkCount, parent, "UICheckButtonTemplate")
  cb:SetWidth(24)
  cb:SetHeight(24)
  cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  getglobal(cb:GetName() .. "Text"):SetText(label)
  cb.kind = "check"
  cb.get = get
  cb.set = set
  cb.tip = tip
  cb:SetScript("OnClick", function()
    this.set(this:GetChecked() == 1)
  end)
  cb:SetScript("OnEnter", function()
    if this.tip then
      GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
      GameTooltip:AddLine(this.tip, 1, 1, 1, 1)
      GameTooltip:Show()
    end
  end)
  cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
  table.insert(parent.widgets, cb)
  return cb
end

local function MakeSlider(parent, name, label, x, y, minV, maxV, step, get, set)
  local s = CreateFrame("Slider", name, parent, "OptionsSliderTemplate")
  s:SetWidth(180)
  s:SetHeight(16)
  s:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  s:SetMinMaxValues(minV, maxV)
  s:SetValueStep(step)
  getglobal(name .. "Text"):SetText(label)
  getglobal(name .. "Low"):SetText(minV)
  getglobal(name .. "High"):SetText(maxV)
  s.kind = "slider"
  s.get = get
  s.set = set
  s:SetScript("OnValueChanged", function()
    this.set(this:GetValue())
  end)
  table.insert(parent.widgets, s)
  return s
end

local function MakeButton(parent, name, label, x, y, w, onclick)
  local b = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
  b:SetWidth(w)
  b:SetHeight(22)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  b:SetText(label)
  b:SetScript("OnClick", onclick)
  return b
end

local function MakeNote(parent, text, x, y, width)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  fs:SetWidth(width)
  fs:SetJustifyH("LEFT")
  fs:SetText(text)
  fs:SetTextColor(0.65, 0.65, 0.65)
  return fs
end

-- ------------------------------------------------------------------ tabs

local function ShowPage(idx)
  for j = 1, 3 do
    if j == idx then
      pages[j]:Show()
      tabs[j]:SetBackdropBorderColor(1, 0.85, 0.3, 1)
      tabs[j].label:SetTextColor(1, 0.85, 0.3)
    else
      pages[j]:Hide()
      tabs[j]:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.8)
      tabs[j].label:SetTextColor(0.75, 0.75, 0.75)
    end
  end
end

local function MakeTab(idx, label)
  local t = CreateFrame("Button", "HandGuardOptTab" .. idx, panel)
  t:SetWidth(110)
  t:SetHeight(24)
  t:SetPoint("TOPLEFT", panel, "TOPLEFT", 15 + (idx - 1) * 116, -52)
  t:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  t:SetBackdropColor(0.1, 0.1, 0.13, 0.9)
  t.label = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t.label:SetPoint("CENTER", t, "CENTER", 0, 0)
  t.label:SetText(label)
  t.idx = idx
  t:SetScript("OnClick", function() ShowPage(this.idx) end)
  tabs[idx] = t
  return t
end

local function MakePage(idx)
  local p = CreateFrame("Frame", nil, panel)
  p:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -82)
  p:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 12)
  p.widgets = {}
  p:Hide()
  pages[idx] = p
  return p
end

-- ------------------------------------------------------------------ build

function HG.Options_Init()
  panel = CreateFrame("Frame", "HandGuardOptions", UIParent)
  panel:SetWidth(430)
  panel:SetHeight(400)
  panel:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  panel:SetFrameStrata("DIALOG")
  panel:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
  })
  panel:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
  panel:SetBackdropBorderColor(0.8, 0.7, 0.3, 0.95)
  panel:SetMovable(true)
  panel:EnableMouse(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", function() panel:StartMoving() end)
  panel:SetScript("OnDragStop", function() panel:StopMovingOrSizing() end)

  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOP", panel, "TOP", 0, -14)
  title:SetText("HandGuard |cff33ff88v" .. HG.VERSION .. "|r")

  local caps = ""
  local function chip(on, txt)
    if on then return "|cff33ff33" .. txt .. "|r  " end
    return "|cff777777" .. txt .. "|r  "
  end
  caps = chip(HG.has.superwow, "SuperWoW") .. chip(HG.has.unitxp, "UnitXP SP3") .. chip(HG.has.nampower, "Nampower")
  local capLine = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  capLine:SetPoint("TOP", panel, "TOP", 0, -34)
  capLine:SetText(caps)

  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -4)

  MakeTab(1, "General")
  MakeTab(2, "Paladin")
  MakeTab(3, "Requests")

  -- ---------------------------------------------------------------- general
  local pg = MakePage(1)
  MakeCheck(pg, "Lock frames", "Uncheck to move the bar and the alert frame.", 10, -10,
    function() return HG.db.locked end,
    function(v) HG.db.locked = v HG.UI_ApplyLock() end)
  MakeCheck(pg, "Hide bar when not in a group", nil, 10, -40,
    function() return HG.db.hideSolo end,
    function(v) HG.db.hideSolo = v HG.UI_Refresh() end)
  MakeCheck(pg, "Enable sounds", nil, 10, -70,
    function() return HG.db.sounds end,
    function(v) HG.db.sounds = v end)
  MakeSlider(pg, "HandGuardOptScale", "Frame scale", 14, -125, 0.6, 1.5, 0.05,
    function() return HG.db.scale end,
    function(v) HG.db.scale = v HG.UI_ApplyScale() end)
  MakeNote(pg, "Tip: /hg unlock to move frames, /hg lock when done.\nCommands: /hg help", 12, -170, 380)

  -- ---------------------------------------------------------------- paladin
  pg = MakePage(2)
  MakeCheck(pg, "Auto-cast incoming BoP/BoF requests", "The client only allows casting during real input (anti-bot),\nso auto mode arms your NEXT action bar press to cast it.\nThe glowing button still works too. Never used for DI.", 10, -10,
    function() return HG.db.auto end,
    function(v) HG.db.auto = v end)
  MakeCheck(pg, "Use Rank 1 Blessing of Protection (6s)", "Shorter immunity - enough for an aggro drop or a spell.", 10, -40,
    function() return HG.db.rank1bop end,
    function(v) HG.db.rank1bop = v end)
  MakeCheck(pg, "Whisper the protected player", "Sends 'Blessing of Protection on you!' after each cast.", 10, -70,
    function() return HG.db.whisperTarget end,
    function(v) HG.db.whisperTarget = v end)
  MakeCheck(pg, "Announce casts in party/raid chat", nil, 10, -100,
    function() return HG.db.announceRaid end,
    function(v) HG.db.announceRaid = v end)
  MakeButton(pg, "HandGuardOptTest", "Test alert", 12, -140, 110, function() HG.Alert_Test() end)
  if not HG.isPaladin then
    MakeNote(pg, "You are not a paladin: these options only apply on paladin characters.", 12, -180, 380)
  else
    MakeNote(pg, "Requests are denied automatically when you are dead, on cooldown,\nout of range, or the target has Forbearance.", 12, -180, 380)
  end

  -- ---------------------------------------------------------------- requests
  pg = MakePage(3)
  MakeCheck(pg, "Show Blessing of Protection icon", nil, 10, -10,
    function() return HG.db.showBOP end,
    function(v) HG.db.showBOP = v HG.UI_Refresh() end)
  MakeCheck(pg, "Show Blessing of Freedom icon", nil, 10, -40,
    function() return HG.db.showBOF end,
    function(v) HG.db.showBOF = v HG.UI_Refresh() end)
  MakeCheck(pg, "Show Divine Intervention icon", nil, 10, -70,
    function() return HG.db.showDI end,
    function(v) HG.db.showDI = v HG.UI_Refresh() end)

  local prioLabel = pg:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  prioLabel:SetPoint("TOPLEFT", pg, "TOPLEFT", 12, -110)
  prioLabel:SetText("Preferred paladins (comma-separated, first = tried first):")

  local eb = CreateFrame("EditBox", "HandGuardOptPrio", pg)
  eb:SetWidth(360)
  eb:SetHeight(22)
  eb:SetPoint("TOPLEFT", pg, "TOPLEFT", 12, -130)
  eb:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  eb:SetBackdropColor(0, 0, 0, 0.6)
  eb:SetFontObject(ChatFontNormal)
  eb:SetTextInsets(6, 6, 2, 2)
  eb:SetAutoFocus(false)
  eb:SetScript("OnEnterPressed", function() this:ClearFocus() end)
  eb:SetScript("OnEscapePressed", function() this:ClearFocus() end)
  eb:SetScript("OnTextChanged", function()
    HG.db.priority = this:GetText() or ""
  end)
  eb.kind = "edit"
  eb.get = function() return HG.db.priority end
  table.insert(pg.widgets, eb)

  MakeNote(pg, "Example: Palaone, Palatwo\nOther paladins are still used if the preferred ones are unavailable.\nOtherwise the closest available paladin is picked.", 12, -160, 380)

  panel:Hide()
  ShowPage(1)
end

-- ------------------------------------------------------------------ toggle

local function RefreshWidgets()
  for i = 1, 3 do
    local page = pages[i]
    for j = 1, table.getn(page.widgets) do
      local w = page.widgets[j]
      if w.kind == "check" then
        if w.get() then w:SetChecked(1) else w:SetChecked(nil) end
      elseif w.kind == "slider" then
        w:SetValue(w.get())
      elseif w.kind == "edit" then
        w:SetText(w.get() or "")
      end
    end
  end
end

function HG.Options_Toggle()
  if not panel then return end
  if panel:IsShown() then
    panel:Hide()
  else
    RefreshWidgets()
    panel:Show()
  end
end
