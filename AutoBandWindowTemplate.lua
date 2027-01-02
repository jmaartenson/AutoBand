-- The sidebar and both native layouts share the same grid and edit state.
AutoBandWindowTemplate = {}

AutoBandWindowTemplate.name = "AutoBandWindowTemplateTab"
AutoBandWindowTemplate.combobox_name = AutoBandWindowTemplate.name .. "ComboBox"
AutoBandWindowTemplate.applybutton_name = AutoBandWindowTemplate.name .. "ApplyButton"
AutoBandWindowTemplate.orgbutton_name = AutoBandWindowTemplate.name .. "OrgButton"
AutoBandWindowTemplate.orgselectedbutton_name = AutoBandWindowTemplate.name .. "OrgSelectedButton"
AutoBandWindowTemplate.deletebutton_name = AutoBandWindowTemplate.name .. "DeleteButton"
AutoBandWindowTemplate.savebutton_name = AutoBandWindowTemplate.name .. "SaveButton"
AutoBandWindowTemplate.defaultcheckbox_name = AutoBandWindowTemplate.name .. "DefaultCheckBox"
AutoBandWindowTemplate.rightclicktemplatecheckbox_name = AutoBandWindowTemplate.name .. "RightClickTemplateMenuCheckBox"

AutoBandWindowTemplate.group_roles = {}
AutoBandWindowTemplate.group_checkbox = {}
AutoBandWindowTemplate.modified = false
AutoBandWindowTemplate.combo_items = {}
AutoBandWindowTemplate.role_limit_warning_text = nil

local C = AutoBandWindowCommon
local P = AutoBandWindowTemplate.name
local refreshing = false
-- Keep the role independent of the displayed text, icon and career toggle.
local slots = {}
local careers_enabled = false
local role_names = { tank = "Tank", healer = "Heal", dps = "DPS", mdps = "mDPS", rdps = "rDPS" }

local function slot_role(label, keep_disabled)
    local slot = slots[label]
    if not slot then return AB_const.LABEL_EMPTY end
    if (careers_enabled or keep_disabled) and slot.careerLine then
        return AB_careers.reservation_role(slot.careerLine, slot.role, AutoBand.saved)
    end
    return slot.role
end

local function refresh_career_hint()
    local hint = "Click to cycle roles. Right-click to go back."
    if careers_enabled then
        hint = "Left-click for a role. Right-click for a career."
    end
    C.label(P .. "CareerHint", hint, C.DIM)
end
local refresh_placement -- defined with the placement handlers below

-- Four centred columns. Row bands in the XML sit two units above each slot.
AutoBandWindowTemplate.GRID = { x = 33, col = 138, caption_y = 90, first_row_y = 120, box_y = 302, row = 30, slot_w = 120, slot_h = 24 }

-- Organizer focus (Aggregate spreads this role across groups), see AB_template.
AutoBandWindowTemplate.focus_roles = {
    { role = AB_const.HEALER, label = "Healer" },
    { role = AB_const.TANK, label = "Tank" },
    { role = AB_const.MDPS, label = "mDPS" },
    { role = AB_const.RDPS, label = "rDPS" },
}
AutoBandWindowTemplate.algo_modes = {
    { mode = AB_const.MODE_SPREAD, label = "Spread" },
    { mode = AB_const.MODE_AGGREGATE, label = "Aggregate" },
}

local template_control_tooltips = {
    CareerCheckBox = "Mix roles and specific careers in the same group.",
    CareerLabel = "Mix roles and specific careers in the same group.",
    CareerHint = "Save the template and enable Auto enforce under Roles & ranks to reserve careers.",
    ComboBoxLabel = "Saved group layouts and role settings.",
    RolesHeader = "Role caps for the whole warband.",
    PlacementHeader = "How Organize places players into groups.",
    OrganizeHeader = "Organize with the default or selected template.",
    IconHeader = "Choose what the AutoBand icon does.",
    ComboBox = "Template to edit or use.",
    DefaultCheckBox = "Template used by Organize WB.",
    DefaultLabel = "Template used by Organize WB.",
    OrgSelectedButton = "Organizes with the selected template.",
    OrgButton = "Organizes with the default template.",
    RightClickTemplateMenuCheckBox = "Adds templates to the icon menu.",
    RightClickTemplateMenuLabel = "Adds templates to the icon menu.",
    SaveButton = "Saves the layout and settings as a template.",
    ApplyButton = "Organizes using this layout.",
    MapIconCheckBox = "Shows the AutoBand icon.",
    MapIconLabel = "Shows the AutoBand icon.",
    LeftClickOrganizeCheckBox = "Left-click the AutoBand icon to organize, right-click for settings.",
    LeftClickOrganizeLabel = "Left-click the AutoBand icon to organize, right-click for settings.",
    AlgoLabel = "Spread evens roles out; Aggregate fills groups.",
    AlgoComboBox = "Spread evens roles out; Aggregate fills groups.",
    FocusLabel = "Keeps a role even across groups (Aggregate).",
    FocusComboBox = "Keeps a role even across groups (Aggregate).",
    GuildGroupingCheckBox = "Groups members of your guild together when you organize, even as an assistant.",
    GuildGroupingLabel = "Groups members of your guild together when you organize, even as an assistant.",
    DistanceLabel = "Distance used by right-click Organize.",
    DistanceEditBox = "Distance used by right-click Organize.",
    DistanceApplyButton = "Distance used by right-click Organize.",
}

local template_role_limit_tooltips = {
    RolesLabel = "Roles in this layout vs. the caps.",
}

local CAP_TIPS = {
    Tanks = "Tank cap (caps total 24).",
    Healers = "Healer cap (caps total 24).",
    Dps = "DPS cap (caps total 24).",
}
local CAP_ALIASES = {
    TanksLabel = "Tanks", TanksValueLabel = "Tanks", ButtonPlusTanks = "Tanks", ButtonMinusTanks = "Tanks",
    HealersLabel = "Healers", HealersValueLabel = "Healers", ButtonPlusHealers = "Healers", ButtonMinusHealers = "Healers",
    DpsLabel = "Dps", DpsValueLabel = "Dps", ButtonPlusDps = "Dps", ButtonMinusDps = "Dps",
}

local function template_delete_button_tooltip_text()
    local selected = AutoBandWindowTemplate.selected_combobox()
    if AutoBandWindowTemplate.is_special_template(selected) then
        return "Resets the caps to defaults."
    end
    return "Deletes the selected template."
end

-- Action gates (cheap; same permissions as the core commands).
local function warband_enabled()
    return AutoBand.is_warband_enabled() == true
end

local ACTIONS = {}

