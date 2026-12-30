AutoBandWindowLeaderPromotionPopup = {}

AutoBandWindowLeaderPromotionPopup.name = "AutoBandWindowLeaderPromotionPopup"
AutoBandWindowLeaderPromotionPopup.box_name = AutoBandWindowLeaderPromotionPopup.name
AutoBandWindowLeaderPromotionPopup.details = nil

local function to_wstring(text)
    if type(towstring) == "function" then
        return towstring(text or "")
    end
    return text or ""
end

local function build_summary_text(details)
    local count = tonumber(details.player_count) or 0
    local size = count > 0 and (tostring(count) .. "-player ") or ""
    return "You got promoted to WB leader in an existing " .. size .. "warband.\n"
        .. "Use Open rules or the commands below to turn settings back on."
end

local function build_details_text(details)
    local items = details.disabled_items or {}
    if #items == 0 then return "No settings were changed." end

    local lines = { "Turned off to prevent unexpected kicks" }
    for _, item in ipairs(items) do
        lines[#lines + 1] = "- " .. item.label .. " (" .. item.command .. ")"
    end
    if details.template_reset_from then
        lines[#lines + 1] = "- default template reset from "
            .. tostring(details.template_reset_from) .. " to " .. tostring(details.template_reset_to or AB_const.EMPTY_TEMPLATE)
    end
    return table.concat(lines, "\n")
end

function AutoBandWindowLeaderPromotionPopup.Refresh()
    local details = AutoBandWindowLeaderPromotionPopup.details or {}

    LabelSetText(
        AutoBandWindowLeaderPromotionPopup.box_name .. "SummaryLabel",
        to_wstring(build_summary_text(details))
    )
    LabelSetText(
        AutoBandWindowLeaderPromotionPopup.box_name .. "DetailsLabel",
        to_wstring(build_details_text(details))
    )
end

function AutoBandWindowLeaderPromotionPopup.Initialize()
    LabelSetText(AutoBandWindowLeaderPromotionPopup.box_name .. "TitleBarText", L"AutoBand Promotion Safety")
    ButtonSetText(AutoBandWindowLeaderPromotionPopup.box_name .. "CloseButton", L"Close")
    ButtonSetText(AutoBandWindowLeaderPromotionPopup.box_name .. "OpenConfigButton", L"Open rules")
    AutoBandWindowLeaderPromotionPopup.Refresh()
end

function AutoBandWindowLeaderPromotionPopup.Hide()
    AutoBandWindowLeaderPromotionPopup.details = nil
    WindowSetShowing(AutoBandWindowLeaderPromotionPopup.name, false)
end

function AutoBandWindowLeaderPromotionPopup.OnOpenConfig()
    AutoBandWindowLeaderPromotionPopup.Hide()

    if type(AutoBandWindow) ~= "table" then
        return
    end

    if type(AutoBandWindow.ShowConfigTab) == "function" then
        AutoBandWindow.ShowConfigTab()
        return
    end

    AutoBandWindow.SelectedTab = AB_const.TABS_CONFIG
    if type(AutoBandWindow.Show) == "function" then
        AutoBandWindow.Show()
    elseif type(AutoBandWindow.show_selected_tab) == "function" then
        AutoBandWindow.show_selected_tab()
    end
end

function AutoBandWindowLeaderPromotionPopup.ShowForPromotionSafety(details)
    if type(details) ~= "table" then
        return
    end

    if type(details.disabled_items) ~= "table" then
        details.disabled_items = {}
    end
    if #details.disabled_items == 0 and details.force_show ~= true then
        return
    end

    AutoBandWindowLeaderPromotionPopup.details = details
    AutoBandWindowLeaderPromotionPopup.Refresh()
    WindowSetShowing(AutoBandWindowLeaderPromotionPopup.name, true)
end
