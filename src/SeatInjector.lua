--[[
    FS25 Universal Passengers
    SeatInjector: validates injection eligibility, builds rigs and injects
    <passengerSeats> XML into the vehicle's in-memory xmlFile before
    EnterablePassenger:onLoad parses it.
]]

UP = UP or {}
UP.SeatInjector = UP.SeatInjector or {}

local SeatInjector = UP.SeatInjector
SeatInjector.injectedVehicles = setmetatable({}, {__mode = "k"})
SeatInjector.injectedCount = 0
SeatInjector.skippedCount = 0
SeatInjector.failedCount = 0

-- Session-only driver-character visibility tweak for injected vehicles: the
-- vanilla driver rig's cameraMinDistance (0.5) culls the driver for the closer
-- passenger indoor camera in narrow cabs, while keeping it hides the driver's
-- own body from the driver camera. Apply the smaller threshold only while the
-- local player is seated as a passenger and restore the original otherwise.
SeatInjector.DRIVER_CAMERA_MIN_DISTANCE = 0.1
SeatInjector.driverUpdaterActive = false
SeatInjector.driverUpdaterMission = nil
SeatInjector.driverUpdaterWarned = false
SeatInjector.driverUpdateWarned = false

local XML_ROOT = "vehicle.enterable.passengerSeats"

---Check whether vanilla already provides passenger data for this vehicle.
-- @param table vehicle
-- @return boolean
function SeatInjector.hasVanillaPassengerData(vehicle)
    local xmlFile = vehicle.xmlFile
    if xmlFile == nil then
        return true
    end

    if xmlFile:hasProperty(XML_ROOT) then
        return true
    end
    if xmlFile:hasProperty("vehicle.enterable.enterablePassengerConfigurations") then
        return true
    end
    if vehicle.configurations ~= nil and vehicle.configurations["enterablePassenger"] ~= nil then
        return true
    end

    return false
end

---Inject one XML attribute string. Using setString avoids relying on node names
-- for mapping ids.
local function setString(xmlFile, path, value)
    xmlFile:setString(path, tostring(value))
end

---Inject one seat block into the vehicle's in-memory XML.
-- @param table vehicle
-- @param table rig Built rig descriptor
-- @param integer seatIndex 0-based seat index
local function injectSeatXML(vehicle, rig, seatIndex)
    local xmlFile = vehicle.xmlFile
    local base = string.format("%s.passengerSeat(%d)", XML_ROOT, seatIndex)

    setString(xmlFile, base .. "#node", rig.ids.character)
    if rig.ids.exitPoint ~= nil then
        setString(xmlFile, base .. "#exitPoint", rig.ids.exitPoint)
    end
    xmlFile:setValue(base .. "#outdoorCameraIndex", 1)

    local cameraKey = base .. ".camera(0)"
    setString(xmlFile, cameraKey .. "#node", rig.ids.camera)
    xmlFile:setValue(cameraKey .. "#rotatable", true)
    xmlFile:setValue(cameraKey .. "#limit", true)
    xmlFile:setValue(cameraKey .. "#rotMinX", -1.1)
    xmlFile:setValue(cameraKey .. "#rotMaxX", 0.4)
    xmlFile:setValue(cameraKey .. "#transMin", 0)
    xmlFile:setValue(cameraKey .. "#transMax", 0)
    xmlFile:setValue(cameraKey .. "#useMirror", true)
    xmlFile:setValue(cameraKey .. "#isInside", true)
    xmlFile:setValue(cameraKey .. "#positionSmoothingParameter", 0)
    if rig.ids.shadowFocusBox ~= nil then
        setString(xmlFile, cameraKey .. "#shadowFocusBox", rig.ids.shadowFocusBox)
    end

    local charKey = base .. ".characterNode"
    setString(xmlFile, charKey .. "#node", rig.ids.character)
    local characterMinDistance = 0.5
    if rig.seatConfig ~= nil and type(rig.seatConfig.characterMinDistance) == "number" then
        characterMinDistance = rig.seatConfig.characterMinDistance
    end
    xmlFile:setValue(charKey .. "#cameraMinDistance", characterMinDistance)

    local order = {"leftArm", "rightArm", "leftFoot", "rightFoot"}
    local targetIndex = 0
    for _, chain in ipairs(order) do
        local target = rig.targetMappings[chain]
        if target ~= nil then
            local targetKey = string.format("%s.target(%d)", charKey, targetIndex)
            xmlFile:setValue(targetKey .. "#ikChain", chain)
            setString(xmlFile, targetKey .. "#targetNode", target.id)
            if target.poseId ~= nil then
                xmlFile:setValue(targetKey .. "#poseId", target.poseId)
            end
            targetIndex = targetIndex + 1
        end
    end
end

