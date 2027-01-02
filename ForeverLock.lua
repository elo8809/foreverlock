-- ForeverLock: warlock helper for WoW Forever.
--  * DoT plate: shows which of your DoTs/curses are MISSING on your target (red), live ones bright with timer.
--  * Cooldown plate: class cooldowns | racials | on-use trinkets, groups split by separators.
--  * Proc alert: big icon + glow while Nightfall (Shadow Trance) or other configured procs are up.
--  * GCD bar.
--  * Mana bar (blue, with %).
--  * Stone plate: Soulstone, Healthstone, Firestone, Spellstone. Left click uses, right click creates.
--  * Range plate: one chip per spell range you have (e.g. 20y / 30y / 36y), green in range, red out of range.
--  * Demon plate: one summon button per demon you know, with how many you can summon; active demon marked.
--  * DoT list: every enemy you put a DoT on gets a row with health and DoT timers, until it dies.
--  * Summon messages: Ritual of Summoning announces itself to your group/raid and whispers the target.
-- Every plate can be set to Always / In combat / Hidden, and single spells can be switched off.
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
-- Racials with a known ID. Other racials are found in the General spellbook tab.
local KNOWN_RACIALS = { 20589, 20594, 20600, 7744, 20580, 20572, 20554, 26297, 20549, 20577 }

local PROC_DEFAULTS = {
  { ids = { 17941, 449492 }, label = "NIGHTFALL" }, -- Shadow Trance: next Shadow Bolt is instant
}

local GCD_SPELLS = { 29515, 61304 }

-- Plates and their visibility modes: "always", "combat" (in combat or with an enemy
-- targeted), "hidden". The DoT and range plates also need an enemy target, see TARGET_PLATES.
local PLATES = { "dots", "range", "cds", "proc", "gcd", "mana", "hp", "soul", "pets", "dotlist" }

-- These hold clickable (secure) buttons: the game lets them move, show and hide only out of combat.
local SECURE_PLATES = { soul = true, pets = true }

local DEFAULTS = {
  spec = "auto",
  disabled = {},        -- dot cell keys, cd keys, stone_* and pet* keys switched off
  vis = { dots = "combat", range = "combat", cds = "combat", proc = "always", gcd = "combat",
          mana = "combat", hp = "combat", soul = "always", pets = "always", dotlist = "combat" },
  size = { dots = 38, cds = 32, proc = 72, range = 22, soul = 36, pets = 36, dotlist = 22 },
  scale = { dots = 1, cds = 1, proc = 1, gcd = 1, range = 1, mana = 1, hp = 1, soul = 1, pets = 1, dotlist = 1 },
  gcdWidth = 200,
  gcdHeight = 4,
  manaWidth = 200,
  hpWidth = 200,
  barHeight = 12,       -- health and mana bar
  dotlistMax = 20,      -- enemies kept in the DoT list
  dotlistWidth = 190,
  dotlistHeight = 250,
  dotlistBar = 7,       -- height of the health bars in the DoT list
  demonNpcs = {},       -- creature ID -> demon key, learned from summon casts
  -- Text above / below the stone and demon buttons.
  labels = { soulAbove = false, soulBelow = false, petsAbove = false, petsBelow = false },
  imbueEnchants = {},   -- weapon enchant ID -> "fire" / "spell", learned from USE clicks
  summon = {
    enabled = true,
    text = "Summoning %t - please click the portal!",
    whisper = true,
    whisperText = "Summoning you now, %t. Please accept!",
  },
  pos = {
    dots = { "CENTER", "CENTER", 0, -150 },
    cds  = { "CENTER", "CENTER", 0, -202 },
    range = { "CENTER", "CENTER", 0, -110 },
    mana = { "CENTER", "CENTER", 0, -250 },
    hp = { "CENTER", "CENTER", 0, -271 },
    soul = { "CENTER", "CENTER", 380, -195 },
    gcd  = { "CENTER", "CENTER", 0, -233 },
    proc = { "CENTER", "CENTER", 0, 140 },
    pets = { "CENTER", "CENTER", -330, -195 },
    dotlist = { "TOPLEFT", "CENTER", -640, 150 },
  },
}

-- Settings from 1.7 and older: "always show" flags and on/off switches become visibility modes.
local function MigrateSettings(saved)
  if saved.visVersion then return end
  saved.visVersion = 1
  saved.vis = saved.vis or {}
  local off = saved.disabled or {}
  if saved.alwaysShow then
    for _, key in ipairs(PLATES) do saved.vis[key] = "always" end
  end
  if saved.alwaysCds then saved.vis.cds = "always" end
  if saved.alwaysMana then saved.vis.mana = "always" end
  for old, plate in pairs({ range = "range", mana = "mana", soul = "soul" }) do
    if off[old] then saved.vis[plate] = "hidden" ; off[old] = nil end
  end
  saved.alwaysShow, saved.alwaysCds, saved.alwaysMana = nil, nil, nil
end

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

-- Offsets count in the plate's own scale: convert them, so that a plate grows in place and does not wander off.
local function SetScale(key, value)
  local p, old = db.pos[key], db.scale[key] or 1
  p[3], p[4] = p[3] * old / value, p[4] * old / value
  db.scale[key] = value
end

local function SavePosition(key)
  local frame = anchors[key]
  SafeCall(frame.SetUserPlaced, frame, false) -- ForeverLock stores positions itself, not the game's layout cache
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
    if SECURE_PLATES[key] and InCombatLockdown() then return end
    frame.moving = true
    frame:StartMoving()
  end)
  mover:SetScript("OnDragStop", function()
    if not frame.moving then return end
    frame.moving = nil
    frame:StopMovingOrSizing()
    SavePosition(key)
  end)
  -- Locking the frames (or entering combat) while one is being dragged must not leave it stuck to the mouse.
  mover:SetScript("OnHide", function()
    if frame.moving then mover:GetScript("OnDragStop")() end
    if frame.sizing and frame.StopSizingNow then frame.StopSizingNow() end
  end)
  mover:Hide()
  frame.mover = mover
  return frame
end

---------------------------------------------------------------------------------------------------------
-- Visual pieces
---------------------------------------------------------------------------------------------------------
-- Thin lines are sized in real screen pixels: one interface unit is several pixels on high-resolution
-- screens. Everything drawn with OnPixels is laid out again when the scale or the resolution changes.
local pixelLayouts = {}
local function PixelSize(frame)
  local okScreen, _, height = pcall(GetPhysicalScreenSize)
  local okScale, scale = pcall(frame.GetEffectiveScale, frame)
  if not (okScreen and okScale) or IsSecret(height, scale) or type(height) ~= "number" or type(scale) ~= "number"
    or height <= 0 or scale <= 0 then return 1 end
  return 768 / height / scale
