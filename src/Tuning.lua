--[[
    FS25 Universal Passengers
    Tuning: console-driven live seat tuning harness (config-attribute-space
    nudging/setting, TUNE DONE dump, deterministic inspect camera).

    All tuning writes only local scene-graph state on runtime-created rig nodes;
    nothing is persisted or synced. The shipped config/vehicles.xml remains the
    single deterministic source. Every entry point is protected via UP.safeCall
    and is a no-op on dedicated servers.
]]

UP = UP or {}
UP.Tuning = UP.Tuning or {}

local Tuning = UP.Tuning

local function copyVector(vector)
    return {vector[1] or 0, vector[2] or 0, vector[3] or 0}
end

local function addVector(a, b)
    return {a[1] + b[1], a[2] + b[2], a[3] + b[3]}
end

local function subVector(a, b)
    return {a[1] - b[1], a[2] - b[2], a[3] - b[3]}
end

local function vectorsDiffer(a, b, epsilon)
    epsilon = epsilon or 0.0001
    return math.abs(a[1] - b[1]) > epsilon
        or math.abs(a[2] - b[2]) > epsilon
        or math.abs(a[3] - b[3]) > epsilon
end

local function formatNumber(value)
    if math.abs(value) < 0.00005 then
        value = 0
    end
    local text = string.format("%.4f", value)
    text = text:gsub("0+$", "")
    text = text:gsub("%.$", "")
    if text == "-0" then
        text = "0"
    end
    return text
end

local function formatVector(vector)
    return formatNumber(vector[1]) .. " " .. formatNumber(vector[2]) .. " " .. formatNumber(vector[3])
end

local function isLiveNode(node)
    if node == nil or node == 0 then
        return false
    end
    if type(entityExists) == "function" then
        local ok, exists = UP.safeCall(entityExists, node)
        return ok and exists == true
    end
    return true
end

-- Named inspect-camera profiles (offset is relative to the passenger seat in
-- component-root local axes: +X left, +Y up, +Z forward). Driver prefers the
-- vehicle's own indoor camera and degrades to an opposite-side fallback.
Tuning.INSPECT_VIEWS = {
    side = {
        name = "side",
        offset = function(side) return {side * 2.2, 0.4, -0.5} end,
        target = {0, 0, 0},
        fov = 50,
        source = "profile:side"
    },
    front = {
        name = "front",
        offset = function(side) return {0, 0.4, 2.5} end,
        target = {0, 0, 0},
        fov = 50,
        source = "profile:front"
    },
    driver = {
        name = "driver",
        offset = function(side) return {-side * 0.65, 0.9, -0.1} end,
        target = {0, 0.35, 0},
        fov = 68,
        source = "fallback:offset"
    }
}
Tuning.INSPECT_VIEW_ORDER = {"side", "front", "driver"}
Tuning.DRIVER_HEAD_OFFSET = {0, 1.2, 0}

Tuning.TARGETS = {
    {name = "rootOffset", kind = "translation", node = "root", attr = "rootOffset"},
    {name = "characterRotation", kind = "rotation", node = "character", attr = "characterRotation"},
    {name = "cameraOffset", kind = "translation", node = "camera", attr = "cameraOffset"},
    {name = "cameraRotation", kind = "rotation", node = "camera", attr = "cameraRotation"}
}

local IK_CHAINS = {
    {chain = "leftArm", attr = "ikLeftArm"},
    {chain = "rightArm", attr = "ikRightArm"},
    {chain = "leftFoot", attr = "ikLeftFoot"},
    {chain = "rightFoot", attr = "ikRightFoot"}
}

for _, chainDef in ipairs(IK_CHAINS) do
    table.insert(Tuning.TARGETS, {
        name = chainDef.attr .. "Offset",
        kind = "translation",
        chain = chainDef.chain,
        attr = chainDef.attr .. "Offset",
        ikField = "offset"
    })
    table.insert(Tuning.TARGETS, {
        name = chainDef.attr .. "Rotation",
        kind = "rotation",
        chain = chainDef.chain,
        attr = chainDef.attr .. "Rotation",
        ikField = "rotation"
    })
end

local TARGET_BY_NAME = {}
for index, def in ipairs(Tuning.TARGETS) do
    TARGET_BY_NAME[def.name:lower()] = {index = index, def = def}
end

Tuning.TRANSLATION_STEP_FINE = 0.01
Tuning.TRANSLATION_STEP_COARSE = 0.05
Tuning.ROTATION_STEP_FINE = 1
Tuning.ROTATION_STEP_COARSE = 5

Tuning.session = nil
Tuning.inspect = nil
Tuning.registerWarned = false
Tuning.ikRefreshWarned = false

---Find a target definition by config attribute name (case-insensitive).
-- @param string name
-- @return integer|nil index, table|nil def
function Tuning.findTargetByName(name)
    if name == nil then
        return nil, nil
    end
    local item = TARGET_BY_NAME[tostring(name):lower()]
    if item == nil then
        return nil, nil
    end
    return item.index, item.def
end

local function getRigNode(rig, def)
    if rig == nil then
        return nil
    end
    if def.chain ~= nil then
        local target = rig.targetMappings ~= nil and rig.targetMappings[def.chain] or nil
        return target ~= nil and target.node or nil
    end
    return rig.nodes ~= nil and rig.nodes[def.node] or nil
end

local function getVehicleLabel(vehicle)
    local filename = vehicle ~= nil and vehicle.configFileName or "unknown"
    filename = tostring(filename):gsub("\\", "/")
    return filename:match("([^/]+)$") or filename
end
Tuning.getVehicleLabel = getVehicleLabel

local function getEntryValue(entry)
    return addVector(entry.baseAttr, entry.accum)
end

local function getEntryString(entry)
    return formatVector(getEntryValue(entry))
end

---Find the VehicleCharacter object associated with a rig seat.
-- @param table vehicle
-- @param integer|nil rigIndex 1-based seat index
-- @return table|nil vehicleCharacter
function Tuning.findVehicleCharacter(vehicle, rigIndex)
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    local seats = spec ~= nil and spec.passengerSeats or nil
    if seats == nil then
        return nil
    end
    local seat = rigIndex ~= nil and seats[rigIndex] or nil
    return seat ~= nil and seat.vehicleCharacter or nil
end

