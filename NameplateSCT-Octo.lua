-- NameplateSCT-Octo v2.7
-- Original addon: Nameplate Scrolling Combat Text by mpstark and Justwait
--   https://www.curseforge.com/wow/addons/nameplate-scrolling-combat-text
-- WotLK 3.3.5a version: NameplateSCT_WoTLK by bkader (MIT license)
-- First coder of this 1.12 version: Meta AI (meta.ai); rewritten and extended with Claude (AI).
-- See README.md and LICENSE.
-- Floating combat numbers over enemy nameplates for OctoWoW / Turtle WoW (1.12.1)
-- Standalone: no Ace, no Libs, no Locales. Written in Lua 5.0 style (no # operator, no string.match).
-- Needs: ClassicAPI (combat log event), SuperWoW (nameplate GUIDs via frame:GetName(1)).

------------------------------------------------------------
-- SETTINGS
------------------------------------------------------------
local defaults = {
  fontSize=20, offTargetSize=15, offTargetAlpha=0.5, alpha=1,
  critScale=1.5, smallHitsScale=0.66, smallHits=true,
  showHeals=true, showOverkill=false, showDots=true, showMisses=true, showPet=false, showIcon=true,
  personal=false, hideBlizzard=true, showAuras=true, showMana=true,
  personalScroll=true, area="left", inSize=20, noteSize=16,
  truncate=true, truncateLetter=true, commaSeparate=true,
  animSpeed=1, riseDist=75, minimapAngle=45, debug=false,
}
-- DB is a placeholder until VARIABLES_LOADED swaps in the real saved table.
local DB = {}
for k,v in pairs(defaults) do DB[k]=v end

local FONT = "Fonts\\FRIZQT__.TTF"
local function Msg(t) DEFAULT_CHAT_FRAME:AddMessage("|cffffff00NSCT:|r "..tostring(t)) end
local function Dbg(t) if DB.debug then DEFAULT_CHAT_FRAME:AddMessage("|cff888888NSCT DBG:|r "..tostring(t)) end end

------------------------------------------------------------
-- ERROR CATCHER
-- Records every Lua error in the game (all addons), tagged with the addon it came from.
-- Our own code is also wrapped so one failing part cannot break the others.
-- /nsct errors        = list them     /nsct errors clear = empty the list
------------------------------------------------------------
local ADDON = "NameplateSCT-Octo"
local errs = {}
local errKeys = {}
local prevErrHandler = nil
local function LogErr(addon, msg)
  msg = tostring(msg or "?")
  local key = addon.."|"..msg
  local e = errs[key]
  if e then
    e.count = e.count + 1; e.last = GetTime()
  else
    if table.getn(errKeys) >= 60 then
      local old = table.remove(errKeys, 1)
      errs[old] = nil
    end
    e = { addon=addon, msg=msg, count=1, last=GetTime() }
    errs[key] = e
    table.insert(errKeys, key)
    if addon == ADDON then Msg("error caught - type /nsct errors to read it") end
  end
end
local function CaptureError(msg)
  local text = tostring(msg)
  local _, _, a = string.find(text, "AddOns[\\/]([^\\/]+)[\\/]")
  LogErr(a or "unknown/Blizzard", text)
  if prevErrHandler then return prevErrHandler(msg) end
end
local function InstallErrorHandler()
  if not (geterrorhandler and seterrorhandler) then return end
  local cur = geterrorhandler()
  if cur ~= CaptureError then prevErrHandler = cur; seterrorhandler(CaptureError) end
end
InstallErrorHandler()
local function Safe(part, fn)
  return function()
    local ok, err = pcall(fn)
    if not ok then LogErr(ADDON, part..": "..tostring(err)) end
  end
end

-- Colors (colorblind friendly: cyan = my damage, orange = totem damage)
local COL = {
  own="00FFFF", totem="FF8000", pet="CC8400", heal="4DFF4D",
  miss="FFFFFF", overkill="FF2020", taken="FFFF40",
  buff="FFD100", debuff="CC66FF", fade="AAAAAA", mana="4DA6FF",
}
-- combat log miss types -> text shown
local MISS_TEXT = { MISS="Miss", PARRY="Parry", DODGE="Dodge", BLOCK="Block", RESIST="Resist",
  IMMUNE="Immune", EVADE="Evade", DEFLECT="Deflect", ABSORB="Absorb", REFLECT="Reflect" }
local function MissText(t)
  if t == nil then return "Miss" end
  local u = string.upper(tostring(t))
  if MISS_TEXT[u] then return MISS_TEXT[u] end
  return string.upper(string.sub(u, 1, 1))..string.lower(string.sub(u, 2))
end
local function HexToRGB(hex)
  return tonumber(string.sub(hex,1,2),16)/255, tonumber(string.sub(hex,3,4),16)/255, tonumber(string.sub(hex,5,6),16)/255
end

------------------------------------------------------------
-- NUMBER FORMAT
------------------------------------------------------------
local function commaSep(n)
  local s = tostring(math.floor(n))
  local out = ""
  while string.len(s) > 3 do
    out = ","..string.sub(s, -3)..out
    s = string.sub(s, 1, string.len(s)-3)
  end
  return s..out
end
local function Format(n)
  n = n or 0
  if DB.truncate then
    if n >= 1000000 then return string.format("%.1fM", n/1000000)
    elseif n >= 10000 then local t = string.format("%.0f", n/1000); if DB.truncateLetter then t=t.."k" end; return t
    elseif n >= 1000 then local t = string.format("%.1f", n/1000); if DB.truncateLetter then t=t.."k" end; return t end
  end
  if DB.commaSeparate then return commaSep(n) end
  return tostring(math.floor(n))
end

------------------------------------------------------------
-- ICONS (static table, 1.12 has no GetSpellInfo)
------------------------------------------------------------
-- Last-resort icons by (part of) the spell name. More specific names must come first.
local ICONS = {
  {"searing", "Interface\\Icons\\Spell_Fire_SearingTotem"},
  {"magma", "Interface\\Icons\\Spell_Fire_SelfDestruct"},
  {"fire nova", "Interface\\Icons\\Spell_Fire_SealOfFire"},
  {"healing stream", "Interface\\Icons\\INV_Spear_04"},
  {"mana spring", "Interface\\Icons\\Spell_Nature_ManaRegenTotem"},
  {"windfury totem", "Interface\\Icons\\Spell_Nature_Windfury"},
  {"windfury", "Interface\\Icons\\Spell_Nature_Cyclone"},
  {"flametongue totem", "Interface\\Icons\\Spell_Nature_GuardianWard"},
  {"flametongue", "Interface\\Icons\\Spell_Fire_FlameTounge"},
  {"rockbiter", "Interface\\Icons\\Spell_Nature_RockBiter"},
  {"frostbrand", "Interface\\Icons\\Spell_Frost_FrostBrand"},
  {"stormstrike", "Interface\\Icons\\Spell_Holy_SealOfMight"},
  {"flame shock", "Interface\\Icons\\Spell_Fire_FlameShock"},
  {"frost shock", "Interface\\Icons\\Spell_Frost_FrostShock"},
  {"earth shock", "Interface\\Icons\\Spell_Nature_EarthShock"},
  {"chain lightning", "Interface\\Icons\\Spell_Nature_ChainLightning"},
  {"lightning bolt", "Interface\\Icons\\Spell_Nature_Lightning"},
  {"lightning shield", "Interface\\Icons\\Spell_Nature_LightningShield"},
  {"water shield", "Interface\\Icons\\Spell_Nature_ManaRegenTotem"},
  {"ghost wolf", "Interface\\Icons\\Spell_Nature_SpiritWolf"},
  {"chain heal", "Interface\\Icons\\Spell_Nature_HealingWaveGreater"},
  {"lesser healing wave", "Interface\\Icons\\Spell_Nature_HealingWaveLesser"},
  {"healing wave", "Interface\\Icons\\Spell_Nature_MagicImmunity"},
  {"first aid", "Interface\\Icons\\Spell_Holy_SealOfProtection"},
  -- common caster / enemy spells (icons for damage taken from mobs and players)
  {"frostbolt", "Interface\\Icons\\Spell_Frost_FrostBolt02"},
  {"frost nova", "Interface\\Icons\\Spell_Frost_FrostNova"},
  {"cone of cold", "Interface\\Icons\\Spell_Frost_Glacier"},
  {"blizzard", "Interface\\Icons\\Spell_Frost_IceStorm"},
  {"fireball", "Interface\\Icons\\Spell_Fire_FlameBolt"},
  {"fire blast", "Interface\\Icons\\Spell_Fire_Fireball"},
  {"pyroblast", "Interface\\Icons\\Spell_Fire_Fireball02"},
  {"immolate", "Interface\\Icons\\Spell_Fire_Immolation"},
  {"arcane missiles", "Interface\\Icons\\Spell_Nature_StarFall"},
  {"arcane explosion", "Interface\\Icons\\Spell_Nature_WispSplode"},
  {"arcane shot", "Interface\\Icons\\Ability_ImpalingBolt"},
  {"shadow bolt", "Interface\\Icons\\Spell_Shadow_ShadowBolt"},
  {"shadow word: pain", "Interface\\Icons\\Spell_Shadow_ShadowWordPain"},
  {"corruption", "Interface\\Icons\\Spell_Shadow_AbominationExplosion"},
  {"curse of agony", "Interface\\Icons\\Spell_Shadow_CurseOfSargeras"},
  {"drain life", "Interface\\Icons\\Spell_Shadow_LifeDrain02"},
  {"death coil", "Interface\\Icons\\Spell_Shadow_DeathCoil"},
  {"mind blast", "Interface\\Icons\\Spell_Shadow_UnholyFrenzy"},
  {"holy fire", "Interface\\Icons\\Spell_Holy_SearingLight"},
  {"smite", "Interface\\Icons\\Spell_Holy_HolySmite"},
  {"arcane", "Interface\\Icons\\Spell_Nature_WispSplode"},
  {"totem", "Interface\\Icons\\Spell_Nature_StoneClawTotem"},
}
local MELEE_FALLBACK = "Interface\\Icons\\Ability_MeleeDamage"
-- Icons come from (1) SuperWoW SpellInfo(spellId) if available, (2) your own spellbook
-- (works for any class), (3) the small built-in list above.
local bookIcons = {}
local function ScanSpellbook()
  if not (GetSpellName and GetSpellTexture) then return end
  local found = {}
  local books = { "spell", "pet" }
  for b=1, 2 do
    local i = 1
    while i < 500 do
      local n = GetSpellName(i, books[b])
      if not n or n == "" then break end
      local t = GetSpellTexture(i, books[b])
      if t then found[string.lower(n)] = t end
      i = i + 1
    end
  end
  bookIcons = found
end
-- a texture is only usable if it exists and is not the "?" placeholder
local function GoodTex(t)
  if not t or t == "" then return nil end
  if string.find(string.lower(tostring(t)), "inv_misc_questionmark", 1, true) then return nil end
  return t
end

-- Icons of everything on your action bars (slots 1-120), keyed by lowercase name.
-- Covers weapon imbues, procs, items and custom server spells that the spellbook does not list.
local actionIcons = {}
local actionDirty = true
local lastActionScan = 0
local scanTip = nil
local function ScanActionBar()
  lastActionScan = GetTime(); actionDirty = false
  if not (GetActionTexture and HasAction) then return end
  if not scanTip then scanTip = CreateFrame("GameTooltip", "NSCTScanTip", UIParent, "GameTooltipTemplate") end
  local tipText = getglobal("NSCTScanTipTextLeft1")
  local found = {}
  for slot=1, 120 do
    local tex = GoodTex(GetActionTexture(slot))
    if tex and HasAction(slot) then
      local name = nil
      if scanTip and tipText then
        scanTip:SetOwner(UIParent, "ANCHOR_NONE")
        scanTip:ClearLines()
        scanTip:SetAction(slot)
        name = tipText:GetText()
      end
      if (not name or name == "") and GetActionText then name = GetActionText(slot) end
      if name and name ~= "" then
        local l = string.lower(name)
        if not found[l] then found[l] = tex end
      end
    end
  end
  actionIcons = found
end

-- Icons of the items in your bags (potions, bandages ...), keyed by lowercase item name.
local itemIcons = {}
local bagDirty = true
local lastBagScan = 0
local function ScanBags()
  lastBagScan = GetTime(); bagDirty = false
  if not (GetContainerNumSlots and GetContainerItemLink and GetContainerItemInfo) then return end
  local found = {}
  for bag=0, 4 do
    local n = GetContainerNumSlots(bag)
    if n then
      for slot=1, n do
        local link = GetContainerItemLink(bag, slot)
        if link then
          local _, _, nm = string.find(link, "%[(.-)%]")
          local tex = GoodTex(GetContainerItemInfo(bag, slot))
          if nm and tex then found[string.lower(nm)] = tex end
        end
      end
    end
  end
  itemIcons = found
end

-- Auto attacks show the weapon you are holding: main hand (slot 16) for melee, ranged/wand (slot 18) for Shoot etc.
local RANGED_NAMES = { ["shoot"]=true, ["auto shot"]=true, ["throw"]=true }
local function WeaponIcon(l)
  if not GetInventoryItemTexture then return nil end
  if RANGED_NAMES[l] then return GoodTex(GetInventoryItemTexture("player", 18)) end
  if l == "attack" then return GoodTex(GetInventoryItemTexture("player", 16)) or MELEE_FALLBACK end
  return nil
end

-- name lookup order: spellbook -> action bars -> built-in list
local function LookupName(key)
  if not key then return nil end
  local l = string.lower(key)
  local base = string.gsub(l, "%s+[ivx]+$", "")   -- "searing totem iv" -> "searing totem"
  if bookIcons[l] then return bookIcons[l] end
  if bookIcons[base] then return bookIcons[base] end
  if actionIcons[l] then return actionIcons[l] end
  if actionIcons[base] then return actionIcons[base] end
  if itemIcons[l] then return itemIcons[l] end
  for i=1, table.getn(ICONS) do
    if string.find(l, ICONS[i][1], 1, true) then return ICONS[i][2] end
  end
  return nil
end

local function IconFor(a, b, id, kind)
  local isTotem = (kind == "totem")
  if not isTotem then
    -- melee / ranged auto attacks: the equipped weapon
    local w = nil
    if a then w = WeaponIcon(string.lower(a)) end
    if not w and b then w = WeaponIcon(string.lower(b)) end
    if w then return w end
  end
  local t
  if isTotem then
    -- totems: the totem's own name FIRST, never the "Attack" weapon icon
    t = LookupName(b)
    if not t then t = LookupName(a) end
    if t then return t end
  end
  if id and SpellInfo then
    local ok, n, r, tex = pcall(SpellInfo, id)
    if ok then
      tex = GoodTex(tex)           -- "?" textures are rejected and we keep looking
      if tex then return tex end
    end
  end
  if not isTotem then
    t = LookupName(a)
    if not t then t = LookupName(b) end
  end
  return t
end

------------------------------------------------------------
-- NAMEPLATE TRACKING
-- P[frame]  = info about each nameplate frame (name, health bar, guid, recent health drop)
-- byName    = name -> list of plate frames
-- byGUID    = guid -> plate frame (only when SuperWoW gives plate GUIDs)
------------------------------------------------------------
local P = {}
local byName, byGUID = {}, {}
local lastDestGUID = nil
local plateCount, plateGuidCount = 0, 0

local function NormGUID(g)
  if g == nil or g == "" or g == 0 or g == "0" or g == "0x0000000000000000" then return nil end
  return string.lower(tostring(g))
end

local function ScanPlates()
  local now = GetTime()
  byName, byGUID = {}, {}
  plateCount, plateGuidCount = 0, 0
  local ch = { WorldFrame:GetChildren() }
  for i=1, table.getn(ch) do
    local c = ch[i]
    if c and not c:GetName() then
      local info = P[c]
      if not info then
        info = {}
        P[c] = info
        local regs = { c:GetRegions() }
        for j=1, table.getn(regs) do
          local r = regs[j]
          if r and r.GetObjectType and r:GetObjectType() == "FontString" then info.fs = r break end
        end
        if not info.fs then info.skip = true end
        local b = c:GetChildren()
        if b and b.GetObjectType and b:GetObjectType() == "StatusBar" then info.bar = b end
      end
      if not info.skip then
        local vis = c:IsVisible()
        if vis then info.lastSeen = now end
        if vis or (info.lastSeen and now - info.lastSeen < 0.6) then
          local nm = info.fs:GetText()
          if (not nm or nm == "") and not vis then nm = info.name end
          if nm and nm ~= "" then
            -- health-drop tracking (used to tell same-name mobs apart)
            if vis and info.bar then
              local val = info.bar:GetValue()
              local _, mx = info.bar:GetMinMaxValues()
              if mx and mx > 0 and val then
                local frac = val / mx
                if info.wasVis and info.name == nm and info.prev then
                  local d = info.prev - frac
                  if d > 0.0005 then
                    info.pend = (info.pend or 0) + d
                    info.pendAbs = (info.pendAbs or 0) + ((info.prevVal or val) - val)
                    info.absMode = (mx > 100)      -- bar holds real hit points (not a 0-100 percentage)
                    info.pt = now
                  end
                end
                info.prev = frac; info.prevVal = val
              end
            else
              info.prev = nil
            end
            if info.pt and now - info.pt > 1 then info.pend = 0; info.pendAbs = 0 end
            info.name = nm
            info.wasVis = vis
            -- GUID from SuperWoW: nameplate:GetName(1) returns the unit GUID
            if vis then
              local ok, g = pcall(c.GetName, c, 1)
              info.guid = ok and NormGUID(g) or nil
            end
            plateCount = plateCount + 1
            if not byName[nm] then byName[nm] = {} end
            table.insert(byName[nm], c)
            if info.guid then byGUID[info.guid] = c; plateGuidCount = plateGuidCount + 1 end
          end
        else
          info.wasVis = false
          info.prev = nil
        end
      end
    end
  end
end

-- "Where does my own character's number go?" (no own nameplate in 1.12)
local selfAnchor = CreateFrame("Frame", nil, UIParent)
selfAnchor:SetWidth(1); selfAnchor:SetHeight(1)
selfAnchor:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
-- auras appear to the left of your character, mana gains to the right
local auraAnchor = CreateFrame("Frame", nil, UIParent)
auraAnchor:SetWidth(1); auraAnchor:SetHeight(1)
auraAnchor:SetPoint("CENTER", UIParent, "CENTER", -150, 40)
local manaAnchor = CreateFrame("Frame", nil, UIParent)
manaAnchor:SetWidth(1); manaAnchor:SetHeight(1)
manaAnchor:SetPoint("CENTER", UIParent, "CENTER", 150, 40)
-- SCROLL AREAS (MSBT style): "in" = damage taken + your heals, "note" = auras + mana.
-- Numbers scroll up in a column and wait for each other, so they never pile on top of each other
-- and never mix with the numbers over enemy nameplates.
local inAnchor = CreateFrame("Frame", nil, UIParent)
inAnchor:SetWidth(1); inAnchor:SetHeight(1)
local noteAnchor = CreateFrame("Frame", nil, UIParent)
noteAnchor:SetWidth(1); noteAnchor:SetHeight(1)
local scrollAreas = {
  ["in"]  = { anchor=inAnchor,  queue={}, last=nil },
  ["note"] = { anchor=noteAnchor, queue={}, last=nil },
}
local function PlaceAreas()
  local a = DB.area or "left"
  local ix, iy, nx, ny = -260, -40, 260, -40
  if a == "right" then ix, nx = 260, -260
  elseif a == "center" then ix, nx = 0, -260
  elseif a == "custom" and DB.areaX then ix = DB.areaX; iy = DB.areaY or -40; nx = -ix; ny = iy end
  inAnchor:ClearAllPoints();   inAnchor:SetPoint("CENTER", UIParent, "CENTER", ix, iy)
  noteAnchor:ClearAllPoints(); noteAnchor:SetPoint("CENTER", UIParent, "CENTER", nx, ny)
end
PlaceAreas()
local SCROLL_SPEED = 100

------------------------------------------------------------
-- NUMBER OBJECTS (pooled, WoW frames can never be freed)
------------------------------------------------------------
local pool = {}
local active = {}
local function GetItem()
  local it
  if table.getn(pool) > 0 then it = table.remove(pool) end
  if not it then
    local fr = CreateFrame("Frame", nil, UIParent)
    fr:SetFrameStrata("HIGH"); fr:SetWidth(1); fr:SetHeight(1)
    fr:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    it = { frame=fr, fs=fr:CreateFontString(nil, "OVERLAY"), icon=fr:CreateTexture(nil, "BACKGROUND") }
  end
  it.frame:Show()
  return it
end
local function Release(it)
  it.frame:Hide(); it.icon:Hide()
  table.insert(pool, it)
end

local function Spawn(plate, text, size, alpha, col, anim, iconTex, dur, startY)
  if size < 8 then size = 8 end
  local it = GetItem()
  it.fs:SetFont(FONT, size, "OUTLINE")
  it.fs:SetTextColor(HexToRGB(col))
  it.fs:SetAlpha(alpha)
  it.fs:SetText(text)
  startY = startY or 6
  it.fs:ClearAllPoints()
  it.fs:SetPoint("BOTTOM", plate, "TOP", 0, startY)
  if iconTex and DB.showIcon then
    it.icon:SetTexture(iconTex); it.icon:SetTexCoord(0.062,0.938,0.062,0.938)
    it.icon:SetWidth(size); it.icon:SetHeight(size)
    it.icon:ClearAllPoints(); it.icon:SetPoint("RIGHT", it.fs, "LEFT", -2, 0)
    it.icon:SetAlpha(alpha); it.icon:Show()
  else
    it.icon:Hide()
  end
  local dir = 1; if math.random(2) == 1 then dir = -1 end
  local ent = {
    it=it, t=0, plate=plate, anim=anim, alpha=alpha, startY=startY,
    dur=(dur or 1.0) * DB.animSpeed,
    arcX=dir*math.random(50,150), arcTop=math.random(10,50), arcBot=-math.random(10,50),
  }
  table.insert(active, ent)
  return ent
end

-- queue a line into a scroll area; ScrollPump (called every frame) releases it when there is room
local function ScrollAdd(key, text, size, alpha, col, icon)
  local ar = scrollAreas[key]
  if table.getn(ar.queue) >= 15 then table.remove(ar.queue, 1) end
  table.insert(ar.queue, { text=text, size=size, alpha=alpha, col=col, icon=icon })
end
local function ScrollPump()
  local keys = { "in", "note" }
  for k=1, 2 do
    local ar = scrollAreas[keys[k]]
    local nxt = ar.queue[1]
    if nxt then
      local last = ar.last
      if (not last) or last.dead or (last.t * SCROLL_SPEED >= nxt.size + 4) then
        table.remove(ar.queue, 1)
        ar.last = Spawn(ar.anchor, nxt.text, nxt.size, nxt.alpha, nxt.col, "scroll", nxt.icon, 2.0, 0)
      end
    end
  end
end

-- is this spell one of a totem's? (some servers report totem hits as coming from the shaman)
local function IsTotemSpell(n)
  if not n then return false end
  local l = string.lower(n)
  return string.find(l, "totem", 1, true) ~= nil or string.find(l, "searing bolt", 1, true) ~= nil
      or string.find(l, "fire nova", 1, true) ~= nil
end

-- Small-hit tracking
local numEv, lastTime, runAvg = 0, nil, 0

-- rec fields: name, amt, crit, kind (hit/dot/totem/pet/heal/taken/miss), spell, srcName, overkill, missType, self
local function ShowRec(plate, rec)
  local kind = rec.kind
  local isTarget = rec.self or (rec.name == UnitName("target") and plate:GetAlpha() > 0.995)
  local size, alpha = DB.fontSize, DB.alpha
  if not isTarget then size = DB.offTargetSize; alpha = DB.offTargetAlpha end
  -- lines that go to the personal scroll columns have their own sizes
  local selfScroll = rec.self and DB.personalScroll and (kind == "taken" or kind == "heal" or kind == "miss")
  if selfScroll then
    if kind == "heal" then size = DB.noteSize else size = DB.inSize end
    alpha = DB.alpha
  end
  local amount = rec.amt
  if kind == "hit" and DB.smallHits and amount then
    local now = GetTime()
    if not lastTime or (lastTime + 30 < now) then numEv = 0; runAvg = 0 end
    runAvg = ((runAvg*numEv) + amount) / (numEv+1); numEv = numEv + 1; lastTime = now
    if (not rec.crit and amount < 0.5*runAvg) or (rec.crit and amount/2 < 0.5*runAvg) then size = size * DB.smallHitsScale end
  end
  if rec.crit and kind ~= "miss" then size = size * DB.critScale end

  local col = COL.own
  if kind == "heal" then col = COL.heal
  elseif kind == "miss" then col = COL.miss
  elseif kind == "totem" then col = COL.totem
  elseif kind == "pet" then col = COL.pet
  elseif kind == "taken" then col = COL.taken end

  local anim = "fountain"
  if rec.crit or kind == "miss" then anim = "verticalUp" end
  local txt
  if kind == "miss" then txt = rec.missType or "Miss" else txt = Format(amount or 0) end
  if rec.self and kind == "heal" then txt = "+"..txt end
  local icon
  if rec.self and rec.spell and string.lower(rec.spell) == "attack" then
    icon = MELEE_FALLBACK          -- an enemy's melee swing on me: plain crossed axes, not MY weapon
  else
    icon = IconFor(rec.spell, rec.srcName, rec.spellId, kind)
  end
  if selfScroll then
    -- health you gain goes in the aura column; damage taken and misses in the incoming column
    if kind == "heal" then ScrollAdd("note", txt, size, alpha, col, icon)
    else ScrollAdd("in", txt, size, alpha, col, icon) end
    return
  end
  Spawn(plate, txt, size, alpha, col, anim, icon, 1.0, 6)

  -- Overkill: only on a killing blow (combat log overkill field > 0)
  if DB.showOverkill and rec.overkill and rec.overkill > 0 and kind ~= "heal" and kind ~= "miss" and kind ~= "taken" then
    Spawn(plate, "Overkill "..Format(rec.overkill), size*0.7, alpha, COL.overkill, "static", nil, 1.5, 4)
  end
end

------------------------------------------------------------
-- PICKING THE RIGHT PLATE
-- 1) GUID match (exact)   2) only one plate with that name
-- 3) twins: the plate whose health bar just dropped
-- 4) last resort for MY OWN hits only: the plate that is my target. Never for totems.
------------------------------------------------------------
local guidHits, guidMisses, guidMismatch = 0, 0, false
local function ResolvePlate(rec, final)
  if rec.guid then
    if byGUID[rec.guid] then guidHits = guidHits + 1; return byGUID[rec.guid] end
    -- STRICT: plates carry GUIDs (SuperWoW), so a GUID that has no plate means "that mob has no
    -- plate right now" - never guess by name, the number could jump to a twin.
    if plateGuidCount > 0 and not guidMismatch then
      guidMisses = guidMisses + 1
      -- safety valve: if GUIDs have NEVER matched, the two GUID formats differ - stop being strict
      if guidHits == 0 and guidMisses >= 5 then
        guidMismatch = true
        Msg("plate GUIDs never match combat log GUIDs - using name + health tracking instead. (/nsct guid to look)")
      end
      return nil, "none"
    end
  end
  local cands = byName[rec.name]
  if not cands then return nil, "none" end
  local n = table.getn(cands)
  if n == 1 then return cands[1] end
  -- twins: pick the plate whose health just dropped. With real hit points on the bar, the one whose
  -- drop is closest to this hit; with percentages, the one that dropped first (oldest unclaimed drop).
  local best, bs = nil, nil
  for i=1, n do
    local inf = P[cands[i]]
    if (inf.pend or 0) > 0.0005 then
      local score
      if rec.amt and inf.absMode and inf.pendAbs then score = math.abs(inf.pendAbs - rec.amt)
      else score = inf.pt or 0 end
      if not bs or score < bs then best = cands[i]; bs = score end
    end
  end
  if best then P[best].pend = 0; P[best].pendAbs = 0; return best end
  if final then
    if not rec.totem and rec.name == UnitName("target") then
      for i=1, n do if cands[i]:GetAlpha() > 0.995 then return cands[i] end end
    end
    return nil, "none"
  end
  return nil, "wait"