end
local function OnPixels(frame, layout)
  pixelLayouts[#pixelLayouts + 1] = { frame = frame, layout = layout }
  layout(PixelSize(frame))
end
local function RefreshPixels()
  for _, entry in ipairs(pixelLayouts) do pcall(entry.layout, PixelSize(entry.frame)) end
end

-- size: border width in screen pixels.
local function AddBorder(frame, size, r, g, b, a, layer)
  local edges = {}
  for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local edge = frame:CreateTexture(nil, layer or "OVERLAY")
    edge:SetColorTexture(r, g, b, a or 1)
    if side == "TOP" or side == "BOTTOM" then
      edge:SetPoint(side .. "LEFT")
      edge:SetPoint(side .. "RIGHT")
    else
      edge:SetPoint("TOP" .. side)
      edge:SetPoint("BOTTOM" .. side)
    end
    edges[#edges + 1] = edge
  end
  OnPixels(frame, function(px)
    edges[1]:SetHeight(size * px)
    edges[2]:SetHeight(size * px)
    edges[3]:SetWidth(size * px)
    edges[4]:SetWidth(size * px)
  end)
  return edges
end

-- Shared look: dark violet panels with a thin edge, flat shaded bars, 1px icon borders.
local STYLE = {
  panel = { 0.055, 0.045, 0.085, 0.82 }, edge = { 0.22, 0.19, 0.31, 0.9 }, accent = { 0.58, 0.51, 0.79 },
  live = { 0.30, 0.90, 0.45 }, missing = { 0.90, 0.20, 0.22 }, gold = { 1, 0.82, 0.25 },
  hp = { 0.24, 0.72, 0.36 }, mana = { 0.20, 0.45, 0.95 }, enemy = { 0.74, 0.18, 0.24 },
}
local FLAT = "Interface\\Buttons\\WHITE8X8"
local PANEL_PAD, GAP = 3, 2 -- space between panel edge and buttons, and between buttons

local function AddPanel(frame, pad)
  local panel = { textures = {} }
  pad = pad or 0
  local function Texture(level, color)
    local tex = frame:CreateTexture(nil, "BACKGROUND", nil, level)
    tex:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    panel.textures[#panel.textures + 1] = tex
    return tex
  end
  local edge = Texture(-8, STYLE.edge)
  OnPixels(frame, function(px)
    edge:SetPoint("TOPLEFT", -pad - px, pad + px)
    edge:SetPoint("BOTTOMRIGHT", pad + px, -pad - px)
  end)
  -- Opaque base first, so the edge colour only shows as a 1px line around the panel.
  local base = Texture(-7, { STYLE.panel[1], STYLE.panel[2], STYLE.panel[3], 1 })
  base:SetPoint("TOPLEFT", -pad, pad)
  base:SetPoint("BOTTOMRIGHT", pad, -pad)
  for _, tex in ipairs(panel.textures) do tex:SetAlpha(STYLE.panel[4]) end
  function panel:SetShown(shown)
    for _, tex in ipairs(self.textures) do tex:SetShown(shown and true or false) end
  end
  return panel
end

-- Plates whose buttons sit on a common panel; the panel hides while the plate is empty.
local function PlatePanel(key, shown)
  local anchor = anchors[key]
  anchor.panel = anchor.panel or AddPanel(anchor, PANEL_PAD)
  anchor.panel:SetShown(shown)
end

-- Flat bar with a soft highlight on top and shade below.
local function StyleBar(bar, color)
  bar:SetStatusBarTexture(FLAT)
  bar:SetStatusBarColor(color[1], color[2], color[3])
  local shine = bar:CreateTexture(nil, "ARTWORK", nil, 2)
  shine:SetPoint("TOPLEFT")
  shine:SetPoint("BOTTOMRIGHT", bar, "RIGHT", 0, 0)
  shine:SetColorTexture(1, 1, 1, 0.10)
  local shade = bar:CreateTexture(nil, "ARTWORK", nil, 2)
  shade:SetPoint("BOTTOMLEFT")
  shade:SetPoint("BOTTOMRIGHT")
  shade:SetHeight(1)
  shade:SetColorTexture(0, 0, 0, 0.25)
end

local function AddIcon(frame, texture, layer)
  local icon = frame:CreateTexture(nil, layer or "ARTWORK")
  OnPixels(frame, function(px)
    icon:SetPoint("TOPLEFT", px, -px)
    icon:SetPoint("BOTTOMRIGHT", -px, px)
  end)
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
  OnPixels(frame, function(px)
    cd:SetPoint("TOPLEFT", px, -px)
    cd:SetPoint("BOTTOMRIGHT", -px, px)
  end)
  cd:SetDrawEdge(false)
  SafeCall(cd.SetDrawBling, cd, false)
  SafeCall(cd.SetHideCountdownNumbers, cd, not showNumbers)
  local numbers = cd.GetCountdownFontString and cd:GetCountdownFontString()
  if numbers then
    numbers:SetFont(STANDARD_TEXT_FONT, fontSize or 14, "OUTLINE")
  end
  return cd
end

local function SetCooldownFont(cd, fontSize)
  local numbers = cd.GetCountdownFontString and cd:GetCountdownFontString()
  if numbers then numbers:SetFont(STANDARD_TEXT_FONT, fontSize, "OUTLINE") end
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
  if unit then
    SafeCall(container.SetUnit, container, unit)
    SafeCall(container.SetEnabled, container, true)
  end
  return container
end

-- Points a container at another unit (or at nothing). Used by the DoT list, whose rows follow enemies.
local function SetContainerUnit(container, unit)
  if not container then return end
  SafeCall(container.SetEnabled, container, false)
  if unit then
    SafeCall(container.SetUnit, container, unit)
    SafeCall(container.SetEnabled, container, true)
    SafeCall(container.UpdateAllAuras, container)
  end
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
  AddBorder(button, opts.borderSize or 1, c[1], c[2], c[3], 1)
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
    local edges = AddBorder(glowFrame, 8, 1, 0.8, 0.1, 1, "OVERLAY")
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

local function CreateDotCell(key, def, size, parent, unit, compact)
  local cell = CreateFrame("Frame", nil, parent or anchors.dots)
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
  icon:SetVertexColor(0.95, 0.42, 0.42)
  AddBorder(cell, 1, STYLE.missing[1], STYLE.missing[2], STYLE.missing[3], 1)
  local glow = CreateFrame("Frame", nil, cell)
  glow:SetAllPoints()
  local glowTex = glow:CreateTexture(nil, "OVERLAY")
  glowTex:SetAllPoints()
  glowTex:SetColorTexture(1, 0, 0, 0.12)
  glowTex:SetBlendMode("ADD")
  if not compact then
    local label = cell:CreateFontString(nil, "OVERLAY")
    label:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 4)), "OUTLINE")
    label:SetPoint("BOTTOM", cell, "BOTTOM", 0, 3)
    label:SetTextColor(1, 0.3, 0.3)
    label:SetText(def.short)
  end

  if unit == nil and not compact then unit = "target" end
  local container, err = CreateAuraSlot(cell, unit, "HARMFUL|PLAYER", def.ids, function(button, owner)
    DecorateLive(button, owner, { border = STYLE.live, borderSize = 1,
      fontSize = math.max(9, math.floor(size / (compact and 1.9 or 2.6))), decay = true })
  end)
  if not container and not compact then Print("could not create the " .. def.short .. " tracker: " .. tostring(err)) end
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
  FL.dotKeys = keys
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
    x = x + size + GAP
    dotCells[#dotCells + 1] = cell
  end
  anchors.dots:SetSize(math.max(x - GAP, size), size)
  PlatePanel("dots", #keys > 0)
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

-- Right after login the game may not know an item yet: ask for it once, and build again when it arrives.
local waitingItems = {}
local function TrinketHasUse(slot)
  local itemID = GetInventoryItemID("player", slot)
  if not itemID then return nil end
  local getter = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  local ok, name, spellID = SafeCall(getter, itemID)
  if ok and (name or spellID) then return itemID end
  if waitingItems[itemID] == nil and C_Item and C_Item.RequestLoadItemDataByID then
    waitingItems[itemID] = true
    pcall(C_Item.RequestLoadItemDataByID, itemID)
  end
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
      line:SetSize(1, size)
      line:ClearAllPoints()
      line:SetPoint("LEFT", anchor, "LEFT", x + 2, 0)
      line:Show()
      x = x + 7
    end
    lastGroup = entry.group
    local cell = cells[i] or CreateCdCell(size, anchor)
    cells[i] = cell
    cell:SetSize(size, size)
    SetCooldownFont(cell.cd, math.floor(size / 2.4))
    cell:ClearAllPoints()
    cell:SetPoint("LEFT", anchor, "LEFT", x, 0)
    x = x + size + GAP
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
  anchor:SetSize(math.max(x - GAP, size), size)
  PlatePanel(key, #entries > 0)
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
  -- Side by side, so two procs at the same time don't cover each other.
  local step = size + 12
  anchors.proc:SetSize(math.max(#db.procs * step - 12, size), size)
  for i, entry in ipairs(db.procs) do
    local cell = CreateFrame("Frame", nil, anchors.proc)
    cell:SetSize(size, size)
    cell:SetPoint("LEFT", anchors.proc, "LEFT", (i - 1) * step, 0)
    cell.container = CreateAuraSlot(cell, "player", "HELPFUL", entry.ids, function(button, owner)
      DecorateLive(button, owner, { border = { 1, 0.8, 0.1 }, borderSize = 3, fontSize = math.floor(size / 2.6),
        label = entry.label, labelSize = math.floor(size / 3.5), glow = true })
    end)
    procCells[#procCells + 1] = cell
  end
  -- Sample shown only in edit mode.
  if not anchors.proc.preview then
    local preview = anchors.proc:CreateTexture(nil, "ARTWORK")
    preview:SetPoint("CENTER")
    preview:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    preview:SetTexture(SpellIcon(686))
    preview:Hide()
    anchors.proc.preview = preview
  end
  anchors.proc.preview:SetSize(size, size)
end

---------------------------------------------------------------------------------------------------------
-- GCD bar
---------------------------------------------------------------------------------------------------------
local gcd = {}

local function BuildGcd()
  local anchor = anchors.gcd
  anchor:SetSize(db.gcdWidth, db.gcdHeight)
  if gcd.luaBar then return end
  local bg = anchor:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0)
  AddPanel(anchor)
  local function MakeBar()
    local bar = CreateFrame("StatusBar", nil, anchor)
    bar:SetAllPoints()
    StyleBar(bar, STYLE.accent)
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
    elseif info.duration == 0 and gcd.start then -- cast cancelled: the game gives the GCD back
      gcd.start = nil
      gcd.luaBar:SetValue(0)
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
  green:SetColorTexture(0.1, 0.9, 0.2, 0.16)
  AddBorder(chip.inside, 1, STYLE.live[1], STYLE.live[2], STYLE.live[3], 1)
  chip.outside = CreateFrame("Frame", nil, chip)
  chip.outside:SetAllPoints()
  local red = chip.outside:CreateTexture(nil, "ARTWORK")
  red:SetAllPoints()
  red:SetColorTexture(0.9, 0.05, 0.05, 0.35)
  AddBorder(chip.outside, 1, STYLE.missing[1], STYLE.missing[2], STYLE.missing[3], 1)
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
    chip:SetPoint("LEFT", anchors.range, "LEFT", (i - 1) * (width + GAP), 0)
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
  anchors.range:SetSize(math.max(#order * (width + GAP) - GAP, width), size)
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
  anchor:SetSize(db.manaWidth, db.barHeight)
  if mana.bar then return end
  local bg = anchor:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0)
  AddPanel(anchor)
  local bar = CreateFrame("StatusBar", nil, anchor)
  bar:SetAllPoints()
  StyleBar(bar, STYLE.mana)
  bar:SetMinMaxValues(0, 1)
  local holder = CreateFrame("Frame", nil, anchor)
  holder:SetAllPoints()
  holder:SetFrameLevel(bar:GetFrameLevel() + 2)
  local text = holder:CreateFontString(nil, "OVERLAY")
  text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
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
    if ok and percent and pcall(mana.text.SetFormattedText, mana.text, "%.0f%%", percent) then return end
  end
  mana.text:SetText("")
end

---------------------------------------------------------------------------------------------------------
-- Health bar (same look as the mana bar, separate frame)
---------------------------------------------------------------------------------------------------------
local health = {}

local function BuildHealth()
  local anchor = anchors.hp
  anchor:SetSize(db.hpWidth, db.barHeight)
  if health.bar then return end
  local bg = anchor:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0)
  AddPanel(anchor)
  local bar = CreateFrame("StatusBar", nil, anchor)
  bar:SetAllPoints()
  StyleBar(bar, STYLE.hp)
  bar:SetMinMaxValues(0, 1)
  local holder = CreateFrame("Frame", nil, anchor)
  holder:SetAllPoints()
  holder:SetFrameLevel(bar:GetFrameLevel() + 2)
  local text = holder:CreateFontString(nil, "OVERLAY")
  text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
  text:SetPoint("CENTER")
  health.bar, health.text = bar, text
end

-- Values may be secret in combat: they then go straight to the widgets, which can show them.
local function UpdateHealth()
  if not health.bar then return end
  local okCur, current = pcall(UnitHealth, "player")
  local okMax, maximum = pcall(UnitHealthMax, "player")
  if not (okCur and okMax) then return end
  pcall(health.bar.SetMinMaxValues, health.bar, 0, maximum)
  pcall(health.bar.SetValue, health.bar, current)
  if not IsSecret(current, maximum) then
    if type(maximum) == "number" and maximum > 0 then
      health.text:SetFormattedText("%d%%", math.floor(current / maximum * 100 + 0.5))
    else
      health.text:SetText("")
    end
    return
  end
  if UnitHealthPercent then
    local curve = CurveConstants and CurveConstants.ScaleTo100
    local ok, percent = pcall(UnitHealthPercent, "player", false, curve)
    if ok and percent and pcall(health.text.SetFormattedText, health.text, "%.0f%%", percent) then return end
  end
  health.text:SetText("")
end

---------------------------------------------------------------------------------------------------------
-- Stone plate (secure buttons: set up only out of combat). Each stone: CREATE button | USE button.
---------------------------------------------------------------------------------------------------------
-- items: { itemID, rank }. base: the plain-named stone, whose (localized) name finds stones with other IDs.
local STONES = {
  { key = "soul", label = "SOUL", create = { 693, 20752, 20755, 20756, 20757 }, base = 16893, target = true,
    items = { { 5232, 1 }, { 16892, 2 }, { 16893, 3 }, { 16895, 4 }, { 16896, 5 } },
    hint = "Click: Soulstone on your friendly target, else on yourself" },
  { key = "health", label = "HEALTH", create = { 6201, 6202, 5699, 11729, 11730 }, base = 5509,
    items = { { 5512, 1 }, { 19004, 1 }, { 19005, 1 }, { 5511, 2 }, { 19006, 2 }, { 19007, 2 },
              { 5509, 3 }, { 19008, 3 }, { 19009, 3 }, { 5510, 4 }, { 19010, 4 }, { 19011, 4 },
              { 9421, 5 }, { 19012, 5 }, { 19013, 5 } },
    hint = "Click: eat a Healthstone" },
  { key = "fire", label = "FIRE", create = { 6366, 17951, 17952, 17953 }, base = 13699, imbue = true,
    items = { { 1254, 1 }, { 13699, 2 }, { 13700, 3 }, { 13701, 4 } },
    hint = "Click: apply the Firestone to your equipped main-hand weapon" },
  { key = "spell", label = "SPELL", create = { 2362, 17727, 17728 }, base = 5522, imbue = true,
    items = { { 5522, 1 }, { 13602, 2 }, { 13603, 3 } },
    hint = "Click: apply the Spellstone to your equipped main-hand weapon" },
}

local stones = { groups = {}, separators = {} }
FL.stones = stones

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

local function ItemName(itemID)
  local getter = (C_Item and C_Item.GetItemNameByID) or GetItemInfo
  local ok, name = SafeCall(getter, itemID)
  if ok and type(name) == "string" and not IsSecret(name) then return name end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
end

-- All item IDs in the bags (bags 0-4).
local function BagItems()
  local found = {}
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local itemAt = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
  if not (numSlots and itemAt) then return found end
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local ok, slots = pcall(numSlots, bag)
    for slot = 1, (ok and tonumber(slots) or 0) do
      local okItem, itemID = pcall(itemAt, bag, slot)
      if okItem and type(itemID) == "number" and not IsSecret(itemID) then found[itemID] = true end
    end
  end
  return found
end

-- Best stone of this kind in the bags (known ID first, then by name), else the one the best known rank makes.
local function PickStone(def, bag, createRank)
  local best, bestRank
  for _, entry in ipairs(def.items) do
    if bag[entry[1]] and (not bestRank or entry[2] > bestRank) then best, bestRank = entry[1], entry[2] end
  end
  if best then return best, true end
  local keyword = ItemName(def.base)
  if keyword then
    for itemID in pairs(bag) do
      local name = ItemName(itemID)
      if name and name:find(keyword, 1, true) then return itemID, true end
    end
  end
  if createRank then
    local rankIndex
    for i, id in ipairs(def.create) do if id == createRank then rankIndex = i end end
    for _, entry in ipairs(def.items) do
      if entry[2] == rankIndex then return entry[1], false end
    end
  end
  return def.items[#def.items][1], false
end

local function UseMacro(def, itemID)
  if def.target then return ("/use [@target,help,nodead][@player] item:%d"):format(itemID) end
  if def.imbue then return ("/use item:%d\n/use 16"):format(itemID) end
  return ("/use item:%d"):format(itemID)
end

-- Buttons are reused when the size changes: their texts have to follow.
local function SizeStoneButton(button, size)
  button:SetSize(size, size)
  SetCooldownFont(button.cd, math.floor(size / 2.6))
  button.count:SetFont(STANDARD_TEXT_FONT, math.max(9, math.floor(size / 3)), "OUTLINE")
  button.timer:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 3.5)), "OUTLINE")
  button.label:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 4)), "OUTLINE")
