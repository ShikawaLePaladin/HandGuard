-- HandGuard ui_paladin.lua - incoming request alert, glow button, auto-cast, cast pipeline

local HG = HandGuard

local alert
local queue = {}
local current   -- { key, requester, expires, test }
local lastOwnCast = nil

-- ------------------------------------------------------------------ validation

function HG.Paladin_CheckDeny(key, requester)
  if HG.awaitCast then return "busy" end
  if not HG.book[key] then return "unknown" end
  local rem = HG.CD_GetOwn(key)
  if rem and rem > 0 then return "cd" end
  if UnitIsDeadOrGhost("player") then return "dead" end
  if key == "DI" and HG.reagentCount < 1 then return "reagent" end
  local unit = HG.UnitIdByName(requester)
  if unit then
    if UnitIsDeadOrGhost(unit) then return "tdead" end
    if key == "BOP" and HG.HasForbearance(unit) then return "forbearance" end
    local d = HG.Distance(unit)
    if d and d > 32 then return "range" end
    if not HG.InSight(unit) then return "los" end
  end
  return nil
end

-- ------------------------------------------------------------------ incoming request

function HG.Paladin_OnRequest(key, requester)
  -- recover from a stuck state (marked busy but the alert is not on screen)
  if current and alert and not alert:IsShown() then
    current = nil
  end
  local reason = HG.Paladin_CheckDeny(key, requester)
  if reason then
    if HG.db.debug then
      HG.Print("|cff888888Denying " .. key .. " from " .. requester .. ": " .. reason .. "|r")
    end
    HG.Sync_Send("DENY:" .. key .. ":" .. requester .. ":" .. reason)
    return
  end
  -- note: the client only accepts casts during real input (anti-bot), so
  -- "auto" mode arms the next action press instead of casting from here
  if current then
    table.insert(queue, { key = key, requester = requester })
    return
  end
  HG.Alert_Show(key, requester)
end

-- called from every hooked input path. Other addons also call these functions
-- programmatically (invalid context, cast silently ignored), so the arm is
-- NOT consumed here: it stays active and retries on every input until the
-- cast is actually confirmed by a cast event (see Paladin_OnOwnCast).
function HG.Paladin_AutoFire()
  local arm = HG.autoArm
  if not arm then return end
  local now = GetTime()
  if now > arm.expires then
    HG.autoArm = nil
    return
  end
  if arm.lastTry and now - arm.lastTry < 0.3 then return end
  arm.lastTry = now
  local b = HG.book[arm.key]
  local castName = (b and b.name) or HG.SPELLS[arm.key].name
  if arm.key == "BOP" and HG.db.rank1bop and b then
    castName = castName .. "(Rank 1)"
  end
  local unit = HG.UnitIdByName(arm.requester)
  local guid = unit and HG.GuidOf(unit)
  if HG.db.debug then
    HG.Print("|cff888888[auto-try] '" .. castName .. "' on " .. arm.requester .. "|r")
  end
  HG.awaitCast = { key = arm.key, target = arm.requester, expires = now + 3 }
  if HG.has.superwow and guid then
    CastSpellByName(castName, guid)
  elseif unit then
    TargetUnit(unit)
    CastSpellByName(castName)
    TargetLastTarget()
  end
end

-- ------------------------------------------------------------------ casting

-- cast cascade: some cast paths are silently ignored outside a real mouse
-- click on this client, so each attempt is verified (did our cooldown start?)
-- and the next method is tried if not.
--   1. SuperWoW guid cast (keeps current target, works from OnClick)
--   2. target / cast by name / retarget (classic vanilla)
--   3. spellbook index + targeting cursor (CastSpell + SpellTargetUnit)
function HG.Paladin_Cast(key, requester)
  local def = HG.SPELLS[key]
  local b = HG.book[key]
  -- cast by the name actually found in the spellbook (OctoWow renames spells)
  local castName = (b and b.name) or def.name
  if key == "BOP" and HG.db.rank1bop and b then
    castName = castName .. "(Rank 1)"
  end
  HG.Paladin_TryCast(key, requester, castName, 1)
end

