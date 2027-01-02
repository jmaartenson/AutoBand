-- Only the sender chooses a channel. Presets can be copied into Custom for editing.
AB_recruitment = {}
local R = AB_recruitment
R.max_format = 240
local MAX_BODY = 444
local old_example = "{needs} | {zone} | {rank} | {join} | {discord} | {backfill} | {priority}"
R.example = "{prefix} LF {needs} | in {zone} | {rank} | {join}"
R.empty_message = "The advert is empty for this channel."
R.presets = {
    classic = "{icon} {prefix} {contact} {race} {purpose} {caps} Warband needs | {needs} | in - {zone} | " ..
        "{backfill} | {rank} | Please {join} | {discord} | {priority} | {icon}",
    invite = "{icon} {prefix} {join}{place}. {race} {purpose} {caps} WB looking for {list} | " ..
        "{backfill} | {rank} | {discord} | {priority} | {icon}",
    spots = "{icon} {prefix} {openings}{place}. {race} {purpose} {caps} WB | {roles} | " ..
        "{backfill} | {rank} | {discord} | {priority} | {join} | {icon}",
}
-- The validator and the field guide share the same set of supported tags.
R.fields = {
    icon = "Adds the AutoBand chat icon.",
    prefix = "Shows your coloured prefix or guild link when you lead.",
    purpose = "Shows the selected activity, such as Roaming.",
    race = "Adds the race theme when you restrict the warband to one race.",
    caps = "Shows the enforced tank, healer and DPS limits, such as 8-8-8.",
    zone = "Use | in {zone} for a separate phrase that disappears in Region.",
    place = "Use {join}{place} to add the location inline in LFG and /t4.",
    needs = "Lists missing careers and roles with slashes, including any limit on open spots.",
    list = "Lists vacancies in words, such as 2 tanks and 1 healer.",
    roles = "Lists missing careers and roles with slashes, without the open spot limit.",
    spots = "Shows just the number of open spots.",
    openings = "Shows the count as '1 spot open' or '3 spots open'.",
    rank = "Shows the CR range or minimum rank for the roles you need.",
    priority = "Shows guild or friend priority when it can affect who gets a spot.",
    leader = "Links the warband leader's name, even when someone else recruits.",
    join = "Shows msg/join for an open warband or msg for a closed one, plus the leader link.",
    contact = "Adds the leader link only when recruiting for others and it hasn't appeared yet.",
    discord = "Shows the Discord requirement and whether a mic is needed.",
    backfill = "Adds 'BackFill active' while backfill applies.",
}

function R.validate(text)
    if type(text) ~= "string" or #text > R.max_format then return false, "Use up to 240 characters." end
    if text:find("[<>]") then return false, "Use [ ] instead of < >." end
    if text:find("[\r\n]") then return false, "Use | instead of a line break." end
    if text:find("[^ -~]") then return false, "Use plain ASCII characters." end
    local unknown
    local rest = text:gsub("{([^{}]*)}", function(key)
        if not R.fields[key] then unknown = unknown or key end
        return ""
    end)
    if rest:find("[{}]") then return false, "Check for a missing or extra { or }." end
    if unknown then
        if unknown == "" then return false, "Choose a tag to fill the empty braces." end
        local key = unknown:lower()
        local guess = R.fields[key] and key or key:gsub("s$", "")
        if not R.fields[guess] then guess = key .. "s" end
        local hint = R.fields[guess] and (" Try {" .. guess .. "}.") or ""
        return false, "Unknown tag {" .. unknown:sub(1, 16) .. "}." .. hint
    end
    if not text:gsub("{icon}", ""):find("[^ |]") then return false, "Enter a message or a field." end
    return true
end

function R.init()
    local s = AutoBand.saved
    if s.recruitment_style ~= "custom" and s.recruitment_style ~= "invite" and s.recruitment_style ~= "spots" then
        s.recruitment_style = "classic"
    end
    local text = s.recruitment_format
    -- Unversioned formats store the needs phrase. Wrap it once with the
    -- warband description, icons and contact for the recruiting leader.
    if s.recruitment_format_version == nil and R.validate(text) and #text <= 160 and text:find("{needs}", 1, true) then
        if text == old_example and s.recruitment_style ~= "custom" then
            s.recruitment_format = R.example
        else
            s.recruitment_format = "{icon} {prefix} {race} {purpose} {caps} WB | " .. text .. " | {contact} | {icon}"
        end
    end
    s.recruitment_format_version = 2
    if not R.validate(s.recruitment_format) then
        s.recruitment_format = R.example
        if s.recruitment_style == "custom" then s.recruitment_style = "classic" end
    end
end

function R.reset()
    AutoBand.saved.recruitment_style = "classic"
    AutoBand.saved.recruitment_format = R.example
    AutoBand.saved.recruitment_format_version = 2
    AutoBand.refresh_settings_ui({ recruitment_changed = true })
end

local function without_separator(text)
    return (text:gsub("^ %- ", ""))
end

