-- Visual preferences belong to the player. A change must not re-open a
-- page, reapply a template or replace a draft in any of the edit boxes.
AutoBandWindowTheme = {}
local Theme, C = AutoBandWindowTheme, AutoBandWindowCommon
local shell, combo = "AutoBandWindow", "AutoBandWindowThemeComboBox"
local loading = false

local skins = {
    iron = {
        palette = {
            TEXT = {236,226,209}, DIM = {175,161,145}, HEADER = {255,213,147},
            LINK = {234,162,103}, LINK_HOVER = {255,226,159},
        },
        base = {14,11,10}, panel = {29,22,18}, sidebar = {34,26,22}, band = {88,24,18},
        accent = {192,139,69}, rule = {112,83,55}, underline = {232,180,104}, stripe = {54,40,31},
        title = {255,230,176}, nav = {{218,201,173},{255,241,204},{255,213,134},{255,235,183}},
        active = {99,26,19}, edge = {230,176,92},
        arrival = {62,24,17}, row = {60,45,33}, marker = {207,149,79}, trim = {155,99,51},
    },
    wildwood = {
        palette = {
            TEXT = {232,238,216}, DIM = {168,191,164}, HEADER = {255,228,158},
            LINK = {155,225,147}, LINK_HOVER = {235,255,190},
        },
        base = {8,18,14}, panel = {12,32,23}, sidebar = {13,35,25}, band = {24,74,47},
        accent = {222,186,99}, rule = {111,131,75}, underline = {246,209,116}, stripe = {35,67,48},
        title = {255,237,182}, nav = {{216,229,199},{255,246,203},{255,233,150},{255,251,203}},
        active = {24,78,42}, edge = {244,203,107},
        arrival = {25,65,41}, row = {37,75,54}, marker = {215,192,109}, trim = {159,155,83},
    },
    moonrise = {
        palette = {
            TEXT = {235,232,255}, DIM = {179,176,208}, HEADER = {233,222,255},
            LINK = {165,203,255}, LINK_HOVER = {225,245,255},
        },
        base = {11,9,23}, panel = {24,18,46}, sidebar = {25,18,48}, band = {60,39,99},
        accent = {184,167,251}, rule = {91,79,141}, underline = {175,204,255}, stripe = {53,42,86},
        title = {242,230,255}, nav = {{210,206,239},{233,239,255},{244,229,255},{252,249,255}},
        active = {63,42,110}, edge = {193,190,255},
        arrival = {57,38,95}, row = {66,52,101}, marker = {180,199,255}, trim = {148,127,207},
    },
}

-- Both native layouts use grey labels, gold headings and blue links.
local native_palette = {
    TEXT = {225,225,225}, DIM = {150,150,150}, HEADER = {255,204,102},
    LINK = {140,190,255}, LINK_HOVER = {215,235,255},
}

local panels = {
    Tools = {"SearchRole", "Organize", "Kick", "PmLimit"},
    Realm = {"Stats", "Leaders", "Data", "Groups"},
    Template = {"ComboBox", "Roles", "Placement", "Organize", "Icon"},
    Config = {"Composition", "Social", "Remove", "Chat"},
    Recruitment = {"Format", "Preview"},
}
local dialogs = {
    "AutoBandWindowTemplateSave", "AutoBandWindowTemplateDeleteConfirm", "AutoBandWindowLeaderPromotionPopup",
    "AutoBandWindowScoreboardPreview", "AutoBandCopyLinkWindow",
}
local current = skins.iron

local function tint(name, color)
    WindowSetTintColor(name, color[1], color[2], color[3])
end

function Theme.StyleDialog(name)
    if not DoesWindowExist(name) then return end
    tint(name .. "TitleBarBand", current.band)
    tint(name .. "TitleBarLine", current.accent)
    tint(name .. "BackgroundFill", current.panel)
    C.color(name .. "TitleBarText", current.title)
end

function Theme.StyleArrivals()
    local name = "AutoBandArrivals"
    if not DoesWindowExist(name) then return end
    tint(name .. "Backing", current.base)
    tint(name .. "Banner", current.arrival)
    tint(name .. "Rule", current.trim)
    tint(name .. "Footer", current.rule)
    for i = 1, AB_const.MAX_WB_GROUPS * AB_const.GROUP_SIZE - 1 do
        tint(name .. "Row" .. i .. "Fill", current.row)
        tint(name .. "Row" .. i .. "Edge", current.marker)
    end
end

