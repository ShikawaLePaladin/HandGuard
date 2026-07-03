-- HandGuard utils.lua - shared helpers (Lua 5.0 / WoW 1.12)

HandGuard = HandGuard or {}
local HG = HandGuard

HG.VERSION = "1.0"
HG.PREFIX = "HGRD"
HG.has = { superwow = false, unitxp = false, nampower = false }

-- ------------------------------------------------------------------ output

function HG.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffffd100HandGuard:|r " .. tostring(msg))
end

function HG.Error(msg)
  UIErrorsFrame:AddMessage("HandGuard: " .. tostring(msg), 1, 0.25, 0.25, 1, 3)
end

-- SendChatMessage-safe text: strip color codes and raw pipes (disconnect risk)
function HG.ChatSafe(text)
  text = tostring(text or "")
  text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
  text = string.gsub(text, "|r", "")
  text = string.gsub(text, "|", "/")
  return text
end

function HG.Sound(name)
  if HG.db and HG.db.sounds then
    pcall(PlaySound, name)
  end
end

-- ------------------------------------------------------------------ strings

function HG.Split(str, sep)
  local out = {}
  for token in string.gfind(str or "", "([^" .. sep .. "]+)") do
    table.insert(out, token)
  end
  return out
end

function HG.FmtTime(s)
  s = math.floor(s or 0)
  if s >= 3600 then
    return string.format("%dh%02d", math.floor(s / 3600), math.floor(math.mod(s, 3600) / 60))
  elseif s >= 60 then
    return string.format("%d:%02d", math.floor(s / 60), math.mod(s, 60))
  end
  return s .. "s"
end

-- ------------------------------------------------------------------ timers

HG.timers = {}
local timerFrame = CreateFrame("Frame")
timerFrame:SetScript("OnUpdate", function()
  local now = GetTime()
  local i = table.getn(HG.timers)
  while i > 0 do
    local tm = HG.timers[i]
    if tm and tm.at <= now then
      table.remove(HG.timers, i)
      tm.fn()
    end
    i = i - 1
  end
end)

function HG.After(delay, fn)
  table.insert(HG.timers, { at = GetTime() + delay, fn = fn })
end

-- ------------------------------------------------------------------ units

function HG.UnitIdByName(name)
  if not name then return nil end
  if UnitName("player") == name then return "player" end
  if GetNumRaidMembers() > 0 then
    for i = 1, GetNumRaidMembers() do
      if UnitName("raid" .. i) == name then return "raid" .. i end
    end
  else
    for i = 1, GetNumPartyMembers() do
      if UnitName("party" .. i) == name then return "party" .. i end
    end
  end
  return nil
end

-- SuperWoW: UnitExists returns the GUID as second value
function HG.GuidOf(unit)
  if not HG.has.superwow then return nil end
  local ok, exists, guid = pcall(UnitExists, unit)
  if ok and exists and guid then return guid end
  return nil
end

function HG.NameOfGuid(guid)
  if not guid then return nil end
  local ok, name = pcall(UnitName, guid)
  if ok then return name end
  return nil
end

-- exact distance via UnitXP SP3 (only if the subcommand passed the load-time
-- self-test), rough fallback via CheckInteractDistance
function HG.Distance(unit)
  if HG.has.distance then
    local ok, d = pcall(UnitXP, "distanceBetween", "player", unit)
    if ok and type(d) == "number" then return d end
  end
  if CheckInteractDistance(unit, 4) then return 25 end
  return nil
end

function HG.InSight(unit)
  if HG.has.sight then
    local ok, s = pcall(UnitXP, "inSight", "player", unit)
    if ok then
      if s and s ~= 0 then return true end
      return false
    end
  end
  return true
end

-- ------------------------------------------------------------------ classes

function HG.ClassOf(name)
  if GetNumRaidMembers() > 0 then
    for i = 1, GetNumRaidMembers() do
      local n, _, _, _, _, fileName = GetRaidRosterInfo(i)
      if n == name then return fileName end
    end
  end
  local unit = HG.UnitIdByName(name)
  if unit then
    local _, c = UnitClass(unit)
    return c
  end
  return nil
end

function HG.ClassColor(name)
  local c = HG.ClassOf(name)
  local col = c and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c]
  if col then return col.r, col.g, col.b end
  return 1, 1, 1
end

function HG.ColorName(name)
  local r, g, b = HG.ClassColor(name)
  return string.format("|cff%02x%02x%02x%s|r",
    math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), name)
end

-- ------------------------------------------------------------------ frames

function HG.SavePosition(frame)
  local point, _, rel, x, y = frame:GetPoint()
  return { point = point, rel = rel, x = x, y = y }
end

function HG.RestorePosition(frame, pos, defPoint, defX, defY)
  frame:ClearAllPoints()
  if pos and pos.point then
    frame:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
  else
    frame:SetPoint(defPoint, UIParent, defPoint, defX, defY)
  end
end