---Find the VehicleCamera object associated with a rig's passenger camera node.
-- @param table vehicle
-- @param table rig
-- @param integer|nil rigIndex 1-based seat index
-- @return table|nil camera
function Tuning.findPassengerCamera(vehicle, rig, rigIndex)
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    local seats = spec ~= nil and spec.passengerSeats or nil
    local targetNode = rig ~= nil and rig.nodes ~= nil and rig.nodes.camera or nil
    if seats == nil or targetNode == nil then
        return nil
    end

    local seat = rigIndex ~= nil and seats[rigIndex] or nil
    if seat ~= nil and seat.cameras ~= nil then
        for _, camera in ipairs(seat.cameras) do
            if camera ~= nil and camera.cameraNode == targetNode then
                return camera
            end
        end
    end

    for _, candidateSeat in ipairs(seats) do
        if candidateSeat.cameras ~= nil then
            for _, camera in ipairs(candidateSeat.cameras) do
                if camera ~= nil and camera.cameraNode == targetNode then
                    return camera
                end
            end
        end
    end

    return nil
end

local function syncVehicleCameraOffset(camera, x, y, z)
    if camera == nil then
        return
    end
    local length = math.sqrt(x * x + y * y + z * z)
    if length > 0.00001 then
        local inv = 1 / length
        camera.transDirX, camera.transDirY, camera.transDirZ = x * inv, y * inv, z * inv
    else
        camera.transDirX, camera.transDirY, camera.transDirZ = 0, 0, 1
    end
    camera.origTransX, camera.origTransY, camera.origTransZ = x, y, z
    camera.transX, camera.transY, camera.transZ = x, y, z
    camera.zoom = length
    camera.zoomTarget = length
    camera.zoomDefault = length
    camera.zoomLimitedTarget = -1

    local positionNode = camera.cameraPositionNode or camera.cameraNode
    if positionNode ~= nil and entityExists(positionNode) then
        setTranslation(positionNode, x, y, z)
    end
end

local function syncVehicleCameraRotation(camera, rx, ry, rz)
    if camera == nil then
        return
    end
    camera.origRotX, camera.origRotY, camera.origRotZ = rx, ry, rz
    camera.rotX, camera.rotY, camera.rotZ = rx, ry, rz

    local rotationNode = camera.rotateNode or camera.cameraPositionNode or camera.cameraNode
    if rotationNode ~= nil and entityExists(rotationNode) then
        setRotation(rotationNode, rx, ry, rz)
    end
end

---Capture baseline node state and config-attribute values for one rig.
-- @param table rig
-- @param table|nil vehicle
-- @param integer|nil rigIndex
-- @return table state
function Tuning.captureRigState(rig, vehicle, rigIndex)
    local state = {
        targets = {},
        rig = rig,
        vehicleCharacter = Tuning.findVehicleCharacter(vehicle, rigIndex),
        vehicleCamera = Tuning.findPassengerCamera(vehicle, rig, rigIndex)
    }
    local seatConfig = rig ~= nil and rig.seatConfig or {}

    for _, def in ipairs(Tuning.TARGETS) do
        local node = getRigNode(rig, def)
        if node ~= nil and entityExists(node) then
            local entry = {
                def = def,
                node = node,
                state = state,
                vehicleCamera = state.vehicleCamera
            }

            if def.kind == "translation" then
                local x, y, z = getTranslation(node)
                entry.baseNode = {x, y, z}
            else
                local x, y, z = getRotation(node)
                entry.baseNode = {x, y, z}
            end

            local baseAttr = nil
            local templateDefault = nil
            if def.ikField ~= nil then
                local effective = rig.ikEffective ~= nil and rig.ikEffective[def.chain] or nil
                baseAttr = effective ~= nil and effective[def.ikField] or nil
                local defaults = rig.ikDefaults ~= nil and rig.ikDefaults[def.chain] or nil
                templateDefault = defaults ~= nil and defaults[def.ikField] or nil
                if templateDefault ~= nil then
                    templateDefault = copyVector(templateDefault)
                end
            else
                baseAttr = seatConfig[def.attr]
            end

            entry.baseAttr = copyVector(baseAttr or {0, 0, 0})
            entry.templateDefault = templateDefault
            entry.accum = {0, 0, 0}

            state.targets[def.name] = entry
        end
    end

    return state
end

---Refresh a VehicleCharacter's IK chains after its target nodes moved.
-- The debug preview seat is not marked isUsed, so EnterablePassenger does not
-- call VehicleCharacter:update() on it each frame; applyState must push IK
-- target changes through explicitly.
-- @param table|nil vehicleCharacter
local function refreshVehicleCharacterIK(vehicleCharacter)
    if vehicleCharacter == nil or g_dedicatedServer ~= nil then
        return
    end
    if vehicleCharacter.playerModel == nil then
        return
    end
    local ok, err = UP.safeCall(function()
        if type(vehicleCharacter.setIKChainTargets) == "function"
            and type(vehicleCharacter.getIKChainTargets) == "function" then
            local targets = vehicleCharacter:getIKChainTargets()
            if targets ~= nil then
                vehicleCharacter:setIKChainTargets(targets, true)
            end
        elseif type(vehicleCharacter.setDirty) == "function" then
            vehicleCharacter:setDirty(true)
        end
        if type(vehicleCharacter.updateIKChains) == "function" then
            vehicleCharacter:updateIKChains()
        end
    end)
    if not ok and not Tuning.ikRefreshWarned and UP.warn ~= nil then
        Tuning.ikRefreshWarned = true
        UP.warn("IK refresh failed: " .. tostring(err))
    end
end

---Apply accumulated config-space deltas to a target's rig node.
-- @param table entry
function Tuning.applyState(entry)
    if entry == nil or entry.node == nil or not entityExists(entry.node) then
        return
    end
    local def = entry.def
    local base = entry.baseNode

    if def.kind == "translation" then
        local x = base[1] + entry.accum[1]
        local y = base[2] + entry.accum[2]
        local z = base[3] + entry.accum[3]
        if def.ikField == "offset" then
            local value = addVector(entry.baseAttr, entry.accum)
            x, y, z = value[1], value[2], value[3]
        end
        setTranslation(entry.node, x, y, z)
        if def.node == "camera" then
            syncVehicleCameraOffset(entry.vehicleCamera, x, y, z)
        end
        if def.ikField ~= nil or def.node == "character" then
            refreshVehicleCharacterIK(entry.state ~= nil and entry.state.vehicleCharacter or nil)
        end
    else
        local rx = base[1] + math.rad(entry.accum[1])
        local ry = base[2] + math.rad(entry.accum[2])
        local rz = base[3] + math.rad(entry.accum[3])
        setRotation(entry.node, rx, ry, rz)
        if def.node == "camera" then
            syncVehicleCameraRotation(entry.vehicleCamera, rx, ry, rz)
        end
        if def.ikField ~= nil or def.node == "character" then
            refreshVehicleCharacterIK(entry.state ~= nil and entry.state.vehicleCharacter or nil)
        end
    end
