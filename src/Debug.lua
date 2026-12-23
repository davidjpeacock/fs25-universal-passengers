--[[
    FS25 Universal Passengers
    In-mod passenger seat debug preview toggle + character node-tree dump.

    Key binding (modDesc.xml): Left Ctrl + F7 (UP_TOGGLE_DEBUG_SEATS,
    toggle preview). The scripted batch capture (upScaleProbeBatch) can also
    turn the preview on while it runs.
    Console command: upDebugDumpCharacter (dump character tree).

    The preview works both on foot and in a vehicle. When the local player is
    not in a vehicle with passenger seats, the nearest such vehicle within
    ~20 m is targeted. The character style prefers the vehicle's user style,
    then the local player's own graphics style, then a random helper style.
    When no suitable vehicle is in range, toggling on is ignored with a warning.
]]

UP = UP or {}
UP.Debug = UP.Debug or {}

local Debug = UP.Debug

Debug.playerTarget = nil
Debug.vehicleTarget = nil
Debug.TARGET_DISTANCE = 20.0

local function formatNumber(value)
    if math.abs(value) < 0.0005 then
        value = 0
    end
    local text = string.format("%.3f", value)
    text = text:gsub("0+$", "")
    text = text:gsub("%.$", "")
    if text == "-0" then
        text = "0"
    end
    return text
end

local function formatVector(x, y, z)
    return formatNumber(x or 0) .. " " .. formatNumber(y or 0) .. " " .. formatNumber(z or 0)
end

---Return the basename of a vehicle's configFileName.
-- @param table vehicle
-- @return string
function Debug.getVehicleLabel(vehicle)
    if UP.Tuning ~= nil and type(UP.Tuning.getVehicleLabel) == "function" then
        return UP.Tuning.getVehicleLabel(vehicle)
    end
    local filename = vehicle ~= nil and vehicle.configFileName or "unknown"
    filename = tostring(filename):gsub("\\", "/")
    return filename:match("([^/]+)$") or filename
end

local function vehicleHasPassengerSeats(vehicle)
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    return spec ~= nil and spec.passengerSeats ~= nil and #spec.passengerSeats > 0
end

local function collectMissionVehicles()
    local result = {}
    local mission = g_currentMission
    if mission == nil then
        return result
    end

    local seen = {}
    local function scan(vehicles)
        if vehicles == nil then
            return
        end
        for _, vehicle in pairs(vehicles) do
            if vehicle ~= nil and not seen[vehicle] then
                seen[vehicle] = true
                table.insert(result, vehicle)
            end
        end
    end

    if mission.vehicleSystem ~= nil then
        scan(mission.vehicleSystem.vehicles)
    end
    scan(mission.vehicles)
    return result
end

---Find the vehicle targeted by the debug preview.
-- Prefers the vehicle the local player is in (if it has passenger seats),
-- otherwise the nearest vehicle with passenger seats within TARGET_DISTANCE.
-- @return table|nil vehicle
function Debug.resolveTargetVehicle()
    if g_localPlayer == nil then
        return nil
    end

    local currentVehicle = g_localPlayer:getCurrentVehicle()
    if vehicleHasPassengerSeats(currentVehicle) then
        return currentVehicle
    end

    local playerNode = g_localPlayer.rootNode
    if playerNode == nil or not entityExists(playerNode) then
        return nil
    end

    local px, py, pz = getWorldTranslation(playerNode)
    local bestVehicle = nil
    local bestDistance = Debug.TARGET_DISTANCE

    for _, vehicle in ipairs(collectMissionVehicles()) do
        if vehicleHasPassengerSeats(vehicle) then
            local spec = vehicle.spec_enterablePassenger
            for _, seat in ipairs(spec.passengerSeats) do
                local seatNode = seat ~= nil and seat.node or nil
                if seatNode ~= nil and entityExists(seatNode) then
                    local distance = nil
                    if calcDistanceFrom ~= nil then
                        local ok, value = pcall(calcDistanceFrom, playerNode, seatNode)
                        if ok and type(value) == "number" then
                            distance = value
                        end
                    end
                    if distance == nil then
                        local sx, sy, sz = getWorldTranslation(seatNode)
                        local dx, dy, dz = sx - px, sy - py, sz - pz
                        distance = math.sqrt(dx * dx + dy * dy + dz * dz)
                    end
                    if distance <= bestDistance then
                        bestDistance = distance
                        bestVehicle = vehicle
                    end
                end
            end
        end
    end

    return bestVehicle
