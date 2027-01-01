-- Keep the custom draft independent of the selected style and the sample
-- roster. Only Apply changes the next search.
AutoBandWindowRecruitment = {}
local Page = AutoBandWindowRecruitment
local C, R = AutoBandWindowCommon, AB_recruitment
local P = "AutoBandWindowRecruitmentTab"
local edit, combo = P .. "FormatEditBox", P .. "StyleComboBox"
Page.name = P

local styles = { "classic", "invite", "spots", "custom" }
local titles = { classic = "Classic", invite = "Join us", spots = "Spots left", custom = "Custom" }
local loading, ready = false, false
local selected, draft, pending
local saved_style, saved_text
local current, solo, sample, sample_title
local preview_index, zoned = 0, false
local tag_prefix = P .. "Tag_"

local function display_text(text)
    text = text:gsub('<LINK[^>]-text="([^"]*)"[^>]*>', "%1")
    return (text:gsub("%s+", " "):match("^%s*(.-)%s*$"))
end

local function read_current()
    current, solo = R.preview_fields()
end

local function read_sample()
    sample, sample_title = nil, nil
    if preview_index > 0 then
        local ad, _, name = R.preview_fields(preview_index)
        sample, sample_title = ad, name
    end
end

local function render(ad, text)
    if not ad then return "Waiting for warband data." end
    if ad.empty then return "Warband full or no roles needed." end
    local message, reason = R.render(ad, selected, text, zoned)
    if reason then return reason end
    return display_text(message)
end

-- Examples are for display only. Check both channels against the actual
-- settings, including when a sample is selected, before allowing a save.
local function problem(text)
    if selected == "custom" then
        local ok, reason = R.validate(text)
        if not ok then return reason end
    end
    if not current or current.empty then return nil end
    for _, include_zone in ipairs({ false, true }) do
        local _, reason = R.render(current, selected, text, include_zone)
        if reason then
            local channel = include_zone and "LFG /t4" or "Region"
            if reason == R.empty_message then return "Your " .. channel .. " advert would be empty." end
            return channel .. ": " .. reason
        end
    end
end

local function show_preview(text)
    local title = solo and "Solo example" or "Your current warband"
    local ad = current
    if preview_index > 0 then
        title = "Example - " .. sample_title
        ad = sample
    end
    C.label(P .. "RegionLabel", "Region", zoned and C.LINK or C.HEADER)
    C.label(P .. "LfgLabel", "LFG /t4", zoned and C.HEADER or C.LINK)
    WindowSetShowing(P .. "RegionRule", not zoned)
    WindowSetShowing(P .. "LfgRule", zoned)
    C.label(P .. "PreviewHeader", title, C.HEADER)
    C.label(P .. "PreviewLabel", render(ad, text), C.TEXT)
end

local function show_status(custom, changed, parked, issue)
    if pending then
        C.label(P .. "StatusLabel", "Click again to discard the draft.", C.WARN)
    elseif issue then
        C.label(P .. "StatusLabel", issue, C.ALERT)
    elseif parked then
        C.label(P .. "StatusLabel", "Custom draft kept", C.DIM)
    elseif changed then
        C.label(P .. "StatusLabel", "Unsaved changes", C.DIM)
    else
        C.label(P .. "StatusLabel", custom and "Saved" or "Read-only preset", C.DIM)
    end
end