end

local function CreateStoneButton(name, size, parent)
  local button = CreateFrame("Button", name, parent or anchors.soul, "SecureActionButtonTemplate")
  button:SetSize(size, size)
  button:RegisterForClicks("AnyUp", "AnyDown")
  local bg = button:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.85)
  button.icon = AddIcon(button)
  AddBorder(button, 1, 0, 0, 0, 1)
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
  button.timer = holder:CreateFontString(nil, "OVERLAY")
  button.timer:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 3.5)), "OUTLINE")
  button.timer:SetPoint("TOPLEFT", 2, -2)
  button.timer:SetTextColor(0.3, 1, 0.4)
  button.label = holder:CreateFontString(nil, "OVERLAY")
  button.label:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 4)), "OUTLINE")
  button.label:SetPoint("TOP", button, "BOTTOM", 0, -PANEL_PAD - 3)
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

local function StoneGroup(i, def, size)
  local group = stones.groups[i]
  if not group then
    group = {}
    group.create = CreateStoneButton("ForeverLockStoneCreate" .. def.key, size)
    group.use = CreateStoneButton("ForeverLockStoneUse" .. def.key, size)
    group.use.def = def
    -- A click only marks the stone as pending; it counts once the weapon really gets a new imbue.
    group.use:SetScript("PreClick", function(self)
      if self.def.imbue and db then FL.MarkImbuePending(self.def.key, self.item) end
    end)
    group.title = anchors.soul:CreateFontString(nil, "OVERLAY")
    group.title:SetTextColor(0.8, 0.7, 1)
    stones.groups[i] = group
  end
  group.title:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 4)), "OUTLINE")
  return group
end

local function StoneSeparator(index, size)
  local line = stones.separators[index]
  if not line then
    line = anchors.soul:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(STYLE.accent[1], STYLE.accent[2], STYLE.accent[3], 0.6)
    stones.separators[index] = line
  end
  line:SetSize(1, size)
  return line
end

local function BuildStones()
  local size = db.size.soul
  local bag = BagItems()
  local x, shownGroups = 0, 0
  for _, line in ipairs(stones.separators) do line:Hide() end
  for i, def in ipairs(STONES) do
    local group = StoneGroup(i, def, size)
    local create, use = group.create, group.use
    local createRank = KnownRank(def.create)
    local itemID, inBags = PickStone(def, bag, createRank)
    local enabled = not db.disabled["stone_" .. def.key] and (createRank or inBags) and true or false
    local showCreate = enabled and createRank and true or false
    SizeStoneButton(create, size)
    SizeStoneButton(use, size)
    create:EnableMouse(showCreate)
    create:SetShown(showCreate)
    use:EnableMouse(enabled)
    use:SetShown(enabled)
    group.title:SetShown(enabled and db.labels.soulAbove)
    create.label:SetShown(db.labels.soulBelow)
    use.label:SetShown(db.labels.soulBelow)
    use.item, use.enabled = itemID, enabled
    create.spell = showCreate and createRank or nil
    if enabled then
      if shownGroups > 0 then
        local line = StoneSeparator(shownGroups, size)
        line:ClearAllPoints()
        line:SetPoint("LEFT", anchors.soul, "LEFT", x + 2, 0)
        line:Show()
        x = x + 7
      end
      shownGroups = shownGroups + 1
      local groupStart = x
      if showCreate then
        create:ClearAllPoints()
        create:SetPoint("LEFT", anchors.soul, "LEFT", x, 0)
        x = x + size + GAP
        create:SetAttribute("type", "spell")
        create:SetAttribute("spell", SpellName(createRank))
        create.icon:SetTexture(SpellIcon(createRank))
        create.tipSpell, create.tipItem = createRank, nil
        create.tipHint = "Click: create a " .. def.label:sub(1, 1) .. def.label:sub(2):lower() .. "stone"
        create.label:SetText("CREATE")
      end
      use:ClearAllPoints()
      use:SetPoint("LEFT", anchors.soul, "LEFT", x, 0)
      x = x + size + GAP
      use:SetAttribute("type", "macro")
      use:SetAttribute("macrotext", UseMacro(def, itemID))
      use.icon:SetTexture(ItemIcon(itemID))
      use.tipSpell, use.tipItem, use.tipHint = nil, itemID, def.hint
      use.label:SetText("USE")
      group.title:ClearAllPoints()
      group.title:SetPoint("BOTTOM", anchors.soul, "TOPLEFT", (groupStart + x - GAP) / 2, PANEL_PAD + 3)
      group.title:SetText(def.label)
    end
  end
  anchors.soul:SetSize(math.max(x - GAP, size), size)
  PlatePanel("soul", shownGroups > 0)