end

-- AURAS (gained / faded on you, any class, procs included) and MANA GAINS (totems, potions, etc.)
local enterTime = 0
local lastAura = {}
local curSpellId = nil
local function AuraEvent(gain, name, id, auraType)
  if not DB.showAuras or not name or name == "" then return end
  local now = GetTime()
  if now - enterTime < 5 then return end            -- ignore the burst of buffs when loading in
  local key = (gain and "+" or "-")..name
  if lastAura[key] and now - lastAura[key] < 2 then return end
  lastAura[key] = now
  local col = COL.fade
  if gain then
    if auraType == "DEBUFF" then col = COL.debuff else col = COL.buff end
  end
  local txt = (gain and "+ " or "- ")..name
  if DB.personalScroll then
    ScrollAdd("note", txt, DB.noteSize, DB.alpha, col, IconFor(name, nil, id))
  else
    Spawn(auraAnchor, txt, DB.noteSize, DB.alpha, col, "verticalUp", IconFor(name, nil, id), 1.5, 6)
  end
end
local function PowerEvent(amount, ptype, spell, id)
  if not DB.showMana or not amount or amount <= 0 then return end
  if ptype ~= nil and ptype ~= 0 and ptype ~= "0" then return end   -- mana only
  local now = GetTime()
  local key = "P"..amount
  if lastAura[key] and now - lastAura[key] < 0.3 then return end
  lastAura[key] = now
  if DB.personalScroll then
    ScrollAdd("note", "+"..Format(amount).." Mana", DB.noteSize, DB.alpha, COL.mana, IconFor(spell, nil, id))
  else
    Spawn(manaAnchor, "+"..Format(amount).." Mana", DB.noteSize, DB.alpha, COL.mana, "fountain", IconFor(spell, nil, id), 1.0, 6)
  end
