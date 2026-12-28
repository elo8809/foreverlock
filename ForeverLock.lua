-- ForeverLock: warlock helper for WoW Forever.
--  * DoT plate: shows which of your DoTs/curses are MISSING on your target (red), live ones bright with timer.
--  * Cooldown plate: class cooldowns | racials | on-use trinkets, groups split by separators.
--  * Proc alert: big icon + glow while Nightfall (Shadow Trance) or other configured procs are up.
--  * GCD bar.
--  * Mana bar (blue, with %).
--  * Soulstone plate: click to create a Soulstone, click to use it on your friendly target (or yourself), with cooldown.
--  * Range plate: one chip per spell range you have (e.g. 20y / 30y / 36y), green in range, red out of range.
-- WoW Forever hides aura and cooldown data from addons in combat. Auras are therefore shown with the
-- client's native aura containers (the game draws them, no aura value is read in Lua), and cooldowns are
-- handed to Cooldown widgets as duration objects. All frames can be moved in Edit Mode or with /fl move.

local ADDON_NAME = ...
local _, playerClass = UnitClass("player")
if playerClass ~= "WARLOCK" then return end

local FL = {}
_G.ForeverLock = FL

---------------------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------------------
local issecretvalue = issecretvalue
local function IsSecret(...)
  if not issecretvalue then return false end
  for i = 1, select("#", ...) do
    if issecretvalue((select(i, ...))) then return true end
  end
  return false
end

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff9482c9ForeverLock|r: " .. tostring(msg))
end

local function SafeCall(func, ...)
  if type(func) ~= "function" then return false end
  return pcall(func, ...)
end