end

-- Weapon imbue tracking for Firestone / Spellstone.
-- C_Item.GetWeaponEnchantInfo lists every enchant on a weapon (an oil and a stone are separate entries), but
-- does not say which item it came from. An enchant ID is matched to a stone by: a remembered ID, its icon,
-- a USE click followed by a new enchant, or the weapon tooltip. Anything else (oils) is never shown.
local MAIN_HAND = 16

-- List of { id, left (ms), icon }, or nil when the game gives no readable answer.
local function MainHandEnchants()
  if C_Item and C_Item.GetWeaponEnchantInfo then
    local ok, enchants = pcall(C_Item.GetWeaponEnchantInfo, (Enum.WeaponSlot and Enum.WeaponSlot.MainHand) or 0)
    if ok and type(enchants) == "table" and not IsSecret(enchants) then
      local list = {}
      local permanent = Enum.ItemEnchantType and Enum.ItemEnchantType.Permanent or 1
      for _, e in pairs(enchants) do
        if IsSecret(e.hasEnchant, e.timeLeft, e.enchantID, e.enchantType) then return nil end
        if e.hasEnchant and e.enchantType ~= permanent and type(e.timeLeft) == "number" and e.timeLeft > 0 then
          list[#list + 1] = { id = e.enchantID, left = e.timeLeft, icon = not IsSecret(e.enchantIconID) and e.enchantIconID or nil }
        end
      end
      return list
    end
  end
  if C_PaperDollInfo and C_PaperDollInfo.GetTemporaryEnchantmentInfo then
    local ok, info = pcall(C_PaperDollInfo.GetTemporaryEnchantmentInfo, MAIN_HAND)
    if ok then
      if info == nil then return {} end
      if IsSecret(info) or IsSecret(info.enchantID, info.remainingTimeMs) then return nil end
      return { { id = info.enchantID, left = info.remainingTimeMs } }
    end
  end
  if GetWeaponEnchantInfo then
    local ok, has, left, _, id = pcall(GetWeaponEnchantInfo)
    if not ok or IsSecret(has, left, id) then return nil end
    if has and type(left) == "number" and id then return { { id = id, left = left } } end
    return {}
  end
end

function FL.MarkImbuePending(key, itemID)
  local count = itemID and ItemCount(itemID)
  if IsSecret(count) or type(count) ~= "number" or count < 1 then return end
  -- The button reacts to mouse down and up: keep the first mark, the second must not overwrite it.
  local pending = stones.pending
  if pending and pending.key == key and GetTime() - pending.at < 3 then return end
  -- Without knowing what is on the weapon now, a later enchant could not be told apart from an old one.
  local enchants = MainHandEnchants()
  if not enchants then return end
  local before = {}
  for _, e in ipairs(enchants) do before[e.id] = e.left end
  stones.pending = { key = key, at = GetTime(), before = before }
end

local function CheckPendingImbue(enchants)
  local pending = stones.pending
  if not pending then return end
  if GetTime() - pending.at > 15 then stones.pending = nil return end
  for _, e in ipairs(enchants) do
    local before = pending.before[e.id]
    if not before or e.left > before + 2000 then
      db.imbueEnchants[e.id] = pending.key
      stones.pending = nil
      return
    end
  end
end

-- The weapon tooltip names the imbue in its own line; finds imbues applied before ForeverLock saw them.
local function TooltipImbueKey()
  if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then return end
  local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", MAIN_HAND)
  if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return end
  for _, def in ipairs(STONES) do
    local keyword = def.imbue and ItemName(def.base)
    if keyword then
      for i = 2, #data.lines do -- line 1 is the weapon's own name
        local text = data.lines[i] and data.lines[i].leftText
        if not IsSecret(text) and type(text) == "string" and text:find(keyword, 1, true) then return def.key end
      end
    end
  end
end

local function IconImbueKey(icon)
  if not icon then return end
  for _, def in ipairs(STONES) do
    if def.imbue then
      for _, entry in ipairs(def.items) do
        if ItemIcon(entry[1]) == icon then return def.key end
      end
    end
  end
end

-- Which stone's imbue is on the main hand now, and its time left in ms.
local function CurrentStoneImbue()
  local now = GetTime()
  local enchants = MainHandEnchants()
  if not enchants then
    -- No readable answer right now: count down from the last known end time.
    local last = stones.imbue
    if last and last.endsAt > now then return last.key, (last.endsAt - now) * 1000 end
    return nil
  end
  CheckPendingImbue(enchants)
  stones.imbue = nil
  local unknown
  for _, e in ipairs(enchants) do
    local key = db.imbueEnchants[e.id] or IconImbueKey(e.icon)
    if key then
      stones.imbue = { key = key, endsAt = now + e.left / 1000 }
      return key, e.left
    end
    unknown = e
  end
  -- Tooltip lookup only for a single unknown enchant, and not on every refresh.
  if unknown and #enchants == 1 and not InCombatLockdown() and now >= (stones.nextTooltip or 0) then
    stones.nextTooltip = now + 2
    local key = TooltipImbueKey()
    if key then
      db.imbueEnchants[unknown.id] = key
      stones.imbue = { key = key, endsAt = now + unknown.left / 1000 }
      return key, unknown.left
    end
  end
end

-- How many times a Create spell can be cast with the shards in the bags. The game's own reagent count is
-- used when it has one (works with any shard item), else the Soul Shard count (1 shard per stone).
local SOUL_SHARD = 6265
local function CreatableCount(spellID)
  local castCount = (C_Spell and C_Spell.GetSpellCastCount) or GetSpellCount
  if castCount then
    local ok, count = pcall(castCount, spellID)
    if ok and type(count) == "number" and not IsSecret(count) and count > 0 then return count end
  end
  local shards = ItemCount(SOUL_SHARD)
  if type(shards) == "number" and not IsSecret(shards) then return shards end
end

local function FormatImbue(ms)
  local seconds = math.max(0, math.floor(ms / 1000))
  if seconds >= 60 then return ("%dm"):format(math.ceil(seconds / 60)) end
  return ("%ds"):format(seconds)
end

local function UpdateStones()
  local imbueKey, imbueLeft = CurrentStoneImbue()
  local cooldownOf = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown) or GetItemCooldown
  for _, group in ipairs(stones.groups) do
    local button = group.use
    if button.enabled and button.item then
      local count = ItemCount(button.item)
      if not IsSecret(count) and type(count) == "number" then
        button.count:SetText(count > 0 and count or "")
        button.icon:SetDesaturated(count == 0)
      else
        pcall(button.count.SetText, button.count, count)
      end
      local ok, start, duration = SafeCall(cooldownOf, button.item)
      if ok and start and duration then pcall(button.cd.SetCooldown, button.cd, start, duration) end
      if button.def.imbue and imbueKey == button.def.key then
        button.timer:SetText(FormatImbue(imbueLeft))
        if imbueLeft < 60000 then button.timer:SetTextColor(1, 0.3, 0.2) else button.timer:SetTextColor(0.3, 1, 0.4) end
      else
        button.timer:SetText("")
      end
    end
    local create = group.create
    if create.spell then
      ApplySpellCooldown(create.cd, create.spell)
      local makeable = CreatableCount(create.spell)
      create.icon:SetDesaturated(makeable == 0)
      create.icon:SetAlpha(makeable == 0 and 0.5 or 1)
      if group.use.def.key == "health" and makeable then
        create.count:SetText(makeable)
        if makeable == 0 then create.count:SetTextColor(1, 0.3, 0.2) else create.count:SetTextColor(1, 1, 1) end
      else
        create.count:SetText("")
      end
    end
  end
end

-- Bag contents changed: pick the stones again (out of combat only, the buttons are secure).
local function StoneBagsChanged()
  if InCombatLockdown() then stones.dirty = true else BuildStones() end
  UpdateStones()
end

