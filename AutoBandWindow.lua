AutoBandWindow = {}

AutoBandWindow.name = "AutoBandWindow"
AutoBandWindow.mapicon_name = "AutoBandMapIcon"
AutoBandWindow.warband_disabled_label_name = AutoBandWindow.name .. "WarbandDisabledLabel"

AutoBandWindow.SelectedTab = AB_const.TABS_TOOLS

-- The sidebar sets the display order. Callers select pages by stable tab ID.
AutoBandWindow.Tabs = {}
local function page(id, name, label, key, module, first_edit)
    AutoBandWindow.Tabs[id] = {
        button = "AutoBandWindowTabs" .. name, window = "AutoBandWindow" .. name .. "Tab",
        label = label, page = key, module = module, first_edit = first_edit,
    }
end
page(AB_const.TABS_TOOLS, "Tools", "Warband", "tools", AutoBandWindowTools)
page(AB_const.TABS_RECRUITMENT, "Recruitment", "Recruitment", "recruitment", AutoBandWindowRecruitment,
    "AutoBandWindowRecruitmentTabFormatEditBox")
page(AB_const.TABS_MEMBERS, "Members", "Members", "members")
page(AB_const.TABS_TEMPLATE, "Template", "Templates", "templates", AutoBandWindowTemplate)
page(AB_const.TABS_CONFIG, "Config", "Roles & ranks", "config", AutoBandWindowConfig)
page(AB_const.TABS_PLACEMENT, "Placement", "Role spread", "placement", nil, "AutoBandWindowTemplateTabDistanceEditBox")
page(AB_const.TABS_CHAT, "Chat", "Chat & PMs", "chat", nil, "AutoBandWindowConfigTabPrefixEditBox")
page(AB_const.TABS_REALM, "Realm", "Realm", "realm", AutoBandWindowRealm, "AutoBandWindowRealmTabRefreshEditBox")
AutoBandWindow.WIDTH = 780
AutoBandWindow.HEIGHT = 698

-- Templates supplies its own footer.
local FOOTER = { "PageDefaultsButton", "PresetLabel", "VersionLabel" }

local C = AutoBandWindowCommon
local legacy = AutoBandWindowLegacy
local PM_CHECK = AutoBandWindow.name .. "PmBlockCheckBox"
local PM_LABEL = AutoBandWindow.name .. "PmBlockLabel"
local WB_CHECK = AutoBandWindow.name .. "WarbandCheckBox"
local WB_LABEL = AutoBandWindow.name .. "WarbandLabel"
local SOLO_CHECK = AutoBandWindow.name .. "PauseSoloCheckBox"
local SOLO_LABEL = AutoBandWindow.name .. "PauseSoloLabel"
local PRESET_LABEL = AutoBandWindow.name .. "PresetLabel"

local function is_warband_disabled()
    return type(AutoBand) == "table"
        and type(AutoBand.is_warband_enabled) == "function"
        and not AutoBand.is_warband_enabled()
end

local function window_exists(name)
    if type(DoesWindowExist) ~= "function" then
        return true
    end
    local ok, exists = pcall(DoesWindowExist, name)
    return ok and exists == true
end

function AutoBandWindow.showing()
    return WindowGetShowing(AutoBandWindow.name)
end

function AutoBandWindow.RefreshWarbandEnabledState()
    local title_label_name = AutoBandWindow.name .. "TitleBarText"
    if not window_exists(title_label_name) or not window_exists(AutoBandWindow.warband_disabled_label_name) then
        return false
    end
    LabelSetText(title_label_name, L"AutoBand")
    local status = AutoBand.warband_status()
    if legacy and legacy.Active() then legacy.Title(status) end
    LabelSetText(AutoBandWindow.warband_disabled_label_name, towstring(status or ""))
    LabelSetTextColor(AutoBandWindow.warband_disabled_label_name, 255, 128, 64)
    WindowSetShowing(AutoBandWindow.warband_disabled_label_name, status ~= nil)
    return true
end

