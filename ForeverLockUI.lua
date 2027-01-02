-- ForeverLock settings window. Opened with /fl, from the addon compartment (minimap addons button)
-- or from Options > AddOns > ForeverLock. Tabs: General, Plates, Spells, Stones, Demons, Summon, Procs.

local FL = _G.ForeverLock
if not FL then return end

local WIDTH, HEIGHT = 560, 660
local window
local refreshers = {}

local function Refresh()
  for _, refresh in ipairs(refreshers) do pcall(refresh) end
end

local function Apply()
  FL.Build()
  FL.UpdateVisibility()
  if FL.InCombatPending() then FL.Print("changes apply when you leave combat") end
  Refresh()
end

---------------------------------------------------------------------------------------------------------
-- Small widget kit (only basic templates, so it works on the Forever client)
---------------------------------------------------------------------------------------------------------
local function Header(parent, text, x, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("TOPLEFT", x, y)
  fs:SetText(text)
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(0.58, 0.51, 0.79, 0.6)
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
  line:SetWidth(WIDTH - 2 * x)
  return fs
end

local function Label(parent, text, x, y, template)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", x, y)
  fs:SetJustifyH("LEFT")
  fs:SetText(text)
  return fs
end

local function Button(parent, text, width, x, y, onClick)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width, 22)
  button:SetPoint("TOPLEFT", x, y)
  button:SetText(text)
  button:SetScript("OnClick", onClick)
  return button
end

