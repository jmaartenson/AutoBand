-- Career slots reserve places inside the existing role caps. A request is
-- always for a real career line playing the slot's effective role.
AB_careers = {}
local M = AB_careers
local C = GameData.CareerLine
local names = {
    [C.IRON_BREAKER] = "Ironbreaker", [C.SWORDMASTER] = "Swordmaster",
    [C.KNIGHT] = "Knight of the Blazing Sun", [C.BLACK_ORC] = "Black Orc",
    [C.BLACKGUARD] = "Black Guard", [C.CHOSEN] = "Chosen",
    [C.RUNE_PRIEST] = "Rune Priest", [C.WARRIOR_PRIEST] = "Warrior Priest",
    [C.ARCHMAGE] = "Archmage", [C.ZEALOT] = "Zealot", [C.SHAMAN] = "Shaman",
    [C.DISCIPLE] = "Disciple of Khaine", [C.SLAYER] = "Slayer",
    [C.WHITE_LION] = "White Lion", [C.WITCH_HUNTER] = "Witch Hunter",
    [C.CHOPPA] = "Choppa", [C.MARAUDER] = "Marauder", [C.WITCH_ELF] = "Witch Elf",
    [C.BRIGHT_WIZARD] = "Bright Wizard", [C.SORCERER] = "Sorcerer",
    [C.SHADOW_WARRIOR] = "Shadow Warrior", [C.SQUIG_HERDER] = "Squig Herder",
    [C.ENGINEER] = "Engineer", [C.MAGUS] = "Magus",
}
local short = {
    [C.KNIGHT] = "KotBS", [C.RUNE_PRIEST] = "RP", [C.WARRIOR_PRIEST] = "WP",
    [C.DISCIPLE] = "DoK", [C.BRIGHT_WIZARD] = "BW", [C.SQUIG_HERDER] = "SH",
    [C.WITCH_HUNTER] = "WH", [C.SHADOW_WARRIOR] = "SW",
}

function M.name(id)
    return names[id]
end

function M.short_name(id)
    return short[id] or names[id]
end

-- Career shorthand from https://wiki.returnofreckoning.com/Glossary
-- The editor uses abbreviations. Adverts and party notes shorten names to fit.
local abbreviations = {
    [C.IRON_BREAKER] = "IB", [C.SWORDMASTER] = "SM", [C.BLACK_ORC] = "BO",
    [C.BLACKGUARD] = "BG", [C.CHOSEN] = "CH", [C.ARCHMAGE] = "AM",
    [C.ZEALOT] = "Zeal", [C.SHAMAN] = "SHM", [C.SLAYER] = "SLA",
    [C.WHITE_LION] = "WL", [C.CHOPPA] = "CHP", [C.MARAUDER] = "Mara",
    [C.WITCH_ELF] = "WE", [C.SORCERER] = "Sorc", [C.ENGINEER] = "ENG", [C.MAGUS] = "Mag",
}

function M.abbreviation(id)
    return abbreviations[id] or short[id]
end

-- BW/Sorc weighting changes the cap, not the career the leader requests.
function M.is_weighted_caster(id)
    return id == C.BRIGHT_WIZARD or id == C.SORCERER
end

function M.reservation_role(id, role, settings)
    if M.is_weighted_caster(id) and (role == AB_const.MDPS or role == AB_const.RDPS) then
        return settings.bw_sorc_as_mdps and AB_const.MDPS or AB_const.RDPS
    end
    return role
end

function M.is_off_spec(id, role)
    return not M.is_weighted_caster(id) and AB_const.CAREERLINE_MAP[id] ~= role
end

function M.supports_role(id, role)
    if not names[id] then return false end
    if AB_const.CAREERLINE_MAP[id] == role then return true end
    if M.is_weighted_caster(id) then return role == AB_const.MDPS end
    return AB_const.CAREERLINE_MAP[AB_wb.get_alt_spec_transformed_career(id)] == role
end

local function bucket(role, split)
    if not split and (role == "mdps" or role == "rdps") then return "dps" end
    return role
end

local cap_keys = { tank = "max_tanks", healer = "max_healers", dps = "max_dps", mdps = "max_mdps", rdps = "max_rdps" }