function HG.Paladin_TryCast(key, requester, castName, attempt)
  HG.awaitCast = { key = key, target = requester, expires = GetTime() + 3 }
  local unit = HG.UnitIdByName(requester)
  local guid = unit and HG.GuidOf(unit)
  local used = attempt
  if attempt == 1 and not (HG.has.superwow and guid) then used = 2 end
  if HG.db.debug then
    HG.Print("|cff888888Cast attempt " .. used .. ": '" .. castName .. "' on " .. requester .. "|r")
  end
  if used == 1 then
    CastSpellByName(castName, guid)
  elseif used == 2 then
    if unit then
      TargetUnit(unit)
    else
      TargetByName(requester)
    end
    CastSpellByName(castName)
    TargetLastTarget()
  else
    local b = HG.book[key]
    local idx = b and b.index
    if key == "BOP" and HG.db.rank1bop and b then idx = b.rank1 end
    if idx then
      CastSpell(idx, "spell")
      if SpellIsTargeting() then
        if unit then
          SpellTargetUnit(unit)
        else
          SpellStopTargeting()
        end
      end
      if SpellIsTargeting() then
        SpellStopTargeting()
      end
    end
  end
  HG.After(0.6, function() HG.Paladin_VerifyCast(key, requester, castName, used) end)
end

function HG.Paladin_VerifyCast(key, requester, castName, attempt)
  local ac = HG.awaitCast
  if not ac or ac.key ~= key then return end   -- already confirmed by a cast event
  local rem = HG.CD_GetOwn(key)
  if rem and rem > 2 then
    -- our cooldown started: the cast went through even without a cast event
    HG.Paladin_OnOwnCast(key, requester)
    return
  end
  if attempt >= 3 then
    HG.awaitCast = nil
    if HG.db.debug then
      HG.Print("|cffff5555All cast methods failed for " .. key .. " on " .. requester .. "|r")
    end
    HG.Sync_Send("DENY:" .. key .. ":" .. requester .. ":castfail")
    return
  end
  HG.Paladin_TryCast(key, requester, castName, attempt + 1)
end

-- fires on every own cast of a tracked spell (requested or manual)
function HG.Paladin_OnOwnCast(key, targetName)
  local now = GetTime()
  if lastOwnCast and lastOwnCast.key == key and now - lastOwnCast.t < 2 then return end
  lastOwnCast = { key = key, t = now }
  -- the cast is confirmed: disarm the auto-retry and close the matching alert
  if HG.autoArm and HG.autoArm.key == key then
    HG.autoArm = nil
  end
  HG.Alert_OnCastConfirmed(key, targetName)
  local def = HG.SPELLS[key]
  if HG.db.debug then
    HG.Print("|cff888888[owncast] " .. key .. " on " .. tostring(targetName) .. " - broadcasting CASTED|r")
  end
  HG.Sync_Send("CASTED:" .. key .. ":" .. (targetName or "?"))
  HG.After(0.3, function() HG.Sync_BroadcastCD(true) end)
  if targetName then
    if key == "BOP" then
      HG.forbearance[targetName] = now + 60
    end
    if HG.db.whisperTarget and targetName ~= HG.playerName then
      SendChatMessage(HG.ChatSafe(def.name .. " on you!"), "WHISPER", nil, targetName)
    end
    if HG.db.announceRaid and HG.inGroup then
      local ch = "PARTY"
      if GetNumRaidMembers() > 0 then ch = "RAID" end
      SendChatMessage(HG.ChatSafe(def.name .. " on " .. targetName .. "!"), ch)
    end
  end
  HG.awaitCast = nil
end

-- ------------------------------------------------------------------ alert frame

