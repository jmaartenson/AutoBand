-- The tracking table is the authority. Dragging only changes this panel's copy.
AutoBandWindowArrivals = {}
local D, C = AutoBandWindowArrivals, AutoBandWindowCommon
local panel, shell = "AutoBandArrivals", "AutoBandWindow"
local width, top, row_height, capacity = 304, 76, 24, 23
local original, draft, members, editable, dragging, suspended
local rows = {}
-- Only the panel writes these fields. Drop its rendered state on close.
local rendered = {}
local fit = { max_w = 134, fallback_chars = 14, cache = {} }
local roles = { tank = "Tank", healer = "Healer", mdps = "mDPS", rdps = "rDPS" }

local function same(a, b)
    if #a ~= #b then return false end
    for i, key in ipairs(a) do
        if key ~= b[i] then return false end
    end
    return true
end

local function moved(list, from, to)
    local result = {}
    for i, key in ipairs(list) do result[i] = key end
    if from and to then table.insert(result, to, table.remove(result, from)) end
    return result
end

local function place()
    local x = WindowGetScreenPosition(shell)
    local scale = WindowGetScale(shell)
    local screen = GetScreenResolution()
    if WindowGetScale(panel) ~= scale then WindowSetScale(panel,scale) end
    local right = x + (AutoBandWindow.WIDTH + width + 4) * scale <= screen
    WindowClearAnchors(panel)
    if right then
        WindowAddAnchor(panel, "topright", shell, "topleft", 4, 0)
    elseif x >= (width + 4) * scale then
        WindowAddAnchor(panel, "topleft", shell, "topright", -4, 0)
    else
        -- On a narrow screen keep Save and Cancel reachable.
        WindowAddAnchor(panel, "topright", shell, "topright", -4, 0)
    end
end

function D.Reposition()
    if original then place() end
end

local function paint(i, selected)
    local state = rendered[i]
    if state and state.selected == selected then return end
    if state then state.selected = selected end
    local name = rows[i]
    WindowSetAlpha(name .. "Fill", selected and 0.96 or (i % 2 == 0 and 0.42 or 0.18))
    WindowSetShowing(name .. "Edge", selected)
end

local function draw(list, selected)
    for i, key in ipairs(list) do
        local name, p = rows[i], members[key]
        local state = rendered[i]
        if not state then state = {}; rendered[i] = state end
        local color = selected == i and C.HEADER or C.DIM
        if state.color ~= color then C.label(name .. "Number", tostring(i), color) end
        if state.name ~= p.name or state.color ~= color then
            local text = C.fit_text(name .. "Name", "", p.name, "", fit)
            C.label(name .. "Name", text, selected == i and C.HEADER or C.TEXT)
        end
        if state.group ~= p.group or not state.color then
            LabelSetText(name .. "Group", towstring(p.group and ("G" .. p.group) or ""))
            if not state.color then C.color(name .. "Group", C.DIM) end
        end
        if state.role ~= p.role or not state.color then
            C.label(name .. "Role", roles[p.role] or "", AB_const.LABEL_ROLE_COLORS[p.role] or C.DIM)
        end
        state.name, state.color, state.group, state.role = p.name, color, p.group, p.role
        paint(i, selected == i)
    end
end

local function stop_drag()
    if not dragging then return end
    dragging = nil
    WindowUnregisterEventHandler(panel, SystemData.Events.L_BUTTON_UP_PROCESSED)
end

function D.Close()
    if not original then return end
    stop_drag()
    original, draft, members, editable = nil, nil, nil, nil
    fit.cache, rendered = {}, {}
    WindowSetShowing(panel, false)
end

-- Zoning can temporarily clear membership. Recheck the roster and leadership
-- before showing a parked draft. Never carry it across a confirmed leave.
function D.SuspendForSolo()
    if not original then return end
    suspended = {original, draft, editable}
    D.Close()
end

function D.DiscardSuspended()
    suspended = nil
end

function D.SetCovered(covered)
    if not original then return false end
    if covered then stop_drag() else place() end
    WindowSetShowing(panel, not covered)
    if not covered then D.Refresh() end
    return true
end

local function can_edit()
    return AutoBand.inWarband and AutoBand.is_warband_enabled() and AutoBand.live_warband() and AutoBand.is_wb_leader()
end

local function status(message)
    local changed = not same(original, draft)
    local disabled = not editable or not changed
    if rendered.disabled ~= disabled then ButtonSetDisabledFlag(panel .. "Save", disabled) end
    if rendered.changed ~= changed then ButtonSetText(panel .. "Cancel", changed and L"Cancel" or L"Close") end
    rendered.disabled, rendered.changed = disabled, changed
    local hint = message
    if not AutoBand.is_warband_enabled() then hint = "Warband features are off."
    elseif not AutoBand.inWarband then hint = "No active warband."
    elseif #draft == 0 then hint = "Waiting for members."
    elseif not editable then hint = "Only the leader can edit."
    elseif #draft == 1 then hint = "Only one other member."
    elseif not hint then hint = changed and "Save to use this order." or "Oldest first. Drag a row to move it." end
    local color = message and C.WARN or C.DIM
    if rendered.hint ~= hint or rendered.hintColor ~= color then
        C.label(panel .. "Hint", hint, color)
        rendered.hint, rendered.hintColor = hint, color
    end
