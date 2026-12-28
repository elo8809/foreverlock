-- ForeverLock settings window. Opened with /fl, from the addon compartment (minimap addons button)
-- or from Options > AddOns > ForeverLock.

local FL = _G.ForeverLock
if not FL then return end

local WIDTH, HEIGHT = 520, 832
local window
local refreshers = {}

local function Refresh()
  for _, refresh in ipairs(refreshers) do pcall(refresh) end
end

local function Apply()
  FL.Build()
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

-- Checkbox bound to "disabled[key]" (checked = shown) or to a custom getter/setter.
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
  slider:SetSize(200, 14)
  slider:SetPoint("TOPLEFT", x + 150, y + 2)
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

---------------------------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------------------------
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

  local y = -44
  local x = 16

  -- Spec
  Header(f, "Spec (DoT set)", x, y)
  local specLabel = Label(f, "", x + 300, y - 22)
  local specButtons = {}
  local specs = { { "auto", "Auto" }, { "aff", "Affliction" }, { "demo", "Demonology" }, { "destro", "Destruction" } }
  for i, spec in ipairs(specs) do
    local button = Button(f, spec[2], 70, x + (i - 1) * 74, y - 18, function()
      FL.GetDB().spec = spec[1]
      Apply()
    end)
    specButtons[spec[1]] = button
  end
  refreshers[#refreshers + 1] = function()
    local current = FL.GetDB().spec
    for key, button in pairs(specButtons) do
      if key == current then button:LockHighlight() else button:UnlockHighlight() end
    end
    specLabel:SetText("active: |cffffd100" .. tostring(FL.spec or "?") .. "|r")
  end

  -- DoT plate
  y = y - 54
  Header(f, "Missing DoT plate", x, y)
  local dots = {
    { "curse", "Curses (grouped)", 440892 }, { "bane", "Banes (grouped)", 980 }, { "corruption", "Corruption", 172 },
    { "siphon", "Siphon Life", 18265 }, { "immolate", "Immolate", 348 },
  }
  for i, d in ipairs(dots) do
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    ToggleCheck(f, d[2], d[1], x + col * 165, y - 18 - row * 24, FL.SpellIcon(d[3]))
  end

  -- Cooldowns
  y = y - 74
  Header(f, "Cooldown plate (class | racials | trinkets)", x, y)
  local cds = {
    { "amplify", "Amplify Curse", 18288 }, { "deathcoil", "Death Coil", 6789 }, { "feldom", "Fel Domination", 18708 },
    { "howl", "Howl of Terror", 5484 }, { "shadowburn", "Shadowburn", 17877 }, { "conflag", "Conflagrate", 17962 },
    { "shadowward", "Shadow Ward", 6229 }, { "racials", "Racials (Eureka! etc.)", nil }, { "trinkets", "Trinkets", nil },
  }
  for i, d in ipairs(cds) do
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    ToggleCheck(f, d[2], d[1], x + col * 165, y - 18 - row * 24, d[3] and FL.SpellIcon(d[3]) or nil)
  end

  -- Display
  y = y - 98
  Header(f, "Display", x, y)
  ToggleCheck(f, "Range plate (green = in range, red = out of range)", "range", x, y - 18)
  y = y - 24
  ToggleCheck(f, "Mana bar (blue, with %)", "mana", x, y - 18)
  y = y - 24
  ToggleCheck(f, "Soulstone plate (click: create / use on target, with cooldown)", "soul", x, y - 18, FL.SpellIcon(693))
  y = y - 24
  Check(f, "Always show plates (also without a target / out of combat)", x, y - 18,
    function() return FL.GetDB().alwaysShow end,
    function(on) FL.GetDB().alwaysShow = on end)
  Check(f, "Never hide the cooldown plate", x, y - 42,
    function() return FL.GetDB().alwaysCds end,
    function(on) FL.GetDB().alwaysCds = on end)
  Check(f, "Never hide the mana bar", x, y - 66,
    function() return FL.GetDB().alwaysMana end,
    function(on) FL.GetDB().alwaysMana = on end)
  local sy = y - 98
  local function SizeSlider(text, key, minV, maxV)
    Slider(f, text, x + 4, sy, minV, maxV, 1,
      function() return FL.GetDB().size[key] end,
      function(v) FL.GetDB().size[key] = v end)
    sy = sy - 24
  end
  SizeSlider("DoT icon size", "dots", 20, 80)
  SizeSlider("Cooldown icon size", "cds", 16, 64)
  SizeSlider("Proc icon size", "proc", 32, 140)
  SizeSlider("Range chip size", "range", 14, 48)
  SizeSlider("Soulstone button size", "soul", 20, 64)
  Slider(f, "GCD bar width", x + 4, sy, 80, 400, 5,
    function() return FL.GetDB().gcdWidth end,
    function(v) FL.GetDB().gcdWidth = v end)
  sy = sy - 24
  Slider(f, "Mana bar width", x + 4, sy, 80, 400, 5,
    function() return FL.GetDB().manaWidth end,
    function(v) FL.GetDB().manaWidth = v end)
  sy = sy - 24
  Slider(f, "Overall scale", x + 4, sy, 0.5, 2, 0.05,
    function() return FL.GetDB().scale.dots end,
    function(v)
      local scale = FL.GetDB().scale
      scale.dots, scale.cds, scale.proc, scale.gcd, scale.range, scale.mana, scale.soul = v, v, v, v, v, v, v
    end, "%.2f")

  -- Procs
  y = sy - 34
  Header(f, "Procs (big alert while the buff is up)", x, y)
  local rows = {}
  for i = 1, 4 do
    local row = CreateFrame("Frame", nil, f)
    row:SetSize(WIDTH - 2 * x, 22)
    row:SetPoint("TOPLEFT", x, y - 16 - (i - 1) * 24)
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
  local ay = y - 16 - 4 * 24 - 4
  Label(f, "Spell ID", x, ay - 4)
  local idBox = EditBox(f, 80, x + 54, ay, true)
  Label(f, "Label", x + 150, ay - 4)
  local labelBox = EditBox(f, 140, x + 190, ay)
  Button(f, "Add proc", 90, x + 344, ay + 1, function()
    local id = tonumber(idBox:GetText())
    if not id then FL.Print("enter a spell ID (see /fl ids)") return end
    local label = labelBox:GetText()
    if label == "" then label = FL.SpellName(id) end
    table.insert(FL.GetDB().procs, { ids = { id }, label = label:upper() })
    idBox:SetText("") labelBox:SetText("")
    idBox:ClearFocus() labelBox:ClearFocus()
    Apply()
  end)

  -- Bottom buttons
  local moveButton = Button(f, "Move frames", 120, x, -HEIGHT + 38, function()
    FL.SetEditing(not FL.IsEditing())
    Refresh()
  end)
  refreshers[#refreshers + 1] = function()
    moveButton:SetText(FL.IsEditing() and "Lock frames" or "Move frames")
  end
  Button(f, "Show spell IDs", 120, x + 126, -HEIGHT + 38, function() SlashCmdList.FOREVERLOCK("ids") end)
  Button(f, "Reset all", 100, x + 252, -HEIGHT + 38, function()
    FL.Reset()
    Refresh()
    FL.Print("reset")
  end)
  Button(f, "Close", 100, WIDTH - x - 100, -HEIGHT + 38, function() f:Hide() end)

  f:SetScript("OnShow", Refresh)
  return f
end

function FL.ToggleUI()
  if not FL.GetDB() then return end
  window = window or CreateWindow()
  window:SetShown(not window:IsShown())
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
