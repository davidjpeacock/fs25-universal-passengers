--[[
    FS25 Universal Passengers
    RigBuilder: creates runtime passenger rig nodes (character anchor, IK targets,
    indoor camera, exit point) and registers them as vehicle i3dMappings.
]]

UP = UP or {}
UP.RigBuilder = UP.RigBuilder or {}

local RigBuilder = UP.RigBuilder

-- Template IK offset sets. Positions are relative to the character root (hip)
-- in the vehicle/cabin frame: +X is character left, +Y up, +Z forward.
-- Rotations are Euler degrees, matching i3d/XML convention.
RigBuilder.TEMPLATES = {
    -- Cab tractor passenger set. Based on the Valtra driver's foot reach and
    -- vanilla passenger hand resting rotations (fabia).
    tractorCab = {
        leftArm = {
            offset = {0.12, 0.13, 0.25},
            rotation = {-162.621277, -58.426483, 161.358734},
            poseId = "flatFingers"
        },
        rightArm = {
            offset = {-0.12, 0.13, 0.25},
            rotation = {-102.026154, 75.757385, -101.321175},
            poseId = "flatFingers"
        },
        leftFoot = {
            offset = {0.16, -0.48, 0.34},
            rotation = {0, 10, 0}
        },
        rightFoot = {
            offset = {-0.11, -0.48, 0.34},
            rotation = {0, -10, 0}
        }
    }
}

local function toRadians(deg)
    return math.rad(deg or 0)
end

local function copyVector(vector)
    return {vector[1] or 0, vector[2] or 0, vector[3] or 0}
end

local IK_CHAINS = {
    {chain = "leftArm", attr = "ikLeftArm", suffix = "leftHand"},
    {chain = "rightArm", attr = "ikRightArm", suffix = "rightHand"},
    {chain = "leftFoot", attr = "ikLeftFoot", suffix = "leftFoot"},
    {chain = "rightFoot", attr = "ikRightFoot", suffix = "rightFoot"}
}

---Resolve an i3dMapping id to a node id.
-- @param table vehicle
-- @param string mappingId
-- @return integer|nil node
function RigBuilder.resolveMapping(vehicle, mappingId)
    if vehicle == nil or mappingId == nil then
        return nil
    end

    local mappings = vehicle.i3dMappings
    if mappings == nil then
        return nil
    end

    local mapping = mappings[mappingId]
    if mapping == nil then
        return nil
    end

    if type(mapping) == "table" then
        return mapping.nodeId
    elseif type(mapping) == "number" then
        return mapping
    end

    return nil
end

---Register a runtime node in the vehicle's i3dMappings table.
-- The node is named exactly like the mapping id so it can also be referenced
-- through normal XML NODE_INDEX resolution.
-- @param table vehicle
-- @param string id
-- @param integer node
-- @param integer rootNode
function RigBuilder.registerMapping(vehicle, id, node, rootNode)
    vehicle.i3dMappings[id] = {
        nodeId = node,
        rootNode = rootNode
    }
end

---Create a named TransformGroup, link it under parent and register it.
-- @param table vehicle
-- @param string id Mapping id and node name
-- @param integer parent
-- @param integer rootNode
-- @return integer node
local function createMappedGroup(vehicle, id, parent, rootNode)
    local node = createTransformGroup(id)
    link(parent, node)
    RigBuilder.registerMapping(vehicle, id, node, rootNode)
    return node
end

RigBuilder.MIRROR_DRIVER_OFFSET_THRESHOLD = 0.20
-- Fallback left-side offset for center-seated drivers when a seat entry has no
-- measured seatOffset. +X is the left side in the component-root frame.
RigBuilder.MIRROR_CENTER_OFFSET = 0.65

---Resolve the static first component root of a vehicle.
-- @param table vehicle
-- @return integer|nil node
local function resolveComponentRoot(vehicle)
    local component = vehicle.components ~= nil and vehicle.components[1] or nil
    local node = component ~= nil and component.node or nil
    if node == nil or not entityExists(node) then
        return nil
    end
    return node
end

