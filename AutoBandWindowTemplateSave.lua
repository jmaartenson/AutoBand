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
    local name = tostring(TextEditBoxGetText(AutoBandWindowTemplateSave.name .. "NameEditBox"))
    AutoBandWindowTemplateSave.Hide()
    if AutoBand.valid_template_name(name) and AutoBandWindowTemplateSave.callback then
        AutoBandWindowTemplateSave.callback(name)
    end
end

function AutoBandWindowTemplateSave.OnCancel()
    AB_util.debug("Cancel")
    AutoBandWindowTemplateSave.Hide()
end

function AutoBandWindowTemplateSave.Hide()
    WindowSetShowing(AutoBandWindowTemplateSave.name, false)
    -- mask down
    WindowSetShowing(AutoBandWindowTemplate.name .. "Mask", false)
end

function AutoBandWindowTemplateSave.ShowModal(callback)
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
