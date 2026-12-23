--[[
    FS25 Universal Passengers
    InputUtil: shared input-action registration plumbing for the PLAYER and
    VEHICLE contexts. Factored out of Debug.lua so Tuning.lua can register its
    own actions with the same late-bound context hooks.

    Actions are declared with addAction() at mod load time; the actual event
    registration happens once a player/vehicle input context is created.
]]

UP = UP or {}
UP.InputUtil = UP.InputUtil or {}

local InputUtil = UP.InputUtil

InputUtil.inFlight = false
InputUtil.specs = {}
InputUtil.bindings = {}
InputUtil.warned = {}
InputUtil.logged = {}

---Map a runtime input context name to a stable logical key.
-- @param string contextName
-- @return string
function InputUtil.resolveContextName(contextName)
    if PlayerInputComponent ~= nil and contextName == PlayerInputComponent.INPUT_CONTEXT_NAME then
        return "PLAYER"
    end
    if Vehicle ~= nil and contextName == Vehicle.INPUT_CONTEXT_NAME then
        return "VEHICLE"
    end
    return contextName
end

---Create a per-context forwarding target.
-- InputBinding keys events by action + target + trigger shape, so each module
-- gets its own target per context to keep event handles independent.
-- @param string contextName
-- @param function handler Called as handler(actionName, inputValue, ...)
-- @return table target
function InputUtil.createTarget(contextName, handler)
    local target = {
        contextName = contextName,
        actionHandler = handler,
        eventIds = {}
    }

    function target:onAction(actionName, inputValue, callbackState, isAnalog, isMouse, deviceCategory, binding)
        -- Ignore key-up / zero-value events.
        if inputValue ~= nil and inputValue <= 0 then
            return
        end
        if self.actionHandler ~= nil then
            self.actionHandler(actionName, inputValue, callbackState, isAnalog, isMouse, deviceCategory, binding)
        end
    end

    return target
end

---Declare an action to be registered in a given input context.
-- @param string contextName "PLAYER" / "VEHICLE" / PlayerInputComponent.INPUT_CONTEXT_NAME etc.
-- @param table target Target created by createTarget
-- @param string actionKey Name from modDesc <actions>, e.g. "UP_TOGGLE_DEBUG_SEATS"
-- @param table|nil options {text, logLabel, priority, visible}
function InputUtil.addAction(contextName, target, actionKey, options)
    options = options or {}
    local contextKey = InputUtil.resolveContextName(contextName)
    InputUtil.specs[contextKey] = InputUtil.specs[contextKey] or {}
    table.insert(InputUtil.specs[contextKey], {
        target = target,
        actionKey = actionKey,
        text = options.text or actionKey,
        logLabel = options.logLabel,
        priority = options.priority,
        visible = options.visible == true
    })
end

---Map an action value passed to onAction back to its InputAction key.
-- @param any actionName
-- @return string|nil key
function InputUtil.resolveActionKey(actionName)
    if type(actionName) == "string" then
        return actionName
    end
    if InputAction ~= nil then
        for key, value in pairs(InputAction) do
            if value == actionName then
                return key
            end
        end
    end
    return nil
end

---Find a mod action event in a named input context.
-- @param table binding
-- @param string contextName
-- @param any actionName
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

---Resolve an InputAction key, warning once if it is unavailable.
-- @param string actionKey
-- @return any|nil actionName
local function resolveAction(actionKey)
    local actionName = nil
    if InputAction ~= nil then
        actionName = InputAction[actionKey]
    end
    if actionName == nil and not InputUtil.warned[actionKey] and UP.warn ~= nil then
        InputUtil.warned[actionKey] = true
        UP.warn("InputAction." .. tostring(actionKey) .. " missing; check modDesc <actions>")
    end
    return actionName
end

