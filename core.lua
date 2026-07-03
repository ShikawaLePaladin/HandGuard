-- HandGuard core.lua - init, events, roster, slash commands

local HG = HandGuard

HG.playerName = nil
HG.isPaladin = false
HG.db = nil
HG.inGroup = false
HG.paladins = {}   -- name -> { addon, version, estimated, reagent, cd = { BOP/BOF/DI = readyAt } }

-- key binding labels
BINDING_HEADER_HANDGUARD = "HandGuard"
BINDING_NAME_HANDGUARD_BOP = "Request Blessing of Protection"
BINDING_NAME_HANDGUARD_BOF = "Request Blessing of Freedom"
BINDING_NAME_HANDGUARD_DI = "Request Divine Intervention"

-- ------------------------------------------------------------------ spells

HG.SPELLS = {
  BOP = { name = "Blessing of Protection", ids = { 1022, 5599, 10278 },
          names = { "Blessing of Protection", "Hand of Protection", "Bénédiction de protection" },
          cdFallback = 300, icon = "Interface\\Icons\\Spell_Holy_SealOfProtection",
          label = "BoP", color = { 1, 0.82, 0.2 } },
  BOF = { name = "Blessing of Freedom", ids = { 1044 },
          names = { "Blessing of Freedom", "Hand of Freedom", "Bénédiction de liberté" },
          cdFallback = 25, icon = "Interface\\Icons\\Spell_Holy_SealOfValor",
          label = "BoF", color = { 0.3, 0.65, 1 } },
  DI  = { name = "Divine Intervention", ids = { 19752 },
          names = { "Divine Intervention", "Intervention divine" },
          cdFallback = 3600, icon = "Interface\\Icons\\Spell_Nature_TimeStop",
          label = "DI", color = { 1, 0.25, 0.25 }, reagent = "Symbol of Divinity" },
}
HG.SPELL_ORDER = { "BOP", "BOF", "DI" }
HG.FORBEARANCE_ID = 25771

HG.SPELL_BY_ID = {}
for key, def in pairs(HG.SPELLS) do
  for i = 1, table.getn(def.ids) do
    HG.SPELL_BY_ID[def.ids[i]] = key
  end
end

-- ------------------------------------------------------------------ saved vars

local DEFAULTS = {
  locked = true, scale = 1.0, sounds = true, hideSolo = true,
  auto = false, rank1bop = false, whisperTarget = true, announceRaid = false,
  showBOP = true, showBOF = true, showDI = true,
  priority = "",
  debug = false,
}

local function InitDB()
  if not HandGuardDB then HandGuardDB = {} end
  for k, v in pairs(DEFAULTS) do
    if HandGuardDB[k] == nil then HandGuardDB[k] = v end
  end
  HG.db = HandGuardDB
end

local function DetectCapabilities()
  HG.has.superwow = (SUPERWOW_VERSION ~= nil) or (type(SpellInfo) == "function")
  HG.has.unitxp = (type(UnitXP) == "function")
  HG.has.nampower = (type(QueueSpellByName) == "function") or (type(GetNampowerVersion) == "function")
  -- self-test the UnitXP subcommands: some builds do not support them all,
  -- and a nil answer must not be mistaken for "out of sight"
  HG.has.distance = false
  HG.has.sight = false
  if HG.has.unitxp then
    local ok, d = pcall(UnitXP, "distanceBetween", "player", "player")
    if ok and type(d) == "number" then HG.has.distance = true end
    local ok2, s = pcall(UnitXP, "inSight", "player", "player")
    if ok2 and s ~= nil then HG.has.sight = true end
  end
end

-- ask the client (SuperWoW SpellInfo) for the real spell names by ID:
-- OctoWow renames some spells (e.g. "Hand of Protection")
local function EnrichSpellNames()
  if type(SpellInfo) ~= "function" then return end
  for id, key in pairs(HG.SPELL_BY_ID) do
    local ok, realName = pcall(SpellInfo, id)
    if ok and type(realName) == "string" and realName ~= "" then
      local names = HG.SPELLS[key].names
      local known = false
      for i = 1, table.getn(names) do
        if names[i] == realName then known = true end
      end
      if not known then table.insert(names, realName) end
    end
  end
end

-- ------------------------------------------------------------------ events

HG.eventFrame = CreateFrame("Frame", "HandGuardEventFrame")
local ef = HG.eventFrame
ef:RegisterEvent("VARIABLES_LOADED")
ef:RegisterEvent("PLAYER_ENTERING_WORLD")
ef:RegisterEvent("CHAT_MSG_ADDON")
ef:RegisterEvent("RAID_ROSTER_UPDATE")
ef:RegisterEvent("PARTY_MEMBERS_CHANGED")
ef:RegisterEvent("SPELLS_CHANGED")
ef:RegisterEvent("BAG_UPDATE")