end

---Resolve a player style for the preview character.
-- Chain: vehicle user style -> local player's own style -> random helper style.
-- @param table|nil vehicle
-- @return table|nil style, string|nil source
function Debug.resolveStyle(vehicle)
    if vehicle ~= nil and type(vehicle.getUserPlayerStyle) == "function" then
        local ok, style = pcall(vehicle.getUserPlayerStyle, vehicle)
        if ok and style ~= nil then
            return style, "user"
        end
    end

    local graphics = g_localPlayer ~= nil and g_localPlayer.graphicsComponent or nil
    if graphics ~= nil and type(graphics.getStyle) == "function" then
        local ok, style = pcall(graphics.getStyle, graphics)
        if ok and style ~= nil then
            return style, "localPlayer"
        end
    end

    if g_helperManager ~= nil and type(g_helperManager.getRandomHelperStyle) == "function" then
        local ok, style = pcall(g_helperManager.getRandomHelperStyle, g_helperManager)
        if ok and style ~= nil then
            return style, "helper"
        end
    end

    return nil, nil
end

Debug.previewVehicle = nil
Debug.updateableActive = false
Debug.updateableMission = nil
Debug.updateableWarned = false

local function stopPreviewUpdateable()
    local mission = Debug.updateableMission
    if Debug.updateableActive and mission ~= nil then
        pcall(function()
            if type(mission.removeUpdateable) == "function" then
                mission:removeUpdateable(Debug)
            end
        end)
    end
    Debug.updateableActive = false
    Debug.updateableMission = nil
end

local function startPreviewUpdateable()
    if g_dedicatedServer ~= nil or g_currentMission == nil then
        return
    end
    local mission = g_currentMission
    if type(mission.addUpdateable) ~= "function" then
        return
    end
    if Debug.updateableActive and Debug.updateableMission == mission then
        return
    end
    stopPreviewUpdateable()
    local ok, err = pcall(mission.addUpdateable, mission, Debug)
    if ok then
        Debug.updateableActive = true
        Debug.updateableMission = mission
    elseif not Debug.updateableWarned and UP.warn ~= nil then
        Debug.updateableWarned = true
        UP.warn("debug seat preview updateable failed: " .. tostring(err))
    end
end

local function updatePreviewCharacters(vehicle, dt)
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    local seats = spec ~= nil and spec.passengerSeats or nil
    if seats == nil then
        return
    end
    for _, seat in ipairs(seats) do
        local vehicleCharacter = seat.vehicleCharacter
        if vehicleCharacter ~= nil and vehicleCharacter.playerModel ~= nil then
            if type(vehicleCharacter.updateVisibility) == "function" then
                pcall(vehicleCharacter.updateVisibility, vehicleCharacter)
            end
            if type(vehicleCharacter.update) == "function" then
                pcall(vehicleCharacter.update, vehicleCharacter, dt)
            end
        end
    end
end

---Updateable entry point used while the debug seat preview is active.
-- Mirrors EnterablePassenger's per-frame seat character update (IK chains,
-- idle animation, camera-distance visibility) without marking the preview
-- seat as used.
-- @param float dt
function Debug:update(dt)
    if g_dedicatedServer ~= nil then
        stopPreviewUpdateable()
        return
    end
    local ep = EnterablePassenger
    if ep == nil or ep.DEBUG_ACTIVE ~= true then
        stopPreviewUpdateable()
        return
    end
    local vehicle = Debug.previewVehicle
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    if spec == nil or spec.passengerSeats == nil then
        stopPreviewUpdateable()
        return
    end
    local ok, err = pcall(updatePreviewCharacters, vehicle, dt)
    if not ok then
        stopPreviewUpdateable()
        if UP.warn ~= nil then
            UP.warn("debug seat preview update failed: " .. tostring(err))
        end
    end
end

local function clearPreviewSeats(vehicle)
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    local seats = spec ~= nil and spec.passengerSeats or nil
    if seats == nil then
        return
    end
    for i = 1, #seats do
        local ok, err = pcall(vehicle.setPassengerSeatCharacter, vehicle, i, nil)
        if not ok and UP.warn ~= nil then
            UP.warn("debug seat preview clear failed: " .. tostring(err))
        end
    end
end

