-- HandGuard cdtracker.lua - own cooldowns, reagents, remote cast detection, Forbearance

local HG = HandGuard

HG.book = {}          -- key -> { index = spellbook index of max rank, rank1 = index of rank 1 }
HG.reagentCount = 0
HG.forbearance = {}   -- name -> expiry (GetTime based)
HG.awaitCast = nil    -- { key, target, expires } set while a requested cast is in flight

local reagentDirty = false
local BOOKTYPE = "spell"

-- ------------------------------------------------------------------ spellbook

function HG.CD_ScanSpellbook()
  HG.book = {}
  local i = 1
  while i < 500 do
    local name = GetSpellName(i, BOOKTYPE)
    if not name then break end
    for key, def in pairs(HG.SPELLS) do
      for j = 1, table.getn(def.names) do
        if name == def.names[j] then
          if not HG.book[key] then
            HG.book[key] = { index = i, rank1 = i, name = name }
          else
            HG.book[key].index = i   -- last occurrence = highest rank
            HG.book[key].name = name
          end
        end
      end
    end
    i = i + 1
  end
end

-- remaining cooldown in seconds for one of our own spells; nil = spell not known
function HG.CD_GetOwn(key)
  local b = HG.book[key]
  if not b then return nil end
  local start, duration = GetSpellCooldown(b.index, BOOKTYPE)
  if start and start > 0 and duration and duration > 1.6 then
    local rem = start + duration - GetTime()
    if rem > 0 then return rem end
  end
  return 0
end

-- ------------------------------------------------------------------ reagents

function HG.CD_ReagentDirty()
  reagentDirty = true
end

function HG.CD_ScanReagent()
  reagentDirty = false
  if not HG.isPaladin then return end
  local total = 0
  for bag = 0, 4 do
    local slots = GetContainerNumSlots(bag) or 0
    for slot = 1, slots do
      local link = GetContainerItemLink(bag, slot)
      if link and string.find(link, "Symbol of Divinity", 1, true) then
        local _, count = GetContainerItemInfo(bag, slot)
        total = total + (count or 1)
      end
    end
  end
  HG.reagentCount = total
end

-- ------------------------------------------------------------------ forbearance

function HG.HasForbearance(nameOrUnit)
  local unit = HG.UnitIdByName(nameOrUnit) or nameOrUnit
  if unit and UnitExists(unit) then
    for i = 1, 16 do
      local tex, _, _, id = UnitDebuff(unit, i)
      if not tex then break end
      if id == HG.FORBEARANCE_ID then return true end
      if type(tex) == "string" and string.find(tex, "RemoveCurse", 1, true) then return true end
    end
  end
  local name = UnitName(unit or "none")
  if not name and type(nameOrUnit) == "string" then name = nameOrUnit end
  local exp = name and HG.forbearance[name]
  if exp and exp > GetTime() then return true end
  return false
end

-- ------------------------------------------------------------------ remote casts

local function RecordRemoteCast(casterName, targetName, key)
  local def = HG.SPELLS[key]
  if key == "BOP" and targetName then
    HG.forbearance[targetName] = GetTime() + 60
  end
  if casterName and casterName ~= HG.playerName then
    local p = HG.paladins[casterName]
    if p and not p.addon then
      -- paladin without the addon: estimated cooldown (talents unknown)
      p.cd[key] = GetTime() + def.cdFallback
      p.estimated = true
    end
  end
  if targetName == HG.playerName then
    HG.Req_OnCastedOnMe(key, casterName)
  end
end

-- SuperWoW path: exact caster/target/spell for everything in render range
local notOurs = {}   -- spell ids already checked and rejected

function HG.CD_OnCastEvent(casterGuid, targetGuid, evType, spellId)
  if evType ~= "CAST" then return end
  local key = HG.SPELL_BY_ID[spellId]
  if not key then
    if notOurs[spellId] then return end
    -- OctoWow may use custom spell ids: resolve by name once and remember
    if type(SpellInfo) == "function" then
      local ok, n = pcall(SpellInfo, spellId)
      if ok and n then
        for k, def in pairs(HG.SPELLS) do
          for j = 1, table.getn(def.names) do
            if n == def.names[j] then key = k end
          end
        end
      end
    end
    if key then
      HG.SPELL_BY_ID[spellId] = key
      if HG.db and HG.db.debug then
        HG.Print("|cff888888[map] spell id " .. tostring(spellId) .. " -> " .. key .. "|r")
      end
    else
      notOurs[spellId] = true
      return
    end
  end
  local casterName = HG.NameOfGuid(casterGuid)
  local targetName = HG.NameOfGuid(targetGuid)
  if HG.db and HG.db.debug and casterName == HG.playerName then
    HG.Print("|cff888888[cast] " .. key .. " id=" .. tostring(spellId) .. " target=" .. tostring(targetName) .. "|r")
  end
  if casterName == HG.playerName then
    HG.Paladin_OnOwnCast(key, targetName)
  end
  RecordRemoteCast(casterName, targetName, key)
end

-- pure 1.12 path: parse combat log buff messages
function HG.CD_OnCombatLog(msg)
  if not msg then return end
  for key, def in pairs(HG.SPELLS) do
    for j = 1, table.getn(def.names) do
      local nm = def.names[j]
      local _, _, target = string.find(msg, "^You cast " .. nm .. " on (.+)%.$")
      if target then
        HG.Paladin_OnOwnCast(key, target)
        RecordRemoteCast(HG.playerName, target, key)
        return
      end
      local _, _, caster, tgt = string.find(msg, "^(.+) casts " .. nm .. " on (.+)%.$")
      if caster then
        if tgt == "you" then tgt = HG.playerName end
        RecordRemoteCast(caster, tgt, key)
        return
      end
      if string.find(msg, "^You gain " .. nm .. "%.$") then
        RecordRemoteCast(nil, HG.playerName, key)
        return
      end
      local _, _, gt = string.find(msg, "^(.+) gains " .. nm .. "%.$")
      if gt then
        RecordRemoteCast(nil, gt, key)
        return
      end
    end
  end
end

-- ------------------------------------------------------------------ tick

function HG.CD_Tick()
  if reagentDirty then HG.CD_ScanReagent() end
  local now = GetTime()
  for name, exp in pairs(HG.forbearance) do
    if exp <= now then HG.forbearance[name] = nil end
  end
  if HG.awaitCast and HG.awaitCast.expires < now then
    HG.awaitCast = nil
  end
end
