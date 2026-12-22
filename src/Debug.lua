--[[
    FS25 Universal Passengers
    Phase 0: in-mod passenger seat debug preview toggle.

    Key binding (modDesc.xml): Left Ctrl + F7 (UP_TOGGLE_DEBUG_SEATS).

    Invokes the same logic as EnterablePassenger.consoleCommandDebugPassengerSeat()
    (which is only reachable via the game console): toggles
    EnterablePassenger.DEBUG_ACTIVE and renders test characters in every
    passenger seat of the vehicle the local player is currently in.
]]

UP = UP or {}
UP.Debug = UP.Debug or {}

local Debug = UP.Debug

Debug.playerTarget = nil
Debug.vehicleTarget = nil

---Toggle the same debug character preview as the vanilla console command.
function Debug.toggle()
    local ep = EnterablePassenger
    if ep == nil then
        if UP.warn ~= nil then
            UP.warn("debug toggle: EnterablePassenger not available")
        end
        return
    end

    if type(ep.consoleCommandDebugPassengerSeat) == "function" then
        -- Preferred path: stay in lockstep with whatever the game version does.
        ep.consoleCommandDebugPassengerSeat()
    else
        -- Fallback: replicate EnterablePassenger.consoleCommandDebugPassengerSeat
        -- exactly (verbose comments kept out of the hot path).
        ep.DEBUG_ACTIVE = not ep.DEBUG_ACTIVE

        local player = g_localPlayer
        local vehicle = player ~= nil and player:getCurrentVehicle() or nil
        if vehicle ~= nil and vehicle.spec_enterablePassenger ~= nil then
            local seats = vehicle.spec_enterablePassenger.passengerSeats or {}
            if ep.DEBUG_ACTIVE then
                for seatIndex = 1, #seats do
                    vehicle:setPassengerSeatCharacter(seatIndex, vehicle:getUserPlayerStyle())
                end
            else
                for seatIndex = 1, #seats do
                    vehicle:setPassengerSeatCharacter(seatIndex, nil)
                end
            end
        end

        Logging.info("Passenger Seat Debug: %s", tostring(ep.DEBUG_ACTIVE))
    end

    if UP.log ~= nil then
        UP.log(string.format("debug seat preview: %s", tostring(ep.DEBUG_ACTIVE == true)))
    end
end

local function onAction()
    Debug.toggle()
end

if g_dedicatedServer == nil then
    if UP.InputUtil ~= nil then
        local playerContext = PlayerInputComponent ~= nil and PlayerInputComponent.INPUT_CONTEXT_NAME or "PLAYER"
        local vehicleContext = Vehicle ~= nil and Vehicle.INPUT_CONTEXT_NAME or "VEHICLE"
        local options = {
            text = "Toggle passenger seat debug preview",
            logLabel = "debug action registered: ",
            priority = GS_PRIO_LOW,
            visible = true
        }

        Debug.playerTarget = UP.InputUtil.createTarget(playerContext, onAction)
        Debug.vehicleTarget = UP.InputUtil.createTarget(vehicleContext, onAction)

        UP.InputUtil.addAction(playerContext, Debug.playerTarget, "UP_TOGGLE_DEBUG_SEATS", options)
        UP.InputUtil.addAction(vehicleContext, Debug.vehicleTarget, "UP_TOGGLE_DEBUG_SEATS", options)
    elseif UP.warn ~= nil then
        UP.warn("InputUtil unavailable; debug key disabled")
    end
elseif UP.log ~= nil then
    UP.log("dedicated server detected; debug input hooks skipped")
end