end

local pending = {}
local healCredit, pendGain = {}, {}   -- heals already reported / health rises seen on my own bar
local seen = {}   -- dedupe between combat log and chat parsing
local guidScanned = {}   -- guid -> last time we rescanned plates because we had no plate for it

local function Dispatch(rec)
  rec.t = GetTime()
  if rec.spellId == nil then rec.spellId = curSpellId end
  if rec.crit == 0 or rec.crit == "0" then rec.crit = nil end   -- a crit flag of 0 means "not a crit" (0 is true in Lua)
  -- dedupe (same name+amount, or same miss, seen from the other source within 0.3s)
  local dkey = nil
  if rec.amt and rec.name then
    dkey = (rec.kind == "heal" and "H|" or (rec.kind == "taken" and "T|" or ""))..rec.name.."|"..rec.amt
  elseif rec.kind == "miss" then dkey = tostring(rec.name).."|miss|"..tostring(rec.missType) end
  if dkey then
    local s = seen[dkey]
    if s and s.src ~= rec.src and rec.t - s.t < 0.3 then return end
    seen[dkey] = { t=rec.t, src=rec.src }
  end
  if rec.self and rec.kind == "heal" and rec.src ~= "hp" and rec.amt then
    table.insert(healCredit, { t=rec.t, amt=rec.amt })   -- so the health-bar fallback does not show it twice
  end
  if rec.self then ShowRec(selfAnchor, rec); return end
  if not rec.name then return end
  -- a GUID we have no plate for yet: the plate may have just appeared, so look again right now
  if rec.guid and not byGUID[rec.guid] then
    local last = guidScanned[rec.guid]
    if not last or rec.t - last > 0.25 then
      guidScanned[rec.guid] = rec.t
      ScanPlates()
    end
  end
  local plate, state = ResolvePlate(rec, false)
  if not plate and not rec.guid and not byName[rec.name] then
    ScanPlates()
    plate, state = ResolvePlate(rec, false)
  end
  if plate then ShowRec(plate, rec)
  elseif state == "wait" then
    if table.getn(pending) < 30 then table.insert(pending, rec) end
  else
    Dbg("no plate for "..tostring(rec.name).." ("..tostring(rec.amt)..") - nothing shown")
  end