-- Old Legacy places the global switches in More. The other layouts keep them on the main window.
function AutoBandWindow.RefreshGlobalStrip()
    AutoBandWindowTools.RefreshRecruitAction()
    if not window_exists(PM_CHECK) or not AutoBandWindow.showing() then
        return false
    end
    local blocking = AutoBand.is_pm_block_active()
    C.check(PM_CHECK, blocking)
    local native = legacy and legacy.Active()
    C.label(PM_LABEL, native and "Block AutoBand PMs" or "Block PMs", blocking and C.WARN or C.TEXT)
    if AutoBandWindow.SelectedTab == AB_const.TABS_CHAT or native then
        C.label(AutoBandWindowTools.name .. "PmLimitHeader",
            blocking and "Outgoing PMs (blocked)" or "Outgoing PMs", blocking and C.WARN or C.HEADER)
    end
    C.check(SOLO_CHECK, AutoBand.saved.allow_solo == false)
    C.label(SOLO_LABEL, native and "Pause while solo" or "Pause solo", C.TEXT)
    C.check(WB_CHECK, not is_warband_disabled())
    C.label(WB_LABEL, native and "Warband features" or "Warband", C.TEXT)
    AutoBandWindow.RefreshWarbandEnabledState()
    return true
end

local function preset_name()
    local name = AutoBand.template_active_key
    if (name == nil or name == "") and type(AutoBand.saved) == "table" then
        name = AutoBand.saved.active_template_selection
    end
    if name == nil or name == "" then
        name = AB_const.EMPTY_TEMPLATE
    end
    return tostring(name)
end

-- "(modified)" is shown only for a named saved preset: <Automatic> is not a saved
-- preset, so the footer never flags it (display only; the real dirty flags and Save
-- availability are left as they are).
local function preset_shows_modified()
    local modified = AutoBand.template_settings_dirty == true or
        (type(AutoBandWindowTemplate) == "table" and AutoBandWindowTemplate.modified == true)
    return modified and preset_name() ~= AB_const.EMPTY_TEMPLATE
end

-- The footer label is 264 wide (font_clear_small); long template names are shortened
-- with "..." until the measured text fits 256 (C.fit_text: cached, bounded). Without
-- text measuring the name is cut to 16 characters. The tooltip shows the full text.
local PRESET_FIT = { max_w = 256, fallback_chars = 16, cache = {} }
local PRESET_W, VERSION_W = 264, 80

local function fitted_preset_text(name, suffix)
    return C.fit_text(PRESET_LABEL, "Preset: ", name, suffix, PRESET_FIT)
end

function AutoBandWindow.RefreshPresetLabel()
    if not window_exists(PRESET_LABEL) or not AutoBandWindow.showing() then
        return false
    end
    local modified = preset_shows_modified()
    local suffix = modified and " (modified)" or ""
    C.label(PRESET_LABEL, fitted_preset_text(preset_name(), suffix), modified and C.WARN or C.DIM)
    C.match_text_height(PRESET_LABEL, PRESET_W)
    return true
end

function AutoBandWindow.Initialize()
    if legacy then legacy.RegisterWindowEvents() end
    AutoBandWindow.RefreshWarbandEnabledState()
    for _, tab in ipairs(AutoBandWindow.Tabs) do
        ButtonSetText(tab.button, towstring(tab.label))
    end
    ButtonSetCheckButtonFlag(PM_CHECK, true)
    ButtonSetCheckButtonFlag(WB_CHECK, true)
    ButtonSetCheckButtonFlag(SOLO_CHECK, true)
    ButtonSetText(AutoBandWindow.name .. "PageDefaultsButton", L"Restore Defaults")
    C.label(AutoBandWindow.name .. "VersionLabel", "v" .. AB_const.VERSION, C.DIM)
    C.match_text_height(AutoBandWindow.name .. "VersionLabel", VERSION_W)
    WindowSetShowing(AutoBandWindow.mapicon_name, AutoBand.saved.displayicon == true)
    AutoBandWindow.show_selected_tab()
end

local function close_template_dialogs()
    if AutoBandWindowTemplate and AutoBandWindowTemplate.CloseDialogs then
        AutoBandWindowTemplate.CloseDialogs()
    end
end

function AutoBandWindow.OnHidden()
    close_template_dialogs()
    if AutoBandWindowArrivals then AutoBandWindowArrivals.Close() end
    if legacy then
        legacy.SavePosition()
        legacy.CloseMore()
    end
end

function AutoBandWindow.Hide()
    AutoBandWindow.OnHidden()
    WindowSetShowing(AutoBandWindow.name, false)
end