-- Checkbox with a custom getter/setter.
local function Check(parent, text, x, y, get, set, icon)
  local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  box:SetSize(24, 24)
  box:SetPoint("TOPLEFT", x, y)
  local labelX = 24
  if icon then
    local tex = box:CreateTexture(nil, "ARTWORK")
    tex:SetSize(16, 16)
    tex:SetPoint("LEFT", box, "RIGHT", 2, 0)
    tex:SetTexture(icon)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    labelX = 44
  end
  local fs = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", box, "LEFT", labelX + 2, 0)
  fs:SetText(text)
  box:SetHitRectInsets(0, -(fs:GetStringWidth() + labelX), 0, 0)
  box:SetScript("OnClick", function(self)
    set(self:GetChecked() and true or false)
    Apply()
  end)
  refreshers[#refreshers + 1] = function() box:SetChecked(get()) end
  return box
end

-- Checked = shown (stored as disabled[key]).
local function ToggleCheck(parent, text, key, x, y, icon)
  return Check(parent, text, x, y,
    function() return not FL.GetDB().disabled[key] end,
    function(on) FL.GetDB().disabled[key] = (not on) or nil end, icon)
end

-- Plain slider built from scratch (no OptionsSliderTemplate dependency).
local function Slider(parent, text, x, y, minValue, maxValue, step, get, set, format)
  local title = Label(parent, text, x, y)
  local slider = CreateFrame("Slider", nil, parent)
  slider:SetOrientation("HORIZONTAL")
  slider:SetSize(220, 14)
  slider:SetPoint("TOPLEFT", x + 160, y + 2)
  slider:SetMinMaxValues(minValue, maxValue)
  slider:SetValueStep(step)
  if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
  local track = slider:CreateTexture(nil, "BACKGROUND")
  track:SetColorTexture(0.15, 0.15, 0.15, 1)
  track:SetPoint("LEFT")
  track:SetPoint("RIGHT")
  track:SetHeight(6)
  local thumb = slider:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(0.58, 0.51, 0.79, 1)
  thumb:SetSize(10, 16)
  slider:SetThumbTexture(thumb)
  local value = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  value:SetPoint("LEFT", slider, "RIGHT", 10, 0)
  slider:EnableMouse(true)
  slider:EnableMouseWheel(true)
  local updating = false
  slider:SetScript("OnValueChanged", function(self, v)
    v = math.floor(v / step + 0.5) * step
    value:SetText((format or "%d"):format(v))
    if updating then return end
    set(v)
  end)
  -- Rebuild only when the mouse is released, not on every pixel.
  slider:SetScript("OnMouseUp", function() Apply() end)
  slider:SetScript("OnMouseWheel", function(self, delta)
    self:SetValue(self:GetValue() + delta * step)
    Apply()
  end)
  refreshers[#refreshers + 1] = function()
    updating = true
    slider:SetValue(get())
    value:SetText((format or "%d"):format(get()))
    updating = false
  end
  return slider, title
end

local function EditBox(parent, width, x, y, numeric)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width, 20)
  box:SetPoint("TOPLEFT", x, y)
  box:SetAutoFocus(false)
  if numeric then box:SetNumeric(true) end
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return box
end

-- Text box saved on Enter or when it loses focus.
local function TextSetting(parent, width, x, y, get, set)
  local box = EditBox(parent, width, x, y)
  box:SetMaxLetters(240)
  local function Save(self) set(self:GetText()) end
  box:SetScript("OnEnterPressed", function(self) Save(self) self:ClearFocus() end)
  box:SetScript("OnEditFocusLost", Save)
  refreshers[#refreshers + 1] = function() if not box:HasFocus() then box:SetText(get() or "") end end
  return box
end

-- Row of buttons where exactly one is selected.
local function Choice(parent, x, y, options, width, get, set)
  local buttons = {}
  for i, option in ipairs(options) do
    local button = Button(parent, option[2], width, x + (i - 1) * (width + 4), y, function()
      set(option[1])
      Apply()
    end)
    buttons[option[1]] = button
  end
  refreshers[#refreshers + 1] = function()
    local current = get()
    for key, button in pairs(buttons) do
      if key == current then
        button:LockHighlight()
        if button:GetFontString() then button:GetFontString():SetTextColor(1, 0.82, 0) end
      else
        button:UnlockHighlight()
        if button:GetFontString() then button:GetFontString():SetTextColor(1, 1, 1) end
      end
    end
  end
  return buttons
end

---------------------------------------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------------------------------------
local PLATE_NAMES = {
  dots = "Missing DoT plate", range = "Range plate", cds = "Cooldown plate", proc = "Proc alert",
  gcd = "GCD bar", mana = "Mana bar", hp = "Health bar", soul = "Stone plate", pets = "Demon plate", dotlist = "DoT list (multi-target)",
}
local MODES = { { "always", "Always" }, { "combat", "In combat" }, { "hidden", "Hidden" } }

local function BuildGeneral(page)
  local x, y = 16, -10
  Header(page, "Spec (DoT set)", x, y)
  local specLabel = Label(page, "", x + 330, y - 22)
  Choice(page, x, y - 18, { { "auto", "Auto" }, { "aff", "Affliction" }, { "demo", "Demonology" }, { "destro", "Destruction" } },
    76, function() return FL.GetDB().spec end, function(v) FL.GetDB().spec = v end)
  refreshers[#refreshers + 1] = function() specLabel:SetText("active: |cffffd100" .. tostring(FL.spec or "?") .. "|r") end

  y = y - 62
  Header(page, "Frames", x, y)
  local moveButton = Button(page, "Move frames", 130, x, y - 20, function()
    FL.SetEditing(not FL.IsEditing())
    Refresh()
  end)
  refreshers[#refreshers + 1] = function() moveButton:SetText(FL.IsEditing() and "Lock frames" or "Move frames") end
  Button(page, "Show spell IDs", 130, x + 136, y - 20, function() SlashCmdList.FOREVERLOCK("ids") end)
  Button(page, "Reset all", 110, x + 272, y - 20, function()
    FL.Reset()
    Refresh()
    FL.Print("reset")
  end)
  Label(page, "Frames can also be moved in Edit Mode. Stones and demons can only be moved out of combat.", x, y - 50)

  y = y - 80
  Header(page, "Scale", x, y)
  Slider(page, "Overall scale", x + 4, y - 22, 0.5, 2, 0.05,
    function() return FL.GetDB().scale.dots end,
    function(v) for key in pairs(FL.GetDB().scale) do FL.GetDB().scale[key] = v end end, "%.2f")

  y = y - 60
  Header(page, "DoT list", x, y)
  Slider(page, "Enemies kept in the list", x + 4, y - 22, 5, 40, 1,
    function() return FL.GetDB().dotlistMax end,
    function(v) FL.GetDB().dotlistMax = v end)
  Slider(page, "List width", x + 4, y - 42, 140, 900, 5,
    function() return FL.GetDB().dotlistWidth end,
    function(v) FL.GetDB().dotlistWidth = v end)
  Slider(page, "List height", x + 4, y - 62, 40, 1000, 5,
    function() return FL.GetDB().dotlistHeight end,
    function(v) FL.GetDB().dotlistHeight = v end)
  Label(page, "Every enemy you put a DoT on gets a row with its health and your DoTs. Missing DoTs turn red.\n"
    .. "The row stays when the DoTs run out and goes away when the enemy dies. Enemies without a\n"
    .. "nameplate (out of sight) are dimmed. Turn on enemy nameplates (V) for the best result.\n"
    .. "Resize: Move frames / Edit Mode, then drag the list's bottom-right corner. Mouse wheel scrolls.", x, y - 86)
end

local function BuildPlates(page)
  local x, y = 16, -10
  Header(page, "Show each plate   (In combat = fighting or enemy targeted; DoT and range plate: enemy targeted)", x, y)
  y = y - 20
  for _, key in ipairs(FL.PLATES) do
    Label(page, PLATE_NAMES[key], x, y - 4, "GameFontHighlight")
    Choice(page, x + 200, y, MODES, 92,
      function() return FL.GetDB().vis[key] end,
      function(v) FL.GetDB().vis[key] = v end)
    y = y - 22
  end

  y = y - 8
  Header(page, "Sizes", x, y)
  local sy = y - 22
  local function SizeSlider(text, key, minV, maxV)
    Slider(page, text, x + 4, sy, minV, maxV, 1,
      function() return FL.GetDB().size[key] end,
      function(v) FL.GetDB().size[key] = v end)
    sy = sy - 20
  end
  SizeSlider("DoT icon size", "dots", 20, 80)
  SizeSlider("Cooldown icon size", "cds", 16, 64)
  SizeSlider("Proc icon size", "proc", 32, 140)
  SizeSlider("Range chip size", "range", 14, 48)
  SizeSlider("Stone button size", "soul", 20, 64)
  SizeSlider("Demon button size", "pets", 20, 64)
  SizeSlider("DoT list icon size", "dotlist", 14, 40)
  Slider(page, "DoT list health bar height", x + 4, sy, 2, 20, 1,
    function() return FL.GetDB().dotlistBar end,
    function(v) FL.GetDB().dotlistBar = v end)
  sy = sy - 20
  local function WidthSlider(text, key)
    Slider(page, text, x + 4, sy, 80, 400, 5,
      function() return FL.GetDB()[key] end,
      function(v) FL.GetDB()[key] = v end)
    sy = sy - 20
  end
  WidthSlider("GCD bar width", "gcdWidth")
  WidthSlider("Mana bar width", "manaWidth")
  WidthSlider("Health bar width", "hpWidth")
  Slider(page, "Health / mana bar height", x + 4, sy, 4, 30, 1,
    function() return FL.GetDB().barHeight end,
    function(v) FL.GetDB().barHeight = v end)
  sy = sy - 20
  Slider(page, "GCD bar height", x + 4, sy, 1, 20, 1,
    function() return FL.GetDB().gcdHeight end,
    function(v) FL.GetDB().gcdHeight = v end)
end

local function Grid(page, list, x, y)
  for i, d in ipairs(list) do
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    ToggleCheck(page, d[2], d[1], x + col * 176, y - row * 24, d[3] and FL.SpellIcon(d[3]) or nil)
  end
  return y - math.ceil(#list / 3) * 24
end

local function BuildSpells(page)
  local x, y = 16, -10
  Header(page, "Missing DoT plate and DoT list", x, y)
  y = Grid(page, {
    { "curse", "Curses (grouped)", 440892 }, { "bane", "Banes (grouped)", 980 }, { "corruption", "Corruption", 172 },
    { "siphon", "Siphon Life", 18265 }, { "immolate", "Immolate", 348 },
  }, x, y - 18)

  y = y - 16
  Header(page, "Cooldown plate (class | racials | trinkets)", x, y)
  y = Grid(page, {
    { "amplify", "Amplify Curse", 18288 }, { "deathcoil", "Death Coil", 6789 }, { "feldom", "Fel Domination", 18708 },
    { "howl", "Howl of Terror", 5484 }, { "shadowburn", "Shadowburn", 17877 }, { "conflag", "Conflagrate", 17962 },
    { "shadowward", "Shadow Ward", 6229 }, { "racials", "Racials", nil }, { "trinkets", "Trinkets", nil },
  }, x, y - 18)
end

local function LabelChecks(page, x, y, above, below)
  Header(page, "Text on the plate", x, y)
  for i, d in ipairs({ above, below }) do
    Check(page, d[2], x + (i - 1) * 264, y - 18,
      function() return FL.GetDB().labels[d[1]] end,
      function(on) FL.GetDB().labels[d[1]] = on end)
  end
end

local function BuildStones(page)
  local x, y = 16, -10
  Header(page, "Stone plate (each stone: CREATE button | USE button)", x, y)
  local list = {}
  for _, def in ipairs(FL.STONES) do
    list[#list + 1] = { "stone_" .. def.key, def.label:sub(1, 1) .. def.label:sub(2):lower() .. "stone", def.create[1] }
  end
  y = Grid(page, list, x, y - 18)
  Label(page, "USE on Firestone / Spellstone puts the stone straight on your equipped main-hand weapon\nand shows the time left. "
    .. "A stone only appears if you can create it or carry one.", x, y - 6)
  LabelChecks(page, x, y - 50, { "soulAbove", "Above: stone name" }, { "soulBelow", "Below: CREATE / USE" })
end

local function BuildDemons(page)
  local x, y = 16, -10
  Header(page, "Demon plate (click a demon to summon it)", x, y)
  local list = {}
  for _, def in ipairs(FL.DEMONS) do
    list[#list + 1] = { "demon_" .. def.key, FL.SpellName(def.spell), def.spell }
  end
  y = Grid(page, list, x, y - 18)
  Label(page, "The number is how many you can summon: Soul Shards, Infernal Stones or Demonic Figurines\n"
    .. "in your bags. Grey = none left. The Imp is free, so it has no number. Green border = the demon\n"
    .. "that is out. Only demons you have learned appear on the plate.", x, y - 6)
  LabelChecks(page, x, y - 60, { "petsAbove", "Above: demon name" }, { "petsBelow", "Below: demon name" })
end

local function BuildSummon(page)
  local x, y = 16, -10
  Header(page, "Summon messages (Ritual of Summoning)", x, y)
  Check(page, "Announce in group / raid chat when I summon", x, y - 18,
    function() return FL.GetDB().summon.enabled end,
    function(on) FL.GetDB().summon.enabled = on end)
  Label(page, "Group message:", x + 4, y - 50)
  TextSetting(page, 400, x + 120, y - 46,
    function() return FL.GetDB().summon.text end,
    function(v) FL.GetDB().summon.text = v end)
  Check(page, "Also whisper the player I summon", x, y - 72,
    function() return FL.GetDB().summon.whisper end,
    function(on) FL.GetDB().summon.whisper = on end)
  Label(page, "Whisper:", x + 4, y - 104)
  TextSetting(page, 400, x + 120, y - 100,
    function() return FL.GetDB().summon.whisperText end,
    function(v) FL.GetDB().summon.whisperText = v end)
  Label(page, "%t = player you summon (your target),  %p = your name,  %z = zone.  Press Enter to save.\n"
    .. "The group message goes to raid, party or instance chat, whichever you are in.", x, y - 128)
  Button(page, "Test (print only)", 140, x, y - 160, function() FL.TestSummon() end)
end

local function BuildProcs(page)
  local x, y = 16, -10
  Header(page, "Procs (big alert while the buff is up)", x, y)
  local rows = {}
  for i = 1, 6 do
    local row = CreateFrame("Frame", nil, page)
    row:SetSize(WIDTH - 2 * x, 22)
    row:SetPoint("TOPLEFT", x, y - 18 - (i - 1) * 24)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.remove:SetSize(70, 20)
    row.remove:SetPoint("RIGHT", -4, 0)
    row.remove:SetText("Remove")
    row.remove:SetScript("OnClick", function()
      table.remove(FL.GetDB().procs, row.index)
      Apply()
    end)
    rows[i] = row
  end
  refreshers[#refreshers + 1] = function()
    local procs = FL.GetDB().procs
    for i, row in ipairs(rows) do
      local entry = procs[i]
      row.index = i
      if entry then
        row.icon:SetTexture(FL.SpellIcon(entry.ids[1]))
        row.text:SetText(("|cffffd100%s|r   %s  (ID %s)"):format(entry.label, FL.SpellName(entry.ids[1]),
          table.concat(entry.ids, ", ")))
        row:Show()
      else
        row:Hide()
      end
    end
  end
  local ay = y - 18 - 6 * 24 - 8
  Label(page, "Spell ID", x, ay - 4)
  local idBox = EditBox(page, 80, x + 54, ay, true)
  Label(page, "Label", x + 150, ay - 4)
  local labelBox = EditBox(page, 140, x + 190, ay)
  Button(page, "Add proc", 90, x + 344, ay + 1, function()
    local id = tonumber(idBox:GetText())
    if not id then FL.Print("enter a spell ID (see /fl ids)") return end
    local label = labelBox:GetText()
    if label == "" then label = FL.SpellName(id) end
    table.insert(FL.GetDB().procs, { ids = { id }, label = label:upper() })
    idBox:SetText("") labelBox:SetText("")
    idBox:ClearFocus() labelBox:ClearFocus()
    Apply()
  end)
  Label(page, "Find a buff's spell ID with \"Show spell IDs\" (General tab) while the buff is on you.", x, ay - 30)
end

---------------------------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------------------------
local TABS = {
  { "General", BuildGeneral }, { "Plates", BuildPlates }, { "Spells", BuildSpells },
  { "Stones", BuildStones }, { "Demons", BuildDemons }, { "Summon", BuildSummon }, { "Procs", BuildProcs },
}

local function CreateWindow()
  local f = CreateFrame("Frame", "ForeverLockSettings", UIParent)
  f:SetSize(WIDTH, HEIGHT)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()
  tinsert(UISpecialFrames, "ForeverLockSettings") -- Escape closes it

  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.06, 0.05, 0.09, 0.95)
  for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local edge = f:CreateTexture(nil, "BORDER")
    edge:SetColorTexture(0.58, 0.51, 0.79, 1)
    if side == "TOP" or side == "BOTTOM" then
      edge:SetPoint(side .. "LEFT") edge:SetPoint(side .. "RIGHT") edge:SetHeight(2)
    else
      edge:SetPoint("TOP" .. side) edge:SetPoint("BOTTOM" .. side) edge:SetWidth(2)
    end
  end
  local titleBar = f:CreateTexture(nil, "ARTWORK")
  titleBar:SetColorTexture(0.58, 0.51, 0.79, 0.25)
  titleBar:SetPoint("TOPLEFT", 2, -2)
  titleBar:SetPoint("TOPRIGHT", -2, -2)
  titleBar:SetHeight(28)
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 14, -9)
  title:SetText("|cff9482c9ForeverLock|r  Warlock Helper")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)

  local pages, tabButtons = {}, {}
  local function Select(index)
    for i, page in ipairs(pages) do
      page:SetShown(i == index)
      local text = tabButtons[i]:GetFontString()
      if i == index then
        tabButtons[i]:LockHighlight()
        if text then text:SetTextColor(1, 0.82, 0) end
      else
        tabButtons[i]:UnlockHighlight()
        if text then text:SetTextColor(1, 1, 1) end
      end
    end
  end
  local tx = 14
  for i, tab in ipairs(TABS) do
    local width = math.max(70, #tab[1] * 7 + 20)
    local button = Button(f, tab[1], width, tx, -36, function() Select(i) end)
    tabButtons[i] = button
    tx = tx + width + 4
    local page = CreateFrame("Frame", nil, f)
    page:SetPoint("TOPLEFT", 0, -66)
    page:SetPoint("BOTTOMRIGHT", 0, 44)
    tab[2](page)
    pages[i] = page
  end
  Button(f, "Close", 100, WIDTH - 116, -HEIGHT + 34, function() f:Hide() end)
  Select(1)

  f:SetScript("OnShow", Refresh)
  return f
end

function FL.ToggleUI()
  if not FL.GetDB() then return end
  window = window or CreateWindow()
  window:SetShown(not window:IsShown())
  if window:IsShown() then Refresh() end
end

-- Addon compartment (the addons button by the minimap).
function ForeverLock_OnCompartmentClick()
  FL.ToggleUI()
end

-- Options > AddOns entry with a button that opens the window.
local function RegisterOptions()
  if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
  local panel = CreateFrame("Frame")
  panel:Hide()
  local text = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  text:SetPoint("TOPLEFT", 16, -16)
  text:SetText("ForeverLock")
  local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  button:SetSize(180, 24)
  button:SetPoint("TOPLEFT", 16, -50)
  button:SetText("Open settings window")
  button:SetScript("OnClick", function()
    if SettingsPanel and SettingsPanel.Hide then pcall(SettingsPanel.Hide, SettingsPanel) end
    if not (window and window:IsShown()) then FL.ToggleUI() end
  end)
  pcall(function()
    local category = Settings.RegisterCanvasLayoutCategory(panel, "ForeverLock")
    Settings.RegisterAddOnCategory(category)
  end)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
  pcall(RegisterOptions)
end)