end

local function getSessionRig(session)
    if session == nil or session.rigs == nil then
        return nil
    end
    return session.rigs[session.rigIndex or 1]
end

local function getSessionState(session)
    if session == nil or session.rigStates == nil then
        return nil
    end
    return session.rigStates[session.rigIndex or 1]
end

---Find the occupied injected vehicle, else the nearest injected vehicle within 20 m.
-- @return table|nil vehicle, table|nil record
function Tuning.findBindingVehicle()
    if g_localPlayer == nil or UP.SeatInjector == nil then
        return nil, nil
    end

    local currentVehicle = g_localPlayer:getCurrentVehicle()
    if currentVehicle ~= nil then
        local record = UP.SeatInjector.injectedVehicles[currentVehicle]
        if type(record) == "table" and record.rigs ~= nil and #record.rigs > 0 then
            return currentVehicle, record
        end
    end

    local playerNode = g_localPlayer.rootNode
    if playerNode == nil or not entityExists(playerNode) then
        return nil, nil
    end
    local px, py, pz = getWorldTranslation(playerNode)

    local bestVehicle = nil
    local bestRecord = nil
    local bestDistance = 20.0

    for vehicle, record in pairs(UP.SeatInjector.injectedVehicles) do
        if vehicle ~= nil and type(record) == "table" and record.rigs ~= nil and #record.rigs > 0 then
            local rig = record.rigs[1]
            local rootNode = rig ~= nil and rig.nodes ~= nil and rig.nodes.root or nil
            if rootNode ~= nil and entityExists(rootNode) then
                local vx, vy, vz = getWorldTranslation(rootNode)
                local dx, dy, dz = vx - px, vy - py, vz - pz
                local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
                if distance <= bestDistance then
                    bestDistance = distance
                    bestVehicle = vehicle
                    bestRecord = record
                end
            end
        end
    end

    return bestVehicle, bestRecord
end