end

------------------------------------------------------------
-- MAIN UPDATE
------------------------------------------------------------
-- HEALTH GAINED, whatever the server prints: bandages, food, potions, procs and anything else that
-- raises my health bar. Every rise is compared with the heals the combat log / chat already reported;
-- only the part nobody explained is shown. Out of combat, tiny rises (normal regeneration) are ignored.
local function ReconcileHeals(now)
  for i=table.getn(healCredit), 1, -1 do
    if now - healCredit[i].t > 3 then table.remove(healCredit, i) end
  end
  local gi = 1
  while gi <= table.getn(pendGain) do
    local g = pendGain[gi]
    if now - g.t >= 0.5 then
      local explained = 0
      for i=1, table.getn(healCredit) do
        local c = healCredit[i]
        if not c.used and c.t >= g.t - 0.6 and c.t <= g.t + 0.5 then explained = explained + c.amt; c.used = true end
      end
      local resid = g.amt - explained
      local frac = 0.01
      if UnitAffectingCombat("player") then frac = 0.002 end
      if DB.showHeals and resid >= math.max(3, g.max * frac) then
        Dispatch({ src="hp", name=UnitName("player"), self=true, amt=resid, kind="heal" })
      end
      table.remove(pendGain, gi)
    else
      gi = gi + 1
    end
  end
end
local hpLast, hpMaxLast = nil, nil
local hpFrame = CreateFrame("Frame")
hpFrame:RegisterEvent("UNIT_HEALTH")
hpFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
hpFrame:RegisterEvent("PLAYER_DEAD")
hpFrame:SetScript("OnEvent", Safe("health", function()
  if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_DEAD" then hpLast = nil; return end
  if arg1 ~= "player" then return end
  if UnitIsDeadOrGhost("player") then hpLast = nil; return end
  local hp, mx = UnitHealth("player"), UnitHealthMax("player")
  if hpLast and hpMaxLast == mx and hp > hpLast and table.getn(pendGain) < 20 then
    table.insert(pendGain, { t=GetTime(), amt=hp-hpLast, max=mx })
  end
  hpLast = hp; hpMaxLast = mx
end))

