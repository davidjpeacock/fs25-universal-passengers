--[[
    FS25 Universal Passengers
    Tuning: live seat tuning harness (console commands + hotkeys + dump).

    All tuning writes only local scene-graph state on runtime-created rig nodes;
    nothing is persisted or synced. The shipped config/vehicles.xml remains the
    single deterministic source. Every entry point is pcall-guarded and a no-op
    on dedicated servers.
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

local AXIS_NAMES = {"X", "Y", "Z"}

local function isLiveNode(node)
    if node == nil or node == 0 then
        return false
    end
    if type(entityExists) == "function" then
        local ok, exists = pcall(entityExists, node)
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

local ACTIONS = {
    TOGGLE = "UP_TUNE_TOGGLE",
    DONE = "UP_TUNE_DONE",
    MODE = "UP_TUNE_MODE",
    AXIS = "UP_TUNE_AXIS",
    STEP = "UP_TUNE_STEP",
    DOWN = "UP_TUNE_DOWN",
    UP = "UP_TUNE_UP",
    SCALE_METHOD = "UP_SCALE_METHOD",
    COMBINE_MEMBER = "UP_COMBINE_MEMBER",
    PROBE_VIEWS = "UP_PROBE_VIEWS"
}
Tuning.ACTIONS = ACTIONS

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

table.insert(Tuning.TARGETS, {
    name = "characterScale",
    kind = "scale",
    node = "character",
    attr = "characterScale"
})

local TARGET_BY_NAME = {}
for index, def in ipairs(Tuning.TARGETS) do
    TARGET_BY_NAME[def.name:lower()] = {index = index, def = def}
end

Tuning.TRANSLATION_STEP_FINE = 0.01
Tuning.TRANSLATION_STEP_COARSE = 0.05
Tuning.ROTATION_STEP_FINE = 1
Tuning.ROTATION_STEP_COARSE = 5
Tuning.SCALE_STEP_FINE = 0.01
Tuning.SCALE_STEP_COARSE = 0.05

Tuning.stepIndex = 1 -- 1 = fine, 2 = coarse
Tuning.session = nil
Tuning.inspect = nil
Tuning.registerWarned = false
Tuning.helpLimitState = nil
Tuning.helpStyleActive = false
Tuning.helpStoreHooked = false
Tuning.helpWarned = false
Tuning.vcCharacterLoadedHooked = false
Tuning.vcSetDirtyHooked = false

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

local function getEntryScalar(entry)
    return entry.baseScale + entry.scaleAccum
end

local function getEntryValue(entry)
    return addVector(entry.baseAttr, entry.accum)
end

local function getEntryString(entry)
    if entry.def.kind == "scale" then
        return formatNumber(getEntryScalar(entry))
    end
    return formatVector(getEntryValue(entry))
end

local function getStateScale(entry)
    local state = entry ~= nil and entry.state or nil
    local scaleEntry = state ~= nil and state.targets ~= nil and state.targets.characterScale or nil
    if scaleEntry ~= nil and scaleEntry.def ~= nil and scaleEntry.def.kind == "scale" then
        return getEntryScalar(scaleEntry)
    end
    return 1.0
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

            if def.kind == "scale" then
                local sx, sy, sz = getScale(node)
                entry.baseNode = {sx, sy, sz}
                entry.baseScale = rig.characterScale or seatConfig.characterScale or 1.0
                entry.scaleAccum = 0
            else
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
            end

            state.targets[def.name] = entry
        end
    end

    return state
end

---Apply accumulated config-space deltas to a target's rig node.
-- @param table entry
function Tuning.applyState(entry)
    if entry == nil or entry.node == nil or not entityExists(entry.node) then
        return
    end
    local def = entry.def
    local base = entry.baseNode

    if def.kind == "scale" then
        local scale = getEntryScalar(entry)
        setScale(entry.node, 1, 1, 1)
        local state = entry.state
        if state ~= nil then
            if state.rig ~= nil then
                state.rig.characterScale = scale
            end
            local vehicleCharacter = state.vehicleCharacter
            local playerModel = vehicleCharacter ~= nil and vehicleCharacter.playerModel or nil
            local lastNodes = nil
            if playerModel ~= nil and UP.CharacterScaler ~= nil then
                local anchorNode = state.rig ~= nil and state.rig.nodes ~= nil and state.rig.nodes.character or nil
                local ok, scaleOk, nodes = pcall(UP.CharacterScaler.applyScale, playerModel, scale, {anchorNode = anchorNode})
                if ok and scaleOk and type(nodes) == "table" and #nodes > 0 then
                    lastNodes = nodes
                end
            end
            state.lastScaleNodes = lastNodes
        end
        if entry.state ~= nil and entry.state.targets ~= nil then
            for _, other in pairs(entry.state.targets) do
                if other ~= entry and other.def ~= nil and other.def.ikField == "offset" then
                    Tuning.applyState(other)
                end
            end
        end
    elseif def.kind == "translation" then
        local x = base[1] + entry.accum[1]
        local y = base[2] + entry.accum[2]
        local z = base[3] + entry.accum[3]
        if def.ikField == "offset" then
            local value = addVector(entry.baseAttr, entry.accum)
            local scale = getStateScale(entry)
            x, y, z = value[1] * scale, value[2] * scale, value[3] * scale
        end
        setTranslation(entry.node, x, y, z)
        if def.node == "camera" then
            syncVehicleCameraOffset(entry.vehicleCamera, x, y, z)
        end
    else
        local rx = base[1] + math.rad(entry.accum[1])
        local ry = base[2] + math.rad(entry.accum[2])
        local rz = base[3] + math.rad(entry.accum[3])
        setRotation(entry.node, rx, ry, rz)
        if def.node == "camera" then
            syncVehicleCameraRotation(entry.vehicleCamera, rx, ry, rz)
        end
    end
end

local function findRigForVehicleCharacter(vehicleCharacter)
    local vehicle = vehicleCharacter ~= nil and vehicleCharacter.vehicle or nil
    if vehicle == nil then
        return nil, nil
    end
    local spec = vehicle.spec_enterablePassenger
    local seats = spec ~= nil and spec.passengerSeats or nil
    local record = UP.SeatInjector ~= nil and UP.SeatInjector.injectedVehicles[vehicle] or nil
    if seats == nil or record == nil or record.rigs == nil then
        return nil, nil
    end
    for i, seat in ipairs(seats) do
        if seat.vehicleCharacter == vehicleCharacter then
            return record.rigs[i], i
        end
    end
    return nil, nil
end

---Re-apply the stored characterScale when a VehicleCharacter model/style loads.
-- @param table vehicleCharacter
function Tuning.applyStoredScaleToVehicleCharacter(vehicleCharacter)
    if vehicleCharacter == nil or g_dedicatedServer ~= nil then
        return
    end
    local rig = findRigForVehicleCharacter(vehicleCharacter)
    if rig == nil then
        return
    end
    local scale = rig.characterScale
    if scale == nil and rig.seatConfig ~= nil then
        scale = rig.seatConfig.characterScale
    end
    if scale == nil or math.abs(scale - 1.0) < 0.0001 then
        return
    end
    local playerModel = vehicleCharacter.playerModel
    if playerModel ~= nil and UP.CharacterScaler ~= nil then
        local anchorNode = rig.nodes ~= nil and rig.nodes.character or nil
        local methodSpec = rig.seatConfig ~= nil and rig.seatConfig.characterScaleMethod or nil
        if methodSpec ~= nil and type(UP.CharacterScaler.parseMethodSpec) == "function" then
            local parsed, err = UP.CharacterScaler.parseMethodSpec(methodSpec)
            if parsed ~= nil then
                pcall(UP.CharacterScaler.resetScale, playerModel)
                pcall(UP.CharacterScaler.applyScale, playerModel, scale, {anchorNode = anchorNode}, parsed)
            elseif UP.warn ~= nil then
                UP.warn(string.format("invalid characterScaleMethod '%s' on %s seat: %s",
                    tostring(methodSpec), getVehicleLabel(vehicleCharacter.vehicle), tostring(err)))
            end
        else
            pcall(UP.CharacterScaler.applyScale, playerModel, scale, {anchorNode = anchorNode})
        end
    end
end

---Re-apply a character scale under the current CharacterScaler method.
-- Resets any previously scaled node first so switching methods does not leave
-- the old target scaled.
-- @param table|nil rig
-- @param table|nil vehicleCharacter
-- @param number|nil scale
-- @return boolean applied
function Tuning.reapplyScale(rig, vehicleCharacter, scale)
    if vehicleCharacter == nil or scale == nil then
        return false
    end
    local playerModel = vehicleCharacter.playerModel
    if playerModel == nil or UP.CharacterScaler == nil then
        return false
    end
    local anchorNode = rig ~= nil and rig.nodes ~= nil and rig.nodes.character or nil
    local resetOk = pcall(UP.CharacterScaler.resetScale, playerModel)
    if not resetOk then
        return false
    end
    local ok, applied = pcall(UP.CharacterScaler.applyScale, playerModel, scale, {anchorNode = anchorNode})
    return ok and applied == true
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

local function pushHelpLimit()
    if InputHelpDisplay == nil then
        return
    end
    if Tuning.helpLimitState == nil then
        Tuning.helpLimitState = {
            max = InputHelpDisplay.MAX_NUM_ELEMENTS,
            high = InputHelpDisplay.MAX_NUM_ELEMENTS_HIGH_PRIORITY
        }
    end
    local originalMax = Tuning.helpLimitState.max or 0
    InputHelpDisplay.MAX_NUM_ELEMENTS = math.max(originalMax, 16)
end

local function popHelpLimit()
    if InputHelpDisplay == nil or Tuning.helpLimitState == nil then
        return
    end
    InputHelpDisplay.MAX_NUM_ELEMENTS = Tuning.helpLimitState.max
    InputHelpDisplay.MAX_NUM_ELEMENTS_HIGH_PRIORITY = Tuning.helpLimitState.high
end

local function applyExpandedHelpDimensions(instance)
    if instance == nil then
        return
    end
    local width, height = instance:scalePixelValuesToScreenVector(800, 34)
    instance.lineBg:setDimension(width, height)
    instance.helpAnchorOffsetX, instance.helpAnchorOffsetY = instance:scalePixelValuesToScreenVector(810, -34)

    local partWidth = instance:scalePixelToScreenWidth(7)
    instance.lineBgLeft:setDimension(partWidth, height)
    instance.lineBgScale:setDimension(0, height)
    instance.lineBgRight:setDimension(partWidth, height)

    local comboWidth, comboHeight = instance:scalePixelValuesToScreenVector(800, 68)
    instance.comboBg:setDimension(comboWidth, comboHeight)

    instance.lineOffsetY = instance:scalePixelToScreenHeight(7)
    instance.textSize = instance:scalePixelToScreenHeight(18)
    instance.textOffsetX, instance.textOffsetY = instance:scalePixelValuesToScreenVector(18, 10)
    instance.comboTextOffsetX, instance.comboTextOffsetY = instance:scalePixelValuesToScreenVector(18, 40)
    instance.comboSeparatorOffsetX, instance.comboSeparatorOffsetY = instance:scalePixelValuesToScreenVector(0, 34)
    instance.comboIconWidth, instance.comboIconHeight = instance:scalePixelValuesToScreenVector(32, 32)
    instance.separatorHorizontal:setDimension(width, g_pixelSizeY)

    local verticalSeparatorHeight = instance:scalePixelToScreenHeight(32)
    instance.separatorVertical:setDimension(g_pixelSizeX, verticalSeparatorHeight)
    instance.keyButtonOverlay:setMinWidth(instance:scalePixelToScreenWidth(47))
    instance.glyphButtonOverlay:setMinWidth(instance:scalePixelToScreenWidth(47))
end

local function refreshHelpDimensions()
    local help = g_currentMission ~= nil and g_currentMission.hud ~= nil
        and g_currentMission.hud.inputHelp or nil
    if help ~= nil and type(help.storeScaledValues) == "function" then
        pcall(help.storeScaledValues, help)
    end
end

if InputHelpDisplay ~= nil and type(InputHelpDisplay.storeScaledValues) == "function"
    and not Tuning.helpStoreHooked then
    Tuning.helpStoreHooked = true
    local originalStoreScaledValues = InputHelpDisplay.storeScaledValues
    InputHelpDisplay.storeScaledValues = function(self, ...)
        local result = originalStoreScaledValues(self, ...)
        if Tuning.helpStyleActive == true then
            local ok, err = pcall(applyExpandedHelpDimensions, self)
            if not ok and not Tuning.helpWarned and UP.warn ~= nil then
                Tuning.helpWarned = true
                UP.warn("could not resize tuning help display: " .. tostring(err))
            end
        end
        return result
    end
end

local function updateHelpInternal()
    if g_dedicatedServer ~= nil or UP.InputUtil == nil then
        return
    end

    local session = Tuning.session
    local active = session ~= nil
    if active then
        pushHelpLimit()
    else
        popHelpLimit()
    end

    local styleChanged = (Tuning.helpStyleActive == true) ~= active
    Tuning.helpStyleActive = active
    if styleChanged then
        refreshHelpDimensions()
    end

    local def = nil
    local entry = nil
    if active then
        def = Tuning.TARGETS[session.targetIndex]
        local state = getSessionState(session)
        entry = state ~= nil and def ~= nil and state.targets[def.name] or nil
    end
    local isScaleMode = active and def ~= nil and def.kind == "scale"
    local isVectorMode = active and def ~= nil and def.kind ~= "scale"

    local detailKeys = {
        ACTIONS.DONE, ACTIONS.MODE, ACTIONS.AXIS,
        ACTIONS.STEP, ACTIONS.UP, ACTIONS.DOWN,
        ACTIONS.SCALE_METHOD, ACTIONS.COMBINE_MEMBER
    }
    for _, key in ipairs(detailKeys) do
        local visible = active
        if key == ACTIONS.AXIS then
            visible = visible and isVectorMode
        elseif key == ACTIONS.SCALE_METHOD then
            visible = visible and isScaleMode
        end
        UP.InputUtil.setActionVisible(key, visible)
    end
    UP.InputUtil.setActionVisible(ACTIONS.TOGGLE, true)
    UP.InputUtil.setActionText(ACTIONS.TOGGLE, active and "Tuning: ON" or "Tuning: OFF")
    UP.InputUtil.setActionVisible(ACTIONS.PROBE_VIEWS, true)

    local doneText = "Done: dump TUNE values"
    local modeText = "Mode: -"
    local axisText = "Axis: X"
    local stepText = Tuning.stepIndex == 2 and "Step: coarse (0.05 / 5°)" or "Step: fine (0.01 / 1°)"
    local downText = "−"
    local upText = "+"
    local recipeText = "Recipe 2/4 GEO+ROOT"
    local probeText = "Run Scale Probe"
    local probeViewsText = "Probe views: all"
    local scalerMod = UP.ScaleProbe
    if scalerMod ~= nil and type(scalerMod.getSelectedViewsLabel) == "function" then
        local labelOk, label = pcall(scalerMod.getSelectedViewsLabel)
        if labelOk and label ~= nil then
            probeViewsText = "Probe views: " .. tostring(label)
        end
    end

    if active and def ~= nil and entry ~= nil then
        if def.kind == "scale" then
            modeText = string.format("Mode: %s = %s", def.name, formatNumber(getEntryScalar(entry)))
            upText = "+ bigger"
            downText = "− smaller"
            local scaler = UP.CharacterScaler
            if scaler ~= nil then
                local recipes = scaler.RECIPES or {}
                local count = #recipes
                local index = scaler.recipeIndex or 1
                if count > 0 then
                    if index < 1 or index > count then
                        index = 1
                    end
                    local recipe = recipes[index]
                    local name = recipe ~= nil and recipe.name or "?"
                    local base = string.format("%d/%d %s", index, count, name)
                    local suffix = ""
                    if scaler.lastResolveOk == false then
                        suffix = " (no live target!)"
                    end
                    recipeText = "Recipe " .. base .. suffix
                end
            end
        else
            local axis = session.axisIndex or 1
            local value = getEntryValue(entry)
            local axisName = AXIS_NAMES[axis] or "X"
            modeText = string.format("Mode: %s.%s = %s", def.name, axisName, formatNumber(value[axis]))
            axisText = "Axis: " .. axisName
            upText = "+ " .. axisName
            downText = "− " .. axisName
        end
    end

    UP.InputUtil.setActionText(ACTIONS.DONE, doneText)
    UP.InputUtil.setActionText(ACTIONS.MODE, modeText)
    UP.InputUtil.setActionText(ACTIONS.AXIS, axisText)
    UP.InputUtil.setActionText(ACTIONS.STEP, stepText)
    UP.InputUtil.setActionText(ACTIONS.UP, upText)
    UP.InputUtil.setActionText(ACTIONS.DOWN, downText)
    UP.InputUtil.setActionText(ACTIONS.SCALE_METHOD, recipeText)
    UP.InputUtil.setActionText(ACTIONS.COMBINE_MEMBER, probeText)
    UP.InputUtil.setActionText(ACTIONS.PROBE_VIEWS, probeViewsText)
end

---Refresh the live Help Menu labels/visibility for the current tuning state.
function Tuning.updateHelp()
    if g_dedicatedServer ~= nil then
        return
    end
    local ok, err = pcall(updateHelpInternal)
    if not ok and not Tuning.helpWarned and UP.warn ~= nil then
        Tuning.helpWarned = true
        UP.warn("could not update tuning help labels: " .. tostring(err))
    end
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
-- @param table record H1 registry record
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
        if rigStates[i].vehicleCharacter ~= nil then
            Tuning.applyStoredScaleToVehicleCharacter(rigStates[i].vehicleCharacter)
        end
    end

    Tuning.session = {
        vehicle = vehicle,
        record = record,
        entry = record.entry or (UP.Config ~= nil and UP.Config.findEntry(vehicle) or nil),
        rigs = record.rigs,
        rigStates = rigStates,
        rigIndex = selected,
        targetIndex = 1,
        axisIndex = 1
    }

    Tuning.updateHelp()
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
        pcall(UP.Config.ensureLoaded, UP.modDir or "")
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
    Tuning.updateHelp()
end

---Toggle tuning mode on/off.
function Tuning.toggle()
    if Tuning.session ~= nil then
        Tuning.stop()
        return false, "TUNE session ended"
    end
    return Tuning.start()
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
    Tuning.updateHelp()
    return true, def.name
end

---Cycle the active tuning target/mode.
-- @return boolean ok, string message
function Tuning.cycleMode()
    local session = Tuning.session
    if session == nil then
        return false, "no active tuning session"
    end
    session.targetIndex = (session.targetIndex % #Tuning.TARGETS) + 1
    local def = Tuning.TARGETS[session.targetIndex]
    if UP.log ~= nil then
        UP.log("TUNE mode: " .. def.name)
    end
    Tuning.updateHelp()
    return true, def.name
end
Tuning.cycleTarget = Tuning.cycleMode

---Cycle the active axis X -> Y -> Z.
-- @return boolean ok, string message
function Tuning.cycleAxis()
    local session = Tuning.session
    if session == nil then
        return false, "no active tuning session"
    end
    session.axisIndex = ((session.axisIndex or 1) % 3) + 1
    local axisName = AXIS_NAMES[session.axisIndex]
    if UP.log ~= nil then
        UP.log("TUNE axis: " .. axisName)
    end
    Tuning.updateHelp()
    return true, axisName
end

---Toggle fine/coarse nudge steps.
-- @return boolean ok, string message
function Tuning.toggleStep()
    Tuning.stepIndex = (Tuning.stepIndex % 2) + 1
    local mode = Tuning.stepIndex == 1 and "fine" or "coarse"
    if UP.log ~= nil then
        UP.log("TUNE step: " .. mode)
    end
    Tuning.updateHelp()
    return true, mode
end

---Add a config-attribute-space delta to a named target.
-- For scalar characterScale, only dx is used as the uniform delta.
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

    if def.kind == "scale" then
        entry.scaleAccum = entry.scaleAccum + (dx or 0)
    else
        entry.accum[1] = entry.accum[1] + dx
        entry.accum[2] = entry.accum[2] + dy
        entry.accum[3] = entry.accum[3] + dz
    end
    Tuning.applyState(entry)

    local message = string.format('%s="%s"', def.name, getEntryString(entry))
    if UP.log ~= nil then
        UP.log("TUNE nudge " .. message)
        if def.kind == "scale" then
            local state = getSessionState(session)
            local nodes = state ~= nil and state.lastScaleNodes or nil
            local names = {}
            for _, node in ipairs(nodes or {}) do
                local name = "?"
                if node ~= nil and entityExists(node) and getName ~= nil then
                    local ok, nodeName = pcall(getName, node)
                    if ok and nodeName ~= nil then
                        name = tostring(nodeName)
                    end
                end
                names[#names + 1] = name
            end
            local method = UP.CharacterScaler ~= nil and UP.CharacterScaler.method or "?"
            UP.log(string.format("TUNE scale %s (method=%s) applied to node '%s'",
                formatNumber(getEntryScalar(entry)), tostring(method), table.concat(names, ", ")))
        end
    end
    Tuning.updateHelp()
    return true, message
end

---Set a named target to absolute config-attribute-space values.
-- For scalar characterScale, x is the uniform scale value.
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

    if def.kind == "scale" then
        entry.scaleAccum = x - entry.baseScale
    else
        entry.accum = subVector({x, y, z}, entry.baseAttr)
    end
    Tuning.applyState(entry)

    local message = string.format('%s="%s"', def.name, getEntryString(entry))
    if UP.log ~= nil then
        UP.log("TUNE set " .. message)
    end
    Tuning.updateHelp()
    return true, message
end

---Nudge the currently selected mode/axis with the active step size.
-- @param integer sign -1 = down/minus, 1 = up/plus
-- @param string|nil sourceKey Optional action key for diagnostic logging
-- @return boolean ok, string message
function Tuning.nudgeSelected(sign, sourceKey)
    local session = Tuning.session
    if session == nil then
        return false, "no active tuning session"
    end
    local def = Tuning.TARGETS[session.targetIndex]
    if def == nil then
        return false, "no mode selected"
    end

    local step
    if def.kind == "rotation" then
        step = Tuning.stepIndex == 2 and Tuning.ROTATION_STEP_COARSE or Tuning.ROTATION_STEP_FINE
    elseif def.kind == "scale" then
        step = Tuning.stepIndex == 2 and Tuning.SCALE_STEP_COARSE or Tuning.SCALE_STEP_FINE
    else
        step = Tuning.stepIndex == 2 and Tuning.TRANSLATION_STEP_COARSE or Tuning.TRANSLATION_STEP_FINE
    end

    local ok, message
    if def.kind == "scale" then
        ok, message = Tuning.nudgeAttr(def.name, sign * step, 0, 0)
    else
        local axis = session.axisIndex or 1
        local delta = {0, 0, 0}
        delta[axis] = sign * step
        ok, message = Tuning.nudgeAttr(def.name, delta[1], delta[2], delta[3])
    end

    if ok and UP.log ~= nil then
        UP.log(string.format("TUNE key %s (%s) -> %s",
            tostring(sourceKey or "?"),
            sign < 0 and "DOWN/minus" or "UP/plus",
            tostring(message)))
    end
    return ok, message
end

local function formatScaleMethodSpec(method)
    method = tostring(method or "?")
    if method == "combined" and UP.CharacterScaler ~= nil
        and type(UP.CharacterScaler.formatCombinedSet) == "function" then
        return "combined:" .. UP.CharacterScaler.formatCombinedSet()
    end
    return method
end

local function buildDumpLine(vehicle, rig, state, seatIndex)
    local parts = {}
    local function addAttr(name, value)
        table.insert(parts, string.format('%s="%s"', name, value))
    end

    for _, def in ipairs(Tuning.TARGETS) do
        local entry = state.targets[def.name]
        if entry ~= nil then
            if def.kind == "scale" then
                addAttr(def.name, formatNumber(getEntryScalar(entry)))
                local method = UP.CharacterScaler ~= nil and UP.CharacterScaler.method or "?"
                addAttr("scaleMethod", formatScaleMethodSpec(method))
            else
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
    local ok, lx, ly, lz = pcall(localToLocal, node, componentRoot, 0, 0, 0)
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
        local ok, node = pcall(UP.RigBuilder.resolveMapping, vehicle, mappingId)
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

    -- 3) Driver character anchor mapping (playerSkin) plus an eye/head offset.
    local driverAnchor = resolveMappingNode(vehicle, "playerSkin")
    local anchorLocal = worldToComponentLocal(driverAnchor, componentRoot)
    if anchorLocal ~= nil then
        local head = Tuning.DRIVER_HEAD_OFFSET
        return {anchorLocal[1] + head[1], anchorLocal[2] + head[2], anchorLocal[3] + head[3]},
            "i3dMappings:playerSkin+head"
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
        local ok, name = pcall(getName, node)
        if ok and name ~= nil then
            return tostring(name)
        end
    end
    return tostring(node)
end

local function readActiveCameraNodes()
    local active = nil
    if g_cameraManager ~= nil and type(g_cameraManager.getActiveCamera) == "function" then
        local ok, result = pcall(g_cameraManager.getActiveCamera, g_cameraManager)
        if ok then
            active = result
        end
    end
    local rawActive = nil
    if type(getCamera) == "function" then
        local ok, result = pcall(getCamera)
        if ok then
            rawActive = result
        end
    end
    if active == nil then
        active = rawActive
    end
    local field = nil
    if g_cameraManager ~= nil then
        local ok, result = pcall(function()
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
        pcall(g_cameraManager.setActiveCamera, g_cameraManager, camera)
    end
    active, field, rawActive = readActiveCameraNodes()
    if isInspectCameraActive(camera, active, field, rawActive) then
        return true, active, field, rawActive
    end
    if type(setCamera) == "function" then
        pcall(setCamera, camera)
    end
    active, field, rawActive = readActiveCameraNodes()
    return isInspectCameraActive(camera, active, field, rawActive), active, field, rawActive
end

local function nodeExistsForCamera(node)
    if node == nil or node == 0 then
        return false
    end
    if type(entityExists) == "function" then
        local ok, exists = pcall(entityExists, node)
        return ok and exists == true
    end
    return true
end

local function deleteInspectCamera(camera)
    if camera ~= nil and nodeExistsForCamera(camera) then
        pcall(delete, camera)
    end
end

local function removeInspectCamera(inspect)
    if inspect == nil then
        return
    end
    if inspect.added and g_cameraManager ~= nil
        and type(g_cameraManager.removeCamera) == "function" then
        pcall(g_cameraManager.removeCamera, g_cameraManager, inspect.camera)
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
    local poseOk, poseErr = pcall(updateInspectPose)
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
        pcall(setFovY, camera, math.rad(fov))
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

---Start the deterministic inspect camera (agent fallback only).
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
        local rootOk, rootNode = pcall(getRootNode)
        if rootOk then
            sceneRoot = rootNode
        end
    end
    if sceneRoot == nil or sceneRoot == 0 then
        deleteInspectCamera(camera)
        return false, "could not link inspect camera to scene root"
    end
    local linkOk, linkErr = pcall(link, sceneRoot, camera)
    local linked = false
    local linkedParent = nil
    if linkOk then
        local parentOk, parent = pcall(getParent, camera)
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
        pcall(setFastShadowUpdate, camera, true)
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
        local addCallOk, addResult = pcall(g_cameraManager.addCamera,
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
    local poseOk, poseErr = pcall(updateInspectPose)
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
            pcall(g_cameraManager.setActiveCamera, g_cameraManager, inspect.previous)
        end
        local restored, restoredField, restoredRaw = readActiveCameraNodes()
        if not isInspectCameraActive(inspect.previous, restored, restoredField, restoredRaw)
            and type(setCamera) == "function" then
            pcall(setCamera, inspect.previous)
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

---Cycle the ScaleProbe inspect-view preset (Help Menu Ctrl+F1 action).
-- @param integer|nil direction 1 = next (default), -1 = previous
-- @return boolean ok, string message
function Tuning.cycleProbeViews(direction)
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    if UP.ScaleProbe == nil or type(UP.ScaleProbe.cycleViewPreset) ~= "function" then
        return false, "ScaleProbe unavailable"
    end
    local label, views = UP.ScaleProbe.cycleViewPreset(direction or 1)
    local viewText = type(views) == "table" and table.concat(views, ",") or tostring(label)
    if UP.log ~= nil then
        UP.log(string.format("TUNE probe views: %s (%s)", tostring(label), viewText))
    end
    Tuning.updateHelp()
    return true, label
end

---Handle a registered tuning input action.
function Tuning.onAction(actionName)
    if g_dedicatedServer ~= nil then
        return
    end
    local key = actionName
    if UP.InputUtil ~= nil and UP.InputUtil.resolveActionKey ~= nil then
        key = UP.InputUtil.resolveActionKey(actionName) or actionName
    end

    if key == ACTIONS.TOGGLE then
        Tuning.toggle()
    elseif key == ACTIONS.DONE then
        Tuning.printDump()
    elseif key == ACTIONS.MODE then
        Tuning.cycleMode()
    elseif key == ACTIONS.AXIS then
        Tuning.cycleAxis()
    elseif key == ACTIONS.STEP then
        Tuning.toggleStep()
    elseif key == ACTIONS.DOWN then
        Tuning.nudgeSelected(-1, ACTIONS.DOWN)
    elseif key == ACTIONS.UP then
        Tuning.nudgeSelected(1, ACTIONS.UP)
    elseif key == ACTIONS.SCALE_METHOD then
        Tuning.cycleRecipe(1)
    elseif key == ACTIONS.COMBINE_MEMBER then
        if UP.ScaleProbe ~= nil and type(UP.ScaleProbe.run) == "function" then
            local ok, result = pcall(UP.ScaleProbe.run)
            if not ok and UP.warn ~= nil then
                UP.warn("scale probe failed: " .. tostring(result))
            end
        elseif UP.warn ~= nil then
            UP.warn("ScaleProbe unavailable; Ctrl+F4 disabled")
        end
    elseif key == ACTIONS.PROBE_VIEWS then
        Tuning.cycleProbeViews(1)
    end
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
    if def.kind == "scale" then
        local xv = tonumber(x)
        if xv == nil then
            return "usage: upTuneSet characterScale <value>"
        end
        local setOk, setMessage = Tuning.setAttr(def.name, xv, xv, xv)
        return setMessage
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
    if def.kind == "scale" then
        local dxv = tonumber(dx)
        if dxv == nil then
            return "usage: upTuneNudge characterScale <delta>"
        end
        local nudgeOk, nudgeMessage = Tuning.nudgeAttr(def.name, dxv, 0, 0)
        return nudgeMessage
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

local function formatParsedScaleSpec(parsed)
    if parsed ~= nil and parsed.method == "combined" then
        if UP.CharacterScaler ~= nil and type(UP.CharacterScaler.formatCombinedSet) == "function" then
            return "combined:" .. UP.CharacterScaler.formatCombinedSet()
        end
        return "combined"
    end
    return parsed ~= nil and parsed.method or "?"
end

local function applyParsedScaleSpec(parsed)
    local scaler = UP.CharacterScaler
    if scaler == nil or parsed == nil then
        return false, "CharacterScaler unavailable"
    end
    if parsed.method == "combined" and parsed.members ~= nil then
        local ordered = {}
        for _, member in ipairs(scaler.MEMBER_ORDER or {}) do
            if parsed.members[member] then
                table.insert(ordered, member)
            end
        end
        local ok, err = scaler.setCombinedMembers(ordered)
        if not ok then
            return false, err
        end
    end
    scaler.method = parsed.method
    scaler.currentSpec = parsed
    if type(scaler.syncRecipeIndex) == "function" then
        scaler.syncRecipeIndex()
    end
    return true
end

function Tuning:consoleCommandScaleMethod(method)
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    if UP.CharacterScaler == nil then
        return "CharacterScaler unavailable"
    end
    if method == nil or method == "" then
        local parsed = UP.CharacterScaler.parseMethodSpec(UP.CharacterScaler.method or "geoRoot")
        return "scale method=" .. formatParsedScaleSpec(parsed)
    end
    local parsed, err = UP.CharacterScaler.parseMethodSpec(method)
    if parsed == nil then
        local names = {}
        for _, candidate in ipairs(UP.CharacterScaler.METHODS or {"combined", "skeleton", "components", "root", "anchor", "link", "geo", "geoRoot", "geoSkel", "geoAnchor", "perBone"}) do
            table.insert(names, candidate)
        end
        return "usage: upScaleMethod [combined[:members]|" .. table.concat(names, "|") .. "] (" .. tostring(err) .. ")"
    end
    return Tuning.applyScaleMethod(method)
end

---Reset all applied character scale targets and re-apply the stored scale
-- under the current CharacterScaler method/membership.
-- @return number currentScale, boolean appliedAny
function Tuning.recomposeScale()
    local currentScale = 1.0
    local appliedAny = false
    local session = Tuning.session
    if session ~= nil and session.rigs ~= nil and session.rigStates ~= nil then
        for i, rig in ipairs(session.rigs) do
            local state = session.rigStates[i]
            local scale = nil
            if state ~= nil and state.targets ~= nil and state.targets.characterScale ~= nil then
                scale = getEntryScalar(state.targets.characterScale)
                currentScale = scale
            elseif rig ~= nil then
                scale = rig.characterScale or (rig.seatConfig ~= nil and rig.seatConfig.characterScale) or 1.0
                currentScale = scale
            end
            local vehicleCharacter = state ~= nil and state.vehicleCharacter or nil
            if Tuning.reapplyScale(rig, vehicleCharacter, scale) then
                appliedAny = true
            end
        end
    elseif UP.SeatInjector ~= nil then
        for vehicle, record in pairs(UP.SeatInjector.injectedVehicles) do
            if vehicle ~= nil and type(record) == "table" and record.rigs ~= nil then
                local spec = vehicle.spec_enterablePassenger
                local seats = spec ~= nil and spec.passengerSeats or nil
                for i, rig in ipairs(record.rigs) do
                    local scale = rig.characterScale or (rig.seatConfig ~= nil and rig.seatConfig.characterScale) or 1.0
                    currentScale = scale
                    local seat = seats ~= nil and seats[i] or nil
                    local vehicleCharacter = seat ~= nil and seat.vehicleCharacter or nil
                    if Tuning.reapplyScale(rig, vehicleCharacter, scale) then
                        appliedAny = true
                    end
                end
            end
        end
    end
    return currentScale, appliedAny
end

---Switch the active characterScale method/spec and re-apply the current
-- stored scale to the bound session (or registry fallback).
-- @param string method Method name or combined:<members> spec
-- @return string message
function Tuning.applyScaleMethod(method)
    if UP.CharacterScaler == nil then
        return "CharacterScaler unavailable"
    end
    local parsed, err = UP.CharacterScaler.parseMethodSpec(method)
    if parsed == nil then
        return string.format("invalid scale method spec '%s': %s", tostring(method), tostring(err))
    end
    local ok, setErr = applyParsedScaleSpec(parsed)
    if not ok then
        return tostring(setErr)
    end
    local currentScale, appliedAny = Tuning.recomposeScale()
    local specText = formatParsedScaleSpec(parsed)

    if UP.log ~= nil then
        UP.log(string.format("TUNE scale method switched to %s (current scale %s)",
            specText, formatNumber(currentScale)))
    end
    Tuning.updateHelp()
    local result = string.format("scale method=%s (current scale %s)",
        specText, formatNumber(currentScale))
    if not appliedAny then
        result = result .. " (no loaded character model to reapply)"
    end
    return result
end

---Cycle the named characterScale recipe via hotkey (Ctrl+F6 next; Ctrl+F4 is
-- the scale probe) and atomically reset + re-compose the stored scale.
-- @param integer|nil direction 1 = next (default), -1 = previous
-- @return boolean ok, string message
function Tuning.cycleRecipe(direction)
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    local scaler = UP.CharacterScaler
    if scaler == nil or type(scaler.cycleRecipe) ~= "function" then
        return false, "CharacterScaler recipes unavailable"
    end
    local index, name, spec, err = scaler.cycleRecipe(direction)
    if index == nil then
        local message = tostring(err or "no recipe")
        if UP.warn ~= nil then
            UP.warn("TUNE recipe cycle failed: " .. message)
        end
        return false, message
    end
    local currentScale, appliedAny = Tuning.recomposeScale()
    local total = #(scaler.RECIPES or {})
    local message = string.format("TUNE recipe: %d/%d %s (%s) (current scale %s)",
        index, total, name, spec, formatNumber(currentScale))
    if UP.log ~= nil then
        UP.log(message)
    end
    Tuning.updateHelp()
    local result = string.format("recipe %d/%d %s (%s) (current scale %s)",
        index, total, name, spec, formatNumber(currentScale))
    if not appliedAny then
        result = result .. " (no loaded character model to reapply)"
    end
    return true, result
end

---Console command upScaleCombine callback: set exact combined membership.
-- @return string message
function Tuning:consoleCommandScaleCombine(...)
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    if UP.CharacterScaler == nil or type(UP.CharacterScaler.setCombinedMembers) ~= "function" then
        return "CharacterScaler combined membership unavailable"
    end
    local order = UP.CharacterScaler.MEMBER_ORDER or {"skeleton", "components", "root", "anchor"}
    local usage = "usage: upScaleCombine [" .. table.concat(order, "|") .. "]..."

    local memberList = {}
    local argCount = select("#", ...)
    local args = {...}
    for i = 1, argCount do
        local value = args[i]
        if value ~= nil then
            for token in tostring(value):gmatch("%S+") do
                table.insert(memberList, token:lower())
            end
        end
    end

    if #memberList == 0 then
        return string.format("combined set = %s; %s",
            UP.CharacterScaler.formatCombinedSet(), usage)
    end

    local ok, err = UP.CharacterScaler.setCombinedMembers(memberList)
    if not ok then
        return tostring(err) .. "; " .. usage
    end
    if type(UP.CharacterScaler.syncRecipeIndex) == "function" then
        UP.CharacterScaler.syncRecipeIndex()
    end

    local setText = UP.CharacterScaler.formatCombinedSet()
    if UP.log ~= nil then
        UP.log("TUNE combined set = " .. setText)
    end
    if UP.CharacterScaler.method == "combined" then
        Tuning.recomposeScale()
    end
    Tuning.updateHelp()
    return "combined set = " .. setText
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

-- VehicleCharacter model-load hooks ---------------------------------------

local function installVehicleCharacterHooks()
    if g_dedicatedServer ~= nil or VehicleCharacter == nil then
        return
    end
    if type(VehicleCharacter.characterLoaded) == "function" and not Tuning.vcCharacterLoadedHooked then
        Tuning.vcCharacterLoadedHooked = true
        local original = VehicleCharacter.characterLoaded
        VehicleCharacter.characterLoaded = function(self, ...)
            local result = original(self, ...)
            pcall(Tuning.applyStoredScaleToVehicleCharacter, self)
            return result
        end
    end
    if type(VehicleCharacter.setDirty) == "function" and not Tuning.vcSetDirtyHooked then
        Tuning.vcSetDirtyHooked = true
        local original = VehicleCharacter.setDirty
        VehicleCharacter.setDirty = function(self, setAllDirty)
            local result = original(self, setAllDirty)
            if setAllDirty then
                pcall(Tuning.applyStoredScaleToVehicleCharacter, self)
            end
            return result
        end
    end
end

installVehicleCharacterHooks()

-- Registration --------------------------------------------------------------

if g_dedicatedServer == nil then
    if UP.InputUtil ~= nil then
        local playerContext = PlayerInputComponent ~= nil and PlayerInputComponent.INPUT_CONTEXT_NAME or "PLAYER"
        local vehicleContext = Vehicle ~= nil and Vehicle.INPUT_CONTEXT_NAME or "VEHICLE"

        Tuning.playerTarget = UP.InputUtil.createTarget(playerContext, Tuning.onAction)
        Tuning.vehicleTarget = UP.InputUtil.createTarget(vehicleContext, Tuning.onAction)

        local downPriority = GS_PRIO_LOW or 0
        local upPriority = GS_PRIO_NORMAL or (downPriority + 1)

        local function addAction(actionKey, text, visible, priority)
            local options = {
                text = text,
                logLabel = "tuning action registered: ",
                priority = priority or GS_PRIO_LOW,
                visible = visible == true
            }
            UP.InputUtil.addAction(playerContext, Tuning.playerTarget, actionKey, options)
            UP.InputUtil.addAction(vehicleContext, Tuning.vehicleTarget, actionKey, options)
        end

        addAction(ACTIONS.TOGGLE, "Tuning: OFF", true)
        addAction(ACTIONS.PROBE_VIEWS, "Probe views: all", true)
        addAction(ACTIONS.DONE, "Done: dump TUNE values", false)
        addAction(ACTIONS.MODE, "Mode: -", false)
        addAction(ACTIONS.AXIS, "Axis: X", false)
        addAction(ACTIONS.STEP, "Step: fine (0.01 / 1°)", false)
        addAction(ACTIONS.UP, "+ bigger", false, upPriority)
        addAction(ACTIONS.DOWN, "− smaller", false, downPriority)
        addAction(ACTIONS.SCALE_METHOD, "Recipe 2/4 GEO+ROOT", false)
        addAction(ACTIONS.COMBINE_MEMBER, "Run Scale Probe", false)

        Tuning.updateHelp()
    elseif UP.warn ~= nil then
        UP.warn("InputUtil unavailable; tuning keys disabled")
    end

    if addConsoleCommand ~= nil then
        local commands = {
            {"upTuneStart", "Bind live seat tuning to the occupied or nearest injected vehicle", "consoleCommandStart", "seatIndex[optional]"},
            {"upTuneTarget", "Select a live tuning mode by attribute name", "consoleCommandTarget", "attr"},
            {"upTuneSet", "Set a live tuning attribute to absolute config-space values", "consoleCommandSet", "attr; x; y; z"},
            {"upTuneNudge", "Nudge a live tuning attribute by config-space deltas", "consoleCommandNudge", "attr; dx; dy; dz"},
            {"upTunePrint", "Log the current TUNE DONE attribute line(s)", "consoleCommandPrint"},
            {"upTuneDone", "Log the current TUNE DONE attribute line(s)", "consoleCommandDone"},
            {"upTuneInspect", "Toggle the deterministic inspect camera", "consoleCommandInspect", "[on|off|toggle]; [x]; [y]; [z]"},
            {"upScaleMethod", "Switch characterScale target method (dev-only diagnostic)", "consoleCommandScaleMethod", "[combined[:members]|skeleton|components|root|anchor|link|geo|geoRoot|geoSkel|geoAnchor|perBone]"},
            {"upScaleCombine", "Deprecated dev-only: set the combined characterScale member set", "consoleCommandScaleCombine", "[skeleton|components|root|anchor]..."}
        }
        for _, command in ipairs(commands) do
            local ok, err
            if command[4] ~= nil then
                ok, err = pcall(addConsoleCommand, command[1], command[2], command[3], Tuning, command[4])
            else
                ok, err = pcall(addConsoleCommand, command[1], command[2], command[3], Tuning)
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