---Bind a tuning session to a vehicle/record pair.
-- @param table vehicle
-- @param table record injection registry record
-- @param integer|nil rigIndex 1-based seat rig index
-- @return boolean ok, string message
function Tuning.bind(vehicle, record, rigIndex)
    if vehicle == nil or record == nil or record.rigs == nil or #record.rigs == 0 then
        return false, "no injected rig to bind"
    end

    local selected = rigIndex or 1
    if selected < 1 or selected > #record.rigs then
        return false, string.format("seat index %d out of range (1..%d)", selected, #record.rigs)
    end

    local rigStates = {}
    for i, rig in ipairs(record.rigs) do
        rigStates[i] = Tuning.captureRigState(rig, vehicle, i)
    end

    Tuning.session = {
        vehicle = vehicle,
        record = record,
        entry = record.entry or (UP.Config ~= nil and UP.Config.findEntry(vehicle) or nil),
        rigs = record.rigs,
        rigStates = rigStates,
        rigIndex = selected,
        targetIndex = 1
    }

    return true, string.format("TUNE session bound: %s (%d rig(s), seat %d, mode=%s)",
        getVehicleLabel(vehicle), #record.rigs, selected, Tuning.TARGETS[1].name)
end

---Start (or rebind) a tuning session.
-- @param integer|nil rigIndex Optional 1-based seat rig index
-- @return boolean ok, string message
function Tuning.start(rigIndex)
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    if UP.SeatInjector == nil then
        return false, "SeatInjector unavailable"
    end
    if UP.Config ~= nil and UP.Config.ensureLoaded ~= nil then
        UP.safeCall(UP.Config.ensureLoaded, UP.modDir or "")
    end

    local vehicle, record = Tuning.findBindingVehicle()
    if vehicle == nil or record == nil then
        local message = "no injected vehicle occupied or within 20 m"
        if UP.warn ~= nil then
            UP.warn("TUNE " .. message)
        end
        return false, message
    end

    if Tuning.inspect ~= nil then
        Tuning.stopInspect()
    end

    local ok, message = Tuning.bind(vehicle, record, rigIndex)
    if ok and UP.log ~= nil then
        UP.log(message)
    elseif not ok and UP.warn ~= nil then
        UP.warn("TUNE " .. tostring(message))
    end
    return ok, message
end

---Stop the current tuning session (and inspect camera if active).
function Tuning.stop()
    if Tuning.inspect ~= nil then
        Tuning.stopInspect()
    end
    if Tuning.session ~= nil then
        Tuning.session = nil
        if UP.log ~= nil then
            UP.log("TUNE session ended")
        end
    end
end

---Ensure an active, still-valid tuning session exists.
-- @return boolean ok, string message
function Tuning.ensureSession()
    if Tuning.session ~= nil then
        local rig = getSessionRig(Tuning.session)
        local rootNode = rig ~= nil and rig.nodes ~= nil and rig.nodes.root or nil
        if rootNode ~= nil and entityExists(rootNode) then
            return true, "session active"
        end
        Tuning.stop()
    end
    return Tuning.start()
end

---Select a tuning target/mode by attribute name.
-- @param string name
-- @return boolean ok, string message
function Tuning.setTargetByName(name)
    local session = Tuning.session
    if session == nil then
        return false, "no active tuning session"
    end
    local index, def = Tuning.findTargetByName(name)
    if index == nil then
        return false, "unknown mode '" .. tostring(name) .. "'"
    end
    session.targetIndex = index
    if UP.log ~= nil then
        UP.log("TUNE mode: " .. def.name)
    end
    return true, def.name
end

---Add a config-attribute-space delta to a named target.
-- @param string attrName
-- @param number dx
-- @param number dy
-- @param number dz
-- @return boolean ok, string message
function Tuning.nudgeAttr(attrName, dx, dy, dz)
    local session = Tuning.session
    if session == nil then
        return false, "no active tuning session"
    end
    local index, def = Tuning.findTargetByName(attrName)
    if def == nil then
        return false, "unknown mode '" .. tostring(attrName) .. "'"
    end
    local state = getSessionState(session)
    local entry = state ~= nil and state.targets[def.name] or nil
    if entry == nil then
        return false, "mode '" .. def.name .. "' is not available on this rig"
    end

    entry.accum[1] = entry.accum[1] + dx
    entry.accum[2] = entry.accum[2] + dy
    entry.accum[3] = entry.accum[3] + dz
    Tuning.applyState(entry)

    local message = string.format('%s="%s"', def.name, getEntryString(entry))
    if UP.log ~= nil then
        UP.log("TUNE nudge " .. message)
    end
    return true, message
end

---Set a named target to absolute config-attribute-space values.
-- @param string attrName
-- @param number x
-- @param number y
-- @param number z
-- @return boolean ok, string message
function Tuning.setAttr(attrName, x, y, z)
    local session = Tuning.session
    if session == nil then
        return false, "no active tuning session"
    end
    local index, def = Tuning.findTargetByName(attrName)
    if def == nil then
        return false, "unknown mode '" .. tostring(attrName) .. "'"
    end
    local state = getSessionState(session)
    local entry = state ~= nil and state.targets[def.name] or nil
    if entry == nil then
        return false, "mode '" .. def.name .. "' is not available on this rig"
    end

    entry.accum = subVector({x, y, z}, entry.baseAttr)
    Tuning.applyState(entry)

    local message = string.format('%s="%s"', def.name, getEntryString(entry))
    if UP.log ~= nil then
        UP.log("TUNE set " .. message)
    end
    return true, message
end

local function buildDumpLine(vehicle, rig, state, seatIndex)
    local parts = {}
    local function addAttr(name, value)
        table.insert(parts, string.format('%s="%s"', name, value))
    end

    for _, def in ipairs(Tuning.TARGETS) do
        local entry = state.targets[def.name]
        if entry ~= nil then
            local value = getEntryValue(entry)
            if def.ikField ~= nil then
                local defaultValue = entry.templateDefault or {0, 0, 0}
                if vectorsDiffer(value, defaultValue) then
                    addAttr(def.name, formatVector(value))
                end
            else
                addAttr(def.name, formatVector(value))
            end
        end
    end

    return string.format("TUNE DONE %s seat %d: %s",
        getVehicleLabel(vehicle), seatIndex, table.concat(parts, " "))
end

---Log one TUNE DONE line per seat of the active session vehicle.
-- @return boolean ok, string message
function Tuning.printDump()
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    local ok, message = Tuning.ensureSession()
    if not ok then
        return false, message
    end

    local session = Tuning.session
    local lines = {}
    for i, rig in ipairs(session.rigs) do
        local state = session.rigStates[i]
        if state ~= nil then
            local line = buildDumpLine(session.vehicle, rig, state, i)
            table.insert(lines, line)
            if UP.log ~= nil then
                UP.log(line)
            end
        end
    end
    return true, table.concat(lines, "\n")
end

local function worldToComponentLocal(node, componentRoot)
    if not isLiveNode(node) or not isLiveNode(componentRoot) then
        return nil
    end
    local ok, lx, ly, lz = UP.safeCall(localToLocal, node, componentRoot, 0, 0, 0)
    if ok and lx ~= nil and ly ~= nil and lz ~= nil then
        return {lx, ly, lz}
    end
    return nil
end

local function resolveMappingNode(vehicle, mappingId)
    if vehicle == nil or mappingId == nil then
        return nil
    end
    if UP.RigBuilder ~= nil and type(UP.RigBuilder.resolveMapping) == "function" then
        local ok, node = UP.safeCall(UP.RigBuilder.resolveMapping, vehicle, mappingId)
        if ok and isLiveNode(node) then
            return node
        end
    end
    local mappings = vehicle.i3dMappings
    local mapping = type(mappings) == "table" and mappings[mappingId] or nil
    if type(mapping) == "table" then
        mapping = mapping.nodeId
    end
    if isLiveNode(mapping) then
        return mapping
    end
    return nil
end

local function findDriverEyeLocal(vehicle, rig, componentRoot, seatNode)
    -- 1) Live enterable camera nodes (prefer an indoor/isInside camera).
    local spec = vehicle ~= nil and vehicle.spec_enterable or nil
    local cameras = spec ~= nil and spec.cameras or nil
    if type(cameras) == "table" then
        for pass = 1, 2 do
            for index, camera in ipairs(cameras) do
                if camera ~= nil and ((pass == 1 and camera.isInside == true)
                    or (pass == 2 and camera.isInside ~= true)) then
                    local node = camera.cameraPositionNode or camera.cameraNode or camera.node
                    local localPos = worldToComponentLocal(node, componentRoot)
                    if localPos ~= nil then
                        local kind = camera.isInside == true and "indoor" or "camera"
                        return localPos, string.format("spec_enterable.cameras[%d]:%s", index, kind)
                    end
                end
            end
        end
    end

    -- 2) Named vehicle i3dMappings for indoor driver cameras.
    for _, mappingId in ipairs({"indoorCamera1", "indoorCamera", "indoorCamera2"}) do
        local node = resolveMappingNode(vehicle, mappingId)
        local localPos = worldToComponentLocal(node, componentRoot)
        if localPos ~= nil then
            return localPos, "i3dMappings:" .. mappingId
        end
    end

    -- 3) Driver character anchor mapping (playerSkin or configured override)
    -- plus an eye/head offset.
    local driverMapping = rig ~= nil and rig.seatConfig ~= nil
        and rig.seatConfig.driverMapping or "playerSkin"
    local driverAnchor = resolveMappingNode(vehicle, driverMapping)
    local anchorLocal = worldToComponentLocal(driverAnchor, componentRoot)
    if anchorLocal ~= nil then
        local head = Tuning.DRIVER_HEAD_OFFSET
        return {anchorLocal[1] + head[1], anchorLocal[2] + head[2], anchorLocal[3] + head[3]},
            "i3dMappings:" .. tostring(driverMapping) .. "+head"
    end
    return nil, nil
end

