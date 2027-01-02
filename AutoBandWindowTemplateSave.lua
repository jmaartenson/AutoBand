AutoBandWindowTemplateSave = {}
AutoBandWindowTemplateSave.name = "AutoBandWindowTemplateSave"
AutoBandWindowTemplateSave.callback = nil

function AutoBandWindowTemplateSave.Initialize()
    LabelSetText(AutoBandWindowTemplateSave.name .. "TitleBarText", L"New Template")
    LabelSetText(AutoBandWindowTemplateSave.name .. "NameLabel", L"Enter a name:")
    ButtonSetText(AutoBandWindowTemplateSave.name .. "OKButton", L"Save")
    ButtonSetText(AutoBandWindowTemplateSave.name .. "CancelButton", L"Cancel")
end

function AutoBandWindowTemplateSave.OnOK()
    -- Ignore a stale confirmation between losing the group and the pause transition.
    if not AutoBand.solo_paused and not AutoBand.runtime_enabled() then return end
    local callback = AutoBandWindowTemplateSave.callback
    if not callback then return end
    local name = tostring(TextEditBoxGetText(AutoBandWindowTemplateSave.name .. "NameEditBox"))
    if not AutoBand.valid_template_name(name) then return end
    if name ~= AutoBandWindowTemplateSave.original and AutoBand.saved.templates[name]
        and AutoBandWindowTemplateSave.replace ~= name then
        AutoBandWindowTemplateSave.replace = name
        AB_util.print("Click Save again to replace '" .. name .. "'.")
        return
    end
    AutoBandWindowTemplateSave.Hide()
    callback(name)
end

function AutoBandWindowTemplateSave.OnCancel()
    AB_util.debug("Cancel")
    AutoBandWindowTemplateSave.Hide()
end

function AutoBandWindowTemplateSave.Hide()
    AutoBandWindowTemplateSave.callback = nil
    AutoBandWindowTemplateSave.original = nil
    AutoBandWindowTemplateSave.replace = nil
    WindowSetShowing(AutoBandWindowTemplateSave.name, false)
    -- mask down
    WindowSetShowing(AutoBandWindowTemplate.name .. "Mask", false)
end

function AutoBandWindowTemplateSave.ShowModal(callback, selected)
    AutoBandWindowTemplateSave.original = selected
    AutoBandWindowTemplateSave.replace = nil
    if selected ~= nil then
        TextEditBoxSetText(AutoBandWindowTemplateSave.name .. "NameEditBox", towstring(selected))
    end
    AutoBandWindowTemplateSave.callback = callback
    WindowSetShowing(AutoBandWindowTemplateSave.name, true)
end

-- Tooltips: one short line per control (the title and stock close button have none).
local SAVE_TIPS = {
    NameLabel = "Name for the new template.",
    NameEditBox = "Name for the new template.",
    OKButton = "Saves the template.",
    CancelButton = "Closes without saving.",
}

function AutoBandWindowTemplateSave.OnControlMouseOver()
    local C = AutoBandWindowCommon
    C.show_tooltip(SAVE_TIPS[C.control(AutoBandWindowTemplateSave.name) or ""])
end

function AutoBandWindowTemplateSave.OnControlMouseOverEnd()
    AutoBandWindowCommon.hide_tooltip()
end