local function update_draft()
    local saved = AutoBand.saved
    local custom = selected == "custom"
    local text = custom and draft or R.presets[selected]
    local changed = selected ~= saved.recruitment_style or (custom and draft ~= saved.recruitment_format)
    local parked = not custom and draft ~= saved.recruitment_format
    local issue = problem(text)
    show_preview(text)
    show_status(custom, changed, parked, issue)
    C.label(P .. "CurrentLabel", "In use: " .. titles[saved_style], C.TEXT)
    C.label(P .. "CountLabel", tostring(#text) .. "/" .. R.max_format, C.DIM)
    C.label(P .. "FormatLabel", custom and "Click to insert" or "Available tags", C.TEXT)
    C.label(P .. "PipeLabel", custom and "Insert |" or "Pipe |", custom and C.LINK or C.DIM)
    local action = custom and "Clear text" or "Edit a copy"
    if pending then action = custom and "Clear draft?" or "Replace draft?" end
    ButtonSetText(P .. "UseExampleButton", towstring(action))
    ButtonSetText(P .. "ApplyButton", towstring(custom and "Save & use" or "Use style"))
    ButtonSetText(P .. "RevertButton", towstring(parked and "Resume draft" or "Revert"))
    ButtonSetDisabledFlag(P .. "ApplyButton", issue ~= nil or not changed)
    ButtonSetDisabledFlag(P .. "UseExampleButton", custom and text == "")
    ButtonSetDisabledFlag(P .. "RevertButton", not changed and not parked)
    return not issue and changed
end

local function select_style(mode)
    loading, selected, pending = true, mode, false
    for i, key in ipairs(styles) do
        if key == mode and ComboBoxGetSelectedMenuItem(combo) ~= i then ComboBoxSetSelectedMenuItem(combo, i) end
    end
    TextEditBoxSetAllowEditing(edit, true)
    C.set_edit(edit, R.presets[mode] or draft)
    TextEditBoxSetAllowEditing(edit, mode == "custom")
    local rgb = mode == "custom" and C.LINK or C.DIM
    for key in pairs(R.fields) do
        C.color(tag_prefix .. key, rgb)
    end
    loading = false
    update_draft()
end

local function restore_saved()
    saved_style = AutoBand.saved.recruitment_style or "classic"
    saved_text = AutoBand.saved.recruitment_format or R.example
    draft = saved_text
    select_style(saved_style)
end

function Page.OnRevert()
    if selected ~= "custom" and draft ~= saved_text then
        select_style("custom")
    else
        restore_saved()
    end
    WindowAssignFocus(edit, false)
end

function Page.OnExample()
    local replacement = R.presets[selected] or ""
    if not pending and draft ~= saved_text and draft ~= replacement then
        pending = true
        update_draft()
        return
    end
    draft = replacement
    select_style("custom")
end

function Page.OnTextChanged()
    if loading or not ready or selected ~= "custom" then return end
    draft, pending = C.edit_text(edit), false
    update_draft()
end

function Page.OnStyleChanged()
    if loading or not ready then return end
    local mode = styles[ComboBoxGetSelectedMenuItem(combo)]
    if mode and mode ~= selected then select_style(mode) end
end

function Page.OnApply()
    read_current()
    if not update_draft() then return end
    saved_style, pending = selected, false
    AutoBand.saved.recruitment_style = selected
    if selected == "custom" then
        AutoBand.saved.recruitment_format = draft
        saved_text = draft
    end
    WindowAssignFocus(edit, false)
    update_draft()
end

local function insert(value)
    if selected ~= "custom" then
        C.label(P .. "StatusLabel", "Choose Edit a copy first.", C.WARN)
        return
    end
    if #C.edit_text(edit) + #value > R.max_format then
        C.label(P .. "StatusLabel", "Not enough room (240 max).", C.ALERT)
        return
    end
    loading = true
    TextEditBoxInsertText(edit, towstring(value))
    loading = false
    Page.OnTextChanged()
    -- Forcing focus here selects the whole draft in WAR-64.
end

function Page.OnSeparator()
    insert(" | ")
end

local tag_rows = {
    { "icon", "prefix", "purpose", "race", "caps", "zone", "place" },
    { "needs", "list", "roles", "spots", "openings", "rank", "join" },
    { "leader", "contact", "discord", "backfill", "priority" },
}
local function create_tags()
    local columns = { 24, 98, 182, 268, 354, 444, 514, 580 }
    for row, keys in ipairs(tag_rows) do
        for column, key in ipairs(keys) do
            local name, text = tag_prefix .. key, "{" .. key .. "}"
            if not DoesWindowExist(name) then
                CreateWindowFromTemplate(name, "AutoBandRecruitmentTag", P)
                WindowAddAnchor(name, "topleft", P, "topleft", columns[column], 222 + (row - 1) * 25)
                WindowRegisterCoreEventHandler(name, "OnLButtonUp", "AutoBandWindowRecruitment.OnTagClick")
                WindowRegisterCoreEventHandler(name, "OnMouseOver", "AutoBandWindowRecruitment.OnTagOver")
                WindowRegisterCoreEventHandler(name, "OnMouseOverEnd", "AutoBandWindowRecruitment.OnTagEnd")
            end
            C.label(name, text, C.DIM)
            local width = C.natural_text_size(name, nil, #text)
            local space = columns[column + 1] - columns[column] - 4
            WindowSetDimensions(name, width and math.min(space, math.ceil(width) + 4) or space, 21)
        end
    end
end

function Page.OnTagOver()
    local key = C.control(tag_prefix)
    if not R.fields[key] then return end
    C.label(tag_prefix .. key, "{" .. key .. "}", C.LINK_HOVER)
    C.show_tooltip(R.fields[key], Tooltips and Tooltips.ANCHOR_WINDOW_BOTTOM)
end

function Page.OnTagEnd()
    local key = C.control(tag_prefix)
    if R.fields[key] then C.label(tag_prefix .. key, "{" .. key .. "}", selected == "custom" and C.LINK or C.DIM) end
    C.hide_tooltip()
end

function Page.OnTagClick()
    local key = C.control(tag_prefix)
    if R.fields[key] then insert("{" .. key .. "}") end
end

function Page.Initialize()
    loading, selected, preview_index, zoned = true, nil, 0, false
    C.label(P .. "FormatHeader", "Recruitment message", C.HEADER)
    C.label(P .. "StyleLabel", "Style", C.TEXT)
    C.label(P .. "PipeHintLabel", '| splits phrases.  | in {zone} adds "- in Praag" outside Region.', C.DIM)
    create_tags()
    ComboBoxClearMenuItems(combo)
    for _, key in ipairs(styles) do ComboBoxAddMenuItem(combo, towstring(titles[key])) end
    ready, loading = true, false
end

function Page.Refresh(opts)
    read_current()
    if not selected or (opts and opts.recruitment_changed) or saved_style ~= AutoBand.saved.recruitment_style
        or saved_text ~= AutoBand.saved.recruitment_format then
        restore_saved()
    else
        update_draft()
    end
end

function Page.OnCycle()
    local step = SystemData.ActiveWindow.name == P .. "NextButton" and 1 or -1
    preview_index = (preview_index + step) % (#R.samples + 1)
    pending = false
    if preview_index == 0 then read_current() end
    read_sample()
    update_draft()
end

function Page.OnChannel()
    zoned = SystemData.ActiveWindow.name == P .. "LfgLabel"
    pending = false
    update_draft()
end

function Page.Show()
    preview_index, pending = 0, false
    read_sample()
    Page.Refresh()
    WindowSetShowing(P, true)
end

function Page.Hide()
    WindowSetShowing(P, false)
end

local tips = {
    FormatHeader = "Set the message for manual and automatic searches.",
    CurrentLabel = "This style is used for real searches.",
    StyleLabel = "Choose a built-in message or your Custom draft.",
    StyleComboBox = "Switching styles keeps your Custom draft.",
    FormatLabel = "Hover for help or click a tag to insert it in Custom.",
    CountLabel = "Characters used in the template before tags expand.",
    PipeLabel = "Use | in {zone} so Region skips the whole phrase, including 'in'.",
    PipeHintLabel = "AutoBand puts a dash between phrases and skips empty ones.",
    StatusLabel = "Save checks both channels with your own settings.",
    PreviewHeader = "Use the arrows to try example warbands without changing your settings.",
    PreviousButton = "Show the previous warband preview.",
    NextButton = "Show the next warband preview.",
    RegionLabel = "Preview the local message without the zone.",
    LfgLabel = "Preview the LFG and /t4 message with the zone.",
    PreviewLabel = "Preview only, no message is sent.",
}

function Page.OnMouseOver()
    local key = C.control(P)
    local custom = selected == "custom"
    local tip = tips[key]
    if key == "UseExampleButton" then
        tip = custom and "Start a blank draft without changing the saved text." or "Copy this style into Custom for editing."
    elseif key == "FormatEditBox" then
        tip = custom and "Enter saves the draft and Escape reverts it." or "Choose Edit a copy to change this preset."
    elseif key == "ApplyButton" then
        tip = "Use this style for future searches without posting now."
    elseif key == "RevertButton" then
        tip = not custom and draft ~= saved_text and "Return to the Custom draft." or "Restore the last saved message."
    end
    C.show_tooltip(tip)
end