local function compile(layout, saved, faction)
    if type(layout) ~= "table" then return nil, "Missing template layout." end
    local plan = { slots = {}, by_role = {}, requested = {}, missing = {}, reserved = {},
        split = saved.dps_weighting_enabled, faction = faction or AutoBand.faction,
        bw_sorc_as_mdps = saved.bw_sorc_as_mdps }
    for group = 1, AB_const.MAX_WB_GROUPS do
        local row = layout[group]
        if row ~= nil and type(row) ~= "table" then return nil, "Invalid template group." end
        for index = 1, AB_const.GROUP_SIZE do
            local slot = row and row[index]
            if slot ~= nil and type(slot) ~= "table" then return nil, "Invalid template slot." end
            if slot and slot.careerLine ~= nil then
                local id = slot.careerLine
                local role = M.reservation_role(id, slot.role, saved)
                if not M.supports_role(id, role) then return nil, "Invalid career for this role." end
                if AB_const.CAREERLINE_FACTIONMAP[id] ~= plan.faction then
                    return nil, "Pick careers from your realm."
                end
                if saved.restrict_same_race and AB_const.CAREERLINE_RACEMAP[id] ~= AutoBand.race then
                    return nil, names[id] .. " conflicts with your race restriction."
                end
                if saved.autokick_we_wh_enabled and (id == C.WITCH_ELF or id == C.WITCH_HUNTER) then
                    return nil, names[id] .. " conflicts with your stealth rule."
                end
                local key = bucket(role, plan.split)
                plan.requested[key] = (plan.requested[key] or 0) + 1
                local cap = saved[cap_keys[key]]
                if type(cap) ~= "number" or cap ~= math.floor(cap) or cap > 24 or plan.requested[key] > cap then
                    return nil, "Career slots exceed the " .. key .. " cap."
                end
                local targets = plan.by_role[role] or {}
                plan.by_role[role] = targets
                if not targets[id] then
                    local target = { role = role, id = id, key = key, count = 0, matches = {} }
                    targets[id] = target
                    plan.slots[#plan.slots + 1] = target
                end
                targets[id].count = targets[id].count + 1
            end
        end
    end
    return plan
end

local function no_leader_slot(plan, saved, id, role)
    local key = bucket(role, plan.split)
    if not plan.requested[key] or plan.requested[key] < saved[cap_keys[key]] then return false end
    return not (plan.by_role[role] and plan.by_role[role][id])
end

function M.validate(layout, saved)
    saved = saved or AutoBand.saved
    local plan, reason = compile(layout, saved)
    local player = GameData.Player
    if plan and #plan.slots > 0 and player and player.career and player.career.line and AutoBand.is_wb_leader() then
        if no_leader_slot(plan, saved, player.career.line, AutoBand.GetLeaderEffectiveRoleCategory()) then
            return false, "Leave room for your own career in this template."
        end
    end
    return plan ~= nil, reason
end

function M.preview_plan(layout, settings, faction)
    return compile(layout, settings, faction)
end

function M.active(saved)
    if AutoBand.career_enforcement_paused then return nil end
    if saved.autokick_enabled ~= true then return nil end
    local key = AutoBand.template_active_key
    if not key or key == AB_const.EMPTY_TEMPLATE or key == AB_const.CURRENT_WB then return nil end
    local entry = saved.templates and saved.templates[key]
    if type(entry) ~= "table" or type(entry.settings) ~= "table" or entry.settings.enforce_careers ~= true then
        return nil
    end
    local plan = compile(entry.layout, saved)
    if not plan or #plan.slots == 0 then return nil end
    return plan
end

-- The enforcement pass already excludes pending removals. When projecting
-- demand before it runs, apply the same unconditional eligibility checks
-- without enqueueing a removal or changing the roster.
function M.excluded(player, saved, ignored)
    if not player.name or AutoBand.is_addon_user_kick_target(player.name) then return false end
    if ignored and ignored[AutoBand.normalize_wb_player_name(player.name)] then return true end
    if saved.autokick_rvrzone_enabled and player.zoneNum and player.zoneNum ~= 0
        and not AutoBand.is_allowed_rvr_or_city_zone(player.zoneNum) then return true end
    local id = player.careerLine
    local race = AB_const.CAREERLINE_RACEMAP[id]
    if saved.restrict_same_race and AutoBand.raceDetermined and race and race ~= AutoBand.race then return true end
    return saved.autokick_we_wh_enabled and (id == C.WITCH_ELF or id == C.WITCH_HUNTER)
end

-- Only members who pass the race, rank, ignore and zone checks can fill a reservation.
-- Do not infer a player's career from the role (an alt spec can change it).
function M.observe(plan, player, below_rank, social_rank, is_leader)
    if not player.name or not names[player.careerLine] or not AB_const.ROLE_CATEGORIES[player.role] or
        AB_const.CAREERLINE_FACTIONMAP[player.careerLine] ~= plan.faction then
        plan.invalid = true
        return
    end
    -- A custom DPS assignment changes the count, not the caster's identity.
    local by_career = plan.by_role[M.reservation_role(player.careerLine, player.role, plan)]
    local target = by_career and by_career[player.careerLine]
    if is_leader and no_leader_slot(plan, AutoBand.saved, player.careerLine, player.role) then plan.invalid = true end
    if target and not below_rank then
        local matches = target.matches
        matches[#matches + 1] = {
            name = player.name, leader = is_leader == true, priority = social_rank or 0,
            arrival = AutoBand.get_arrival_index(player.name) or -1,
        }
    end
end

local function keep_first(a, b)
    if a.leader ~= b.leader then return a.leader end
    if a.priority ~= b.priority then return a.priority > b.priority end
    if a.arrival ~= b.arrival then return a.arrival < b.arrival end
    return a.name > b.name
end

function M.resolve(plan)
    if not plan or plan.invalid then return nil end
    for _, target in ipairs(plan.slots) do
        local matches = target.matches
        if #matches > target.count then table.sort(matches, keep_first) end
        for i = 1, math.min(target.count, #matches) do
            plan.reserved[matches[i].name] = true
        end
        target.need = math.max(0, target.count - #matches)
        if target.need > 0 then
            local key = target.key
            plan.missing[key] = (plan.missing[key] or 0) + target.need
        end
    end
    return plan
end

-- Both chat and party notes group career requests by their role cap, then
-- show only the remaining flexible vacancies. Keep template order per role.
function M.each_opening(summary, career, flexible)
    local plan = summary.careers
    local function role(key, total)
        local count = plan and plan.missing[key] or 0
        if count > 0 then
            for _, slot in ipairs(plan.slots) do
                if slot.key == key and slot.need > 0 then career(slot) end
            end
        end
        if total > count then flexible(key, total - count, count > 0) end
    end
    role("tank", summary.neededTank)
    role("healer", summary.neededHealer)
    if summary.use_dps_weighting_for_message then
        role("mdps", summary.neededMdps)
        role("rdps", summary.neededRdps)
    else
        role("dps", summary.neededDps)
    end
end

local compact_roles = { tank = "t", healer = "h", mdps = "md", rdps = "rd", dps = "d" }

-- Prefer a single abbreviation that just covers the excess. If none can,
-- save as much as possible and check again without reordering the slots.
local function shorten_careers(parts, choices, excess)
    while excess > 0 and #choices > 0 do
        local best = 1
        for i = 2, #choices do
            local gain, current = choices[i].gain, choices[best].gain
            if (current < excess and gain > current) or (gain >= excess and gain < current) then
                best = i
            end
        end
        local choice = table.remove(choices, best)
        parts[choice.index] = choice.text
        excess = excess - choice.gain
    end
end

function M.note_parts(summary, style, stealth_suffix, budget, separator)
    local parts, choices = {}, {}
    local compact = style == "short" or style == "micro"
    local function add(slot)
        local count = style == "micro" and slot.need == 1 and "" or tostring(slot.need)
        local prefix = count .. (compact and "" or " ")
        if M.is_off_spec(slot.id, slot.role) then
            local spec = slot.role == "mdps" and "m" or "r"
            prefix = prefix .. spec .. (compact and "" or "DPS ")
        end
        local full, short_name = M.name(slot.id), M.abbreviation(slot.id)
        parts[#parts + 1] = prefix .. (compact and short_name or full)
        if not compact and #short_name < #full then
            choices[#choices + 1] = { index = #parts, gain = #full - #short_name, text = prefix .. short_name }
        end
    end
    local function flexible(role, count, other)
        local label = compact_roles[role]
        if not compact then
            local plural = count > 1 and (role == "tank" or role == "healer")
            label = (other and " other " or " ") .. role .. (plural and "s" or "")
        end
        if role == "mdps" or role == "dps" then label = label .. stealth_suffix end
        parts[#parts + 1] = tostring(count) .. label
    end
    M.each_opening(summary, add, flexible)
    if not compact and budget then
        shorten_careers(parts, choices, #table.concat(parts, separator) - budget)
    end
    return parts
end

-- Preserve off-spec qualifiers even when a long advert needs icons alone.
function M.request_text(slot, style)
    local icon = AB_const.CAREERLINE_ICON_MAP[slot.id]
    local icon_only = style == "micro" and icon
    local name = style and M.abbreviation(slot.id) or M.short_name(slot.id)
    local label = icon_only and "" or " " .. name
    if M.is_off_spec(slot.id, slot.role) then
        label = (slot.role == "mdps" and " mDPS" or " rDPS") .. label
    end
    return tostring(slot.need) .. (icon_only or (icon and " " .. icon) or "") .. label
end

function M.next_career(plan, role)
    for _, target in ipairs(plan.slots) do
        if target.key == role and target.need > 0 then
            return M.short_name(target.id)
        end
    end
end

function M.reason(plan, role)
    return "this spot is reserved for " .. M.next_career(plan, role) .. ". Please try again later."
end

M.hard_rule = { autokick_enabled = true, enforce_careers = true }
M.backfill_rule = { autokick_enabled = true, backfill_enabled = true, enforce_careers = true }
M.rank_backfill_rule = { autokick_enabled = true, backfill_enabled = true, autokick_low_rank_enabled = true, enforce_careers = true }