---------------------------------------------------------------------------------------------------------
-- Demon plate (secure buttons, like the stones): one summon button per known demon.
---------------------------------------------------------------------------------------------------------
-- reagent: what one summon uses up (the Imp is free). npc: creature ID, to tell which demon is out.
local INFERNAL_STONE, DEMONIC_FIGURINE = 5565, 16583
local DEMONS = {
  { key = "imp",        label = "IMP",   spell = 688,   npc = 416,    group = 1 },
  { key = "voidwalker", label = "VOID",  spell = 697,   npc = 1860,   group = 1, reagent = SOUL_SHARD },
  { key = "succubus",   label = "SUCC",  spell = 712,   npc = 1863,   group = 1, reagent = SOUL_SHARD },
  { key = "incubus",    label = "INCU",  spell = 713,   npc = 185317, group = 1, reagent = SOUL_SHARD },
  { key = "felhunter",  label = "HUNT",  spell = 691,   npc = 417,    group = 1, reagent = SOUL_SHARD },
  { key = "infernal",   label = "INFER", spell = 1122,  npc = 89,     group = 2, reagent = INFERNAL_STONE },
  { key = "doomguard",  label = "DOOM",  spell = 18540, npc = 11859,  group = 2, reagent = DEMONIC_FIGURINE },
}
local DEMON_BY_SPELL, DEMON_BY_NPC = {}, {}
for _, def in ipairs(DEMONS) do DEMON_BY_SPELL[def.spell] = def ; DEMON_BY_NPC[def.npc] = def end

local demons = { buttons = {} }
FL.demons = demons

local function BuildDemons()
  local size, anchor = db.size.pets, anchors.pets
  local x, lastGroup = 0, nil
  if not demons.separator then
    demons.separator = anchor:CreateTexture(nil, "ARTWORK")
    demons.separator:SetColorTexture(0.58, 0.51, 0.79, 0.9)
  end
  demons.separator:Hide()
  for i, def in ipairs(DEMONS) do
    local button = demons.buttons[i]
    if not button then
      button = CreateStoneButton("ForeverLockDemon" .. def.key, size, anchor)
      button.def = def
      button.active = CreateFrame("Frame", nil, button)
      button.active:SetAllPoints()
      button.active:SetFrameLevel(button.cd:GetFrameLevel() + 1)
      AddBorder(button.active, 2, STYLE.live[1], STYLE.live[2], STYLE.live[3], 1)
      button.active:Hide()
      button:SetAttribute("type", "spell")
      button.tipSpell = def.spell
      button.label:SetText(def.label)
      button.labelTop = button:CreateFontString(nil, "OVERLAY")
      button.labelTop:SetPoint("BOTTOM", button, "TOP", 0, PANEL_PAD + 3)
      button.labelTop:SetTextColor(0.8, 0.7, 1)
      demons.buttons[i] = button
    end
    local shown = SpellKnown(def.spell) and not db.disabled["demon_" .. def.key]
    button.shown = shown
    button.labelTop:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size / 4)), "OUTLINE")
    button.labelTop:SetText(def.label)
    button.labelTop:SetShown(db.labels.petsAbove)
    button.label:SetShown(db.labels.petsBelow)
    SizeStoneButton(button, size)
    button:EnableMouse(shown)
    button:SetShown(shown)
    if shown then
      if lastGroup and lastGroup ~= def.group then
        demons.separator:SetSize(1, size)
        demons.separator:ClearAllPoints()
        demons.separator:SetPoint("LEFT", anchor, "LEFT", x + 2, 0)
        demons.separator:Show()
        x = x + 7
      end
      lastGroup = def.group
      button:SetAttribute("spell", SpellName(def.spell))
      button.icon:SetTexture(SpellIcon(def.spell))
      button.tipHint = "Click: summon"
      button:ClearAllPoints()
      button:SetPoint("LEFT", anchor, "LEFT", x, 0)
      x = x + size + GAP
    end
  end
  anchor:SetSize(math.max(x - GAP, size), size)
  PlatePanel("pets", lastGroup ~= nil)
end

-- Creature ID of the demon that is out, or nil.
local function ActiveDemonNpc()
  local ok, guid = pcall(UnitGUID, "pet")
  if not ok or IsSecret(guid) or type(guid) ~= "string" then return end
  return tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
end

local function UpdateDemons()
  local npc = ActiveDemonNpc()
  local learned = npc and db.demonNpcs[npc]
  for _, button in ipairs(demons.buttons) do
    if button.shown then
      local def = button.def
      local count = def.reagent and ItemCount(def.reagent)
      if IsSecret(count) or type(count) ~= "number" then count = nil end
      button.count:SetText(count or "")
      if count == 0 then button.count:SetTextColor(1, 0.3, 0.2) else button.count:SetTextColor(1, 1, 1) end
      button.icon:SetDesaturated(count == 0)
      button.icon:SetAlpha(count == 0 and 0.5 or 1)
      local active = npc ~= nil and (learned == def.key or (not learned and npc == def.npc))
      button.active:SetShown(active)
      ApplySpellCooldown(button.cd, def.spell)
    end
  end
end

-- A demon with an unlisted creature ID that appears right after a summon cast is that spell's demon.
local function DemonChanged()
  local last, npc = demons.lastSummon, ActiveDemonNpc()
  if last and npc and npc ~= last.before and not DEMON_BY_NPC[npc] and GetTime() - last.at < 5 then
    db.demonNpcs[npc] = last.key
    demons.lastSummon = nil
  end
  UpdateDemons()
end

local function MakeBar(parent, color)
  local bar = CreateFrame("StatusBar", nil, parent)
  StyleBar(bar, color)
  bar:SetMinMaxValues(0, 1)
  local bg = bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(color[1] * 0.22, color[2] * 0.22, color[3] * 0.22, 1)
  return bar
end

---------------------------------------------------------------------------------------------------------
-- DoT list: enemies you DoT become rows (health + DoT timers). A row stays when the DoTs run out and
-- goes away when the enemy dies (or is out of sight for a while after combat).
-- Enemies are recognised by GUID and found again through target, focus, mouseover and nameplates.
---------------------------------------------------------------------------------------------------------
local dotlist = { rows = {}, entries = {} }
FL.dotlist = dotlist
local DOT_SPELL_SET = {}
for _, def in pairs(DOT_CELLS) do
  for _, id in ipairs(def.ids) do DOT_SPELL_SET[id] = true end