function AutoBandWindow.SuspendForSolo()
    if AutoBandWindowArrivals then AutoBandWindowArrivals.SuspendForSolo() end
    close_template_dialogs()
    if AutoBandWindowScoreboardPreview then AutoBandWindowScoreboardPreview.Hide() end
    if AutoBandWindowLeaderPromotionPopup then AutoBandWindowLeaderPromotionPopup.Hide() end
end

function AutoBandWindow.Show()
    WindowSetShowing(AutoBandWindow.name, true)
    if legacy and not legacy.Active() then legacy.FitSidebar() end
    AutoBandWindow.show_selected_tab()
end

-- These pages share handlers and saved keys.
local function refresh_page(tab, opts)
    if tab.page == "members" then
        AutoBandWindowTools.RefreshMembers()
        AutoBandWindowConfig.RefreshMembers()
    elseif tab.page == "placement" then
        AutoBandWindowTemplate.RefreshPlacement(opts)
    elseif tab.page == "chat" then
        AutoBandWindowConfig.RefreshChat(opts)
        AutoBandWindowTools.RefreshPm(opts)
    elseif tab.module and type(tab.module.Refresh) == "function" then
        tab.module.Refresh(opts)
    end
end

-- Page entry refreshes clean fields without replacing edits on a parked control.
function AutoBandWindow.show_selected_tab(switching)
    local classic = legacy and legacy.Active()
    if classic then AutoBandWindow.SelectedTab = legacy.Tab(AutoBandWindow.SelectedTab) end
    if not switching and AutoBandWindowArrivals and AutoBandWindow.SelectedTab ~= AB_const.TABS_TOOLS then
        AutoBandWindowArrivals.Close()
    end
    if AutoBandWindow.Tabs[AutoBandWindow.SelectedTab] == nil then
        AutoBandWindow.SelectedTab = AB_const.TABS_TOOLS
    end
    if AutoBandWindow.SelectedTab ~= AB_const.TABS_TEMPLATE then close_template_dialogs() end
    if classic then legacy.Page(AutoBandWindow.SelectedTab) end
    local shell_footer = AutoBandWindow.SelectedTab ~= AB_const.TABS_TEMPLATE
    for _, control in ipairs(FOOTER) do
        local hide_preset = classic and legacy.Compact() and control == "PresetLabel"
        WindowSetShowing(AutoBandWindow.name .. control, shell_footer and not hide_preset)
    end
    for index, tab in ipairs(AutoBandWindow.Tabs) do
        if index ~= AutoBandWindow.SelectedTab and not (classic and legacy.ExtraVisible(index)) then
            WindowSetShowing(tab.window, false)
        end
        local selected = index == AutoBandWindow.SelectedTab
        ButtonSetPressedFlag(tab.button, selected)
        WindowSetShowing(tab.button .. "Active", selected)
    end
    local tab = AutoBandWindow.Tabs[AutoBandWindow.SelectedTab]
    if switching or (classic and legacy.Compact()) then
        -- Old Legacy hosts the prefix, PM limits and distance in More.
        -- Its main tabs must not reload the edit boxes in that window.
        refresh_page(tab, {})
        WindowSetShowing(tab.window, true)
    elseif tab.module then
        tab.module.Show()
    else
        refresh_page(tab, {})
        WindowSetShowing(tab.window, true)
    end
    if classic then
        if legacy.Compact() and tab.page == "config" then AutoBandWindowTemplate.RefreshPlacement({}) end
        legacy.Refresh()
        legacy.RefreshMore()
    end
    -- RoR selects the first edit box on page entry. Keep Tab navigation intact
    -- and leave focus alone during ordinary refreshes.
    if tab.first_edit and type(WindowAssignFocus) == "function" and AutoBandWindow.showing() then
        WindowAssignFocus(tab.first_edit, false)
    end
    if classic and type(WindowAssignFocus) == "function" and AutoBandWindow.showing() then
        for _, name in ipairs({"TemplateTabDistanceEditBox", "ConfigTabPrefixEditBox", "ToolsTabPmCountEditBox"}) do
            WindowAssignFocus(AutoBandWindow.name .. name, false)
        end
    end
    AutoBandWindow.RefreshGlobalStrip()
    AutoBandWindow.RefreshPresetLabel()
end