local scanT = 0
local updater = CreateFrame("Frame")
updater:SetScript("OnUpdate", Safe("update", function()
  local dt = arg1 or 0
  scanT = scanT + dt
  if scanT >= 0.1 then
    scanT = 0
    ScanPlates()
    local now = GetTime()
    ReconcileHeals(now)
    local pi = 1
    while pi <= table.getn(pending) do      -- oldest hit first, so near-simultaneous twins keep their order
      local rec = pending[pi]
      local old = now - rec.t > 0.35
      local plate = ResolvePlate(rec, old)
      if plate then ShowRec(plate, rec); table.remove(pending, pi)
      elseif old then Dbg("twins unresolved, dropped: "..tostring(rec.name)); table.remove(pending, pi)
      else pi = pi + 1 end
    end
    for k,s in pairs(seen) do if now - s.t > 1 then seen[k] = nil end end
    for k,tm in pairs(guidScanned) do if now - tm > 5 then guidScanned[k] = nil end end
    if actionDirty and now - lastActionScan > 3 then ScanActionBar() end
    if bagDirty and now - lastBagScan > 3 then ScanBags() end
  end
  ScrollPump()
  for i=table.getn(active), 1, -1 do
    local a = active[i]
    a.t = a.t + dt
    if a.t >= a.dur then
      a.dead = true
      Release(a.it); table.remove(active, i)
    else
      local p = a.t / a.dur
      local x, y = 0, 0
      if a.anim == "verticalUp" then y = p * DB.riseDist
      elseif a.anim == "scroll" then y = a.t * SCROLL_SPEED
      elseif a.anim == "fountain" then
        x = p * a.arcX
        local aa = 4*a.arcTop - 2*a.arcBot
        local bb = 4*a.arcTop - a.arcBot
        y = -aa*p*p + bb*p
      end
      a.it.fs:ClearAllPoints()
      a.it.fs:SetPoint("BOTTOM", a.plate, "TOP", x, a.startY + y)
      local fade
      if a.anim == "scroll" then
        if p < 0.7 then fade = 1 else fade = (1-p)/0.3 end
      elseif a.anim == "static" then
        if p < 0.6 then fade = 1 else fade = (1-p)/0.4 end
      else fade = 1 - p end
      if fade < 0 then fade = 0 end
      a.it.fs:SetAlpha(a.alpha * fade)
      a.it.icon:SetAlpha(a.alpha * fade)
    end
  end
end))

------------------------------------------------------------
-- COMBAT LOG (ClassicAPI)
-- arg2 subevent, arg3 srcGUID, arg4 srcName, arg6 destGUID, arg7 destName
-- SWING_DAMAGE:  arg9 amount, arg10 overkill, arg15 crit
-- SPELL_DAMAGE:  arg10 spell, arg12 amount, arg13 overkill, arg18 crit
-- SPELL_HEAL:    arg10 spell, arg12 amount, arg15 crit
------------------------------------------------------------
-- Blizzard's floating combat text: hidden while this addon is active, put back on logout.
-- (An addon cannot run code after it is removed, so the restore happens every logout instead.
--  Remove the addon any time after a normal logout and the default text is already back.)
local BLIZZ_CVARS = { "CombatDamage", "CombatHealing" }   -- the only two CVars 1.12 has for this
local function TurnOffBlizzard()
  if not DB.orig then DB.orig = {} end
  for _, n in ipairs(BLIZZ_CVARS) do
    local ok, cur = pcall(GetCVar, n)
    if ok and cur ~= nil then
      if DB.orig[n] == nil then DB.orig[n] = cur       -- first run: remember what you had
      elseif cur == "1" then DB.orig[n] = "1" end      -- you turned it on yourself since
      pcall(SetCVar, n, "0")
    end
  end
  DB.hidden = true
end
local function RestoreBlizzard()
  if not DB.orig then return end
  for _, n in ipairs(BLIZZ_CVARS) do
    pcall(SetCVar, n, DB.orig[n] or "1")
  end
  DB.hidden = false
end