---Resolve a named inspect-camera view to concrete component-root-local framing.
-- @param string viewName "side" | "front" | "driver"
-- @param table vehicle
-- @param table rig
-- @return table|nil resolved, string|nil error
function Tuning.resolveInspectView(viewName, vehicle, rig)
    local name = tostring(viewName or "side"):lower()
    local profile = Tuning.INSPECT_VIEWS[name]
    if profile == nil then
        return nil, "unknown inspect view '" .. tostring(viewName) .. "'"
    end
    local componentRoot = vehicle ~= nil and vehicle.components ~= nil
        and vehicle.components[1] ~= nil and vehicle.components[1].node or nil
    local seatNode = rig ~= nil and rig.nodes ~= nil and rig.nodes.root or nil
    if not isLiveNode(componentRoot) or not isLiveNode(seatNode) then
        return nil, "missing vehicle/rig nodes for inspect view"
    end

    local sx, sy, sz = localToLocal(seatNode, componentRoot, 0, 0, 0)
    local side = sx >= 0 and 1 or -1
    local resolved = {
        name = name,
        componentRoot = componentRoot,
        seatNode = seatNode,
        rig = rig,
        vehicle = vehicle,
        side = side,
        seatLocal = {sx, sy, sz},
        offset = copyVector(profile.offset(side)),
        targetOffset = copyVector(profile.target or {0, 0, 0}),
        fov = profile.fov,
        source = profile.source,
        absoluteLocal = nil
    }

    if name == "driver" then
        local driverLocal, source = findDriverEyeLocal(vehicle, rig, componentRoot, seatNode)
        if driverLocal ~= nil then
            resolved.absoluteLocal = driverLocal
            resolved.source = source
        end
    end
    return resolved
end

local function getInspectCameraLocal(inspect)
    local sx, sy, sz = localToLocal(inspect.seatNode, inspect.componentRoot, 0, 0, 0)
    local seatLocal = {sx, sy, sz}
    inspect.seatLocal = seatLocal
    local offset = inspect.offset or {0, 0, 0}
    if inspect.absoluteLocal ~= nil then
        return inspect.absoluteLocal, seatLocal
    end
    return {
        seatLocal[1] + offset[1],
        seatLocal[2] + offset[2],
        seatLocal[3] + offset[3]
    }, seatLocal
end

local function getInspectTargetWorld(inspect, seatLocal)
    local targetOffset = inspect.targetOffset or {0, 0, 0}
    if (targetOffset[1] or 0) == 0 and (targetOffset[2] or 0) == 0
        and (targetOffset[3] or 0) == 0 then
        return getWorldTranslation(inspect.seatNode)
    end
    return localToWorld(inspect.componentRoot,
        seatLocal[1] + targetOffset[1],
        seatLocal[2] + targetOffset[2],
        seatLocal[3] + targetOffset[3])
end

local function updateInspectPose()
    local inspect = Tuning.inspect
    if inspect == nil then
        return
    end
    local camLocal, seatLocal = getInspectCameraLocal(inspect)
    local wx, wy, wz = localToWorld(inspect.componentRoot,
        camLocal[1], camLocal[2], camLocal[3])
    local tx, ty, tz = getInspectTargetWorld(inspect, seatLocal)
    -- GIANTS cameras look along local -Z: setWorldDirection expects the
    -- camera-minus-target vector (VehicleCamera / ScreenshotStudio convention).
    local dx, dy, dz = wx - tx, wy - ty, wz - tz
    local length = math.sqrt(dx * dx + dy * dy + dz * dz)
    if length > 0.0001 then
        dx, dy, dz = dx / length, dy / length, dz / length
    else
        dx, dy, dz = 0, 0, 1
    end
    setWorldTranslation(inspect.camera, wx, wy, wz)
    setWorldDirection(inspect.camera, dx, dy, dz, 0, 1, 0)
end
Tuning.updateInspectPose = updateInspectPose

local function getCameraNodeName(node)
    if node == nil then
        return "nil"
    end
    if type(getName) == "function" then
        local ok, name = UP.safeCall(getName, node)
        if ok and name ~= nil then
            return tostring(name)
        end
    end
    return tostring(node)
end

local function readActiveCameraNodes()
    local active = nil
    if g_cameraManager ~= nil and type(g_cameraManager.getActiveCamera) == "function" then
        local ok, result = UP.safeCall(g_cameraManager.getActiveCamera, g_cameraManager)
        if ok then
            active = result
        end
    end
    local rawActive = nil
    if type(getCamera) == "function" then
        local ok, result = UP.safeCall(getCamera)
        if ok then
            rawActive = result
        end
    end
    if active == nil then
        active = rawActive
    end
    local field = nil
    if g_cameraManager ~= nil then
        local ok, result = UP.safeCall(function()
            return g_cameraManager.activeCameraNode
        end)
        if ok then
            field = result
        end
    end
    return active, field, rawActive
end

local function isInspectCameraActive(camera, active, field, rawActive)
    return camera ~= nil and (active == camera or (field ~= nil and field == camera)
        or (rawActive ~= nil and rawActive == camera))
end

local function getActiveCameraName(camera, active, field, rawActive)
    if isInspectCameraActive(camera, active, field, rawActive) then
        return getCameraNodeName(camera)
    end
    if active ~= nil then
        return getCameraNodeName(active)
    end
    if field ~= nil then
        return getCameraNodeName(field)
    end
    if rawActive ~= nil then
        return getCameraNodeName(rawActive)
    end
    return "nil"
end

local function activateInspectCamera(camera)
    local active, field, rawActive = readActiveCameraNodes()
    if isInspectCameraActive(camera, active, field, rawActive) then
        return true, active, field, rawActive
    end
    if g_cameraManager ~= nil and type(g_cameraManager.setActiveCamera) == "function" then
        UP.safeCall(g_cameraManager.setActiveCamera, g_cameraManager, camera)
    end
    active, field, rawActive = readActiveCameraNodes()
    if isInspectCameraActive(camera, active, field, rawActive) then
        return true, active, field, rawActive
    end
    if type(setCamera) == "function" then
        UP.safeCall(setCamera, camera)
    end
    active, field, rawActive = readActiveCameraNodes()
    return isInspectCameraActive(camera, active, field, rawActive), active, field, rawActive
end

local function nodeExistsForCamera(node)
    if node == nil or node == 0 then
        return false
    end
    if type(entityExists) == "function" then
        local ok, exists = UP.safeCall(entityExists, node)
        return ok and exists == true
    end
    return true
end

