-- dreamclub (Free): Basic Resolver.
local setTag = clantag and clantag.set
if type(setTag) ~= "function" then setTag = client.set_clantag end
if type(setTag) == "function" then
    local ok, err = pcall(setTag, "[ dreamclub jun ]", "static")
    if not ok then warn("dreamclub clantag: " .. tostring(err)) end
else
    warn("dreamclub: clantag API unavailable")
end

local getTag = clantag and clantag.get
if type(getTag) ~= "function" then getTag = client.get_clantag end
local nextTagCheck = 0
local tagWarning = false

local function maintainClantag(now)
    if now < nextTagCheck or type(setTag) ~= "function" then return end
    nextTagCheck = now + 0.5
    if type(getTag) == "function" then
        local ok, current = pcall(getTag)
        if not ok then return end
        if current == "[ dreamclub jun ]" then return end
    end
    local ok, err = pcall(setTag, "[ dreamclub jun ]", "static")
    if not ok and not tagWarning then
        tagWarning = true
        warn("dreamclub clantag restore: " .. tostring(err))
    end
end

local dreamclubTab = menu.new_tab("dreamclub", "rbxassetid://10734975692")
local tabs = dreamclubTab:new_section("Tabs", "Left")
local pageNames = {"Home", "Resolver", "Visuals", "Config"}
local pageSelect = tabs:new_combobox("Show", pageNames, "Home")
local left = dreamclubTab:new_section("Settings", "Left")
local right = dreamclubTab:new_section("Tools", "Right")
local pages = {}
local onPageExit = {}
local actionReaders = {}
local shownPage, nextRefresh

local function showSelectedPage(force)
    local selected = pageSelect:get()
    if not pages[selected] then selected = "Home" end
    if selected == shownPage and not force then return end
    if shownPage and shownPage ~= selected and onPageExit[shownPage] then
        onPageExit[shownPage]()
    end
    shownPage = selected
    for _, name in ipairs(pageNames) do
        if pages[name] then pages[name](selected == name) end
    end
end