local function toggleInternal()
    local ep = EnterablePassenger
    if ep == nil then
        if UP.warn ~= nil then
            UP.warn("debug seat preview: EnterablePassenger not available")
        end
        return
    end

    local wasActive = ep.DEBUG_ACTIVE == true
    local recordedVehicle = Debug.previewVehicle

    if wasActive or recordedVehicle ~= nil then
        if recordedVehicle ~= nil then
            clearPreviewSeats(recordedVehicle)
        end
        ep.DEBUG_ACTIVE = false
        Debug.previewVehicle = nil
        stopPreviewUpdateable()
        if UP.log ~= nil then
            UP.log("debug seat preview: OFF -> " .. (recordedVehicle ~= nil
                and Debug.getVehicleLabel(recordedVehicle) or "none"))
        end
        return
    end

    -- Turning ON: resolve and validate target + style before mutating state.
    local vehicle = Debug.resolveTargetVehicle()
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    if vehicle == nil or spec == nil or spec.passengerSeats == nil or #spec.passengerSeats == 0 then
        if UP.warn ~= nil then
            UP.warn("debug seat preview ignored: no vehicle with passenger seats within 20 m")
        end
        return
    end

    local style, source = Debug.resolveStyle(vehicle)
    if style == nil then
        if UP.warn ~= nil then
            UP.warn("debug seat preview ignored: no player style available")
        end
        return
    end

    ep.DEBUG_ACTIVE = true
    local applied = 0
    local ok, err = pcall(function()
        for i = 1, #spec.passengerSeats do
            vehicle:setPassengerSeatCharacter(i, style)
            applied = i
        end
    end)
    if not ok then
        for i = 1, applied do
            pcall(vehicle.setPassengerSeatCharacter, vehicle, i, nil)
        end
        ep.DEBUG_ACTIVE = wasActive
        if UP.warn ~= nil then
            UP.warn("debug seat preview failed: " .. tostring(err))
        end
        return
    end

    Debug.previewVehicle = vehicle
    startPreviewUpdateable()
    if UP.log ~= nil then
        UP.log(string.format("debug seat preview: ON -> %s (%d seat(s), style=%s)",
            Debug.getVehicleLabel(vehicle), #spec.passengerSeats, tostring(source)))
    end
end

---Toggle the passenger seat debug preview character(s).
function Debug.toggle()
    if g_dedicatedServer ~= nil then
        return
    end
    local ok, err = pcall(toggleInternal)
    if not ok and UP.warn ~= nil then
        UP.warn("debug seat preview failed: " .. tostring(err))
    end
end

local function dumpNodeTree(label, seatIndex, node, depth, state)
    if node == nil or node == 0 or not entityExists(node) then
        return
    end
    if depth > 10 or state.count >= 120 then
        state.truncated = true
        return
    end
    state.count = state.count + 1

    local name = "?"
    if getName ~= nil then
        local ok, value = pcall(getName, node)
        if ok and value ~= nil then
            name = tostring(value)
        end
    end
    local tx, ty, tz = getTranslation(node)
    local sx, sy, sz = getScale(node)
    local visibility = "?"
    if getVisibility ~= nil then
        local ok, value = pcall(getVisibility, node)
        if ok then
            visibility = value == true and "on" or "off"
        end
    end

    if UP.log ~= nil then
        UP.log(string.format("DEBUG CHAR %s seat %d: %s%s t=%s s=%s vis=%s",
            label, seatIndex,
            string.rep("  ", depth), name,
            formatVector(tx, ty, tz),
            formatVector(sx, sy, sz),
            visibility))
    end

    if depth >= 10 or state.count >= 120 then
        if getNumOfChildren ~= nil and getNumOfChildren(node) > 0 then
            state.truncated = true
        end
        return
    end

    if getNumOfChildren ~= nil and getChildAt ~= nil then
        local childCount = getNumOfChildren(node)
        for i = 0, childCount - 1 do
            if state.count >= 120 then
                state.truncated = true
                break
            end
            local child = getChildAt(node, i)
            dumpNodeTree(label, seatIndex, child, depth + 1, state)
        end
    end
end

local function dumpCharacterTree()
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local vehicle = Debug.resolveTargetVehicle()
    if vehicle == nil then
        local message = "no vehicle with passenger seats within 20 m"
        if UP.warn ~= nil then
            UP.warn("debug character dump: " .. message)
        end
        return message
    end

    local spec = vehicle.spec_enterablePassenger
    local label = Debug.getVehicleLabel(vehicle)
    local record = UP.SeatInjector ~= nil and UP.SeatInjector.injectedVehicles[vehicle] or nil
    local state = {count = 0, truncated = false}
    local seatCount = 0

    for i, seat in ipairs(spec.passengerSeats) do
        local rig = type(record) == "table" and record.rigs ~= nil and record.rigs[i] or nil
        local characterNode = rig ~= nil and rig.nodes ~= nil and rig.nodes.character or nil
        if characterNode == nil and seat.vehicleCharacter ~= nil then
            characterNode = seat.vehicleCharacter.characterNode
        end

        local vehicleCharacter = seat.vehicleCharacter
        local playerModel = vehicleCharacter ~= nil and vehicleCharacter.playerModel or nil
        if playerModel ~= nil and playerModel.rootNode ~= nil and UP.log ~= nil then
            local rootName = "?"
            if getName ~= nil then
                local ok, value = pcall(getName, playerModel.rootNode)
                if ok and value ~= nil then
                    rootName = tostring(value)
                end
            end
            UP.log(string.format("DEBUG CHAR %s seat %d: model rootNode=%s",
                label, i, rootName))
        end

        if characterNode ~= nil and entityExists(characterNode) then
            seatCount = seatCount + 1
            dumpNodeTree(label, i, characterNode, 0, state)
        elseif UP.log ~= nil then
            UP.log(string.format("DEBUG CHAR %s seat %d: <no character node>", label, i))
        end
    end

    if state.truncated and UP.log ~= nil then
        UP.log(string.format("DEBUG CHAR %s: dump truncated at %d node(s)", label, state.count))
    end
    if UP.log ~= nil then
        UP.log(string.format("DEBUG CHAR %s: %d node(s) across %d seat(s)",
            label, state.count, seatCount))
    end
    return string.format("dumped %d node(s) across %d seat(s)", state.count, seatCount)
end

---Dump the targeted preview character node tree to the log.
-- Shared by the upDebugDumpCharacter console command.
-- @return string result message
function Debug.dumpCharacter()
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, result = pcall(dumpCharacterTree)
    if not ok then
        if UP.warn ~= nil then
            UP.warn("upDebugDumpCharacter failed: " .. tostring(result))
        end
        return "error: " .. tostring(result)
    end
    return tostring(result)
end

---Console command upDebugDumpCharacter callback.
function Debug:consoleCommandDumpCharacter()
    return Debug.dumpCharacter()
end

local function onAction(actionName)
    if g_dedicatedServer ~= nil then
        return
    end
    local key = actionName
    if UP.InputUtil ~= nil and UP.InputUtil.resolveActionKey ~= nil then
        key = UP.InputUtil.resolveActionKey(actionName) or actionName
    end
    if key == "UP_TOGGLE_DEBUG_SEATS" then
        local ok, err = pcall(Debug.toggle)
        if not ok and UP.warn ~= nil then
            UP.warn("debug seat preview toggle failed: " .. tostring(err))
        end
    end
end

if g_dedicatedServer == nil then
    if UP.InputUtil ~= nil then
        local playerContext = PlayerInputComponent ~= nil and PlayerInputComponent.INPUT_CONTEXT_NAME or "PLAYER"
        local vehicleContext = Vehicle ~= nil and Vehicle.INPUT_CONTEXT_NAME or "VEHICLE"
        local toggleOptions = {
            text = "Toggle Passenger Seat Debug",
            logLabel = "debug action registered: ",
            priority = GS_PRIO_LOW,
            visible = true
        }

        Debug.playerTarget = UP.InputUtil.createTarget(playerContext, onAction)
        Debug.vehicleTarget = UP.InputUtil.createTarget(vehicleContext, onAction)

        UP.InputUtil.addAction(playerContext, Debug.playerTarget, "UP_TOGGLE_DEBUG_SEATS", toggleOptions)
        UP.InputUtil.addAction(vehicleContext, Debug.vehicleTarget, "UP_TOGGLE_DEBUG_SEATS", toggleOptions)
    elseif UP.warn ~= nil then
        UP.warn("InputUtil unavailable; debug key disabled")
    end

    if addConsoleCommand ~= nil then
        local ok, err = pcall(addConsoleCommand,
            "upDebugDumpCharacter",
            "Dump the passenger preview character node tree to the log",
            "consoleCommandDumpCharacter", Debug)
        if not ok and UP.warn ~= nil then
            UP.warn("could not register upDebugDumpCharacter: " .. tostring(err))
        end
    end
elseif UP.log ~= nil then
    UP.log("dedicated server detected; debug input hooks skipped")
end