local knownApis = {}
for _, api in pairs({ C_SpellBook and C_SpellBook.IsSpellKnown or false, IsPlayerSpell or false, IsSpellKnown or false }) do
  if api then knownApis[#knownApis + 1] = api end
end
local function SpellKnown(spellID)
  for _, api in ipairs(knownApis) do
    local ok, answer = pcall(api, spellID)
    if ok and not IsSecret(answer) and answer == true then return true end
  end
  return false
end

-- Highest known rank of a rank list (lists are in rank order), or nil.
local function KnownRank(ids)
  for i = #ids, 1, -1 do
    if SpellKnown(ids[i]) then return ids[i] end
  end
end

local function SpellIcon(spellID)
  local getter = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
  local ok, icon = SafeCall(getter, spellID)
  if ok and icon and not IsSecret(icon) then return icon end
  return 134400 -- question mark
end

local function SpellName(spellID)
  local getter = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
  local ok, name = SafeCall(getter, spellID)
  if ok and type(name) == "string" and not IsSecret(name) then return name end
  return "spell " .. tostring(spellID)
end

local function IdSet(ids)
  local set = {}
  for _, id in ipairs(ids) do set[id] = true end
  return set
end

local function CopyDefaults(src, dst)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      CopyDefaults(v, dst[k])
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

---------------------------------------------------------------------------------------------------------
-- Spell data (Forever spell IDs, all ranks)
---------------------------------------------------------------------------------------------------------
local CURSES = {
  440892, 1311676, 1311677, 1311680,      -- Curse of the Elements
  704, 7658, 7659, 11717,                 -- Curse of Recklessness
  702, 1108, 6205, 7646, 11707, 11708,    -- Curse of Weakness
  1714, 11719,                            -- Curse of Tongues
  18223,                                  -- Curse of Exhaustion
  1490, 11721, 11722, 17862, 17937,       -- older CoE / Shadow IDs, harmless if unused
}
local BANES = {
  980, 1014, 6217, 11711, 11712, 11713,   -- Bane of Agony
  603,                                    -- Bane of Doom
  1225228,                                -- Bane of Havoc
}

-- DoT plate cells. "icons" lists spells whose icon is used for the "missing" picture, first known wins.
local DOT_CELLS = {
  curse      = { short = "CURSE", ids = CURSES, icons = { 440892, 1311676, 702, 704, 1714, 18223, 1490 } },
  bane       = { short = "BANE",  ids = BANES,  icons = { 980, 1225228, 603 } },
  corruption = { short = "CORR",  ids = { 172, 6222, 6223, 7648, 11671, 11672, 25311 } },
  siphon     = { short = "SL",    ids = { 18265, 18879, 18880, 18881 } },
  immolate   = { short = "IMMO",  ids = { 348, 707, 1094, 2941, 11665, 11667, 11668, 25309 } },
}

local SPEC_DOTS = {
  aff    = { "curse", "bane", "corruption", "siphon" },
  demo   = { "curse", "bane", "corruption", "immolate" },
  destro = { "curse", "bane", "immolate", "corruption" },
}

-- Cooldown plate: class cooldowns (rank lists), then racials, then trinkets.
local CLASS_CDS = {
  { key = "amplify",   ids = { 18288 } },                                         -- Amplify Curse
  { key = "deathcoil", ids = { 6789, 17925, 17926 } },                            -- Death Coil
  { key = "feldom",    ids = { 18708 } },                                         -- Fel Domination
  { key = "howl",      ids = { 5484, 17928 } },                                   -- Howl of Terror
  { key = "shadowburn",ids = { 17877, 18867, 18868, 18869, 18870, 18871 } },      -- Shadowburn
  { key = "conflag",   ids = { 17962, 18930, 18931, 18932, 1293817, 1293818 } },  -- Conflagrate
  { key = "shadowward",ids = { 6229, 11739, 11740, 28610 } },                     -- Shadow Ward
}
-- Racials with a known ID. Others (like the gnome racial Eureka!) are found in the General spellbook tab.
local KNOWN_RACIALS = { 20589, 20594, 20600, 7744, 20580, 20572, 20554, 26297, 20549, 20577 }

local PROC_DEFAULTS = {
  { ids = { 17941, 449492 }, label = "NIGHTFALL" }, -- Shadow Trance: next Shadow Bolt is instant
}

local GCD_SPELLS = { 29515, 61304 }

local DEFAULTS = {
  spec = "auto",
  alwaysShow = false,
  alwaysCds = false,
  alwaysMana = false,
  disabled = {},        -- dot cell keys or cd keys switched off
  size = { dots = 38, cds = 32, proc = 72, range = 22, soul = 36 },
  scale = { dots = 1, cds = 1, proc = 1, gcd = 1, range = 1, mana = 1, soul = 1 },
  gcdWidth = 200,
  manaWidth = 200,
  pos = {
    dots = { "CENTER", "CENTER", 0, -150 },
    cds  = { "CENTER", "CENTER", 0, -195 },
    range = { "CENTER", "CENTER", 0, -118 },
    mana = { "CENTER", "CENTER", 0, -242 },
    soul = { "CENTER", "CENTER", 260, -195 },
    gcd  = { "CENTER", "CENTER", 0, -225 },
    proc = { "CENTER", "CENTER", 0, 140 },
  },
}

local db

---------------------------------------------------------------------------------------------------------
-- Frames: anchors
---------------------------------------------------------------------------------------------------------
local anchors = {}
local editing = false

local function ApplyPosition(key)
  local frame, p = anchors[key], db.pos[key]
  frame:ClearAllPoints()
  frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  frame:SetScale(db.scale[key] or 1)
end

local function SavePosition(key)
  local frame = anchors[key]
  local point, _, relPoint, x, y = frame:GetPoint(1)
  db.pos[key] = { point or "CENTER", relPoint or "CENTER", x or 0, y or 0 }
  ApplyPosition(key)
end

local function CreateAnchor(key, label)
  local frame = CreateFrame("Frame", "ForeverLock_" .. key, UIParent)
  frame:SetSize(40, 40)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:SetFrameStrata("MEDIUM")
  anchors[key] = frame

  local mover = CreateFrame("Frame", nil, frame)
  mover:SetPoint("TOPLEFT", -4, 4)
  mover:SetPoint("BOTTOMRIGHT", 4, -4)
  mover:SetFrameStrata("DIALOG")
  mover:EnableMouse(true)
  mover:RegisterForDrag("LeftButton")
  local tex = mover:CreateTexture(nil, "BACKGROUND")
  tex:SetAllPoints()
  tex:SetColorTexture(0.25, 0.55, 1, 0.35)
  local text = mover:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  text:SetPoint("BOTTOM", mover, "TOP", 0, 2)
  text:SetText("ForeverLock: " .. label)
  mover:SetScript("OnDragStart", function()
    -- The soulstone plate holds clickable (secure) buttons, which the game lets move only out of combat.
    if key == "soul" and InCombatLockdown() then return end
    frame.moving = true
    frame:StartMoving()
  end)
  mover:SetScript("OnDragStop", function()
    if not frame.moving then return end
    frame.moving = nil
    frame:StopMovingOrSizing()
    SavePosition(key)
  end)
  mover:Hide()
  frame.mover = mover
  return frame
end

---------------------------------------------------------------------------------------------------------
-- Visual pieces
---------------------------------------------------------------------------------------------------------
local function AddBorder(frame, size, r, g, b, a, layer)
  local edges = {}
  for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local edge = frame:CreateTexture(nil, layer or "OVERLAY")
    edge:SetColorTexture(r, g, b, a or 1)
    if side == "TOP" or side == "BOTTOM" then
      edge:SetPoint(side .. "LEFT")
      edge:SetPoint(side .. "RIGHT")
      edge:SetHeight(size)
    else
      edge:SetPoint("TOP" .. side)
      edge:SetPoint("BOTTOM" .. side)
      edge:SetWidth(size)
    end
    edges[#edges + 1] = edge
  end
  return edges
end

local function AddIcon(frame, texture, layer)
  local icon = frame:CreateTexture(nil, layer or "ARTWORK")
  icon:SetPoint("TOPLEFT", 2, -2)
  icon:SetPoint("BOTTOMRIGHT", -2, 2)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  if texture then icon:SetTexture(texture) end
  return icon
end

local function AddPulse(region, from, to, duration)
  local group = region:CreateAnimationGroup()
  group:SetLooping("BOUNCE")
  local alpha = group:CreateAnimation("Alpha")
  alpha:SetFromAlpha(from)
  alpha:SetToAlpha(to)
  alpha:SetDuration(duration)
  group:Play()
  return group
end

local function AddCooldown(frame, showNumbers, fontSize)
  local cd = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
  cd:SetPoint("TOPLEFT", 2, -2)
  cd:SetPoint("BOTTOMRIGHT", -2, 2)
  cd:SetDrawEdge(false)
  SafeCall(cd.SetDrawBling, cd, false)
  SafeCall(cd.SetHideCountdownNumbers, cd, not showNumbers)
  local numbers = cd.GetCountdownFontString and cd:GetCountdownFontString()
  if numbers then
    numbers:SetFont(STANDARD_TEXT_FONT, fontSize or 14, "OUTLINE")
  end
  return cd
end

---------------------------------------------------------------------------------------------------------
-- Native aura slot: the client shows the button while one of the spell IDs is on the unit.
---------------------------------------------------------------------------------------------------------
local function CreateAuraSlot(cell, unit, filter, ids, decorate)
  if CustomAuraContainerAuraProcessingPolicy == nil then
    return nil, "this client has no aura containers"
  end
  local okCreate, container = pcall(CreateFrame, "AuraContainer", nil, cell, "CustomAuraContainerTemplate")
  if not okCreate or not container then return nil, tostring(container) end
  SafeCall(container.SetEnabled, container, false)
  SafeCall(container.SetAuraProcessingPolicy, container, CustomAuraContainerAuraProcessingPolicy.None)
  container:SetAllPoints(cell)
  container:SetFrameLevel(cell:GetFrameLevel() + 5)
  SafeCall(container.EnableMouse, container, false)
  local ok, err = pcall(container.AddAuraSlot, container, "FL", filter, {
    candidateFilters = { includeSpellIDs = IdSet(ids) },
    initializeFrame = function(button)
      local fine, problem = pcall(decorate, button, container)
      if not fine then Print("display error: " .. tostring(problem)) end
    end,
  })
  if not ok then
    container:Hide()
    return nil, tostring(err)
  end
  SafeCall(container.SetUnit, container, unit)
  SafeCall(container.SetEnabled, container, true)
  return container
end

-- Containers bound to "target" keep the old target's auras until told to rescan: done on every target change.
local function RefreshContainer(container, unit)
  if not container then return end
  if container.UpdateAllAuras and pcall(container.UpdateAllAuras, container) then return end
  SafeCall(container.SetEnabled, container, false)
  SafeCall(container.SetUnit, container, unit)
  SafeCall(container.SetEnabled, container, true)
end

local function ReleaseContainer(container)
  if not container then return end
  SafeCall(container.SetEnabled, container, false)
  container:Hide()
end

-- Look of a live DoT/proc button.
local function DecorateLive(button, container, opts)
  button:SetAllPoints(container)
  SafeCall(button.EnableMouse, button, false)
  local bg = button:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 1)
  local icon = AddIcon(button, nil, "ARTWORK")
  button:SetIcon(icon)
  local cd = AddCooldown(button, true, opts.fontSize)
  SafeCall(cd.SetReverse, cd, true)
  SafeCall(cd.SetUseAuraDisplayTime, cd, true)
  SafeCall(button.SetDurationCooldown, button, cd)
  if opts.decay then
    -- Opacity decay: the icon fades from full to DECAY_MIN as the aura runs out. The client drives a hidden
    -- status bar with the aura's remaining time; its readable value sets the icon alpha. If the client keeps
    -- the value secret (some combat situations), the normal cooldown swipe is shown instead.
    local DECAY_MIN = 0.25
    local bar = CreateFrame("StatusBar", nil, button)
    bar:SetSize(1, 1)
    bar:SetPoint("CENTER")
    bar:SetMinMaxValues(0, 1)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetAlpha(0)
    local hasBar = button.SetDurationBar and Enum.StatusBarTimerDirection
      and pcall(button.SetDurationBar, button, bar, { direction = Enum.StatusBarTimerDirection.RemainingTime })
    SafeCall(cd.SetDrawSwipe, cd, not hasBar)
    if hasBar then
      local swipeOn = false
      local function SetSwipe(on)
        if on ~= swipeOn then swipeOn = on ; SafeCall(cd.SetDrawSwipe, cd, on) end
      end
      button:HookScript("OnUpdate", function()
        local ok, value = pcall(bar.GetValue, bar)
        local okRange, low, high = pcall(bar.GetMinMaxValues, bar)
        if not (ok and okRange) or IsSecret(value, low, high) or type(value) ~= "number"
          or type(low) ~= "number" or type(high) ~= "number" or high <= low then
          icon:SetAlpha(1)
          SetSwipe(true)
          return
        end
        SetSwipe(false)
        local share = math.min(1, math.max(0, (value - low) / (high - low)))
        icon:SetAlpha(DECAY_MIN + (1 - DECAY_MIN) * share)
      end)
    end
  end
  local c = opts.border
  AddBorder(button, opts.borderSize or 2, c[1], c[2], c[3], 1)
  if opts.label then
    local text = button:CreateFontString(nil, "OVERLAY")
    text:SetFont(STANDARD_TEXT_FONT, opts.labelSize or 18, "THICKOUTLINE")
    text:SetPoint("BOTTOM", button, "TOP", 0, 6)
    text:SetTextColor(1, 0.85, 0.2)
    text:SetText(opts.label)
  end
  if opts.glow then
    local glowFrame = CreateFrame("Frame", nil, button)
    glowFrame:SetPoint("TOPLEFT", -6, 6)
    glowFrame:SetPoint("BOTTOMRIGHT", 6, -6)
    local edges = AddBorder(glowFrame, 4, 1, 0.8, 0.1, 1, "OVERLAY")
    for _, edge in ipairs(edges) do edge:SetBlendMode("ADD") end
    local group = AddPulse(glowFrame, 1, 0.15, 0.45)
    button:HookScript("OnShow", function() group:Play() end)
  end
end

local function RefreshTargetContainers()
  for _, cell in ipairs(FL.dotCells or {}) do RefreshContainer(cell.container, "target") end
end

---------------------------------------------------------------------------------------------------------
-- Spec detection
---------------------------------------------------------------------------------------------------------
local function DetectSpec()
  if db.spec ~= "auto" and SPEC_DOTS[db.spec] then return db.spec end
  -- Final talent of each Forever tree.
  if SpellKnown(1316697) then return "aff" end
  if SpellKnown(425464) then return "demo" end
  if KnownRank({ 412758, 1293812, 1293813 }) then return "destro" end
  -- Points per tree.
  if GetNumTalentTabs and GetTalentTabInfo then
    local best, bestPoints = nil, 0
    local okTabs, tabs = pcall(GetNumTalentTabs)
    for tab = 1, (okTabs and tonumber(tabs) or 0) do
      local r = { pcall(GetTalentTabInfo, tab) }
      if r[1] then
        local points = (type(r[4]) == "number" and r[4]) or (type(r[6]) == "number" and r[6]) or 0
        if not IsSecret(points) and points > bestPoints then best, bestPoints = tab, points end
      end
    end
    if best == 1 then return "aff" elseif best == 2 then return "demo" elseif best == 3 then return "destro" end
  end
  if KnownRank(DOT_CELLS.siphon.ids) then return "aff" end
  return "aff"
end

---------------------------------------------------------------------------------------------------------
-- DoT plate
---------------------------------------------------------------------------------------------------------
local dotCells = {}
FL.dotCells = dotCells

local function CreateDotCell(key, def, size)
  local cell = CreateFrame("Frame", nil, anchors.dots)
  cell:SetSize(size, size)
  local bg = cell:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.85)
  local iconId
  for _, id in ipairs(def.icons or def.ids) do
    if SpellKnown(id) then iconId = id break end
  end
  local icon = AddIcon(cell, SpellIcon(iconId or (def.icons or def.ids)[1]))
  icon:SetDesaturated(true)
  icon:SetVertexColor(1, 0.45, 0.45)
  AddBorder(cell, 2, 1, 0.1, 0.1, 1)
  local glow = CreateFrame("Frame", nil, cell)
  glow:SetAllPoints()
  local glowTex = glow:CreateTexture(nil, "OVERLAY")
  glowTex:SetAllPoints()
  glowTex:SetColorTexture(1, 0, 0, 0.2)
  glowTex:SetBlendMode("ADD")
  local label = cell:CreateFontString(nil, "OVERLAY")
  label:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 4)), "OUTLINE")
  label:SetPoint("BOTTOM", cell, "BOTTOM", 0, 3)
  label:SetTextColor(1, 0.3, 0.3)
  label:SetText(def.short)

  local container, err = CreateAuraSlot(cell, "target", "HARMFUL|PLAYER", def.ids, function(button, owner)
    DecorateLive(button, owner, { border = { 0.2, 1, 0.3 }, fontSize = math.floor(size / 2.6), decay = true })
  end)
  if not container then Print("could not create the " .. def.short .. " tracker: " .. tostring(err)) end
  cell.container = container
  cell.key = key
  return cell
