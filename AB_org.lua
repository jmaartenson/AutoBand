-- AB_org.lua

AB_org = {}
AB_org.is_distance_sort_active = false
local shuffle_role_bin_by_career

-- Build a target layout before touching the move queue. Explicit templates
-- keep their role shape. Distance mode fills close groups first and reserves
-- far-only groups. All modes can improve career diversity within those rules.

-- edge colors
AB_org.EC_CLEAR = 0
AB_org.EC_VISITED = 1
AB_org.EC_DEADEND = -1
AB_org.EC_CYCLE = 2

-- Helper function for logging cycle paths
local function cycle_debug_str(path_table)
    local temp_path_str = {}
    if path_table then
        for _, p_edge in ipairs(path_table) do
            if p_edge and p_edge.name and p_edge.fromgid and p_edge.togid then
                table.insert(temp_path_str, string.format("%s(G%d->G%d)", tostring(p_edge.name), p_edge.fromgid, p_edge.togid))
            else
                table.insert(temp_path_str, "[Invalid Edge In Path]")
            end
        end
    end
    return temp_path_str
end

local function report_no_moves(detail)
    if AutoBand.debugon or AutoBand.live_org_verbose then
        AB_util.print(detail)
    else
        AB_util.print("No moves needed.")
    end
end

local function prepare_bins(wb)
    local bins, leader = {}
    for _, id in pairs(AB_const.ROLE_CATEGORIES) do bins[id] = {} end
    wb:foreach_player(function(gid, player)
        if not leader and player.isGroupLeader and player.name then leader = tostring(player.name) end
        local id = AB_const.ROLE_CATEGORIES[player.role]
        if id then
            local entry = {
                name = player.name, role = player.role, career = player.careerLine or 0,
                level = player.level, original_gid = gid
            }
            if AB_org.is_distance_sort_active then entry.distance_to_leader = player.distance_to_leader end
            table.insert(bins[id], entry)
        elseif AutoBand.debugon then
            AB_util.print("[Debug AB_org] Player " .. tostring(player.name) .. " in G" .. gid ..
                " has invalid/missing role: " .. tostring(player.role))
        end
    end)
    AutoBand.organizer_leader_name = leader
    -- The picker takes the highest index on a complete tie.
    for i_role_cat = 1, #AB_const.LABEL_ROLE_CATEGORIES_REV do
        if bins[i_role_cat] and #bins[i_role_cat] > 0 then
            if (AutoBand.debugon or AutoBand.live_org_verbose) then
                AB_util.print("Bin " .. i_role_cat .. " (" .. (AB_const.LABEL_ROLE_CATEGORIES_REV[i_role_cat] or "Unknown") .. ") count before shuffle: " .. #bins[i_role_cat])
            end
            local shuffled_bin = shuffle_role_bin_by_career(bins[i_role_cat])
            local temp_reversed_list = {}
            for i_rev = #shuffled_bin, 1, -1 do
                table.insert(temp_reversed_list, shuffled_bin[i_rev])
            end
            bins[i_role_cat] = temp_reversed_list

            if (AutoBand.debugon or AutoBand.live_org_verbose) then
                local roleNameForDebug = (AB_const.LABEL_ROLE_CATEGORIES_REV[i_role_cat] or "UnknownRole")
                AB_util.print("Bin for role key " .. tostring(i_role_cat) .. " (" .. roleNameForDebug .. ") after shuffle and REVERSE (" .. #bins[i_role_cat] .. " players):")
                if #bins[i_role_cat] > 0 then
                    for _, p_entry_bin in ipairs(bins[i_role_cat]) do
                        local dist_str_bin = ""
                        if p_entry_bin.distance_to_leader ~= nil then dist_str_bin = "-D:"..math.floor(p_entry_bin.distance_to_leader) end
                        local careerName = (AutoBand.GetCareerName and p_entry_bin.career and AutoBand.GetCareerName(p_entry_bin.career)) or tostring(p_entry_bin.career or "?")
                        AB_util.print("  - Name:" .. tostring(p_entry_bin.name or "N/A") ..
                                      " Lvl:" .. tostring(p_entry_bin.level or "?") ..
                                      " Career:" .. careerName ..
                                      " OrigG:" .. tostring(p_entry_bin.original_gid or "?") .. dist_str_bin)
                    end
                else
                    AB_util.print("  (Bin is empty for role " .. roleNameForDebug .. ")")
                end
            end
        end
    end
    return bins, leader
end

local function match_by_distance(wb_obj, wb_dist, bins, template_to_apply, current_max_groups)
    local bins_close, bins_far, reserved_far_groups = {}, {}, {}
    local close_count, far_count = 0, 0
    local threshold = AutoBand.saved.range_sort_distance_threshold or AB_const.DEFAULT_RANGE_SORT_DISTANCE_THRESHOLD
    for rid, bin in ipairs(bins) do
        bins_close[rid], bins_far[rid] = {}, {}
        for _, p in ipairs(bin) do
            if p.distance_to_leader and p.distance_to_leader <= threshold then
                table.insert(bins_close[rid], p)
                close_count = close_count + 1
            else
                table.insert(bins_far[rid], p)
                far_count = far_count + 1
            end
        end
    end
    local groups_for_close = math.max(1, math.ceil(close_count / AB_const.GROUP_SIZE))
    groups_for_close = math.min(groups_for_close, current_max_groups)

    if (AutoBand.debugon or AutoBand.live_org_verbose) then
        AB_util.print(string.format("[distance] close=%d, far=%d, threshold=%d", close_count, far_count, threshold))
        local start_gid_dbg = groups_for_close + 1
        if start_gid_dbg <= current_max_groups then
            AB_util.print(string.format("[distance] plan: close → G1..G%d; far → G%d..G%d", groups_for_close, start_gid_dbg, current_max_groups))
        else
            AB_util.print(string.format("[distance] plan: close → G1..G%d; far → <none>", groups_for_close))
        end
    end

    if close_count > 0 then
        AB_org._distance_phase = 'close'
        AB_template.match(wb_obj, wb_dist, nil, bins_close, template_to_apply, groups_for_close)
    end

    if far_count > 0 then
        local start_gid = groups_for_close + 1
        AB_org._distance_phase = 'far'
        if start_gid <= current_max_groups then
            AB_template.left_over(wb_obj, wb_dist, nil, bins_far, start_gid, current_max_groups)
        end
        -- When all groups hold nearby players, the last still has the
        -- remaining slots. Fill overflow from the highest group down.
        for gid = groups_for_close, 1, -1 do
            if AB_util.size_wb(bins_far) == 0 then break end
            if #wb_dist[gid] < AB_const.GROUP_SIZE then
                AB_template.left_over(wb_obj, wb_dist, nil, bins_far, gid, gid)
            end
        end
    end

    for gid, group in ipairs(wb_dist) do
        if #group > 0 then
            local far = true
            for _, p in ipairs(group) do
                if p.distance_to_leader and p.distance_to_leader <= threshold then
                    far = false
                    break
                end
            end
            if far then reserved_far_groups[gid] = true end
        end
    end
    if (AutoBand.debugon or AutoBand.live_org_verbose) then
        local reserved_list = {}
        for gid = 1, current_max_groups do if reserved_far_groups[gid] then reserved_list[#reserved_list + 1] = gid end end
        if #reserved_list > 0 then
            AB_util.print("[distance] reserved FAR-ONLY groups: G" .. table.concat(reserved_list, ", G"))
        else
            AB_util.print("[distance] no far-only groups reserved")
        end
    end
    AB_org._distance_phase = nil
    return reserved_far_groups
end

local function count_role_in_groups_obj(groups_obj, gid, role_name)
    local c = 0
    local g = groups_obj and groups_obj[gid] or nil
    if g then
        for i = 1, #g do
            local p = g[i]
            if p and p.role == role_name then c = c + 1 end
        end
    end
    return c
end
local function get_role_dup_score_for_group(g_players, role_name)
    if not g_players then return 0 end
    local counts = {}
    local dups = 0
    for i = 1, #g_players do
        local p = g_players[i]
        if p and p.role == role_name then
            local c = p.career or p.careerLine
            counts[c] = (counts[c] or 0) + 1
        end
    end
    for _, cnt in pairs(counts) do if cnt and cnt > 1 then dups = dups + (cnt - 1) end end
    return dups
end

local function get_healer_base_dup_score_for_group(g_players)
    if not g_players then return 0 end
    local counts = {}
    local dups = 0
    for i = 1, #g_players do
        local p = g_players[i]
        local c = p and (p.career or p.careerLine) or nil
        if c and AB_util.is_healer_base_career(c) then
            counts[c] = (counts[c] or 0) + 1
        end
    end
    for _, cnt in pairs(counts) do if cnt and cnt > 1 then dups = dups + (cnt - 1) end end
    return dups
end


local function balance_layout(wb_dist, current_max_groups, reserved_far_groups, leader_name, automatic)
    local function cap_role(role)
        if role == AB_const.MDPS or role == AB_const.RDPS then return "dps" end
        return role
    end

    local function same_career(group, player)
        local count = 0
        for _, other in ipairs(group) do
            if other.role == player.role and other.career == player.career then count = count + 1 end
        end
        return count
    end

    -- Choose a mover for a role or a return partner whose role has room.
    -- Prefer someone already moving and avoid adding career duplicates.
    local function pick_move_candidate(from, to, role, counts, caps)
        local best, best_stays, best_dest, best_src
        for i, player in ipairs(wb_dist[from]) do
            local bucket = cap_role(player.role)
            local eligible = player.role == role or bucket == role
            if caps then eligible = bucket ~= role and counts[bucket] < caps[bucket] end
            if eligible and not (from == 1 and leader_name and tostring(player.name) == leader_name) then
                local stays = player.original_gid == from
                local dest = same_career(wb_dist[to], player)
                local src = same_career(wb_dist[from], player)
                if not best or (best_stays and not stays) or
                   (stays == best_stays and (dest < best_dest or (dest == best_dest and src > best_src))) then
                    best, best_stays, best_dest, best_src = i, stays, dest, src
                end
            end
        end
        return best
    end

    -- Each move removes an excess without creating another one. A full
    -- destination must send back a role the source can actually accept.
    local function balance_groups(used, size)
        if size < 2 then return end
        local roles = { AB_const.TANK, AB_const.HEALER, "dps" }
        local caps, counts = {}, {}
        for _, role in ipairs(roles) do caps[role] = 0 end
        for gid = 1, current_max_groups do
            if used[gid] then
                local row = {}
                for _, role in ipairs(roles) do row[role] = 0 end
                for _, player in ipairs(wb_dist[gid]) do
                    local role = cap_role(player.role)
                    row[role] = row[role] + 1
                    caps[role] = caps[role] + 1
                end
                counts[gid] = row
            end
        end
        for _, role in ipairs(roles) do caps[role] = math.ceil(caps[role] / size) end

        local function transfer(from, role)
            local src = wb_dist[from]
            -- Prefer earlier groups so a legal swap can keep them full.
            local target, partner
            for to = 1, current_max_groups do
                if used[to] and counts[to][role] < caps[role] then
                    if #wb_dist[to] < AB_const.GROUP_SIZE then
                        target, partner = to, nil
                        break
                    end
                    partner = pick_move_candidate(to, from, role, counts[from], caps)
                    if partner then
                        target = to
                        break
                    end
                end
            end
            if not target then return false end
            local i = pick_move_candidate(from, target, role)
            if not i then return false end
            local dst = wb_dist[target]
            if AutoBand.debugon or AutoBand.live_org_verbose then
                AB_util.print(string.format("Cap balance: %s (%s) G%d -> G%d%s", tostring(src[i].name),
                    role, from, target, partner and (" swap with " .. tostring(dst[partner].name)) or ""))
            end
            if partner then
                local other = cap_role(dst[partner].role)
                counts[target][other] = counts[target][other] - 1
                counts[from][other] = counts[from][other] + 1
                src[i], dst[partner] = dst[partner], src[i]
            else
                table.insert(dst, table.remove(src, i))
            end
            counts[from][role] = counts[from][role] - 1
            counts[target][role] = counts[target][role] + 1
            return true
        end
        -- A later role can open a slot for an earlier one. Every successful
        -- transfer strictly reduces the number of excess players.
        local changed
        repeat
            changed = false
            for _, role in ipairs(roles) do
                for gid = 1, current_max_groups do
                    if used[gid] and counts[gid][role] > caps[role] and transfer(gid, role) then
                        changed = true
                    end
                end
            end
        until not changed
    end

    local function balance_buckets()
        local near, far = {}, {}
        local near_count, far_count = 0, 0
        for gid = 1, current_max_groups do
            if #wb_dist[gid] > 0 then
                if reserved_far_groups[gid] then
                    far[gid], far_count = true, far_count + 1
                else
                    near[gid], near_count = true, near_count + 1
                end
            end
        end
        balance_groups(near, near_count)
        balance_groups(far, far_count)
        return near, near_count, far, far_count
    end

    -- Only collapse a group if every member fits. Keep reserved distant groups separate.
    for gid = current_max_groups, 2, -1 do
        local group = wb_dist[gid]
        if #group > 0 and not reserved_far_groups[gid] then
            local free = 0
            for earlier = 1, gid - 1 do
                free = free + AB_const.GROUP_SIZE - #wb_dist[earlier]
            end
            if free >= #group then
                while #group > 0 do
                    local player = group[1]
                    local best, fewest
                    for earlier = 1, gid - 1 do
                        local dst = wb_dist[earlier]
                        if #dst < AB_const.GROUP_SIZE then
                            local duplicates = same_career(dst, player)
                            if not best or duplicates < fewest or (duplicates == fewest and #dst < #best) then
                                best, fewest = dst, duplicates
                            end
                        end
                    end
                    if not best then break end
                    table.insert(best, table.remove(group, 1))
                end
            end
        end
    end
    local near, near_count, far, far_count = balance_buckets()
    -- Place the leader before picking career swaps so a later swap cannot undo it.
    if automatic and leader_name then
        for gid = 2, current_max_groups do
            for i, player in ipairs(wb_dist[gid]) do
                if tostring(player.name) == leader_name then
                    local j = pick_move_candidate(1, gid, player.role)
                    if not j and cap_role(player.role) == "dps" then
                        j = pick_move_candidate(1, gid, "dps")
                    end
                    if j then
                        wb_dist[gid][i], wb_dist[1][j] = wb_dist[1][j], player
                    elseif #wb_dist[1] < AB_const.GROUP_SIZE and #wb_dist[gid] > 1 then
                        -- Group 1 lacks this role, so taking an open slot cannot exceed its cap.
                        table.insert(wb_dist[1], table.remove(wb_dist[gid], i))
                    end
                    break
                end
            end
        end
    end
    return near, near_count, far, far_count, pick_move_candidate
end

local function improve_diversity(wb_dist, wb_obj, reserved_far_groups, leader_name, automatic)
    local function build_role_index(g_players, role_name)
        local by_career = {}
        for idx = 1, #g_players do
            local p = g_players[idx]
            if p and p.role == role_name then
                local c = p.career or p.careerLine
                if not by_career[c] then by_career[c] = {} end
                table.insert(by_career[c], idx)
            end
        end
        return by_career
    end

    local function career_swap_index(gid, indices)
        local fallback
        for _, index in ipairs(indices) do
            local player = wb_dist[gid][index]
            local keep_leader = automatic and gid == 1 and leader_name and tostring(player.name) == leader_name
            if not player.career_reserved and not keep_leader then
                if player.original_gid ~= gid then return index end
                fallback = fallback or index
            end
        end
        return fallback
    end

    local max_groups = wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS
    local roles = {AB_const.HEALER, AB_const.TANK, AB_const.MDPS, AB_const.RDPS}

    local function scores(a, b, role)
        return get_role_dup_score_for_group(a, role) + get_role_dup_score_for_group(b, role),
            get_healer_base_dup_score_for_group(a) + get_healer_base_dup_score_for_group(b)
    end

    local function consider_group(gid, index, other_gid, best)
        if gid == other_gid or reserved_far_groups[gid] ~= reserved_far_groups[other_gid] then return end
        local group, other = wb_dist[gid], wb_dist[other_gid]
        if not other or #other == 0 then return end
        local player = group[index]
        local candidates = build_role_index(other, player.role)
        if candidates[player.career or player.careerLine] then return end

        local before, healer_before = scores(group, other, player.role)
        for _, indices in pairs(candidates) do
            local partner = career_swap_index(other_gid, indices)
            if partner then
                -- Score the proposed swap in the plan, then restore both slots.
                group[index], other[partner] = other[partner], player
                local after, healer_after = scores(group, other, player.role)
                group[index], other[partner] = player, group[index]
                local gain, healer_gain = before - after, healer_before - healer_after
                if gain > best.gain or (gain == best.gain and healer_gain > best.healer_gain) then
                    best.gid, best.index = other_gid, partner
                    best.gain, best.healer_gain = gain, healer_gain
                end
            end
        end
    end

    local function career_name(player)
        local id = player.career or player.careerLine
        return AutoBand.GetCareerName and AutoBand.GetCareerName(id) or tostring(id)
    end

    local function swap_duplicate(gid, indices)
        local index = career_swap_index(gid, indices)
        if not index then return false end
        local best = { gain = 0, healer_gain = 0 }
        for other_gid = 1, max_groups do
            consider_group(gid, index, other_gid, best)
        end
        if not best.gid then return false end

        local a, b = wb_dist[gid][index], wb_dist[best.gid][best.index]
        wb_dist[gid][index], wb_dist[best.gid][best.index] = b, a
        if AutoBand.debugon or AutoBand.live_org_verbose then
            local reason = "to reduce duplicates."
            if best.gain == 0 then
                reason = "to spread healer-base careers."
            elseif best.healer_gain > 0 then
                reason = "to reduce duplicates and spread healer-base careers."
            end
            AB_util.print(string.format("Post-diversity plan: Swapped %s (%s,G%d) with %s (%s,G%d) for role %s %s",
                tostring(a.name), career_name(a), gid, tostring(b.name), career_name(b), best.gid, a.role, reason))
        end
        return true
    end

    local function try_reduce_duplicates_once()
        for gid = 1, max_groups do
            local group = wb_dist[gid]
            if group and #group > 1 then
                for _, role in ipairs(roles) do
                    for _, indices in pairs(build_role_index(group, role)) do
                        if #indices > 1 and swap_duplicate(gid, indices) then return true end
                    end
                end
            end
        end
        return false
    end

    local passes = 0
    local max_passes = 10
    local changed
    repeat
        passes = passes + 1
        changed = try_reduce_duplicates_once()
    until not changed or passes >= max_passes
    if (AutoBand.debugon or AutoBand.live_org_verbose) then
        AB_util.print("Post-diversity planning pass complete after " .. tostring(passes) .. " iteration(s).")
    end
end

local function pair_tanks(wb_dist, current_max_groups, near, near_count, far, far_count, pick_move_candidate)
    local function count_role_in_group(gid, role)
        return count_role_in_groups_obj(wb_dist, gid, role)
    end
    local function bias_tank_groups_toward_mdps_in(used_map2, used_count2)
        if not used_map2 or not used_count2 or used_count2 <= 1 then return end

        local total_tanks, total_mdps, total_rdps = 0, 0, 0
        for gid = 1, current_max_groups do
            if used_map2[gid] then
                total_tanks = total_tanks + count_role_in_group(gid, AB_const.TANK)
                total_mdps = total_mdps + count_role_in_group(gid, AB_const.MDPS)
                total_rdps = total_rdps + count_role_in_group(gid, AB_const.RDPS)
            end
        end

        -- Only bias when at least one used group must go without a tank.
        if total_tanks <= 0 or total_tanks >= used_count2 or total_mdps <= 0 or total_rdps <= 0 then
            return
        end

        local changed = true
        local guard = 0
        while changed and guard < 24 do
            changed = false
            guard = guard + 1

            local best_swap = nil
            local best_dup_delta = nil
            local best_dest_tanks = -1

            for dest_gid = 1, current_max_groups do
                if used_map2[dest_gid] then
                    local dest_tanks = count_role_in_group(dest_gid, AB_const.TANK)
                    local dest_mdps = count_role_in_group(dest_gid, AB_const.MDPS)
                    local dest_rdps = count_role_in_group(dest_gid, AB_const.RDPS)

                    if dest_tanks > 0 and dest_mdps == 0 and dest_rdps > 0 then
                        for source_gid = 1, current_max_groups do
                            if source_gid ~= dest_gid and used_map2[source_gid] then
                                local source_tanks = count_role_in_group(source_gid, AB_const.TANK)
                                local source_mdps = count_role_in_group(source_gid, AB_const.MDPS)
                                if source_tanks == 0 and source_mdps > 0 then
                                    local idx_mdps = pick_move_candidate(source_gid, dest_gid, AB_const.MDPS)
                                    local idx_rdps = pick_move_candidate(dest_gid, source_gid, AB_const.RDPS)
                                    if idx_mdps and idx_rdps then
                                        local src = wb_dist[source_gid]
                                        local dst = wb_dist[dest_gid]
                                        local p_mdps = src[idx_mdps]
                                        local p_rdps = dst[idx_rdps]

                                        local pre_dup = get_role_dup_score_for_group(src, AB_const.MDPS)
                                            + get_role_dup_score_for_group(dst, AB_const.MDPS)
                                            + get_role_dup_score_for_group(src, AB_const.RDPS)
                                            + get_role_dup_score_for_group(dst, AB_const.RDPS)

                                        src[idx_mdps], dst[idx_rdps] = p_rdps, p_mdps

                                        local post_dup = get_role_dup_score_for_group(src, AB_const.MDPS)
                                            + get_role_dup_score_for_group(dst, AB_const.MDPS)
                                            + get_role_dup_score_for_group(src, AB_const.RDPS)
                                            + get_role_dup_score_for_group(dst, AB_const.RDPS)

                                        src[idx_mdps], dst[idx_rdps] = p_mdps, p_rdps

                                        local dup_delta = pre_dup - post_dup
                                        if not best_swap
                                            or dup_delta > best_dup_delta
                                            or (dup_delta == best_dup_delta and dest_tanks > best_dest_tanks)
                                            or (dup_delta == best_dup_delta and dest_tanks == best_dest_tanks and dest_gid < best_swap.dest_gid)
                                            or (dup_delta == best_dup_delta and dest_tanks == best_dest_tanks and dest_gid == best_swap.dest_gid and source_gid < best_swap.source_gid) then
                                            best_swap = {
                                                source_gid = source_gid,
                                                dest_gid = dest_gid,
                                                idx_mdps = idx_mdps,
                                                idx_rdps = idx_rdps,
                                                p_mdps = p_mdps,
                                                p_rdps = p_rdps
                                            }
                                            best_dup_delta = dup_delta
                                            best_dest_tanks = dest_tanks
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if best_swap then
                local src = wb_dist[best_swap.source_gid]
                local dst = wb_dist[best_swap.dest_gid]
                src[best_swap.idx_mdps], dst[best_swap.idx_rdps] = best_swap.p_rdps, best_swap.p_mdps
                changed = true
                if (AutoBand.debugon or AutoBand.live_org_verbose) then
                    AB_util.print(string.format(
                        "Tank shortage bias: swapped %s (mdps) G%d -> G%d with %s (rdps) G%d -> G%d",
                        tostring(best_swap.p_mdps and best_swap.p_mdps.name or '?'),
                        best_swap.source_gid,
                        best_swap.dest_gid,
                        tostring(best_swap.p_rdps and best_swap.p_rdps.name or '?'),
                        best_swap.dest_gid,
                        best_swap.source_gid))
                end
            end
        end
    end

    bias_tank_groups_toward_mdps_in(near, near_count)
    bias_tank_groups_toward_mdps_in(far, far_count)
end

local function guild_members()
    local lookup_fn = AutoBand.get_guild_membership_set_ref or AutoBand.get_guild_membership_set
    if lookup_fn then
        local lookup = lookup_fn()
        if lookup and next(lookup) then return lookup end
    end
    if not AutoBand.GetCurrentGuildInfo or not GetGuildMemberData then return nil end
    if not AutoBand.GetCurrentGuildInfo() then return nil end
    local ok, data = pcall(GetGuildMemberData)
    if not ok or not data then return nil end
    local lookup = {}
    for _, entry in pairs(data) do
        if entry and entry.name then
            local name_str = tostring(entry.name)
            local stripped = name_str:match("([^^]+)") or name_str
            lookup[string.lower(stripped)] = true
        end
    end
    if AB_util.size_table(lookup) == 0 then return nil end
    return lookup
end

-- Prefer a non-sticky partner. Allow the swap only if neither group gains
-- a duplicate and the guild member is in at least the partner's level band.
local function guild_partner(source, index, dest, dest_gid, leader, is_guildie)
    local p, fallback = source[index]
    local score = AB_util.get_level_range_score(p.level or 0)
    local before_src = get_role_dup_score_for_group(source, p.role)
    local before_dest = get_role_dup_score_for_group(dest, p.role)
    for j, q in ipairs(dest) do
        if q.role == p.role and not is_guildie(q.name) and tostring(q.name) ~= leader
            and score >= AB_util.get_level_range_score(q.level or 0) then
            dest[j], source[index] = p, q
            local valid = get_role_dup_score_for_group(dest, p.role) <= before_dest
                and get_role_dup_score_for_group(source, p.role) <= before_src
            dest[j], source[index] = q, p
            if valid then
                if q.original_gid ~= dest_gid then return j end
                fallback = j
            end
        end
    end
    return fallback
end

local function group_guildmates(groups, far, leader)
    if not AutoBand.saved or AutoBand.saved.guild_grouping_enabled ~= true then return end
    local guild_lookup = guild_members()
    if not guild_lookup then return end
    local function is_guildie(name)
        if not name then return false end
        if type(AutoBand.normalize_wb_player_name) == "function" then
            local key = AutoBand.normalize_wb_player_name(name)
            if key then
                return guild_lookup[key] == true
            end
        end
        local name_str = tostring(name)
        local stripped = name_str:match("([^^]+)") or name_str
        return guild_lookup[string.lower(stripped)] == true
    end

    -- Most guild members, then smallest group, then first group in roster order.
    local preferred, best = nil, 0
    for gid, group in ipairs(groups) do
        local count = 0
        for _, p in ipairs(group) do if is_guildie(p.name) then count = count + 1 end end
        if count > best or (count == best and preferred and #group < #groups[preferred]) then
            preferred, best = gid, count
        end
    end
    if not preferred then return end
    local dest = groups[preferred]
    local function swap_one()
        for gid, src in ipairs(groups) do
            if gid ~= preferred and far[gid] == far[preferred] then
                for i, p in ipairs(src) do
                    if is_guildie(p.name) and tostring(p.name) ~= leader then
                        local j = guild_partner(src, i, dest, preferred, leader, is_guildie)
                        if j then
                            src[i], dest[j] = dest[j], p
                            if AutoBand.debugon or AutoBand.live_org_verbose then
                                AB_util.print(string.format("Guild grouping: swapped %s (G%d) with %s (G%d) into G%d",
                                    tostring(p.name), gid, tostring(src[i].name), preferred, preferred))
                            end
                            return true
                        end
                    end
                end
            end
        end
    end
    -- Every successful swap adds one guild member to the destination.
    local swaps = 0
    while swaps < #dest and swap_one() do swaps = swaps + 1 end
    if swaps > 0 and (AutoBand.debugon or AutoBand.live_org_verbose) then
        AB_util.print(string.format("Guild grouping: completed with %d swap(s) toward G%d", swaps, preferred))
    end
end

local function needs_moves(wb_obj, wb_dist, current_max_groups, leader_name, automatic, career_move)
    if AB_org.is_distance_sort_active then return true end
    local function count_groups(groups)
        local count, players = 0, 0
        for gid = 1, current_max_groups do
            local group = groups[gid]
            if group and #group > 0 then
                count = count + 1
                players = players + #group
            end
        end
        return count, players
    end
    local function get_tank_mdps_pairing_score(groups_obj)
        local score = 0
        local max_groups = wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS
        for gid = 1, max_groups do
            local tanks = count_role_in_groups_obj(groups_obj, gid, AB_const.TANK)
            local mdps = count_role_in_groups_obj(groups_obj, gid, AB_const.MDPS)
            if tanks > 0 and mdps > 0 then
                score = score + 1
            end
        end
        return score
    end
    local live_groups, live_players = count_groups(wb_obj.group)
    local planned_groups, planned_players = count_groups(wb_dist)
    local consolidating = automatic and planned_players == live_players and planned_groups < live_groups
    local function summarize(groups)
        local counts = {}
        local leader_gid
        local tanks, healers, dps = 0, 0, 0
        for gid = 1, current_max_groups do
            local t, h, m, r = 0, 0, 0, 0
            for _, player in ipairs(groups[gid] or {}) do
                if leader_name and tostring(player.name) == leader_name then leader_gid = gid end
                if player.role == AB_const.TANK then t = t + 1
                elseif player.role == AB_const.HEALER then h = h + 1
                elseif player.role == AB_const.MDPS then m = m + 1
                elseif player.role == AB_const.RDPS then r = r + 1 end
            end
            counts[gid] = { t = t, h = h, m = m, r = r }
            tanks, healers, dps = tanks + t, healers + h, dps + m + r
        end
        return counts, leader_gid, tanks, healers, dps
    end

    local function satisfies_soft_caps(counts, used, tanks, healers, dps)
        if used == 0 then return true end
        local tank_cap = math.ceil(tanks / used)
        local healer_cap = math.ceil(healers / used)
        local dps_cap = math.ceil(dps / used)
        for _, c in ipairs(counts) do
            if c.t > tank_cap or c.h > healer_cap or c.m + c.r > dps_cap then return false end
        end
        return true
    end

    local function healer_base_dup_total(groups)
        local total = 0
        for gid = 1, current_max_groups do
            total = total + get_healer_base_dup_score_for_group(groups[gid])
        end
        return total
    end

    local live, live_leader, tanks, healers, dps = summarize(wb_obj.group)
    local plan, planned_leader = summarize(wb_dist)
    local same = true
    for gid = 1, current_max_groups do
        local a, b = live[gid], plan[gid]
        if a.t ~= b.t or a.h ~= b.h or a.m ~= b.m or a.r ~= b.r then
            same = false
            break
        end
    end

    -- A balanced roster may still be spread across too many groups.
    -- Require a complete plan that meets the caps for the smaller group count.
    local balanced = automatic and satisfies_soft_caps(live, live_groups, tanks, healers, dps)
    local can_consolidate = consolidating and satisfies_soft_caps(plan, planned_groups, tanks, healers, dps)
    if balanced and planned_groups < live_groups and not can_consolidate then
        return report_no_moves("No-op: no complete, balanced plan for fewer groups.")
    end
    -- Equal role counts can hide a required same-role career swap.
    if not career_move and (same or (balanced and not can_consolidate)) then
        -- Automatic reruns can move the leader into G1 or cover a tank
        -- shortage. Explicit templates retain their own placement rules.
        -- In an explicit layout the leader may already be filling a career
        -- slot. A different pick among equivalent players is not a reason
        -- to shuffle them again once the requested groups are satisfied.
        local move_leader = automatic and live_leader and live_leader ~= 1 and planned_leader == 1
        local live_pairing = get_tank_mdps_pairing_score(wb_obj.group)
        local plan_pairing = get_tank_mdps_pairing_score(wb_dist)
        local improve_pairing = (not automatic or tanks < live_groups) and plan_pairing > live_pairing
        local live_dups = healer_base_dup_total(wb_obj.group)
        local plan_dups = healer_base_dup_total(wb_dist)
        if not move_leader and not improve_pairing and plan_dups >= live_dups then
            if same then
                return report_no_moves("No-op: live per-group role counts already match planned counts. Skipping organize.")
            end
            return report_no_moves("No-op: live layout already satisfies soft caps. Skipping organize.")
        end
        if (AutoBand.debugon or AutoBand.live_org_verbose) and not move_leader then
            if improve_pairing then
                AB_util.print(string.format("No-op override: tank/mdps pairing improves %d->%d. Continuing organize.",
                    live_pairing, plan_pairing))
            else
                AB_util.print(string.format("No-op override: healer-base spread improves %d->%d duplicate score. Continuing organize.",
                    live_dups, plan_dups))
            end
        end
    end
    return true
end

-- Index the plan by player. Walk the live roster in group order
-- so the cycle search sees exactly the same order within each source group.
local function build_move_graph(wb, groups)
    local graph, targets = {}, {}
    local trace = AutoBand.debugon or AutoBand.live_org_verbose
    local incoming, outgoing
    if trace then incoming, outgoing = {}, {} end
    for gid, group in ipairs(groups) do
        graph[gid] = {}
        if trace then outgoing[gid] = {} end
        for _, p in ipairs(group) do
            if p.name then
                local key = tostring(p.name)
                targets[key] = targets[key] or gid
                if trace and p.original_gid ~= gid then
                    incoming[p.role] = incoming[p.role] or {}
                    table.insert(incoming[p.role], gid)
                end
            end
        end
    end
    local count = 0
    wb:foreach_player(function(gid, p)
        local target = p.name and targets[tostring(p.name)]
        if target and target ~= gid then
            table.insert(graph[gid], {name = p.name, fromgid = gid, togid = target, to = graph[target], color = AB_org.EC_CLEAR})
            count = count + 1
            if trace then table.insert(outgoing[gid], p) end
        elseif not target and AutoBand.debugon then
            AB_util.print("No planned group for " .. tostring(p.name) .. " in G" .. gid)
        end
    end)
    if count == 0 then return nil end
    if trace then AB_org.verify_org(incoming, outgoing) end
    return graph
end

local function execute_moves(grp_out, current_max_groups)
    local move_list = {}
    local swap_list = {} -- Each path is a list of move edges.
    for i = 1, current_max_groups do
        repeat
            local path_from_search = {}
            local ret_search = AB_org.search(path_from_search, move_list, grp_out[i])
            if (ret_search >= 2) then -- ret_search == 2 (cycle detected) or ret_search == 3 (cycle closed and identified in path_from_search)
                if AutoBand.debugon then
                    AB_util.debug(string.format("AutoBand.auto_organize: Cycle returned from search (ret=%d) starting exploration from G%d. Path: { %s }. Adding to swap_list.",
                                    ret_search, i, table.concat(cycle_debug_str(path_from_search), " -> ")))
                end
                table.insert(swap_list, path_from_search)
            end
        until (ret_search == 0)
    end

    if (AutoBand.debugon or AutoBand.live_org_verbose) then
        AB_util.print("move list (" .. #move_list .. "):")
        for _, mv_edge in ipairs(move_list) do
            AB_util.print(string.format("  Move: %s from G%d to G%d", tostring(mv_edge.name), mv_edge.fromgid, mv_edge.togid))
        end
        AB_util.print("swap list (raw paths) (" .. #swap_list .. "):")
        for j_debug_raw, cycle_path_raw in ipairs(swap_list) do
            AB_util.print(string.format("  Raw Cycle %d: { %s }", j_debug_raw, table.concat(cycle_debug_str(cycle_path_raw), " -> ")))
        end
    end

    -- Maintain simulated sizes even in live mode. A move can free a slot
    -- for a later pass before the server has reported the first move.
    local groups = AutoBand.get_wb().group
    for _, path in ipairs(swap_list) do
        -- A cycle of N players needs N-1 consecutive pair swaps.
        if AutoBand.debugon or AutoBand.live_org_verbose then
            AB_util.print(string.format("Resolving Cycle Path (%d edges): { %s }", #path, table.concat(cycle_debug_str(path), " -> ")))
        end
        for i = 1, #path - 1 do
            local a, b = path[i], path[i + 1]
            if a and b and a.name and b.name then
                AB_org.swap_players(groups, a, b)
            elseif AutoBand.debugon then
                AB_util.debug("Malformed swap in cycle step " .. i)
            end
        end
    end

    local moves_processed_in_iteration
    local iterations = 0
    local MAX_MOVE_ITERATIONS = AB_const.LOOP_MAX
    repeat
        moves_processed_in_iteration = 0
        iterations = iterations + 1
        local i_move = #move_list
        while (i_move > 0) do
            local v_move_edge = move_list[i_move]
            if v_move_edge and groups[v_move_edge.togid] and #groups[v_move_edge.togid] < AB_const.GROUP_SIZE then
                AB_org.move_player(groups, v_move_edge)
                table.remove(move_list, i_move)
                moves_processed_in_iteration = moves_processed_in_iteration + 1
            end
            i_move = i_move - 1
        end
    until moves_processed_in_iteration == 0 or iterations > MAX_MOVE_ITERATIONS

    if iterations > MAX_MOVE_ITERATIONS and AutoBand.debugon then
        AB_util.print("[Warning] Move processing loop reached max iterations. " .. #move_list .. " moves remaining.")
    end

end

local verification_roles = {AB_const.TANK, AB_const.HEALER, AB_const.MDPS, AB_const.RDPS}

local function report_plan(wb_obj, wb_dist, skip_buff_notice)
    if (AutoBand.debugon) then
        -- Compare role counts in the simulated groups against the planned players.
        if (AB_org.verify_result(AutoBand.get_wb(), wb_dist)) then
            AB_util.print("The warband is perfectly organized (according to wb_dist).")
        else
            AB_util.print("The warband organization might not match expected wb_dist.")
        end
        -- Compact one-line post summary
        local post_line = AB_util.roles_summary_line(AutoBand.get_wb())
        if post_line and post_line ~= "" then AB_util.print("Roles (post): " .. post_line) end

        -- Residual diversity report: check same-career duplicates within each role
        -- and suggest if likely avoidable. This report is intentionally role-local;
        -- healer-base cross-role spread is handled during planning, not here.
        local function group_role_career_counts(g_players)
            local by_role = {}
            if not g_players then return by_role end
            for i = 1, #g_players do
                local p = g_players[i]
                if p and p.role and (p.career or p.careerLine) then
                    local role = p.role
                    local c = p.career or p.careerLine
                    if not by_role[role] then by_role[role] = {} end
                    by_role[role][c] = (by_role[role][c] or 0) + 1
                end
            end
            return by_role
        end

        local function career_name(cid)
            if AutoBand and AutoBand.GetCareerName and cid then return AutoBand.GetCareerName(cid) end
            return tostring(cid)
        end

        local max_groups_dbg = wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS
        local duplicates_found = false
        local all_counts = {}
        for gid = 1, max_groups_dbg do all_counts[gid] = group_role_career_counts(wb_dist[gid]) end
        for gid_dbg = 1, max_groups_dbg do
            local g = wb_dist[gid_dbg]
            if g and #g > 0 then
                local counts = all_counts[gid_dbg]
                for _, role_name in ipairs(verification_roles) do
                    local m = counts[role_name]
                    if m then
                        for cid, cnt in pairs(m) do
                            if cnt and cnt > 1 then
                                -- Heuristic: avoidable if another group has the same role but zero of this career
                                local avoidable = false
                                for gid2 = 1, max_groups_dbg do
                                    local other = all_counts[gid2][role_name]
                                    if other and not other[cid] then
                                        avoidable = true
                                        break
                                    end
                                end
                                duplicates_found = true
                                AB_util.print(string.format("Diversity: G%d has %d× %s in role %s%s",
                                    gid_dbg, cnt, career_name(cid), tostring(role_name), (avoidable and " [avoidably duplicated?]" or "")))
                            end
                        end
                    end
                end
            end
        end
        if not duplicates_found then
            AB_util.print("Diversity: No same-career duplicates per role detected.")
        end
    else
        if AutoBand.saved.notify_buffs_enabled and not skip_buff_notice then
            AutoBand.enqueue_command("/wb " .. AutoBand.GetFormattedPrefixRaw(true) .. "Auto organize done! Please check your guards, buffs and such!",
                nil, nil, "organize", AB_org.is_distance_sort_active and "distance" or nil)
        end
        AB_util.print("Auto organize done!")
    end
end

function AB_org.auto_organize(template_to_apply, skip_buff_notice)
    local wb_obj = AutoBand.get_wb()

    if (wb_obj == nil or type(wb_obj.group) ~= "table") then
        AB_util.print("[error] AB_org.auto_organize: Invalid warband data from get_wb().")
        return
    end

    local current_max_groups = wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS
    local bins_role, leader_name = prepare_bins(wb_obj)
    local wb_dist = {}
    for gid = 1, current_max_groups do wb_dist[gid] = {} end
    local strict, career_move, far_groups = false, false, {}
    if AB_org.is_distance_sort_active then
        far_groups = match_by_distance(wb_obj, wb_dist, bins_role, template_to_apply, current_max_groups)
    else
        strict, career_move = AB_template.match(wb_obj, wb_dist, nil, bins_role, template_to_apply)
    end
    local automatic = not strict and not AB_org.is_distance_sort_active
    local near, near_count, far, far_count, pick_move_candidate
    if not strict then
        near, near_count, far, far_count, pick_move_candidate = balance_layout(wb_dist, current_max_groups, far_groups, leader_name, automatic)
    end
    improve_diversity(wb_dist, wb_obj, far_groups, leader_name, automatic)
    if not strict then
        pair_tanks(wb_dist, current_max_groups, near, near_count, far, far_count, pick_move_candidate)
        group_guildmates(wb_dist, far_groups, leader_name)
    elseif AutoBand.debugon or AutoBand.live_org_verbose then
        AB_util.print("Template strict mode: preserving template role shape (post-balance passes skipped).")
    end

    if not needs_moves(wb_obj, wb_dist, current_max_groups, leader_name, automatic, career_move) then return end
    local graph = build_move_graph(wb_obj, wb_dist)
    if not graph then
        return report_no_moves("No-op: current layout matches planned distribution. Skipping moves/swaps.")
    end
    execute_moves(graph, current_max_groups)
    report_plan(wb_obj, wb_dist, skip_buff_notice)
end

shuffle_role_bin_by_career = function(role_bin)
  if not role_bin or #role_bin < 2 then
    return role_bin
  end
  local careers = {}
  local careerOrder = {}
  local maxLen = 0
  for _, entry in ipairs(role_bin) do
    if entry and entry.career then
      local c = entry.career
      if not careers[c] then
        careers[c] = {}
        table.insert(careerOrder, c)
      end
      table.insert(careers[c], entry)
      if #careers[c] > maxLen then
        maxLen = #careers[c]
      end
    end
  end
  if maxLen == 0 or #careerOrder == 0 then return role_bin end
  table.sort(careerOrder)
  for _, c_val in ipairs(careerOrder) do
    if careers[c_val] and #careers[c_val] > 0 then
      table.sort(careers[c_val], function(a, b)
        if AB_org.is_distance_sort_active then
            local dist_a_raw = a.distance_to_leader
            local dist_b_raw = b.distance_to_leader
            local threshold = AutoBand.saved.range_sort_distance_threshold

            local a_is_close = (dist_a_raw ~= nil and dist_a_raw <= threshold)
            local b_is_close = (dist_b_raw ~= nil and dist_b_raw <= threshold)

            if a_is_close ~= b_is_close then
                return a_is_close
            end

            if dist_a_raw ~= nil and dist_b_raw ~= nil then
                if dist_a_raw ~= dist_b_raw then
                    return dist_a_raw < dist_b_raw
                end
            elseif dist_a_raw ~= nil then
                return true
            elseif dist_b_raw ~= nil then
                return false
            end
        end

        local score_a = AB_util.get_level_range_score(a.level or 0)
        local score_b = AB_util.get_level_range_score(b.level or 0)

        if score_a ~= score_b then
            return score_a > score_b
        end

        if a.level ~= b.level then
            return a.level > b.level
        end

        if a.name and b.name then
            local name_a_str = tostring(a.name)
            local name_b_str = tostring(b.name)
            if name_a_str ~= name_b_str then
                return name_a_str < name_b_str
            end
        elseif a.name then
            return true
        elseif b.name then
            return false
        end

        return false
      end)
    end
  end
  local shuffled = {}
  for i = 1, maxLen do
    for _, c_val in ipairs(careerOrder) do
      if careers[c_val] and careers[c_val][i] then
        table.insert(shuffled, careers[c_val][i])
      end
    end
  end
  return shuffled
end

--------------------------------------------------------------------
-- verify the organization (debug)
--------------------------------------------------------------------
function AB_org.verify_org(incoming, outgoing)
    for _, role in ipairs(AB_const.LABEL_ROLE_CATEGORIES_REV) do
        local dest = incoming[role]
        if dest and #dest > 0 then
            AB_util.debug("  Role '" .. role .. "' moving into groups: " .. table.concat(dest, ","))
        end
    end
    AB_util.foreach_player(outgoing, function(gid, p)
        AB_util.debug("  Player " .. tostring(p.name) .. " (Role: " .. (p.role or "N/A") .. ") leaving G" .. gid)
    end)
end

-- Debug verification compares the actual group sizes and the four concrete
-- player roles. Flexible DPS exists only in the template.
function AB_org.verify_result(wb, plan)
    AB_util.print("Verifying organization result...")
    local mismatches = 0
    local function count_roles(group, gid)
        local counts = {}
        for _, player in ipairs(group) do
            if player and player.role then
                counts[player.role] = (counts[player.role] or 0) + 1
            elseif gid and AutoBand.debugon then
                AB_util.print("[Debug verify_result] G" .. gid .. ": Invalid/incomplete player object in expected layout: " .. tostring(player))
            end
        end
        return counts
    end
    for gid = 1, wb.MAX_GROUPS do
        local wanted, live = plan[gid] or {}, wb.group[gid] or {}
        local expected, actual = count_roles(wanted, gid), count_roles(live)
        for _, role in ipairs(verification_roles) do
            local a, b = expected[role] or 0, actual[role] or 0
            if a ~= b or (AutoBand.debugon and a > 0) then
                AB_util.print(string.format("  Group %d: Role '%s' - Expected %d, Actual %d [%s]",
                    gid, role, a, b, a == b and "OK" or "MISMATCH"))
                if a ~= b then mismatches = mismatches + 1 end
            end
        end
        if #wanted ~= #live or AutoBand.debugon then
            AB_util.print(string.format("  Group %d: Size - Expected %d, Actual %d [%s]",
                gid, #wanted, #live, #wanted == #live and "OK" or "SIZE MISMATCH"))
            if #wanted ~= #live then mismatches = mismatches + 1 end
        end
    end
    if mismatches == 0 then
        AB_util.print("Verification: Organization matches expected distribution.")
    else
        AB_util.print("Verification: " .. mismatches .. " mismatch(es) found.")
    end
    return mismatches == 0
end

-- Resolve positions in the working copy before each swap. A player can
-- move more than once in the same cycle.
local function locate(groups, name)
    if not groups then return end
    for gid, group in ipairs(groups) do
        for index, player in ipairs(group) do
            if player.name == name then return gid, index end
        end
    end
end

function AB_org.swap_players(groups, first, second)
    if not (first and first.name and second and second.name) then
        if AutoBand.debugon then AB_util.print("AB_org.swap_players: Invalid edge data received.") end
        return
    end
    local left, right = first.name, second.name
    local g1, i1 = locate(groups, left)
    local g2, i2 = locate(groups, right)
    if g1 and g2 then
        groups[g1][i1], groups[g2][i2] = groups[g2][i2], groups[g1][i1]
        if AutoBand.debugon then
            AB_util.print(string.format("Debug Swap (Sim): %s G%d[%d] with %s G%d[%d]",
                tostring(left), g1, i1, tostring(right), g2, i2))
        end
    elseif AutoBand.debugon then
        AB_util.print("Debug Swap Failed (Sim): missing player in " .. tostring(left) .. " / " .. tostring(right))
    end
    if AutoBand.simulate_only then return end
    if AutoBand.live_org_verbose and not AutoBand.debugon then
        AB_util.print(string.format("LiveOrg: Enqueue Swap - %s with %s", tostring(left), tostring(right)))
    end
    local swap = {left=left, right=right, from=g1 or first.fromgid, to=g2 or second.fromgid}
    AutoBand.enqueue_command(L"/warbandswap " .. towstring(left) .. L" " .. towstring(right),
        nil, nil, "organize", AB_org.is_distance_sort_active and "distance" or nil, swap)
    AutoBand.organizer_leader_name = nil
end

function AB_org.move_player(groups, edge)
    if not edge or not edge.name or not edge.fromgid or not edge.togid then
        if AutoBand.debugon then AB_util.debug("AB_org.move_player: Invalid edge data for move.") end
        return
    end
    local source, index = locate(groups, edge.name)
    if source and groups[edge.togid] then
        table.insert(groups[edge.togid], table.remove(groups[source], index))
        if AutoBand.debugon then
            AB_util.print(string.format("Debug Move (Sim): %s from G%d[%d] -> G%d",
                tostring(edge.name), source, index, edge.togid))
        end
    elseif AutoBand.debugon then
        AB_util.print("Debug Move Failed (Sim): missing player or group for " .. tostring(edge.name))
    end
    if AutoBand.simulate_only then return end
    if AutoBand.live_org_verbose and not AutoBand.debugon then
        AB_util.print(string.format("LiveOrg: Enqueue Move - %s from G%d to G%d",
            tostring(edge.name), edge.fromgid, edge.togid))
    end
    AutoBand.enqueue_command(L"/warbandmove " .. towstring(edge.name) .. L" " .. towstring(edge.togid),
        3, nil, "organize", AB_org.is_distance_sort_active and "distance" or nil,
        {left=edge.name, to=edge.togid})
end

-- Depth-first search returns 0 for direct moves, 2 while collecting a
-- cycle and 3 once the path is complete. Edges leading into the cycle
-- remain clear so a subsequent search can process them.
function AB_org.search(cycle, moves, edges)
    if not edges then return 0 end
    for _, edge in pairs(edges) do
        if edge.color == AB_org.EC_VISITED then
            edge.color = AB_org.EC_CYCLE
            if AutoBand.debugon then AB_util.debug("Cycle starts at " .. tostring(edge.name)) end
            return 2
        end
    end
    for _, edge in pairs(edges) do
        if edge.color == AB_org.EC_CLEAR then
            edge.color = AB_org.EC_VISITED
            local result = AB_org.search(cycle, moves, edge.to)
            if result == 2 then
                table.insert(cycle, 1, edge)
                if edge.color == AB_org.EC_CYCLE then return 3 end
                edge.color = AB_org.EC_CYCLE
                return 2
            elseif result == 3 then
                edge.color = AB_org.EC_CLEAR
                return 3
            end
            edge.color = AB_org.EC_DEADEND
            moves[#moves + 1] = edge
            if AutoBand.debugon then AB_util.debug("Direct move for " .. tostring(edge.name)) end
        end
    end
    return 0
end