local loaded = false
local function OnLoadOnce()
  if loaded then return end
  loaded = true
  InitDB()
  DetectCapabilities()
  EnrichSpellNames()
  HG.playerName = UnitName("player")
  local _, cls = UnitClass("player")
  HG.isPaladin = (cls == "PALADIN")
  if HG.has.superwow then
    ef:RegisterEvent("UNIT_CASTEVENT")
  else
    -- pure 1.12 fallback: parse combat log buff messages
    ef:RegisterEvent("CHAT_MSG_SPELL_SELF_BUFF")
    ef:RegisterEvent("CHAT_MSG_SPELL_PARTY_BUFF")
    ef:RegisterEvent("CHAT_MSG_SPELL_FRIENDLYPLAYER_BUFF")
    ef:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_SELF_BUFFS")
    ef:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_PARTY_BUFFS")
    ef:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_BUFFS")
  end
  -- one broken module must not silently kill the others
  local function SafeInit(name, fn)
    local ok, err = pcall(fn)
    if not ok then
      HG.Print("|cffff5555Init error in " .. name .. ": " .. tostring(err) .. "|r")
    end
  end
  SafeInit("spellbook", HG.CD_ScanSpellbook)
  SafeInit("reagents", HG.CD_ScanReagent)
  SafeInit("bar", HG.UI_Init)
  SafeInit("alert", HG.Alert_Init)
  SafeInit("options", HG.Options_Init)
  local caps = ""
  if HG.has.superwow then caps = caps .. " SuperWoW" end
  if HG.has.unitxp then caps = caps .. " UnitXP" end
  if HG.has.nampower then caps = caps .. " Nampower" end
  if caps == "" then caps = " none (pure 1.12 mode)" end
  HG.Print("v" .. HG.VERSION .. " loaded. Extensions:" .. caps .. ". Type /hg for options.")
end

function HG.OnEvent(ev, a1, a2, a3, a4)
  if ev == "VARIABLES_LOADED" then
    OnLoadOnce()
  elseif ev == "PLAYER_ENTERING_WORLD" then
    OnLoadOnce()
    HG.After(4, function() HG.Sync_Hello() end)
    HG.Roster_Update()
  elseif ev == "CHAT_MSG_ADDON" then
    HG.Sync_OnAddonMessage(a1, a2, a3, a4)
  elseif ev == "RAID_ROSTER_UPDATE" or ev == "PARTY_MEMBERS_CHANGED" then
    HG.Roster_Update()
  elseif ev == "SPELLS_CHANGED" then
    HG.CD_ScanSpellbook()
  elseif ev == "BAG_UPDATE" then
    HG.CD_ReagentDirty()
  elseif ev == "UNIT_CASTEVENT" then
    HG.CD_OnCastEvent(a1, a2, a3, a4)
  else
    -- one of the CHAT_MSG_SPELL_* fallback events
    HG.CD_OnCombatLog(a1)
  end
end

ef:SetScript("OnEvent", function()
  HG.OnEvent(event, arg1, arg2, arg3, arg4)
end)

-- 0.5s ticker driving CD updates, request timeouts and UI refresh
local ticker = CreateFrame("Frame")
local acc = 0
ticker:SetScript("OnUpdate", function()
  acc = acc + arg1
  if acc < 0.5 then return end
  acc = 0
  if not loaded then return end
  HG.CD_Tick()
  HG.Sync_Tick()
  HG.UI_Refresh()
end)

-- ------------------------------------------------------------------ roster

function HG.Roster_Update()
  if not loaded then return end
  local present = {}
  local n = GetNumRaidMembers()
  if n > 0 then
    for i = 1, n do
      local name, _, _, _, _, fileName = GetRaidRosterInfo(i)
      if name and fileName == "PALADIN" and name ~= HG.playerName then
        present[name] = true
        if not HG.paladins[name] then
          HG.paladins[name] = { addon = false, cd = {} }
        end
      end
    end
  elseif GetNumPartyMembers() > 0 then
    for i = 1, GetNumPartyMembers() do
      local unit = "party" .. i
      local name = UnitName(unit)
      local _, cls = UnitClass(unit)
      if name and cls == "PALADIN" then
        present[name] = true
        if not HG.paladins[name] then
          HG.paladins[name] = { addon = false, cd = {} }
        end
      end
    end
  end
  for name in pairs(HG.paladins) do
    if not present[name] then HG.paladins[name] = nil end
  end
  local nowInGroup = (GetNumRaidMembers() > 0) or (GetNumPartyMembers() > 0)
  if nowInGroup and not HG.inGroup then
    HG.After(2, function() HG.Sync_Hello() end)
  end
  HG.inGroup = nowInGroup
  HG.UI_Refresh()
end

-- ------------------------------------------------------------------ status

