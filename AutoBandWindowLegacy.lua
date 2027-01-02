-- All layouts share controls. Switching changes their parents, anchors and presentation.
-- Legacy has four tabs. Old Legacy has three.
AutoBandWindowLegacy = {}
local Layout = AutoBandWindowLegacy
local shell, body = "AutoBandWindow", "AutoBandTabsWindow"
local tools, tpl, cfg = shell.."ToolsTab", shell.."TemplateTab", shell.."ConfigTab"
local changed, order, added = {}, {}, {}
local tabs = {}
local legacy, compact = false, false
local sidebar = {"Tabs", "TitleBar", "ThemeLabel", "ThemeComboBox", "GlobalStripBacking", "MembersDivider",
    "PlacementDivider", "GlobalStripSeparator", "Rim"}
local sizes = { [1]=980, [2]=997, [3]=1042, [4]=763 }
local titles = { [1]="Templates", [2]="Tools", [3]="Config", [4]="Realm" }

-- WindowGetAnchor returns relativePoint and relativeTo in the opposite order
-- to WindowAddAnchor. Save both anchors on stretching widgets and hover masks.
local function remember(n)
    if changed[n] then return changed[n] end
    local entry = {parent=WindowGetParent(n), anchors={}}
    for i=1, WindowGetAnchorCount(n) do
        entry.anchors[i] = {WindowGetAnchor(n,i)}
    end
    changed[n] = entry
    order[#order+1] = n
    return entry
end

local function anchors(n, entry)
    for _,a in ipairs(entry.anchors) do
        WindowAddAnchor(n, a[1], a[3] or entry.parent, a[2], a[4], a[5])
    end
end

local function move(n, parent, x,y,w,h,point,own)
    local entry = remember(n)
    if w and not entry.w then entry.w, entry.h = WindowGetDimensions(n) end
    WindowClearAnchors(n)
    if entry.parent ~= parent then WindowSetParent(n,parent) end
    if w then WindowSetDimensions(n,w,h) end
    if x then
        WindowAddAnchor(n,point or "topleft",parent,own or "topleft",x,y)
    else
        anchors(n,entry)
    end
end

local function restore()
    for _,n in ipairs(order) do
        local entry = changed[n]
        WindowClearAnchors(n)
        if WindowGetParent(n) ~= entry.parent then WindowSetParent(n,entry.parent) end
        if entry.w then WindowSetDimensions(n,entry.w,entry.h) end
        anchors(n,entry)
        if entry.label then LabelSetText(n,entry.label) end
        if entry.button then ButtonSetText(n,entry.button) end
    end
    for _,n in ipairs(added) do WindowSetShowing(n,false) end
    changed, order, added = {}, {}, {}
end

local function label(n,text)
    local entry = remember(n)
    entry.label = LabelGetText(n)
    LabelSetText(n,towstring(text))
end

local function caption(n,text)
    local entry = remember(n)
    entry.button = ButtonGetText(n)
    ButtonSetText(n,towstring(text))
end

-- Keep the stock disabled-hover window with the action it describes.
local function button(p,key,x,y,w,text)
    local n = p..key.."Button"
    move(n,p,x,y,w,39)
    if text then caption(n,text) end
    if DoesWindowExist(n.."DisabledHover") then move(n.."DisabledHover",p) end
end

local function check(p,key,x,y,w,alt)
    move(p..key.."CheckBox",p,x,y)
    local name = p..(alt or key).."Label"
    if w then move(name,p,x+28,y+3,w,26) else move(name,p,x+28,y+3) end
end

local function step(p,key,value,x,y,width)
    move(p.."ButtonMinus"..key,p,x,y)
    move(p..value.."Label",p)
    move(p.."ButtonPlus"..key,p,x+width+22,y)
end

local function native_window(n,base,parent,x,y,w,h)
    local fresh = not DoesWindowExist(n)
    if fresh then CreateWindowFromTemplate(n,base,parent) end
    WindowClearAnchors(n)
    WindowSetDimensions(n,w,h)
    WindowAddAnchor(n,"topleft",parent,"topleft",x,y)
    WindowSetShowing(n,true)
    added[#added+1] = n
    return fresh
end

-- Stock separators have ornamental caps. Anchor the caps to the frame,
-- independent of the text inset or the current client scale.
local function separator(parent,id,y,width)
    local n = parent.."NativeRule"..id
    native_window(n,"EA_Window_DefaultSeparator",parent,0,y,width,28)
    WindowAddAnchor(n,"topright",parent,"topright",0,y)
end

local function section(p,key,y,w,title_width)
    if y > 18 then separator(p,key,y-33,w) end
    move(p..key,p,24,y,title_width or w-48,24)
end

-- Members is hidden in both native layouts. Park controls there to preserve
-- their edit buffers while they are off screen.
local function park(p,keys)
    for key in keys:gmatch("%S+") do
        move(p..key,shell.."MembersTab",0,0)
    end
end

local function action(n,parent,x,y,w,text,handler,right,tip)
    if native_window(n,"EA_Button_DefaultResizeable",parent,x,y,w,39) then
        ButtonSetText(n,towstring(text))
        WindowRegisterCoreEventHandler(n,"OnLButtonUp",handler)
        if right then WindowRegisterCoreEventHandler(n,"OnRButtonUp",right) end
        WindowRegisterCoreEventHandler(n,"OnMouseOver",tip)
        WindowRegisterCoreEventHandler(n,"OnMouseOverEnd","AutoBandWindowCommon.hide_tooltip")
    end
end

local realm = shell.."RealmTab"
local function old_tools()
    local p = tools
    local x = 33
    move(p.."KickLabel",p,x,15,350,26)
    check(p,"KickOffline",x,45,350)
    check(p,"KickZone",x,77,358)
    check(p,"KickRank",x,109,350)
    button(p,"Print",33,151,120,"Print")
    button(p,"Kick",165,151,120,"Kick")
    button(p,"ZoneVote",297,151,120)
    move(p.."SearchRoleLabel",p,x,211,362,26)
    for i,k in ipairs({"1","T4","5"}) do
        check(p,"SearchRoleChan"..k,x,241+(i-1)*32,335)
    end
    label(p.."SearchRoleChan1Label","Manual Search in Region")
    label(p.."SearchRoleChanT4Label","Manual Search in /t4")
    label(p.."SearchRoleChan5Label","Manual Search in LFG")
    check(p,"DiscordReq",x,337,214)
    check(p,"NoMic",304,337,95)
    check(p,"AutoFormSearch",x,369,349)
    button(p,"SearchRole",x,410,186,"Manual Search")
    button(p,"FormWarband",231,410,186,"Form WB")
    check(p,"AutoSearch",x,468,348)
    check(p,"AutoPartyNote",x,506,348)
    button(p,"Organize",x,547,186,"Organize WB")
    button(p,"Scoreboard",231,547,186)
    check(p,"NotifyBuffs",x,605,348)
    move(realm.."WBLeaderTellAlertCheckBox",p,x,643)
    move(realm.."WBLeaderTellAlertLabel",p,x+28,646,348,26)
    check(p,"PrintRole",x,681,348)
    for i,k in ipairs({"Stats","StatsBreakdown"}) do
        local handler = "AutoBandWindowRealm.On"..k.."Button"
        action(realm..k.."Button",p,i==1 and x or 231,722,186,
            i==1 and "Realmstats" or "Realmstats breakdown",handler,handler.."RightClick","AutoBandWindowRealm.OnControlMouseOver")
    end
    park(p,"OrganizeHeader OrganizeUsesLabel")
end

local function tools_page()
    local p = tools
    label(p.."KickLabel","Manage Players")
    label(p.."KickZoneLabel","Not in leader's / assistants' zone")
    label(p.."SearchRoleLabel","Manual Search for Players")
    label(p.."AutoFormSearchLabel","Autoform WB on search if needed")
    label(p.."PrintRoleLabel","Print Role Assignments")
    label(p.."NotifyBuffsLabel","Notify WB after Organize")
    label(p.."AutoSearchLabel","Auto Search in Region (5 mins)")
    label(p.."AutoPartyNoteLabel","Auto Update /partynote for WB")
    if compact then old_tools() return end

    section(p,"KickLabel",10,600)
    check(p,"KickOffline",24,42,246)
    check(p,"KickRank",306,42,242)
    check(p,"KickZone",24,80,524)
    button(p,"Print",24,114,176,"Print")
    button(p,"Kick",212,114,176,"Kick")
    button(p,"ZoneVote",400,114,176)
    section(p,"SearchRoleLabel",191,600)
    check(p,"SearchRoleChan1",24,223,105)
    check(p,"SearchRoleChanT4",212,223,78)
    check(p,"SearchRoleChan5",400,223,148)
    move(p.."PurposeLabel",p,24,264,133,26)
    move(p.."PurposeComboBox",p,165,259)
    check(p,"DiscordReq",24,301,246)
    check(p,"NoMic",306,301,242)
    check(p,"AutoFormSearch",24,339,524)
    button(p,"SearchRole",24,373,270,"Manual Search")
    button(p,"FormWarband",306,373,270,"Form WB")
    check(p,"AutoSearch",24,424,524)
    check(p,"AutoPartyNote",24,462,524)
    section(p,"OrganizeHeader",526,600,270)
    label(p.."OrganizeHeader","Organize")
    move(p.."OrganizeUsesLabel",p,306,528,270,20)
    button(p,"Organize",24,554,270,"Organize WB")
    button(p,"Scoreboard",306,554,270)
    check(p,"NotifyBuffs",24,605,246)
    check(p,"PrintRole",24,643,246)
    check(p,"ArrivalTags",306,643)
    section(p,"PmLimitHeader",707,600,270)
    check(p,"PmLimit",306,703,242)
    for _,field in ipairs({{"Count",24,72},{"Seconds",128,228},{"Minutes",306,424}}) do
        move(p.."Pm"..field[1].."Label",p,field[2],753)
        move(p.."Pm"..field[1].."EditBox",p,field[3],747)
    end
    button(p,"PmLimitApply",492,742,84)
end

-- The value sits to the left of the stacked plus and minus buttons.
local function vertical(p,key,value,x,y,w)
    move(p..value.."Label",p,x-w-4,y+7,w,26)
    move(p.."ButtonPlus"..key,p,x,y)
    move(p.."ButtonMinus"..key,p,x,y+20)
end

local function templates_page()
    local p = tpl
    -- The grid and its career switch belong to Templates in both layouts.
    local col = compact and 110 or 138
    local first = compact and 5 or 24
    local caption_y = compact and 143 or 74
    local row = compact and 30 or 26
    for group=1,4 do
        local x = first+(group-1)*col
        local elem = p.."Elem"
        label(elem.."Caption"..group,"#"..group)
        move(elem.."Caption"..group,p,x,caption_y,col,24)
        for slot=1,6 do
            move(elem.."Role"..group..slot,p,x,caption_y+slot*row-(compact and 0 or 2),col,24)
        end
        move(elem.."CheckBox"..group,p,x+(col-22)/2,compact and 363 or 257,22,22)
    end
    label(p.."ComboBoxLabel",compact and "Templates:" or "Templates")
    label(p.."DefaultLabel","Default")
    label(p.."RolesHeader","Warband Role Composition")
    if compact then
        move(p.."ComboBoxLabel",p,30,7,260,24)
        move(p.."ComboBox",p,30,36)
        move(p.."DefaultLabel",p,306,42,82,26)
        move(p.."DefaultCheckBox",p,394,39)
        check(p,"Career",30,77,230)
        separator(p,1,115,450)
        move(p.."CareerHint",p,15,394,420,24)
        separator(p,2,420,450)
        move(p.."RolesHeader",p,30,453,390,24)
        park(p,"RolesLabel")
        for i,k in ipairs({"Tanks","Healers","Dps"}) do
            local x = 56+(i-1)*110
            move(p..k.."Label",p,x,490,110,24)
            vertical(p,k,k.."Value",x+68,521,40)
        end
        separator(p,3,584,450)
        button(p,"Org",40,629,170,"Organize WB")
        button(p,"OrgSelected",230,629,180,"Organize WB (template)")
        check(p,"RightClickTemplateMenu",52,699,350)
        label(p.."RightClickTemplateMenuLabel","Templates in icon right-click menu")
    else
        move(p.."ComboBoxLabel",p,24,10,270,24)
        move(p.."ComboBox",p,24,40)
        check(p,"Default",306,43,86)
        check(p,"Career",432,43,116)
        move(p.."CareerHint",p,24,283,552,24)
        section(p,"RolesHeader",340,600,274)
        move(p.."RolesLabel",p,306,342,270,20)
        for i,k in ipairs({"Tanks","Healers","Dps"}) do
            local x = 24+(i-1)*184
            move(p..k.."Label",p,x,368,184,24)
            move(p.."ButtonMinus"..k,p,x+56,398)
            move(p.."ButtonPlus"..k,p,x+110,398)
        end
        section(p,"PlacementHeader",454,600)
        label(p.."PlacementHeader","Placement")
        label(p.."AlgoLabel","Distribution Algorithm")
        for _,v in ipairs({{"Algo",484},{"Focus",524}}) do
            move(p..v[1].."Label",p,24,v[2]+5)
            move(p..v[1].."ComboBox",p,240,v[2])
        end
        move(p.."DistanceLabel",p,24,572)
        move(p.."DistanceEditBox",p,240,566)
        button(p,"DistanceApply",370,561,112)
        check(p,"GuildGrouping",24,611,524)
        section(p,"OrganizeHeader",675,600)
        label(p.."OrganizeHeader","Organize")
        check(p,"RightClickTemplateMenu",24,707,246)
        check(p,"MapIcon",306,707,242)
        button(p,"Org",24,741,160,"Organize WB")
        button(p,"OrgSelected",194,741,240,"Organize WB (template)")
    end
    for i,k in ipairs({"Save","Delete","Apply"}) do
        local x = compact and ({10,145,310})[i] or ({24,146,464})[i]
        move(p..k.."Button",p,x,-51,compact and 130 or 112,39,"bottomleft","topleft")
    end
end

local function classic_setting(k,x,y,box,alt)
    move(cfg..(alt or k).."Label",cfg,x,y,box-x-6,26)
    move(cfg..k.."CheckBox",cfg,box,y-3)
end

local function old_config()
    local p=cfg
    if native_window(p.."LegacyDefault","EA_Label_DefaultText",p,30,12,242,26) then
        LabelSetTextAlign(p.."LegacyDefault","left")
        LabelSetText(p.."LegacyDefault",L"Default Template")
    end
    native_window(p.."LegacyName","EA_Label_DefaultText",p,30,39,246,26)
    LabelSetTextAlign(p.."LegacyName","left")
    action(p.."LegacyReset",p,295,19,130,"Reset","AutoBandWindowLegacy.ClearDefault",nil,"AutoBandWindowLegacy.ResetHint")
    separator(p,1,63,450)
    move(tpl.."AlgoLabel",p,30,89,340,26)
    label(tpl.."AlgoLabel","Distribution Algorithm:")
    move(tpl.."AlgoComboBox",p,30,115)
    separator(p,2,146,450)
    park(p,"CompositionHeader SocialLabel AutoKickNoteLabel DpsWeightingNoteLabel")
    classic_setting("Kick",30,181,294,"AutoKick")
    classic_setting("DpsWeighting",30,226,294)
    for i,k in ipairs({"Mdps","Rdps"}) do
        local x=30+(i-1)*200
        move(p.."Max"..k.."Label",p,x,270,99,26)
        label(p.."Max"..k.."Label",i==1 and "Max mDPS" or "Max rDPS")
        vertical(p,"Max"..k,"Max"..k.."Value",x+165,262,52)
    end
    classic_setting("KickToofar",30,319,171,"AutoKickToofar")
    label(p.."AutoKickToofarLabel","AKick too far")
    move(p.."KickTimeLabel",p,207,319,88,26)
    label(p.."KickTimeLabel","Timeout")
    vertical(p,"Time","AutoKickTimeout",378,311,65)
    classic_setting("KickStealthers",30,359,294,"AutoKickStealthers")
    classic_setting("KickRvRZones",30,399,294,"AutoKickRvRZones")
    label(p.."AutoKickRvRZonesLabel","AKick outside RvR zones")
    classic_setting("BWSorcAsMDPS",30,439,294)
    classic_setting("RestrictRace",30,479,294)
    classic_setting("CommonRaceNames",324,479,414)
    label(p.."CommonRaceNamesLabel","Common")
    classic_setting("BackFill",30,519,294)
    label(p.."BackFillLabel","BackFill when AKick")
    classic_setting("BackFillNoHeadsUps",324,519,414)
    label(p.."BackFillNoHeadsUpsLabel","No tells")
    classic_setting("KickLowRank",30,559,294,"AutoKickLowRank")
    label(p.."AutoKickLowRankLabel","Rank requirement")
    classic_setting("MaxCR",324,559,414)
    for i,k in ipairs({"Rank","HealerRank","DpsRank"}) do
        local x=30+(i-1)*134
        move(p..k.."ReqLabel",p,x,601,58,26)
        vertical(p,k,"Min"..k.."Value",x+102,593,39)
    end
    classic_setting("AltCheck",30,650,201)
    classic_setting("ExcludeRealmHealerAltSpec",230,650,414)
    for i,k in ipairs({"Guild","Friend"}) do
        local x=25+(i-1)*206
        move(p..k.."PriorityLabel",p,x,693,101,26)
        vertical(p,k.."Priority",k.."PriorityValue",x+184,686,75)
    end
    move(tpl.."GuildGroupingLabel",p,30,737,165,26)
    move(tpl.."GuildGroupingCheckBox",p,201,734)
    label(tpl.."GuildGroupingLabel","Group guildies")
    classic_setting("KickIgnore",230,737,414)
    label(p.."KickIgnoreLabel","AKick ignored")
end

local function social(key,x,y)
    move(cfg..key.."PriorityLabel",cfg,x,y+1,108,26)
    local start = x+112
    step(cfg,key.."Priority",key.."PriorityValue",start,y,112)
end

local function rank(key,value,x,y,offset)
    move(cfg..key.."ReqLabel",cfg,x,y+1,offset-3,26)
    step(cfg,key,value,x+offset,y,36)
end

local function configuration()
    local p = cfg
    section(p,"CompositionHeader",10,600)
    label(p.."CompositionHeader","Composition checks")
    check(p,"Kick",24,42,nil,"AutoKick")
    check(p,"DpsWeighting",24,80)
    for i,role in ipairs({"Mdps","Rdps"}) do
        local x = 232+(i-1)*180
        move(p.."Max"..role.."Label",p,x,122)
        step(p,"Max"..role,"Max"..role.."Value",x+60,121,36)
    end
    label(p.."KickIgnoreLabel","On ignore list")
    label(p.."ChatHeader","Chat output")
    check(p,"AltCheck",24,151,246)
    check(p,"ExcludeRealmHealerAltSpec",306,151,242)
    check(p,"BWSorcAsMDPS",24,190,246)
    move(p.."CustomRolesLink",p,306,193)
    check(p,"KickLowRank",24,230,246,"AutoKickLowRank")
    check(p,"MaxCR",306,230,242)
    rank("Rank","MinRankValue",52,271,60)
    rank("HealerRank","MinHealerRankValue",232,271,60)
    rank("DpsRank","MinDpsRankValue",412,271,60)
    check(p,"BackFill",24,310,246)
    check(p,"BackFillNoHeadsUps",306,310,242)
    section(p,"RemoveHeader",371,600)
    check(p,"KickToofar",24,405,246,"AutoKickToofar")
    check(p,"KickIgnore",306,405,242)
    check(p,"KickRvRZones",24,478,246,"AutoKickRvRZones")
    check(p,"KickStealthers",306,478,242,"AutoKickStealthers")
    check(p,"RestrictRace",24,515,246)
    check(p,"CommonRaceNames",306,515,242)
    section(p,"SocialLabel",578,600)
    label(p.."SocialLabel","Social")
    social("Guild",24,614)
    social("Friend",306,614)
    section(p,"ChatHeader",679,600)
    move(p.."PrefixLabel",p,24,719)
    move(p.."PrefixEditBox",p,100,713)
    button(p,"PrefixApply",306,708,112)
    button(p,"PrefixReset",428,708,112)
    for i,k in ipairs({"Prefix","Lead"}) do
        local x = i==1 and 24 or 306
        move(p..k.."ColorLabel",p,x,764)
        move(p..k.."ColorMinusButton",p,x+112,763)
        move(p..k.."ColorValueLabel",p)
        move(p..k.."ColorPlusButton",p,x+246,763)
    end
    check(p,"PrefixGuild",24,797,160)
    move(p.."PrefixPreviewClose",p,576,800,nil,nil,"topleft","topright")
    move(p.."PrefixPreviewLabel",p)
    move(p.."PrefixPreviewOpen",p)
    move(p.."RadiusLabel",p,52,444)
    step(p,"Radius","RadiusValue",120,443,40)
    move(p.."KickTimeLabel",p,232,444)
    step(p,"Time","AutoKickTimeout",292,443,64)
end

local function realm_page()
    local p = realm
    move(p.."StatsHeader",p,24,10)
    label(p.."StatsHeader","Realm stats")
    check(p,"StatsMonitor",24,42,246)
    move(p.."ThresholdLabel",p,306,45)
    step(p,"Threshold","ThresholdValue",428,44,44)
    move(p.."StatsLink",p,24,76)
    separator(p,1,106,600)
    move(p.."LeadersHeader",p,24,140)
    label(p.."LeadersHeader","WB leaders")
    check(p,"WBLeaderTellAlert",24,172,246)
    check(p,"WBLeadNotify",306,172,242)
    move(p.."WBLeadersLink",p,24,214)
    move(p.."WBLeadMinLabel",p,306,213)
    step(p,"WBLeadMin","WBLeadMinValue",500,212,36)
    separator(p,2,240,600)
    move(p.."GroupsHeader",p,24,274)
    move(p.."GroupLabel",p,24,309)
    move(p.."GroupComboBox",p,90,304)
    move(p.."GroupRefreshLink",p,356,309)
    check(p,"Monitor",24,346,246)
    check(p,"DefaultGroup",306,346,242)
    move(p.."GroupListLink",p,24,380)
    separator(p,3,410,600)
    move(p.."DataHeader",p,24,444)
    label(p.."DataHeader","Realm-rank data")
    move(p.."RRStatusLabel",p,306,446)
    check(p,"RRLookup",24,476,246)
    move(p.."RefreshLabel",p,24,520)
    move(p.."RefreshEditBox",p,200,514)
    button(p,"RefreshApply",292,509,112)
    button(p,"RefreshNow",414,509,150)
end

local function top_tab(id,x,y,width)
    local name = shell.."LegacyTab"..id
    if native_window(name,"AutoBandLegacyTab",shell,x,y,width,35) then
        WindowSetId(name,id)
        ButtonSetText(name,towstring(titles[id]))
        WindowRegisterCoreEventHandler(name,"OnLButtonUp","AutoBandWindowLegacy.OnTab")
        WindowRegisterCoreEventHandler(name,"OnMouseOver","AutoBandWindowLegacy.OnHover")
        WindowRegisterCoreEventHandler(name,"OnMouseOverEnd","AutoBandWindowCommon.hide_tooltip")
    end
    tabs[id] = name
end

function Layout.OnTab()
    AutoBandWindow.SelectTab(WindowGetId(SystemData.ActiveWindow.name))
end

function Layout.OnHover()
    local tips = {"Edit the group layout and role caps.", "Manage players, recruit and organize.",
        "Set warband rules and priorities.", "View population, leaders and markgroups."}
    AutoBandWindowCommon.show_tooltip(tips[WindowGetId(SystemData.ActiveWindow.name)])
end

function Layout.Active() return legacy end
function Layout.Compact() return compact end

function Layout.Tab(id)
    if legacy then
        if id==AB_const.TABS_MEMBERS or id==AB_const.TABS_RECRUITMENT then return AB_const.TABS_TOOLS end
        if id==AB_const.TABS_PLACEMENT then return compact and AB_const.TABS_CONFIG or AB_const.TABS_TEMPLATE end
        if id==AB_const.TABS_CHAT or (compact and id==AB_const.TABS_REALM) then return AB_const.TABS_CONFIG end
    end
    return id
end

function Layout.ClearDefault()
    if compact then AutoBand.cmd_default_template({}) end
end

function Layout.ResetHint()
    AutoBandWindowCommon.show_tooltip("Use automatic organization as the default.")
end

local default_fit = {max_w=244, fallback_chars=19, cache={}}
function Layout.Refresh()
    if not compact then return end
    if AutoBandWindow.SelectedTab == AB_const.TABS_CONFIG then
        local name = AutoBand.saved.default_template or AB_const.EMPTY_TEMPLATE
        LabelSetText(cfg.."LegacyName",towstring(AutoBandWindowCommon.fit_text(cfg.."LegacyName","",""..name,"",default_fit)))
        ButtonSetDisabledFlag(cfg.."LegacyReset",name==AB_const.EMPTY_TEMPLATE)
    elseif AutoBandWindow.SelectedTab == AB_const.TABS_TOOLS then
        AutoBandWindowCommon.check(realm.."WBLeaderTellAlertCheckBox",AutoBand.saved.wbleader_tell_alert_enabled)
        local ready = AutoBandWindowCommon.stats_gate()
        ButtonSetDisabledFlag(realm.."StatsButton",not ready)
        ButtonSetDisabledFlag(realm.."StatsBreakdownButton",not ready)
    end
end

-- The five themes share a single native window. Save only a player move,
-- never a temporary adjustment made to fit a larger page or smaller screen.
local layout_key, placed
local lift = { sidebar=80, legacy=121, oldlegacy=133 }

local function moved_since_placement(last)
    local x,y = WindowGetScreenPosition(shell)
    if not x or not y then return end
    if math.abs(x-last.x)<0.5 and math.abs(y-last.y)<0.5 then return end
    -- A scale change also moves a Root anchor in physical pixels.
    local ratio = WindowGetScale("Root")/last.root
    if math.abs(x-last.x*ratio)<0.5 and math.abs(y-last.y*ratio)<0.5 then return end
    return x,y
end

function Layout.SavePosition()
    local last = placed
    placed = nil
    if not last or not DoesWindowExist(shell) then return end
    local x,y = moved_since_placement(last)
    if not x then return end
    local sw,sh = GetScreenResolution()
    if not sw or not sh or sw<=0 or sh<=0 then return end
    local saved = AutoBand.saved
    saved.window_positions = saved.window_positions or {}
    saved.window_positions[last.key] = {
        x = math.max(0,math.min(1,x/sw)),
        y = math.max(0,math.min(1,y/sh)),
    }
end

local function anchor(name,x,y,root)
    WindowClearAnchors(name)
    WindowAddAnchor(name,"topleft","Root","topleft",x/root,y/root)
end

local function resize(w,h)
    local W = AutoBandWindow
    local root = WindowGetScale("Root")
    local sw,sh
    if type(GetScreenResolution)=="function" then sw,sh = GetScreenResolution() end
    local valid = sw and sh and sw>0 and sh>0 and root>0
    local scale = valid and math.min(root,sw/w,sh/h) or root
    local old_scale = WindowGetScale(shell)
    local changed_size = old_scale~=scale or W.WIDTH~=w or W.HEIGHT~=h
    if placed and not changed_size and placed.sw==sw and placed.sh==sh and placed.root==root then return end
    Layout.SavePosition()
    if changed_size then
        if old_scale~=scale then WindowSetScale(shell,scale) end
        W.WIDTH,W.HEIGHT = w,h
        WindowSetDimensions(shell,w,h)
    end
    if not valid or not layout_key or not W.showing() then return end
    local positions = AutoBand.saved.window_positions
    local p = positions and positions[layout_key]
    -- Keep the Legacy title stationary when switching between different tab heights.
    local base_height = layout_key=="legacy" and sizes[AB_const.TABS_TOOLS] or h
    local x = p and p.x*sw or (sw-w*scale)/2
    local y = p and p.y*sh or (sh-base_height*scale)/2-lift[layout_key]*scale
    x = math.max(0,math.min(x,sw-w*scale))
    y = math.max(0,math.min(y,sh-h*scale))
    anchor(shell,x,y,root)
    placed = {key=layout_key,x=x,y=y,sw=sw,sh=sh,root=root}
end

function Layout.FitSidebar()
    resize(780,698)
end

local function pin(name,x,y,w,h)
    move(shell..name,shell,x,y,w,h)
end

-- Center the title and status between Theme and More in both native layouts.
function Layout.Title(status)
    local n = shell.."LegacyTitleText"
    local marker = status == "PAUSED" and 72 or 40
    local offset = status and (marker + 4) / 2 or 0
    local x = AutoBandWindow.WIDTH/2 - 61 - offset + (status and 3 or 0)
    WindowClearAnchors(n)
    WindowSetDimensions(n,122,35)
    WindowAddAnchor(n,"topleft",shell,"topleft",x,0)
    LabelSetTextAlign(n,"center")
    LabelSetText(n,L"AutoBand")
    pin("WarbandDisabledLabel",x+126,9,marker,20)
end

function Layout.Page(id)
    local w,h = compact and 450 or 600, compact and 910 or sizes[id]
    resize(w,h)
    local top = compact and 67 or 134
    -- Include the template footer in its parent's input rectangle on WAR-64.
    move(body,shell,0,top,w,h-top-(id==AB_const.TABS_TEMPLATE and 0 or (compact and 65 or 78)))
    if compact then
        move(shell.."PageDefaultsButton",shell,125,-12,200,39,"bottomleft","bottomleft")
    else
        move(shell.."PageDefaultsButton",shell,24,-12,180,39,"bottomleft","bottomleft")
        move(shell.."PresetLabel",shell,216,-32,nil,nil,"bottomleft","left")
    end
    move(shell.."VersionLabel",shell,-18,-32,nil,nil,"bottomright","right")
    for index,name in pairs(tabs) do ButtonSetPressedFlag(name,id==index) end
    Layout.RefitMore()
end

local toggle = shell.."LegacyMore"
-- More opens beside the main window. The template grid remains usable
-- while the additional controls are open.
local extras = "AutoBandLegacyExtras"
local options = extras.."Options"
local section_id, extra_tabs, extra_position
local extra_titles = {[1]="Options",[8]="Recruitment",[7]="Chat & PMs",[4]="Realm"}
local function extra_page(id)
    return id==1 and options or AutoBandWindow.Tabs[id].window
end

function Layout.OptionsVisible()
    return section_id==1
end

-- Options is a separate panel. Its section number also happens to be the
-- Templates tab ID, but the grid always belongs to the main window.
function Layout.ExtraVisible(id)
    return not Layout.OptionsVisible() and section_id==id
end

function Layout.CloseMore()
    if not section_id then return end
    WindowSetShowing(extra_page(section_id),false)
    section_id = nil
    WindowSetShowing(extras,false)
    ButtonSetPressedFlag(toggle,false)
    if placed and placed.shifted then
        Layout.SavePosition()
        resize(AutoBandWindow.WIDTH,AutoBandWindow.HEIGHT)
    end
    extra_position = nil
    if AutoBandWindowArrivals then return AutoBandWindowArrivals.SetCovered(false) end
end

function Layout.MoreHint()
    AutoBandWindowCommon.show_tooltip("Show additional settings in a separate window.")
end

function Layout.OnTemplateHint()
    AutoBandWindowCommon.show_tooltip("Open the template grid beside these settings.")
end

function Layout.OnDefaultsHint()
    AutoBandWindowCommon.show_tooltip("Restore defaults for this tab.")
end

function Layout.ResetExtra()
    if not section_id or section_id==1 then return end
    AutoBand.reset_settings_page(AutoBandWindow.Tabs[section_id].page, compact and "oldlegacy" or "legacy")
end

function Layout.RefreshMore(opts)
    if not section_id then return end
    opts = opts or {}
    if section_id==1 then
        local C, s = AutoBandWindowCommon, AutoBand.saved
        C.check(tools.."RecruitButtonCheckBox",s.show_recruit_button)
        C.check(tpl.."LeftClickOrganizeCheckBox",s.left_click_organize)
        if compact then
            AutoBandWindowTools.Refresh(opts)
            AutoBandWindowTemplate.RefreshPlacement(opts)
            AutoBandWindowConfig.RefreshMembers()
        end
    elseif section_id==AB_const.TABS_CHAT then
        AutoBandWindowConfig.RefreshChat(opts)
        AutoBandWindowTools.RefreshPm(opts)
    else
        AutoBandWindow.Tabs[section_id].module.Refresh(opts)
    end
end

-- Only move the main window if neither side has room. Record that shift
-- as automatic so closing More can restore the player's original position.
function Layout.RefitMore()
    if not section_id or not placed then return end
    local h = section_id==1 and (compact and 530 or 218) or 672
    local root,sw,sh = placed.root,placed.sw,placed.sh
    local x,y = WindowGetScreenPosition(shell)
    local w = AutoBandWindow.WIDTH*WindowGetScale(shell)
    local scale = math.min(root,sh/h,math.max(1,sw-w-4)/600)
    local mw,mh = 600*scale,h*scale
    local prev = extra_position
    local left,top,manual
    if prev then
        local px,py = WindowGetScreenPosition(extras)
        manual = prev.manual or math.abs(px-prev.x)>0.5 or math.abs(py-prev.y)>0.5
        if manual then
            left = math.max(0,math.min(px,sw-mw))
            top = math.max(0,math.min(py,sh-mh))
        end
    end
    local bottom = y+AutoBandWindow.HEIGHT*WindowGetScale(shell)
    if not manual or (left<x+w and left+mw>x and top<bottom and top+mh>y) then
        manual = false
        local right = sw-x-w
        local on_right = right>=mw+4 or (x<mw+4 and right>=x)
        local nx = on_right and math.min(x,sw-w-mw-4) or math.max(x,mw+4)
        nx = math.max(0,math.min(nx,sw-w))
        if math.abs(nx-x)>0.01 then
            anchor(shell,nx,y,root)
            placed.x = nx
            placed.shifted = true
        end
        left = on_right and nx+w+4 or nx-mw-4
        top = math.max(0,math.min(y,sh-mh))
    end
    WindowSetScale(extras,scale)
    WindowSetDimensions(extras,600,h)
    anchor(extras,left,top,root)
    extra_position = {x=left,y=top,manual=manual}
end

local function refit_open_windows()
    resize(AutoBandWindow.WIDTH,AutoBandWindow.HEIGHT)
    Layout.RefitMore()
    if AutoBandWindowArrivals then AutoBandWindowArrivals.Reposition() end
end

function Layout.OnDisplayChanged()
    if not AutoBandWindow.showing() then return end
    -- The client may have moved the anchors already. Refit from saved data.
    placed, extra_position = nil,nil
    refit_open_windows()
end

function Layout.OnPointerUp()
    if not placed or not AutoBandWindow.showing() or not moved_since_placement(placed) then return end
    Layout.SavePosition()
    refit_open_windows()
end

function Layout.RegisterWindowEvents()
    if type(WindowRegisterEventHandler)~="function" then return end
    local events = SystemData.Events or {}
    for _,event in ipairs({"RESOLUTION_CHANGED","CUSTOM_UI_SCALE_CHANGED","L_BUTTON_UP_PROCESSED"}) do
        if events[event] then
            local handler = event=="L_BUTTON_UP_PROCESSED" and "OnPointerUp" or "OnDisplayChanged"
            WindowRegisterEventHandler(shell,events[event],"AutoBandWindowLegacy."..handler)
        end
    end
end

local function select_extra(id)
    if not legacy or not extra_tabs[id] then return end
    if not section_id and AutoBandWindowArrivals then AutoBandWindowArrivals.SetCovered(true) end
    section_id = id
    local option = id==1
    Layout.RefitMore()
    for k,n in pairs(extra_tabs) do
        ButtonSetPressedFlag(n,k==id)
        WindowSetShowing(extra_page(k),k==id)
    end
    WindowSetShowing(extras.."OpenTemplate",option)
    WindowSetShowing(extras.."Defaults",not option)
    WindowSetShowing(extras,true)
    ButtonSetPressedFlag(toggle,true)
    if id==AB_const.TABS_REALM then AutoBandWindowRealm.RebuildGroupChoices() end
    if id==AB_const.TABS_RECRUITMENT then
        AutoBandWindowRecruitment.Show()
    else
        Layout.RefreshMore()
    end
    local field = option and (compact and tpl.."DistanceEditBox" or nil) or AutoBandWindow.Tabs[id].first_edit
    if field and type(WindowAssignFocus)=="function" then WindowAssignFocus(field,false) end
end

function Layout.OnMore()
    if section_id then Layout.CloseMore()
    elseif legacy then select_extra(1) end
end

function Layout.OnExtraTab()
    local id = WindowGetId(SystemData.ActiveWindow.name)
    if id~=section_id then select_extra(id) end
end

function Layout.OnExtraHover()
    local id = WindowGetId(SystemData.ActiveWindow.name)
    local tips = {[1]="Additional warband settings.",[8]="Edit and preview recruitment messages.",
        [7]="Edit the chat prefix, colours and PM limits.",[4]="View realm data and manage markgroups."}
    AutoBandWindowCommon.show_tooltip(tips[id])
end

local function extra_check(p,k,x,y,w)
    move(p..k.."CheckBox",options,x,y)
    move(p..k.."Label",options,x+28,y+3,w,26)
end

-- Four tabs leave 38 units at each edge, clear of the 37-unit Close button.
local four_tab_width = 131

local function configure_more()
    extra_tabs = {}
    local ids = compact and {1,8,7,4} or {1,8}
    local tw = compact and four_tab_width or 170
    local edge = (600-#ids*tw)/2
    LabelSetText(extras.."TitleBarText",L"AutoBand - More")
    -- A sibling button can draw through Options but lose clicks to it.
    move(extras.."OpenTemplate",options,184,86)
    ButtonSetText(extras.."OpenTemplate",L"Open Templates")
    ButtonSetText(extras.."Defaults",L"Restore Defaults")
    native_window(extras.."Left","EA_Window_TabSeparatorLeftSide",extras,0,61,edge,6)
    native_window(extras.."Right","EA_Window_TabSeparatorRightSide",extras,600-edge,61,edge,6)
    for i,id in ipairs(ids) do
        local n = extras.."Tab"..id
        if native_window(n,"AutoBandLegacyTab",extras,edge+(i-1)*tw,32,tw,35) then
            WindowSetId(n,id)
            ButtonSetText(n,towstring(extra_titles[id]))
            WindowRegisterCoreEventHandler(n,"OnLButtonUp","AutoBandWindowLegacy.OnExtraTab")
            WindowRegisterCoreEventHandler(n,"OnMouseOver","AutoBandWindowLegacy.OnExtraHover")
            WindowRegisterCoreEventHandler(n,"OnMouseOverEnd","AutoBandWindowCommon.hide_tooltip")
        end
        extra_tabs[id] = n
        if id~=1 then
            local page = extra_page(id)
            move(page,extras,0,67,600,542)
            WindowSetShowing(page,false)
        end
    end
    separator(shell.."RecruitmentTab","Preview",348,600)
    extra_check(tools,"RecruitButton",24,23,246)
    extra_check(tpl,"LeftClickOrganize",306,23,242)
    separator(options,1,58,600)
    if not compact then return end
    separator(shell.."ChatTab","Chat",296,600)
    separator(realm,"Stats",107,600)
    separator(realm,"Leaders",231,600)
    separator(realm,"Data",359,600)
    move(realm.."WBLeadNotifyCheckBox",realm,24,172)
    move(realm.."WBLeadNotifyLabel",realm,52,175)
    separator(options,2,133,600)
    extra_check(tpl,"MapIcon",24,171,246)
    extra_check(tools,"ArrivalTags",306,171,110)
    move(tools.."ArrivalLink",options)
    separator(options,3,247,600)
    move(tools.."PurposeLabel",options,24,288)
    move(tools.."PurposeComboBox",options,197,283)
    move(cfg.."CustomRolesLink",options,460,288,120,26)
    move(tpl.."FocusLabel",options,24,330,156,26)
    move(tpl.."FocusComboBox",options,197,325)
    move(tpl.."DistanceLabel",options,24,375,168,26)
    label(tpl.."DistanceLabel","Distance split")
    move(tpl.."DistanceEditBox",options,197,369)
    move(tpl.."DistanceApplyButton",options,327,364)
    move(cfg.."RadiusLabel",options,24,420,166,26)
    label(cfg.."RadiusLabel","Too far radius")
    move(cfg.."ButtonMinusRadius",options,197,419)
    move(cfg.."RadiusValueLabel",options)
    move(cfg.."ButtonPlusRadius",options,259,419)
end

local theme_button = shell.."LegacyTheme"

function Layout.OnTheme()
    if not legacy then return end
    local menu = EA_Window_ContextMenu
    if not menu or not menu.CreateContextMenu then
        AutoBandWindowTheme.Select(AB_const.theme_index(AutoBand.saved.ui_theme) % #AB_const.UI_THEMES + 1)
        return
    end
    local id = menu.CONTEXT_MENU_1
    menu.CreateContextMenu(theme_button,id,L"Theme")
    for index,option in ipairs(AB_const.UI_THEMES) do
        local selected = index
        menu.AddMenuItem(towstring(option.label),function()
            if legacy then AutoBandWindowTheme.Select(selected) end
        end,option.key == AutoBand.saved.ui_theme,true,id)
    end
    menu.Finalize(id)
end

-- Use the same overlay as the status label. The stock title moves above normal
-- buttons after dragging. Changing the font must not shrink the hit areas.
local function header_action(name,text,x,width,click,hover)
    if native_window(name,"AutoBandLegacyAction",shell,x,3,width,28) then
        ButtonSetText(name,towstring(text))
        WindowRegisterCoreEventHandler(name,"OnLButtonUp",click)
        WindowRegisterCoreEventHandler(name,"OnMouseOver",hover)
        WindowRegisterCoreEventHandler(name,"OnMouseOverEnd","AutoBandWindowCommon.hide_tooltip")
    end
    WindowSetLayer(name,WindowGetLayer(shell.."WarbandDisabledLabel"))
end

function Layout.Apply(key)
    local W = AutoBandWindow
    local enabled = key=="legacy" or key=="oldlegacy"
    -- WAR-64 can create the native frame visible despite show="false".
    -- Set its visibility even on a fresh sidebar startup, before any drag.
    WindowSetShowing(shell.."LegacyTitle",enabled)
    WindowSetShowing(shell.."LegacyBackground",enabled)
    WindowSetShowing(shell.."LegacyRule",key=="legacy")
    WindowSetShowing(shell.."LegacyShade",key=="legacy")
    Layout.CloseMore()
    Layout.SavePosition()
    layout_key = enabled and key or "sidebar"
    if not legacy and not enabled then
        Layout.FitSidebar()
        if AutoBandWindowArrivals then AutoBandWindowArrivals.Reposition() end
        return
    end
    local prior = W.SelectedTab
    if legacy then restore() end
    legacy, compact = enabled, key=="oldlegacy"
    tabs = {}
    for _,name in ipairs(sidebar) do WindowSetShowing(shell..name,not legacy) end
    WindowSetShowing(tpl.."GridBands",not legacy)
    if legacy then
        local width, count = compact and 124 or four_tab_width, compact and 3 or 4
        local start = compact and 25 or (600-count*width)/2
        local right = start + count*width
        native_window(shell.."LegacyLeft","EA_Window_TabSeparatorLeftSide",shell,0,61,start,6)
        native_window(shell.."LegacyRight","EA_Window_TabSeparatorRightSide",shell,right,61,(compact and 450 or 600)-right,6)
        for i=1,count do
            top_tab(i,start+(i-1)*width,32,width)
        end
        local parent, y = compact and options or shell, compact and 209 or 81
        local function switch(id, x, label_width)
            move(shell..id.."CheckBox",parent,x,y)
            move(shell..id.."Label",parent,x+28,y+3,label_width,26)
        end
        if compact then
            switch("Warband",24,152)
            switch("PmBlock",214,167)
        else
            switch("PmBlock",24,167)
            switch("Warband",229,152)
            realm_page()
        end
        switch("PauseSolo",419,141)
        tools_page()
        templates_page()
        if compact then old_config() else configuration() end
        configure_more()
    else
        Layout.FitSidebar()
    end
    W.SelectedTab = Layout.Tab(prior)
    W.show_selected_tab(true)
    if legacy then
        header_action(theme_button,"Theme",33,95,"AutoBandWindowLegacy.OnTheme","AutoBandWindowTheme.OnHover")
        header_action(toggle,"More",W.WIDTH-121,82,"AutoBandWindowLegacy.OnMore","AutoBandWindowLegacy.MoreHint")
    end
    if AutoBandWindowArrivals then AutoBandWindowArrivals.Reposition() end
end