local function deleteInspectCamera(camera)
    if camera ~= nil and nodeExistsForCamera(camera) then
        UP.safeCall(delete, camera)
    end
end

local function removeInspectCamera(inspect)
    if inspect == nil then
        return
    end
    if inspect.added and g_cameraManager ~= nil
        and type(g_cameraManager.removeCamera) == "function" then
        UP.safeCall(g_cameraManager.removeCamera, g_cameraManager, inspect.camera)
    end
    deleteInspectCamera(inspect.camera)
end

local function logInspectCameraActive(inspect, active, field, rawActive)
    local cx, cy, cz = getWorldTranslation(inspect.camera)
    local seatX, seatY, seatZ = getWorldTranslation(inspect.seatNode)
    local camLocal, seatLocal = getInspectCameraLocal(inspect)
    local targetX, targetY, targetZ = getInspectTargetWorld(inspect, seatLocal)
    local camPos = {cx, cy, cz}
    local seatPos = {seatX, seatY, seatZ}
    local dx, dy, dz = targetX - cx, targetY - cy, targetZ - cz
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    -- look = normalized target - camera (where the camera faces);
    -- dir = engine setWorldDirection argument (camera - target).
    local look = {0, 0, -1}
    local dir = {0, 0, 1}
    if dist > 0.0001 then
        look = {dx / dist, dy / dist, dz / dist}
        dir = {-dx / dist, -dy / dist, -dz / dist}
    end
    local activeName = getActiveCameraName(inspect.camera, active, field, rawActive)
    local expectedName = getCameraNodeName(inspect.camera)
    if UP.log ~= nil then
        UP.log(string.format(
            "TUNE inspect camera view=%s active=%s expected=%s ok=true linked=%s camPos=(%s) seatPos=(%s) dir=(%s) look=(%s) dist=%s source=%s fov=%s",
            tostring(inspect.view or "side"), activeName, expectedName,
            tostring(inspect.linked == true), formatVector(camPos),
            formatVector(seatPos), formatVector(dir), formatVector(look), formatNumber(dist),
            tostring(inspect.source or "?"), formatNumber(inspect.fov or 50)))
    end
    local targetOffset = inspect.targetOffset or {0, 0, 0}
    local expectedX = seatLocal[1] + (targetOffset[1] or 0)
    local expectedY = seatLocal[2] + (targetOffset[2] or 0)
    local expectedZ = seatLocal[3] + (targetOffset[3] or 0)
    local ex, ey, ez = camLocal[1] - expectedX, camLocal[2] - expectedY, camLocal[3] - expectedZ
    local expectedDist = math.sqrt(ex * ex + ey * ey + ez * ez)
    if math.abs(dist - expectedDist) > 0.3 and UP.warn ~= nil then
        UP.warn(string.format(
            "TUNE inspect camera distance mismatch dist=%s expected=%s (off by %s m)",
            formatNumber(dist), formatNumber(expectedDist), formatNumber(math.abs(dist - expectedDist))))
    end
end

local function refreshInspectInternal()
    local inspect = Tuning.inspect
    if inspect == nil then
        return false, "nil", false
    end
    local poseOk, poseErr = UP.safeCall(updateInspectPose)
    if not poseOk then
        if UP.warn ~= nil then
            UP.warn("TUNE inspect camera pose update failed: " .. tostring(poseErr))
        end
        return false, getCameraNodeName(inspect.camera), false
    end
    local active, field, rawActive = readActiveCameraNodes()
    if isInspectCameraActive(inspect.camera, active, field, rawActive) then
        return true, getActiveCameraName(inspect.camera, active, field, rawActive), false
    end
    local activeOk, activeAfter, fieldAfter, rawAfter = activateInspectCamera(inspect.camera)
    return activeOk, getActiveCameraName(inspect.camera, activeAfter, fieldAfter, rawAfter), true
end

---Per-frame inspect camera refresh: update pose and re-assert activation if lost.
-- @return boolean activeOk, string activeCameraName, boolean reasserted
function Tuning.refreshInspect()
    if g_dedicatedServer ~= nil then
        return false, "nil", false
    end
    return refreshInspectInternal()
end

local function applyInspectFov(camera, fov)
    if camera == nil or fov == nil then
        return
    end
    if type(setFovY) == "function" then
        UP.safeCall(setFovY, camera, math.rad(fov))
    end
end

local function applyResolvedInspectView(inspect, resolved)
    inspect.view = resolved.name
    inspect.viewDef = resolved
    inspect.rig = resolved.rig or inspect.rig
    inspect.offset = copyVector(resolved.offset)
    inspect.targetOffset = copyVector(resolved.targetOffset or {0, 0, 0})
    inspect.seatLocal = copyVector(resolved.seatLocal or {0, 0, 0})
    inspect.absoluteLocal = resolved.absoluteLocal ~= nil and copyVector(resolved.absoluteLocal) or nil
    inspect.fov = resolved.fov
    inspect.source = resolved.source
    applyInspectFov(inspect.camera, inspect.fov)
end

local function applyCustomInspectOffset(inspect, offset)
    inspect.view = "custom"
    inspect.viewDef = nil
    inspect.offset = copyVector(offset)
    inspect.targetOffset = {0, 0, 0}
    inspect.absoluteLocal = nil
    inspect.fov = 50
    inspect.source = "custom"
    local sx, sy, sz = localToLocal(inspect.seatNode, inspect.componentRoot, 0, 0, 0)
    inspect.seatLocal = {sx, sy, sz}
    applyInspectFov(inspect.camera, inspect.fov)
end

---Switch the active inspect camera to a named view (side/front/driver).
-- @param string viewName
-- @return boolean ok, string message
function Tuning.setInspectView(viewName)
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    if Tuning.inspect == nil then
        return Tuning.startInspect(nil, viewName)
    end
    local inspect = Tuning.inspect
    local resolved, err = Tuning.resolveInspectView(viewName, inspect.vehicle, inspect.rig)
    if resolved == nil then
        if UP.warn ~= nil then
            UP.warn("TUNE inspect view unavailable: " .. tostring(err))
        end
        return false, tostring(err or "unknown inspect view")
    end
    applyResolvedInspectView(inspect, resolved)
    local activeOk, activeName = refreshInspectInternal()
    if not activeOk then
        if UP.warn ~= nil then
            UP.warn(string.format("TUNE inspect view=%s could not be verified active (active=%s)",
                tostring(resolved.name), tostring(activeName)))
        end
        return false, "inspect camera not active"
    end
    local active, field, rawActive = readActiveCameraNodes()
    logInspectCameraActive(inspect, active, field, rawActive)
    return true, "inspect view=" .. tostring(resolved.name)