function ACTIONS.ApplyButton()
    if AutoBandWindowTemplate.selected_combobox() == AB_const.CURRENT_WB then
        return false, "Already the current warband."
    end
    if not warband_enabled() then
        return false, "Warband features are off."
    end
    if not AutoBand.actions_enabled() then return false, "Paused while solo." end
    if not (AutoBand.is_wb_leader() == true or AutoBand.debugon == true) then
        return false, "Leader only."
    end
    return true
end

function ACTIONS.OrgSelectedButton()
    local selected = AutoBandWindowTemplate.selected_combobox()
    local templates = type(AutoBand.saved.templates) == "table" and AutoBand.saved.templates or {}
    if AutoBandWindowTemplate.is_special_template(selected) or templates[selected] == nil then
        return false, "Select a saved template."
    end
    return ACTIONS.OrgButton()
end
-- Organize WB: same gate as the Tools button and /ab org (Warband features,
-- leader or assistant).
function ACTIONS.OrgButton()
    if not warband_enabled() then
        return false, "Warband features are off."
    end
    if not AutoBand.actions_enabled() then return false, "Paused while solo." end
    if not (AutoBand.is_wb_leader() == true or AutoBand.is_assistant() == true or AutoBand.debugon == true) then
        return false, "Leader or assistant only."
    end
    return true
end

local gated_buttons = { "ApplyButton", "OrgSelectedButton", "OrgButton" }
function AutoBandWindowTemplate.RefreshActionButtons(changes_only)
    for _, button in ipairs(gated_buttons) do
        local ok = ACTIONS[button]()
        C.set_action_enabled(P .. button, ok, changes_only)
    end
end

local function template_tooltip_text_for_control(control_name)
    if control_name == "DeleteButton" then
        return template_delete_button_tooltip_text()
    end
    if control_name then
        control_name = string.gsub(control_name, "DisabledHover$", "")
    end
    local text = template_control_tooltips[control_name]
    if text == nil and control_name and CAP_ALIASES[control_name] then
        text = CAP_TIPS[CAP_ALIASES[control_name]]
    end
    local action = ACTIONS[control_name]
    if text and action then
        local ok, reason = action()
        if not ok then
            text = text .. "\nUnavailable: " .. tostring(reason)
        end
    end
    if text and (control_name == "FocusLabel" or control_name == "FocusComboBox") and
        AutoBand.saved.org_algo_mode ~= AB_const.MODE_AGGREGATE then
        text = text .. "\nUnavailable: Only used by Aggregate."
    end
    return text
end

local function template_show_control_tooltip(control_name)
    local text = template_tooltip_text_for_control(control_name)
    if type(text) == "string" and text ~= "" then
        C.show_tooltip(text)
    end
end

local function template_count_current_layout_roles()
    local counts = { tank = 0, healer = 0, mdps = 0, rdps = 0, dps = 0 }
    for gid = 1, AB_const.MAX_WB_GROUPS do
        local checkbox_name = AutoBandWindowTemplate.group_checkbox and AutoBandWindowTemplate.group_checkbox[gid]
        local role_group = AutoBandWindowTemplate.group_roles and AutoBandWindowTemplate.group_roles[gid]
        if checkbox_name and role_group and ButtonGetPressedFlag(checkbox_name) then
            for pid = 1, AB_const.GROUP_SIZE do
                local labelname = role_group[pid]
                local role = labelname and slot_role(labelname) or nil
                if counts[role] then counts[role] = counts[role] + 1 end
            end
        end
    end
    counts.dps = counts.dps + counts.mdps + counts.rdps
    return counts
end