function HG.PrintStatus()
  local function yn(b)
    if b then return "|cff33ff33yes|r" end
    return "|cffff5555no|r"
  end
  HG.Print("v" .. HG.VERSION .. " - SuperWoW: " .. yn(HG.has.superwow)
    .. "  UnitXP: " .. yn(HG.has.unitxp) .. "  Nampower: " .. yn(HG.has.nampower))
  local role = "requester"
  if HG.isPaladin then
    role = "paladin (provider)"
    if HG.db.auto then role = role .. ", auto-cast ON" end
  end
  HG.Print("Role: " .. role)
  local grp = "|cffff5555none (solo - sync disabled)|r"
  if GetNumRaidMembers() > 0 then
    grp = "raid (" .. GetNumRaidMembers() .. " members)"
  elseif GetNumPartyMembers() > 0 then
    grp = "party (" .. (GetNumPartyMembers() + 1) .. " members)"
  end
  HG.Print("Group: " .. grp)
  local rng = "rough (CheckInteractDistance)"
  if HG.has.distance then rng = "exact (UnitXP)" end
  local los = "|cff777777off|r"
  if HG.has.sight then los = "on" end
  HG.Print("Range check: " .. rng .. "  -  LoS check: " .. los)
  if HG.isPaladin then
    local own = "Your spells:"
    for i = 1, 3 do
      local key = HG.SPELL_ORDER[i]
      local rem = HG.CD_GetOwn(key)
      local state
      if rem == nil then
        state = "|cff777777not learned|r"
      elseif rem > 0 then
        state = "|cffff9933" .. HG.FmtTime(rem) .. "|r"
      else
        state = "|cff33ff33ready|r"
      end
      own = own .. "  " .. HG.SPELLS[key].label .. ": " .. state
    end
    HG.Print(own .. "  (Symbols of Divinity: " .. HG.reagentCount .. ")")
  end
  local count = 0
  local now = GetTime()
  for name, p in pairs(HG.paladins) do
    count = count + 1
    local line = HG.ColorName(name) .. " -"
    if p.addon then
      for i = 1, 3 do
        local key = HG.SPELL_ORDER[i]
        local state = "?"
        if p.cd[key] == nil then
          state = "n/a"
        elseif p.cd[key] > now then
          state = HG.FmtTime(p.cd[key] - now)
        else
          state = "|cff33ff33ready|r"
        end
        line = line .. " " .. HG.SPELLS[key].label .. ": " .. state
      end
      if p.reagent then line = line .. " (reagents: " .. p.reagent .. ")" end
    else
      line = line .. " no addon"
    end
    HG.Print(line)
  end
  if count == 0 then HG.Print("No other paladin in your group.") end
end

-- ------------------------------------------------------------------ slash

function HG.SlashHandler(msg)
  msg = string.lower(msg or "")
  if msg == "lock" then
    HG.db.locked = true
    HG.UI_ApplyLock()
    HG.Print("Frames locked.")
  elseif msg == "unlock" then
    HG.db.locked = false
    HG.UI_ApplyLock()
    HG.Print("Frames unlocked - drag them, then /hg lock.")
  elseif msg == "auto" then
    HG.db.auto = not HG.db.auto
    if HG.db.auto then
      HG.Print("Auto-cast |cff33ff33enabled|r (BoP/BoF only, never DI).")
    else
      HG.Print("Auto-cast |cffff5555disabled|r.")
    end
  elseif msg == "bop" or msg == "bof" or msg == "di" then
    HG.RequestSpell(string.upper(msg))
  elseif msg == "test" then
    HG.Alert_Test()
  elseif msg == "status" then
    HG.PrintStatus()
  elseif msg == "spells" then
    HG.Print("Spellbook entries that look like blessings:")
    local i = 1
    local shown = 0
    while i < 500 do
      local name, rank = GetSpellName(i, "spell")
      if not name then break end
      if string.find(name, "rotect", 1, true) or string.find(name, "reedom", 1, true)
        or string.find(name, "ntervention", 1, true) or string.find(name, "Hand", 1, true)
        or string.find(name, "lessing", 1, true) or string.find(name, "diction", 1, true)
        or string.find(name, "ibert", 1, true) then
        HG.Print("  " .. i .. ": '" .. name .. "' (" .. (rank or "no rank") .. ")")
        shown = shown + 1
      end
      i = i + 1
    end
    if shown == 0 then HG.Print("  none found") end
    for k = 1, 3 do
      local key = HG.SPELL_ORDER[k]
      local b = HG.book[key]
      if b then
        HG.Print(HG.SPELLS[key].label .. " matched: '" .. b.name .. "' at index " .. b.index)
      else
        HG.Print(HG.SPELLS[key].label .. ": |cffff5555no match in spellbook|r")
      end
    end
  elseif msg == "debug" then
    HG.db.debug = not HG.db.debug
    if HG.db.debug then
      HG.Print("Debug |cff33ff33ON|r - all HGRD messages will be printed.")
    else
      HG.Print("Debug |cffff5555OFF|r.")
    end
  elseif msg == "reset" then
    HG.db.posBar = nil
    HG.db.posAlert = nil
    HG.UI_ResetPositions()
    HG.Print("Frame positions reset.")
  elseif msg == "help" then
    HG.Print("Commands: /hg (options) | lock | unlock | auto | bop | bof | di | test | status | spells | debug | reset")
  else
    HG.Options_Toggle()
  end
end

SLASH_HANDGUARD1 = "/hg"
SLASH_HANDGUARD2 = "/handguard"
SlashCmdList["HANDGUARD"] = function(msg) HG.SlashHandler(msg) end