end

---Start the deterministic inspect camera.
-- @param table|nil offset Optional vehicle-local offset from the seat anchor
-- @param string|nil viewName Optional named view (side/front/driver)
-- @return boolean ok, string message
function Tuning.startInspect(offset, viewName)
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    local ok, message = Tuning.ensureSession()
    if not ok then
        return false, message
    end

    if Tuning.inspect ~= nil then
        local inspect = Tuning.inspect
        if offset ~= nil then
            applyCustomInspectOffset(inspect, offset)
        elseif viewName ~= nil then
            local resolved, err = Tuning.resolveInspectView(viewName, inspect.vehicle, inspect.rig)
            if resolved == nil then
                if UP.warn ~= nil then
                    UP.warn("TUNE inspect view unavailable: " .. tostring(err))
                end
                return false, tostring(err or "unknown inspect view")
            end
            applyResolvedInspectView(inspect, resolved)
        end
        local activeOk, activeName = refreshInspectInternal()
        if activeOk then
            local active, field, rawActive = readActiveCameraNodes()
            logInspectCameraActive(inspect, active, field, rawActive)
            return true, "inspect camera active"
        end
        if UP.warn ~= nil then
            UP.warn(string.format("TUNE inspect camera could not be verified active (active=%s)", tostring(activeName)))
        end
        Tuning.stopInspect()
        return false, "inspect camera could not be verified active"
    end

    local session = Tuning.session
    local rig = getSessionRig(session)
    local vehicle = session.vehicle
    local componentRoot = vehicle.components ~= nil and vehicle.components[1] ~= nil and vehicle.components[1].node or nil
    local seatNode = rig ~= nil and rig.nodes ~= nil and rig.nodes.root or nil
    if componentRoot == nil or seatNode == nil
        or not entityExists(componentRoot) or not entityExists(seatNode) then
        return false, "missing vehicle/rig nodes for inspect camera"
    end

    local resolved = nil
    if offset == nil then
        local resolveErr = nil
        resolved, resolveErr = Tuning.resolveInspectView(viewName or "side", vehicle, rig)
        if resolved == nil then
            return false, tostring(resolveErr or "unknown inspect view")
        end
    end
    local initialFov = resolved ~= nil and resolved.fov or 50

    local camera = createCamera("up_inspect_camera", math.rad(initialFov), 0.1, 5000)
    if camera == nil or camera == 0 then
        return false, "could not create inspect camera"
    end

    -- Link directly under the scene root (ScreenshotStudio pattern): a bare
    -- createCamera node is not renderable, and an unlinked intermediate base
    -- node leaves the camera an orphan.
    local sceneRoot = nil
    if type(getRootNode) == "function" then
        local rootOk, rootNode = UP.safeCall(getRootNode)
        if rootOk then
            sceneRoot = rootNode
        end
    end
    if sceneRoot == nil or sceneRoot == 0 then
        deleteInspectCamera(camera)
        return false, "could not link inspect camera to scene root"
    end
    local linkOk, linkErr = UP.safeCall(link, sceneRoot, camera)
    local linked = false
    local linkedParent = nil
    if linkOk then
        local parentOk, parent = UP.safeCall(getParent, camera)
        linked = parentOk and parent == sceneRoot
        linkedParent = parentOk and parent or nil
    end
    if not linked then
        if UP.warn ~= nil then
            UP.warn(string.format("TUNE inspect camera link verification failed (linkOk=%s parent=%s err=%s)",
                tostring(linkOk), tostring(linkedParent), tostring(linkErr)))
        end
        deleteInspectCamera(camera)
        return false, "inspect camera could not be linked to scene root"
    end
    if type(setFastShadowUpdate) == "function" then
        UP.safeCall(setFastShadowUpdate, camera, true)
    end

    local previous, previousField, previousRaw = readActiveCameraNodes()
    if previous == nil then
        previous = previousField
    end
    if previous == nil then
        previous = previousRaw
    end

    local added = false
    if g_cameraManager ~= nil and type(g_cameraManager.addCamera) == "function" then
        local addCallOk, addResult = UP.safeCall(g_cameraManager.addCamera,
            g_cameraManager, camera, nil, false, false, nil)
        added = addCallOk and addResult ~= false
        if not added and UP.warn ~= nil then
            UP.warn(string.format("TUNE inspect camera addCamera failed (callOk=%s result=%s)",
                tostring(addCallOk), tostring(addResult)))
        end
    end

    local sx, sy, sz = localToLocal(seatNode, componentRoot, 0, 0, 0)
    local inspect = {
        camera = camera,
        linked = linked,
        previous = previous,
        added = added,
        componentRoot = componentRoot,
        seatNode = seatNode,
        vehicle = vehicle,
        rig = rig,
        seatLocal = {sx, sy, sz}
    }
    if resolved ~= nil then
        applyResolvedInspectView(inspect, resolved)
    else
        inspect.camera = camera
        applyCustomInspectOffset(inspect, offset)
    end
    Tuning.inspect = inspect
    local poseOk, poseErr = UP.safeCall(updateInspectPose)
    if not poseOk then
        Tuning.inspect = nil
        removeInspectCamera(inspect)
        if UP.warn ~= nil then
            UP.warn("TUNE inspect camera pose update failed: " .. tostring(poseErr))
        end
        return false, "inspect camera could not be verified active"
    end

    local activeOk, active, field, rawActive = activateInspectCamera(camera)
    if not activeOk then
        local activeName = getActiveCameraName(camera, active, field, rawActive)
        local expectedName = getCameraNodeName(camera)
        Tuning.inspect = nil
        removeInspectCamera(inspect)
        if UP.warn ~= nil then
            UP.warn(string.format(
                "TUNE inspect camera could not be verified active (active=%s expected=%s)",
                activeName, expectedName))
        end
        return false, "inspect camera could not be verified active"
    end

    logInspectCameraActive(inspect, active, field, rawActive)
    return true, "inspect camera on"
end