local function template_build_role_limit_warning(counts)
    local saved = AutoBand.saved or {}
    local issues = {}
    local function limit(label, count, cap)
        cap = tonumber(cap) or 0
        if count > cap then issues[#issues + 1] = string.format("%s %d/%d", label, count, cap) end
    end
    limit("Tanks", counts.tank, saved.max_tanks)
    limit("Healers", counts.healer, saved.max_healers)
    limit("DPS", counts.dps, saved.max_dps)
    if saved.dps_weighting_enabled then
        limit("mDPS", counts.mdps, saved.max_mdps)
        limit("rDPS", counts.rdps, saved.max_rdps)
    end
    if #issues > 0 then
        return "Layout exceeds the caps (layout/cap):\n" .. table.concat(issues, "\n")
    end
end

function AutoBandWindowTemplate.RefreshRightClickTemplateMenuState()
    local checkbox_name = AutoBandWindowTemplate.rightclicktemplatecheckbox_name
    local label_name = AutoBandWindowTemplate.name .. "RightClickTemplateMenuLabel"

    ButtonSetPressedFlag(checkbox_name, AutoBand.saved.right_click_organize_include_templates == true)
    ButtonSetDisabledFlag(checkbox_name, false)
    C.color(label_name, C.TEXT)
end


function AutoBandWindowTemplate.Initialize()
    C.label(P .. "ComboBoxLabel", "Group layout", C.HEADER)
    C.label(P .. "CareerLabel", "Career slots", C.TEXT)
    ButtonSetCheckButtonFlag(P .. "CareerCheckBox", true)
    C.label(P .. "RolesHeader", "Role caps", C.HEADER)
    C.label(P .. "PlacementHeader", "Role spread", C.HEADER)
    C.label(P .. "OrganizeHeader", "Organize groups", C.HEADER)
    C.label(P .. "IconHeader", "AutoBand icon", C.HEADER)
    C.label(P .. "DefaultLabel", "Use as default", C.TEXT)
    C.label(P .. "TanksLabel", "Tanks", C.TEXT)
    C.label(P .. "HealersLabel", "Healers", C.TEXT)
    C.label(P .. "DpsLabel", "DPS", C.TEXT)
    C.label(P .. "MapIconLabel", "Show icon", C.TEXT)
    ButtonSetCheckButtonFlag(P .. "MapIconCheckBox", true)
    C.label(P .. "LeftClickOrganizeLabel", "Left-click to organize", C.TEXT)
    ButtonSetCheckButtonFlag(P .. "LeftClickOrganizeCheckBox", true)
    ButtonSetCheckButtonFlag(AutoBandWindowTemplate.defaultcheckbox_name, true)

    ButtonSetDisabledFlag(AutoBandWindowTemplate.savebutton_name, true)
    ButtonSetText(AutoBandWindowTemplate.savebutton_name, L"Save")
    ButtonSetText(AutoBandWindowTemplate.deletebutton_name, L"Delete")
    ButtonSetText(AutoBandWindowTemplate.applybutton_name, L"Apply")
    ButtonSetText(AutoBandWindowTemplate.orgbutton_name, L"Organize with default")
    ButtonSetText(AutoBandWindowTemplate.orgselectedbutton_name, L"Organize with selected")
    C.label(P .. "RightClickTemplateMenuLabel", "Templates in icon menu", C.TEXT)
    ButtonSetCheckButtonFlag(AutoBandWindowTemplate.rightclicktemplatecheckbox_name, true)
    AutoBandWindowTemplate.RefreshRightClickTemplateMenuState()
    C.label(P .. "AlgoLabel", "Distribution", C.TEXT)
    C.label(P .. "FocusLabel", "Spread role", C.TEXT)
    C.label(P .. "GuildGroupingLabel", "Group my guildmates together", C.TEXT)
    C.label(P .. "DistanceLabel", "Distance split (units)", C.TEXT)
    ButtonSetText(P .. "DistanceApplyButton", L"Apply")
    ButtonSetCheckButtonFlag(P .. "GuildGroupingCheckBox", true)
    refreshing = true
    ComboBoxClearMenuItems(P .. "AlgoComboBox")
    for _, entry in ipairs(AutoBandWindowTemplate.algo_modes) do
        ComboBoxAddMenuItem(P .. "AlgoComboBox", towstring(entry.label))
    end
    ComboBoxClearMenuItems(P .. "FocusComboBox")
    for _, entry in ipairs(AutoBandWindowTemplate.focus_roles) do
        ComboBoxAddMenuItem(P .. "FocusComboBox", towstring(entry.label))
    end
    refreshing = false

    -- add the empty template automatic
    AutoBand.saved.templates[AB_const.EMPTY_TEMPLATE] = nil

    -- mask down
    WindowSetShowing(AutoBandWindowTemplate.name .. "Mask", false)

    -- dynamic slot windows are created once per UI session
    if not AutoBandWindowTemplate.role_labels_created then
        AutoBandWindowTemplate.create_role_labels()
        AutoBandWindowTemplate.role_labels_created = true
    end

    AutoBandWindowTemplate.refresh_gui()
    -- Restore the saved selection, falling back to Automatic.
    local initial_selection = AB_const.EMPTY_TEMPLATE
    if AutoBand and type(AutoBand.restore_saved_template_selection) == "function" then
        initial_selection = AutoBand.restore_saved_template_selection()
    elseif AutoBand and type(AutoBand.saved) == "table" then
        initial_selection = AutoBand.saved.active_template_selection or AB_const.EMPTY_TEMPLATE
    end
    AutoBandWindowTemplate.set_combobox_item(initial_selection)
end

function AutoBandWindowTemplate.Hide()
    WindowSetShowing(AutoBandWindowTemplate.name, false)
end

function AutoBandWindowTemplate.Show()
    if AutoBand and AutoBand.template_settings_dirty == true then
        AutoBandWindowTemplate.modified = true
    end
    AutoBandWindowTemplate.Refresh()
    WindowSetShowing(AutoBandWindowTemplate.name, true)
end

local grid_modified = false

function AutoBandWindowTemplate.HasDraft()
    return grid_modified or (AutoBandWindowTemplateSave and AutoBandWindowTemplateSave.callback ~= nil)
end

function AutoBandWindowTemplate.CloseDialogs()
    if AutoBandWindowTemplateSave and AutoBandWindowTemplateSave.callback then
        AutoBandWindowTemplateSave.Hide()
    end
    if AutoBandWindowTemplateDeleteConfirm and AutoBandWindowTemplateDeleteConfirm.callback then
        AutoBandWindowTemplateDeleteConfirm.Hide()
    end
end

function AutoBandWindowTemplate.mark_modified(opts)
    opts = opts or {}
    AutoBandWindowTemplate.modified = true
    if opts.enable_apply then grid_modified = true end
    if type(ButtonSetDisabledFlag) == "function" then
        ButtonSetDisabledFlag(AutoBandWindowTemplate.savebutton_name, false)
        if opts.enable_apply then
            AutoBandWindowTemplate.RefreshActionButtons()
        end
    end
end

-- default template checkbox pressed
function AutoBandWindowTemplate.OnDefaultCheckBox()
    if (ButtonGetDisabledFlag(AutoBandWindowTemplate.defaultcheckbox_name)) then
        return
    end

    -- global: never marks the preset modified
    local checked = ButtonGetPressedFlag(AutoBandWindowTemplate.defaultcheckbox_name)
    if (checked) then
        AutoBand.saved.default_template = AutoBandWindowTemplate.selected_combobox()
    else
        AutoBand.saved.default_template = AB_const.EMPTY_TEMPLATE
    end
end

function AutoBandWindowTemplate.OnClickDefaultLabel()
    C.label_toggle(AutoBandWindowTemplate.defaultcheckbox_name, AutoBandWindowTemplate.OnDefaultCheckBox)
end

function AutoBandWindowTemplate.is_special_template(name)
    return (name == AB_const.CURRENT_WB) or (name == AB_const.EMPTY_TEMPLATE)
end

-- Load and remember a template selection: restore its saved settings, then show its layout.
function AutoBandWindowTemplate.load_template(name, display_only)
    AutoBandWindowTemplate.CloseDialogs()
    grid_modified = false
    AB_util.debug("Loading: " .. name)
    if AutoBand and not display_only then
        if type(AutoBand.remember_active_template_selection) == "function" then
            name = AutoBand.remember_active_template_selection(name)
        else
            AutoBand.template_active_key = name
        end
    end

    ButtonSetPressedFlag(AutoBandWindowTemplate.defaultcheckbox_name, name == AutoBand.saved.default_template)

    local temp = nil
    local is_special = AutoBandWindowTemplate.is_special_template(name)
    local entry = AutoBand.saved.templates[name]
    careers_enabled = not is_special and type(entry) == "table" and type(entry.settings) == "table"
        and entry.settings.enforce_careers == true and not AutoBand.career_enforcement_paused
    C.check(P .. "CareerCheckBox", careers_enabled)
    refresh_career_hint()
    ButtonSetDisabledFlag(AutoBandWindowTemplate.defaultcheckbox_name, is_special)
    if (is_special) then
        if (name == AB_const.CURRENT_WB) then
            temp = AutoBand.actions_enabled() and AB_template.from_wb(AutoBand.get_wb()) or AB_const.EMPTY_WB_TEMPLATE
        elseif (name == AB_const.EMPTY_TEMPLATE) then
            if not display_only and type(AutoBand.restore_normal_template_settings) == "function" then
                AutoBand.restore_normal_template_settings({ silent = true, template_name = name })
            end
            temp = AB_const.EMPTY_WB_TEMPLATE
        end
        ButtonSetText(AutoBandWindowTemplate.deletebutton_name, L"Reset")
    else
        temp = AutoBand.saved.templates[name]
        if not display_only and type(AutoBand.apply_template_settings) == "function" then
            AutoBand.apply_template_settings(temp, { silent = true, template_name = name })
        end
        temp = temp.layout or temp
        ButtonSetText(AutoBandWindowTemplate.deletebutton_name, L"Delete")
    end

    if (temp) then
        for gid = 1, AB_const.MAX_WB_GROUPS do
            for pid = 1, AB_const.GROUP_SIZE do
                local labelname = AutoBandWindowTemplate.group_roles[gid][pid]
                local slot = temp[gid] and temp[gid][pid]
                AutoBandWindowTemplate.set_role_label(labelname, slot and slot.role or AB_const.LABEL_EMPTY,
                    slot and slot.careerLine)
            end
        end
    end

    AutoBandWindowTemplate.modified = false
    if AutoBand then
        AutoBand.template_settings_dirty = false
    end
    ButtonSetDisabledFlag(AutoBandWindowTemplate.savebutton_name, true)
    AutoBandWindowTemplate.refresh_role_limits()
    AutoBandWindowTemplate.RefreshActionButtons()
    refresh_placement()
    if type(AutoBandWindow) == "table" and type(AutoBandWindow.RefreshVisiblePage) == "function" then
        AutoBandWindow.RefreshVisiblePage()
    end
end

-- load selected template from combobox selected (index 0 comes from clearing the list)
function AutoBandWindowTemplate.OnSelChangedComboBox()
    if refreshing then
        return
    end
    local index = ComboBoxGetSelectedMenuItem(AutoBandWindowTemplate.combobox_name)
    if type(index) ~= "number" or index < 1 then
        return
    end
    AutoBandWindowTemplate.load_template(AutoBandWindowTemplate.selected_combobox())
end

local function checked_layout(keep_disabled)
    local layout = AutoBandWindowTemplate.get_template_from_labels(keep_disabled)
    if careers_enabled then
        local valid, reason = AB_careers.validate(layout, AutoBand.saved)
        if not valid then
            AB_util.print(reason)
            return nil
        end
    end
    return layout
end

-- Save the current editor layout together with the current settings preset.
function AutoBandWindowTemplate.OnSaveTemplate()
    if (ButtonGetDisabledFlag(AutoBandWindowTemplate.savebutton_name)) then
        return
    end

    local layout = checked_layout(true)
    if not layout then return end
    local selected = AutoBandWindowTemplate.selected_combobox()
    local snapshot = AutoBand.build_template_snapshot(layout)
    snapshot.settings.enforce_careers = careers_enabled
    WindowSetShowing(AutoBandWindowTemplate.name .. "Mask", true)

    AutoBandWindowTemplateSave.ShowModal(
        function(name)
            -- Save the grid and settings from the moment the dialog opened.
            if name == AutoBand.template_active_key then AutoBand.cancel_career_commands() end
            AutoBand.saved.templates[name] = snapshot
            -- reset checkboxes
            for gid = 1, AB_const.MAX_WB_GROUPS do
                ButtonSetPressedFlag(AutoBandWindowTemplate.group_checkbox[gid], true)
            end
            AutoBandWindowTemplate.modified = false
            if AutoBand then
                AutoBand.template_settings_dirty = false
            end
            -- refresh
            AutoBandWindowTemplate.refresh_gui()
            AutoBandWindowTemplate.set_combobox_item(name)
        end,
        AutoBandWindowTemplate.is_special_template(selected) and "" or selected
    )
end

-- delete template
function AutoBandWindowTemplate.OnDeleteTemplate()
    if (ButtonGetDisabledFlag(AutoBandWindowTemplate.deletebutton_name)) then
        return
    end

    local sel = AutoBandWindowTemplate.selected_combobox()
    if (AutoBandWindowTemplate.is_special_template(sel)) then
        -- Check both DPS caps. An 8/8/8 total also permits an 8/0 split.
        if not (AutoBand.saved.max_tanks == AB_const.DEFAULT_MAX_TANKS and
                AutoBand.saved.max_healers == AB_const.DEFAULT_MAX_HEALERS and
                AutoBand.saved.max_dps == AB_const.DEFAULT_MAX_DPS and
                AutoBand.saved.max_mdps == AB_const.DEFAULT_MAX_MDPS and
                AutoBand.saved.max_rdps == AB_const.DEFAULT_MAX_RDPS)
        then
            AutoBand.cmd_resetroles({})
        end
        AutoBandWindowTemplate.load_template(sel)
        return
    end
    AB_util.debug("Deleting: " .. sel)
    if (AutoBand.saved.templates[sel] ~= nil) then
        local function delete_selected_template(template_name)
            if (AutoBand.saved.templates[template_name] ~= nil) then
                AutoBand.saved.templates[template_name] = nil
                if (AutoBand.saved.default_template == template_name) then
                    AutoBand.saved.default_template = AB_const.EMPTY_TEMPLATE
                end
                if AutoBand and type(AutoBand.remember_active_template_selection) == "function" then
                    AutoBand.remember_active_template_selection(AB_const.EMPTY_TEMPLATE)
                elseif AutoBand then
                    AutoBand.template_active_key = AB_const.EMPTY_TEMPLATE
                end
                AutoBandWindowTemplate.refresh_gui()
                AutoBandWindowTemplate.set_combobox_item(AB_const.EMPTY_TEMPLATE)
            end
        end

        if type(AutoBandWindowTemplateDeleteConfirm) == "table" and type(AutoBandWindowTemplateDeleteConfirm.ShowModal) == "function" then
            AutoBandWindowTemplateDeleteConfirm.ShowModal(sel, delete_selected_template)
        else
            delete_selected_template(sel)
        end
    end
end

-- Apply the current editor layout only and organize the live warband.
-- This does not reload saved preset settings from the selected template entry.
function AutoBandWindowTemplate.OnApplyTemplate()
    local ok, reason = ACTIONS.ApplyButton()
    if not ok then
        AutoBandWindowTemplate.RefreshActionButtons()
        AB_util.debug("Groups action unavailable: " .. tostring(reason))
        return
    end
    local layout = checked_layout()
    if layout then AB_org.auto_organize(layout) end
end

-- organize using normal /ab org behavior (default template path)
function AutoBandWindowTemplate.OnOrganize()
    if not ACTIONS.OrgButton() then
        AutoBandWindowTemplate.RefreshActionButtons()
        return
    end
    AutoBand.cmd_organize({})
end

-- organize using currently selected combobox template (/ab org <template>)
function AutoBandWindowTemplate.OnOrganizeSelectedTemplate()
    local ok, reason = ACTIONS.OrgSelectedButton()
    if not ok then
        AutoBandWindowTemplate.RefreshActionButtons()
        AB_util.debug("Groups action unavailable: " .. tostring(reason))
        return
    end

    local selected = AutoBandWindowTemplate.selected_combobox()
    if not selected or selected == "" then
        AB_util.print("[error] No template selected.")
        return
    end

    if AutoBandWindowTemplate.is_special_template(selected) then
        AB_util.print("[error] Select a saved template to organize by name.")
        return
    end

    if AutoBand.saved.templates[selected] == nil then
        AB_util.print("[error] Template '" .. tostring(selected) .. "' does not exist.")
        return
    end

    AutoBand.cmd_organize({selected})
end

function AutoBandWindowTemplate.OnRightClickTemplateMenuCheckBox()
    if ButtonGetDisabledFlag(AutoBandWindowTemplate.rightclicktemplatecheckbox_name) then
        return
    end
    AutoBand.saved.right_click_organize_include_templates = ButtonGetPressedFlag(AutoBandWindowTemplate.rightclicktemplatecheckbox_name)
    if AutoBand and AutoBand.mark_template_settings_modified then
        AutoBand.mark_template_settings_modified()
    end
    AB_util.print("Right-click icon menu includes template organize options: " .. tostring(AutoBand.saved.right_click_organize_include_templates))
end

function AutoBandWindowTemplate.OnClickRightClickTemplateMenuLabel()
    if ButtonGetDisabledFlag(AutoBandWindowTemplate.rightclicktemplatecheckbox_name) then
        return
    end
    PlaySound(GameData.Sound.BUTTON_CLICK)
    ButtonSetPressedFlag(
        AutoBandWindowTemplate.rightclicktemplatecheckbox_name,
        not ButtonGetPressedFlag(AutoBandWindowTemplate.rightclicktemplatecheckbox_name)
    )
    AutoBandWindowTemplate.OnRightClickTemplateMenuCheckBox()
end

function AutoBandWindowTemplate.OnRoleLimitsMouseOver()
    if AutoBandWindowTemplate.role_limit_warning_text and AutoBandWindowTemplate.role_limit_warning_text ~= "" then
        C.show_tooltip(AutoBandWindowTemplate.role_limit_warning_text)
        return
    end
    local text = template_role_limit_tooltips[C.control(P)]
    if type(text) == "string" and text ~= "" then
        C.show_tooltip(text)
    end
end

function AutoBandWindowTemplate.OnControlMouseOver()
    local control = C.control(P)
    if control == "RolesLabel" then
        AutoBandWindowTemplate.OnRoleLimitsMouseOver()
        return
    end
    template_show_control_tooltip(control)
end

function AutoBandWindowTemplate.OnControlMouseOverEnd()
    C.hide_tooltip()
end

function AutoBandWindowTemplate.OnRoleSlotMouseOver()
    local label = C.active_window()
    local slot = slots[label]
    if careers_enabled and slot and slot.careerLine then
        C.show_tooltip(AB_careers.name(slot.careerLine) .. " (" .. role_names[slot_role(label)] .. "). Right-click to change.")
    elseif slot and slot.role == AB_const.DPS then
        C.show_tooltip("Any melee or ranged DPS.")
    elseif careers_enabled then
        C.show_tooltip("Click to change role. Right-click to pick a career.")
    else
        C.show_tooltip("Click to change the role.")
    end
end

function AutoBandWindowTemplate.OnRoleSlotMouseOverEnd()
    C.hide_tooltip()
end

function AutoBandWindowTemplate.OnGroupCheckBoxMouseOver()
    C.show_tooltip("Include this group.")
end

function AutoBandWindowTemplate.OnGroupCheckBoxMouseOverEnd()
    C.hide_tooltip()
end

-- Grid captions ("Group 1".."Group 4", runtime windows ...ElemCaption<N>).
function AutoBandWindowTemplate.OnGroupCaptionMouseOver()
    local control = C.control(P) or ""
    local gid = string.match(control, "^ElemCaption(%d+)$")
    if gid then
        C.show_tooltip("Roles for group " .. gid .. ".")
    end
end

-- Copy only the checked groups. The grid keeps disabled career choices for editing.
function AutoBandWindowTemplate.get_template_from_labels(keep_disabled)
    local temp = {}
    for gid = 1, AB_const.MAX_WB_GROUPS do
        temp[gid] = {}
        -- if the group checkbox is checked
        if (ButtonGetPressedFlag(AutoBandWindowTemplate.group_checkbox[gid])) then
            for pid = 1, AB_const.GROUP_SIZE do
                local label = AutoBandWindowTemplate.group_roles[gid][pid]
                local slot = slots[label]
                if slot then
                    local career = (careers_enabled or keep_disabled) and slot.careerLine or nil
                    temp[gid][pid] = { role = slot_role(label, keep_disabled), careerLine = career }
                end
            end
        end
    end
    return temp
end


-- Career textures are 32px, the role emblems are 64px. The scoreboard's
-- melee swords and ranged arrow use the same centered crop as Enemy.
local dps_marks = { mdps = 106, rdps = 157 }
local function show_icon(name, id, size)
    if id and type(GetIconData) == "function" then
        local texture, x, y = GetIconData(id)
        if texture then
            DynamicImageSetTextureDimensions(name, size, size)
            DynamicImageSetTexture(name, texture, x, y)
            WindowSetShowing(name, true)
            return
        end
    end
    WindowSetShowing(name, false)
end

local function draw_slot(name, slot)
    local role = slot_role(name)
    if slot then slot.role = role end
    local id = careers_enabled and slot and slot.careerLine or nil
    local color = AB_const.LABEL_ROLE_COLORS[role]
    WindowSetShowing(name.."Empty", not slot)
    WindowSetShowing(name.."Fill", id ~= nil)
    if id then WindowSetTintColor(name.."Fill", unpack(color)) end
    local tag = id and AB_const.CAREERLINE_ICON_MAP[id] or AB_const.ICONS[role]
    show_icon(name.."Icon", tag and tonumber(tag:match("%d+")), id and 32 or 64)
    local alternate = id and AB_careers.is_off_spec(id, role)
    show_icon(name.."Dps", alternate and dps_marks[role], 22)
    local text = id and AB_careers.abbreviation(id) or role_names[role]
    LabelSetText(name.."Text", towstring(text or ""))
    if color then LabelSetTextColor(name.."Text", unpack(color)) end
end

function AutoBandWindowTemplate.set_role_label(name, role, career)
    if not slots[name] and not role_names[role] then return end
    local slot
    if role_names[role] then
        slot = { role = role }
        if career and AB_careers.supports_role(career, role) then slot.careerLine = career end
    end
    slots[name] = slot
    draw_slot(name, slot)
end

-- return selected text
function AutoBandWindowTemplate.selected_combobox()
    return tostring(ComboBoxGetSelectedText(AutoBandWindowTemplate.combobox_name))
end

-- sets combobox to item called "name"
local function select_item(name)
    local index = nil
    for i, v in ipairs(AutoBandWindowTemplate.combo_items) do
        if (v == name) then
            index = i
            break
        end
    end
    if (index) then
        refreshing = true
        ComboBoxSetSelectedMenuItem(AutoBandWindowTemplate.combobox_name, index)
        refreshing = false
        return true
    end
end

function AutoBandWindowTemplate.set_combobox_item(name)
    if select_item(name) then AutoBandWindowTemplate.load_template(name) end
end

-- Slash and icon commands already applied the settings. Mirror that choice
-- without applying it again or clearing a draft on a routine sort.
function AutoBandWindowTemplate.SyncSelection(name, explicit)
    if not AutoBandWindowTemplate.role_labels_created then return end
    if not explicit and AutoBandWindowTemplate.selected_combobox() == name then return end
    if select_item(name) then AutoBandWindowTemplate.load_template(name, true) end
end

function AutoBandWindowTemplate.RefreshChoices(saved_name)
    if not AutoBandWindowTemplate.role_labels_created then return end
    local current = AutoBandWindowTemplate.selected_combobox()
    AutoBandWindowTemplate.refresh_gui()
    if current == saved_name then
        AutoBandWindowTemplate.SyncSelection(current, true)
    else
        select_item(current)
    end
end

-- reload combobox items
function AutoBandWindowTemplate.refresh_gui()
    -- enable/disable Save
    ButtonSetDisabledFlag(AutoBandWindowTemplate.savebutton_name, not AutoBandWindowTemplate.modified)
    -- reloadui combobox
    AutoBandWindowTemplate.combo_items = {}
    refreshing = true
    ComboBoxClearMenuItems(AutoBandWindowTemplate.combobox_name)
    refreshing = false
    -- add current warband
    ComboBoxAddMenuItem(AutoBandWindowTemplate.combobox_name, towstring(AB_const.EMPTY_TEMPLATE))
    table.insert(AutoBandWindowTemplate.combo_items, AB_const.EMPTY_TEMPLATE)
    ComboBoxAddMenuItem(AutoBandWindowTemplate.combobox_name, towstring(AB_const.CURRENT_WB))
    table.insert(AutoBandWindowTemplate.combo_items, AB_const.CURRENT_WB)
    -- saved presets, sorted case-insensitively (pairs order is not deterministic)
    local names = {}
    for tname in pairs(AutoBand.saved.templates) do
        names[#names + 1] = tname
    end
    table.sort(names, function(a, b)
        local la, lb = string.lower(tostring(a)), string.lower(tostring(b))
        if la ~= lb then
            return la < lb
        end
        return tostring(a) < tostring(b)
    end)
    for _, tname in ipairs(names) do
        ComboBoxAddMenuItem(AutoBandWindowTemplate.combobox_name, towstring(tname))
        table.insert(AutoBandWindowTemplate.combo_items, tname)
    end
end

-- create GUI element and return its name
function AutoBandWindowTemplate.create_element_tl_tl(element, name, parent, xoff, yoff, width, height)
    local label_name = AutoBandWindowTemplate.name .. "Elem" .. name
    CreateWindowFromTemplate(label_name, element, parent)
    width = width or 100
    height = height or 30
    WindowSetDimensions(label_name, width, height)
    WindowAddAnchor(label_name, "topleft", parent, "topleft", xoff, yoff)
    return label_name
end

-- fired whenever a role label is left clicked
function AutoBandWindowTemplate.role_label_left_clicked()
    AutoBandWindowTemplate.rotate_role_label(-1)
end

function AutoBandWindowTemplate.OnCareerCheckBox()
    careers_enabled = ButtonGetPressedFlag(P .. "CareerCheckBox") == true
    if not careers_enabled then AutoBand.cancel_career_commands() end
    AutoBand.career_enforcement_paused = not careers_enabled
    for label, slot in pairs(slots) do
        if slot.careerLine then draw_slot(label, slot) end
    end
    refresh_career_hint()
    AutoBandWindowTemplate.mark_modified({ enable_apply = true })
end

function AutoBandWindowTemplate.OnClickCareerLabel()
    C.label_toggle(P .. "CareerCheckBox", AutoBandWindowTemplate.OnCareerCheckBox)
end

function AutoBandWindowTemplate.role_label_right_clicked()
    if not careers_enabled then
        AutoBandWindowTemplate.rotate_role_label(1)
        return
    end
    local label = SystemData.ActiveWindow.name
    local role = slot_role(label)
    local menu = EA_Window_ContextMenu
    local menu_id = menu.CONTEXT_MENU_1
    local current = slots[label]
    local any_dps = role == AB_const.DPS
    local choices = {}
    local function add(id, spec, alternate)
        local text = AB_careers.abbreviation(id)
        if alternate then text = text .. " (" .. role_names[spec] .. ")" end
        choices[#choices+1] = {id=id, role=spec, text=text}
    end
    for id, faction in pairs(AB_const.CAREERLINE_FACTIONMAP) do
        if faction == AutoBand.faction then
            local base = AB_const.CAREERLINE_MAP[id]
            local alt = AB_const.CAREERLINE_MAP[AB_wb.get_alt_spec_transformed_career(id)]
            local both = role == AB_const.LABEL_EMPTY or (current and current.careerLine == id)
            local show_base = both or role == base
            if show_base or (any_dps and dps_marks[base])
                or (AB_careers.is_weighted_caster(id) and role == AB_const.MDPS) then
                add(id, AB_careers.reservation_role(id, base, AutoBand.saved))
            end
            if alt and alt ~= base and (show_base or any_dps or role == alt) then
                add(id, alt, true)
            end
        end
    end
    table.sort(choices, function(a, b) return a.text < b.text end)
    local function choose(choice)
        if not careers_enabled or slots[label] ~= current then return end
        AutoBandWindowTemplate.set_role_label(label, choice and choice.role or role, choice and choice.id)
        AutoBandWindowTemplate.mark_modified({ enable_apply = true })
        AutoBandWindowTemplate.refresh_role_limits()
    end
    C.hide_tooltip()
    menu.CreateContextMenu(label, menu_id, L"Career slot")
    menu.AddMenuItem(L"Any career", function() choose(nil) end, false, true, menu_id)
    for _, option in ipairs(choices) do
        local choice = option
        local icon = AB_const.CAREERLINE_ICON_MAP[choice.id]
        local text = icon and icon .. " " .. choice.text or choice.text
        menu.AddMenuItem(towstring(text), function() choose(choice) end, false, true, menu_id)
    end
    menu.Finalize(menu_id)
end

-- rotate label by "inc"
function AutoBandWindowTemplate.rotate_role_label(inc)
    local labelname = SystemData.ActiveWindow.name
    AB_util.debug(labelname)
    local role = slot_role(labelname)
    local c = AB_const.LABEL_ROLE_CATEGORIES[role] + inc
    if (c <= 0) then
        c = #AB_const.LABEL_ROLE_CATEGORIES_REV
    elseif (c > #AB_const.LABEL_ROLE_CATEGORIES_REV) then
        c = 1
    end
    AutoBandWindowTemplate.set_role_label(labelname, AB_const.LABEL_ROLE_CATEGORIES_REV[c])
    AutoBandWindowTemplate.mark_modified({ enable_apply = true })
    AutoBandWindowTemplate.refresh_role_limits()
end

function AutoBandWindowTemplate.group_checkbox_clicked()
    AutoBandWindowTemplate.mark_modified({ enable_apply = true })
    AutoBandWindowTemplate.refresh_role_limits()
end

-- create role labels (four columns, six slots, an include checkbox under each)
function AutoBandWindowTemplate.create_role_labels()
    local g = AutoBandWindowTemplate.GRID
    for gid = 1, AB_const.MAX_WB_GROUPS do
        AutoBandWindowTemplate.group_roles[gid] = {}
        local xoff = g.x + (gid - 1) * g.col
        -- centred in the same 120-wide box as the slots and include checkboxes
        local capname = AutoBandWindowTemplate.create_element_tl_tl("AutoBandWindowTemplateGroupCaption", "Caption" .. gid, AutoBandWindowTemplate.name, xoff, g.caption_y, g.slot_w, 24)
        LabelSetText(capname, towstring("Group " .. gid))
        C.color(capname, C.HEADER)
        WindowRegisterCoreEventHandler(capname, "OnMouseOver", "AutoBandWindowTemplate.OnGroupCaptionMouseOver")
        WindowRegisterCoreEventHandler(capname, "OnMouseOverEnd", "AutoBandWindowTemplate.OnRoleSlotMouseOverEnd")
        for pid = 1, AB_const.GROUP_SIZE do
            local yoff = g.first_row_y + (pid - 1) * g.row
            local labelname = AutoBandWindowTemplate.create_element_tl_tl("AutoBandTemplateSlot", "Role" .. gid .. pid, AutoBandWindowTemplate.name, xoff, yoff, g.slot_w, g.slot_h)
            LabelSetText(labelname.."Empty", towstring(AB_const.LABEL_EMPTY))
            C.color(labelname.."Empty", AB_const.LABEL_ROLE_COLORS[AB_const.LABEL_EMPTY])
            -- WAR-64 can show inherited artwork on creation. Empty cells skip later redraws.
            draw_slot(labelname, nil)
            WindowRegisterCoreEventHandler(labelname, "OnLButtonUp", "AutoBandWindowTemplate.role_label_left_clicked")
            WindowRegisterCoreEventHandler(labelname, "OnRButtonUp", "AutoBandWindowTemplate.role_label_right_clicked")
            WindowRegisterCoreEventHandler(labelname, "OnMouseOver", "AutoBandWindowTemplate.OnRoleSlotMouseOver")
            WindowRegisterCoreEventHandler(labelname, "OnMouseOverEnd", "AutoBandWindowTemplate.OnRoleSlotMouseOverEnd")
            AutoBandWindowTemplate.group_roles[gid][pid] = labelname
        end
        local yoff = g.box_y or (g.first_row_y + AB_const.GROUP_SIZE * g.row + 4)
        local chkboxname = AutoBandWindowTemplate.create_element_tl_tl("EA_Button_DefaultCheckBox", "CheckBox" .. gid, AutoBandWindowTemplate.name, xoff + 49, yoff, 22, 22)
        ButtonSetCheckButtonFlag(chkboxname, true)
        ButtonSetPressedFlag(chkboxname, true)
        WindowRegisterCoreEventHandler(chkboxname, "OnLButtonUp", "AutoBandWindowTemplate.group_checkbox_clicked")
        WindowRegisterCoreEventHandler(chkboxname, "OnMouseOver", "AutoBandWindowTemplate.OnGroupCheckBoxMouseOver")
        WindowRegisterCoreEventHandler(chkboxname, "OnMouseOverEnd", "AutoBandWindowTemplate.OnGroupCheckBoxMouseOverEnd")
        AutoBandWindowTemplate.group_checkbox[gid] = chkboxname
    end
end

-- Composition line: roles in the shown layout against the current caps.
function AutoBandWindowTemplate.refresh_role_limits()
    local counts = template_count_current_layout_roles()
    local warning = template_build_role_limit_warning(counts)
    AutoBandWindowTemplate.role_limit_warning_text = warning
    local text = string.format("Layout: %d / %d / %d", counts.tank, counts.healer, counts.dps)
    C.label(P .. "RolesLabel", text, warning and C.WARN or C.DIM)
end

-- Warband Role Composition: caps always total 24 (cmd_setroles) ----------------------
local function refresh_composition()
    local sv = AutoBand.saved
    C.label(P .. "TanksValueLabel", tostring(sv.max_tanks))
    C.label(P .. "HealersValueLabel", tostring(sv.max_healers))
    C.label(P .. "DpsValueLabel", tostring(sv.max_dps))
    C.check(P .. "MapIconCheckBox", sv.displayicon == true)
end
AutoBandWindowTemplate.refresh_composition = refresh_composition

local function set_caps(tanks, healers, dps)
    AutoBand.cmd_setroles({ tostring(tanks), tostring(healers), tostring(dps) }, true)
    refresh_composition()
    AutoBandWindowTemplate.refresh_role_limits()
end

local function cap_plus(field)
    local caps = { tanks = AutoBand.saved.max_tanks, healers = AutoBand.saved.max_healers, dps = AutoBand.saved.max_dps }
    if caps[field] >= 24 then
        return
    end
    caps[field] = caps[field] + 1
    -- Take the extra slot from DPS, then healers, then tanks.
    for _, other in ipairs({ "dps", "healers", "tanks" }) do
        if other ~= field and caps[other] > 0 then
            caps[other] = caps[other] - 1
            break
        end
    end
    set_caps(caps.tanks, caps.healers, caps.dps)
end

local function cap_minus(field)
    local caps = { tanks = AutoBand.saved.max_tanks, healers = AutoBand.saved.max_healers, dps = AutoBand.saved.max_dps }
    if caps[field] <= 0 then
        return
    end
    caps[field] = caps[field] - 1
    if field == "dps" then
        caps.healers = caps.healers + 1
    else
        caps.dps = caps.dps + 1
    end
    set_caps(caps.tanks, caps.healers, caps.dps)
end

function AutoBandWindowTemplate.OnPressTanksPlusButton() cap_plus("tanks") end
function AutoBandWindowTemplate.OnPressTanksMinusButton() cap_minus("tanks") end
function AutoBandWindowTemplate.OnPressHealersPlusButton() cap_plus("healers") end
function AutoBandWindowTemplate.OnPressHealersMinusButton() cap_minus("healers") end
function AutoBandWindowTemplate.OnPressDpsPlusButton() cap_plus("dps") end
function AutoBandWindowTemplate.OnPressDpsMinusButton() cap_minus("dps") end

-- Show icon (global), beside the icon-menu option it belongs with.
function AutoBandWindowTemplate.OnMapIconCheckBox()
    AutoBandWindow.toggle_mapicon(ButtonGetPressedFlag(P .. "MapIconCheckBox") == true)
    refresh_composition()
end

function AutoBandWindowTemplate.OnLeftClickOrganizeCheckBox()
    AutoBand.saved.left_click_organize = ButtonGetPressedFlag(P .. "LeftClickOrganizeCheckBox") == true
end

local LABEL_TARGETS = { MapIconLabel = "MapIcon", LeftClickOrganizeLabel = "LeftClickOrganize" }

function AutoBandWindowTemplate.OnLabelClick()
    local base = LABEL_TARGETS[C.control(P) or ""]
    if base then
        C.label_toggle(P .. base .. "CheckBox", AutoBandWindowTemplate["On" .. base .. "CheckBox"])
    end
end

-- Placement settings ---------------------------------------------------------------------
local loaded_distance
refresh_placement = function(opts)
    C.check(P .. "LeftClickOrganizeCheckBox", AutoBand.saved.left_click_organize == true)
    refreshing = true
    local algo_index = 1
    for i, entry in ipairs(AutoBandWindowTemplate.algo_modes) do
        if entry.mode == AutoBand.saved.org_algo_mode then
            algo_index = i
        end
    end
    ComboBoxSetSelectedMenuItem(P .. "AlgoComboBox", algo_index)
    local focus_index = 1
    for i, entry in ipairs(AutoBandWindowTemplate.focus_roles) do
        if entry.role == AutoBand.saved.org_algo_role then
            focus_index = i
        end
    end
    ComboBoxSetSelectedMenuItem(P .. "FocusComboBox", focus_index)
    -- the spread role is only used by the Aggregate algorithm
    local aggregate = AutoBand.saved.org_algo_mode == AB_const.MODE_AGGREGATE
    ComboBoxSetDisabledFlag(P .. "FocusComboBox", not aggregate)
    local rgb = aggregate and C.TEXT or C.DIM
    C.color(P .. "FocusLabel", rgb)
    refreshing = false
    C.check(P .. "GuildGroupingCheckBox", AutoBand.saved.guild_grouping_enabled == true)
    local distance = AutoBand.saved.range_sort_distance_threshold or AB_const.DEFAULT_RANGE_SORT_DISTANCE_THRESHOLD
    if (opts and opts.distance_changed) or loaded_distance ~= distance then
        loaded_distance = distance
        C.set_edit(P .. "DistanceEditBox", tostring(distance))
    end
end

function AutoBandWindowTemplate.OnAlgoChanged()
    if refreshing then
        return
    end
    local index = ComboBoxGetSelectedMenuItem(P .. "AlgoComboBox")
    local entry = type(index) == "number" and AutoBandWindowTemplate.algo_modes[index] or nil
    if entry and entry.mode ~= AutoBand.saved.org_algo_mode then
        AutoBand.cmd_mode({ tostring(entry.mode) })
    end
    refresh_placement({})
end

function AutoBandWindowTemplate.OnFocusChanged()
    if refreshing then
        return
    end
    if AutoBand.saved.org_algo_mode ~= AB_const.MODE_AGGREGATE then
        -- greyed: only Aggregate uses it; restore the saved choice
        refresh_placement({})
        return
    end
    local index = ComboBoxGetSelectedMenuItem(P .. "FocusComboBox")
    local entry = type(index) == "number" and AutoBandWindowTemplate.focus_roles[index] or nil
    if entry then
        AutoBand.set_org_algo_role(entry.role, { skip_gui_refresh = true })
    end
    refresh_placement({})
end

function AutoBandWindowTemplate.OnGuildGroupingCheckBox()
    AutoBand.set_guild_grouping_enabled(ButtonGetPressedFlag(P .. "GuildGroupingCheckBox") == true, { skip_gui_refresh = true })
end

function AutoBandWindowTemplate.OnClickGuildGroupingLabel()
    C.label_toggle(P .. "GuildGroupingCheckBox", AutoBandWindowTemplate.OnGuildGroupingCheckBox)
end

-- Accept nonnegative whole numbers. Keep invalid text available for correction.
function AutoBandWindowTemplate.OnDistanceApply()
    local value = C.parse_whole(C.edit_text(P .. "DistanceEditBox"))
    if value == nil then
        AB_util.print("[Error] Distance split must be a whole number of units, 0 or more.")
        return
    end
    AutoBand.cmd_set_range_sort_distance_threshold({ tostring(value) })
end

function AutoBandWindowTemplate.OnDistanceEscape()
    refresh_placement({ distance_changed = true })
end

function AutoBandWindowTemplate.RefreshPlacement(opts)
    C.check(P .. "MapIconCheckBox", AutoBand.saved.displayicon == true)
    AutoBandWindowTemplate.RefreshRightClickTemplateMenuState()
    AutoBandWindowTemplate.RefreshActionButtons()
    refresh_placement(opts)
end

function AutoBandWindowTemplate.Refresh(opts)
    if careers_enabled then
        for label, slot in pairs(slots) do
            if slot.role ~= slot_role(label) then draw_slot(label, slot) end
        end
    end
    refresh_career_hint()
    opts = opts or {}
    C.check(AutoBandWindowTemplate.defaultcheckbox_name, AutoBandWindowTemplate.selected_combobox() == AutoBand.saved.default_template)
    AutoBandWindowTemplate.RefreshRightClickTemplateMenuState()
    ButtonSetDisabledFlag(AutoBandWindowTemplate.savebutton_name, not (AutoBandWindowTemplate.modified or AutoBand.template_settings_dirty == true))
    AutoBandWindowTemplate.refresh_role_limits()
    AutoBandWindowTemplate.refresh_composition()
    AutoBandWindowTemplate.RefreshActionButtons()
    refresh_placement(opts)
end