-- Redraw the visible page, strip and footer after a setting changed elsewhere (slash
-- command, preset load, promotion). A hidden window is redrawn on its next Show().
function AutoBandWindow.RefreshVisiblePage(opts)
    if AutoBandWindowArrivals then AutoBandWindowArrivals.Refresh() end
    if not window_exists(AutoBandWindow.name) or not AutoBandWindow.showing() then
        AutoBandWindowTools.RefreshRecruitAction()
        return false
    end
    AutoBandWindow.RefreshGlobalStrip()
    AutoBandWindow.RefreshPresetLabel()
    local tab = AutoBandWindow.Tabs[AutoBandWindow.SelectedTab]
    if tab then
        opts = type(opts) == "table" and opts or {}
        refresh_page(tab, opts)
        if legacy then legacy.RefreshMore(opts) end
        if legacy and legacy.Compact() then
            if tab.page == "config" then AutoBandWindowTemplate.RefreshPlacement(opts) end
            legacy.Refresh()
        end
    end
    return true
end

-- Channel changes also affect the floating button when the settings are closed.
function AutoBandWindow.RefreshChannelControls()
    if not window_exists(AutoBandWindow.name) or not AutoBandWindow.showing() then
        AutoBandWindowTools.RefreshRecruitAction()
        return false
    end
    if AutoBandWindow.SelectedTab == AB_const.TABS_TOOLS then
        AutoBandWindowTools.RefreshSearchChannelControls()
        AutoBandWindowTools.RefreshActionButtons(true)
    else
        AutoBandWindowTools.RefreshRecruitAction()
    end
    return true
end

-- Group/warband/vote lifecycle events: only the visible page's action buttons.
function AutoBandWindow.RefreshActionAvailability()
    if AutoBandWindowArrivals then AutoBandWindowArrivals.Refresh() end
    local visible = window_exists(AutoBandWindow.name) and AutoBandWindow.showing()
    if visible and legacy and legacy.Compact() then
        if legacy.OptionsVisible() then AutoBandWindowTools.RefreshActionButtons(true) end
        if legacy.ExtraVisible(AB_const.TABS_REALM) then AutoBandWindowRealm.RefreshActionButtons(true) end
    end
    if visible and (AutoBandWindow.SelectedTab == AB_const.TABS_TOOLS or AutoBandWindow.SelectedTab == AB_const.TABS_MEMBERS) then
        AutoBandWindowTools.RefreshActionButtons(true)
        if legacy and legacy.Compact() then legacy.Refresh() end
        return true
    end
    AutoBandWindowTools.RefreshRecruitAction()
    if not visible then return false end
    if AutoBandWindow.SelectedTab == AB_const.TABS_TEMPLATE or AutoBandWindow.SelectedTab == AB_const.TABS_PLACEMENT then
        AutoBandWindowTemplate.RefreshActionButtons(true)
    elseif AutoBandWindow.SelectedTab == AB_const.TABS_REALM then
        AutoBandWindowRealm.RefreshActionButtons(true)
    end
    return true
end

function AutoBandWindow.SelectTab(index)
    if AutoBandWindow.Tabs[index] == nil then
        return
    end
    AutoBandWindow.SelectedTab = index
    if AutoBandWindow.showing() then
        AutoBandWindow.show_selected_tab()
    else
        AutoBandWindow.Show()
    end
end

function AutoBandWindow.OnLButtonUpTab()
    AutoBandWindow.SelectTab(WindowGetId(SystemData.ActiveWindow.name))
end

-- Promotion safety popup ("Open rules") lands here.
function AutoBandWindow.ShowConfigTab()
    AutoBandWindow.SelectTab(AB_const.TABS_CONFIG)
end

function AutoBandWindow.toggle_mapicon(value)
    if value == nil then
        AutoBand.saved.displayicon = not WindowGetShowing(AutoBandWindow.mapicon_name)
    else
        AutoBand.saved.displayicon = value == true
    end
    WindowSetShowing(AutoBandWindow.mapicon_name, AutoBand.saved.displayicon == true)
end

-- Global strip handlers ----------------------------------------------------------
function AutoBandWindow.OnPauseSoloCheckBox()
    AutoBand.set_allow_solo(not ButtonGetPressedFlag(SOLO_CHECK))
end

function AutoBandWindow.OnClickPauseSoloLabel()
    C.label_toggle(SOLO_CHECK, AutoBandWindow.OnPauseSoloCheckBox)
end

function AutoBandWindow.OnPauseSoloMouseOver()
    C.show_tooltip("Pause warband actions while solo.")
end