local function addAction(actions, name, callback)
    actions[#actions + 1] = name
    actions[name] = callback
end

local function newActionMenu(section, label, pageName, actions)
    local prompt = "Select action"
    local options = {prompt}
    for index, name in ipairs(actions) do options[index + 1] = name end
    local control = section:new_combobox(label, options, prompt)
    local function read()
        local selection = control:get()
        if selection == prompt or not actions[selection] then return end
        control:set(prompt, true)
        if shownPage == pageName then actions[selection]() end
    end
    control:set_callback(read)
    actionReaders[#actionReaders + 1] = read
    return control
end

local function watchPages()
    local now = globals.realtime()
    maintainClantag(now)
    local menuOpen = ui and ui.is_menu_open and ui.is_menu_open()
    local refresh = menuOpen and (not nextRefresh or now >= nextRefresh)
    if refresh then nextRefresh = now + 0.25 end
    showSelectedPage(refresh == true)
    for _, read in ipairs(actionReaders) do read() end
end

pageSelect:set_callback(function() showSelectedPage() end)
local pageWatch = game:GetService("RunService").Heartbeat:Connect(watchPages)

local cleanup = {}
local function registerCleanup(callback)
    cleanup[#cleanup + 1] = callback
end
client.set_event_callback("shutdown", function()
    for index = #cleanup, 1, -1 do
        local ok, err = pcall(cleanup[index])
        if not ok then warn("dreamclub cleanup: " .. tostring(err)) end
    end
    pageWatch:Disconnect()
end)

local eventHandlers = {}
local function registerFeatureEvent(name, callback)
    if not eventHandlers[name] then
        client.set_event_callback(name, function(...)
            for _, handler in ipairs(eventHandlers[name]) do
                local ok, err = pcall(handler, ...)
                if not ok then warn("dreamclub " .. name .. ": " .. tostring(err)) end
            end
        end)
        eventHandlers[name] = {}
    end
    table.insert(eventHandlers[name], callback)
end

local configGroups = {}
local configPanel = {}

local function exportSettings()
    local data = {version = 1, kind = "dreamclub-settings", settings = {}}
    for groupName, fields in pairs(configGroups) do
        local values = {}
        for name, field in pairs(fields) do values[name] = field[1]:get() end
        data.settings[groupName] = values
    end
    return json.stringify(data)
end

local function validSetting(field, value)
    local kind = type(field[2])
    if kind == "number" then
        return type(value) == "number" and value >= field[2] and value <= field[3]
    elseif kind == "table" then
        for _, option in ipairs(field[2]) do
            if value == option then return true end
        end
        return false
    elseif kind == "function" then
        return field[2](value)
    end
    return type(value) == "boolean"
end

local function importSettings(text)
    local ok, data = pcall(json.parse, text)
    if not ok or type(data) ~= "table" or data.version ~= 1
        or data.kind ~= "dreamclub-settings" or type(data.settings) ~= "table" then
        notify("dreamclub", "Paste JSON exported from the Config page.", 3)
        return
    end
    local changes = {}
    for groupName, fields in pairs(configGroups) do
        local values = data.settings[groupName]
        if type(values) ~= "table" then
            notify("dreamclub", "Missing settings group: " .. groupName, 3)
            return
        end
        for name, field in pairs(fields) do
            if not validSetting(field, values[name]) then
                notify("dreamclub", "Invalid setting: " .. groupName .. "." .. name, 3)
                return
            end
            if field[1]:get() ~= values[name] then
                changes[#changes + 1] = {field[1], values[name]}
            end
        end
    end
    for _, change in ipairs(changes) do change[1]:set(change[2]) end
    notify("dreamclub", "Settings imported.", 3)
    return true
end

local defaultFreePreset = {
    resolver = {
        mode = "Adaptive",
        visibility_first = true,
        body_fallback = true,
        body_after = 4,
        log_shots = true,
    },
    visuals = {
        indicators = true,
        watermark = true,
        show_dmg = true,
        show_dt = true,
        show_binds = true,
    },
}
local function applyDefaultFreeConfig()
    for groupName, groupValues in pairs(defaultFreePreset) do
        local fields = configGroups[groupName]
        if type(fields) == "table" then
            for name, val in pairs(groupValues) do
                local field = fields[name]
                if field and field[1] and field[1].set then
                    pcall(function() field[1]:set(val) end)
                end
            end
        end
    end
    notify("dreamclub", "Default config loaded.", 3)
end

local function loadFeature(name, initialize)
    local ok, err = pcall(initialize)
    if not ok then warn("dreamclub " .. name .. ": " .. tostring(err)) end
end

loadFeature("intro", function()
    local player = game:GetService("Players").LocalPlayer
    local playerGui = player and player:WaitForChild("PlayerGui", 3)
    if not playerGui then return end

    local screen = Instance.new("ScreenGui")
    screen.Name = "DreamclubIntro"
    screen.DisplayOrder = 180
    screen.IgnoreGuiInset = true
    screen.ResetOnSpawn = false

    local shade = Instance.new("Frame", screen)
    shade.Size = UDim2.fromScale(1, 1)
    shade.BackgroundColor3 = Color3.fromRGB(5, 5, 7)
    shade.BackgroundTransparency = 1
    shade.BorderSizePixel = 0
    shade.Active = false

    local title = Instance.new("TextLabel", shade)
    title.Name = "DreamclubTitle"
    title.AnchorPoint = Vector2.new(0.5, 0.5)
    title.Position = UDim2.fromScale(0.5, 0.48)
    title.Size = UDim2.fromScale(0.76, 0.10)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.Michroma
    title.TextScaled = true
    title.Text = "dream club"
    title.TextColor3 = Color3.fromRGB(226, 226, 231)
    title.TextTransparency = 1
    title.Active = false
    local textLimit = Instance.new("UITextSizeConstraint", title)
    textLimit.MaxTextSize = 54

    local traceBand = Instance.new("Frame", shade)
    traceBand.Name = "PenTrace"
    traceBand.BackgroundTransparency = 1
    traceBand.ClipsDescendants = true
    traceBand.AnchorPoint = Vector2.new(0, 0.5)
    traceBand.Visible = false
    traceBand.Active = false
    local trace = title:Clone()
    trace.Name = "Outline"
    trace.TextTransparency = 1
    trace.TextStrokeColor3 = Color3.fromRGB(202, 204, 215)
    trace.TextStrokeTransparency = 1
    trace.Parent = traceBand

    local sheen = title:Clone()
    sheen.Name = "TitleSheen"
    sheen.TextColor3 = Color3.fromRGB(255, 255, 255)
    sheen.Visible = false
    sheen.ZIndex = 2
    local sheenGradient
    pcall(function()
        local stops = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.43, 1),
            NumberSequenceKeypoint.new(0.50, 0),
            NumberSequenceKeypoint.new(0.57, 1),
            NumberSequenceKeypoint.new(1, 1),
        })
        sheenGradient = Instance.new("UIGradient", sheen)
        sheenGradient.Transparency = stops
        sheenGradient.Rotation = 12
    end)
    sheen.Parent = shade

    local titleWipe
    pcall(function()
        local stops = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(0.483, 0),
            NumberSequenceKeypoint.new(0.517, 1),
            NumberSequenceKeypoint.new(1, 1),
        })
        titleWipe = Instance.new("UIGradient", title)
        titleWipe.Transparency = stops
        titleWipe.Offset = Vector2.new(-0.62, 0)
    end)

    local function accentBar(name, anchor, width, height, tint)
        local glow = Instance.new("Frame", shade)
        glow.Name = name
        glow.AnchorPoint = Vector2.new(anchor, 0.5)
        glow.Size = UDim2.fromOffset(width, height)
        glow.BackgroundColor3 = tint
        glow.BackgroundTransparency = 1
        glow.BorderSizePixel = 0
        glow.Active = false
        local corner = Instance.new("UICorner", glow)
        corner.CornerRadius = UDim.new(1, 0)
        return glow
    end

    local leftRule = accentBar("AccentLeft", 1, 0, 2, Color3.fromRGB(177, 177, 182))
    local rightRule = accentBar("AccentRight", 0, 0, 2, Color3.fromRGB(177, 177, 182))
    local function glint(name)
        local glow = accentBar(name, 0.5, 24, 4, Color3.fromRGB(248, 248, 252))
        pcall(function()
            local stops = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1),
                NumberSequenceKeypoint.new(0.5, 0),
                NumberSequenceKeypoint.new(1, 1),
            })
            local gradient = Instance.new("UIGradient", glow)
            gradient.Transparency = stops
        end)
        return glow
    end
    local leftGlint, rightGlint = glint("GlintLeft"), glint("GlintRight")
    local diamond = Instance.new("Frame", shade)
    diamond.Name = "AccentDiamond"
    diamond.AnchorPoint = Vector2.new(0.5, 0.5)
    diamond.BackgroundTransparency = 1
    diamond.Rotation = 45
    diamond.Active = false
    local diamondEdge = Instance.new("UIStroke", diamond)
    diamondEdge.Color = Color3.fromRGB(230, 230, 236)
    diamondEdge.Thickness = 1.5
    diamondEdge.Transparency = 1

    local connection
    local function finishIntro()
        if connection then connection:Disconnect(); connection = nil end
        if screen then screen:Destroy(); screen = nil end
    end
    registerCleanup(finishIntro)
    screen.Parent = playerGui

    local start = globals.realtime()
    local writeStart, writeDuration = 0.15, 1.55
    local lineStart, lineDuration = writeStart + writeDuration + 0.08, 0.42
    local sheenStart, sheenDuration = writeStart + writeDuration + 0.12, 0.66
    local fadeStart, fadeDuration = writeStart + writeDuration + 2.70, 0.75
    local function ease(value)
        value = math.clamp(value, 0, 1)
        return value * value * (3 - 2 * value)
    end
    connection = game:GetService("RunService").Heartbeat:Connect(function()
        local elapsed = globals.realtime() - start
        if elapsed >= fadeStart + fadeDuration then finishIntro(); return end
        local fadeOut = 1 - ease((elapsed - fadeStart) / fadeDuration)
        local progress = math.clamp((elapsed - writeStart) / writeDuration, 0, 1)
        local reveal = progress * 0.72 + ease(progress) * 0.28
        local ink = ease((elapsed - writeStart) / 0.42) * fadeOut
        shade.BackgroundTransparency = 1 - 0.62 * ease(elapsed / 0.24) * fadeOut
        title.TextTransparency = 1 - ink

        local bounds = title.TextBounds
        local textWidth = bounds and bounds.X > 0 and bounds.X or 182
        local below = bounds and bounds.Y > 0 and math.ceil(bounds.Y / 2) + 4 or 26
        local titleSize = title.AbsoluteSize
        local labelWidth = titleSize and titleSize.X > 0 and titleSize.X or 650
        local labelHeight = titleSize and titleSize.Y > 0 and titleSize.Y or 72
        local front = (reveal - 0.5) * (textWidth + labelWidth * 0.044)
        if titleWipe then titleWipe.Offset = Vector2.new(front / labelWidth, 0) end
        traceBand.Visible = titleWipe ~= nil and progress > 0 and progress < 1
        if traceBand.Visible then
            local bandLeft = front + labelWidth * 0.009
            local bandWidth = math.max(8, math.min(24, textWidth * 0.11))
            traceBand.Position = UDim2.new(0.5, bandLeft, 0.48, 0)
            traceBand.Size = UDim2.fromOffset(bandWidth, labelHeight)
            trace.Size = UDim2.fromOffset(labelWidth, labelHeight)
            trace.Position = UDim2.new(0, -bandLeft, 0.5, 0)
            trace.TextStrokeTransparency = 1 - 0.56 * ink
        end

        local pass = math.clamp((elapsed - sheenStart) / sheenDuration, 0, 1)
        sheen.Visible = sheenGradient ~= nil and pass > 0 and pass < 1
        if sheen.Visible then
            local span = textWidth / labelWidth + 0.19
            sheenGradient.Offset = Vector2.new((pass - 0.5) * span, 0)
            local brightness = ease(pass / 0.14) * (1 - ease((pass - 0.84) / 0.16))
            sheen.TextTransparency = 1 - 0.88 * brightness
        end

        local sweep = math.clamp((elapsed - lineStart) / lineDuration, 0, 1)
        local lineScale = ease(sweep)
        local lineWidth = math.floor(math.clamp(textWidth * 0.28, 42, 90) * lineScale + 0.5)
        local gap = 12
        leftRule.Position = UDim2.new(0.5, -gap, 0.48, below)
        rightRule.Position = UDim2.new(0.5, gap, 0.48, below)
        leftRule.Size = UDim2.fromOffset(lineWidth, 2)
        rightRule.Size = leftRule.Size
        leftRule.BackgroundTransparency = 1 - 0.62 * lineScale * fadeOut
        rightRule.BackgroundTransparency = leftRule.BackgroundTransparency
        leftGlint.Position = UDim2.new(0.5, -gap - lineWidth, 0.48, below)
        rightGlint.Position = UDim2.new(0.5, gap + lineWidth, 0.48, below)
        local shine = ease(sweep / 0.17) * (1 - ease((sweep - 0.82) / 0.18)) * fadeOut
        leftGlint.BackgroundTransparency = 1 - 0.9 * shine
        rightGlint.BackgroundTransparency = leftGlint.BackgroundTransparency
        local diamondReveal = ease(sweep / 0.58)
        local diamondSize = 3 + 4 * diamondReveal
        diamond.Position = UDim2.new(0.5, 0, 0.48, below)
        diamond.Size = UDim2.fromOffset(diamondSize, diamondSize)
        diamondEdge.Transparency = 1 - 0.90 * diamondReveal * fadeOut
    end)