end

function D.Refresh(message)
    if not original then return end
    if not AutoBandWindow.showing() then D.Close() return end
    local current = AutoBand.arrival_snapshot()
    if #current > capacity then D.Close() return end
    local leader = can_edit()
    if not same(current, original) or editable ~= leader then
        stop_drag()
        if not same(draft, original) then message = message or "List changed. Review the new order." end
        original, draft = current, moved(current)
    end
    editable = leader
    members = {}
    for _, key in ipairs(draft) do
        local meta = AutoBand.wb_arrival_meta and AutoBand.wb_arrival_meta[key]
        members[key] = {name = meta and meta.name or key}
    end
    if #draft > 0 then
        local wb = AutoBand.get_wb()
        wb:foreach_player(function(gid, player)
            local p = members[AutoBand.normalize_wb_player_name(player.name)]
            if p then p.role, p.group = player.role, gid end
        end)
    end
    if rendered.count ~= #draft then
        C.label(panel .. "Count", tostring(#draft), C.HEADER)
        for i = 1, capacity do
            if not rendered.count or (i <= rendered.count) ~= (i <= #draft) then
                WindowSetShowing(rows[i], i <= #draft)
            end
        end
        rendered.count = #draft
    end
    if not dragging then draw(draft) end
    status(message)
end

function D.Toggle()
    if not AutoBand.actions_enabled() then return end
    if original then D.Close() return end
    if not DoesWindowExist(panel) then
        -- Outside the shell, WAR-64 draws its children but sends clicks
        -- through them. Anchor to the shell and let Root own the input area.
        CreateWindowFromTemplate(panel, "AutoBandArrivalPanel", "Root")
        C.label(panel .. "Title", "Arrival order", C.HEADER)
        ButtonSetText(panel .. "Save", L"Save")
        for i = 1, capacity do
            local name = panel .. "Row" .. i
            rows[i] = name
            CreateWindowFromTemplate(name, "AutoBandArrivalRow", panel)
            WindowSetId(name, i)
            WindowAddAnchor(name, "topleft", panel, "topleft", 12, top + (i-1)*row_height)
        end
        if AutoBandWindowTheme then AutoBandWindowTheme.StyleArrivals() end
    end
    place()
    if suspended then
        original, draft, editable = unpack(suspended)
        suspended = nil
    else
        original, draft = {}, {}
    end
    WindowSetShowing(panel, true)
    D.Refresh()
end

function D.BeginDrag()
    if not editable or dragging or #draft < 2 or not can_edit() then return end
    local i = WindowGetId(SystemData.ActiveWindow.name)
    if not draft[i] then return end
    C.hide_tooltip()
    dragging = i
    WindowRegisterEventHandler(panel, SystemData.Events.L_BUTTON_UP_PROCESSED, "AutoBandWindowArrivals.Drop")
    paint(i, true)
end

function D.OnRowOver()
    if not draft then return end
    local i = WindowGetId(SystemData.ActiveWindow.name)
    if not draft[i] then return end
    if dragging then
        draw(moved(draft, dragging, i), i)
    else
        if editable then paint(i, true) end
        local hint = editable and " - Drag to reorder." or " - View only."
        C.show_tooltip(members[draft[i]].name .. hint)
    end
end

function D.OnRowOut()
    if draft and not dragging then
        paint(WindowGetId(SystemData.ActiveWindow.name), false)
        C.hide_tooltip()
    end
end

-- The processed release also fires outside the original control. Resolve the
-- actual destination in scaled client coordinates, even after a fast drag.
function D.Drop()
    if not dragging then return end
    local from = dragging
    stop_drag()
    local x, y = WindowGetScreenPosition(panel)
    local scale, mouse = WindowGetScale(panel), SystemData.MousePosition
    local col = (mouse.x - x) / scale
    local to = math.floor(((mouse.y - y) / scale - top) / row_height) + 1
    if draft[to] and col >= 12 and col < width - 12 and can_edit() then
        draft = moved(draft, from, to)
    end
    draw(draft)
    status()
end

function D.Save()
    if not draft or dragging or same(original, draft) then return end
    if AutoBand.solo_paused or not AutoBand.live_warband() then return end
    local ok, reason = AutoBand.save_arrival_order(original, draft)
    if ok then D.Close() else D.Refresh(reason) end
end

function D.OnHint()
    if SystemData.ActiveWindow.name == panel .. "Save" then
        C.show_tooltip("Use this order for backfill until you leave, reset or reload.")
    else
        C.show_tooltip("Close without changing arrival order.")
    end
end