---Attempt to inject passenger seats into a vehicle during EnterablePassenger:onLoad.
-- @param table vehicle
-- @return boolean injected
function SeatInjector.injectSeats(vehicle)
    if vehicle == nil or vehicle.xmlFile == nil then
        return false
    end
    if SeatInjector.injectedVehicles[vehicle] then
        return false
    end

    local modDir = UP.modDir or ""
    if not UP.Config.ensureLoaded(modDir) then
        return false
    end

    local entry = UP.Config.findEntry(vehicle)
    if entry == nil or entry.excluded or #entry.seats == 0 then
        return false
    end

    if SeatInjector.hasVanillaPassengerData(vehicle) then
        if UP.log ~= nil then
            UP.log("skip (vanilla passenger data): " .. tostring(vehicle.configFileName))
        end
        SeatInjector.skippedCount = SeatInjector.skippedCount + 1
        return false
    end

    local usedIds = {}
    local rigs = {}
    for seatIndex = 0, #entry.seats - 1 do
        local seatConfig = entry.seats[seatIndex + 1]
        local rig = UP.RigBuilder.buildSeat(vehicle, seatConfig, seatIndex, usedIds)
        if rig == nil then
            if seatIndex == 0 then
                if UP.warn ~= nil then
                    UP.warn("could not build rig for " .. tostring(vehicle.configFileName))
                end
                SeatInjector.failedCount = SeatInjector.failedCount + 1
                return false
            end
            break
        end
        table.insert(rigs, rig)
    end

    if #rigs == 0 then
        return false
    end

    for i, rig in ipairs(rigs) do
        injectSeatXML(vehicle, rig, i - 1)
    end

    SeatInjector.injectedVehicles[vehicle] = {
        rigs = rigs,
        entry = entry
    }
    SeatInjector.injectedCount = SeatInjector.injectedCount + 1

    if UP.log ~= nil then
        UP.log(string.format("injected %d passenger seat(s) into %s",
            #rigs, tostring(vehicle.configFileName)))
    end

    return true
end

---Update the driver character's cull distance for the local camera role.
-- Session-only, protected via UP.safeCall, dedicated-server safe, injected vehicles only.
-- @param table vehicle
-- @param table record
local function updateDriverVisibilityState(vehicle, record)
    local enterable = vehicle ~= nil and vehicle.spec_enterable or nil
    local driverCharacter = enterable ~= nil and enterable.vehicleCharacter or nil
    if driverCharacter == nil then
        return
    end

    if record.driverCameraMinDistanceOriginal == nil then
        record.driverCameraMinDistanceOriginal = driverCharacter.characterCameraMinDistance
    end
    local original = record.driverCameraMinDistanceOriginal
    if type(original) ~= "number" then
        return
    end

    local target = math.min(original, SeatInjector.DRIVER_CAMERA_MIN_DISTANCE)
    record.driverPassengerCameraMinDistance = target

    local specPassenger = vehicle.spec_enterablePassenger
    local passengerView = specPassenger ~= nil and specPassenger.passengerEntered == true
    local desired = passengerView and target or original

    local role = passengerView and "passenger" or "driver/default"
    if record.driverVisibilityRole ~= role then
        record.driverVisibilityRole = role
        if UP.log ~= nil then
            UP.log(string.format(
                "driver visibility fallback: %s view cameraMinDistance=%s (session-only) for %s",
                role, tostring(desired), tostring(vehicle.configFileName)))
        end
    end

    if driverCharacter.characterCameraMinDistance ~= desired then
        local ok, err = UP.safeCall(function()
            driverCharacter.characterCameraMinDistance = desired
        end)
        if not ok and UP.warn ~= nil then
            UP.warn("driver visibility fallback failed: " .. tostring(err))
        end
    end
end

local function ensureDriverVisibilityUpdater()
    if g_dedicatedServer ~= nil or g_currentMission == nil then
        return
    end
    local mission = g_currentMission
    if SeatInjector.driverUpdaterActive and SeatInjector.driverUpdaterMission == mission then
        return
    end
    if type(mission.addUpdateable) ~= "function" then
        return
    end
    local ok, err = UP.safeCall(mission.addUpdateable, mission, SeatInjector)
    if ok then
        SeatInjector.driverUpdaterActive = true
        SeatInjector.driverUpdaterMission = mission
    elseif not SeatInjector.driverUpdaterWarned and UP.warn ~= nil then
        SeatInjector.driverUpdaterWarned = true
        UP.warn("driver visibility fallback updateable failed: " .. tostring(err))
    end
end

---Mission updateable: apply the per-role driver cull distance for injected
-- vehicles. Cheap no-op unless the local passenger state changes.
-- @param float dt
function SeatInjector:update(dt)
    if g_dedicatedServer ~= nil or g_currentMission == nil then
        return
    end
    local ok, err = UP.safeCall(function()
        for vehicle, record in pairs(SeatInjector.injectedVehicles) do
            if vehicle ~= nil and record ~= nil then
                updateDriverVisibilityState(vehicle, record)
            end
        end
    end)
    if not ok and not SeatInjector.driverUpdateWarned and UP.warn ~= nil then
        SeatInjector.driverUpdateWarned = true
        UP.warn("driver visibility fallback update failed: " .. tostring(err))
    end
end

---Apply the singleplayer unlock after EnterablePassenger:onLoad has parsed seats.
-- @param table vehicle
function SeatInjector.postProcess(vehicle)
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    if spec == nil then
        return
    end

    local seatCount = spec.passengerSeats ~= nil and #spec.passengerSeats or 0
    if seatCount <= 0 then
        return
    end

    if not spec.available then
        spec.available = true
        -- Vanilla only subscribes in onLoad when spec.available was true.
        if g_messageCenter ~= nil and vehicle.onPassengerPlayerStyleChanged ~= nil then
            local ok, err = UP.safeCall(function()
                g_messageCenter:subscribe(MessageType.PLAYER_STYLE_CHANGED, vehicle.onPassengerPlayerStyleChanged, vehicle)
            end)
            if not ok and UP.warn ~= nil then
                UP.warn("could not subscribe passenger style listener: " .. tostring(err))
            end
        end

        if UP.log ~= nil then
            UP.log(string.format("singleplayer unlock active for %s (%d seat(s))",
                tostring(vehicle.configFileName), seatCount))
        end
    end

    local record = SeatInjector.injectedVehicles[vehicle]
    if record ~= nil then
        local ok, err = UP.safeCall(updateDriverVisibilityState, vehicle, record)
        if not ok and UP.warn ~= nil then
            UP.warn("driver visibility fallback error: " .. tostring(err))
        end
        ensureDriverVisibilityUpdater()
    end
end