function HG.Alert_Init()
  alert = CreateFrame("Frame", "HandGuardAlert", UIParent)
  alert:SetWidth(300)
  alert:SetHeight(110)
  alert:SetFrameStrata("DIALOG")
  alert:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
  })
  alert:SetBackdropColor(0.04, 0.04, 0.07, 0.92)
  alert:SetBackdropBorderColor(0.8, 0.7, 0.3, 0.95)
  alert:SetMovable(true)
  alert:EnableMouse(true)
  alert:RegisterForDrag("LeftButton")
  alert:SetScript("OnDragStart", function()
    if not HG.db.locked then alert:StartMoving() end
  end)
  alert:SetScript("OnDragStop", function()
    alert:StopMovingOrSizing()
    HG.db.posAlert = HG.SavePosition(alert)
  end)

  alert.icon = alert:CreateTexture(nil, "ARTWORK")
  alert.icon:SetWidth(36)
  alert.icon:SetHeight(36)
  alert.icon:SetPoint("TOPLEFT", alert, "TOPLEFT", 14, -14)
  alert.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

  alert.title = alert:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  alert.title:SetPoint("TOPLEFT", alert, "TOPLEFT", 60, -16)

  alert.byline = alert:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  alert.byline:SetPoint("TOPLEFT", alert, "TOPLEFT", 60, -38)
  alert.byline:SetText("requested by")
  alert.byline:SetTextColor(0.7, 0.7, 0.7)

  alert.name = alert:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  alert.name:SetPoint("LEFT", alert.byline, "RIGHT", 5, 0)

  alert.warn = alert:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  alert.warn:SetPoint("TOP", alert, "TOP", 0, -58)
  alert.warn:SetTextColor(1, 0.25, 0.25)

  alert.cast = CreateFrame("Button", "HandGuardAlertCast", alert, "UIPanelButtonTemplate")
  alert.cast:SetWidth(150)
  alert.cast:SetHeight(26)
  alert.cast:SetPoint("BOTTOMLEFT", alert, "BOTTOMLEFT", 14, 16)
  alert.cast:SetScript("OnClick", function()
    local cur = current
    if not cur then return end
    current = nil
    HG.autoArm = nil
    alert:Hide()
    if not cur.test then
      HG.Paladin_Cast(cur.key, cur.requester)
    end
    HG.Alert_Next()
  end)

  alert.deny = CreateFrame("Button", "HandGuardAlertDeny", alert, "UIPanelButtonTemplate")
  alert.deny:SetWidth(70)
  alert.deny:SetHeight(22)
  alert.deny:SetPoint("BOTTOMRIGHT", alert, "BOTTOMRIGHT", -14, 18)
  alert.deny:SetText("Deny")
  alert.deny:SetScript("OnClick", function() HG.Alert_Resolve("manual") end)

  alert.bar = CreateFrame("StatusBar", nil, alert)
  alert.bar:SetPoint("BOTTOMLEFT", alert, "BOTTOMLEFT", 5, 6)
  alert.bar:SetPoint("BOTTOMRIGHT", alert, "BOTTOMRIGHT", -5, 6)
  alert.bar:SetHeight(5)
  alert.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")

  alert:SetScript("OnUpdate", function()
    if not current then return end
    local remaining = current.expires - GetTime()
    if remaining <= 0 then
      HG.Alert_Resolve("timeout")
      return
    end
    alert.bar:SetValue(remaining)
    alert.cast:SetAlpha(0.55 + 0.45 * math.abs(math.sin(GetTime() * 4)))
  end)

  HG.RestorePosition(alert, HG.db.posAlert, "CENTER", 0, 220)
  alert:Hide()
  HG.UI_ApplyScale()
  HG.Alert_ApplyLock()

  -- the client only allows casting during real input: hook everything that
  -- runs in hardware context so an armed auto-request fires on the paladin's
  -- next input - action bar press, /cast macro, unit frame click, world click
  if HG.isPaladin and not HG.useActionHooked then
    HG.useActionHooked = true
    local origUseAction = UseAction
    UseAction = function(slot, checkCursor, onSelf)
      HG.Paladin_AutoFire()
      origUseAction(slot, checkCursor, onSelf)
    end
    local origCSBN = CastSpellByName
    CastSpellByName = function(a, b)
      HG.Paladin_AutoFire()
      origCSBN(a, b)
    end
    local origCastSpell = CastSpell
    CastSpell = function(a, b)
      HG.Paladin_AutoFire()
      origCastSpell(a, b)
    end
    local origTargetUnit = TargetUnit
    TargetUnit = function(u)
      HG.Paladin_AutoFire()
      origTargetUnit(u)
    end
    -- any click in the 3D world (including camera turns)
    local wfPrev = WorldFrame:GetScript("OnMouseDown")
    WorldFrame:SetScript("OnMouseDown", function()
      HG.Paladin_AutoFire()
      if wfPrev then wfPrev() end
    end)
  end