---Stop and delete the inspect camera.
-- @return boolean ok, string message
function Tuning.stopInspect()
    local inspect = Tuning.inspect
    if inspect == nil then
        return false, "inspect camera not active"
    end

    local camera = inspect.camera
    local active, field, rawActive = readActiveCameraNodes()
    if isInspectCameraActive(camera, active, field, rawActive)
        and inspect.previous ~= nil and inspect.previous ~= 0
        and nodeExistsForCamera(inspect.previous) then
        if g_cameraManager ~= nil and type(g_cameraManager.setActiveCamera) == "function" then
            UP.safeCall(g_cameraManager.setActiveCamera, g_cameraManager, inspect.previous)
        end
        local restored, restoredField, restoredRaw = readActiveCameraNodes()
        if not isInspectCameraActive(inspect.previous, restored, restoredField, restoredRaw)
            and type(setCamera) == "function" then
            UP.safeCall(setCamera, inspect.previous)
        end
    end

    removeInspectCamera(inspect)
    Tuning.inspect = nil
    if UP.log ~= nil then
        UP.log("TUNE inspect camera off")
    end
    return true, "inspect camera off"
end

---Toggle the inspect camera.
-- @return boolean ok, string message
function Tuning.toggleInspect()
    if Tuning.inspect ~= nil then
        return Tuning.stopInspect()
    end
    return Tuning.startInspect()
end

-- Console command callbacks -------------------------------------------------

function Tuning:consoleCommandStart(seatIndex)
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, message = Tuning.start(tonumber(seatIndex))
    return message
end

function Tuning:consoleCommandTarget(name)
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, message = Tuning.ensureSession()
    if not ok then
        return message
    end
    local targetOk, targetMessage = Tuning.setTargetByName(name)
    if not targetOk then
        local names = {}
        for _, def in ipairs(Tuning.TARGETS) do
            table.insert(names, def.name)
        end
        return targetMessage .. " (valid: " .. table.concat(names, ", ") .. ")"
    end
    return "mode=" .. targetMessage
end

function Tuning:consoleCommandSet(attr, x, y, z)
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, message = Tuning.ensureSession()
    if not ok then
        return message
    end
    local index, def = Tuning.findTargetByName(attr)
    if def == nil then
        return "unknown mode '" .. tostring(attr) .. "'"
    end
    local xv, yv, zv = tonumber(x), tonumber(y), tonumber(z)
    if xv == nil or yv == nil or zv == nil then
        return "usage: upTuneSet <mode> <x> <y> <z>"
    end
    local setOk, setMessage = Tuning.setAttr(def.name, xv, yv, zv)
    return setMessage
end

function Tuning:consoleCommandNudge(attr, dx, dy, dz)
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, message = Tuning.ensureSession()
    if not ok then
        return message
    end
    local index, def = Tuning.findTargetByName(attr)
    if def == nil then
        return "unknown mode '" .. tostring(attr) .. "'"
    end
    local dxv, dyv, dzv = tonumber(dx), tonumber(dy), tonumber(dz)
    if dxv == nil or dyv == nil or dzv == nil then
        return "usage: upTuneNudge <mode> <dx> <dy> <dz>"
    end
    local nudgeOk, nudgeMessage = Tuning.nudgeAttr(def.name, dxv, dyv, dzv)
    return nudgeMessage
end

function Tuning:consoleCommandPrint()
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, message = Tuning.printDump()
    return message
end

function Tuning:consoleCommandDone()
    return Tuning:consoleCommandPrint()
end

function Tuning:consoleCommandInspect(arg1, arg2, arg3, arg4)
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, message = Tuning.ensureSession()
    if not ok then
        return message
    end

    local mode = nil
    local offset = nil
    if arg1 == "on" or arg1 == "off" or arg1 == "toggle" then
        mode = arg1
        if arg2 ~= nil and arg3 ~= nil and arg4 ~= nil then
            local x, y, z = tonumber(arg2), tonumber(arg3), tonumber(arg4)
            if x ~= nil and y ~= nil and z ~= nil then
                offset = {x, y, z}
            end
        end
    elseif arg1 ~= nil then
        local x, y, z = tonumber(arg1), tonumber(arg2), tonumber(arg3)
        if x ~= nil and y ~= nil and z ~= nil then
            mode = "on"
            offset = {x, y, z}
        else
            return "usage: upTuneInspect [on|off|toggle] [x] [y] [z]"
        end
    else
        mode = "toggle"
    end

    if mode == "on" then
        local startOk, startMessage = Tuning.startInspect(offset)
        return startMessage
    elseif mode == "off" then
        local stopOk, stopMessage = Tuning.stopInspect()
        return stopMessage
    end

    if Tuning.inspect ~= nil then
        local stopOk, stopMessage = Tuning.stopInspect()
        return stopMessage
    end
    local startOk, startMessage = Tuning.startInspect(offset)
    return startMessage
end

-- Registration --------------------------------------------------------------

if g_dedicatedServer == nil then
    if addConsoleCommand ~= nil then
        local commands = {
            {"upTuneStart", "Bind live seat tuning to the occupied or nearest injected vehicle", "consoleCommandStart", "seatIndex[optional]"},
            {"upTuneTarget", "Select a live tuning mode by attribute name", "consoleCommandTarget", "attr"},
            {"upTuneSet", "Set a live tuning attribute to absolute config-space values", "consoleCommandSet", "attr; x; y; z"},
            {"upTuneNudge", "Nudge a live tuning attribute by config-space deltas", "consoleCommandNudge", "attr; dx; dy; dz"},
            {"upTunePrint", "Log the current TUNE DONE attribute line(s)", "consoleCommandPrint"},
            {"upTuneDone", "Log the current TUNE DONE attribute line(s)", "consoleCommandDone"},
            {"upTuneInspect", "Toggle the deterministic inspect camera", "consoleCommandInspect", "[on|off|toggle]; [x]; [y]; [z]"}
        }
        for _, command in ipairs(commands) do
            local ok, err
            if command[4] ~= nil then
                ok, err = UP.safeCall(addConsoleCommand, command[1], command[2], command[3], Tuning, command[4])
            else
                ok, err = UP.safeCall(addConsoleCommand, command[1], command[2], command[3], Tuning)
            end
            if not ok and not Tuning.registerWarned and UP.warn ~= nil then
                Tuning.registerWarned = true
                UP.warn("could not register tuning console commands: " .. tostring(err))
            end
        end
    end
elseif UP.log ~= nil then
    UP.log("dedicated server detected; tuning harness disabled")
end