local f = CreateFrame("Frame")
f:RegisterEvent("VARIABLES_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("SPELLS_CHANGED")
f:RegisterEvent("BAG_UPDATE")
f:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
f:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
f:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
f:SetScript("OnEvent", Safe("combat log", function()
  if event == "VARIABLES_LOADED" then
    if NameplateSCTOctoDB == nil then NameplateSCTOctoDB = {} end
    DB = NameplateSCTOctoDB
    for k,v in pairs(defaults) do if DB[k] == nil then DB[k] = v end end
    if (DB.ver or 0) < 2 then DB.showHeals = true; DB.ver = 2 end  -- v2: self-heals ON by default
    if NSCT_UpdateMinimapPos then NSCT_UpdateMinimapPos() end
    PlaceAreas()
    return
  end
  if event == "PLAYER_LOGIN" then
    InstallErrorHandler()  -- other addons may have replaced the handler since load; re-hook
    if DB.hideBlizzard then TurnOffBlizzard() end
    Msg("loaded. /nsct for commands. Left-click the Cleave minimap icon for the menu.")
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then enterTime = GetTime(); ScanSpellbook(); actionDirty = true; bagDirty = true; return end
  if event == "SPELLS_CHANGED" then ScanSpellbook(); actionDirty = true; return end
  if event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED" then actionDirty = true; return end
  if event == "BAG_UPDATE" then bagDirty = true; return end
  if event == "PLAYER_LOGOUT" then
    if DB.hidden then RestoreBlizzard() end
    return
  end
  if event ~= "COMBAT_LOG_EVENT_UNFILTERED" then return end

  local sub, srcGUID, src, destGUID, dst = arg2, arg3, arg4, arg6, arg7
  if not sub then return end
  lastDestGUID = destGUID
  local me = UnitName("player")
  curSpellId = nil
  if string.find(sub, "^SPELL") or string.find(sub, "^RANGE") then curSpellId = arg9 end

  -- auras gained/faded on me, mana gained
  if sub == "SPELL_AURA_APPLIED" or sub == "SPELL_AURA_REMOVED" then
    if dst == me then AuraEvent(sub == "SPELL_AURA_APPLIED", arg10, arg9, arg12) end
    return
  end
  if sub == "SPELL_ENERGIZE" or sub == "SPELL_PERIODIC_ENERGIZE" then
    if dst == me then PowerEvent(arg12, arg13, arg10, arg9) end
    return
  end

  local isPet = UnitExists("pet") and src ~= nil and src == UnitName("pet")
  local isTotem = src ~= nil and string.find(src, "Totem", 1, true) ~= nil
  local mine = (src == me)
  local gid = NormGUID(destGUID)

  if DB.debug and (string.find(sub, "DAMAGE") or string.find(sub, "HEAL")) then
    Dbg(sub.." "..tostring(src).." -> "..tostring(dst).." guid="..tostring(destGUID))
  end

  -- HEALS (self-heals show over my character)
  if sub == "SPELL_HEAL" or sub == "SPELL_PERIODIC_HEAL" then
    if not DB.showHeals then return end
    local amt, crit = arg12, arg15
    if not amt or amt <= 0 then return end
    if dst == me then
      -- any heal that lands on me (my own, a totem's, another player's) shows in the aura column
      Dispatch({ src="cl", name=me, self=true, amt=amt, crit=crit, kind="heal", spell=arg10, srcName=src })
    elseif mine then
      Dispatch({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind="heal", spell=arg10, srcName=src })
    end
    return
  end

  -- DAMAGE TAKEN (Personal)
  if dst == me and not mine and not isTotem and not isPet then
    if DB.personal and (sub == "SWING_DAMAGE" or sub == "SPELL_DAMAGE" or sub == "RANGE_DAMAGE" or sub == "SPELL_PERIODIC_DAMAGE") then
      local amt, crit
      if sub == "SWING_DAMAGE" then amt, crit = arg9, arg15 else amt, crit = arg12, arg18 end
      if amt and amt > 0 then Dispatch({ src="cl", name=me, self=true, amt=amt, crit=crit, kind="taken", spell=arg10, srcName=src }) end
    elseif DB.personal and DB.showMisses and (sub == "SWING_MISSED" or sub == "SPELL_MISSED" or sub == "RANGE_MISSED") then
      -- INCOMING miss / parry / dodge / block ... shown in your personal area
      local mt, sp
      if sub == "SWING_MISSED" then mt = arg9; sp = "Attack" else mt = arg12; sp = arg10 end
      Dispatch({ src="cl", name=me, self=true, kind="miss", missType=MissText(mt), spell=sp, srcName=src })
    end
    return
  end

  -- my stuff only: me, my pet (if enabled), totems
  if not mine and not isPet and not isTotem then return end
  if isPet and not DB.showPet and not isTotem then return end
  if dst == me then return end

  local kind = "hit"
  if isTotem then kind = "totem" elseif isPet then kind = "pet" end
  -- totem hits reported under the shaman's own name still count as totem damage (orange)
  if kind == "hit" and (sub == "SPELL_DAMAGE" or sub == "RANGE_DAMAGE" or sub == "SPELL_PERIODIC_DAMAGE") and IsTotemSpell(arg10) then
    kind = "totem"; isTotem = true
  end

  if sub == "SWING_DAMAGE" then
    local amt, over, crit = arg9, arg10, arg15
    if amt and amt > 0 then Dispatch({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind=kind, spell="Attack", srcName=src, overkill=over, totem=isTotem }) end
  elseif sub == "SPELL_DAMAGE" or sub == "RANGE_DAMAGE" then
    local amt, over, crit = arg12, arg13, arg18
    if amt and amt > 0 then Dispatch({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind=kind, spell=arg10, srcName=src, overkill=over, totem=isTotem }) end
  elseif sub == "SPELL_PERIODIC_DAMAGE" then
    if DB.showDots then
      local amt, over, crit = arg12, arg13, arg18
      if kind == "hit" then kind = "dot" end
      if amt and amt > 0 then Dispatch({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind=kind, spell=arg10, srcName=src, overkill=over, totem=isTotem }) end
    end
  elseif sub == "SWING_MISSED" then
    -- OUTGOING miss / parry / dodge / block / resist / immune ... over the enemy plate
    if DB.showMisses and mine then Dispatch({ src="cl", name=dst, guid=gid, kind="miss", missType=MissText(arg9), spell="Attack" }) end
  elseif sub == "SPELL_MISSED" or sub == "RANGE_MISSED" then
    if DB.showMisses and mine then Dispatch({ src="cl", name=dst, guid=gid, kind="miss", missType=MissText(arg12), spell=arg10 }) end
  end
end))

------------------------------------------------------------
-- CHAT FALLBACK (only used if the combat log event is silent; duplicates are filtered)
-- Totems: if we cannot read who the totem hit, we show NOTHING (never the player's target).
------------------------------------------------------------
local chatFrame = CreateFrame("Frame")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_SELF_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_SELF_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_SELF_MISSES")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_SELF_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_CREATURE_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_CREATURE_VS_CREATURE_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_CREATURE_VS_CREATURE_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_PET_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PET_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_CREATURE_VS_SELF_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_CREATURE_VS_SELF_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_HOSTILEPLAYER_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_HOSTILEPLAYER_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_SELF_BUFFS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_SELF_BUFF")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_FRIENDLYPLAYER_BUFF")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PARTY_BUFF")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_BUFFS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_PARTY_BUFFS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_AURA_GONE_SELF")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_CREATURE_VS_SELF_MISSES")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_HOSTILEPLAYER_MISSES")
chatFrame:SetScript("OnEvent", Safe("chat parsing", function()
  local msg = arg1 or ""
  Dbg("chat ["..tostring(event).."] "..msg)
  local me = UnitName("player")
  local crit = string.find(msg, "crit", 1, true) ~= nil
  local s, e, c1, c2, c3
  curSpellId = nil

  -- mana gained ("You gain 20 Mana from Mana Spring Totem.")
  s,e,c1,c2,c3 = string.find(msg, "^You gain (%d+) (%a+) from (.-)%.?$")
  if c1 then
    if c2 == "Mana" then PowerEvent(tonumber(c1), 0, c3)
    elseif string.lower(c2) == "health" then
      -- potions, bandages, HoT ticks: "You gain 66 health from Linen Bandage." / "... from Joe's Rejuvenation."
      local sp = c3
      local _, _, owner, nm = string.find(sp, "^(.-)'s (.+)$")
      if nm then sp = nm end
      if DB.showHeals and tonumber(c1) and tonumber(c1) > 0 then
        Dispatch({ src="chat", name=me, self=true, amt=tonumber(c1), crit=false, kind="heal", spell=sp })
      end
    end
    return
  end
  -- direct heals on me: "Your Healing Wave heals you for 500." / "Joe's Healing Touch critically heals you for 700." / "Healing Stream Totem heals you for 40."
  do
    local hs, ha, hc = nil, nil, false
    s,e,c1,c2 = string.find(msg, "^Your (.-) critically heals you for (%d+)")
    if c2 then hs = c1; ha = c2; hc = true end
    if not hs then s,e,c1,c2 = string.find(msg, "^Your (.-) heals you for (%d+)"); if c2 then hs = c1; ha = c2 end end
    if not hs then s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) critically heals you for (%d+)"); if c3 then hs = c2; ha = c3; hc = true end end
    if not hs then s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) heals you for (%d+)"); if c3 then hs = c2; ha = c3 end end
    if not hs then s,e,c1,c2 = string.find(msg, "^(.-) critically heals you for (%d+)"); if c2 then hs = c1; ha = c2; hc = true end end
    if not hs then s,e,c1,c2 = string.find(msg, "^(.-) heals you for (%d+)"); if c2 then hs = c1; ha = c2 end end
    if hs then
      if DB.showHeals and tonumber(ha) and tonumber(ha) > 0 then
        Dispatch({ src="chat", name=me, self=true, amt=tonumber(ha), crit=hc, kind="heal", spell=hs })
      end
      return
    end
  end
  -- aura faded / gained / debuff applied on me
  s,e,c1 = string.find(msg, "^(.-) fades from you")
  if c1 then AuraEvent(false, c1, nil, "BUFF"); return end
  s,e,c1 = string.find(msg, "^You gain (.-)%.$")
  if c1 then
    if not string.find(c1, "^%d") then
      c1 = string.gsub(c1, "%s*%(%d+%)$", "")
      AuraEvent(true, c1, nil, "BUFF")
    end
    return
  end
  s,e,c1 = string.find(msg, "^You are afflicted by (.-)%.$")
  if c1 then
    c1 = string.gsub(c1, "%s*%(%d+%)$", "")
    AuraEvent(true, c1, nil, "DEBUFF")
    return
  end
  -- damage taken (Personal): "X hits you for 12.", "X's Fireball crits you for 90 Fire damage.", "You suffer 8 Nature damage from X's Y."
  local inAmt, inSpell, inCrit = nil, nil, false
  s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) hits you for (%d+)")
  if c3 then inAmt = c3; inSpell = c2 end
  if not inAmt then s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) crits you for (%d+)"); if c3 then inAmt = c3; inSpell = c2; inCrit = true end end
  if not inAmt then s,e,c1,c2 = string.find(msg, "^(.-) hits you for (%d+)"); if c2 then inAmt = c2; inSpell = "Attack" end end
  if not inAmt then s,e,c1,c2 = string.find(msg, "^(.-) crits you for (%d+)"); if c2 then inAmt = c2; inSpell = "Attack"; inCrit = true end end
  if not inAmt then s,e,c1,c2,c3 = string.find(msg, "^You suffer (%d+) .- damage from (.-)'s (.-)%.?$"); if c1 then inAmt = c1; inSpell = c3 end end
  if inAmt then
    if DB.personal and not string.find(msg, "Totem", 1, true) and tonumber(inAmt) and tonumber(inAmt) > 0 then
      Dispatch({ src="chat", name=me, self=true, amt=tonumber(inAmt), crit=inCrit, kind="taken", spell=inSpell })
    end
    return
  end

  -- INCOMING misses: "X misses you."  "X attacks. You parry."  "X's Y was dodged."  "X's Y missed you."
  do
    local VERB = { parry="Parry", dodge="Dodge", block="Block", miss="Miss" }
    local WAS = { dodged="Dodge", parried="Parry", blocked="Block", resisted="Resist" }
    local mt, src2, sp2 = nil, nil, nil
    s,e,c1 = string.find(msg, "^(.-) misses you")
    if c1 then mt = "Miss"; src2 = c1; sp2 = "Attack" end
    if not mt then
      s,e,c1,c2 = string.find(msg, "^(.-) attacks%. You (%a+)")
      if c2 and VERB[c2] then mt = VERB[c2]; src2 = c1; sp2 = "Attack" end
    end
    if not mt then
      s,e,c1,c2 = string.find(msg, "^(.-)'s (.-) missed you")
      if c2 then mt = "Miss"; src2 = c1; sp2 = c2 end
    end
    if not mt then
      s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) was (%a+)%.?$")
      if c3 and WAS[c3] then mt = WAS[c3]; src2 = c1; sp2 = c2 end
    end
    if mt then
      if DB.personal and DB.showMisses then
        Dispatch({ src="chat", name=me, self=true, kind="miss", missType=mt, spell=sp2, srcName=src2 })
      end
      return
    end
  end
  -- OUTGOING parry / dodge / block: "You attack. X parries."  "Your Y was dodged by X."
  do
    local VERB2 = { parries="Parry", dodges="Dodge", blocks="Block" }
    local WAS2 = { dodged="Dodge", parried="Parry", blocked="Block", resisted="Resist" }
    local mt, tg, sp3 = nil, nil, nil
    s,e,c1,c2 = string.find(msg, "^You attack%. (.-) (%a+)%.?$")
    if c2 and VERB2[c2] then mt = VERB2[c2]; tg = c1; sp3 = "Attack" end
    if not mt then
      s,e,c1,c2,c3 = string.find(msg, "^Your (.-) was (%a+) by (.-)%.?$")
      if c2 and WAS2[c2] then mt = WAS2[c2]; tg = c3; sp3 = c1 end
    end
    if mt then
      if DB.showMisses and tg and tg ~= "" then Dispatch({ src="chat", name=tg, kind="miss", missType=mt, spell=sp3 }) end
      return
    end
  end

  if string.find(msg, "Totem", 1, true) then
    local amt, tgt
    s,e,amt = string.find(msg, "for (%d+)")
    if not amt then s,e,amt = string.find(msg, "suffers (%d+)") end
    s,e,tgt = string.find(msg, "^(.-) suffers")
    if not tgt then s,e,tgt = string.find(msg, "hits (.-) for %d+") end
    if not tgt then s,e,tgt = string.find(msg, "crits (.-) for %d+") end
    if tgt then tgt = string.gsub(tgt, "^%s+", ""); tgt = string.gsub(tgt, "%s+$", "") end
    amt = tonumber(amt)
    if not tgt or tgt == "" or not amt or amt <= 0 or tgt == me then Dbg("totem line not parsed, showing nothing"); return end
    local tn = "Totem"
    if string.find(msg, "Searing") then tn = "Searing Totem" elseif string.find(msg, "Magma") then tn = "Magma Totem" elseif string.find(msg, "Fire Nova") then tn = "Fire Nova Totem" end
    Dispatch({ src="chat", name=tgt, amt=amt, crit=crit, kind="totem", spell=tn, srcName=tn, totem=true })
    return
  end

  s,e,c1 = string.find(msg, "^You miss (.-)%.?$")
  if c1 then if DB.showMisses then Dispatch({ src="chat", name=c1, kind="miss", missType="Miss", spell="Attack" }) end return end
  s,e,c1,c2 = string.find(msg, "^Your (.-) missed (.-)%.?$")
  if c2 then if DB.showMisses then Dispatch({ src="chat", name=c2, kind="miss", missType="Miss", spell=c1 }) end return end

  local tgt, amt, spell, kind
  s,e,c1,c2 = string.find(msg, "^You hit (.-) for (%d+)")
  if c2 then tgt, amt, spell, kind = c1, c2, "Attack", "hit" end
  if not tgt then s,e,c1,c2 = string.find(msg, "^You crit (.-) for (%d+)"); if c2 then tgt, amt, spell, kind = c1, c2, "Attack", "hit" end end
  if not tgt then s,e,c1,c2,c3 = string.find(msg, "^Your (.-) hits (.-) for (%d+)"); if c3 then tgt, amt, spell, kind = c2, c3, c1, "hit" end end
  if not tgt then s,e,c1,c2,c3 = string.find(msg, "^Your (.-) crits (.-) for (%d+)"); if c3 then tgt, amt, spell, kind = c2, c3, c1, "hit" end end
  if not tgt then
    s,e,c1,c2,c3 = string.find(msg, "^(.-) suffers (%d+) .- damage from your (.-)%.?$")
    if c3 then tgt, amt, spell, kind = c1, c2, c3, "dot" end
  end
  amt = tonumber(amt)
  if not tgt or not amt or amt <= 0 then return end
  if kind == "dot" and not DB.showDots then return end
  Dispatch({ src="chat", name=tgt, amt=amt, crit=crit, kind=kind, spell=spell })
