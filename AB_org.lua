-- AB_org.lua

AB_org = {}
AB_org.is_distance_sort_active = false
local shuffle_role_bin_by_career

-- Organizer phases overview (planning on wb_dist, then planning moves/swaps):
-- 1) Build role bins, shuffle, and run AB_template.match (Spread/Aggregate) with caps
--    and reservation rules (Spread redirects limited to primary target groups).
-- 2) Compact partial groups, then balance roles across occupied groups:
--    - Tanks, Healers, and combined DPS balanced to ceil(total/used_groups).
--    - Use moves if destination has space; otherwise swap with a non-target role.
--    - Compaction step moves players out of trailing partial groups into earlier groups
--      when overall capacity allows, avoiding orphan singletons.
--    - Skipped in strict template mode.
-- 3) Post-diversity swap pass reduces same-career duplicates within each role
--    and, as a secondary tiebreak, can spread healer-base careers across roles
--    when doing so does not worsen role-local diversity.
-- 4) Under real tank shortage, prefer tank+mdps pairing by swapping mdps
--    into tanked groups and rdps back out without changing broad role totals.
-- 5) Final guild-grouping swap pass toward the most guild-heavy compatible group
--    (skipped in strict template mode).
-- 6) Build move/swap plan (cycles resolved) and enqueue.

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