---Build all passenger rig nodes for one seat and return their mapping ids.
-- Anchor mode attaches at anchorMapping/attach; mirrorDriver mode derives the
-- anchor from the driver character node and attaches to the component root.
-- Mirror seats may provide an explicit measured seatOffset from the driver
-- anchor; otherwise the fallback mirror rule is used.
-- @param table vehicle
-- @param table seatConfig Parsed seat config entry
-- @param integer seatIndex 0-based seat index
-- @param table usedIds Set of ids already used
-- @return table|nil rig
function RigBuilder.buildSeat(vehicle, seatConfig, seatIndex, usedIds)
    local isMirror = seatConfig.vehicleEntry ~= nil
        and seatConfig.vehicleEntry.mode == "mirrorDriver"
    local componentRoot = resolveComponentRoot(vehicle)

    local anchorNode
    local parentNode
    local driverNode

    if isMirror then
        local driverMapping = seatConfig.driverMapping or "playerSkin"
        driverNode = RigBuilder.resolveMapping(vehicle, driverMapping)
        if driverNode == nil or not entityExists(driverNode) then
            if UP.warn ~= nil then
                UP.warn(string.format("driver mapping '%s' not found on %s",
                    tostring(driverMapping), tostring(vehicle.configFileName)))
            end
            return nil
        end
        anchorNode = driverNode
        parentNode = componentRoot
        if parentNode == nil then
            if UP.warn ~= nil then
                UP.warn("could not resolve component root for " .. tostring(vehicle.configFileName))
            end
            return nil
        end
    else
        anchorNode = RigBuilder.resolveMapping(vehicle, seatConfig.anchorMapping)
        if anchorNode == nil or not entityExists(anchorNode) then
            if UP.warn ~= nil then
                UP.warn(string.format("anchor mapping '%s' not found on %s",
                    tostring(seatConfig.anchorMapping), tostring(vehicle.configFileName)))
            end
            return nil
        end

        if seatConfig.attach == "componentRoot" then
            -- Keep the rig on the static component root so animated seat nodes
            -- (e.g. fold-away co-driver seats) do not drag the passenger rig.
            parentNode = componentRoot
        elseif seatConfig.attach == "deployedParent" then
            -- Skip the animated folding node (passengerSeat) and its pivot, and
            -- attach to the static parent (movingParts) so the rig stays upright
            -- in the deployed position while the seat can still fold away.
            local anchorParent = getParent(anchorNode)
            parentNode = anchorParent ~= nil and getParent(anchorParent) or anchorParent
        elseif seatConfig.attach == "anchorParent" then
            parentNode = getParent(anchorNode)
        else
            parentNode = getParent(anchorNode)
        end

        if parentNode == nil or not entityExists(parentNode) then
            if UP.warn ~= nil then
                UP.warn("could not resolve rig parent node for " .. tostring(vehicle.configFileName))
            end
            return nil
        end
    end

    local template = RigBuilder.TEMPLATES[seatConfig.ikSet]
    if template == nil then
        if UP.warn ~= nil then
            UP.warn("unknown ikSet '" .. tostring(seatConfig.ikSet) .. "', falling back to tractorCab")
        end
        template = RigBuilder.TEMPLATES.tractorCab
    end

    componentRoot = componentRoot or parentNode
    local modelId = tostring(vehicle.configFileName or "vehicle")
    modelId = modelId:match("([^/\\]+)%.xml$") or modelId
    modelId = modelId:gsub("[^%w]", "")
    local prefix = string.format("up_%s_s%d", modelId, seatIndex + 1)

    local function uniqueId(suffix)
        local base = prefix .. "_" .. suffix
        local id = base
        local n = 1
        while usedIds[id] or vehicle.i3dMappings[id] ~= nil do
            n = n + 1
            id = base .. "_" .. tostring(n)
        end
        usedIds[id] = true
        return id
    end

    -- Anchor (seat) position in the static parent's local space, then apply
    -- the configurable root offset in vehicle/cabin axes.
    local ax, ay, az = localToLocal(anchorNode, parentNode, 0, 0, 0)
    local rx, ry, rz
    if isMirror then
        local seatOffset = seatConfig.seatOffset
        if seatOffset ~= nil then
            -- Explicit per-vehicle seat offset measured from the driver anchor.
            rx = ax + (seatOffset[1] or 0)
            ry = ay + (seatOffset[2] or 0)
            rz = az + (seatOffset[3] or 0)
        else
            -- Fallback rule: offset drivers mirror across the cab center;
            -- center-seated drivers use the left-side (+X) offset.
            if math.abs(ax) >= RigBuilder.MIRROR_DRIVER_OFFSET_THRESHOLD then
                rx = -ax
            else
                rx = ax + RigBuilder.MIRROR_CENTER_OFFSET
            end
            ry = ay
            rz = az
        end
    else
        rx, ry, rz = ax, ay, az
    end
    rx = rx + (seatConfig.rootOffset[1] or 0)
    ry = ry + (seatConfig.rootOffset[2] or 0)
    rz = rz + (seatConfig.rootOffset[3] or 0)

    local rig = {
        ids = {},
        nodes = {},
        rootNode = componentRoot,
        seatConfig = seatConfig,
        ikDefaults = {},
        ikEffective = {}
    }

    local rootId = uniqueId("root")
    local rootNode = createMappedGroup(vehicle, rootId, parentNode, componentRoot)
    setTranslation(rootNode, rx, ry, rz)
    setRotation(rootNode, 0, 0, 0)
    rig.ids.root = rootId
    rig.nodes.root = rootNode
    rig.rootNode = rootNode

    -- Character anchor (HumanModel is linked to this TransformGroup).
    local charId = uniqueId("playerSkin")
    local charNode = createMappedGroup(vehicle, charId, rootNode, componentRoot)
    setTranslation(charNode, 0, 0, 0)
    setRotation(charNode,
        toRadians(seatConfig.characterRotation[1]),
        toRadians(seatConfig.characterRotation[2]),
        toRadians(seatConfig.characterRotation[3]))
    rig.ids.character = charId
    rig.nodes.character = charNode

    -- IK targets. Template values are applied first, then any per-chain config
    -- overrides (H4). Effective and default values are kept on the rig for the
    -- live tuning/dump code.
    rig.targetMappings = {}
    for _, chainDef in ipairs(IK_CHAINS) do
        local chain = chainDef.chain
        local def = template[chain]
        local overrideOffset = seatConfig[chainDef.attr .. "Offset"]
        local overrideRotation = seatConfig[chainDef.attr .. "Rotation"]
        if def ~= nil or overrideOffset ~= nil or overrideRotation ~= nil then
            local defaultOffset = def ~= nil and copyVector(def.offset or {0, 0, 0}) or {0, 0, 0}
            local defaultRotation = def ~= nil and copyVector(def.rotation or {0, 0, 0}) or {0, 0, 0}
            local offset = overrideOffset ~= nil and copyVector(overrideOffset) or copyVector(defaultOffset)
            local rotation = overrideRotation ~= nil and copyVector(overrideRotation) or copyVector(defaultRotation)

            rig.ikDefaults[chain] = {
                offset = defaultOffset,
                rotation = defaultRotation
            }
            rig.ikEffective[chain] = {
                offset = copyVector(offset),
                rotation = copyVector(rotation)
            }

            local id = uniqueId(chainDef.suffix)
            local node = createMappedGroup(vehicle, id, rootNode, componentRoot)
            setTranslation(node, offset[1], offset[2], offset[3])
            setRotation(node, toRadians(rotation[1]), toRadians(rotation[2]), toRadians(rotation[3]))
            rig.targetMappings[chain] = {
                id = id,
                node = node,
                poseId = def ~= nil and def.poseId or nil
            }
        end
    end

    -- Indoor camera node; FOV copied from the vehicle's existing indoor camera.
    local cameraId = seatConfig.cameraMapping
    if cameraId == nil then
        cameraId = uniqueId("camera")
    end
    local driverCameraNode = nil
    if seatConfig.indoorCameraMapping ~= nil then
        driverCameraNode = RigBuilder.resolveMapping(vehicle, seatConfig.indoorCameraMapping)
    end
    if driverCameraNode == nil then
        driverCameraNode = RigBuilder.resolveMapping(vehicle, "indoorCamera1")
            or RigBuilder.resolveMapping(vehicle, "indoorCamera")
    end

    local fovY = math.rad(60)
    if driverCameraNode ~= nil and entityExists(driverCameraNode) then
        local ok, value = UP.safeCall(getFovY, driverCameraNode)
        if ok and value ~= nil and value > 0 then
            fovY = value
        end
    end

    local cameraName = vehicle.i3dMappings[cameraId] == nil and cameraId or uniqueId("camera")
    local cameraNode = createCamera(cameraName, fovY, 0.1, 5000)
    link(rootNode, cameraNode)
    local camOffset = seatConfig.cameraOffset or {0, 0.81, -0.06}
    local camRotation = seatConfig.cameraRotation or {-18, 180, 0}
    setTranslation(cameraNode, camOffset[1], camOffset[2], camOffset[3])
    setRotation(cameraNode,
        toRadians(camRotation[1]),
        toRadians(camRotation[2]),
        toRadians(camRotation[3]))
    RigBuilder.registerMapping(vehicle, cameraName, cameraNode, componentRoot)
    rig.ids.camera = cameraName
    rig.nodes.camera = cameraNode

    -- Exit point clone (by default at the driver's exit point position).
    local exitDriverNode = RigBuilder.resolveMapping(vehicle, seatConfig.exitPointMapping)
    local ex, ey, ez
    if exitDriverNode ~= nil and entityExists(exitDriverNode) then
        ex, ey, ez = localToLocal(exitDriverNode, parentNode, 0, 0, 0)
    else
        -- Fallback: beside the vehicle on the seat's side, at ground level.
        local sxp, syp, szp = localToLocal(anchorNode, parentNode, 0, 0, 0)
        local side = sxp >= 0 and 1 or -1
        ex, ey, ez = sxp + side * 1.2, -syp, szp
    end
    ex = ex + (seatConfig.exitOffset[1] or 0)
    ey = ey + (seatConfig.exitOffset[2] or 0)
    ez = ez + (seatConfig.exitOffset[3] or 0)

    local exitId = uniqueId("exitPoint")
    local exitNode = createMappedGroup(vehicle, exitId, parentNode, componentRoot)
    setTranslation(exitNode, ex, ey, ez)
    setRotation(exitNode, 0, 0, 0)
    rig.ids.exitPoint = exitId
    rig.nodes.exitPoint = exitNode

    -- Shadow focus box is optional; reuse the vehicle's existing mapping if any.
    if seatConfig.shadowFocusBoxMapping ~= nil
        and RigBuilder.resolveMapping(vehicle, seatConfig.shadowFocusBoxMapping) ~= nil then
        rig.ids.shadowFocusBox = seatConfig.shadowFocusBoxMapping
    end

    return rig
end