end))

------------------------------------------------------------
-- MINIMAP BUTTON + MENU (all menu buttons are created ONCE; refresh only changes their text)
------------------------------------------------------------
local mmBtn = CreateFrame("Button", "NSCTMinimapButton", Minimap)
mmBtn:SetWidth(32); mmBtn:SetHeight(32); mmBtn:SetFrameStrata("MEDIUM")
local mmTex = mmBtn:CreateTexture(nil, "BACKGROUND")
mmTex:SetTexture("Interface\\Icons\\Ability_Warrior_Cleave")
mmTex:SetTexCoord(0.062,0.938,0.062,0.938)
mmTex:SetPoint("CENTER", mmBtn, "CENTER", 0, 0); mmTex:SetWidth(20); mmTex:SetHeight(20)
local mmBorder = mmBtn:CreateTexture(nil, "OVERLAY")
mmBorder:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
mmBorder:SetWidth(54); mmBorder:SetHeight(54); mmBorder:SetPoint("TOPLEFT", mmBtn, "TOPLEFT", 0, 0)

function NSCT_UpdateMinimapPos()
  local ang = math.rad(DB.minimapAngle or 45)
  mmBtn:ClearAllPoints()
  mmBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(ang)*80, math.sin(ang)*80)
end
NSCT_UpdateMinimapPos()

mmBtn:RegisterForDrag("LeftButton")
mmBtn:SetScript("OnDragStart", function() mmBtn.dragging = true end)
mmBtn:SetScript("OnDragStop", function() mmBtn.dragging = false end)
mmBtn:SetScript("OnUpdate", function()
  if mmBtn.dragging then
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local sc = Minimap:GetEffectiveScale()
    cx = cx/sc; cy = cy/sc
    DB.minimapAngle = math.deg(math.atan2(cy-my, cx-mx))
    NSCT_UpdateMinimapPos()
  end
end)

