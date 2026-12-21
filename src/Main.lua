--[[
    FS25 Universal Passengers
    Loader + EnterablePassenger.onLoad wrapper.

    The wrapper is intentionally defensive: no hook is allowed to break vanilla
    vehicle loading. The pre-load hook injects passenger seat data (rig nodes +
    XML), the vanilla onLoad parses it unchanged, and the post-load hook applies
    the singleplayer unlock.
]]

UP = UP or {}
UP.MOD_NAME = "UniversalPassengers"
UP.modDir = UP.modDir or g_currentModDirectory or ""

local PREFIX = "[UniversalPassengers] "

---Log a mod-prefixed message to the game log.
-- @param string message
function UP.log(message)
    print(PREFIX .. tostring(message))
end

---Log a mod-prefixed warning.
-- @param string message
function UP.warn(message)
    printWarning(PREFIX .. tostring(message))
end

---Log a mod-prefixed error.
-- @param string message
function UP.err(message)
    printError(PREFIX .. tostring(message))
end

UP.loaded = false
UP.vehicleLoadCount = 0
UP.vehicleLoads = {}

if EnterablePassenger == nil or type(EnterablePassenger.onLoad) ~= "function" then
    UP.err("EnterablePassenger.onLoad not found; mod inactive")
    return
end

UP.originalEnterablePassengerOnLoad = EnterablePassenger.onLoad

---Runs before the vanilla EnterablePassenger:onLoad.
-- Builds seat rigs, registers i3dMappings and injects XML here.
-- @param table vehicle
function UP.beforeLoad(vehicle)
    UP.vehicleLoadCount = UP.vehicleLoadCount + 1

    local configFileName = vehicle.configFileName
    if configFileName == nil then
        configFileName = "<unknown>"
    end
    UP.vehicleLoads[UP.vehicleLoadCount] = configFileName

    UP.log(string.format("EnterablePassenger.onLoad fired #%d: %s", UP.vehicleLoadCount, tostring(configFileName)))

    if UP.SeatInjector ~= nil then
        UP.SeatInjector.injectSeats(vehicle)
    end
end

---Runs after the vanilla EnterablePassenger:onLoad.
-- Applies the singleplayer unlock here.
-- @param table vehicle
function UP.afterLoad(vehicle)
    if UP.SeatInjector ~= nil then
        UP.SeatInjector.postProcess(vehicle)
    end
end

---Replacement for EnterablePassenger:onLoad.
-- Calls the original vanilla implementation unchanged, wrapped in protected
-- hooks so mod failures never prevent a vehicle from loading.
-- @param table savegame
function EnterablePassenger:onLoad(savegame)
    local ok, err = pcall(UP.beforeLoad, self)
    if not ok then
        UP.err("pre-load hook failed: " .. tostring(err))
    end

    local result = UP.originalEnterablePassengerOnLoad(self, savegame)

    ok, err = pcall(UP.afterLoad, self)
    if not ok then
        UP.err("post-load hook failed: " .. tostring(err))
    end

    return result
end

UP.loaded = true
UP.log("loaded, wrapping EnterablePassenger.onLoad")