-- The full slices end in a bright leaf or star. Use just the gradient
-- behind right-aligned text, preview arrows and longer sidebar labels.
local plain_bands = {
    ToolsTabOrganize = true, TemplateTabRoles = true, TemplateTabIcon = true, RealmTabData = true,
    RealmTabGroups = true, RecruitmentTabFormat = true, RecruitmentTabPreview = true,
}
local long_tabs = {config=true, chat=true, templates=true, recruitment=true, placement=true}

local function art(prefix, suffix, plain_width, height)
    local function show(name, selected)
        if selected and plain_width then
            if type(DynamicImageSetTextureDimensions) == "function" then
                DynamicImageSetTextureDimensions(name, plain_width, height)
            else
                selected = false -- Use the tinted backing when texture sizing is unavailable.
            end
        end
        WindowSetShowing(name, selected)
    end
    show(prefix .. "Wildwood" .. suffix, current == skins.wildwood)
    show(prefix .. "Moonrise" .. suffix, current == skins.moonrise)
end

local function apply(key)
    local classic = key == "legacy" or key == "oldlegacy"
    local p = classic and skins.iron or skins[key]
    current = p
    C.apply_palette(classic and native_palette or p.palette)
    C.color(shell .. "TitleBarText", p.title)
    tint(shell .. "PageBacking", p.base)
    WindowSetShowing(shell .. "PageBacking", not classic)
    tint(shell .. "GlobalStripBacking", p.sidebar)
    for _, name in ipairs({"MembersDivider", "PlacementDivider", "GlobalStripSeparator"}) do
        tint(shell .. name, p.rule)
    end
    WindowSetShowing(shell .. "TitleBarSky", key == "iron")
    WindowSetShowing(shell .. "Iron", key == "iron")
    art(shell .. "TitleBar", "")
    art(shell, "Field")
    art(shell, "Sidebar")
    AutoBandWindowTools.RefreshRecruitTexture(classic and "iron" or key)

    for _, tab in ipairs(AutoBandWindow.Tabs) do
        local active = tab.button .. "Active"
        tint(active .. "Fill", p.active)
        tint(active .. "Line", p.edge)
        art(active, "", long_tabs[tab.page] and 108, 46)
        -- Normal, highlighted, pressed, pressed and highlighted.
        for i, state in ipairs({0, 3, 1, 4}) do
            local c = p.nav[i]
            ButtonSetTextColor(tab.button, state, c[1], c[2], c[3])
        end
    end
    for page, frames in pairs(panels) do
        for _, name in ipairs(frames) do
            local id = page .. "Tab" .. name
            local frame = shell .. id .. "Frame"
            WindowSetShowing(frame, not classic)
            tint(frame .. "Field", p.panel)
            tint(frame .. "Band", p.band)
            tint(frame .. "Accent", p.accent)
            art(frame, "", plain_bands[id] and 460, 36)
        end
    end
    for i = 1, 5, 2 do tint(shell .. "TemplateTabGridBandsRow" .. i, p.stripe) end
    tint(shell .. "RecruitmentTabRegionRule", p.underline)
    tint(shell .. "RecruitmentTabLfgRule", p.underline)
    for _, name in ipairs(dialogs) do Theme.StyleDialog(name) end
    Theme.StyleArrivals()
    if AutoBandWindowLegacy then AutoBandWindowLegacy.Apply(key) end
end

function Theme.Initialize()
    loading = true
    C.label(shell .. "ThemeLabel", "Theme", C.HEADER)
    ComboBoxClearMenuItems(combo)
    for _, choice in ipairs(AB_const.UI_THEMES) do ComboBoxAddMenuItem(combo, towstring(choice.label)) end
    local index = AB_const.theme_index(AutoBand.saved.ui_theme)
    ComboBoxSetSelectedMenuItem(combo, index)
    apply(AB_const.UI_THEMES[index].key)
    loading = false
end

function Theme.Select(index)
    if not AB_const.UI_THEMES[index] then return end
    loading = true
    ComboBoxSetSelectedMenuItem(combo,index)
    loading = false
    Theme.OnChanged()
end

function Theme.OnChanged()
    if loading then return end
    local choice = AB_const.UI_THEMES[ComboBoxGetSelectedMenuItem(combo)]
    if not choice then
        loading = true
        ComboBoxSetSelectedMenuItem(combo, AB_const.theme_index(AutoBand.saved.ui_theme))
        loading = false
        return
    end
    if choice.key == AutoBand.saved.ui_theme then return end
    apply(choice.key)
    AutoBand.saved.ui_theme = choice.key
end

function Theme.OnHover()
    C.show_tooltip("Change the look of AutoBand on every page.")
end
