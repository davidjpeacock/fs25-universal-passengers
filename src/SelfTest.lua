--[[
    FS25 Universal Passengers
    SelfTest: console command upTestRun. Logs one compact [UPTEST] block per
    configured vehicle found in the current mission, with PASS/FAIL per
    assertion. Soft interaction-prompt check is log-only.
]]

UP = UP or {}
UP.SelfTest = UP.SelfTest or {}

local SelfTest = UP.SelfTest

local function log(message)
    if UP.log ~= nil then
        UP.log("[UPTEST] " .. tostring(message))
    end
end

local function getVehicleLabel(vehicle)
    if UP.Tuning ~= nil and UP.Tuning.getVehicleLabel ~= nil then
        return UP.Tuning.getVehicleLabel(vehicle)
    end
    local filename = vehicle ~= nil and vehicle.configFileName or "unknown"
    filename = tostring(filename):gsub("\\", "/")
    return filename:match("([^/]+)$") or filename
end

local function formatNumber(value)
    local text = string.format("%.2f", value or 0)
    text = text:gsub("0+$", "")
    text = text:gsub("%.$", "")
    if text == "-0" then
        text = "0"
    end
    return text
end

---Check that all rig mappings resolve and their nodes exist.
-- @param table vehicle
-- @param table|nil record injection registry record
-- @return boolean ok, string detail
function SelfTest.checkRigMappings(vehicle, record)
    if record == nil or record.rigs == nil or #record.rigs == 0 then
        return false, "no rigs"
    end
    if UP.RigBuilder == nil then
        return false, "RigBuilder unavailable"
    end

    local total = 0
    local okCount = 0
    local missing = {}

    for i, rig in ipairs(record.rigs) do
        local function checkMapping(id, label)
            total = total + 1
            local node = id ~= nil and UP.RigBuilder.resolveMapping(vehicle, id) or nil
            if node ~= nil and entityExists(node) then
                okCount = okCount + 1
            else
                table.insert(missing, string.format("s%d.%s", i, label))
            end
        end

        checkMapping(rig.ids ~= nil and rig.ids.character or nil, "character")
        checkMapping(rig.ids ~= nil and rig.ids.camera or nil, "camera")
        checkMapping(rig.ids ~= nil and rig.ids.exitPoint or nil, "exit")
        if rig.targetMappings ~= nil then
            for chain, target in pairs(rig.targetMappings) do
                checkMapping(target ~= nil and target.id or nil, chain)
            end
        end
    end

    if #missing == 0 then
        return true, string.format("%d/%d mappings", okCount, total)
    end
    return false, string.format("%d/%d missing: %s", #missing, total, table.concat(missing, ","))
end

local collectBounds

---Check that each rig camera lies within vehicle bounds + ~2 m (catches bad parenting).
-- Tall combine/tractor cabs exceed a fixed 3 m root distance, so use the same
-- vehicle-bounds volume check as the exit point instead of an absolute radius.
-- @param table vehicle
-- @param table|nil record
-- @return boolean ok, string detail
function SelfTest.checkCameraDistance(vehicle, record)
    if record == nil or record.rigs == nil or #record.rigs == 0 then
        return false, "no rigs"
    end
    local componentRoot = vehicle.components ~= nil and vehicle.components[1] ~= nil
        and vehicle.components[1].node or nil
    if componentRoot == nil or not entityExists(componentRoot) then
        return false, "no component root"
    end
    local bounds = collectBounds(vehicle)
    if bounds == nil then
        return false, "could not compute vehicle bounds"
    end

    local rx, ry, rz = getWorldTranslation(componentRoot)
    local margin = 2.0
    local maxDistance = 0

    for i, rig in ipairs(record.rigs) do
        local cameraNode = rig.nodes ~= nil and rig.nodes.camera or nil
        if cameraNode == nil or not entityExists(cameraNode) then
            return false, "missing camera on rig " .. i
        end
        local cx, cy, cz = getWorldTranslation(cameraNode)
        if cx < bounds.minX - margin or cx > bounds.maxX + margin
            or cy < bounds.minY - margin or cy > bounds.maxY + margin
            or cz < bounds.minZ - margin or cz > bounds.maxZ + margin then
            return false, string.format("rig %d camera outside bounds+2m", i)
        end
        local dx, dy, dz = cx - rx, cy - ry, cz - rz
        local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
        if distance > maxDistance then
            maxDistance = distance
        end
    end

    return true, formatNumber(maxDistance) .. "m from root (inside bounds+2m)"
end

collectBounds = function(vehicle)
    local minX, maxX, minY, maxY, minZ, maxZ
    local haveBounds = false

    local function addBox(x0, x1, y0, y1, z0, z1)
        if not haveBounds then
            minX, maxX = x0, x1
            minY, maxY = y0, y1
            minZ, maxZ = z0, z1
            haveBounds = true
        else
            minX = math.min(minX, x0)
            maxX = math.max(maxX, x1)
            minY = math.min(minY, y0)
            maxY = math.max(maxY, y1)
            minZ = math.min(minZ, z0)
            maxZ = math.max(maxZ, z1)
        end
    end

    local visited = 0
    local function collectFromNode(node, depth)
        if node == nil or depth > 8 or visited > 5000 then
            return
        end
        visited = visited + 1

        if getHasClassId(node, ClassIds.SHAPE) then
            local ok, cx, cy, cz, radius = UP.safeCall(getShapeWorldBoundingSphere, node)
            if ok and type(cx) == "number" and type(radius) == "number" and radius > 0 then
                addBox(cx - radius, cx + radius, cy - radius, cy + radius, cz - radius, cz + radius)
            end
        end

        local childCount = getNumOfChildren(node)
        for i = 0, childCount - 1 do
            collectFromNode(getChildAt(node, i), depth + 1)
        end
    end

    for _, component in ipairs(vehicle.components or {}) do
        local node = component.node
        if node ~= nil and entityExists(node) then
            local ok, a, b, c, d, e, f = UP.safeCall(getRigidBodyAABB, node)
            if ok and type(a) == "number" and type(b) == "number" then
                addBox(a, b, c, d, e, f)
            end
            collectFromNode(node, 0)
        end
    end

    if not haveBounds then
        return nil
    end
    return {minX = minX, maxX = maxX, minY = minY, maxY = maxY, minZ = minZ, maxZ = maxZ}
end

---Check that each rig exit point lies within vehicle bounds + ~2 m.
-- @param table vehicle
-- @param table|nil record
-- @return boolean ok, string detail
function SelfTest.checkExitBounds(vehicle, record)
    if record == nil or record.rigs == nil or #record.rigs == 0 then
        return false, "no rigs"
    end
    local bounds = collectBounds(vehicle)
    if bounds == nil then
        return false, "could not compute vehicle bounds"
    end

    local margin = 2.0
    for i, rig in ipairs(record.rigs) do
        local exitNode = rig.nodes ~= nil and rig.nodes.exitPoint or nil
        if exitNode == nil or not entityExists(exitNode) then
            return false, "missing exit point on rig " .. i
        end
        local ex, ey, ez = getWorldTranslation(exitNode)
        if ex < bounds.minX - margin or ex > bounds.maxX + margin
            or ey < bounds.minY - margin or ey > bounds.maxY + margin
            or ez < bounds.minZ - margin or ez > bounds.maxZ + margin then
            return false, string.format("rig %d exit outside bounds+2m", i)
        end
    end
    return true, "inside bounds+2m"
end

---Soft/log-only passenger interaction prompt check.
-- @param table vehicle
-- @param table|nil record
-- @param table|nil spec
-- @return string status, string detail
function SelfTest.checkInteractionHelp(vehicle, record, spec)
    if g_dedicatedServer ~= nil then
        return "SKIP", "dedicated server"
    end
    if EnterablePassenger == nil or EnterablePassenger.DEBUG_ACTIVE ~= true then
        return "SKIP", "preview inactive (upDebugPreview)"
    end
    if g_localPlayer == nil or g_localPlayer.rootNode == nil or not entityExists(g_localPlayer.rootNode) then
        return "SKIP", "no local player"
    end
    if g_localPlayer:getCurrentVehicle() ~= nil then
        return "SKIP", "player is in a vehicle"
    end
    local rig = record ~= nil and record.rigs ~= nil and record.rigs[1] or nil
    local exitNode = rig ~= nil and rig.nodes ~= nil and rig.nodes.exitPoint or nil
    if exitNode == nil or not entityExists(exitNode) then
        return "SKIP", "no exit point"
    end

    local playerNode = g_localPlayer.rootNode
    local px, py, pz = getWorldTranslation(playerNode)
    local ex, ey, ez = getWorldTranslation(exitNode)
    local dx, dy, dz = px - ex, py - ey, pz - ez
    local exitDistance = math.sqrt(dx * dx + dy * dy + dz * dz)
    if exitDistance > 4.0 then
        return "SKIP", string.format("player %.1fm from exit point", exitDistance)
    end
    if not vehicle:getIsControlled() then
        return "SKIP", "vehicle not controlled (need driver/AI)"
    end

    local ok, result = UP.safeCall(function()
        vehicle:getDistanceToNode(playerNode)
        return vehicle:getInteractionHelp()
    end)
    if not ok then
        return "SOFT-FAIL", "error: " .. tostring(result)
    end

    local expected = spec ~= nil and spec.texts ~= nil and spec.texts.enterVehiclePassenger or nil
    local isPassengerFlag = Vehicle ~= nil
        and Vehicle.INTERACTION_FLAG_ENTERABLE_PASSENGER ~= nil
        and vehicle.interactionFlag == Vehicle.INTERACTION_FLAG_ENTERABLE_PASSENGER
    if isPassengerFlag or (expected ~= nil and result == expected) then
        return "PASS", tostring(result)
    end
    return "SOFT-FAIL", string.format("got '%s'", tostring(result))
end

local function testVehicle(vehicle, entry)
    local label = getVehicleLabel(vehicle)
    log(label)

    local vehicleFails = 0
    local function report(name, pass, detail)
        if pass then
            log(string.format("  %s: PASS%s", name, detail ~= nil and (" (" .. tostring(detail) .. ")") or ""))
        else
            vehicleFails = vehicleFails + 1
            log(string.format("  %s: FAIL%s", name, detail ~= nil and (" (" .. tostring(detail) .. ")") or ""))
        end
    end

    report("configEntry", true, entry ~= nil and UP.Config.normalizeFilename(entry.filename) or "")
    local record = UP.SeatInjector ~= nil and UP.SeatInjector.injectedVehicles[vehicle] or nil
    local recordOk = type(record) == "table" and record.rigs ~= nil and record.entry ~= nil
    report("registry", recordOk, recordOk and string.format("%d rig(s)", #record.rigs) or "missing injection registry entry")

    local spec = vehicle.spec_enterablePassenger
    local actualSeats = spec ~= nil and spec.passengerSeats ~= nil and #spec.passengerSeats or 0
    local expectedSeats = entry ~= nil and entry.seats ~= nil and #entry.seats or 0
    report("seatCount", actualSeats == expectedSeats, string.format("%d/%d", actualSeats, expectedSeats))

    local available = spec ~= nil and spec.available == true
    report("available", available, spec ~= nil and tostring(spec.available) or "no spec")

    local mappingOk, mappingDetail = SelfTest.checkRigMappings(vehicle, record)
    report("rigMappings", mappingOk, mappingDetail)

    local cameraOk, cameraDetail = SelfTest.checkCameraDistance(vehicle, record)
    report("cameraDistance", cameraOk, cameraDetail)

    local exitOk, exitDetail = SelfTest.checkExitBounds(vehicle, record)
    report("exitBounds", exitOk, exitDetail)

    local interactionStatus, interactionDetail = SelfTest.checkInteractionHelp(vehicle, record, spec)
    log(string.format("  interactionHelp: %s%s",
        interactionStatus,
        interactionDetail ~= nil and (" (" .. tostring(interactionDetail) .. ")") or ""))

    return vehicleFails == 0
end

---Run the self-test over configured vehicles currently in the mission.
-- @return boolean ok, string summary
function SelfTest.run()
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    if g_currentMission == nil or g_currentMission.vehicleSystem == nil then
        return false, "no mission vehicle system"
    end
    if UP.Config == nil or UP.Config.ensureLoaded == nil then
        return false, "Config unavailable"
    end
    UP.safeCall(UP.Config.ensureLoaded, UP.modDir or "")

    local candidates = {}
    for _, vehicle in pairs(g_currentMission.vehicleSystem.vehicles or {}) do
        local entry = UP.Config.findEntry(vehicle)
        if entry ~= nil and not entry.excluded and #entry.seats > 0 then
            table.insert(candidates, {vehicle = vehicle, entry = entry, label = getVehicleLabel(vehicle)})
        end
    end
    table.sort(candidates, function(a, b)
        return a.label < b.label
    end)

    local failed = 0
    for _, candidate in ipairs(candidates) do
        local ok, vehicleOk = UP.safeCall(testVehicle, candidate.vehicle, candidate.entry)
        if not ok then
            log(candidate.label)
            log("  error: FAIL (" .. tostring(vehicleOk) .. ")")
            failed = failed + 1
        elseif not vehicleOk then
            failed = failed + 1
        end
    end

    local summary = string.format("done: %d vehicle(s), %d failed", #candidates, failed)
    log(summary)
    return failed == 0, summary
end

---Console command upTestRun callback.
function SelfTest:consoleCommandRun()
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, result = UP.safeCall(SelfTest.run)
    if not ok then
        if UP.warn ~= nil then
            UP.warn("[UPTEST] run failed: " .. tostring(result))
        end
        return "error: " .. tostring(result)
    end
    return tostring(result)
end

if g_dedicatedServer == nil and addConsoleCommand ~= nil then
    local ok, err = UP.safeCall(addConsoleCommand,
        "upTestRun", "Run passenger seat self-test over configured vehicles", "consoleCommandRun", SelfTest)
    if not ok and UP.warn ~= nil then
        UP.warn("could not register upTestRun: " .. tostring(err))
    end
elseif g_dedicatedServer ~= nil and UP.log ~= nil then
    UP.log("dedicated server detected; self-test disabled")
end

---Guarded autorun: when the marker file
-- modSettings/UniversalPassengers/autorun_upTestRun exists at mission load,
-- run the self-test once shortly after the mission has finished loading.
-- Absent marker = no scripted run and no log output.
SelfTest.autorunActive = false
SelfTest.autorunMission = nil
SelfTest.autorunElapsed = 0
SelfTest.autorunDone = false
SelfTest.AUTORUN_DELAY_MS = 500

local function hasAutorunMarker()
    if type(getUserProfileAppPath) ~= "function" or type(fileExists) ~= "function" then
        return false
    end
    local ok, base = UP.safeCall(getUserProfileAppPath)
    if not ok or type(base) ~= "string" or base == "" then
        return false
    end
    local path = base .. "modSettings/UniversalPassengers/autorun_upTestRun"
    local existsOk, exists = UP.safeCall(fileExists, path)
    return existsOk and exists == true
end

---Mission updateable: wait a short settle delay then run the self-test once.
-- @param float dt milliseconds
function SelfTest:update(dt)
    if not SelfTest.autorunActive or SelfTest.autorunDone then
        return
    end
    SelfTest.autorunElapsed = SelfTest.autorunElapsed + (tonumber(dt) or 0)
    if SelfTest.autorunElapsed < SelfTest.AUTORUN_DELAY_MS then
        return
    end
    SelfTest.autorunDone = true
    local mission = SelfTest.autorunMission or g_currentMission
    if mission ~= nil and type(mission.removeUpdateable) == "function" then
        UP.safeCall(mission.removeUpdateable, mission, SelfTest)
    end
    SelfTest.autorunActive = false
    SelfTest.autorunMission = nil
    local ok, runOk, summary = UP.safeCall(SelfTest.run)
    if not ok then
        if UP.warn ~= nil then
            UP.warn("[UPTEST] autorun failed: " .. tostring(runOk))
        end
    elseif UP.log ~= nil then
        UP.log(string.format("[UPTEST] autorun done: %s (ok=%s)", tostring(summary), tostring(runOk)))
    end
end

local function armAutorun()
    if g_dedicatedServer ~= nil or SelfTest.autorunDone or SelfTest.autorunActive then
        return
    end
    if not hasAutorunMarker() then
        return
    end
    local mission = g_currentMission
    if mission == nil or type(mission.addUpdateable) ~= "function" then
        if UP.warn ~= nil then
            UP.warn("[UPTEST] autorun marker found but mission updateable unavailable")
        end
        return
    end
    local ok, err = UP.safeCall(mission.addUpdateable, mission, SelfTest)
    if ok then
        SelfTest.autorunActive = true
        SelfTest.autorunMission = mission
        SelfTest.autorunElapsed = 0
        if UP.log ~= nil then
            UP.log("[UPTEST] autorun marker detected; self-test scheduled after mission load")
        end
    elseif UP.warn ~= nil then
        UP.warn("[UPTEST] autorun could not register updateable: " .. tostring(err))
    end
end

if g_dedicatedServer == nil
    and Mission00 ~= nil and type(Mission00.loadMission00Finished) == "function"
    and type(Utils) == "table" and type(Utils.appendedFunction) == "function" then
    local ok, err = UP.safeCall(function()
        Mission00.loadMission00Finished = Utils.appendedFunction(Mission00.loadMission00Finished, armAutorun)
    end)
    if not ok and UP.warn ~= nil then
        UP.warn("[UPTEST] autorun mission hook failed: " .. tostring(err))
    end
end