end

-- fire the pending request: from the alert button or from the UseAction hook
function HG.Alert_FireCurrent(key, requester)
  if current and current.key == key and current.requester == requester then
    current = nil
    alert:Hide()
    HG.Paladin_Cast(key, requester)
    HG.Alert_Next()
  else
    HG.Paladin_Cast(key, requester)
  end
end

-- a confirmed own cast closes the matching alert (auto mode casts while
-- the alert is still on screen)
function HG.Alert_OnCastConfirmed(key, targetName)
  if current and current.key == key and not current.test then
    if not targetName or current.requester == targetName then
      current = nil
      alert:Hide()
      HG.Alert_Next()
    end
  end
end

function HG.Alert_Show(key, requester, testMode, duration)
  duration = duration or 8
  current = { key = key, requester = requester, expires = GetTime() + duration, test = testMode }
  local def = HG.SPELLS[key]
  alert.icon:SetTexture(def.icon)
  alert.title:SetText(def.name)
  alert.title:SetTextColor(def.color[1], def.color[2], def.color[3])
  local r, g, b = HG.ClassColor(requester)
  alert.name:SetText(requester)
  alert.name:SetTextColor(r, g, b)
  HG.autoArm = nil
  if key == "DI" then
    alert.warn:SetTextColor(1, 0.25, 0.25)
    alert.warn:SetText("THIS WILL SACRIFICE YOU!")
  elseif HG.db.auto and not testMode then
    -- arm the paladin's next action bar press to fire the cast
    HG.autoArm = { key = key, requester = requester, expires = GetTime() + duration }
    alert.warn:SetTextColor(0.3, 1, 0.5)
    alert.warn:SetText("AUTO - your next action press casts it")
  else
    alert.warn:SetText("")
  end
  alert.cast:SetText("CAST " .. def.label)
  alert.bar:SetMinMaxValues(0, duration)
  alert.bar:SetValue(duration)
  alert.bar:SetStatusBarColor(def.color[1], def.color[2], def.color[3])
  -- ACK only once the alert is really about to be on screen
  if not testMode then
    HG.Sync_Send("ACK:" .. key .. ":" .. requester)
  end
  alert:Show()
  HG.Sound("RaidWarning")
end

function HG.Alert_Next()
  local nxt = table.remove(queue, 1)
  while nxt do
    local deny = HG.Paladin_CheckDeny(nxt.key, nxt.requester)
    if deny then
      HG.Sync_Send("DENY:" .. nxt.key .. ":" .. nxt.requester .. ":" .. deny)
      nxt = table.remove(queue, 1)
    else
      HG.Alert_Show(nxt.key, nxt.requester)
      return
    end
  end
end

function HG.Alert_Resolve(reason)
  local cur = current
  current = nil
  HG.autoArm = nil
  alert:Hide()
  if cur and not cur.test and reason then
    HG.Sync_Send("DENY:" .. cur.key .. ":" .. cur.requester .. ":" .. reason)
  end
  HG.Alert_Next()
end

function HG.Alert_Test()
  if not alert then return end
  HG.Alert_Show("BOP", HG.playerName, true)
  HG.Print("Test alert shown (no message sent).")
end

function HG.Alert_ApplyLock()
  if not alert then return end
  if HG.db.locked then
    alert:SetBackdropBorderColor(0.8, 0.7, 0.3, 0.95)
    if current and current.test then
      current = nil
      alert:Hide()
    end
  else
    alert:SetBackdropBorderColor(0.2, 1, 0.2, 1)
    if not current then
      HG.Alert_Show("BOP", HG.playerName, true, 600)
    end
  end
end

function HG.Alert_ResetPosition()
  if alert then
    HG.RestorePosition(alert, nil, "CENTER", 0, 220)
  end
end