function AutoBandWindow.OnPmBlockCheckBox()
    AutoBand.set_block_outgoing_pms(ButtonGetPressedFlag(PM_CHECK) == true)
    AutoBandWindow.RefreshGlobalStrip()
end

function AutoBandWindow.OnClickPmBlockLabel()
    C.label_toggle(PM_CHECK, AutoBandWindow.OnPmBlockCheckBox)
end

function AutoBandWindow.OnPmBlockMouseOver()
    C.show_tooltip("Stops AutoBand's outgoing PMs. Enable if its tells trigger mutes.")
end

function AutoBandWindow.OnWarbandCheckBox()
    AutoBand.set_warband_enabled(ButtonGetPressedFlag(WB_CHECK) == true)
    AutoBandWindow.RefreshVisiblePage()
end

function AutoBandWindow.OnClickWarbandLabel()
    C.label_toggle(WB_CHECK, AutoBandWindow.OnWarbandCheckBox)
end

function AutoBandWindow.OnWarbandMouseOver()
    C.show_tooltip("Turns on auto-kick, organizing and adverts.")
end

function AutoBandWindow.OnStripMouseOverEnd()
    C.hide_tooltip()
end

function AutoBandWindow.OnWarbandDisabledMouseOver()
    local status = AutoBand.warband_status()
    if status == "OFF" then
        C.show_tooltip("Warband features are off. Right-click for the menu.")
    elseif status == "PAUSED" then
        C.show_tooltip("Resumes when you join a party or warband. Right-click for the menu.")
    end
end

function AutoBandWindow.OnWarbandDisabledMouseOverEnd()
    C.hide_tooltip()
end

function AutoBandWindow.OnWarbandDisabledRightClick()
    if not AutoBand.warband_status() then
        return
    end
    C.hide_tooltip()
    if type(AutoBand) == "table" and type(AutoBand.HandleIconRightClick) == "function" then
        AutoBand.HandleIconRightClick({ include_open_window = false })
    end
end

-- Footer ----------------------------------------------------------------------------
function AutoBandWindow.OnPageDefaults()
    local tab = AutoBandWindow.Tabs[AutoBandWindow.SelectedTab]
    if not tab then
        return
    end
    if tab.module and type(tab.module.BeforePageDefaults) == "function" then
        tab.module.BeforePageDefaults()
    end
    local layout = legacy and legacy.Active() and (legacy.Compact() and "oldlegacy" or "legacy") or nil
    AutoBand.reset_settings_page(tab.page,layout)
end

local PAGE_DEFAULTS_TIPS = {
    tools = "settings",
    chat = "settings",
    placement = "settings",
    members = "settings",
    recruitment = "message format",
    config = "settings",
    realm = "settings (not markgroups)",
}

function AutoBandWindow.OnPageDefaultsMouseOver()
    if legacy and legacy.Active() then return C.show_tooltip("Restore this tab's settings.") end
    local tab = AutoBandWindow.Tabs[AutoBandWindow.SelectedTab]
    local scope = tab and PAGE_DEFAULTS_TIPS[tab.page] or "this page"
    C.show_tooltip("Resets this tab's " .. scope .. ".")
end

function AutoBandWindow.OnPresetLabelClick()
    AutoBandWindow.SelectTab(AB_const.TABS_TEMPLATE)
end

function AutoBandWindow.OnPresetLabelMouseOver()
    C.show_tooltip("Opens Templates; preset " .. preset_name() .. (preset_shows_modified() and " (modified)" or "") .. ".")
end

-- Tabs and version: one short line each.
local TAB_TIPS = {
    tools = "Recruit players and organize groups.",
    members = "Check members and set automatic removal rules.",
    templates = "Set group slots, careers and role caps.",
    config = "Set role, rank and priority rules.",
    placement = "Choose how players are distributed across groups.",
    recruitment = "Write and preview recruitment adverts.",
    chat = "Set chat colours, prefix and whisper limits.",
    realm = "Population, warband leaders, markgroups and rank data.",
}

function AutoBandWindow.OnTabMouseOver()
    local name = C.active_window()
    for _, tab in ipairs(AutoBandWindow.Tabs) do
        if tab.button == name then
            C.show_tooltip(TAB_TIPS[tab.page])
        end
    end
end

function AutoBandWindow.OnVersionMouseOver()
    C.show_tooltip("AutoBand version.")
end

function AutoBandWindow.OnFooterMouseOverEnd()
    C.hide_tooltip()
end
