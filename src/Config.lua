--[[
    FS25 Universal Passengers
    Config: loads config/vehicles.xml and matches vehicles by configFileName.
]]

UP = UP or {}
UP.Config = UP.Config or {}

local Config = UP.Config

Config.entries = {}
Config.loaded = false
Config.sourceFile = nil

---Normalize a vehicle config filename for matching.
-- Accepts both "data/..." and "$data/..." forms and is case-insensitive.
-- @param string filename
-- @return string
function Config.normalizeFilename(filename)
    if filename == nil then
        return ""
    end
    local normalized = tostring(filename):gsub("\\", "/")
    normalized = normalized:gsub("^%$data/", "data/")
    normalized = normalized:lower()
    return normalized
end

---Parse a space-separated vector attribute ("x y z") into a Lua table.
-- @param string value
-- @param table defaultValues
-- @return table
local function parseVector(value, defaultValues)
    if value == nil then
        return {defaultValues[1], defaultValues[2], defaultValues[3]}
    end
    local values = {}
    for token in tostring(value):gmatch("%S+") do
        table.insert(values, tonumber(token) or 0)
    end
    if #values < 3 then
        return {defaultValues[1], defaultValues[2], defaultValues[3]}
    end
    return {values[1], values[2], values[3]}
end
Config.parseVector = parseVector

---Read an optional string attribute.
local function getString(handle, key, attribute)
    return getXMLString(handle, key .. "#" .. attribute)
end

---Read an optional boolean attribute.
local function getBool(handle, key, attribute, default)
    local value = getXMLString(handle, key .. "#" .. attribute)
    if value == nil then
        return default
    end
    return value == "true" or value == "1"
end

local IK_ATTRIBUTES = {
    "ikLeftArm",
    "ikRightArm",
    "ikLeftFoot",
    "ikRightFoot"
}

---Parse a <seat> element.
-- @param integer handle XML handle
-- @param string key XML path to the seat element
-- @param table vehicleEntry parent vehicle entry
-- @return table seat
local function parseSeat(handle, key, vehicleEntry)
    local seat = {}

    seat.anchorMapping = getString(handle, key, "anchorMapping") or "passengerSeat"
    seat.attach = getString(handle, key, "attach") or "deployedParent"
    seat.ikSet = getString(handle, key, "ikSet") or "tractorCab"
    seat.driverMapping = getString(handle, key, "driverMapping") or "playerSkin"

    -- Optional explicit mirror-mode placement offset from the driver anchor,
    -- measured in the component-root frame (+X left, +Y up, +Z forward).
    local seatOffsetValue = getString(handle, key, "seatOffset")
    if seatOffsetValue ~= nil then
        seat.seatOffset = parseVector(seatOffsetValue, {0, 0, 0})
    end

    seat.rootOffset = parseVector(getString(handle, key, "rootOffset"), {0, 0, 0})
    seat.characterRotation = parseVector(getString(handle, key, "characterRotation"), {0, 0, 0})

    seat.cameraOffset = parseVector(getString(handle, key, "cameraOffset"), {0, 0.81, -0.06})
    seat.cameraRotation = parseVector(getString(handle, key, "cameraRotation"), {-18, 180, 0})
    seat.cameraMapping = getString(handle, key, "cameraMapping")
    seat.shadowFocusBoxMapping = getString(handle, key, "shadowFocusBoxMapping") or "shadowFocusBox"
    seat.indoorCameraMapping = getString(handle, key, "indoorCameraMapping")

    local characterMinDistanceValue = getString(handle, key, "characterMinDistance")
    if characterMinDistanceValue ~= nil then
        local value = tonumber(characterMinDistanceValue)
        if value ~= nil and value > 0 then
            seat.characterMinDistance = value
        end
    end

    seat.exitPointMapping = getString(handle, key, "exitPointMapping") or "exitPoint"
    seat.exitOffset = parseVector(getString(handle, key, "exitOffset"), {0, 0, 0})

    -- Optional flat per-chain IK overrides; absent attributes stay nil so
    -- RigBuilder falls back to the selected ikSet template.
    for _, attr in ipairs(IK_ATTRIBUTES) do
        local offsetValue = getString(handle, key, attr .. "Offset")
        if offsetValue ~= nil then
            seat[attr .. "Offset"] = parseVector(offsetValue, {0, 0, 0})
        end
        local rotationValue = getString(handle, key, attr .. "Rotation")
        if rotationValue ~= nil then
            seat[attr .. "Rotation"] = parseVector(rotationValue, {0, 0, 0})
        end
    end

    seat.vehicleEntry = vehicleEntry

    return seat
end

---Parse a <vehicle> element.
-- @param integer handle XML handle
-- @param string key XML path to the vehicle element
-- @return table entry
local function parseVehicle(handle, key)
    local entry = {}

    entry.filename = getString(handle, key, "filename") or ""
    entry.mode = getString(handle, key, "mode") or "anchor"
    entry.excluded = getBool(handle, key, "excluded", false)
    entry.seats = {}

    local j = 0
    while hasXMLProperty(handle, string.format("%s.seat(%d)", key, j)) do
        local seatKey = string.format("%s.seat(%d)", key, j)
        table.insert(entry.seats, parseSeat(handle, seatKey, entry))
        j = j + 1
    end

    return entry
end

---Load config/vehicles.xml from the mod directory.
-- @param string filename Absolute or game-relative path to the config file.
-- @return boolean success
function Config.load(filename)
    Config.entries = {}
    Config.sourceFile = filename

    local handle = loadXMLFile("UP_vehiclesConfig", filename)
    if handle == 0 or handle == nil then
        if UP.err ~= nil then
            UP.err("could not load config '" .. tostring(filename) .. "'")
        end
        return false
    end

    local count = 0
    local i = 0
    while hasXMLProperty(handle, string.format("universalPassengers.vehicles.vehicle(%d)", i)) do
        local key = string.format("universalPassengers.vehicles.vehicle(%d)", i)
        local entry = parseVehicle(handle, key)

        if entry.filename ~= "" then
            local normalized = Config.normalizeFilename(entry.filename)
            Config.entries[normalized] = entry
            count = count + 1
        end

        i = i + 1
    end

    delete(handle)
    Config.loaded = true

    if UP.log ~= nil then
        UP.log(string.format("config loaded: %d vehicle entries", count))
    end

    return true
end

---Find the config entry for a vehicle.
-- @param table vehicle
-- @return table|nil entry
function Config.findEntry(vehicle)
    if vehicle == nil then
        return nil
    end
    if not Config.loaded then
        return nil
    end

    local normalized = Config.normalizeFilename(vehicle.configFileName)
    local entry = Config.entries[normalized]
    if entry ~= nil then
        return entry
    end

    -- Also tolerate entries that omit the leading "data/" in the config.
    if normalized:sub(1, 5) == "data/" then
        entry = Config.entries[normalized:sub(6)]
    end
    return entry
end

---Ensure the config is loaded once; returns false when loading failed.
-- @param string modDir
-- @return boolean
function Config.ensureLoaded(modDir)
    if Config.loaded then
        return true
    end
    return Config.load(modDir .. "config/vehicles.xml")
end
