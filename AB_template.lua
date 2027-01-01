-- AB_template.lua

AB_template = {}

-- Filter in the same order as the placement rules. Only ties reach the
-- next criterion. Keep the per-stage counts for verbose organizer output.
local function keep_lowest(candidates, field, stage, role, gid)
    local minimum = candidates[1][field]
    local before, kept = #candidates, 0
    for i = 1, before do
        local candidate = candidates[i]
        local score = candidate[field]
        if score < minimum then minimum, kept = score, 0 end
        if score == minimum then
            kept = kept + 1
            candidates[kept] = candidate
        end
    end
    for i = before, kept + 1, -1 do candidates[i] = nil end
    if AutoBand.live_org_verbose and kept < before then
        AB_util.print(string.format("Diversity (%s) pruned %d->%d for %s in G%d", stage, before, kept, tostring(role), gid))
    end
end

-- Count each placed player once per slot, not once for every candidate.
local function placement_counts(role, group, groups)
    local global, same, other = {}, {}, {}
    for _, row in ipairs(groups or {}) do
        for _, p in ipairs(row) do
            if p.role == role then
                local id = p.career or 0
                global[id] = (global[id] or 0) + 1
            end
        end
    end
    for _, p in ipairs(group or {}) do
        if p.role == role then
            local id = p.career or 0
            same[id] = (same[id] or 0) + 1
        else
            local id = p.career or p.careerLine or 0
            other[id] = (other[id] or 0) + 1
        end
    end
    return global, same, other
end

local function prefer_candidate(a, b, first_group)
    if a.is_leader ~= b.is_leader then return a.is_leader == first_group end
    if a.level_range_score ~= b.level_range_score then return a.level_range_score > b.level_range_score end
    if a.in_original_group ~= b.in_original_group then return a.in_original_group end
    if a.level_raw ~= b.level_raw then return a.level_raw > b.level_raw end
    return a.bin_index_original > b.bin_index_original
end

function AB_template.pick_player_for_slot(bin, target_gid, group, groups, required_career, in_place)
    if not bin or #bin == 0 then
        if AutoBand.debugon then AB_util.debug("pick_player_for_slot: Bin is empty for G" .. target_gid) end
        return nil
    end
    local role = bin[1].role
    local global, same, other
    local leader = AutoBand.organizer_leader_name and tostring(AutoBand.organizer_leader_name)
    local candidates = {}
    for i = #bin, 1, -1 do
        local p = bin[i]
        if (not required_career or p.career == required_career) and (not in_place or p.original_gid == target_gid) then
            -- Missing careers and empty in-place searches need no diversity scoring.
            if not global then global, same, other = placement_counts(role, group, groups) end
            local name = p.name and tostring(p.name)
            local id = p.career or 0
            candidates[#candidates + 1] = {
                bin_index_original = i,
                global_diversity_score = global[id] or 0,
                intra_diversity_score = same[id] or 0,
                healer_base_cross_role_score = AB_util.is_healer_base_career(id) and other[id] or 0,
                in_original_group = p.original_gid == target_gid,
                is_leader = leader ~= nil and name == leader,
                level_raw = p.level or 0,
                level_range_score = AB_util.get_level_range_score(p.level or 0)
            }
        end
    end
    if #candidates == 0 then
        if AutoBand.debugon then AB_util.debug("pick_player_for_slot: No candidates found for G" .. target_gid .. ", Role: " .. role) end
        return nil
    end
    keep_lowest(candidates, "intra_diversity_score", "intra", role, target_gid)
    keep_lowest(candidates, "global_diversity_score", "global", role, target_gid)
    keep_lowest(candidates, "healer_base_cross_role_score", "healer-base", role, target_gid)
    local best = candidates[1]
    for i = 2, #candidates do
        if prefer_candidate(candidates[i], best, target_gid == 1) then best = candidates[i] end
    end
    local picked_player = table.remove(bin, best.bin_index_original)

    if (AutoBand.debugon or AutoBand.live_org_verbose) and picked_player then
        local name_str = picked_player.name and tostring(picked_player.name) or "UnknownName"
        local role_str = picked_player.role or "UnknownRole"
        local career_str = picked_player.career and (AutoBand.GetCareerName and AutoBand.GetCareerName(picked_player.career) or picked_player.career) or "UnkCareer"
        local lvl_str = picked_player.level or "??"
        local orig_g_str = picked_player.original_gid or "?"
        local sticky_tag_log = best.in_original_group and " [STICKY]" or ""
        local dist_tag = nil
        if AB_org and AB_org.is_distance_sort_active and AB_org._distance_phase then
            if AB_org._distance_phase == 'far' then dist_tag = '[dist:far] '
            elseif AB_org._distance_phase == 'close' then dist_tag = '[dist:close] ' end
        end
        AB_util.print(string.format("%sPicked for G%d: %s (Role:%s, Career:%s, Lvl:%s, OrigG:%s) DivG:%d DivL:%d%s",
            dist_tag or '', target_gid, name_str, role_str, career_str, lvl_str, orig_g_str,
            best.global_diversity_score, best.intra_diversity_score, sticky_tag_log))
    end

    return picked_player