---Ensure all declared actions for a context are registered on a binding.
-- @param table binding g_inputBinding
-- @param string contextName
function InputUtil.ensureRegistered(binding, contextName)
    if binding == nil or InputAction == nil then
        return
    end

    local contextKey = InputUtil.resolveContextName(contextName)
    local specs = InputUtil.specs[contextKey]
    if specs == nil or #specs == 0 then
        return
    end
    InputUtil.bindings[contextKey] = binding

    local pending = {}
    for _, spec in ipairs(specs) do
        local actionName = resolveAction(spec.actionKey)
        if actionName ~= nil then
            local existing = findEvent(binding, contextName, actionName, spec.target)
            if existing ~= nil then
                spec.target.eventIds[spec.actionKey] = existing.id
                binding:setActionEventActive(existing.id, true)
            else
                table.insert(pending, {spec = spec, actionName = actionName})
            end
        end
    end

    if #pending == 0 then
        return
    end

    InputUtil.inFlight = true
    local opened = false
    local ok, err = pcall(function()
        binding:beginActionEventsModification(contextName)
        opened = true

        for _, item in ipairs(pending) do
            local spec = item.spec
            local actionName = item.actionName
            local target = spec.target
            local success, eventId = binding:registerActionEvent(
                actionName, target, target.onAction,
                false, true, false, true, nil, false
            )

            if success and eventId ~= nil and eventId ~= "" then
                target.eventIds[spec.actionKey] = eventId
                binding:setActionEventActive(eventId, true)
                binding:setActionEventText(eventId, spec.text)
                binding:setActionEventTextPriority(eventId, spec.priority or (GS_PRIO_LOW or 0))
                binding:setActionEventTextVisibility(eventId, spec.visible == true)

                local logKey = tostring(actionName) .. "@" .. tostring(contextName)
                if not InputUtil.logged[logKey] then
                    InputUtil.logged[logKey] = true
                    if UP.log ~= nil then
                        UP.log(string.format("%s%s (%s)",
                            spec.logLabel or "input action registered: ",
                            tostring(actionName), tostring(contextName)))
                    end
                end
            else
                local warnKey = tostring(actionName) .. "@" .. tostring(contextName)
                if not InputUtil.warned[warnKey] and UP.warn ~= nil then
                    InputUtil.warned[warnKey] = true
                    UP.warn(string.format("could not register action '%s' in context %s",
                        tostring(actionName), tostring(contextName)))
                end
            end
        end
    end)

    if opened then
        local closeOk, closeErr = pcall(binding.endActionEventsModification, binding)
        if not closeOk and UP.warn ~= nil then
            UP.warn("failed to close action registration context: " .. tostring(closeErr))
        end
    end

    InputUtil.inFlight = false

    if not ok and UP.warn ~= nil then
        UP.warn("action registration failed: " .. tostring(err))
    end
end

---Update the Help Menu label of an action in all registered contexts.
-- @param string actionKey
-- @param string text
-- @return boolean updated
function InputUtil.setActionText(actionKey, text)
    local updated = false
    for contextKey, specs in pairs(InputUtil.specs) do
        local binding = InputUtil.bindings[contextKey]
        for _, spec in ipairs(specs) do
            if spec.actionKey == actionKey then
                spec.text = text
                if binding ~= nil and spec.target.eventIds ~= nil then
                    local eventId = spec.target.eventIds[actionKey]
                    if eventId ~= nil then
                        pcall(binding.setActionEventText, binding, eventId, text)
                    end
                end
                updated = true
            end
        end
    end
    return updated
end

---Update Help Menu visibility of an action in all registered contexts.
-- @param string actionKey
-- @param boolean visible
-- @return boolean updated
function InputUtil.setActionVisible(actionKey, visible)
    visible = visible == true
    local updated = false
    for contextKey, specs in pairs(InputUtil.specs) do
        local binding = InputUtil.bindings[contextKey]
        for _, spec in ipairs(specs) do
            if spec.actionKey == actionKey then
                spec.visible = visible
                if binding ~= nil and spec.target.eventIds ~= nil then
                    local eventId = spec.target.eventIds[actionKey]
                    if eventId ~= nil then
                        pcall(binding.setActionEventTextVisibility, binding, eventId, visible)
                    end
                end
                updated = true
            end
        end
    end
    return updated
end

---Install input hooks at mod load time (before mission/player/vehicles exist).
local function installInputHooks()
    if PlayerInputComponent ~= nil and type(PlayerInputComponent.registerActionEvents) == "function" then
        local original = PlayerInputComponent.registerActionEvents
        PlayerInputComponent.registerActionEvents = function(inputComponent, ...)
            local result = original(inputComponent, ...)

            if not InputUtil.inFlight and inputComponent ~= nil then
                local player = inputComponent.player
                if player ~= nil and player.isOwner then
                    local ok, err = pcall(InputUtil.ensureRegistered, g_inputBinding, PlayerInputComponent.INPUT_CONTEXT_NAME)
                    if not ok and UP.warn ~= nil then
                        UP.warn("PLAYER input registration error: " .. tostring(err))
                    end
                end
            end

            return result
        end
    elseif UP.warn ~= nil then
        UP.warn("PlayerInputComponent.registerActionEvents unavailable; on-foot keys disabled")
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

            if not InputUtil.inFlight and Vehicle ~= nil and contextName == Vehicle.INPUT_CONTEXT_NAME
                and g_localPlayer ~= nil and g_localPlayer.isOwner then
                local ok, err = pcall(InputUtil.ensureRegistered, binding, Vehicle.INPUT_CONTEXT_NAME)
                if not ok and UP.warn ~= nil then
                    UP.warn("VEHICLE input registration error: " .. tostring(err))
                end
            end

            return result
        end
    elseif UP.warn ~= nil then
        UP.warn("InputBinding.endActionEventsModification unavailable; in-vehicle keys disabled")
    end
end

if g_dedicatedServer == nil then
    installInputHooks()
elseif UP.log ~= nil then
    UP.log("dedicated server detected; input hooks skipped")
end