function AB_org.auto_organize(template_to_apply, skip_buff_notice)
    local wb_obj = AutoBand.get_wb()

    if (wb_obj == nil or type(wb_obj.group) ~= "table") then
        AB_util.print("[error] AB_org.auto_organize: Invalid warband data from get_wb().")
        return
    end

    local bins_role = {}
    local roles_not_taken = {} -- This will be populated by AB_template.match
    for cat_key, cat_id in pairs(AB_const.ROLE_CATEGORIES) do
        bins_role[cat_id] = {}
        roles_not_taken[cat_key] = {}
    end

    local wb_dist = {}
    local players_not_placed = {}
    local grp_out = {} -- Graph of planned moves: grp_out[from_gid] = {edge1, edge2, ...}

    local current_max_groups = wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS
    for i = 1, current_max_groups do
        wb_dist[i] = {}
        grp_out[i] = {}
        players_not_placed[i] = {}
    end

    -- Determine current warband leader name if available (prefers isGroupLeader flag)
    local leader_name = nil
    wb_obj:foreach_player(function(_gid, player)
        if not leader_name and player and player.isGroupLeader and player.name then
            leader_name = tostring(player.name)
        end
    end)
    -- Expose to template picker for leader bias (reset at function end)
    AutoBand.organizer_leader_name = leader_name

    local strict_template_mode, career_move = false, false

    wb_obj:foreach_player(
        function(gid, player, pid)
            if player.role and AB_const.ROLE_CATEGORIES[player.role] then
                local player_entry_for_bin = {
                    ["name"] = player.name,
                    ["role"] = player.role,
                    -- Keep a known role in the shuffle even if the client omits the career.
                    ["career"] = player.careerLine or 0,
                    ["level"] = player.level,
                    ["original_gid"] = gid
                }
                if AB_org.is_distance_sort_active and player.distance_to_leader ~= nil then
                    player_entry_for_bin["distance_to_leader"] = player.distance_to_leader
                end
                table.insert(bins_role[AB_const.ROLE_CATEGORIES[player.role]], player_entry_for_bin)
            else
                if AutoBand.debugon then
                    AB_util.print("[Debug AB_org] Player " .. tostring(player.name) .. " in G" .. gid .. " has invalid/missing role: " .. tostring(player.role))
                end
            end
            if not players_not_placed[gid] then players_not_placed[gid] = {} end
            players_not_placed[gid][pid] = player -- Store the actual player object
        end
    )

    -- Shuffle bins_role (already does shuffle_role_bin_by_career and reverse)
    for i_role_cat = 1, #AB_const.LABEL_ROLE_CATEGORIES_REV do
        if bins_role[i_role_cat] and #bins_role[i_role_cat] > 0 then
            if (AutoBand.debugon or AutoBand.live_org_verbose) then
                AB_util.print("Bin " .. i_role_cat .. " (" .. (AB_const.LABEL_ROLE_CATEGORIES_REV[i_role_cat] or "Unknown") .. ") count before shuffle: " .. #bins_role[i_role_cat])
            end
            local shuffled_bin = shuffle_role_bin_by_career(bins_role[i_role_cat]) -- Uses AB_org.is_distance_sort_active
            local temp_reversed_list = {}
            for i_rev = #shuffled_bin, 1, -1 do
                table.insert(temp_reversed_list, shuffled_bin[i_rev])
            end
            bins_role[i_role_cat] = temp_reversed_list

            if (AutoBand.debugon or AutoBand.live_org_verbose) then
                local roleNameForDebug = (AB_const.LABEL_ROLE_CATEGORIES_REV[i_role_cat] or "UnknownRole")
                AB_util.print("Bin for role key " .. tostring(i_role_cat) .. " (" .. roleNameForDebug .. ") after shuffle and REVERSE (" .. #bins_role[i_role_cat] .. " players):")
                if #bins_role[i_role_cat] > 0 then
                    for _, p_entry_bin in ipairs(bins_role[i_role_cat]) do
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

    -- Build final warband layout. When distance sort is active, split players
    -- into close and distant groups and organize in two phases. Also, when
    -- possible, reserve separate group(s) for distant players and keep them
    -- from being compacted back into the close groups in later passes.
    local reserved_far_groups = {}
    if AB_org.is_distance_sort_active then
        local bins_close = {}
        local bins_far = {}
        local close_count = 0
        local far_count = 0
        for rid = 1, #AB_const.LABEL_ROLE_CATEGORIES_REV do
            bins_close[rid] = {}
            bins_far[rid] = {}
            local src_bin = bins_role[rid]
            if src_bin then
                for _, p in ipairs(src_bin) do
                    local dist = p.distance_to_leader
                    local eff = 99999
                    if dist ~= nil then
                        eff = dist
                        if dist <= AutoBand.saved.range_sort_distance_threshold then
                            eff = 0
                        end
                    end
                    if eff == 0 then
                        table.insert(bins_close[rid], p)
                        close_count = close_count + 1
                    else
                        table.insert(bins_far[rid], p)
                        far_count = far_count + 1
                    end
                end
            end
        end

        local groups_for_close = math.max(1, math.ceil(close_count / AB_const.GROUP_SIZE))
        groups_for_close = math.min(groups_for_close, current_max_groups)

        if (AutoBand.debugon or AutoBand.live_org_verbose) then
            local thr = AutoBand.saved.range_sort_distance_threshold or AB_const.DEFAULT_RANGE_SORT_DISTANCE_THRESHOLD
            AB_util.print(string.format("[distance] close=%d, far=%d, threshold=%d", close_count, far_count, thr))
            local start_gid_dbg = groups_for_close + 1
            if start_gid_dbg <= current_max_groups then
                AB_util.print(string.format("[distance] plan: close → G1..G%d; far → G%d..G%d", groups_for_close, start_gid_dbg, current_max_groups))
            else
                AB_util.print(string.format("[distance] plan: close → G1..G%d; far → <none>", groups_for_close))
            end
        end

        if close_count > 0 then
            AB_org._distance_phase = 'close'
            AB_template.match(wb_obj, wb_dist, roles_not_taken, bins_close, template_to_apply, groups_for_close)
        end

        if far_count > 0 then
            local start_gid = groups_for_close + 1
            AB_org._distance_phase = 'far'
            if start_gid <= current_max_groups then
                AB_template.left_over(wb_obj, wb_dist, roles_not_taken, bins_far, start_gid, current_max_groups)
            end
            -- When all groups hold nearby players, the last still has the
            -- remaining slots. Fill overflow from the highest group down.
            for gid = groups_for_close, 1, -1 do
                if AB_util.size_wb(bins_far) == 0 then break end
                if #wb_dist[gid] < AB_const.GROUP_SIZE then
                    AB_template.left_over(wb_obj, wb_dist, roles_not_taken, bins_far, gid, gid)
                end
            end
        end

        -- Mark any groups that contain only "far" players so later phases
        -- (balancing, compaction, diversity swaps) avoid mixing them back
        -- into the close groups when there is group-space for separation.
        do
            local threshold = AutoBand.saved.range_sort_distance_threshold or AB_const.DEFAULT_RANGE_SORT_DISTANCE_THRESHOLD
            for gid = 1, current_max_groups do
                local g = wb_dist[gid]
                if g and #g > 0 then
                    local all_far = true
                    for i = 1, #g do
                        local p = g[i]
                        local dist = p and p.distance_to_leader
                        -- Treat unknown distance as far (defensive; organizer computed distances earlier)
                        if dist ~= nil and dist <= threshold then
                            all_far = false; break
                        end
                    end
                    if all_far then reserved_far_groups[gid] = true end
                end
            end
            if (AutoBand.debugon or AutoBand.live_org_verbose) then
                local reserved_list = {}
                for gid = 1, current_max_groups do if reserved_far_groups[gid] then reserved_list[#reserved_list+1] = gid end end
                if #reserved_list > 0 then
                    AB_util.print("[distance] reserved FAR-ONLY groups: G" .. table.concat(reserved_list, ", G"))
                else
                    AB_util.print("[distance] no far-only groups reserved")
                end
            end
        end
        AB_org._distance_phase = nil
    else
        -- Default organization without distance segregation
        strict_template_mode, career_move = AB_template.match(wb_obj, wb_dist, roles_not_taken, bins_role, template_to_apply)
    end
    local run_post_balance_passes = not strict_template_mode

    -- Post planning: role soft-cap balancing across used groups and orphan collapse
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

    local function count_role_in_group(gid, role_name)
        local c = 0
        local g = wb_dist[gid]
        if g then
            for i = 1, #g do if g[i] and g[i].role == role_name then c = c + 1 end end
        end
        return c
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

    local function balance_layout()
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

    local near, near_count, far, far_count
    if run_post_balance_passes then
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
        near, near_count, far, far_count = balance_layout()
    end

    -- Post-pass: reduce same-career duplicates within a role by swapping across groups.
    -- Same-role diversity stays primary; healer-base cross-role spread is only a
    -- secondary tie-break when evaluating equally good role-local swaps.
    -- This operates purely on wb_dist (the target layout) before planning actual moves/swaps.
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

    -- Place the leader before picking career swaps so a later swap cannot undo it.
    local automatic = run_post_balance_passes and not AB_org.is_distance_sort_active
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

    local function try_reduce_duplicates_once()
        local max_groups = wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS
        -- Scan each group and role for duplicates
        for gid = 1, max_groups do
            local g_players = wb_dist[gid]
            if g_players and #g_players > 0 then
                for _, role_name in ipairs({AB_const.HEALER, AB_const.TANK, AB_const.MDPS, AB_const.RDPS}) do
                    local dup_score = get_role_dup_score_for_group(g_players, role_name)
                    if dup_score > 0 then
                        local by_career_src = build_role_index(g_players, role_name)
                        -- For each career with count>1, try to swap one out
                        for career_src, idx_list in pairs(by_career_src) do
                            if #idx_list > 1 then
                                local idx_to_swap_out = career_swap_index(gid, idx_list)
                                local p_out = g_players[idx_to_swap_out]
                                -- Search partner group
                                local best_swap = nil
                                local best_role_delta = 0
                                local best_healer_base_delta = 0
                                for gid2 = 1, max_groups do
                                    if p_out and gid2 ~= gid and wb_dist[gid2] and #wb_dist[gid2] > 0 then
                                        -- In distance mode, do not swap across the close/far boundary
                                        local boundary_ok = true
                                        if AB_org.is_distance_sort_active then
                                            local a_far = reserved_far_groups[gid] == true
                                            local b_far = reserved_far_groups[gid2] == true
                                            if a_far ~= b_far then boundary_ok = false end
                                        end
                                        if boundary_ok then
                                        local g2_players = wb_dist[gid2]
                                            -- Build indices for partner role
                                            local by_career_dst = build_role_index(g2_players, role_name)
                                            -- Only consider if partner has no player of p_out's career (to avoid creating dup there)
                                            if (by_career_dst[career_src] == nil) then
                                                for career_dst, idx_list2 in pairs(by_career_dst) do
                                                local idx_in_g2 = career_swap_index(gid2, idx_list2)
                                                if career_dst ~= career_src and idx_in_g2 then
                                                    local p_in = g2_players[idx_in_g2]
                                                    -- Compute duplicate delta if swapping p_out (gid) with p_in (gid2)
                                                    -- Pre scores (consider only these two groups for this role)
                                                    local pre_dup_gid = get_role_dup_score_for_group(g_players, role_name)
                                                    local pre_dup_gid2 = get_role_dup_score_for_group(g2_players, role_name)
                                                    local pre_healer_base_gid = get_healer_base_dup_score_for_group(g_players)
                                                    local pre_healer_base_gid2 = get_healer_base_dup_score_for_group(g2_players)
                                                    -- Simulate swap: temporarily adjust
                                                    g_players[idx_to_swap_out], g2_players[idx_in_g2] = p_in, p_out
                                                    local post_dup_gid = get_role_dup_score_for_group(g_players, role_name)
                                                    local post_dup_gid2 = get_role_dup_score_for_group(g2_players, role_name)
                                                    local post_healer_base_gid = get_healer_base_dup_score_for_group(g_players)
                                                    local post_healer_base_gid2 = get_healer_base_dup_score_for_group(g2_players)
                                                    -- Revert simulation
                                                    g_players[idx_to_swap_out], g2_players[idx_in_g2] = p_out, p_in
                                                    local role_delta = (pre_dup_gid + pre_dup_gid2) - (post_dup_gid + post_dup_gid2)
                                                    local healer_base_delta = (pre_healer_base_gid + pre_healer_base_gid2) - (post_healer_base_gid + post_healer_base_gid2)
                                                    if role_delta > best_role_delta or
                                                        (role_delta == best_role_delta and healer_base_delta > best_healer_base_delta) then
                                                        best_role_delta = role_delta
                                                        best_healer_base_delta = healer_base_delta
                                                        best_swap = {
                                                            gid = gid,
                                                            idx1 = idx_to_swap_out,
                                                            p1 = p_out,
                                                            gid2 = gid2,
                                                            idx2 = idx_in_g2,
                                                            p2 = p_in,
                                                            role = role_name,
                                                            role_delta = role_delta,
                                                            healer_base_delta = healer_base_delta
                                                        }
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    end
                                end
                                if best_swap and (best_role_delta > 0 or (best_role_delta == 0 and best_healer_base_delta > 0)) then
                                    -- Perform the beneficial swap in wb_dist
                                    wb_dist[best_swap.gid][best_swap.idx1], wb_dist[best_swap.gid2][best_swap.idx2] = best_swap.p2, best_swap.p1
                                    if (AutoBand.debugon or AutoBand.live_org_verbose) then
                                        local c1n = AutoBand.GetCareerName and AutoBand.GetCareerName(best_swap.p1.career or best_swap.p1.careerLine) or tostring(best_swap.p1.career or best_swap.p1.careerLine)
                                        local c2n = AutoBand.GetCareerName and AutoBand.GetCareerName(best_swap.p2.career or best_swap.p2.careerLine) or tostring(best_swap.p2.career or best_swap.p2.careerLine)
                                        local reason = "to reduce duplicates."
                                        if best_swap.role_delta == 0 and best_swap.healer_base_delta > 0 then
                                            reason = "to spread healer-base careers."
                                        elseif best_swap.healer_base_delta > 0 then
                                            reason = "to reduce duplicates and spread healer-base careers."
                                        end
                                        AB_util.print(string.format("Post-diversity plan: Swapped %s (%s,G%d) with %s (%s,G%d) for role %s %s",
                                            tostring(best_swap.p1.name), c1n, best_swap.gid,
                                            tostring(best_swap.p2.name), c2n, best_swap.gid2,
                                            tostring(best_swap.role), reason))
                                    end
                                    return true -- made progress; rescan
                                end
                            end
                        end
                    end
                end
            end
        end
        return false
    end

    do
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

    -- The remaining swaps keep each group's tank, healer and DPS totals.
    local live_groups, live_players = count_groups(wb_obj.group)
    local planned_groups, planned_players = count_groups(wb_dist)
    local consolidating = automatic and planned_players == live_players and planned_groups < live_groups

    if run_post_balance_passes then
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

    -- Final guild-grouping pass: prefer legal same-role swaps toward the most guild-heavy
    -- compatible group without crossing distance buckets.
    do
        local function build_guild_lookup()
            if type(AutoBand.get_guild_membership_set_ref) == "function" then
                local lookup = AutoBand.get_guild_membership_set_ref()
                if lookup and next(lookup) ~= nil then
                    return lookup
                end
            elseif type(AutoBand.get_guild_membership_set) == "function" then
                local lookup = AutoBand.get_guild_membership_set()
                if lookup and next(lookup) ~= nil then
                    return lookup
                end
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

        local function role_dup_score(group, role_name)
            if not group or not role_name then return 0 end
            local counts = {}
            for i = 1, #group do
                local p = group[i]
                if p and p.role == role_name then
                    local c = p.career or p.careerLine
                    counts[c] = (counts[c] or 0) + 1
                end
            end
            local dup = 0
            for _, cnt in pairs(counts) do
                if cnt and cnt > 1 then dup = dup + (cnt - 1) end
            end
            return dup
        end

        if AutoBand.saved and AutoBand.saved.guild_grouping_enabled == true then
            local guild_lookup = build_guild_lookup()
            if guild_lookup then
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

                local max_groups = wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS
                local preferred_gid, preferred_count, preferred_size = -1, 0, nil
                for gid = 1, max_groups do
                    local g = wb_dist[gid]
                    if g and #g > 0 then
                        local guildies_here = 0
                        for i = 1, #g do
                            if g[i] and is_guildie(g[i].name) then
                                guildies_here = guildies_here + 1
                            end
                        end
                        if guildies_here > 0 then
                            if guildies_here > preferred_count
                                or (guildies_here == preferred_count and (preferred_size == nil or #g < preferred_size))
                                or (guildies_here == preferred_count and preferred_size == #g and gid < preferred_gid) then
                                preferred_gid = gid
                                preferred_count = guildies_here
                                preferred_size = #g
                            end
                        end
                    end
                end

                local function same_distance_bucket(g1, g2)
                    if not AB_org.is_distance_sort_active then return true end
                    local a_far = reserved_far_groups[g1] == true
                    local b_far = reserved_far_groups[g2] == true
                    return a_far == b_far
                end

                if preferred_gid ~= -1 and preferred_count > 0 then
                    local guard = 0
                    local swaps_made = 0
                    while guard < 24 do
                        guard = guard + 1
                        local progressed = false
                        for gid = 1, max_groups do
                            if gid ~= preferred_gid and wb_dist[gid] and #wb_dist[gid] > 0 and same_distance_bucket(gid, preferred_gid) then
                                local source_group = wb_dist[gid]
                                for idx = 1, #source_group do
                                    local p = source_group[idx]
                                    if p and is_guildie(p.name) then
                                        local is_leader_here = (leader_name and tostring(p.name) == leader_name)
                                        if not is_leader_here then
                                            local dest_group = wb_dist[preferred_gid] or {}
                                            local swap_idx = nil
                                            for j = 1, #dest_group do
                                                local q = dest_group[j]
                                                if q and q.role == p.role and not is_guildie(q.name) then
                                                    local skip_leader = (leader_name and tostring(q.name) == leader_name)
                                                    if not skip_leader then
                                                        -- Avoid downgrading brackets: require equal level-range score
                                                        local p_score = AB_util.get_level_range_score(p.level or 0)
                                                        local q_score = AB_util.get_level_range_score(q.level or 0)
                                                        if p_score >= q_score then
                                                            -- Avoid worsening same-career duplicates in either group
                                                            local pre_dup_dest = role_dup_score(dest_group, p.role)
                                                            local pre_dup_src = role_dup_score(source_group, p.role)
                                                            -- simulate swap
                                                            dest_group[j], source_group[idx] = p, q
                                                            local post_dup_dest = role_dup_score(dest_group, p.role)
                                                            local post_dup_src = role_dup_score(source_group, p.role)
                                                            -- revert simulation
                                                            dest_group[j], source_group[idx] = q, p
                                                            if post_dup_dest <= pre_dup_dest and post_dup_src <= pre_dup_src then
                                                                swap_idx = j
                                                                if q.original_gid ~= preferred_gid then break end -- prefer moving non-sticky out
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                            if swap_idx then
                                                local outgoing = wb_dist[preferred_gid][swap_idx]
                                                wb_dist[preferred_gid][swap_idx] = p
                                                source_group[idx] = outgoing
                                                swaps_made = swaps_made + 1
                                                progressed = true
                                                if (AutoBand.debugon or AutoBand.live_org_verbose) then
                                                    AB_util.print(string.format("Guild grouping: swapped %s (G%d) with %s (G%d) into G%d",
                                                        tostring(p.name or '?'), gid,
                                                        tostring(outgoing and outgoing.name or '?'), preferred_gid,
                                                        preferred_gid))
                                                end
                                                break
                                            end
                                        end
                                    end
                                end
                            end
                            if progressed then break end
                        end
                        if not progressed then
                            if (AutoBand.debugon or AutoBand.live_org_verbose) and swaps_made > 0 then
                                AB_util.print(string.format("Guild grouping: completed with %d swap(s) toward G%d", swaps_made, preferred_gid))
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    else
        if (AutoBand.debugon or AutoBand.live_org_verbose) then
            AB_util.print("Template strict mode: preserving template role shape (post-balance passes skipped).")
        end
    end

    -- Rebuild roles_not_taken to be consistent with the possibly modified wb_dist
    do
        local rebuilt = {}
        for cat_key, _ in pairs(AB_const.ROLE_CATEGORIES) do rebuilt[cat_key] = {} end
        for tg = 1, (wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS) do
            if wb_dist[tg] then
                for _, p in ipairs(wb_dist[tg]) do
                    if p and p.role then table.insert(rebuilt[p.role], tg) end
                end
            end
        end
        roles_not_taken = rebuilt
    end

    -- Distance sorting can require moves even when the groups look balanced.
    if not AB_org.is_distance_sort_active then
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
    end

    -- "Don't Move" Logic:
    -- Iterate through wb_dist (the target layout with specific players assigned by AB_template.match).
    -- If a player in wb_dist[target_gid] has their original_gid == target_gid,
    -- it means AB_template.match decided they should stay. Remove them from players_not_placed.
    if AutoBand.debugon then AB_util.print("Starting 'Don't Move' analysis (comparing wb_dist to players_not_placed):") end
    for target_gid_loop1 = 1, current_max_groups do
        if wb_dist[target_gid_loop1] then -- wb_dist is the target layout from AB_template.match
            for _, placed_player_obj in ipairs(wb_dist[target_gid_loop1]) do
                if placed_player_obj and placed_player_obj.name and placed_player_obj.original_gid then
                    local original_gid_of_placed_player = placed_player_obj.original_gid

                    -- Check if this placed player was originally in this target_gid (i.e., they "stayed")
                    if original_gid_of_placed_player == target_gid_loop1 then
                        -- Now, find and remove this player from players_not_placed
                        if players_not_placed[original_gid_of_placed_player] then
                            for pid_original = #players_not_placed[original_gid_of_placed_player], 1, -1 do
                                if players_not_placed[original_gid_of_placed_player][pid_original] and
                                   players_not_placed[original_gid_of_placed_player][pid_original].name == placed_player_obj.name then

                                    if AutoBand.debugon then
                                        AB_util.print("Player " .. tostring(placed_player_obj.name) ..
                                                      " (Role: " .. (placed_player_obj.role or "N/A") ..
                                                      ") STAYS in G" .. target_gid_loop1 ..
                                                      " (original_gid matches target_gid in wb_dist). Removing from players_not_placed.")
                                    end
                                    table.remove(players_not_placed[original_gid_of_placed_player], pid_original)

                                    -- Also, effectively "consume" this slot from roles_not_taken.
                                    -- This assumes roles_not_taken was correctly initialized with all template demands
                                    -- and items are removed as they are filled by pick_player_for_slot.
                                    -- If pick_player_for_slot now *adds* to roles_not_taken (as per your earlier code),
                                    -- then this part needs careful review of roles_not_taken's meaning.
                                    -- For now, let's assume roles_not_taken needs to be consistent.
                                    -- If roles_not_taken lists GIDs where a role *was successfully placed*:
                                    local rnt_list = roles_not_taken[placed_player_obj.role]
                                    if rnt_list then
                                        for rnt_idx = #rnt_list, 1, -1 do
                                            local rnt_entry_gid = rnt_list[rnt_idx]
                                            if type(rnt_entry_gid) == "table" then rnt_entry_gid = rnt_entry_gid.gid end

                                            if rnt_entry_gid == target_gid_loop1 then
                                                -- Found the record of this player's role being placed in this group.
                                                -- Remove it to signify this specific player filled it.
                                                -- This helps Loop 2 correctly identify remaining needs.
                                                table.remove(rnt_list, rnt_idx)
                                                break -- consumed one entry for this player
                                            end
                                        end
                                    end
                                    break -- Found and removed from players_not_placed
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Loop 2: Plan moves based on comparing players_not_placed with their target position in wb_dist.
    -- players_not_placed now contains only players who truly need to move from their original group
    -- OR players who couldn't be placed in wb_dist at all by AB_template.match (should be rare).
    if AutoBand.debugon then AB_util.print("Processing Loop 2 (Revised Move Planning - comparing players_not_placed to their target in wb_dist):") end

    local players_actually_needing_a_move_for_grp_out = {} -- Temp store for building grp_out edges

    for fromgid_loop2 = 1, current_max_groups do
        if players_not_placed[fromgid_loop2] then
            for pid_loop2 = 1, #players_not_placed[fromgid_loop2] do -- Iterate forward, not removing directly from this list yet
                local player_to_evaluate = players_not_placed[fromgid_loop2][pid_loop2]
                if player_to_evaluate and player_to_evaluate.name then
                    local final_target_gid_for_player = -1
                    local player_is_in_wb_dist = false

                    -- Find this player in the wb_dist to determine their intended final group
                    for target_search_gid = 1, current_max_groups do
                        if wb_dist[target_search_gid] then
                            for _, p_obj_in_wb_dist_slot in ipairs(wb_dist[target_search_gid]) do
                                if p_obj_in_wb_dist_slot and p_obj_in_wb_dist_slot.name == player_to_evaluate.name then
                                    final_target_gid_for_player = target_search_gid
                                    player_is_in_wb_dist = true
                                    break
                                end
                            end
                        end
                        if player_is_in_wb_dist then break end
                    end

                    if player_is_in_wb_dist then
                        if final_target_gid_for_player ~= fromgid_loop2 then
                            -- This player is in wb_dist but in a *different* group than their original one.
                            -- This is a genuine move.
                            if AutoBand.debugon then
                                AB_util.print("Loop2 Plan Move: Player " .. tostring(player_to_evaluate.name) ..
                                              " (OrigG" .. fromgid_loop2 .. ") target in wb_dist is G" .. final_target_gid_for_player .. ". Adding to move graph.")
                            end
                            table.insert(players_actually_needing_a_move_for_grp_out, {
                                name = player_to_evaluate.name,
                                fromgid = fromgid_loop2,
                                togid = final_target_gid_for_player
                            })
                        elseif AutoBand.debugon then
                            -- This case should have been handled by Loop 1 (player is in their original group AND target group is the same).
                            -- If they are still in players_not_placed here, it's unexpected but not an error for move planning itself.
                            AB_util.print("Loop2 Player Already Correct: Player " .. tostring(player_to_evaluate.name) ..
                                          " (OrigG" .. fromgid_loop2 .. ") target in wb_dist is also G" .. final_target_gid_for_player ..
                                          ". No move edge needed from Loop2 (should have been cleared by Loop1).")
                        end
                    elseif AutoBand.debugon then
                        -- Player was in players_not_placed (so not caught by Loop1 "stay" logic) but NOT found in wb_dist.
                        -- This implies AB_template.match did not place this player from the original warband into the target wb_dist.
                        -- This could happen if wb_dist is smaller than the original warband (e.g. due to max_players limits not yet implemented here).
                        AB_util.print("Loop2 Warning: Player " .. tostring(player_to_evaluate.name) ..
                                      " from players_not_placed[G" .. fromgid_loop2 .. "] was NOT FOUND in the final wb_dist layout. Cannot determine target GID.")
                    end
                end
            end
        end
    end

    -- Now build grp_out from players_actually_needing_a_move_for_grp_out
    for _, move_info in ipairs(players_actually_needing_a_move_for_grp_out) do
        if not grp_out[move_info.fromgid] then grp_out[move_info.fromgid] = {} end
        if not grp_out[move_info.togid] then grp_out[move_info.togid] = {} end

        table.insert(grp_out[move_info.fromgid], {
            ["name"] = move_info.name,
            ["to"] = grp_out[move_info.togid], -- Points to the target group's edge list
            ["togid"] = move_info.togid,
            ["fromgid"] = move_info.fromgid,
            ["color"] = AB_org.EC_CLEAR
        })
    end
    -- End of Loop 2

    -- Early idempotency guard: if no player needs to move per the planned wb_dist,
    -- skip building a move/swap plan altogether.
    if #players_actually_needing_a_move_for_grp_out == 0 then
        return report_no_moves("No-op: current layout matches planned distribution. Skipping moves/swaps.")
    end

    if (AutoBand.debugon or AutoBand.live_org_verbose) then
        AB_org.verify_org(roles_not_taken, players_not_placed)
    end

    local move_list = {}
    local swap_list = {} -- This will contain paths (tables of edges)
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
        -- This detailed print of swap_list is now less useful if the execution logic is changed,
        -- but keeping it for transition. The new logging in the swap execution loop will be more accurate.
        AB_util.print("swap list (raw paths) (" .. #swap_list .. "):")
        for j_debug_raw, cycle_path_raw in ipairs(swap_list) do
            AB_util.print(string.format("  Raw Cycle %d: { %s }", j_debug_raw, table.concat(cycle_debug_str(cycle_path_raw), " -> ")))
        end
    end

    -- Get the current simulated group state ONCE before processing all swaps in this batch
    -- This is for the debug simulation part of AB_org.swap_players / AB_org.move_player
    -- Table used to simulate moves/swaps while processing.  When debug mode is
    -- enabled it is printed and verified, but even outside of debug we need an
    -- internal representation of the current group sizes so the move loop can
    -- work correctly.  Always obtain the current group table, but only output
    -- verbose information when debugging.
    local live_wb_group_for_simulation = AutoBand.get_wb().group

    -- *** NEW Swap Execution Logic ***
    if (AutoBand.debugon or AutoBand.live_org_verbose) then
        AB_util.print("Processing swap_list (" .. #swap_list .. " cycle paths found):")
    end

    for _, cycle_path in ipairs(swap_list) do
        if cycle_path and #cycle_path >= 2 then -- A cycle involves at least 2 players/edges
            if (AutoBand.debugon or AutoBand.live_org_verbose) then
                AB_util.print(string.format("Resolving Cycle Path (%d edges): { %s }", #cycle_path, table.concat(cycle_debug_str(cycle_path), " -> ")))
            end

            if #cycle_path == 2 then
                -- This is a 2-cycle (P1 <-> P2)
                local edge1 = cycle_path[1]
                local edge2 = cycle_path[2]
                if edge1 and edge2 and edge1.name and edge2.name then
                     if (AutoBand.debugon or AutoBand.live_org_verbose) then
                        AB_util.print(string.format("  Executing 2-cycle swap for path: %s <-> %s",
                                        cycle_debug_str({edge1})[1], cycle_debug_str({edge2})[1]))
                    end
                    AB_org.swap_players(live_wb_group_for_simulation, edge1, edge2)
                else
                    if AutoBand.debugon then AB_util.debug("  Malformed 2-cycle path found in swap_list.") end
                end
            elseif #cycle_path > 2 then
                -- This is an N-cycle (P1 -> P2 -> ... -> PN -> P1), N > 2
                -- Resolve by (N-1) sequential 2-player swaps: Swap(P1,P2), then Swap(P2,P3), ..., Swap(P(N-1),PN)
                if (AutoBand.debugon or AutoBand.live_org_verbose) then
                    AB_util.print(string.format("  Resolving N-cycle (%d-players) with %d sequential 2-player swaps.", #cycle_path, #cycle_path - 1))
                end
                for i = 1, #cycle_path - 1 do
                    local edge_for_player_A = cycle_path[i]     -- Represents Player P_i
                    local edge_for_player_B = cycle_path[i+1]   -- Represents Player P_{i+1}

                    if edge_for_player_A and edge_for_player_B and edge_for_player_A.name and edge_for_player_B.name then
                    if (AutoBand.debugon or AutoBand.live_org_verbose) then
                        AB_util.print(string.format("    N-Cycle Step %d: Swapping Player '%s' (from edge info: G%d->G%d) with Player '%s' (from edge info: G%d->G%d)",
                                        i, tostring(edge_for_player_A.name), edge_for_player_A.fromgid, edge_for_player_A.togid,
                                        tostring(edge_for_player_B.name), edge_for_player_B.fromgid, edge_for_player_B.togid))
                    end
                        AB_org.swap_players(live_wb_group_for_simulation, edge_for_player_A, edge_for_player_B)
                    else
                        if AutoBand.debugon then
                            AB_util.print(string.format("    N-Cycle Step %d: Malformed edge pair in cycle path. EdgeA: %s, EdgeB: %s",
                                            i, tostring(edge_for_player_A), tostring(edge_for_player_B)))
                        end
                    end
                end
            end
        else
            if AutoBand.debugon and cycle_path then
                 AB_util.print("Skipping cycle_path with < 2 edges. Length: " .. #cycle_path)
            elseif AutoBand.debugon then
                 AB_util.print("Skipping nil cycle_path.")
            end
        end
    end
    -- *** END OF NEW Swap Execution Logic ***

    -- process moves: brute force mode, loop until all moves are done
    local moves_processed_in_iteration
    local iterations = 0
    local MAX_MOVE_ITERATIONS = AB_const.LOOP_MAX
    repeat
        moves_processed_in_iteration = 0
        iterations = iterations + 1
        local i_move = #move_list
        -- live_wb_group_for_simulation should also be used/updated by move_player's debug part
        while (i_move > 0) do
            local v_move_edge = move_list[i_move]
            if v_move_edge and live_wb_group_for_simulation[v_move_edge.togid] and #live_wb_group_for_simulation[v_move_edge.togid] < AB_const.GROUP_SIZE then
                AB_org.move_player(live_wb_group_for_simulation, v_move_edge)
                table.remove(move_list, i_move)
                moves_processed_in_iteration = moves_processed_in_iteration + 1
            end
            i_move = i_move - 1
        end
    until moves_processed_in_iteration == 0 or iterations > MAX_MOVE_ITERATIONS

    if iterations > MAX_MOVE_ITERATIONS and AutoBand.debugon then
        AB_util.print("[Warning] Move processing loop reached max iterations. " .. #move_list .. " moves remaining.")
    end

    -- Diversity was improved in a post-pass above; now proceed to execute plan.

    if (AutoBand.debugon) then
        -- wb_dist here is the target role list per group, not player assignments.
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

        local function roles_list()
            return {AB_const.TANK, AB_const.HEALER, AB_const.MDPS, AB_const.RDPS}
        end

        local function career_name(cid)
            if AutoBand and AutoBand.GetCareerName and cid then return AutoBand.GetCareerName(cid) end
            return tostring(cid)
        end

        local max_groups_dbg = wb_obj.MAX_GROUPS or AB_const.MAX_WB_GROUPS
        local duplicates_found = false
        for gid_dbg = 1, max_groups_dbg do
            local g = wb_dist[gid_dbg]
            if g and #g > 0 then
                local counts = group_role_career_counts(g)
                for _, role_name in ipairs(roles_list()) do
                    local m = counts[role_name]
                    if m then
                        for cid, cnt in pairs(m) do
                            if cnt and cnt > 1 then
                                -- Heuristic: avoidable if another group has the same role but zero of this career
                                local avoidable = false
                                for gid2 = 1, max_groups_dbg do
                                    if gid2 ~= gid_dbg and wb_dist[gid2] and #wb_dist[gid2] > 0 then
                                        local counts2 = group_role_career_counts(wb_dist[gid2])
                                        local m2 = counts2[role_name]
                                        if m2 then
                                            local total_role_in_g2 = 0
                                            for _, v in pairs(m2) do total_role_in_g2 = total_role_in_g2 + (v or 0) end
                                            if (m2[cid] or 0) == 0 and total_role_in_g2 > 0 then
                                                avoidable = true; break
                                            end
                                        end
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
function AB_org.verify_org(roles_not_taken, players_not_placed)
        AB_util.debug(" Roles not taken (target spots in wb_dist unfilled by players_not_placed): " .. AB_util.size_wb(roles_not_taken))
        if (AB_util.size_wb(roles_not_taken) > 0) then
                AB_util.debug("There are roles in wb_dist that were not filled by a player from players_not_placed:")
                for role_name, groups_with_role in pairs(roles_not_taken) do
                        if #groups_with_role > 0 then
                                AB_util.debug("  Role '" .. role_name .. "' has " .. #groups_with_role .. " unfilled spot(s) in wb_dist (groups: " .. table.concat(groups_with_role, ",") .. ")")
                        end
                end
        end

        AB_util.debug(" Players not placed (original players needing a move): " .. AB_util.size_wb(players_not_placed))
        if (AB_util.size_wb(players_not_placed) > 0) then
                AB_util.debug("There are players who were identified as needing a move but weren't assigned a target slot in grp_out:")
                AB_util.foreach_player(players_not_placed, function(gid, player, _pid)
                        if player and player.name then
                                AB_util.debug("  Player " .. tostring(player.name) ..  " (Role: " .. (player.role or "N/A") .. ") from original G" .. gid .. " is still in players_not_placed.")
                        end
                end)
        end
end

--------------------------------------------------------------------
-- verify the result (debug)
--------------------------------------------------------------------
function AB_org.verify_result(wb_obj_after_moves, wb_dist_expected_roles)
        AB_util.print("Verifying organization result...")
        local mismatches = 0

        -- Create a count of expected roles per group from wb_dist_expected_roles
        local expected_counts = {}
        for gid = 1, wb_obj_after_moves.MAX_GROUPS do
            expected_counts[gid] = {}
            if wb_dist_expected_roles[gid] then -- Ensure the group exists in the expected layout
                for _, player_object_in_expected_group in ipairs(wb_dist_expected_roles[gid]) do
                    if player_object_in_expected_group and player_object_in_expected_group.role then
                        expected_counts[gid][player_object_in_expected_group.role] = (expected_counts[gid][player_object_in_expected_group.role] or 0) + 1
                    elseif AutoBand.debugon then
                        AB_util.print("[Debug verify_result] G" .. gid .. ": Invalid/incomplete player object in expected layout: " .. tostring(player_object_in_expected_group))
                    end
                end
            end
        end

        -- Create a count of actual roles per group from wb_obj_after_moves
        local actual_counts = {}
        for gid = 1, wb_obj_after_moves.MAX_GROUPS do
                actual_counts[gid] = {}
                for _, player in ipairs(wb_obj_after_moves.group[gid] or {}) do
                        if player and player.role then
                                actual_counts[gid][player.role] = (actual_counts[gid][player.role] or 0) + 1
                        end
                end
        end

        -- Compare counts
        local all_roles = {}
        for _, role_cat_id in pairs(AB_const.ROLE_CATEGORIES) do
                for role_name, _ in pairs(AB_const.CAREERLINE_MAP) do -- Hacky way to get all role names like "tank", "healer"
                        if AB_const.CAREERLINE_MAP[role_name] == AB_const.LABEL_ROLE_CATEGORIES_REV[role_cat_id] then
                                all_roles[AB_const.LABEL_ROLE_CATEGORIES_REV[role_cat_id]] = true; break
                        end
                end
                -- Ensure base roles are there
                all_roles[AB_const.TANK] = true; all_roles[AB_const.HEALER] = true; all_roles[AB_const.MDPS] = true; all_roles[AB_const.RDPS] = true;
        end


        for gid = 1, wb_obj_after_moves.MAX_GROUPS do
                for role_name, _ in pairs(all_roles) do
                        local expected = expected_counts[gid][role_name] or 0
                        local actual = actual_counts[gid][role_name] or 0
                        if expected ~= actual then
                                AB_util.print(string.format("  Group %d: Role '%s' - Expected %d, Actual %d [MISMATCH]", gid, role_name, expected, actual))
                                mismatches = mismatches + 1
                        elseif AutoBand.debugon and expected > 0 then
                 AB_util.print(string.format("  Group %d: Role '%s' - Expected %d, Actual %d [OK]", gid, role_name, expected, actual))
            end
                end
                local expected_size = #(wb_dist_expected_roles[gid] or {})
                local actual_size = #(wb_obj_after_moves.group[gid] or {})
                if expected_size ~= actual_size then
                        AB_util.print(string.format("  Group %d: Size - Expected %d, Actual %d [SIZE MISMATCH]", gid, expected_size, actual_size))
                        mismatches = mismatches + 1
        elseif AutoBand.debugon then
            AB_util.print(string.format("  Group %d: Size - Expected %d, Actual %d [OK]", gid, expected_size, actual_size))
        end
        end

        if mismatches == 0 then
                AB_util.print("Verification: Organization matches expected distribution.")
                return true
        else
                AB_util.print("Verification: " .. mismatches .. " mismatch(es) found.")
                return false
        end
end

--------------------------------------------------------------------
-- enqueues a swap player command
--------------------------------------------------------------------
function AB_org.swap_players(wb_current_groups_sim_param, p1_edge_orig, p2_edge_orig)
    if not (p1_edge_orig and p1_edge_orig.name and p2_edge_orig and p2_edge_orig.name) then
        if AutoBand.debugon then AB_util.print("AB_org.swap_players: Invalid edge data received.") end
        return
    end

    local p1_name_to_swap = p1_edge_orig.name
    local p2_name_to_swap = p2_edge_orig.name

    local p1_current_gid_sim, p1_idx_sim, p1_obj_sim_ref = nil, nil, nil
    local p2_current_gid_sim, p2_idx_sim, p2_obj_sim_ref = nil, nil, nil

    if wb_current_groups_sim_param then
        for gid_s = 1, #wb_current_groups_sim_param do
            if wb_current_groups_sim_param[gid_s] then
                for idx_s, player_in_sim_group in ipairs(wb_current_groups_sim_param[gid_s]) do
                    if player_in_sim_group and player_in_sim_group.name then
                        if player_in_sim_group.name == p1_name_to_swap then
                            p1_obj_sim_ref = player_in_sim_group
                            p1_current_gid_sim = gid_s
                            p1_idx_sim = idx_s
                        end
                        if player_in_sim_group.name == p2_name_to_swap then
                            p2_obj_sim_ref = player_in_sim_group
                            p2_current_gid_sim = gid_s
                            p2_idx_sim = idx_s
                        end
                    end
                end
            end
        end
    elseif AutoBand.debugon then
        AB_util.print("AB_org.swap_players (Debug): wb_current_groups_sim_param is nil!")
    end

    if p1_obj_sim_ref and p2_obj_sim_ref and p1_current_gid_sim and p2_current_gid_sim and p1_idx_sim and p2_idx_sim then
        if p1_current_gid_sim == p2_current_gid_sim and p1_idx_sim == p2_idx_sim then
            if AutoBand.debugon then
                AB_util.print(string.format("Debug Swap (Sim): Attempt to swap player %s with themself. Skipping simulation.", tostring(p1_name_to_swap)))
            end
        else
            if AutoBand.debugon then
                AB_util.print(string.format("Debug Swap (Sim): Swapping %s (found in G%d[%d]) with %s (found in G%d[%d])",
                                tostring(p1_name_to_swap), p1_current_gid_sim, p1_idx_sim,
                                tostring(p2_name_to_swap), p2_current_gid_sim, p2_idx_sim))
            end
            -- Perform swap in wb_current_groups_sim_param by swapping the actual player objects/references
            local temp_obj_for_swap = wb_current_groups_sim_param[p1_current_gid_sim][p1_idx_sim]
            wb_current_groups_sim_param[p1_current_gid_sim][p1_idx_sim] = wb_current_groups_sim_param[p2_current_gid_sim][p2_idx_sim]
            wb_current_groups_sim_param[p2_current_gid_sim][p2_idx_sim] = temp_obj_for_swap
        end
    else
        if AutoBand.debugon then
            AB_util.print(string.format("Debug Swap Failed (Sim): Could not find one/both players for swap by name within simulation table. P1 '%s' (found in G%s[%s]). P2 '%s' (found in G%s[%s])",
                            tostring(p1_name_to_swap), tostring(p1_current_gid_sim), tostring(p1_idx_sim),
                            tostring(p2_name_to_swap), tostring(p2_current_gid_sim), tostring(p2_idx_sim)))
        end
    end
    -- Always enqueue the actual game command based on player names
    -- Skip enqueue during simulation-only runs
    if AutoBand and AutoBand.simulate_only then return end
    if (AutoBand.live_org_verbose and not AutoBand.debugon) then
        AB_util.print(string.format("LiveOrg: Enqueue Swap - %s with %s", tostring(p1_name_to_swap), tostring(p2_name_to_swap)))
    end
    AutoBand.enqueue_command(L"/warbandswap " .. towstring(p1_name_to_swap) .. L" " .. towstring(p2_name_to_swap),
        nil, nil, "organize", AB_org.is_distance_sort_active and "distance" or nil)
    -- Clear leader hint
    AutoBand.organizer_leader_name = nil
end

--------------------------------------------------------------------
-- enqueues a move player command
--------------------------------------------------------------------
function AB_org.move_player(wb_current_groups_sim_param, p_edge)
    if not p_edge or not p_edge.name or not p_edge.fromgid or not p_edge.togid then
        if AutoBand.debugon then AB_util.debug("AB_org.move_player: Invalid edge data for move.") end
        return
    end

    local p_found_idx_sim = nil
    local p_current_gid_sim = nil -- Find current GID in simulation
    local player_obj_to_move_sim = nil

    if wb_current_groups_sim_param then
        for gid_s = 1, #wb_current_groups_sim_param do
            if wb_current_groups_sim_param[gid_s] then
                for idx_s, player_in_sim_group in ipairs(wb_current_groups_sim_param[gid_s]) do
                    if player_in_sim_group and player_in_sim_group.name == p_edge.name then
                        player_obj_to_move_sim = player_in_sim_group
                        p_current_gid_sim = gid_s
                        p_found_idx_sim = idx_s
                        break
                    end
                end
            end
            if player_obj_to_move_sim then break end
        end
    elseif AutoBand.debugon then
        AB_util.print("AB_org.move_player (Debug): wb_current_groups_sim_param is nil!")
    end

    if player_obj_to_move_sim and p_current_gid_sim and p_found_idx_sim then
        if AutoBand.debugon then
            AB_util.print(string.format("Debug Move (Sim): %s from G%d[%d] -> G%d",
                            tostring(p_edge.name), p_current_gid_sim, p_found_idx_sim, p_edge.togid))
        end
        if wb_current_groups_sim_param[p_edge.togid] then
            local moved_player_obj_actual = table.remove(wb_current_groups_sim_param[p_current_gid_sim], p_found_idx_sim)
            if moved_player_obj_actual then
                table.insert(wb_current_groups_sim_param[p_edge.togid], moved_player_obj_actual)
            elseif AutoBand.debugon then
                AB_util.print(string.format("Debug Move Failed (Sim): Could not remove %s from G%d for simulation.", tostring(p_edge.name), p_current_gid_sim))
            end
        elseif AutoBand.debugon then
            AB_util.print(string.format("Debug Move Failed (Sim): Target group G%d does not exist in wb_current_groups_sim_param.", p_edge.togid))
        end
    elseif AutoBand.debugon then
        AB_util.print(string.format("Debug Move Failed (Sim): Could not find player %s (original G%d) in current simulation state.",
                            tostring(p_edge.name), p_edge.fromgid ))
    end
    -- Always enqueue the actual game command
    -- Skip enqueue during simulation-only runs
    if AutoBand and AutoBand.simulate_only then return end
    if (AutoBand.live_org_verbose and not AutoBand.debugon) then
        AB_util.print(string.format("LiveOrg: Enqueue Move - %s from G%d to G%d", tostring(p_edge.name), p_edge.fromgid, p_edge.togid))
    end
    AutoBand.enqueue_command(L"/warbandmove " .. towstring(p_edge.name) .. L" " .. towstring(p_edge.togid),
        3, nil, "organize", AB_org.is_distance_sort_active and "distance" or nil)
end

--------------------------------------------------------------------
-- close your eyes
-- return 2 or 3 if a cycle was found, param "cycle" contains the edges
-- return 0 if all edges were visited
--------------------------------------------------------------------
function AB_org.search(cycle, moves, node_edges)
    if not node_edges then return 0 end

    -- Check for a visited edge (that means a cycle detected deeper in recursion)
    for _, edge in pairs(node_edges) do
        if edge and edge.color == AB_org.EC_VISITED then -- This edge is part of the current path being explored from an ancestor
            edge.color = AB_org.EC_CYCLE      -- Mark this specific edge as completing the cycle
            if AutoBand.debugon then
                -- 'cycle' (the function argument) is the path BUILT SO FAR by the CALLER.
                -- This 'edge' is what CLOSES it from the perspective of the current node_edges.
                AB_util.debug(string.format("Search: Cycle Trigger! Edge %s(G%d->G%d) in current node's edges was already EC_VISITED (part of current exploration path). Marking it EC_CYCLE.",
                                tostring(edge.name), edge.fromgid, edge.togid))
            end
            return 2 -- Signal that a cycle has been detected and this edge is the one that closed it
        end
    end

    -- For every outgoing edge from the current conceptual 'node'
    for _, edge in pairs(node_edges) do
        if edge and edge.color == AB_org.EC_CLEAR then  -- if edge is not yet processed
            edge.color = AB_org.EC_VISITED  -- Mark as visited for THIS path exploration
            if AutoBand.debugon then
                AB_util.debug(string.format("Search: Traversing %s(G%d->G%d), marked EC_VISITED. Current path to here (cycle var): { %s }",
                                tostring(edge.name), edge.fromgid, edge.togid, table.concat(cycle_debug_str(cycle), ", ")))
            end

            local target_node_edges = edge.to -- This should be grp_out[edge.togid]
            local ret = AB_org.search(cycle, moves, target_node_edges) -- Recursive call

            if (ret == 2) then -- Cycle detected and being unwound
                table.insert(cycle, 1, edge) -- Prepend this edge to the path constructing the cycle
                if (edge.color == AB_org.EC_VISITED) then -- This edge is on the path that led to the cycle detection point
                    edge.color = AB_org.EC_CYCLE
                    if AutoBand.debugon then
                        AB_util.debug(string.format("Search: Edge %s(G%d->G%d) is part of cycle path, marked EC_CYCLE. Propagating cycle detection. Cycle so far: { %s }",
                                        tostring(edge.name), edge.fromgid, edge.togid, table.concat(cycle_debug_str(cycle), " -> ")))
                    end
                    return 2 -- Still unwinding the cycle path
                else -- edge.color was already EC_CYCLE (set by the first 'for' loop if 'edge' itself was the cycle trigger for a child path)
                     -- This typically means the cycle is now fully identified by the 'cycle' table.
                    if AutoBand.debugon then
                        AB_util.debug(string.format("Search: Edge %s(G%d->G%d) completes the cycle. Cycle identified: { %s }",
                                        tostring(edge.name), edge.fromgid, edge.togid, table.concat(cycle_debug_str(cycle), " -> ")))
                    end
                    return 3 -- Cycle found and identified, path is in 'cycle'
                end
            elseif (ret == 3) then -- A cycle was found, closed, and this edge is part of the path leading to it but not *in* it.
                edge.color = AB_org.EC_CLEAR -- Clear this edge, it's not part of the cycle itself, just led to one.
                if AutoBand.debugon then
                    AB_util.debug(string.format("Search: Edge %s(G%d->G%d) was on path to a completed cycle, reset to EC_CLEAR.",
                                    tostring(edge.name), edge.fromgid, edge.togid))
                end
                return 3 -- Propagate "cycle closed" signal
            elseif (ret == 0) then -- DFS on this branch (edge) completed without finding a cycle
                edge.color = AB_org.EC_DEADEND -- Mark this edge as leading to a dead end
                table.insert(moves, edge)   -- This edge represents a direct move operation
                if AutoBand.debugon then
                    AB_util.debug(string.format("Search: Edge %s(G%d->G%d) is DEAD_END, added to move_list.",
                                    tostring(edge.name), edge.fromgid, edge.togid))
                end
                -- Continue to check other clear edges from the current node_edges
            end
        end
    end
    return 0 -- All clear edges from this node have been processed
end