end)

loadFeature("Resolver", function()
    local FORCE_YAW = "Force body yaw"
    local YAW_OFFSET = "Override yaw offset"
    local FORCE_BODY = "Override prefer body aim"
    local defaults = {[FORCE_YAW] = false, [YAW_OFFSET] = 0, [FORCE_BODY] = "-"}
    local world = game:GetService("Workspace")
    local run = game:GetService("RunService")
    local me = game:GetService("Players").LocalPlayer
    local resolverActions = {}
    local main = left
    local feedback = right
    local mode = main:new_combobox("Mode", {"Stock", "Adaptive"}, "Adaptive")
    local visibilityFirst = main:new_toggle("Visibility first", true)
    local bodyFallback = main:new_toggle("Body fallback", true)
    local bodyAfter = main:new_slider("Body after head misses", 3, 8, 4, 0, "")
    local logShots = feedback:new_toggle("Log shots to Lua console", true)

    local states, targetsBySlot, pending = {}, {}, {}
    local totals = {Stock = {}, Adaptive = {}}
    local lastUpdate, localCharacter = 0, nil
    local lastError

    local function stat(modeName)
        local row = totals[modeName]
        row.shots, row.hits, row.heads, row.resolverMisses = row.shots or 0, row.hits or 0, row.heads or 0, row.resolverMisses or 0
        row.verified, row.mismatched, row.unverified = row.verified or 0, row.mismatched or 0, row.unverified or 0
        return row
    end

    addAction(resolverActions, "Print Stock / Adaptive totals", function()
        for _, name in ipairs({"Stock", "Adaptive"}) do
            local row = stat(name)
            print(string.format("%s | shots %d | hits %d | head hits %d | resolver misses %d | yaw verified %d / mismatch %d / unknown %d",
                name, row.shots, row.hits, row.heads, row.resolverMisses, row.verified, row.mismatched, row.unverified))
        end
    end)

    local function number(value)
        return type(value) == "number" and value == value and math.abs(value) < math.huge
    end

    local function angle(value)
        return (value + 180) % 360 - 180
    end

    local function playerKey(player)
        if player == nil then return end
        local ok, id = pcall(function() return player.UserId end)
        return ok and number(id) and id > 0 and id or player
    end

    local function tableFrom(reader, player)
        if not reader then return {} end
        local ok, result
        if player == nil then ok, result = pcall(reader) else ok, result = pcall(reader, player) end
        return ok and type(result) == "table" and result or {}
    end

    local function modelOf(player, info)
        local ok, model = pcall(function() return player.Character end)
        if ok and model then return model end
        if typeof(info.character) == "Instance" then return info.character end
        if typeof(info.model) == "Instance" then return info.model end
    end

    local function visibleFrom(origin, target, params)
        if not target then return false end
        local delta = target - origin
        if delta.Magnitude < 0.01 then return false end
        local ok, hit = pcall(function() return world:Raycast(origin, delta, params) end)
        return ok and hit == nil
    end

    local function visibility(state, eye)
        local ignore = {}
        if localCharacter then ignore[#ignore + 1] = localCharacter end
        if state.model then ignore[#ignore + 1] = state.model end
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = ignore
        params.RespectCanCollide = true
        local headPos = entity.get_player_hitbox_position(state.player, "head")
        local total = headPos and 1 or 0
        local visible = (headPos and visibleFrom(eye, headPos, params)) and 1 or 0
        local body = visibleFrom(eye, entity.get_player_hitbox_position(state.player, "chest"), params)
        return visible, total, body
    end

    local function readField(player, key)
        if not plist or not plist.get then return false end
        local ok, result = pcall(plist.get, player, key)
        if not ok then return false end
        if result == nil then result = defaults[key] end
        return true, result
    end

    local function forced(value)
        return value == true or (type(value) == "string" and value:lower() == "force")
    end

    local function restore(state, key)
        local write = state.writes[key]
        if not write then return end
        local ok, current = readField(state.player, key)
        if ok and current == write.applied then
            local restored = pcall(plist.set, state.player, key, write.original)
            if not restored then return end
        elseif not ok then
            return
        else
            state.contested[key] = true
        end
        state.writes[key] = nil
    end

    local function restoreYaw(state)
        local offset = state.writes[YAW_OFFSET]
        local ok, current = readField(state.player, YAW_OFFSET)
        if state.writes[FORCE_YAW] and (state.contested[YAW_OFFSET] or (offset and ok and current ~= offset.applied)) then
            state.writes[FORCE_YAW] = nil
            state.contested[FORCE_YAW] = true
        else
            restore(state, FORCE_YAW)
        end
        restore(state, YAW_OFFSET)
        state.expected = nil
    end

    local function restoreAll(state)
        restoreYaw(state)
        restore(state, FORCE_BODY)
    end

    local function applyField(state, key, value)
        local ok, current = readField(state.player, key)
        if not ok then return false end
        local previous = state.writes[key]
        if previous and previous.applied ~= current then
            state.writes[key] = nil
            state.contested[key] = true
            return false
        end
        if state.contested[key] then return false end
        if current == value then return true end
        if not pcall(plist.set, state.player, key, value) then return false end
        if previous then previous.applied = value
        else state.writes[key] = {original = current, applied = value} end
        return true
    end

    local function stance(info)
        if info.is_in_air or info.state == "Jumping" or info.state == "InAir" then return "air" end
        if info.is_crouching or info.state == "Duck" or info.state == "Crouching" then return "crouch" end
        if number(info.speed) and info.speed > 3 or info.state == "Run" or info.state == "Running" then return "move" end
        return "stand"
    end

    local function visualYaw(player, info, anim)
        if number(anim.eye_angles_y) then return angle(anim.eye_angles_y) end
        if number(info.yaw) then return angle(info.yaw) end
        if entity.get_player_angles_deg then
            local ok, _, yaw = pcall(entity.get_player_angles_deg, player)
            if ok and number(yaw) then return angle(yaw) end
        end
    end

    local function observe(state, info, anim, now)
        local visual = visualYaw(state.player, info, anim)
        if not visual then state.visual = nil; return end
        local context = stance(info)
        if context ~= state.stance then
            restoreAll(state)
            state.stance, state.baseline, state.stable = context, nil, 0
            state.candidate = nil
        end
        state.visual = visual
        state.context = context
        local ok, forcedYaw = readField(state.player, FORCE_YAW)
        if not ok or forced(forcedYaw) or state.writes[FORCE_YAW] or state.writes[YAW_OFFSET] then return end
        local feet = number(anim.goal_feet_yaw) and anim.goal_feet_yaw or info.lby
        local delta = number(feet) and angle(feet - visual) or (number(anim.desync) and anim.desync or info.desync_delta)
        if not number(delta) or math.abs(delta) > 100 then return end
        if state.baseline and math.abs(delta - state.baseline) <= 12 then
            state.baseline = state.baseline * 0.65 + delta * 0.35
            state.stable = math.min(state.stable + 1, 8)
        else
            state.baseline, state.stable = delta, 1
        end
        state.sampledAt = now
    end

    local function profileFor(state, context)
        local profile = state.history[context]
        if not profile then profile = {scores = {}, headMisses = 0}; state.history[context] = profile end
        return profile
    end

    local function scoreAt(profile, candidate, now)
        local evidence = profile.scores[candidate]
        return evidence and evidence.value * math.exp(-(now - evidence.time) / 5.5) or 0
    end

    local function decide(state, now)
        local profile = profileFor(state, state.context)
        local best = {key = "stock", prior = 0.30, score = 0.30 + scoreAt(profile, "stock", now)}
        if not state.baseline or state.stable < 2 or math.abs(state.baseline) < 12 then return best end
        local function consider(offset, prior)
            local deg = math.floor(math.clamp(offset, -86, 86) + 0.5)
            local key = "yaw:" .. tostring(math.floor(deg / 8 + 0.5) * 8)
            prior = prior + (state.candidate == key and 0.10 or 0)
            local candidate = {key = key, offset = deg, prior = prior, score = prior + scoreAt(profile, key, now)}
            if candidate.score > best.score then best = candidate end
        end
        local recent = now - (state.sampledAt or now) < 1.2
        consider(state.baseline, recent and 0.40 or 0.22)
        return best
    end

    local function observeCandidate(state, info, anim, eye, now)
        observe(state, info, anim, now)
        state.visibleHeads, state.totalHeads, state.bodyVisible = visibility(state, eye)
        state.learning, state.expected, state.evaluatedAt = false, nil, now
        if mode:get() ~= "Adaptive" or not state.visual
            or (visibilityFirst:get() and state.visibleHeads < 1 and not state.bodyVisible) then
            state.candidate = "stock"
            restoreAll(state)
            return
        end
        local ok, force = readField(state.player, FORCE_YAW)
        if not ok or (forced(force) and not state.writes[FORCE_YAW]) then
            state.candidate = "stock"
            restoreAll(state)
            return
        end
        local choice = decide(state, now)
        state.candidate = "stock"
        state.learning = choice.offset == nil and not state.contested[FORCE_YAW] and not state.contested[YAW_OFFSET]
        if choice.offset and applyField(state, YAW_OFFSET, choice.offset) and applyField(state, FORCE_YAW, true) then
            state.candidate = choice.key
            state.expected = angle(state.visual + choice.offset)
            state.offset = choice.offset
            state.learning = true
        else
            restoreYaw(state)
        end
        local profile = profileFor(state, state.context)
        local aboveThreshold = profile.headMisses >= bodyAfter:get() and now - (profile.lastHeadMiss or 0) < 6
        if bodyFallback:get() and state.bodyVisible and aboveThreshold
            and (state.visibleHeads < 1 or profile.headMisses >= bodyAfter:get() + 2) then
            local bodyOK, bodyForce = readField(state.player, FORCE_BODY)
            if bodyOK and (not forced(bodyForce) or state.writes[FORCE_BODY]) then applyField(state, FORCE_BODY, "Force") end
        else
            restore(state, FORCE_BODY)
        end
    end

    local function eventState(target)
        if type(target) == "number" then
            local direct, slot = states[target], targetsBySlot[target]
            if direct and slot and direct ~= slot then return end
            return slot or direct
        end
        return states[playerKey(target)]
    end

    registerFeatureEvent("aim_fire", function(event)
        if type(event) ~= "table" or event.id == nil or pending[event.id] then return end
        local modeName = mode:get()
        local row = stat(modeName)
        row.shots = row.shots + 1
        local now = globals.realtime()
        local state = eventState(event.target)
        if state and (not state.evaluatedAt or now - state.evaluatedAt > 0.2 or state.revoked) then state = nil end
        local expected = state and state.expected
        if expected then
            local visual = visualYaw(state.player, tableFrom(entity.get_info, state.player), tableFrom(entity.get_anim_state, state.player))
            if visual then expected = angle(visual + state.offset) end
        end
        local actual = number(event.resolved_yaw) and angle(event.resolved_yaw) or nil
        local verified = expected ~= nil and actual ~= nil and math.abs(angle(actual - expected)) <= 4
        if expected then
            if verified then row.verified = row.verified + 1
            elseif actual then row.mismatched = row.mismatched + 1
            else row.unverified = row.unverified + 1 end
        end
        pending[event.id] = {state = state, mode = modeName, context = state and state.context,
            candidate = state and state.candidate or "stock", expected = expected, actual = actual, verified = verified,
            learning = state and state.learning,
            before = state and state.visibleHeads or 0, total = state and state.totalHeads or 0,
            head = type(event.hitbox) == "string" and event.hitbox:lower() == "head",
            time = now, tick = globals.tickcount and globals.tickcount() or math.floor(now * 64)}
    end)

    local function recordScore(profile, shot, change, now)
        local previous = profile.scores[shot.candidate]
        if previous and previous.tick == shot.tick then return false end
        local score = math.clamp(scoreAt(profile, shot.candidate, now) + change, -1.5, 1.5)
        profile.scores[shot.candidate] = {value = score, time = now, tick = shot.tick}
        return true
    end

    local function finishShot(event, hit)
        if type(event) ~= "table" or event.id == nil then return end
        local shot = pending[event.id]
        if not shot then return end
        pending[event.id] = nil
        local row = stat(shot.mode)
        local resolverMiss = not hit and event.reason == "resolver"
        local headHit = hit and type(event.hitbox) == "string" and event.hitbox:lower() == "head"
        if hit then row.hits = row.hits + 1 end
        if headHit then row.heads = row.heads + 1 end
        if resolverMiss then row.resolverMisses = row.resolverMisses + 1 end
        local state = shot.state
        if shot.mode == "Adaptive" and shot.learning and state and states[state.key] == state and shot.context
            and (shot.candidate == "stock" or shot.verified) and (hit or resolverMiss) then
            local profile = profileFor(state, shot.context)
            local now = globals.realtime()
            local change = hit and (headHit and 0.60 or 0.18) or -0.42
            if recordScore(profile, shot, change, now) then
                if headHit then
                    profile.headMisses = 0
                elseif resolverMiss and shot.head then
                    if now - (profile.lastHeadMiss or 0) > 6 then profile.headMisses = 0 end
                    profile.headMisses = profile.headMisses + 1
                    profile.lastHeadMiss = now
                end
            end
        end
        if logShots:get() then
            local result = hit and ("hit " .. tostring(event.damage or "?")) or ("miss " .. tostring(event.reason or "unknown"))
            local expected = shot.expected and string.format("%.0f", shot.expected) or "stock"
            local actual = shot.actual and string.format("%.0f", shot.actual) or "?"
            print(string.format("Resolver | %s | %s | %s | yaw %s / %s | head %d/%d",
                shot.mode, tostring(event.hitbox or "?"), result, expected, actual, shot.before, shot.total))
        end
    end

    registerFeatureEvent("aim_hit", function(event) finishShot(event, true) end)
    registerFeatureEvent("aim_miss", function(event) finishShot(event, false) end)

    local function resetRound()
        for key, state in pairs(states) do
            state.revoked = true
            restoreAll(state)
            if not next(state.writes) then states[key] = nil end
        end
        targetsBySlot, pending = {}, {}
    end
    registerFeatureEvent("round_start", resetRound)

    local function update(now)
        local localTarget = entity.get_local_player()
        local camera = world.CurrentCamera
        if not localTarget or not camera or not entity.is_alive(localTarget) then
            resetRound()
            return
        end
        if localCharacter ~= me.Character then resetRound(); localCharacter = me.Character end
        local eye = entity.get_player_hitbox_position(localTarget, "head") or camera.CFrame.Position
        local aim = rage and tableFrom(rage.get_target)
        local engineKey = aim and playerKey(aim.player)
        local ranked = {}
        targetsBySlot = {}
        for _, player in ipairs(entity.get_enemies()) do
            if entity.is_alive(player) then
                local position = entity.get_player_position(player)
                if position then
                    local delta = position - eye
                    if delta.Magnitude <= 140 and delta.Magnitude > 0.01 then
                        local key = playerKey(player)
                        local priority = key == engineKey and 10 or camera.CFrame.LookVector:Dot(delta.Unit)
                        if priority > 0.4 then ranked[#ranked + 1] = {player = player, key = key, priority = priority} end
                    end
                end
            end
        end
        table.sort(ranked, function(a, b) return a.priority > b.priority end)
        local seen = {}
        for index = 1, math.min(3, #ranked) do
            local candidate = ranked[index]
            local info = tableFrom(entity.get_info, candidate.player)
            local model = modelOf(candidate.player, info)
            local state = states[candidate.key]
            if state and (state.revoked or state.player ~= candidate.player or state.model ~= model) then
                state.revoked = true
                restoreAll(state)
                if not next(state.writes) then state = nil end
            end
            if not state or not state.revoked then
                if not state then
                    state = {key = candidate.key, player = candidate.player, model = model, writes = {}, contested = {}, history = {}}
                    states[candidate.key] = state
                end
                state.lastSeen, seen[state.key] = now, true
                local slot = info.slot
                if not number(slot) and entity.get_player_slot then
                    local ok, value = pcall(entity.get_player_slot, state.player)
                    if ok then slot = value end
                end
                if number(slot) then targetsBySlot[slot] = state end
                if state.key == engineKey and number(aim.slot) then targetsBySlot[aim.slot] = state end
                observeCandidate(state, info, tableFrom(entity.get_anim_state, state.player), eye, now)
            end
        end
        for key, state in pairs(states) do
            if not seen[key] then
                state.learning = false
                restoreAll(state)
                if not next(state.writes) and (state.revoked or now - state.lastSeen > 12 or not entity.is_alive(state.player)) then
                    states[key] = nil
                end
            end
        end
        for id, shot in pairs(pending) do if now - shot.time > 4 then pending[id] = nil end end
    end

    local connection = run.Heartbeat:Connect(function()
        local now = globals.realtime()
        if now < lastUpdate then return end
        lastUpdate = now + 0.045
        local ok, err = pcall(update, now)
        if not ok then
            resetRound()
            if err ~= lastError then warn("Adaptive Resolver: " .. tostring(err)) end
            lastError = err
        else
            lastError = nil
        end
    end)
    mode:set_callback(function()
        if mode:get() == "Stock" then
            for _, state in pairs(states) do restoreAll(state) end
        end
    end)
    configGroups.resolver = {
        mode = {mode, {"Stock", "Adaptive"}}, visibility_first = {visibilityFirst},
        body_fallback = {bodyFallback}, body_after = {bodyAfter, 3, 8},
        log_shots = {logShots},
    }
    resolverActions.menu = newActionMenu(feedback, "Resolver action", "Resolver", resolverActions)
    pages["Resolver"] = function(visible)
        if mode then mode:set_visible(visible) end
        if visibilityFirst then visibilityFirst:set_visible(visible) end
        if bodyFallback then bodyFallback:set_visible(visible) end
        if bodyAfter then bodyAfter:set_visible(visible) end
        if logShots then logShots:set_visible(visible) end
        resolverActions.menu:set_visible(visible)
    end

    registerCleanup(function()
        connection:Disconnect()
        resetRound()
    end)
end)

loadFeature("Visuals", function()
    local indEnable = left:new_toggle("Crosshair indicators", true)
    local indDmg = left:new_toggle("Show Min-Dmg / Override", true)
    local indDt = left:new_toggle("Show DoubleTap status", true)
    local indBinds = left:new_toggle("Show FD / BAIM / SP / PA", true)
    local wmEnable = right:new_toggle("Simple watermark", true)

    local function safeRef(flag)
        if ui and type(ui.reference) == "function" then
            local ok, r = pcall(ui.reference, flag)
            if ok then return r end
        end
        return nil
    end

    local refs = {
        minDmgVal = safeRef("Combat_MinDmgValue"),
        ovMinDmg = safeRef("Combat_OverrideMinDmg"),
        ovMinDmgKey = safeRef("Combat_OverrideMinDmgKey"),
        ovMinDmgVal = safeRef("Combat_OverrideMinDmgValue"),
        dtToggle = safeRef("Combat_DoubleTap"),
        dtKey = safeRef("Combat_DoubleTapKey"),
        fakeDuck = safeRef("Movement_FakeDuck"),
        fakeDuckKey = safeRef("Movement_FakeDuckKey"),
        baim = safeRef("Combat_BAim"),
        baimKey = safeRef("Combat_BAimKey"),
        safePoint = safeRef("Combat_SafePoint"),
        safePointKey = safeRef("Combat_SafePointKey"),
        peekAssist = safeRef("Combat_PeekAssist"),
        peekAssistKey = safeRef("Combat_PeekAssistKey"),
    }

    local function isBindActive(keyRef, parentRef)
        if parentRef then
            local okP, pVal = pcall(function() return parentRef:get() end)
            if okP and pVal == false then return false end
        end
        if not keyRef then return false end
        local elem = keyRef._elem
        if elem then
            if type(elem.GetActive) == "function" then
                local okA, act = pcall(function() return elem:GetActive() end)
                if okA then return act == true end
            end
            if elem.IsHeldActive == true or elem.State == true then return true end
        end
        local okG, gVal = pcall(function() return keyRef:get() end)
        return okG and gVal == true
    end

    local function makeVec2(x, y)
        if type(vector) == "function" then
            return vector(x, y)
        end
        return Vector2.new(x, y)
    end

    local function getScreenSize()
        if render and type(render.screen_size) == "function" then
            local ok, sw, sh = pcall(render.screen_size)
            if ok and type(sw) == "number" and type(sh) == "number" and sw > 0 and sh > 0 then
                return sw, sh
            end
        end
        local cam = game:GetService("Workspace").CurrentCamera
        if cam then
            local vp = cam.ViewportSize
            return vp.X, vp.Y
        end
        return 1920, 1080
    end

    local brandText = Drawing.new("Text")
    brandText.Text = "dreamclub jun"
    brandText.Size = 13
    brandText.Center = true
    brandText.Outline = true
    brandText.Color = Color3.fromRGB(235, 165, 145)
    brandText.Visible = false

    local rows = {}
    for i = 1, 6 do
        local t = Drawing.new("Text")
        t.Size = 12
        t.Center = true
        t.Outline = true
        t.Visible = false
        rows[i] = t
    end

    local wmBg = Drawing.new("Square")
    wmBg.Filled = true
    wmBg.Color = Color3.fromRGB(18, 16, 18)
    wmBg.Transparency = 0.78
    wmBg.Visible = false

    local wmAccent = Drawing.new("Square")
    wmAccent.Filled = true
    wmAccent.Color = Color3.fromRGB(235, 165, 145)
    wmAccent.Transparency = 1
    wmAccent.Visible = false

    local wmText = Drawing.new("Text")
    wmText.Size = 13
    wmText.Center = false
    wmText.Outline = true
    wmText.Color = Color3.fromRGB(245, 238, 232)
    wmText.Visible = false

    local runService = game:GetService("RunService")
    local statsService = game:GetService("Stats")
    local nextIndAt, nextWmAt = 0, 0
    local smoothFps = 60
    local cachedPing = 0

    local function hideIndicators()
        brandText.Visible = false
        for i = 1, 6 do
            rows[i].Visible = false
        end
    end

    local function hideWatermark()
        wmBg.Visible = false
        wmAccent.Visible = false
        wmText.Visible = false
    end

    local visConn = runService.Heartbeat:Connect(function(dt)
        local now = globals.realtime()
        if dt and dt > 0.0001 and dt < 0.5 then
            smoothFps = smoothFps * 0.9 + (1 / dt) * 0.1
        end

        if now >= nextIndAt then
            nextIndAt = now + 0.05
            local lp = entity and entity.get_local_player and entity.get_local_player()
            local alive = lp and entity.is_alive and entity.is_alive(lp)
            if indEnable:get() == true and alive then
                local sw, sh = getScreenSize()
                local cx, baseY = sw * 0.5, sh * 0.5 + 22
                brandText.Position = makeVec2(cx, baseY)
                brandText.Visible = true

                local active = {}
                if indDt:get() == true then
                    local dtActive = (rage and type(rage.is_dt_active) == "function" and rage.is_dt_active() == true)
                        or isBindActive(refs.dtKey, refs.dtToggle)
                    if dtActive then
                        local charged = rage and type(rage.is_dt_charged) == "function" and rage.is_dt_charged() == true
                        active[#active + 1] = {
                            "DT",
                            charged and Color3.fromRGB(130, 240, 145) or Color3.fromRGB(255, 165, 80),
                        }
                    end
                end

                if indDmg:get() == true then
                    local ovActive = isBindActive(refs.ovMinDmgKey, refs.ovMinDmg)
                    if not ovActive and rage and type(rage.is_min_dmg_override) == "function" then
                        local okO, oVal = pcall(rage.is_min_dmg_override)
                        if okO and oVal == true then ovActive = true end
                    end
                    local dmgVal = nil
                    if ovActive and refs.ovMinDmgVal then
                        local okV, v = pcall(function() return refs.ovMinDmgVal:get() end)
                        if okV and type(v) == "number" then dmgVal = v end
                    end
                    if not dmgVal and refs.minDmgVal then
                        local okM, m = pcall(function() return refs.minDmgVal:get() end)
                        if okM and type(m) == "number" then dmgVal = m end
                    end
                    if not dmgVal and rage and type(rage.get_min_dmg) == "function" then
                        local okR, r = pcall(rage.get_min_dmg)
                        if okR and type(r) == "number" then dmgVal = r end
                    end
                    if dmgVal then
                        local rounded = math.floor(dmgVal + 0.5)
                        active[#active + 1] = {
                            (ovActive and "MD: " or "DMG: ") .. tostring(rounded),
                            ovActive and Color3.fromRGB(255, 220, 95) or Color3.fromRGB(215, 215, 220),
                        }
                    end
                end

                if indBinds:get() == true then
                    if isBindActive(refs.fakeDuckKey, refs.fakeDuck) then
                        active[#active + 1] = {"FD", Color3.fromRGB(130, 200, 255)}
                    end
                    if isBindActive(refs.baimKey, refs.baim) then
                        active[#active + 1] = {"BAIM", Color3.fromRGB(255, 155, 95)}
                    end
                    if isBindActive(refs.safePointKey, refs.safePoint) then
                        active[#active + 1] = {"SP", Color3.fromRGB(150, 220, 255)}
                    end
                    if isBindActive(refs.peekAssistKey, refs.peekAssist) then
                        active[#active + 1] = {"PA", Color3.fromRGB(245, 230, 120)}
                    end
                end

                for i = 1, 6 do
                    local item = active[i]
                    local t = rows[i]
                    if item then
                        t.Text = item[1]
                        t.Color = item[2]
                        t.Position = makeVec2(cx, baseY + 15 + (i - 1) * 13)
                        t.Visible = true
                    else
                        t.Visible = false
                    end
                end
            else
                hideIndicators()
            end
        end

        if now >= nextWmAt then
            nextWmAt = now + 0.25
            if wmEnable:get() == true then
                local okP, ping = pcall(function()
                    return statsService.Network.ServerStatsItem["Data Ping"]:GetValue()
                end)
                if okP and type(ping) == "number" then
                    cachedPing = math.floor(ping + 0.5)
                end
                local fps = math.max(1, math.floor(smoothFps + 0.5))
                local label = string.format("dreamclub jun | %d fps | %d ms", fps, cachedPing)
                local sw = getScreenSize()
                local boxW = math.floor(#label * 7.2 + 16)
                local boxH = 22
                local x = sw - boxW - 14
                local y = 14

                wmBg.Position = makeVec2(x, y)
                wmBg.Size = makeVec2(boxW, boxH)
                wmBg.Visible = true

                wmAccent.Position = makeVec2(x, y)
                wmAccent.Size = makeVec2(boxW, 2)
                wmAccent.Visible = true

                wmText.Text = label
                wmText.Position = makeVec2(x + 8, y + 4)
                wmText.Visible = true
            else
                hideWatermark()
            end
        end
    end)

    configGroups.visuals = {
        indicators = {indEnable},
        watermark = {wmEnable},
        show_dmg = {indDmg},
        show_dt = {indDt},
        show_binds = {indBinds},
    }

    pages["Visuals"] = function(visible)
        indEnable:set_visible(visible)
        indDmg:set_visible(visible)
        indDt:set_visible(visible)
        indBinds:set_visible(visible)
        wmEnable:set_visible(visible)
    end

    registerCleanup(function()
        visConn:Disconnect()
        hideIndicators()
        hideWatermark()
        pcall(brandText.Remove, brandText)
        for i = 1, 6 do
            pcall(rows[i].Remove, rows[i])
        end
        pcall(wmBg.Remove, wmBg)
        pcall(wmAccent.Remove, wmAccent)
        pcall(wmText.Remove, wmText)
    end)
end)

loadFeature("Home", function()
    local actions = {}
    addAction(actions, "Load Default Config", applyDefaultFreeConfig)
    for _, name in ipairs(pageNames) do
        if name ~= "Home" then
            local target = name
            addAction(actions, target, function()
                pageSelect:set(target, true)
                showSelectedPage()
            end)
        end
    end
    local quickLinks = newActionMenu(left, "Open page", "Home", actions)
    pages.Home = function(visible) quickLinks:set_visible(visible) end
end)

loadFeature("Config", function()
    local player = game:GetService("Players").LocalPlayer
    local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
    if playerGui then
        local gui = Instance.new("ScreenGui")
        gui.Name = "DreamclubConfigGui"
        gui.DisplayOrder = 175
        gui.ResetOnSpawn = false
        gui.Parent = playerGui

        local panel = Instance.new("Frame", gui)
        panel.AnchorPoint = Vector2.new(0.5, 0.5)
        panel.Position = UDim2.fromScale(0.5, 0.5)
        panel.Size = UDim2.fromScale(0.74, 0.55)
        panel.BackgroundColor3 = Color3.fromRGB(28, 23, 24)
        panel.Name = "SettingsBackup"
        panel.Visible = false
        panel.BorderColor3 = Color3.fromRGB(125, 69, 53)
        panel.BorderSizePixel = 1

        local box = Instance.new("TextBox", panel)
        box.Position = UDim2.fromOffset(12, 12)
        box.Size = UDim2.new(1, -24, 1, -64)
        box.BackgroundColor3 = Color3.fromRGB(38, 31, 32)
        box.TextColor3 = Color3.fromRGB(249, 238, 231)
        box.Font = Enum.Font.Code
        box.TextSize = 14
        box.TextXAlignment, box.TextYAlignment = Enum.TextXAlignment.Left, Enum.TextYAlignment.Top
        box.TextWrapped, box.MultiLine, box.ClearTextOnFocus = true, true, false
        box.PlaceholderText = "Paste your dreamclub settings JSON"

        local function button(text, x)
            local b = Instance.new("TextButton", panel)
            b.Position = UDim2.new(0, x, 1, -41)
            b.Size = UDim2.fromOffset(136, 29)
            b.BackgroundColor3 = Color3.fromRGB(67, 47, 41)
            b.TextColor3 = Color3.fromRGB(255, 255, 255)
            b.Text = text
            return b
        end
        local importBtn = button("Apply settings", 12)
        local closeBtn = button("Close", 158)

        local function closePanel()
            if not panel.Visible then return end
            closeBtn.Modal = false
            box:ReleaseFocus()
            panel.Visible = false
        end
        local function openPanel(text, importing, settingsImporter)
            configPanel.importer = settingsImporter
            panel.Visible = true
            closeBtn.Modal = true
            box.Text, importBtn.Visible = text, importing
        end
        configPanel.open = openPanel
        configPanel.close = closePanel
        closeBtn.Activated:Connect(closePanel)
        importBtn.Activated:Connect(function()
            if configPanel.importer and configPanel.importer(box.Text) then
                closePanel()
            end
        end)
        registerCleanup(function()
            closePanel()
            gui:Destroy()
        end)
    end

    local actions = {}
    addAction(actions, "Load Default Config", applyDefaultFreeConfig)
    addAction(actions, "Export settings", function()
        if not configPanel.open then return end
        configPanel.open(exportSettings(), false)
        notify("dreamclub", "Click the text, then copy with Ctrl+A and Ctrl+C.", 3)
    end)
    addAction(actions, "Import settings", function()
        if configPanel.open then configPanel.open("", true, importSettings) end
    end)
    local control = newActionMenu(left, "Config action", "Config", actions)
    pages.Config = function(visible) control:set_visible(visible) end
    onPageExit.Config = function()
        if configPanel.close then configPanel.close() end
    end
end)

showSelectedPage(true)