end
-- Nameplates first: unlike target / focus / mouseover they stay with the same enemy.
local UNIT_TOKENS = {}
for i = 1, 40 do UNIT_TOKENS[i] = "nameplate" .. i end
for _, token in ipairs({ "target", "focus", "mouseover" }) do UNIT_TOKENS[#UNIT_TOKENS + 1] = token end

local function ReadableGUID(unit)
  local ok, guid = pcall(UnitGUID, unit)
  if ok and type(guid) == "string" and not IsSecret(guid) then return guid end
end

local function ReadableName(unit)
  local ok, name = pcall(UnitName, unit)
  if ok and not IsSecret(name) and type(name) == "string" then return name end
end

local function SameUnit(a, b)
  local ok, same = pcall(UnitIsUnit, a, b)
  return ok and not IsSecret(same) and same == true
end

local function PlateToken(unit)
  for i = 1, 40 do
    if SameUnit(UNIT_TOKENS[i], unit) then return UNIT_TOKENS[i] end
  end
end

-- Who a unit is: by GUID, or (where the game hides GUIDs) by its nameplate for as long as that exists.
local function Identify(unit)
  local okExists, exists = pcall(UnitExists, unit)
  if okExists and not IsSecret(exists) and not exists then return end
  local okAttack, canAttack = pcall(UnitCanAttack, "player", unit)
  if okAttack and not IsSecret(canAttack) and not canAttack then return end
  local guid = ReadableGUID(unit)
  if guid then return { id = guid, guid = guid, name = ReadableName(unit) } end
  local token = PlateToken(unit)
  if token then return { id = "plate:" .. token, token = token, name = ReadableName(unit) } end
end

-- One enemy = one card: DoT icons on top, health bar with name and percent below.
local CARD_PAD, CARD_GAP = 4, 3 -- includes the 1 unit the card is inset
local function CardSizes()
  local icon = db.size.dotlist
  local bar = db.dotlistBar
  return icon, bar, CARD_PAD * 2 + icon + GAP + bar
end

local function CreateDotRow(keys, size)
  local _, barHeight, cardHeight = CardSizes()
  local row = CreateFrame("Frame", nil, dotlist.child)
  row:SetHeight(cardHeight)
  local card = CreateFrame("Frame", nil, row) -- 1px smaller, so the card's edge is not cut off by the list
  card:SetPoint("TOPLEFT", 1, -1)
  card:SetPoint("BOTTOMRIGHT", -1, 1)
  card:SetFrameLevel(row:GetFrameLevel())
  AddPanel(card)
  row.targetMark = CreateFrame("Frame", nil, row)
  row.targetMark:SetAllPoints()
  AddBorder(row.targetMark, 1, STYLE.gold[1], STYLE.gold[2], STYLE.gold[3], 1)
  row.cells = {}
  for i, key in ipairs(keys) do
    local cell = CreateDotCell(key, DOT_CELLS[key], size, row, nil, true)
    cell:SetPoint("TOPLEFT", row, "TOPLEFT", CARD_PAD + (i - 1) * (size + GAP), -CARD_PAD)
    row.cells[i] = cell
  end
  row.health = MakeBar(row, STYLE.enemy)
  row.health:SetPoint("BOTTOMLEFT", CARD_PAD, CARD_PAD)
  row.health:SetPoint("BOTTOMRIGHT", -CARD_PAD, CARD_PAD)
  row.health:SetHeight(barHeight)
  local font = 9 -- outlined, so it stays readable on a bar thinner than the text
  row.hpText = row.health:CreateFontString(nil, "OVERLAY")
  row.hpText:SetFont(STANDARD_TEXT_FONT, font, "OUTLINE")
  row.hpText:SetPoint("RIGHT", -3, 0)
  row.name = row.health:CreateFontString(nil, "OVERLAY")
  row.name:SetFont(STANDARD_TEXT_FONT, font, "OUTLINE")
  row.name:SetPoint("LEFT", 4, 0)
  row.name:SetPoint("RIGHT", -font * 3.2, 0)
  row.name:SetJustifyH("LEFT")
  SafeCall(row.name.SetWordWrap, row.name, false)
  row.away = row:CreateFontString(nil, "OVERLAY")
  row.away:SetFont(STANDARD_TEXT_FONT, font, "OUTLINE")
  row.away:SetPoint("TOPLEFT", CARD_PAD + 4, -CARD_PAD - math.floor((size - font) / 2))
  row.away:SetTextColor(0.75, 0.75, 0.8)
  row.away:SetText("out of sight")
  row.away:Hide()
  row:Hide()
  return row
end

-- Places rows for the current width/height. Called on build and live while the list is resized.
local SCROLLBAR = 5
local function LayoutDotList(width, height, resizing)
  if not dotlist.scroll then return end
  width = math.max(140, math.floor(width or db.dotlistWidth))
  height = math.max(40, math.floor(height or db.dotlistHeight))
  if not resizing then anchors.dotlist:SetSize(width, height) end
  local _, barHeight, cardHeight = CardSizes()
  local rowWidth = width - SCROLLBAR - 2
  dotlist.child:SetWidth(rowWidth)
  for i, row in ipairs(dotlist.rows) do
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", dotlist.child, "TOPLEFT", 0, -(i - 1) * (cardHeight + CARD_GAP))
    row:SetWidth(rowWidth)
    row:SetHeight(cardHeight)
    row.health:SetHeight(barHeight)
  end
  dotlist.viewHeight = height
end

local function UpdateDotScroll()
  if not dotlist.scroll then return end
  local _, _, cardHeight = CardSizes()
  local shown = math.min(#dotlist.entries, #dotlist.rows, db.dotlistMax)
  local contentHeight = math.max(1, shown * (cardHeight + CARD_GAP) - CARD_GAP)
  dotlist.child:SetHeight(contentHeight)
  local view = dotlist.viewHeight or db.dotlistHeight
  local maxScroll = math.max(0, contentHeight - view)
  local current = math.min(dotlist.scroll:GetVerticalScroll() or 0, maxScroll)
  dotlist.scroll:SetVerticalScroll(current)
  dotlist.maxScroll = maxScroll
  local visible = (anchors.dotlist:GetAlpha() or 1) > 0
  dotlist.scroll:EnableMouseWheel((maxScroll > 0 and visible) and true or false)
  if maxScroll > 0 then
    local thumbHeight = math.max(12, view * view / contentHeight)
    dotlist.thumb:SetHeight(thumbHeight)
    dotlist.thumb:ClearAllPoints()
    dotlist.thumb:SetPoint("TOPRIGHT", anchors.dotlist, "TOPRIGHT", 0, -(view - thumbHeight) * current / maxScroll)
    dotlist.thumb:Show()
    dotlist.track:Show()
  else
    dotlist.thumb:Hide()
    dotlist.track:Hide()
  end
end

local function BuildDotList()
  local anchor = anchors.dotlist
  if not dotlist.scroll then
    local bg = anchor:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.25)
    dotlist.bg = bg
    local scroll = CreateFrame("ScrollFrame", nil, anchor)
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT", -SCROLLBAR - 1, 0)
    SafeCall(scroll.SetClipsChildren, scroll, true)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(100, 1)
    scroll:SetScrollChild(child)
    scroll:SetScript("OnMouseWheel", function(self, delta)
      local _, _, cardHeight = CardSizes()
      local step = cardHeight + CARD_GAP
      local value = (self:GetVerticalScroll() or 0) - delta * step
      self:SetVerticalScroll(math.max(0, math.min(value, dotlist.maxScroll or 0)))
      UpdateDotScroll()
    end)
    dotlist.scroll, dotlist.child = scroll, child
    dotlist.track = anchor:CreateTexture(nil, "ARTWORK")
    dotlist.track:SetColorTexture(1, 1, 1, 0.08)
    dotlist.track:SetPoint("TOPRIGHT")
    dotlist.track:SetPoint("BOTTOMRIGHT")
    dotlist.track:SetWidth(SCROLLBAR)
    dotlist.thumb = anchor:CreateTexture(nil, "OVERLAY")
    dotlist.thumb:SetColorTexture(0.58, 0.51, 0.79, 0.9)
    dotlist.thumb:SetWidth(SCROLLBAR)
    dotlist.title = anchor:CreateFontString(nil, "OVERLAY")
    dotlist.title:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    dotlist.title:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 2)
    dotlist.title:SetTextColor(0.58, 0.51, 0.79)
    dotlist.title:SetText("DoT targets")
  end
  local keys, size, max = FL.dotKeys or {}, db.size.dotlist, db.dotlistMax
  local signature = table.concat(keys, ",") .. ":" .. size
  if signature ~= dotlist.signature then
    dotlist.signature = signature
    for _, row in ipairs(dotlist.rows) do
      for _, cell in ipairs(row.cells) do ReleaseContainer(cell.container) end
      row:Hide()
    end
    wipe(dotlist.rows)
  end
  -- Frames can't be deleted, so rows are only added; rows above the limit stay unused.
  for i = #dotlist.rows + 1, max do dotlist.rows[i] = CreateDotRow(keys, size) end
  LayoutDotList()
  UpdateDotScroll()
end

-- Edit mode: drag the corner grip to set the list's width and height.
local function AddResizeGrip(key)
  local anchor = anchors[key]
  anchor:SetResizable(true)
  if anchor.SetResizeBounds then
    pcall(anchor.SetResizeBounds, anchor, 140, 40, 900, 1000)
  elseif anchor.SetMinResize then
    pcall(anchor.SetMinResize, anchor, 140, 40)
    pcall(anchor.SetMaxResize, anchor, 900, 1000)
  end
  local grip = CreateFrame("Button", nil, anchor.mover)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", anchor.mover, "BOTTOMRIGHT", 0, 0)
  grip:SetFrameLevel(anchor.mover:GetFrameLevel() + 5)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function()
    anchor.sizing = true
    anchor:StartSizing("BOTTOMRIGHT")
  end)
  function anchor.StopSizingNow()
    if not anchor.sizing then return end
    anchor.sizing = nil
    anchor:StopMovingOrSizing()
    local width, height = anchor:GetSize()
    db.dotlistWidth = math.floor(width or db.dotlistWidth)
    db.dotlistHeight = math.floor(height or db.dotlistHeight)
    SavePosition(key)
    LayoutDotList()
    UpdateDotScroll()
  end
  grip:SetScript("OnMouseUp", anchor.StopSizingNow)
  anchor:SetScript("OnSizeChanged", function(self, width, height)
    if self.sizing then
      LayoutDotList(width, height, true)
      UpdateDotScroll()
    end
  end)
end

