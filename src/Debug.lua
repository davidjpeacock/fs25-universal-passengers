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

Debug.inFlight = false
Debug.eventIds = {}
Debug.registerWarned = false
Debug.registerLogged = false

---Create a per-context forwarding target.
-- InputBinding keys events by action + target + trigger shape. Using a distinct
-- target for PLAYER and VEHICLE keeps their event handles independent so one
-- context teardown cannot clobber the other context's registration.
-- @param string contextName
-- @return table target
local function createTarget(contextName)
    local target = { contextName = contextName }

    function target:onAction(actionName, inputValue, callbackState, isAnalog, isMouse, deviceCategory, binding)
        -- Ignore key-up / zero-value events.
        if inputValue ~= nil and inputValue <= 0 then
            return
        end
        Debug.toggle()
    end

    return target
end

Debug.playerTarget = createTarget("PLAYER")
Debug.vehicleTarget = createTarget("VEHICLE")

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

---Find this mod's event for an action in a named input context.
-- @param table binding
-- @param string contextName
-- @param string actionName
-- @param table target
-- @return table|nil event
local function findEvent(binding, contextName, actionName, target)
    local contexts = binding.contexts
    if type(contexts) ~= "table" then
        return nil
    end

    local context = contexts[contextName]
    if type(context) ~= "table" or type(context.actionEvents) ~= "table" then
        return nil
    end

    local action = binding.nameActions ~= nil and binding.nameActions[actionName] or nil
    if action == nil then
        return nil
    end

    local events = context.actionEvents[action]
    if type(events) ~= "table" then
        return nil
    end

    for i = 1, #events do
        local event = events[i]
        if event ~= nil and event.actionName == actionName and event.targetObject == target then
            return event
        end
    end

    return nil
end

---Ensure the debug action is registered in the given input context.
-- @param table binding
-- @param string contextName
-- @param table target
function Debug.ensureRegistered(binding, contextName, target)
    if binding == nil or InputAction == nil then
        return
    end

    local actionName = InputAction.UP_TOGGLE_DEBUG_SEATS
    if actionName == nil then
        if not Debug.registerWarned and UP.warn ~= nil then
            Debug.registerWarned = true
            UP.warn("InputAction.UP_TOGGLE_DEBUG_SEATS missing; check modDesc <actions>")
        end
        return
    end

    local existing = findEvent(binding, contextName, actionName, target)
    if existing ~= nil then
        Debug.eventIds[contextName] = existing.id
        binding:setActionEventActive(existing.id, true)
        return
    end

    Debug.inFlight = true
    local opened = false
    local ok, err = pcall(function()
        binding:beginActionEventsModification(contextName)
        opened = true

        local success, eventId = binding:registerActionEvent(
            actionName, target, target.onAction,
            false, true, false, true, nil, false
        )

        if success and eventId ~= nil and eventId ~= "" then
            Debug.eventIds[contextName] = eventId
            binding:setActionEventActive(eventId, true)
            binding:setActionEventText(eventId, "Toggle passenger seat debug preview")
            binding:setActionEventTextPriority(eventId, GS_PRIO_LOW)
            -- Keep vanilla help/HUD untouched; the key is documented in README/plan.
            binding:setActionEventTextVisibility(eventId, false)

            if not Debug.registerLogged and UP.log ~= nil then
                Debug.registerLogged = true
                UP.log("debug action registered: " .. tostring(actionName))
            end
        elseif not Debug.registerWarned and UP.warn ~= nil then
            Debug.registerWarned = true
            UP.warn("could not register debug action in context " .. tostring(contextName))
        end
    end)

    if opened then
        local closeOk, closeErr = pcall(binding.endActionEventsModification, binding)
        if not closeOk then
            if UP.warn ~= nil then
                UP.warn("failed to close action registration context: " .. tostring(closeErr))
            end
        end
    end

    Debug.inFlight = false

    if not ok and UP.warn ~= nil then
        UP.warn("debug action registration failed: " .. tostring(err))
    end
end

---Install input hooks at mod load time (before mission/player/vehicles exist).
local function installInputHooks()
    if PlayerInputComponent ~= nil and type(PlayerInputComponent.registerActionEvents) == "function" then
        local original = PlayerInputComponent.registerActionEvents
        PlayerInputComponent.registerActionEvents = function(inputComponent, ...)
            local result = original(inputComponent, ...)

            if not Debug.inFlight and inputComponent ~= nil then
                local player = inputComponent.player
                if player ~= nil and player.isOwner then
                    local ok, err = pcall(Debug.ensureRegistered, g_inputBinding, PlayerInputComponent.INPUT_CONTEXT_NAME, Debug.playerTarget)
                    if not ok and UP.warn ~= nil then
                        UP.warn("PLAYER input registration error: " .. tostring(err))
                    end
                end
            end

            return result
        end
    elseif UP.warn ~= nil then
        UP.warn("PlayerInputComponent.registerActionEvents unavailable; on-foot debug key disabled")
    end

    if InputBinding ~= nil and type(InputBinding.endActionEventsModification) == "function" then
        local original = InputBinding.endActionEventsModification
        InputBinding.endActionEventsModification = function(binding, ignoreCheck)
            local contextName = nil
            if binding ~= nil and binding.registrationContext ~= nil
                and binding.registrationContext ~= InputBinding.NO_REGISTRATION_CONTEXT then
                contextName = binding.registrationContext.name
            end

            local result = original(binding, ignoreCheck)

            if not Debug.inFlight and Vehicle ~= nil and contextName == Vehicle.INPUT_CONTEXT_NAME
                and g_localPlayer ~= nil and g_localPlayer.isOwner then
                local ok, err = pcall(Debug.ensureRegistered, binding, Vehicle.INPUT_CONTEXT_NAME, Debug.vehicleTarget)
                if not ok and UP.warn ~= nil then
                    UP.warn("VEHICLE input registration error: " .. tostring(err))
                end
            end

            return result
        end
    elseif UP.warn ~= nil then
        UP.warn("InputBinding.endActionEventsModification unavailable; in-vehicle debug key disabled")
    end
end

if g_dedicatedServer == nil then
    installInputHooks()
elseif UP.log ~= nil then
    UP.log("dedicated server detected; debug input hooks skipped")
end