local function spoken_list(ad)
    if #ad.parts == 1 then return ad.parts[1] end
    local conjunction = ad.spots == 1 and " or " or " and "
    return table.concat(ad.parts, ", ", 1, #ad.parts - 1) .. conjunction .. ad.parts[#ad.parts]
end

-- A pipe separates phrases. A missing qualifier drops its phrase, while
-- inline heading fields can disappear independently of the surrounding text.
local optional = { zone = true, rank = true, backfill = true, priority = true, discord = true }
local function compose(ad, format, include_zone)
    local zone = include_zone and ad.zone:gsub("^ %- in %- ", "") or ""
    local openings = ad.spots .. (ad.spots == 1 and " spot open" or " spots open")
    local values = {
        needs = ad.needs, spots = tostring(ad.spots), openings = openings,
        roles = ad.limited and table.concat(ad.parts, ad.spots == 1 and " or " or " / ") or ad.needs,
        zone = zone, place = zone ~= "" and " in " .. zone or "",
        rank = without_separator(ad.rank), join = ad.join, leader = ad.leader,
        contact = ad.member and ad.leader or "", discord = without_separator(ad.discord),
        backfill = without_separator(ad.backfill), priority = without_separator(ad.priority),
        prefix = ad.prefix, icon = ad.icon, caps = ad.caps, purpose = ad.purpose, race = ad.race,
    }
    if format:find("{list}", 1, true) then
        values.list = spoken_list(ad) .. (ad.limited and ". " .. openings or "")
    end
    local pieces, last_icon = {}, false
    for part in format:gmatch("[^|]+") do
        -- In a sentence, omit the preposition with the zone, not the
        -- invitation or role list. Standalone zone phrases stay optional.
        if zone == "" and part:gsub("{zone}", ""):find("{[a-z]+}") then
            part = part:gsub("%f[%a][Ii][Nn] +{zone}", "")
        end
        local skip, has_needs, has_contact = false, false, false
        local value = part:gsub("{([a-z]+)}", function(key)
            -- Only a retained phrase can suppress a later fallback contact.
            if key == "contact" and has_contact then return "" end
            if key == "leader" or key == "join" or key == "contact" then has_contact = true end
            if key == "needs" or key == "list" or key == "roles" then has_needs = true end
            if optional[key] and values[key] == "" then skip = true end
            return values[key]
        end)
        value = value:gsub(" +", " "):match("^ *(.-) *$")
        if value ~= "" and (not skip or has_needs) then
            local icon = value == ad.icon
            if #pieces > 0 then pieces[#pieces + 1] = (icon or last_icon) and " " or " - " end
            pieces[#pieces + 1] = value
            if value:find(ad.leader, 1, true) then values.contact = "" end
            last_icon = icon
        end
    end
    local message = table.concat(pieces)
    if not message:gsub("<icon%d+>", ""):find("%S") then return nil, R.empty_message end
    return message
end

function R.render(ad, style, format, include_zone)
    if style == "custom" then
        local valid, why = R.validate(format)
        if not valid then return nil, why end
    else
        format = R.presets[style] or R.presets.classic
    end
    local message, warning = compose(ad, format, include_zone)
    if not message or #message <= MAX_BODY then return message, warning end
    -- Keep every vacancy and off-spec qualifier. Shorten only the generated
    -- requests, never cut a link or change the other channel's preview.
    if ad.career_slots then
        local parts = {}
        for i, part in ipairs(ad.parts) do
            local slot = ad.career_slots[i]
            if slot then
                parts[i] = AB_careers.request_text(slot, "short")
            else
                -- Generic roles already have names. Keep race and exclusion icons.
                for _, key in ipairs({ "tank", "healer", "mdps", "rdps", "dps" }) do
                    part = part:gsub(AB_const.ICONS[key] .. " ", "")
                end
                parts[i] = part
            end
        end
        local compact = {}
        for k, v in pairs(ad) do compact[k] = v end
        compact.parts = parts
        compact.needs = table.concat(parts, ad.spots == 1 and " or " or ", ")
        ad = compact
        message, warning = compose(ad, format, include_zone)
        if #message > MAX_BODY then
            for i, slot in pairs(ad.career_slots) do
                parts[i] = AB_careers.request_text(slot, "micro")
            end
            compact.needs = table.concat(parts, ad.spots == 1 and " or " or ", ")
            message, warning = compose(ad, format, include_zone)
        end
    end
    if #message > MAX_BODY then
        return nil, "Too long for chat. Shorten the message."
    end
    return message, warning
end

local function read_roster()
    if AutoBand.cached_wb and not AutoBand.cache_dirty then return AutoBand.cached_wb end
    local groups = {}
    for i, group in ipairs(GetBattlegroupMemberData()) do
        local players = {}
        for j, member in ipairs(group.players) do
            -- The loader annotates each player with their current role.
            local copy = {}
            for key, value in pairs(member) do copy[key] = value end
            players[j] = copy
        end
        groups[i] = { players = players }
    end
    local wb = AB_wb:new()
    wb:load_from_wbdata(groups)
    return wb
end

-- Example rosters never enter the live cache. The numbers are players
-- already present, in tank, healer, melee and ranged order.
R.samples = {
    { title = "Open", counts = { 2, 1, 2, 1 }, free = true },
    { title = "8-8-8", counts = { 4, 4, 2, 2 } },
    { title = "8-8-8, mixed careers", counts = { 6, 6, 2, 2 }, careers = { "tank", "healer", "mdps" } },
    { title = "8-8-8, split DPS", counts = { 6, 6, 3, 2 }, split = true },
    { title = "8-8-8, DPS careers", counts = { 7, 7, 2, 2 }, split = true, careers = { "mdps", "rdps" } },
    { title = "Career backfill", counts = { 6, 6, 4, 4 }, backfill = true, careers = { "tank", "healer" } },
    { title = "Guild priority, closed", counts = { 7, 7, 3, 4 }, guild = true, closed = true },
    { title = "Friend priority", counts = { 7, 8, 4, 4 }, friend = true, careers = { "tank" } },
    { title = "Guild + friends", counts = { 7, 7, 4, 4 }, guild = true, friend = true, backfill = true },
}

local function sample_roster(profile)
    local player = GameData.Player or {}
    local faction = AutoBand.faction or AB_const.CAREERLINE_FACTIONMAP[player.career and player.career.line]
    local c = GameData.CareerLine
    local pool, wanted
    if faction == AB_const.ORDER then
        pool = { c.SWORDMASTER, c.WARRIOR_PRIEST, c.SLAYER, c.ENGINEER }
        wanted = { tank = c.IRON_BREAKER, healer = c.RUNE_PRIEST, mdps = c.WHITE_LION, rdps = c.BRIGHT_WIZARD }
    elseif faction == AB_const.DESTRUCTION then
        pool = { c.BLACK_ORC, c.DISCIPLE, c.MARAUDER, c.MAGUS }
        wanted = { tank = c.CHOSEN, healer = c.ZEALOT, mdps = c.CHOPPA, rdps = c.SORCERER }
    else
        return nil
    end
    local saved = AutoBand.saved
    local capped = not profile.free and saved.autokick_low_rank_enabled and saved.max_cr_enabled
    local wb = AB_wb:new()
    wb:set_groups()
    for i, count in ipairs(profile.counts) do
        local id = pool[i]
        local role = AB_const.CAREERLINE_MAP[id]
        local level = capped and AutoBand.get_effective_saved_rank_requirement_for_role(role) or 40
        for _ = 1, count do
            local index = wb.player_count + 1
            local group = wb.group[math.ceil(index / AB_const.GROUP_SIZE)]
            group[#group + 1] = {
                name = "Example " .. index, careerLine = id, level = level, role = role,
                zoneNum = tonumber(player.zoneNum) or 0, isGroupLeader = index == 1,
            }
            wb.player_count = index
        end
    end
    wb:recalc_counters()
    local settings = {
        max_tanks = 8, max_healers = 8, max_dps = 8, max_mdps = 4, max_rdps = 4,
        autokick_enabled = not profile.free, dps_weighting_enabled = profile.split == true,
        autokick_low_rank_enabled = capped, max_cr_enabled = capped, max_cr = capped and saved.max_cr or nil,
        backfill_enabled = profile.backfill == true, lead_color_name = AutoBand.saved.lead_color_name,
        guild_priority_mode = profile.guild and "promote" or "off",
        friend_priority_mode = profile.friend and "promote" or "off",
    }
    local sample = { settings = settings, open = not profile.closed, faction = faction }
    if profile.careers then
        sample.layout = { {} }
        for i, role in ipairs(profile.careers) do
            sample.layout[1][i] = { role = role, careerLine = wanted[role] }
        end
    end
    return wb, sample
end

-- A preview never calls cmd_search_roles: that command can form a WB or kick
-- members. Use the same message builder once per refresh, not per keystroke.
function R.preview_fields(index)
    local wb, sample
    local profile = R.samples[index]
    if profile then
        wb, sample = sample_roster(profile)
        if not wb then return nil, true, "Waiting for realm" end
    elseif AutoBand.is_warband_enabled() and AutoBand.actions_enabled() and AutoBand.is_in_active_warband() then
        local ok, roster = pcall(read_roster)
        if ok then wb = roster end
    end
    local example = not wb or wb.player_count == 0
    if example then
        local player = GameData.Player or {}
        local leader = {
            name = player.name, isGroupLeader = true, level = player.level,
            careerLine = player.career and player.career.line, zoneNum = tonumber(player.zoneNum) or 0,
            role = player.name and player.career and player.career.line and AutoBand.GetLeaderEffectiveRoleCategory() or AutoBand.role,
        }
        wb = AB_wb:new({ group = { { leader }, {}, {}, {} }, player_count = 1, MAX_GROUPS = 4 })
    end
    local ad = AutoBand.build_search_roles_messages({}, {
        channels_resolved = true, want_t4 = true, wb_obj = wb, preserve_prefix_override = true,
        preview_fields = true, example = example or sample ~= nil, sample = sample,
    })
    if sample then
        return ad, true, profile.title .. " (" .. wb.player_count .. "/24)"
    end
    return ad, example
end