end

function AB_template.from_wb(wb_obj, valid_groups)
  if (valid_groups == nil) then
    valid_groups = {}
    for i = 1, wb_obj.MAX_GROUPS do
      valid_groups[i] = true
    end
  end
  local newwb = {}
  for i = 1, wb_obj.MAX_GROUPS do newwb[i] = {} end
  wb_obj:foreach_player(
    function(gid, player)
      if (valid_groups[gid] ~= nil) then
        table.insert(newwb[gid], {["role"] = player.role})
      end
    end
  )
  return newwb
end

-- Spread fills the lightest group first. Aggregate stacks a role into
-- fuller groups, but starts a role in the emptiest group when all counts are zero.
local function prefer(a, b, highest)
    if highest then return a > b end
    return a < b
end

local function choose_group(role, limit, order, groups, counts, aggregate)
    local best, best_count, best_size = -1
    for i = 1, math.min(limit, #order) do
        local gid = order[i].id
        if not groups[gid] then groups[gid] = {} end
        local size = #groups[gid]
        if size < AB_const.GROUP_SIZE then
            local count = counts[role][gid]
            local better = best == -1
            if not better and count ~= best_count then
                better = prefer(count, best_count, aggregate)
            elseif not better and size ~= best_size then
                better = prefer(size, best_size, aggregate and count > 0)
            elseif not better then
                better = prefer(gid, best, aggregate)
            end
            if better then best, best_count, best_size = gid, count, size end
        end
    end
    if best == -1 and AutoBand.debugon then
        local mode = aggregate and "max" or "min"
        AB_util.debug("find_" .. mode .. "_groupid_strict: Could not find suitable group for role " ..
            role .. " within the " .. limit .. " target groups that have space.")
    end
    return best
end

function AB_template.find_min_groupid_strict(role, limit, order, groups, counts)
    return choose_group(role, limit, order, groups, counts, false)
end

function AB_template.find_max_groupid_strict(role, limit, order, groups, counts)
    return choose_group(role, limit, order, groups, counts, true)
end

-- Scan all 24 positions, including cells after an empty slot. The reservation
-- records belong to this plan only, never to the saved template or live roster.
local function fill_template(layout, max_groups, bins, groups, roles_taken, role_counts)
    if type(layout) ~= "table" then return false, false end
    local reserved, flexible, any_dps = {}, {}, {}
    for gid = 1, max_groups do
        local group = layout[gid]
        if type(group) == "table" then
            for pid = 1, AB_const.GROUP_SIZE do
                local slot = group[pid]
                if type(slot) == "table" then
                    local career = AB_const.CAREERLINE_MAP[slot.careerLine] and slot.careerLine
                    local role = career and AB_careers.reservation_role(career, slot.role, AutoBand.saved) or slot.role
                    if role == AB_const.DPS then
                        any_dps[#any_dps + 1] = { gid = gid }
                    elseif AB_const.ROLE_CATEGORIES[role] then
                        local requests = career and reserved or flexible
                        requests[#requests + 1] = { gid = gid, role_id = AB_const.ROLE_CATEGORIES[role], career = career }
                    end
                end
            end
        end
    end

    local career_move = false
    local roles = AB_const.ROLE_CATEGORIES
    local function fill(request, career, in_place)
        local gid = request.gid
        if request.filled or #groups[gid] >= AB_const.GROUP_SIZE then return end
        local first, second = request.role_id, nil
        if not first then
            -- Flexible DPS uses the larger remaining pool first.
            first, second = roles.mdps, roles.rdps
            if bins[second] and (not bins[first] or #bins[second] > #bins[first]) then
                first, second = second, first
            end
        elseif career and AB_careers.is_weighted_caster(career) then
            -- A per-player DPS override can put the same career in the other bin.
            second = first == roles.mdps and roles.rdps or roles.mdps
        end
        local player = AB_template.pick_player_for_slot(bins[first], gid, groups[gid], groups, career, in_place)
        if not player and second then
            player = AB_template.pick_player_for_slot(bins[second], gid, groups[gid], groups, career, in_place)
        end
        if not player then return end
        if career then
            player.career_reserved = true
            if player.original_gid ~= gid then career_move = true end
        end
        request.filled = true
        table.insert(groups[gid], player)
        if roles_taken then table.insert(roles_taken[player.role], gid) end
        local counts = role_counts[roles[player.role]]
        counts[gid] = counts[gid] + 1
    end

    -- Keep existing matches first. If two groups request the only Shaman,
    -- a later group that already has the Shaman should not lose them.
    for _, request in ipairs(reserved) do fill(request, request.career, true) end
    for _, request in ipairs(reserved) do fill(request, request.career) end
    for _, request in ipairs(flexible) do fill(request) end
    -- Use same-role stand-ins for missing careers after filling flexible role slots.
    for _, request in ipairs(reserved) do fill(request) end
    -- Keep DPS in place across all groups before moving anyone into a flexible slot.
    for _, request in ipairs(any_dps) do fill(request, nil, true) end
    for _, request in ipairs(any_dps) do fill(request) end
    return #reserved + #flexible + #any_dps > 0, career_move
end

local function by_fullness(groups, limit)
    local order = {}
    for gid = 1, limit do
        order[gid] = {id = gid}
    end
    table.sort(order, function(a, b)
        local left, right = #groups[a.id], #groups[b.id]
        if left ~= right then return left < right end
        return a.id < b.id
    end)
    return order
end

-- Keep the optional role ledger for callers that request it. The organizer
-- uses the final player assignments after all balancing and swap passes.
function AB_template.match(wb, groups, roles, bins, layout, max_groups)
    max_groups = max_groups or AB_const.MAX_WB_GROUPS
    local counts = {}
    for _, role in pairs(AB_const.ROLE_CATEGORIES) do
        counts[role] = {}
        for gid = 1, max_groups do counts[role][gid] = 0 end
    end
    for gid = 1, max_groups do groups[gid] = groups[gid] or {} end
    local explicit, career_move = fill_template(layout, max_groups, bins, groups, roles, counts)

    -- Fill the least occupied primary groups first. Partial groups get
    -- leftovers only after the main distribution.
    local total = wb.player_count
    local full = math.floor(total / AB_const.GROUP_SIZE)
    local primary = total > 0 and math.max(1, full) or 0
    local order = by_fullness(groups, max_groups)
    local targets, spaces = 0, 0
    for i = 1, math.min(primary, max_groups) do
        local free = AB_const.GROUP_SIZE - #groups[order[i].id]
        if free > 0 then
            targets = targets + 1
            spaces = spaces + free
        end
    end
    local limit = math.min(AB_util.size_wb(bins), spaces)
    if limit > 0 then
        local distribute = AutoBand.saved.org_algo_mode == AB_const.MODE_SPREAD
            and AB_template.from_bins_spread or AB_template.from_bins_aggregate
        distribute(wb, groups, roles, bins, counts, targets, order, limit)
    end
    local last = math.min(math.ceil(total / AB_const.GROUP_SIZE), max_groups)
    if last > 0 and AB_util.size_wb(bins) > 0 then
        local first = full + 1
        if first > last or #groups[first] >= AB_const.GROUP_SIZE then
            first = by_fullness(groups, max_groups)[1].id
        end
        if #groups[first] < AB_const.GROUP_SIZE then
            AB_template.left_over(wb, groups, roles, bins, first, last)
        end
        -- A leader redirected to G1 can leave space before the last group.
        -- Revisit skipped slots within this pass's distance limit.
        if AB_util.size_wb(bins) > 0 then
            AB_template.left_over(wb, groups, roles, bins, 1, max_groups)
        end
    end
    AB_util.debug("AB_template.match: Final wb_dist total players: " .. AB_util.size_wb(groups))
    if AutoBand.debugon then AB_util.print_wb(groups) end
    return explicit, career_move
end
-- A per-group cap is useful only when the total divides evenly.
local function spread_limits(bins, counts, n)
    local roles = AB_const.ROLE_CATEGORIES
    local tank, heal = roles[AB_const.TANK], roles[AB_const.HEALER]
    local melee, ranged = roles[AB_const.MDPS], roles[AB_const.RDPS]
    local function total(id)
        local sum = bins[id] and #bins[id] or 0
        for _, value in ipairs(counts[id]) do sum = sum + value end
        return sum
    end
    local function cap(value)
        if n > 0 and value > 0 and value % n == 0 then return value / n end
    end
    local tank_cap = cap(total(tank))
    local heal_cap = cap(total(heal))
    local dps_cap = cap(total(melee) + total(ranged))
    if AutoBand.live_org_verbose then
        AB_util.print("Spread Caps (ngrp=" .. n .. "): tank=" .. tostring(tank_cap) ..
            ", heal=" .. tostring(heal_cap) .. ", dps=" .. tostring(dps_cap))
    end

    -- Return free slots after reserving the other roles, and whether the
    -- current role is still below its own cap (used by the leader preference).
    return function(role, gid, group)
        local slots = AB_const.GROUP_SIZE - #group
        local tanks, healers = counts[tank][gid], counts[heal][gid]
        local dps = counts[melee][gid] + counts[ranged][gid]
        if role ~= tank and tank_cap then slots = slots - math.max(0, tank_cap - tanks) end
        if role ~= heal and heal_cap then slots = slots - math.max(0, heal_cap - healers) end
        if role ~= melee and role ~= ranged and dps_cap then slots = slots - math.max(0, dps_cap - dps) end
        if role == tank then return slots, not tank_cap or tanks < tank_cap end
        if role == heal then return slots, not heal_cap or healers < heal_cap end
        return slots, not dps_cap or dps < dps_cap
    end
end

local function spread_target(role, n, order, groups, counts, space)
    local gid = AB_template.find_min_groupid_strict(role, n, order, groups, counts)
    if gid == -1 then return gid end
    local slots, under_cap = space(role, gid, groups[gid])
    -- The selected group already has the fewest tanks among groups with room.
    -- If it is at the tank cap, no second search can find a lower count.
    if AutoBand.live_org_verbose and role == AB_const.ROLE_CATEGORIES[AB_const.TANK] and not under_cap then
        AB_util.print("Tank cap: no under-cap group found; keeping G" .. gid .. " (count=" .. counts[role][gid] .. ")")
    end
    if slots > 0 then return gid end

    -- Keep the initial fullness order on exact ties. Opening a group outside
    -- the primary set here could strand a single player.
    local alt, lowest, smallest
    for i = 1, math.min(n, #order) do
        local id = order[i].id
        local group = groups[id]
        if group and space(role, id, group) > 0 then
            local count = counts[role][id]
            if not alt or count < lowest or (count == lowest and #group < smallest) then
                alt, lowest, smallest = id, count, #group
            end
        end
    end
    if AutoBand.live_org_verbose then
        AB_util.print(alt and ("Reserve caps: redirect role " .. role .. " from G" .. gid .. " to G" .. alt)
            or ("Reserve caps: no safe group found; using G" .. gid))
    end
    return alt or gid
end

local function distribute(groups, roles_taken, bins, counts, n, order, limit, spread)
    if not limit or limit <= 0 then return end
    local space = spread and spread_limits(bins, counts, n)
    local focus = AB_const.ROLE_CATEGORIES[AutoBand.saved.org_algo_role]
    local leader = AutoBand.organizer_leader_name
    local placed = 0
    -- A round visits healer, tank, mDPS and rDPS once each.
    while placed < limit do
        local before = placed
        for role = 1, 4 do
            if placed >= limit then break end
            local bin = bins[role]
            if bin and #bin > 0 then
                local gid
                if spread then
                    gid = spread_target(role, n, order, groups, counts, space)
                elseif role == focus then
                    gid = AB_template.find_min_groupid_strict(role, n, order, groups, counts)
                else
                    gid = AB_template.find_max_groupid_strict(role, n, order, groups, counts)
                end
                if gid == -1 then return end
                local player = AB_template.pick_player_for_slot(bin, gid, groups[gid], groups)
                if player then
                    if spread and leader and gid ~= 1 and groups[1] and tostring(player.name) == tostring(leader) then
                        local slots, under_cap = space(role, 1, groups[1])
                        if slots > 0 and under_cap then gid = 1 end
                    end
                    table.insert(groups[gid], player)
                    if roles_taken then table.insert(roles_taken[player.role], gid) end
                    counts[role][gid] = counts[role][gid] + 1
                    placed = placed + 1
                end
            end
        end
        if placed == before then break end
    end
    if AutoBand.debugon then
        local mode = spread and "spread" or "aggregate"
        AB_util.debug("from_bins_" .. mode .. ": Finished. Players placed in this phase: " .. placed .. " (target: " .. limit .. ")")
    end
end

function AB_template.from_bins_spread(_wb, groups, roles, bins, counts, n, order, limit)
    distribute(groups, roles, bins, counts, n, order, limit, true)
end

function AB_template.from_bins_aggregate(_wb, groups, roles, bins, counts, n, order, limit)
    distribute(groups, roles, bins, counts, n, order, limit, false)
end

function AB_template.left_over(_wb, groups, roles, bins, first, last)
    if not first or first < 1 or not last or last < 1 then return end
    -- A sparse layout may select an empty group beyond the nominal count.
    -- Fill that group, but do not advance past it.
    last = math.max(first, last)
    local gid = first
    local leader = AutoBand.organizer_leader_name
    for role = 1, 4 do
        local bin = bins[role]
        while bin and #bin > 0 do
            -- Every successful pick consumes a player. A full group can only
            -- advance the cursor, never reopen a previous distance bucket.
            while gid <= last and groups[gid] and #groups[gid] >= AB_const.GROUP_SIZE do gid = gid + 1 end
            if gid > last then return end
            groups[gid] = groups[gid] or {}
            local player = AB_template.pick_player_for_slot(bin, gid, groups[gid], groups)
            if not player then break end
            local target = gid
            if leader and tostring(player.name) == tostring(leader) and groups[1] and #groups[1] < AB_const.GROUP_SIZE then
                target = 1
            end
            table.insert(groups[target], player)
            if roles then table.insert(roles[player.role], target) end
            if AutoBand.debugon then
                local phase = AB_org and AB_org.is_distance_sort_active and AB_org._distance_phase
                local tag = phase and ("[dist:" .. phase .. "] ") or ""
                AB_util.print(tag .. "Leftover placed: " .. tostring(player.name) .. " (Role: " .. player.role .. ") in G" .. target)
            end
        end
    end
end