local function AddDotTarget(who)
  if not who or db.vis.dotlist == "hidden" then return end
  for _, entry in ipairs(dotlist.entries) do
    if entry.id == who.id then entry.lastSeen = GetTime() return end
  end
  dotlist.entries[#dotlist.entries + 1] =
    { id = who.id, guid = who.guid, token = who.token, name = who.name, lastSeen = GetTime() }
end

local function RemoveDotTarget(field, value)
  if IsSecret(value) or value == nil then return end
  for i = #dotlist.entries, 1, -1 do
    if dotlist.entries[i][field] == value then table.remove(dotlist.entries, i) end
  end
end

local function BindRow(row, entry, unit)
  local bound = entry and (entry.id .. "@" .. tostring(unit)) or nil
  if row.bound == bound then return end
  row.bound, row.unit = bound, unit
  for _, cell in ipairs(row.cells) do
    SetContainerUnit(cell.container, unit)
    if cell.container then cell.container:SetShown(unit ~= nil) end
    -- Out of sight the DoTs are unknown: show no icon rather than a red "missing" one.
    cell:SetShown(unit ~= nil)
  end
end

local function UpdateDotList()
  if db.vis.dotlist == "hidden" and not editing then
    if #dotlist.entries == 0 then return end
    wipe(dotlist.entries) -- falls through once to clear the rows
  end
  local now, combat = GetTime(), InCombatLockdown()
  local units = {}
  for _, token in ipairs(UNIT_TOKENS) do
    local guid = ReadableGUID(token)
    if guid and not units[guid] then units[guid] = token end
  end
  local targetGUID = ReadableGUID("target")
  for i = #dotlist.entries, 1, -1 do
    local entry = dotlist.entries[i]
    local unit = entry.token or units[entry.guid]
    entry.unit = unit
    local remove = false
    if unit then
      entry.lastSeen = now
      local okDead, dead = pcall(UnitIsDead, unit)
      if okDead and not IsSecret(dead) and dead == true then remove = true end
      local okExists, exists = pcall(UnitExists, unit)
      if okExists and not IsSecret(exists) and not exists then remove = true end
    elseif (not combat and now - entry.lastSeen > 10) or now - entry.lastSeen > 120 then
      remove = true
    end
    if remove then table.remove(dotlist.entries, i) end
  end
  for i, row in ipairs(dotlist.rows) do
    local entry = i <= db.dotlistMax and dotlist.entries[i] or nil
    if not entry then
      BindRow(row, nil, nil)
      row:Hide()
    else
      local unit = entry.unit
      BindRow(row, entry, unit)
      row.away:SetShown(unit == nil)
      row:Show()
      if entry.guid then
        row.targetMark:SetShown(entry.guid == targetGUID)
      else
        row.targetMark:SetShown(SameUnit(entry.token, "target"))
      end
      if unit then
        row:SetAlpha(1)
        local okName, name = pcall(UnitName, unit)
        if okName then
          pcall(row.name.SetText, row.name, name)
          if not IsSecret(name) then entry.name = name end
        end
        local okHp, hp = pcall(UnitHealth, unit)
        local okMax, hpMax = pcall(UnitHealthMax, unit)
        if okHp and okMax then
          pcall(row.health.SetMinMaxValues, row.health, 0, hpMax)
          pcall(row.health.SetValue, row.health, hp)
          if not IsSecret(hp, hpMax) and type(hpMax) == "number" and hpMax > 0 then
            row.hpText:SetFormattedText("%d%%", math.floor(hp / hpMax * 100 + 0.5))
          elseif UnitHealthPercent then
            local ok, percent = pcall(UnitHealthPercent, unit, false, CurveConstants and CurveConstants.ScaleTo100)
            if not (ok and percent and pcall(row.hpText.SetFormattedText, row.hpText, "%.0f%%", percent)) then
              row.hpText:SetText("")
            end
          else
            row.hpText:SetText("")
          end
        end
      else
        -- Out of sight (no nameplate): keep the row, dimmed, with the last known name.
        row:SetAlpha(0.45)
        row.name:SetText(entry.name or "?")
        row.hpText:SetText("")
      end
    end
  end
  if dotlist.title then dotlist.title:SetShown(#dotlist.entries > 0 or editing) end
  if dotlist.bg then dotlist.bg:SetShown(editing) end
  UpdateDotScroll()
end

-- Only the player's own casts add enemies, so other warlocks' DoTs never do; the icons themselves use the
-- game's "PLAYER" aura filter. The enemy is remembered when the cast is SENT: by the time a DoT with a cast
-- time lands, another enemy may be targeted. Casts at mouseover / focus are matched by the target's name.
local sentCasts = {}
local function DotCastSent(targetName, castGUID, spellID)
  if IsSecret(castGUID, spellID) or not castGUID or not DOT_SPELL_SET[spellID] then return end
  local unit = "target"
  if not IsSecret(targetName) and type(targetName) == "string" and targetName ~= "" then
    for _, token in ipairs({ "target", "mouseover", "focus" }) do
      if ReadableName(token) == targetName then unit = token break end
    end
  end
  for guid, cast in pairs(sentCasts) do
    if GetTime() - cast.at > 20 then sentCasts[guid] = nil end
  end
  sentCasts[castGUID] = { at = GetTime(), who = Identify(unit) }
end

local function DotCastSucceeded(castGUID, spellID)
  if IsSecret(spellID) or not DOT_SPELL_SET[spellID] then return end
  local sent = not IsSecret(castGUID) and castGUID and sentCasts[castGUID]
  if sent then
    sentCasts[castGUID] = nil
    AddDotTarget(sent.who)
  else
    AddDotTarget(Identify("target"))
  end
end

---------------------------------------------------------------------------------------------------------
-- Summon messages (Ritual of Summoning)
---------------------------------------------------------------------------------------------------------
local RITUAL_OF_SUMMONING = { [698] = true }
local lastSummonMessage = 0

local function SendChat(text, channel, target)
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if #text > 255 then -- the game's limit; don't cut through a multi-byte letter
    text = text:sub(1, 255):gsub("[\192-\255][\128-\191]*$", "")
  end
  if send then pcall(send, text, channel, nil, target) end
end

local function SummonTargetName()
  local okPlayer, isPlayer = pcall(UnitIsPlayer, "target")
  if not okPlayer or IsSecret(isPlayer) or not isPlayer then return end
  local getName = GetUnitName or UnitName
  local ok, name = pcall(getName, "target", true)
  if ok and type(name) == "string" and not IsSecret(name) then return name end
end

local function FillSummonText(text, targetName)
  local okZone, zone = SafeCall(GetZoneText)
  local okMe, me = pcall(UnitName, "player")
  text = text:gsub("%%t", ((targetName or "target"):gsub("%%", "%%%%")))
  text = text:gsub("%%p", ((okMe and type(me) == "string" and not IsSecret(me) and me or ""):gsub("%%", "%%%%")))
  text = text:gsub("%%z", ((okZone and type(zone) == "string" and zone or ""):gsub("%%", "%%%%")))
  return text
end

local function GroupChannel()
  local instance = LE_PARTY_CATEGORY_INSTANCE
  local home = LE_PARTY_CATEGORY_HOME
  if instance and IsInGroup and IsInGroup(instance) and not (home and IsInGroup(home)) then return "INSTANCE_CHAT" end
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end

-- test = true only prints what would be sent.
local function AnnounceSummon(test)
  local settings = db.summon
  if not settings.enabled and not test then return end
  local now = GetTime()
  if not test then
    if now - lastSummonMessage < 8 then return end
    lastSummonMessage = now
  end
  local targetName = SummonTargetName()
  local channel = GroupChannel()
  local groupText = settings.text ~= "" and FillSummonText(settings.text, targetName) or nil
  local whisperText = settings.whisper and settings.whisperText ~= "" and targetName
    and FillSummonText(settings.whisperText, targetName) or nil
  if test then
    Print("group message (" .. (channel or "not in a group") .. "): " .. tostring(groupText))
    Print("whisper to target: " .. (whisperText and (targetName .. ": " .. whisperText)
      or (settings.whisper and "no player targeted" or "off")))
    return
  end
  if groupText and channel then SendChat(groupText, channel) end
  if whisperText then SendChat(whisperText, "WHISPER", targetName) end
end
FL.TestSummon = function() if db then AnnounceSummon(true) end end

---------------------------------------------------------------------------------------------------------
-- Visibility. Plates use alpha (nothing is shown/hidden in combat); the stone and demon plates hold secure
-- buttons and are shown/hidden by a state driver, which also works in combat.
---------------------------------------------------------------------------------------------------------
local function TargetIsEnemy()
  local ok, exists = pcall(UnitExists, "target")
  if not ok or IsSecret(exists) then return true end
  if not exists then return false end
  local okAttack, canAttack = pcall(UnitCanAttack, "player", "target")
  if okAttack and not IsSecret(canAttack) and canAttack == false then return false end
  local okDead, dead = pcall(UnitIsDeadOrGhost or UnitIsDead, "target")
  if okDead and not IsSecret(dead) and dead == true then return false end
  return true
end

local drivers = {}
local function ApplySecureVisibility()
  if InCombatLockdown() then return end
  for key in pairs(SECURE_PLATES) do
    local mode, condition = db.vis[key], "show"
    if editing or mode == "always" then condition = "show"
    elseif mode == "hidden" then condition = "hide"
    else condition = "[combat] show; [harm,nodead] show; hide" end
    if condition ~= drivers[key] then
      drivers[key] = condition
      if RegisterStateDriver then
        pcall(RegisterStateDriver, anchors[key], "visibility", condition)
      else
        anchors[key]:SetShown(condition ~= "hide")
      end
    end
  end
end

-- Plates about the current target: without an enemy target they have nothing to show, whatever their mode.
local TARGET_PLATES = { dots = true, range = true }

local inCombat = false -- at the start-of-combat event InCombatLockdown() still says no
local function UpdateVisibility()
  local enemy = TargetIsEnemy()
  local active = inCombat or InCombatLockdown() or enemy
  for _, key in ipairs(PLATES) do
    if not SECURE_PLATES[key] then
      local mode = db.vis[key]
      local show = mode == "always" or (mode == "combat" and active)
      if TARGET_PLATES[key] then show = show and enemy end
      show = show or editing
      anchors[key]:SetAlpha(show and 1 or 0)
    end
  end
  ApplySecureVisibility()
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
  BuildHealth()
  BuildStones()
  BuildDemons()
  BuildDotList()
  for key in pairs(anchors) do ApplyPosition(key) end
  RefreshPixels()
  UpdateMana()
  UpdateHealth()
  UpdateStones()
  UpdateDemons()
  UpdateDotList()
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
  UpdateDotList()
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
  Print("  /fl toggle curse|bane|corruption|siphon|immolate|amplify|deathcoil|feldom|howl|shadowburn|conflag|shadowward|racials|trinkets|stone_soul|stone_health|stone_fire|stone_spell|demon_imp|demon_voidwalker|demon_succubus|demon_incubus|demon_felhunter|demon_infernal|demon_doomguard")
  Print("  /fl show <plate> always|combat|hidden  - plates: " .. table.concat(PLATES, ", ") .. " (soul = stones, pets = demons)")
  Print("  /fl scale <plate> <0.5-3>")
  Print("  /fl size dots|cds|proc|range|soul|pets|dotlist <pixels>   (bar widths: settings window, Plates tab)")
  Print("  /fl summon test  - show the summon messages without sending them")
  Print("  /fl proc add <spellID> <LABEL> | /fl proc del <spellID> | /fl proc list")
  Print("  /fl ids  - print your buffs and your debuffs on target with spell IDs (out of combat)")
  Print("  /fl reset  - reset positions and settings")
end

local TOGGLES = { racials = true, trinkets = true, }
for key in pairs(DOT_CELLS) do TOGGLES[key] = true end
for _, def in ipairs(CLASS_CDS) do TOGGLES[def.key] = true end
for _, def in ipairs(DEMONS) do TOGGLES["demon_" .. def.key] = true end
for _, def in ipairs(STONES) do TOGGLES["stone_" .. def.key] = true end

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
    if db.vis[key] then -- a whole plate
      db.vis[key] = db.vis[key] == "hidden" and DEFAULTS.vis[key] or "hidden"
      UpdateVisibility()
      Print(key .. ": " .. db.vis[key])
      return
    end
    if not TOGGLES[key] then Print("unknown name " .. key .. ", see /fl help") return end
    db.disabled[key] = not db.disabled[key] or nil
    Build()
    Print(key .. (db.disabled[key] and " off" or " on"))
  elseif (cmd == "scale" or cmd == "size") and args[2] and tonumber(args[3]) then
    local key, value = args[2]:lower(), tonumber(args[3])
    if cmd == "scale" and db.scale[key] then SetScale(key, math.min(3, math.max(0.5, value)))
    elseif cmd == "size" and db.size[key] then db.size[key] = math.min(120, math.max(16, value))
    else Print("unknown frame " .. key) return end
    Build()
  elseif cmd == "show" and args[2] and args[3] then
    local key, mode = args[2]:lower(), args[3]:lower()
    if key == "stones" then key = "soul" elseif key == "demons" then key = "pets" end
    if db.vis[key] and (mode == "always" or mode == "combat" or mode == "hidden") then
      db.vis[key] = mode
      UpdateVisibility()
      Print(key .. ": " .. mode)
    else
      Print("use /fl show <plate> always|combat|hidden")
    end
  elseif cmd == "summon" then
    AnnounceSummon(true)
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
  ForeverLockDB.visVersion = 1
  db = ForeverLockDB
  Build()
end
function FL.GetDB() return db end
FL.Build = Build
function FL.SetAllScales(value) for key in pairs(db.scale) do SetScale(key, value) end end
FL.Print = Print
FL.SpellName = SpellName
FL.SpellIcon = SpellIcon
FL.ItemIcon = ItemIcon
FL.PLATES = PLATES
FL.STONES = STONES
FL.DEMONS = DEMONS
FL.UpdateVisibility = function() if db then UpdateVisibility() end end
FL.SetEditing = SetEditing
FL.IsEditing = function() return editing end
FL.InCombatPending = function() return pendingBuild end

---------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------
local events = CreateFrame("Frame")
local function TryRegister(event, unit, unit2)
  if unit then pcall(events.RegisterUnitEvent, events, event, unit, unit2) else pcall(events.RegisterEvent, events, event) end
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
TryRegister("GET_ITEM_INFO_RECEIVED")
TryRegister("UNIT_INVENTORY_CHANGED", "player")
TryRegister("UNIT_SPELLCAST_START", "player")
TryRegister("UNIT_SPELLCAST_CHANNEL_START", "player")
TryRegister("UNIT_SPELLCAST_SUCCEEDED", "player")
TryRegister("UNIT_SPELLCAST_SENT", "player")
TryRegister("UNIT_DIED")
TryRegister("UI_SCALE_CHANGED")
TryRegister("DISPLAY_SIZE_CHANGED")
TryRegister("PLAYER_FOCUS_CHANGED")
TryRegister("UPDATE_MOUSEOVER_UNIT")
TryRegister("WEAPON_ENCHANT_CHANGED")
TryRegister("UNIT_POWER_UPDATE", "player")
TryRegister("UNIT_POWER_FREQUENT", "player")
TryRegister("UNIT_MAXPOWER", "player")
TryRegister("UNIT_HEALTH", "player")
TryRegister("UNIT_MAXHEALTH", "player")
TryRegister("UNIT_PET", "player")
TryRegister("NAME_PLATE_UNIT_ADDED")
TryRegister("NAME_PLATE_UNIT_REMOVED")
for _, event in ipairs({ "SPELLS_CHANGED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
  "ACTIVE_TALENT_GROUP_CHANGED", "LEARNED_SPELL_IN_TAB", "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED" }) do
  TryRegister(event)
end

local STONE_BASES = {}
for _, def in ipairs(STONES) do STONE_BASES[def.base] = true end

local throttle, ticks = 0, 0
events:SetScript("OnUpdate", function(_, elapsed)
  throttle = throttle + elapsed
  if throttle < 0.1 or not db then return end
  throttle = 0
  ticks = ticks + 1
  UpdateRange()
  if ticks % 3 == 0 then
    UpdateVisibility()
    UpdateDotList()
  end
  if ticks % 10 == 0 then
    UpdateStones()
    UpdateDemons()
  end
end)

events:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON_NAME then return end
    ForeverLockDB = ForeverLockDB or {}
    MigrateSettings(ForeverLockDB)
    CopyDefaults(DEFAULTS, ForeverLockDB)
    if type(ForeverLockDB.procs) ~= "table" then ForeverLockDB.procs = CopyTable(PROC_DEFAULTS) end
    if ForeverLockDB.petWidth then -- settings of the demon plate from test builds
      ForeverLockDB.petWidth, ForeverLockDB.disabled.petbars, ForeverLockDB.disabled.petabilities = nil, nil, nil
      ForeverLockDB.vis.pets, ForeverLockDB.size.pets = DEFAULTS.vis.pets, DEFAULTS.size.pets
    end
    if ForeverLockDB.imbueVersion ~= 2 then -- test builds could remember an oil as a stone
      ForeverLockDB.imbueVersion = 2
      ForeverLockDB.imbueEnchants, ForeverLockDB.imbue, ForeverLockDB.lastImbue = {}, nil, nil
    end
    db = ForeverLockDB
    CreateAnchor("dots", "missing DoTs")
    CreateAnchor("range", "range")
    CreateAnchor("cds", "cooldowns")
    CreateAnchor("gcd", "GCD")
    CreateAnchor("mana", "mana")
    CreateAnchor("hp", "health")
    CreateAnchor("soul", "stones")
    CreateAnchor("proc", "proc")
    CreateAnchor("pets", "demons")
    CreateAnchor("dotlist", "DoT list (drag corner to resize)")
    AddResizeGrip("dotlist")
    for key in pairs(anchors) do ApplyPosition(key) end
    return
  end
  if not db then return end
  if event == "PLAYER_LOGIN" then
    HookEditMode()
    Build()
    Print("loaded, /fl opens the settings")
  elseif event == "PLAYER_REGEN_ENABLED" then
    inCombat = false
    if pendingBuild then Build() elseif stones.dirty then stones.dirty = nil ; StoneBagsChanged() end
    UpdateVisibility()
  elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
    RefreshTargetContainers()
    C_Timer.After(0, RefreshTargetContainers)
    UpdateVisibility()
    UpdateDotList()
    if event == "PLAYER_ENTERING_WORLD" then UpdateMana() ; UpdateHealth() end
  elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" then
    UpdateMana()
  elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
    UpdateHealth()
  elseif event == "UNIT_PET" then
    DemonChanged()
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    -- The nameplate goes away with the corpse: last chance to see that the enemy is dead.
    local okDead, dead = pcall(UnitIsDead, arg1)
    if okDead and not IsSecret(dead) and dead == true then RemoveDotTarget("guid", ReadableGUID(arg1)) end
    RemoveDotTarget("token", arg1)
    UpdateDotList()
  elseif event == "UNIT_DIED" then
    RemoveDotTarget("guid", arg1)
    UpdateDotList()
    UpdateVisibility()
  elseif event == "NAME_PLATE_UNIT_ADDED" or event == "PLAYER_FOCUS_CHANGED" or event == "UPDATE_MOUSEOVER_UNIT" then
    if event == "NAME_PLATE_UNIT_ADDED" then -- a nameplate that came back: its icons must be read again
      for _, row in ipairs(dotlist.rows) do
        if row.unit and row.unit == arg1 then row.bound = nil end
      end
    end
    if #dotlist.entries > 0 then UpdateDotList() end
  elseif event == "UNIT_SPELLCAST_SENT" then
    DotCastSent(arg2, arg3, arg4)
  elseif event == "PLAYER_REGEN_DISABLED" then
    inCombat = true
    -- Last moment the plates with clickable buttons may still be touched.
    for key in pairs(SECURE_PLATES) do
      if anchors[key].moving then anchors[key].mover:GetScript("OnDragStop")() end
    end
    UpdateVisibility()
  elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
    if not IsSecret(arg3) and RITUAL_OF_SUMMONING[arg3] then AnnounceSummon() end
    UpdateGcd()
    C_Timer.After(0, UpdateGcd)
  elseif event == "SPELL_UPDATE_COOLDOWN" or event == "BAG_UPDATE_COOLDOWN" or event == "UNIT_SPELLCAST_SUCCEEDED" then
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
      DotCastSucceeded(arg2, arg3)
      local demon = not IsSecret(arg3) and DEMON_BY_SPELL[arg3]
      if demon then
        demons.lastSummon = { key = demon.key, at = GetTime(), before = ActiveDemonNpc() }
        C_Timer.After(0.5, DemonChanged)
      end
    end
    UpdateGcd()
    UpdateCds()
    UpdateStones()
    UpdateDemons()
    C_Timer.After(0, UpdateGcd)
  elseif event == "BAG_UPDATE_DELAYED" then
    StoneBagsChanged()
    UpdateDemons()
  elseif event == "UNIT_INVENTORY_CHANGED" or event == "WEAPON_ENCHANT_CHANGED" then
    UpdateStones()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if STONE_BASES[arg1] then StoneBagsChanged() end
    if waitingItems[arg1] then waitingItems[arg1] = false ; QueueBuild() end
  else
    QueueBuild()
  end
end)