end

local dotSignature
local function BuildDots()
  local spec = DetectSpec()
  local size = db.size.dots
  local keys = {}
  for _, key in ipairs(SPEC_DOTS[spec]) do
    if not db.disabled[key] and KnownRank(DOT_CELLS[key].ids) then keys[#keys + 1] = key end
  end
  local signature = spec .. ":" .. size .. ":" .. table.concat(keys, ",")
  if signature == dotSignature then return spec end
  dotSignature = signature
  for _, cell in ipairs(dotCells) do
    ReleaseContainer(cell.container)
    cell:Hide()
  end
  wipe(dotCells)
  local x = 0
  for _, key in ipairs(keys) do
    local cell = CreateDotCell(key, DOT_CELLS[key], size)
    cell:SetPoint("LEFT", anchors.dots, "LEFT", x, 0)
    x = x + size + 4
    dotCells[#dotCells + 1] = cell
  end
  anchors.dots:SetSize(math.max(x - 4, size * 3), size)
  return spec
end

---------------------------------------------------------------------------------------------------------
-- Cooldown plate
---------------------------------------------------------------------------------------------------------
local cdCells = {}

local function CreateCdCell(size, parent)
  local cell = CreateFrame("Frame", nil, parent)
  cell:SetSize(size, size)
  local bg = cell:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.85)
  cell.icon = AddIcon(cell)
  AddBorder(cell, 1, 0, 0, 0, 1)
  cell.cd = AddCooldown(cell, true, math.floor(size / 2.4))
  return cell
end

local function GeneralTabRacials()
  local found = {}
  if not (C_SpellBook and C_SpellBook.GetSpellBookSkillLineInfo and C_SpellBook.GetSpellBookItemInfo) then
    return found
  end
  local ok, line = pcall(C_SpellBook.GetSpellBookSkillLineInfo, 1)
  if not ok or type(line) ~= "table" then return found end
  local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
  local offset, count = tonumber(line.itemIndexOffset) or 0, tonumber(line.numSpellBookItems) or 0
  for index = offset + 1, offset + count do
    local okItem, item = pcall(C_SpellBook.GetSpellBookItemInfo, index, bank)
    if okItem and type(item) == "table" and item.spellID and not IsSecret(item.spellID) and not item.isPassive then
      local spellID = item.spellID
      local getBase = (C_Spell and C_Spell.GetSpellBaseCooldown) or GetSpellBaseCooldown
      local okCd, baseCd = SafeCall(getBase, spellID)
      if okCd and type(baseCd) == "number" and not IsSecret(baseCd) and baseCd >= 30000 then
        found[#found + 1] = spellID
      end
    end
  end
  return found
end

local function TrinketHasUse(slot)
  local itemID = GetInventoryItemID("player", slot)
  if not itemID then return nil end
  local getter = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  local ok, name, spellID = SafeCall(getter, itemID)
  if ok and (name or spellID) then return itemID end
end

-- Fills the cooldown plate. Entries: { spell = id } or { slot = inventory slot }, each with a group number;
-- a separator line goes between groups.
local separators = {}
local function LayoutPlate(cells, key, entries)
  for _, cell in ipairs(cells) do cell:Hide() end
  for _, line in ipairs(separators) do line:Hide() end
  local size, anchor = db.size[key], anchors[key]
  local x, lastGroup, used = 0, nil, 0
  for i, entry in ipairs(entries) do
    if lastGroup and entry.group ~= lastGroup then
      used = used + 1
      local line = separators[used]
      if not line then
        line = anchor:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(0.58, 0.51, 0.79, 0.9)
        separators[used] = line
      end
      line:SetSize(2, size + 6)
      line:ClearAllPoints()
      line:SetPoint("LEFT", anchor, "LEFT", x + 3, 0)
      line:Show()
      x = x + 8
    end
    lastGroup = entry.group
    local cell = cells[i] or CreateCdCell(size, anchor)
    cells[i] = cell
    cell:SetSize(size, size)
    cell:ClearAllPoints()
    cell:SetPoint("LEFT", anchor, "LEFT", x, 0)
    x = x + size + 3
    cell.spell, cell.slot = entry.spell, entry.slot
    SafeCall(cell.cd.Clear, cell.cd)
    if entry.spell then
      cell.icon:SetTexture(SpellIcon(entry.spell))
    else
      cell.icon:SetTexture(GetInventoryItemTexture("player", entry.slot) or 134400)
    end
    cell:Show()
  end
  cells.count = #entries
  anchor:SetSize(math.max(x - 3, size * 2), size)
end

local function BuildCds()
  local entries, seen = {}, {}
  for _, def in ipairs(CLASS_CDS) do
    local id = not db.disabled[def.key] and KnownRank(def.ids)
    if id then entries[#entries + 1] = { spell = id, group = 1 } ; seen[id] = true end
  end
  if not db.disabled.racials then
    for _, id in ipairs(KNOWN_RACIALS) do
      if not seen[id] and SpellKnown(id) then entries[#entries + 1] = { spell = id, group = 2 } ; seen[id] = true end
    end
    for _, id in ipairs(GeneralTabRacials()) do
      if not seen[id] then entries[#entries + 1] = { spell = id, group = 2 } ; seen[id] = true end
    end
  end
  if not db.disabled.trinkets then
    for _, slot in ipairs({ 13, 14 }) do
      if TrinketHasUse(slot) then entries[#entries + 1] = { slot = slot, group = 3 } end
    end
  end
  LayoutPlate(cdCells, "cds", entries)
end

local function ApplySpellCooldown(cd, spellID)
  if C_Spell and C_Spell.GetSpellCooldownDuration and cd.SetCooldownFromDurationObject then
    local ok, duration = pcall(C_Spell.GetSpellCooldownDuration, spellID, true)
    if ok and duration then
      if pcall(cd.SetCooldownFromDurationObject, cd, duration, true) then return end
    end
  end
  local start, dur
  if C_Spell and C_Spell.GetSpellCooldown then
    local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
    if ok and type(info) == "table" then start, dur = info.startTime, info.duration end
  elseif GetSpellCooldown then
    local ok, s, d = pcall(GetSpellCooldown, spellID)
    if ok then start, dur = s, d end
  end
  if start and dur then
    if not IsSecret(dur) and dur <= 1.6 then return end -- only the GCD
    pcall(cd.SetCooldown, cd, start, dur)
  end
end

local function ApplySlotCooldown(cd, slot)
  if GetInventoryItemCooldownDuration and cd.SetCooldownFromDurationObject then
    local ok, duration = pcall(GetInventoryItemCooldownDuration, "player", slot)
    if ok and duration and pcall(cd.SetCooldownFromDurationObject, cd, duration, true) then return end
  end
  local ok, start, dur = pcall(GetInventoryItemCooldown, "player", slot)
  if ok and start and dur then pcall(cd.SetCooldown, cd, start, dur) end
end

local function UpdateCds()
  for i = 1, cdCells.count or 0 do
    local cell = cdCells[i]
    if cell.spell then ApplySpellCooldown(cell.cd, cell.spell) else ApplySlotCooldown(cell.cd, cell.slot) end
  end
end

---------------------------------------------------------------------------------------------------------
-- Proc alert
---------------------------------------------------------------------------------------------------------
local procCells = {}

local procSignature
local function BuildProcs()
  local size = db.size.proc
  local parts = { tostring(size) }
  for _, entry in ipairs(db.procs) do parts[#parts + 1] = entry.label .. "=" .. table.concat(entry.ids, "/") end
  local signature = table.concat(parts, ";")
  if signature == procSignature then return end
  procSignature = signature
  for _, cell in ipairs(procCells) do
    ReleaseContainer(cell.container)
    cell:Hide()
  end
  wipe(procCells)
  anchors.proc:SetSize(size, size)
  for _, entry in ipairs(db.procs) do
    local cell = CreateFrame("Frame", nil, anchors.proc)
    cell:SetAllPoints(anchors.proc)
    cell.container = CreateAuraSlot(cell, "player", "HELPFUL", entry.ids, function(button, owner)
      DecorateLive(button, owner, { border = { 1, 0.8, 0.1 }, borderSize = 3, fontSize = math.floor(size / 2.6),
        label = entry.label, labelSize = math.floor(size / 3.5), glow = true })
    end)
    procCells[#procCells + 1] = cell
  end
  -- Sample shown only in edit mode.
  if not anchors.proc.preview then
    local preview = anchors.proc:CreateTexture(nil, "ARTWORK")
    preview:SetAllPoints()
    preview:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    preview:SetTexture(SpellIcon(686))
    preview:Hide()
    anchors.proc.preview = preview
  end
end

---------------------------------------------------------------------------------------------------------
-- GCD bar
---------------------------------------------------------------------------------------------------------
local gcd = {}

local function BuildGcd()
  local anchor = anchors.gcd
  anchor:SetSize(db.gcdWidth, 8)
  if gcd.luaBar then return end
  local bg = anchor:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.6)
  AddBorder(anchor, 1, 0, 0, 0, 1)
  local function MakeBar()
    local bar = CreateFrame("StatusBar", nil, anchor)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMRIGHT", -1, 1)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.58, 0.51, 0.79)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    return bar
  end
  gcd.luaBar = MakeBar()
  if gcd.luaBar.SetTimerDuration and Enum.StatusBarTimerDirection then
    gcd.nativeBar = MakeBar()
    gcd.nativeBar:SetAlpha(0)
  end
  gcd.luaBar:SetScript("OnUpdate", function(bar)
    if not gcd.start then return end
    local remaining = gcd.start + gcd.duration - GetTime()
    if remaining <= 0 then
      gcd.start = nil
      bar:SetValue(0)
    else
      bar:SetMinMaxValues(0, gcd.duration)
      bar:SetValue(remaining)
    end
  end)
end

local function UpdateGcd()
  if not gcd.luaBar then return end
  local info, spellID
  for _, id in ipairs(GCD_SPELLS) do
    if C_Spell and C_Spell.GetSpellCooldown then
      local ok, result = pcall(C_Spell.GetSpellCooldown, id)
      if ok and type(result) == "table" then info, spellID = result, id break end
    end
  end
  if info and not IsSecret(info.startTime, info.duration) then
    gcd.luaBar:SetAlpha(1)
    if gcd.nativeBar then gcd.nativeBar:SetAlpha(0) end
    if info.duration and info.duration > 0 and info.duration <= 2 then
      gcd.start, gcd.duration = info.startTime, info.duration
    end
    return
  end
  if gcd.nativeBar and spellID then
    local ok, duration = pcall(C_Spell.GetSpellCooldownDuration, spellID)
    if ok and duration and pcall(gcd.nativeBar.SetTimerDuration, gcd.nativeBar, duration,
      Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or nil,
      Enum.StatusBarTimerDirection.RemainingTime) then
      gcd.nativeBar:SetAlpha(1)
      gcd.luaBar:SetAlpha(0)
    end
  end
end

---------------------------------------------------------------------------------------------------------
-- Range plate
---------------------------------------------------------------------------------------------------------
-- Hostile spells whose range is checked; one chip per distinct range, first known spell of a range is used.
local RANGE_SPELLS = {
  { 686, 695, 705, 1088, 1106, 7641, 11659, 11660, 11661, 25307 },  -- Shadow Bolt
  { 172, 6222, 6223, 7648, 11671, 11672, 25311 },                   -- Corruption
  { 348, 707, 1094, 2941, 11665, 11667, 11668, 25309 },             -- Immolate
  { 412758, 1293812, 1293813 },                                     -- Incinerate
  { 5676, 17919, 17920, 17921, 17922, 17923 },                      -- Searing Pain
  { 6789, 17925, 17926 },                                           -- Death Coil
  { 5782, 6213, 6215 },                                             -- Fear
  { 689, 699, 709, 7651, 11699, 11700 },                            -- Drain Life
  { 1120, 8288, 8289, 11675 },                                      -- Drain Soul
  { 17877, 18867, 18868, 18869, 18870, 18871 },                     -- Shadowburn
  { 17962, 18930, 18931, 18932, 1293817, 1293818 },                 -- Conflagrate
  { 710, 18647 },                                                   -- Banish
}

local rangeChips = {}
local rangeSignature

local function SpellMaxRange(spellID)
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
    if ok and type(info) == "table" and type(info.maxRange) == "number" and not IsSecret(info.maxRange) then
      return info.maxRange
    end
  elseif GetSpellInfo then
    local ok, _, _, _, _, _, maxRange = pcall(GetSpellInfo, spellID)
    if ok and type(maxRange) == "number" and not IsSecret(maxRange) then return maxRange end
  end
end

local function CreateRangeChip(size)
  local chip = CreateFrame("Frame", nil, anchors.range)
  local bg = chip:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.85)
  chip.icon = chip:CreateTexture(nil, "ARTWORK")
  chip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  -- Two overlays: the game may hand back a secret in-range answer, which can only drive alpha.
  chip.inside = CreateFrame("Frame", nil, chip)
  chip.inside:SetAllPoints()
  local green = chip.inside:CreateTexture(nil, "ARTWORK")
  green:SetAllPoints()
  green:SetColorTexture(0.1, 0.9, 0.2, 0.30)
  AddBorder(chip.inside, 2, 0.2, 1, 0.3, 1)
  chip.outside = CreateFrame("Frame", nil, chip)
  chip.outside:SetAllPoints()
  local red = chip.outside:CreateTexture(nil, "ARTWORK")
  red:SetAllPoints()
  red:SetColorTexture(0.9, 0.05, 0.05, 0.45)
  AddBorder(chip.outside, 2, 1, 0.1, 0.1, 1)
  chip.inside:SetFrameLevel(chip:GetFrameLevel() + 1)
  chip.outside:SetFrameLevel(chip:GetFrameLevel() + 1)
  chip.textHolder = CreateFrame("Frame", nil, chip)
  chip.textHolder:SetAllPoints()
  chip.textHolder:SetFrameLevel(chip:GetFrameLevel() + 3)
  chip.text = chip.textHolder:CreateFontString(nil, "OVERLAY")
  return chip
end

local function BuildRange()
  local size = db.size.range
  local byRange, order = {}, {}
  if not db.disabled.range then
    for _, ranks in ipairs(RANGE_SPELLS) do
      local id = KnownRank(ranks)
      local maxRange = id and SpellMaxRange(id)
      if maxRange and maxRange > 0 then
        local yards = math.floor(maxRange + 0.5)
        if not byRange[yards] then
          byRange[yards] = id
          order[#order + 1] = yards
        end
      end
    end
  end
  table.sort(order)
  local parts = { tostring(size) }
  for _, yards in ipairs(order) do parts[#parts + 1] = yards .. "=" .. byRange[yards] end
  local signature = table.concat(parts, ",")
  if signature == rangeSignature then return end
  rangeSignature = signature
  for _, chip in ipairs(rangeChips) do chip:Hide() end
  local width = size * 2 + 6
  for i, yards in ipairs(order) do
    local chip = rangeChips[i] or CreateRangeChip(size)
    rangeChips[i] = chip
    chip:SetSize(width, size)
    chip:ClearAllPoints()
    chip:SetPoint("LEFT", anchors.range, "LEFT", (i - 1) * (width + 3), 0)
    chip.icon:SetSize(size - 4, size - 4)
    chip.icon:ClearAllPoints()
    chip.icon:SetPoint("LEFT", 2, 0)
    chip.icon:SetTexture(SpellIcon(byRange[yards]))
    chip.text:SetFont(STANDARD_TEXT_FONT, math.max(9, math.floor(size * 0.55)), "OUTLINE")
    chip.text:ClearAllPoints()
    chip.text:SetPoint("LEFT", chip.icon, "RIGHT", 3, 0)
    chip.text:SetText(yards .. "y")
    chip.spell = byRange[yards]
    chip:Show()
  end
  rangeChips.count = #order
  anchors.range:SetSize(math.max(#order * (width + 3) - 3, width), size)
end

local function SetChipState(chip, inRange)
  if IsSecret(inRange) then
    local okIn = pcall(chip.inside.SetAlphaFromBoolean, chip.inside, inRange, 1, 0)
    local okOut = pcall(chip.outside.SetAlphaFromBoolean, chip.outside, inRange, 0, 1)
    if okIn and okOut then return end
    inRange = nil
  end
  if inRange == nil then
    chip.inside:SetAlpha(0)
    chip.outside:SetAlpha(0)
  else
    chip.inside:SetAlpha(inRange and 1 or 0)
    chip.outside:SetAlpha(inRange and 0 or 1)
  end
end

local function UpdateRange()
  local query = C_Spell and C_Spell.IsSpellInRange
  for i = 1, rangeChips.count or 0 do
    local chip = rangeChips[i]
    local result
    if query then
      local ok, value = pcall(query, chip.spell, "target")
      if ok then result = value end
    elseif IsSpellInRange then
      local ok, value = pcall(IsSpellInRange, SpellName(chip.spell), "target")
      if ok and not IsSecret(value) and value ~= nil then result = value == 1 elseif ok then result = value end
    end
    if not IsSecret(result) and type(result) == "number" then result = result == 1 end
    SetChipState(chip, result)
  end
end

---------------------------------------------------------------------------------------------------------
-- Mana bar
---------------------------------------------------------------------------------------------------------
local mana = {}
local MANA = (Enum.PowerType and Enum.PowerType.Mana) or 0

local function BuildMana()
  local anchor = anchors.mana
  anchor:SetSize(db.manaWidth, 16)
  if mana.bar then return end
  local bg = anchor:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.7)
  AddBorder(anchor, 1, 0, 0, 0, 1)
  local bar = CreateFrame("StatusBar", nil, anchor)
  bar:SetPoint("TOPLEFT", 1, -1)
  bar:SetPoint("BOTTOMRIGHT", -1, 1)
  bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  bar:SetStatusBarColor(0.15, 0.4, 1)
  bar:SetMinMaxValues(0, 1)
  local holder = CreateFrame("Frame", nil, anchor)
  holder:SetAllPoints()
  holder:SetFrameLevel(bar:GetFrameLevel() + 2)
  local text = holder:CreateFontString(nil, "OVERLAY")
  text:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
  text:SetPoint("CENTER")
  mana.bar, mana.text = bar, text
end

-- Values may be secret in combat: they then go straight to the widgets, which can show them.
local function UpdateMana()
  if not mana.bar then return end
  local okCur, current = pcall(UnitPower, "player", MANA)
  local okMax, maximum = pcall(UnitPowerMax, "player", MANA)
  if not (okCur and okMax) then return end
  pcall(mana.bar.SetMinMaxValues, mana.bar, 0, maximum)
  pcall(mana.bar.SetValue, mana.bar, current)
  if not IsSecret(current, maximum) then
    if type(maximum) == "number" and maximum > 0 then
      mana.text:SetFormattedText("%d%%", math.floor(current / maximum * 100 + 0.5))
    else
      mana.text:SetText("")
    end
    return
  end
  if UnitPowerPercent then
    local curve = CurveConstants and CurveConstants.ScaleTo100
    local ok, percent = pcall(UnitPowerPercent, "player", MANA, false, curve)
    if ok and percent ~= nil and pcall(mana.text.SetFormattedText, mana.text, "%.0f%%", percent) then return end
  end
  mana.text:SetText("")
end

---------------------------------------------------------------------------------------------------------
-- Soulstone plate (secure buttons: set up only out of combat)
---------------------------------------------------------------------------------------------------------
local CREATE_SOULSTONE = { 693, 20752, 20755, 20756, 20757 }
-- Stone made by each rank of Create Soulstone (Minor, Lesser, normal, Greater, Major).
local SOULSTONE_ITEMS = { 5232, 16892, 16893, 16895, 16896 }

local soul = {}

local function ItemCount(itemID)
  local getter = (C_Item and C_Item.GetItemCount) or GetItemCount
  local ok, count = SafeCall(getter, itemID)
  if ok then return count end
end

local function ItemIcon(itemID)
  local getter = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  local ok, icon = SafeCall(getter, itemID)
  if ok and icon and not IsSecret(icon) then return icon end
  return 134336
end

-- Best stone in the bags, else the one the highest known rank makes.
local function PickSoulstone(createRank)
  for i = #SOULSTONE_ITEMS, 1, -1 do
    local count = ItemCount(SOULSTONE_ITEMS[i])
    if type(count) == "number" and not IsSecret(count) and count > 0 then return SOULSTONE_ITEMS[i] end
  end
  for i, id in ipairs(CREATE_SOULSTONE) do
    if id == createRank then return SOULSTONE_ITEMS[i] end
  end
  return SOULSTONE_ITEMS[#SOULSTONE_ITEMS]
end

local function CreateSoulButton(name, size)
  local button = CreateFrame("Button", name, anchors.soul, "SecureActionButtonTemplate")
  button:SetSize(size, size)
  button:RegisterForClicks("AnyUp", "AnyDown")
  local bg = button:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.85)
  button.icon = AddIcon(button)
  AddBorder(button, 1, 0.58, 0.51, 0.79, 1)
  local highlight = button:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetAllPoints()
  highlight:SetColorTexture(1, 1, 1, 0.15)
  button.cd = AddCooldown(button, true, math.floor(size / 2.6))
  local holder = CreateFrame("Frame", nil, button)
  holder:SetAllPoints()
  holder:SetFrameLevel(button.cd:GetFrameLevel() + 2)
  button.count = holder:CreateFontString(nil, "OVERLAY")
  button.count:SetFont(STANDARD_TEXT_FONT, math.max(9, math.floor(size / 3)), "OUTLINE")
  button.count:SetPoint("BOTTOMRIGHT", -2, 2)
  button.label = holder:CreateFontString(nil, "OVERLAY")
  button.label:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 4)), "OUTLINE")
  button.label:SetPoint("TOP", button, "BOTTOM", 0, -2)
  button.label:SetTextColor(0.8, 0.7, 1)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.tipSpell then pcall(GameTooltip.SetSpellByID, GameTooltip, self.tipSpell) end
    if self.tipItem then pcall(GameTooltip.SetItemByID, GameTooltip, self.tipItem) end
    GameTooltip:AddLine(self.tipHint, 0.6, 0.9, 0.6)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return button
end

local function BuildSoul()
  local createRank = KnownRank(CREATE_SOULSTONE)
  local enabled = createRank and not db.disabled.soul
  local size = db.size.soul
  if not soul.create then
    soul.create = CreateSoulButton("ForeverLockSoulCreate", size)
    soul.use = CreateSoulButton("ForeverLockSoulUse", size)
  end
  local create, use = soul.create, soul.use
  for _, button in ipairs({ create, use }) do
    button:SetSize(size, size)
    button:EnableMouse(enabled and true or false)
    button:SetShown(enabled and true or false)
  end
  create:ClearAllPoints()
  create:SetPoint("LEFT", anchors.soul, "LEFT", 0, 0)
  use:ClearAllPoints()
  use:SetPoint("LEFT", create, "RIGHT", 4, 0)
  anchors.soul:SetSize(size * 2 + 4, size)
  soul.enabled = enabled
  if not enabled then return end

  local itemID = PickSoulstone(createRank)
  soul.item = itemID
  create:SetAttribute("type", "spell")
  create:SetAttribute("spell", SpellName(createRank))
  create.icon:SetTexture(SpellIcon(createRank))
  create.tipSpell, create.tipItem, create.tipHint = createRank, nil, "Click: create a Soulstone"
  create.label:SetText("CREATE")

  use:SetAttribute("type", "macro")
  use:SetAttribute("macrotext", ("/use [@target,help,nodead][@player] item:%d"):format(itemID))
  use.icon:SetTexture(ItemIcon(itemID))
  use.tipSpell, use.tipItem, use.tipHint = nil, itemID, "Click: Soulstone on your friendly target, else on yourself"
  use.label:SetText("USE")
end

local function UpdateSoul()
  if not (soul.enabled and soul.item) then return end
  local count = ItemCount(soul.item)
  if not IsSecret(count) and type(count) == "number" then
    soul.use.count:SetText(count > 0 and count or "")
    soul.use.icon:SetDesaturated(count == 0)
  else
    pcall(soul.use.count.SetText, soul.use.count, count)
  end
  local getter = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown) or GetItemCooldown
  local ok, start, duration = SafeCall(getter, soul.item)
  if ok and start and duration then pcall(soul.use.cd.SetCooldown, soul.use.cd, start, duration) end
end

-- Bag contents changed: pick the stone again (out of combat only, the buttons are secure).
local function SoulBagsChanged()
  if not soul.enabled then return end
  if InCombatLockdown() then
    soul.dirty = true
  else
    local createRank = KnownRank(CREATE_SOULSTONE)
    if createRank and PickSoulstone(createRank) ~= soul.item then BuildSoul() end
  end
  UpdateSoul()
end

---------------------------------------------------------------------------------------------------------
-- Visibility (alpha only, so nothing is shown/hidden in combat)
---------------------------------------------------------------------------------------------------------
local function TargetIsEnemy()
  local ok, exists = pcall(UnitExists, "target")
  if not ok or IsSecret(exists) then return true end
  if not exists then return false end
  local okAttack, canAttack = pcall(UnitCanAttack, "player", "target")
  if okAttack and not IsSecret(canAttack) and canAttack == false then return false end
  local okDead, dead = pcall(UnitIsDead, "target")
  if okDead and not IsSecret(dead) and dead == true then return false end
  return true
end

local function UpdateVisibility()
  local combat = InCombatLockdown()
  local enemy = TargetIsEnemy()
  anchors.dots:SetAlpha((editing or db.alwaysShow or enemy) and 1 or 0)
  anchors.range:SetAlpha((editing or db.alwaysShow or enemy) and 1 or 0)
  anchors.cds:SetAlpha((editing or db.alwaysShow or db.alwaysCds or combat or enemy) and 1 or 0)
  anchors.gcd:SetAlpha((editing or db.alwaysShow or combat) and 1 or 0)
  anchors.mana:SetAlpha((not db.disabled.mana and (editing or db.alwaysShow or db.alwaysMana or combat or enemy)) and 1 or 0)
  anchors.proc:SetAlpha(1)
end

---------------------------------------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------------------------------------
local pendingBuild, buildQueued = false, false

local function Build()
  if InCombatLockdown() then pendingBuild = true return end
  pendingBuild = false
  local spec = BuildDots()
  BuildCds()
  BuildProcs()
  BuildRange()
  BuildGcd()
  BuildMana()
  BuildSoul()
  for key in pairs(anchors) do ApplyPosition(key) end
  UpdateMana()
  UpdateSoul()
  UpdateCds()
  UpdateGcd()
  UpdateVisibility()
  FL.spec = spec
end

local function QueueBuild()
  if buildQueued then return end
  buildQueued = true
  C_Timer.After(1, function()
    buildQueued = false
    Build()
  end)
end

---------------------------------------------------------------------------------------------------------
-- Edit mode
---------------------------------------------------------------------------------------------------------
local function SetEditing(on)
  editing = on and true or false
  for _, frame in pairs(anchors) do frame.mover:SetShown(editing) end
  if anchors.proc.preview then anchors.proc.preview:SetShown(editing) end
  UpdateVisibility()
end

local function HookEditMode()
  if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", function() SetEditing(true) end, FL)
    EventRegistry:RegisterCallback("EditMode.Exit", function() SetEditing(false) end, FL)
  end
  if EditModeManagerFrame then
    EditModeManagerFrame:HookScript("OnHide", function() if editing then SetEditing(false) end end)
  end
end

---------------------------------------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------------------------------------
local function PrintAuras()
  if InCombatLockdown() then Print("use /fl ids out of combat") return end
  local function Dump(unit, filter, title)
    Print(title .. ":")
    for i = 1, 40 do
      local aura
      if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
        aura = ok and data
      end
      if not aura then break end
      if not IsSecret(aura.name, aura.spellId) then
        Print(("   %s  (ID %s)"):format(tostring(aura.name), tostring(aura.spellId)))
      end
    end
  end
  Dump("player", "HELPFUL", "your buffs")
  Dump("target", "HARMFUL|PLAYER", "your debuffs on target")
end

local function Help()
  Print("commands:")
  Print("  /fl  - open the settings window, /fl help - this list")
  Print("  /fl move  - unlock / lock frames (also in Edit Mode)")
  Print("  /fl spec auto|aff|demo|destro  - DoT set (now: " .. tostring(FL.spec) .. ", setting: " .. db.spec .. ")")
  Print("  /fl toggle curse|bane|corruption|siphon|immolate|amplify|deathcoil|feldom|howl|shadowburn|conflag|shadowward|racials|trinkets|range|mana|soul")
  Print("  /fl scale dots|cds|proc|gcd|range|mana|soul <0.5-3>")
  Print("  /fl size dots|cds|proc|range|soul <pixels>")
  Print("  /fl always  - always show plates (also without target)")
  Print("  /fl proc add <spellID> <LABEL> | /fl proc del <spellID> | /fl proc list")
  Print("  /fl ids  - print your buffs and your debuffs on target with spell IDs (out of combat)")
  Print("  /fl reset  - reset positions and settings")
end

SLASH_FOREVERLOCK1 = "/fl"
SLASH_FOREVERLOCK2 = "/foreverlock"
SlashCmdList.FOREVERLOCK = function(msg)
  local args = {}
  for word in (msg or ""):gmatch("%S+") do args[#args + 1] = word end
  local cmd = (args[1] or ""):lower()
  if cmd == "move" or cmd == "unlock" or cmd == "lock" then
    SetEditing(not editing)
    Print(editing and "frames unlocked, drag them; /fl move again to lock" or "frames locked")
  elseif cmd == "spec" and args[2] then
    local spec = args[2]:lower()
    if spec == "auto" or SPEC_DOTS[spec] then db.spec = spec ; Build() ; Print("DoT set: " .. FL.spec)
    else Print("use auto, aff, demo or destro") end
  elseif cmd == "toggle" and args[2] then
    local key = args[2]:lower()
    db.disabled[key] = not db.disabled[key] or nil
    Build()
    Print(key .. (db.disabled[key] and " off" or " on"))
  elseif (cmd == "scale" or cmd == "size") and args[2] and tonumber(args[3]) then
    local key, value = args[2]:lower(), tonumber(args[3])
    if cmd == "scale" and db.scale[key] then db.scale[key] = math.min(3, math.max(0.5, value))
    elseif cmd == "size" and db.size[key] then db.size[key] = math.min(120, math.max(16, value))
    else Print("unknown frame " .. key) return end
    Build()
  elseif cmd == "always" then
    db.alwaysShow = not db.alwaysShow
    UpdateVisibility()
    Print("always show: " .. (db.alwaysShow and "on" or "off"))
  elseif cmd == "proc" then
    local sub, id = (args[2] or ""):lower(), tonumber(args[3])
    if sub == "add" and id then
      db.procs[#db.procs + 1] = { ids = { id }, label = args[4] and table.concat(args, " ", 4):upper() or SpellName(id):upper() }
      Build()
      Print("proc added: " .. SpellName(id))
    elseif sub == "del" and id then
      for i = #db.procs, 1, -1 do
        for _, pid in ipairs(db.procs[i].ids) do
          if pid == id then table.remove(db.procs, i) break end
        end
      end
      Build()
      Print("proc removed")
    else
      for _, entry in ipairs(db.procs) do Print(("  %s: %s"):format(entry.label, table.concat(entry.ids, ", "))) end
    end
  elseif cmd == "ids" then
    PrintAuras()
  elseif cmd == "reset" then
    FL.Reset()
    Print("reset")
  elseif cmd == "help" or not FL.ToggleUI then
    Help()
  else
    FL.ToggleUI()
  end
end

-- API for the settings window (ForeverLockUI.lua).
function FL.Reset()
  wipe(ForeverLockDB)
  CopyDefaults(DEFAULTS, ForeverLockDB)
  ForeverLockDB.procs = CopyTable(PROC_DEFAULTS)
  db = ForeverLockDB
  Build()
end
function FL.GetDB() return db end
FL.Build = Build
FL.Print = Print
FL.SpellName = SpellName
FL.SpellIcon = SpellIcon
FL.UpdateVisibility = function() if db then UpdateVisibility() end end
FL.SetEditing = SetEditing
FL.IsEditing = function() return editing end
FL.InCombatPending = function() return pendingBuild end

---------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------
local events = CreateFrame("Frame")
local function TryRegister(event, unit)
  if unit then pcall(events.RegisterUnitEvent, events, event, unit) else pcall(events.RegisterEvent, events, event) end
end

TryRegister("ADDON_LOADED")
TryRegister("PLAYER_LOGIN")
TryRegister("PLAYER_REGEN_ENABLED")
TryRegister("PLAYER_REGEN_DISABLED")
TryRegister("PLAYER_TARGET_CHANGED")
TryRegister("PLAYER_ENTERING_WORLD")
TryRegister("SPELL_UPDATE_COOLDOWN")
TryRegister("BAG_UPDATE_COOLDOWN")
TryRegister("BAG_UPDATE_DELAYED")
TryRegister("PLAYER_EQUIPMENT_CHANGED")
TryRegister("UNIT_SPELLCAST_START", "player")
TryRegister("UNIT_POWER_UPDATE", "player")
TryRegister("UNIT_POWER_FREQUENT", "player")
TryRegister("UNIT_MAXPOWER", "player")
TryRegister("UNIT_SPELLCAST_SUCCEEDED", "player")
for _, event in ipairs({ "SPELLS_CHANGED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
  "ACTIVE_TALENT_GROUP_CHANGED", "LEARNED_SPELL_IN_TAB", "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED" }) do
  TryRegister(event)
end

local throttle, ticks = 0, 0
events:SetScript("OnUpdate", function(_, elapsed)
  throttle = throttle + elapsed
  if throttle < 0.1 or not db then return end
  throttle = 0
  ticks = ticks + 1
  UpdateRange()
  if ticks % 3 == 0 then UpdateVisibility() end
end)

events:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON_NAME then return end
    ForeverLockDB = ForeverLockDB or {}
    CopyDefaults(DEFAULTS, ForeverLockDB)
    if type(ForeverLockDB.procs) ~= "table" then ForeverLockDB.procs = CopyTable(PROC_DEFAULTS) end
    db = ForeverLockDB
    CreateAnchor("dots", "missing DoTs")
    CreateAnchor("range", "range")
    CreateAnchor("cds", "cooldowns")
    CreateAnchor("gcd", "GCD")
    CreateAnchor("mana", "mana")
    CreateAnchor("soul", "soulstone")
    CreateAnchor("proc", "proc")
    for key in pairs(anchors) do ApplyPosition(key) end
    return
  end
  if not db then return end
  if event == "PLAYER_LOGIN" then
    HookEditMode()
    Build()
    Print("loaded, /fl opens the settings")
  elseif event == "PLAYER_REGEN_ENABLED" then
    if pendingBuild then Build() elseif soul.dirty then soul.dirty = nil ; SoulBagsChanged() end
    UpdateVisibility()
  elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
    RefreshTargetContainers()
    C_Timer.After(0, RefreshTargetContainers)
    UpdateVisibility()
  elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" then
    UpdateMana()
  elseif event == "PLAYER_REGEN_DISABLED" then
    UpdateVisibility()
  elseif event == "SPELL_UPDATE_COOLDOWN" or event == "BAG_UPDATE_COOLDOWN"
      or event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_SUCCEEDED" then
    UpdateGcd()
    UpdateCds()
    UpdateSoul()
    C_Timer.After(0, UpdateGcd)
  elseif event == "BAG_UPDATE_DELAYED" then
    SoulBagsChanged()
  else
    QueueBuild()
  end
end)