local ddFrame = CreateFrame("Frame", "NSCTDropdown", UIParent)
ddFrame:SetWidth(240); ddFrame:SetHeight(415); ddFrame:SetFrameStrata("DIALOG")
ddFrame:SetBackdrop({bgFile="Interface\\Tooltips\\UI-Tooltip-Background", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", tile=true, tileSize=16, edgeSize=16, insets={left=4,right=4,top=4,bottom=4}})
ddFrame:SetBackdropColor(0,0,0,0.9)
ddFrame:Hide()
local ddTitle = ddFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
ddTitle:SetPoint("TOP", ddFrame, "TOP", 0, -10); ddTitle:SetText("NameplateSCT-Octo")

local ddButtons = {}
local function OnOff(v) if v then return "ON" else return "OFF" end end
local function UpdateDD()
  ddButtons.size:SetText("Damage size: "..tostring(DB.fontSize))
  ddButtons.insize:SetText("Incoming size: "..tostring(DB.inSize))
  ddButtons.notesize:SetText("Aura/heal size: "..tostring(DB.noteSize))
  ddButtons.heals:SetText("Heals: "..OnOff(DB.showHeals))
  ddButtons.personal:SetText("Personal: "..OnOff(DB.personal))
  ddButtons.overkill:SetText("Overkill: "..OnOff(DB.showOverkill))
  ddButtons.icons:SetText("Icons: "..OnOff(DB.showIcon))
  ddButtons.blizz:SetText("Blizzard text: "..(DB.hideBlizzard and "HIDDEN" or "SHOWN"))
  ddButtons.scroll:SetText("Personal scroll: "..OnOff(DB.personalScroll))
  ddButtons.area:SetText("Scroll area: "..string.upper(DB.area or "left"))
  ddButtons.auras:SetText("Auras: "..OnOff(DB.showAuras))
  ddButtons.mana:SetText("Mana gains: "..OnOff(DB.showMana))
end
local ddIndex = 0
local function AddDD(key, text, func, closeAfter)
  ddIndex = ddIndex + 1
  local b = CreateFrame("Button", nil, ddFrame, "UIPanelButtonTemplate")
  b:SetWidth(200); b:SetHeight(22)
  b:SetPoint("TOP", ddFrame, "TOP", 0, -35 - (ddIndex-1)*26)
  b:SetText(text)
  b:SetScript("OnClick", function()
    func()
    UpdateDD()
    if closeAfter then ddFrame:Hide() end
  end)
  ddButtons[key] = b
end

local function DoTest()
  ScanPlates()
  local tgt = UnitName("target")
  local plate, isSelf = nil, false
  if tgt and byName[tgt] then
    for i=1, table.getn(byName[tgt]) do if byName[tgt][i]:GetAlpha() > 0.995 then plate = byName[tgt][i] end end
    if not plate then plate = byName[tgt][1] end
  end
  if not plate then plate = selfAnchor; isSelf = true; Msg("No target nameplate found - showing test over your character.") end
  local nm = tgt or UnitName("player")
  ShowRec(plate, { name=nm, self=isSelf, amt=1234, crit=true, kind="hit", spell="Attack", overkill=150 })
  ShowRec(plate, { name=nm, self=isSelf, amt=567, crit=false, kind="totem", spell="Searing Totem", srcName="Searing Totem" })
  ShowRec(plate, { name=nm, self=isSelf, amt=300, crit=false, kind="dot", spell="Flame Shock" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=450, crit=false, kind="heal", spell="Healing Wave" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=88, crit=false, kind="taken", spell="Attack" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=212, crit=true, kind="taken", spell="Fireball" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=150, crit=false, kind="taken", spell="Frostbolt" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=95, crit=false, kind="taken", spell="Arcane Missiles" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=66, crit=false, kind="heal", spell="First Aid" })
end

AddDD("test", "Test Numbers", DoTest, true)
-- the three font sizes sit together: each click moves to the next size in the list
local SIZE_STEPS = { 12, 14, 16, 18, 20, 24, 26, 32 }
local function NextSize(cur)
  for i=1, table.getn(SIZE_STEPS) do
    if SIZE_STEPS[i] > cur then return SIZE_STEPS[i] end
  end
  return SIZE_STEPS[1]
end
AddDD("size", "Damage size", function() DB.fontSize = NextSize(DB.fontSize or 20) end)
AddDD("insize", "Incoming size", function() DB.inSize = NextSize(DB.inSize or 20) end)
AddDD("notesize", "Aura/heal size", function() DB.noteSize = NextSize(DB.noteSize or 16) end)
AddDD("heals", "Heals", function() DB.showHeals = not DB.showHeals end)
AddDD("personal", "Personal", function() DB.personal = not DB.personal end)
AddDD("overkill", "Overkill", function() DB.showOverkill = not DB.showOverkill end)
AddDD("icons", "Icons", function() DB.showIcon = not DB.showIcon end)
AddDD("auras", "Auras", function() DB.showAuras = not DB.showAuras end)
AddDD("mana", "Mana gains", function() DB.showMana = not DB.showMana end)
AddDD("scroll", "Personal scroll", function() DB.personalScroll = not DB.personalScroll end)
AddDD("area", "Scroll area", function()
  local a = DB.area
  if a == "left" then DB.area = "right" elseif a == "right" then DB.area = "center" else DB.area = "left" end
  DB.areaX = nil; DB.areaY = nil
  PlaceAreas()
end)
AddDD("blizz", "Blizzard text", function()
  if DB.hideBlizzard then DB.hideBlizzard = false; RestoreBlizzard()
  else DB.hideBlizzard = true; TurnOffBlizzard() end
end)
AddDD("close", "Close", function() end, true)

mmBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
mmBtn:SetScript("OnClick", function()
  if arg1 == "RightButton" then
    DB.personal = not DB.personal
    Msg("Personal "..OnOff(DB.personal))
    UpdateDD()
  else
    if ddFrame:IsShown() then ddFrame:Hide()
    else
      UpdateDD()
      ddFrame:ClearAllPoints()
      ddFrame:SetPoint("TOPRIGHT", Minimap, "BOTTOMRIGHT", 0, -10)
      ddFrame:Show()
    end
  end
end)
mmBtn:SetScript("OnEnter", function()
  GameTooltip:SetOwner(mmBtn, "ANCHOR_LEFT")
  GameTooltip:AddLine("NameplateSCT-Octo", 1, 1, 0)
  GameTooltip:AddLine("Left-click: menu", 1, 1, 1)
  GameTooltip:AddLine("Right-click: toggle Personal", 1, 1, 1)
  GameTooltip:AddLine("Drag: move around minimap", 0.8, 0.8, 0.8)
  GameTooltip:Show()
end)
mmBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

------------------------------------------------------------
-- SLASH COMMANDS
------------------------------------------------------------
local function Flag(cur, val)
  if val == "on" then return true elseif val == "off" then return false end
  return not cur
end

SLASH_NSCT1 = "/nsct"; SLASH_NSCT2 = "/nameplatesct"
SlashCmdList["NSCT"] = function(msg)
  msg = string.lower(msg or "")
  local _, _, cmd, val = string.find(msg, "^(%S+)%s*(.*)$")
  if cmd == "test" then DoTest()
  elseif cmd == "size" then
    local _, _, which, num = string.find(val, "^(%a+)%s+(%d+)$")
    if which and (which == "in" or which == "incoming") then
      DB.inSize = math.max(8, math.min(60, tonumber(num))); Msg("Incoming damage size = "..DB.inSize)
    elseif which and (which == "aura" or which == "auras" or which == "note" or which == "heal") then
      DB.noteSize = math.max(8, math.min(60, tonumber(num))); Msg("Aura / heal size = "..DB.noteSize)
    elseif tonumber(val) then
      DB.fontSize = math.max(8, math.min(60, tonumber(val))); Msg("Font size = "..DB.fontSize)
    else
      Msg("/nsct size 20  |  /nsct size in 22  |  /nsct size aura 16")
    end
  elseif cmd == "heals" then DB.showHeals = Flag(DB.showHeals, val); Msg("Heals "..OnOff(DB.showHeals))
  elseif cmd == "dots" then DB.showDots = Flag(DB.showDots, val); Msg("DoTs "..OnOff(DB.showDots))
  elseif cmd == "overkill" then DB.showOverkill = Flag(DB.showOverkill, val); Msg("Overkill "..OnOff(DB.showOverkill))
  elseif cmd == "misses" then DB.showMisses = Flag(DB.showMisses, val); Msg("Misses "..OnOff(DB.showMisses))
  elseif cmd == "pet" then DB.showPet = Flag(DB.showPet, val); Msg("Pet "..OnOff(DB.showPet))
  elseif cmd == "icon" then DB.showIcon = Flag(DB.showIcon, val); Msg("Icons "..OnOff(DB.showIcon))
  elseif cmd == "scroll" then DB.personalScroll = Flag(DB.personalScroll, val); Msg("Personal scroll "..OnOff(DB.personalScroll))
  elseif cmd == "area" then
    local _, _, ax, ay = string.find(val, "^(-?%d+)%s+(-?%d+)$")
    if ax then DB.areaX = tonumber(ax); DB.areaY = tonumber(ay); DB.area = "custom"
    elseif val == "left" or val == "right" or val == "center" then DB.area = val; DB.areaX = nil; DB.areaY = nil
    else Msg("/nsct area left | right | center | X Y  (example: /nsct area -300 -60)") end
    PlaceAreas(); Msg("Scroll area: "..tostring(DB.area))
  elseif cmd == "auras" then DB.showAuras = Flag(DB.showAuras, val); Msg("Auras "..OnOff(DB.showAuras))
  elseif cmd == "mana" then DB.showMana = Flag(DB.showMana, val); Msg("Mana gains "..OnOff(DB.showMana))
  elseif cmd == "personal" then DB.personal = Flag(DB.personal, val); Msg("Personal "..OnOff(DB.personal))
  elseif cmd == "debug" then DB.debug = Flag(DB.debug, val); Msg("Debug "..OnOff(DB.debug))
  elseif cmd == "blizz" or cmd == "blizzoff" then
    if cmd == "blizz" and val == "show" then DB.hideBlizzard = false; RestoreBlizzard(); Msg("Blizzard combat text SHOWN (restored)")
    else DB.hideBlizzard = true; TurnOffBlizzard(); Msg("Blizzard combat text HIDDEN (restored automatically at logout)") end
  elseif cmd == "errors" then
    if val == "clear" then
      errs = {}; errKeys = {}
      Msg("error list cleared")
    else
      local n = table.getn(errKeys)
      local ours, others = 0, 0
      for i=1, n do
        if errs[errKeys[i]].addon == ADDON then ours = ours + 1 else others = others + 1 end
      end
      Msg("errors caught: "..ours.." from "..ADDON..", "..others.." from other addons")
      local shown = 0
      for pass=1, 2 do
        for i=1, n do
          local e = errs[errKeys[i]]
          if ((pass == 1 and e.addon == ADDON) or (pass == 2 and e.addon ~= ADDON)) and shown < 12 then
            shown = shown + 1
            DEFAULT_CHAT_FRAME:AddMessage("["..e.addon.."] x"..e.count.." ("..math.floor(GetTime()-e.last).."s ago): "..string.sub(e.msg, 1, 180))
          end
        end
      end
      if n == 0 then Msg("no errors so far") elseif n > shown then Msg("(showing "..shown.." of "..n..")") end
    end
  elseif cmd == "guid" then
    ScanPlates()
    local _, tg = UnitExists("target")
    Msg("target GUID (SuperWoW): "..tostring(tg))
    Msg("last combat-log destGUID: "..tostring(lastDestGUID))
    Msg("plates seen: "..plateCount.."  plates with GUID: "..plateGuidCount)
    for name, list in pairs(byName) do
      for i=1, table.getn(list) do Msg("  "..name.." -> "..tostring(P[list[i]].guid)) end
    end
  else
    Msg("--- NameplateSCT-Octo ---")
    Msg("/nsct test | size 20 | size in 22 | size aura 16 | heals on/off | dots on/off | overkill on/off")
    Msg("/nsct misses | pet | icon | personal on/off | debug | guid | blizz hide/show | auras on/off | mana on/off")
    Msg("/nsct scroll on/off | area left/right/center or X Y")
    Msg("/nsct errors = list caught Lua errors (all addons) | /nsct errors clear")
  end
end
