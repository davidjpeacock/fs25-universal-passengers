--[[
    FS25 Universal Passengers
    ScaleProbe: scripted batch capture harness (console command upScaleProbeBatch).
    Enables preview if needed, waits for a passenger model, then per STEPS entry
    runs optional step.apply(step, ctx) protected via UP.safeCall, holds, and captures fixed
    views side/front/driver to modSettings/UniversalPassengers/probe_<id>_<view>.png.
    Async sandbox-safe validation (fileExists/getFileSize; never io.open) marks
    zero valid captures INVALID. Session-only local state; no-op on dedicated servers.
]]
UP = UP or {}
UP.ScaleProbe = UP.ScaleProbe or {}
local ScaleProbe = UP.ScaleProbe
ScaleProbe.HOLD_MS = 3000
ScaleProbe.SCREENSHOT_DELAY_MS = 1500
ScaleProbe.SCREENSHOT_VALIDATE_MS = 2500
ScaleProbe.CAPTURE_VIEWS = {"side", "front", "driver"}
ScaleProbe.PREPARE_TIMEOUT_MS = 15000
ScaleProbe.PREPARE_STYLE_GRACE_MS = 5000
ScaleProbe.REGISTER_WARNED = false
-- Agent-editable capture steps. Optional apply(step, ctx) runs protected via UP.safeCall;
-- ctx: vehicle, seatIndex, seat, vehicleCharacter, playerModel, anchorNode,
-- rig, stepIndex, views.
ScaleProbe.STEPS = {{id = "baseline"}}
ScaleProbe.running = false
local function log(message)
    if UP.log ~= nil then UP.log("[UPPROBE] " .. tostring(message)) end
end
local function warn(message)
    if UP.warn ~= nil then UP.warn("[UPPROBE] " .. tostring(message)) end
end
local function formatNumber(value)
    if value == nil then return "n/a" end
    if math.abs(value) < 0.00005 then value = 0 end
    local text = string.format("%.4f", value):gsub("0+$", ""):gsub("%.$", "")
    return text == "-0" and "0" or text
end
local function isLiveNode(node)
    if node == nil or node == 0 then return false end
    if type(entityExists) ~= "function" then return true end
    local ok, exists = UP.safeCall(entityExists, node)
    return ok and exists == true
end
local function getNodeName(node)
    if node == nil or node == 0 then return "?" end
    local ok, name = UP.safeCall(getName, node)
    return ok and name ~= nil and tostring(name) or "?"
end
local function getVehicleLabel(vehicle)
    if UP.Debug ~= nil and type(UP.Debug.getVehicleLabel) == "function" then return UP.Debug.getVehicleLabel(vehicle) end
    local filename = tostring(vehicle ~= nil and vehicle.configFileName or "unknown"):gsub("\\", "/")
    return filename:match("([^/]+)$") or filename
end
local function getAnchorNode(vehicle, seatIndex, seat)
    local record = UP.SeatInjector ~= nil and UP.SeatInjector.injectedVehicles[vehicle] or nil
    local rig = type(record) == "table" and record.rigs ~= nil and record.rigs[seatIndex] or nil
    if rig ~= nil and rig.nodes ~= nil and isLiveNode(rig.nodes.character) then return rig.nodes.character, rig end
    if seat ~= nil and seat.vehicleCharacter ~= nil then return seat.vehicleCharacter.characterNode, rig end
    return nil, rig
end
local function findProbeTarget(vehicle, requireStyleReady)
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    local seats = spec ~= nil and spec.passengerSeats or nil
    if seats == nil then return nil end
    for i, seat in ipairs(seats) do
        local vc = seat ~= nil and seat.vehicleCharacter or nil
        local model = vc ~= nil and vc.playerModel or nil
        if model ~= nil and isLiveNode(model.rootNode) and isLiveNode(model.skeleton) and isLiveNode(model.mesh) then
            local styleReady = vc.isStyleLoaded == true or model.isStyleFullyLoaded == true
            if not requireStyleReady or styleReady then return i, seat, vc, model end
        end
    end
    return nil
end
-- Sandbox-safe screenshot validation: never calls io.open.
local function validateScreenshotFile(path)
    local exists = nil
    if type(fileExists) == "function" then
        local ok, result = UP.safeCall(fileExists, path)
        if ok then exists = result == true end
    end
    if exists == false then return false, 0, "missing" end
    if type(getFileSize) == "function" then
        local ok, size = UP.safeCall(getFileSize, path)
        if ok and type(size) == "number" then
            if size <= 0 then return false, 0, "empty" end
            return true, size, "getFileSize"
        end
    end
    return exists == true and true or false, 0, exists == true and "fileExists" or "unverified"
end
local function getShotDirectory()
    if type(getUserProfileAppPath) ~= "function" then return nil end
    local ok, base = UP.safeCall(getUserProfileAppPath)
    if not ok or base == nil then return nil end
    local modSettings = base .. "modSettings/"
    local dir = modSettings .. "UniversalPassengers/"
    if type(createFolder) == "function" then
        UP.safeCall(createFolder, modSettings)
        UP.safeCall(createFolder, dir)
    end
    return dir
end
local function finalizeScreenshot(stepId, view, okResult, method, size, path, activeName, reason)
    if okResult then
        ScaleProbe.screenshotsOk = (ScaleProbe.screenshotsOk or 0) + 1
    else
        ScaleProbe.screenshotsFailed = (ScaleProbe.screenshotsFailed or 0) + 1
        if not ScaleProbe.screenshotWarned then
            ScaleProbe.screenshotWarned = true
            log("screenshot failed: " .. tostring(reason))
        end
    end
    local suffix = (not okResult and reason ~= nil) and (" reason=" .. tostring(reason)) or ""
    log(string.format("screenshot %s view=%s result=%s method=%s size=%d path=%s activeCam=%s%s",
        tostring(stepId), tostring(view or "?"), okResult and "ok" or "fail",
        tostring(method or "none"), size or 0, path ~= nil and path or "none",
        tostring(activeName or "nil"), suffix))
end
local function prepareInspectCamera()
    if UP.Tuning == nil then
        ScaleProbe.inspectReady, ScaleProbe.screenshotStatus = false, "unavailable"
        log("screenshots unavailable: inspect camera not verified active (Tuning unavailable)")
        return
    end
    local hadSession = UP.Tuning.session ~= nil
    local callOk, startOk, message = UP.safeCall(UP.Tuning.startInspect)
    if callOk and startOk == true then
        ScaleProbe.inspectReady = true
        if ScaleProbe.preInspect ~= true then ScaleProbe.startedInspect = true end
        if not hadSession and UP.Tuning.session ~= nil then ScaleProbe.createdSession = true end
    else
        ScaleProbe.inspectReady, ScaleProbe.screenshotStatus = false, "unavailable"
        if not hadSession and UP.Tuning.session ~= nil then ScaleProbe.createdSession = true end
        local detail = callOk and message or startOk
        local suffix = (detail ~= nil and tostring(detail) ~= "") and (" (" .. tostring(detail) .. ")") or ""
        log("screenshots unavailable: inspect camera not verified active" .. suffix)
    end
end
-- Two-phase capture start: switch inspect view, launch renderScreenshot
-- (saveScreenshot fallback), return a pending shot validated per frame.
local function startScreenshot(stepId, view)
    local activeName, poseOk, viewReason = "nil", false, nil
    if ScaleProbe.inspectReady and UP.Tuning ~= nil then
        if type(UP.Tuning.setInspectView) == "function" then
            local ok, switched, msg = UP.safeCall(UP.Tuning.setInspectView, view)
            if not ok then viewReason = "inspect view switch error: " .. tostring(switched)
            elseif switched ~= true then viewReason = string.format("inspect view '%s' unavailable: %s", tostring(view), tostring(msg)) end
        else viewReason = "inspect view switching unavailable" end
        if viewReason == nil and type(UP.Tuning.refreshInspect) == "function" then
            local ok, activeOk, name = UP.safeCall(UP.Tuning.refreshInspect)
            if ok then poseOk, activeName = activeOk == true, tostring(name or "nil") else activeName = "error" end
        end
    end
    local function fail(reason, method, path)
        return {immediateFail = true, view = view, reason = reason, method = method or "none", path = path, activeName = activeName}
    end
    if not ScaleProbe.inspectReady then return fail("inspect not ready", nil, nil) end
    if viewReason ~= nil then return fail(viewReason, nil, nil) end
    if not poseOk then return fail("inspect camera not active", nil, nil) end
    local dir = getShotDirectory()
    if dir == nil then return fail("profile path unavailable", nil, nil) end
    local path = string.format("%sprobe_%s_%s.png", dir, tostring(stepId), tostring(view))
    local method, callReason = nil, nil
    if type(renderScreenshot) == "function" then
        method = "render_png"
        log(string.format("screenshot %s view=%s attempt method=render_png path=%s", tostring(stepId), tostring(view), path))
        local ok, result = UP.safeCall(renderScreenshot, path, 1920, 1080, 1920 / 1080, "png", 0, 0.0, 0.0, 0.0, 0.0, 3, 12, false)
        if not ok then callReason = "renderScreenshot error: " .. tostring(result)
        elseif result == false then callReason = "renderScreenshot returned false" end
        if callReason ~= nil then
            log(string.format("screenshot %s view=%s render_png failed (%s), falling back to saveScreenshot", tostring(stepId), tostring(view), tostring(callReason)))
        end
    end
    if method == nil or callReason ~= nil then
        if type(saveScreenshot) ~= "function" then
            return fail(method == nil and "renderScreenshot/saveScreenshot unavailable" or (callReason .. "; saveScreenshot unavailable"), method, path)
        end
        method = "saveScreenshot"
        log(string.format("screenshot %s view=%s attempt method=saveScreenshot path=%s", tostring(stepId), tostring(view), path))
        local ok, result = UP.safeCall(saveScreenshot, path)
        if not ok then callReason = "saveScreenshot error: " .. tostring(result)
        elseif result == false then callReason = "saveScreenshot returned false"
        else callReason = nil end
    end
    return {view = view, path = path, method = method, elapsed = 0, activeName = activeName, callReason = callReason}
end
local function updatePendingShot(step, dt)
    local pending = step.pendingShot
    if pending == nil then return end
    pending.elapsed = (pending.elapsed or 0) + dt
    local valid, fileSize, how = validateScreenshotFile(pending.path)
    if valid then
        finalizeScreenshot(step.id, pending.view, true, pending.method, fileSize or 0, pending.path, pending.activeName, nil)
    elseif pending.elapsed >= ScaleProbe.SCREENSHOT_VALIDATE_MS then
        local reason = pending.callReason or ("file validation failed (" .. tostring(how) .. ")")
        finalizeScreenshot(step.id, pending.view, false, pending.method, 0, pending.path, pending.activeName, reason)
    else return end
    step.pendingShot = nil
    step.captureIndex = (step.captureIndex or 0) + 1
end
local function formatScreenshotSummary()
    local okCount, failedCount = ScaleProbe.screenshotsOk or 0, ScaleProbe.screenshotsFailed or 0
    local status = okCount > 0 and "OK" or "FAIL"
    local extra = ScaleProbe.screenshotStatus == "unavailable" and ", unavailable" or ""
    return string.format("screenshots=%s (ok=%d, failed=%d%s)", status, okCount, failedCount, extra)
end
local function isRunInvalid()
    return (ScaleProbe.screenshotsOk or 0) == 0
end
local function logSummary()
    log(string.format("summary: %s", formatScreenshotSummary()))
    if isRunInvalid() then log("INVALID (no valid visual evidence)") end
end
local function advanceStep()
    ScaleProbe.stepIndex = (ScaleProbe.stepIndex or 0) + 1
    ScaleProbe.currentStep, ScaleProbe.phase, ScaleProbe.holdElapsed = nil, "next", 0
end
local function startStep()
    local step = ScaleProbe.stepQueue ~= nil and ScaleProbe.stepQueue[ScaleProbe.stepIndex] or nil
    if step == nil then ScaleProbe.finish(true); return end
    ScaleProbe.currentStep = step
    step.pendingShot, step.captureIndex, step.cameraReassertLogged = nil, 0, false
    step.id = step.id or tostring(ScaleProbe.stepIndex)
    if type(step.apply) == "function" then
        local ctx = {
            vehicle = ScaleProbe.vehicle, seatIndex = ScaleProbe.seatIndex, seat = ScaleProbe.seat,
            vehicleCharacter = ScaleProbe.vehicleCharacter, playerModel = ScaleProbe.playerModel,
            anchorNode = ScaleProbe.anchorNode, rig = ScaleProbe.rig,
            stepIndex = ScaleProbe.stepIndex, views = ScaleProbe.CAPTURE_VIEWS
        }
        local ok, err = UP.safeCall(step.apply, step, ctx)
        if not ok then
            log(string.format("%s apply failed: %s", tostring(step.id), tostring(err)))
            advanceStep()
            return
        end
    end
    ScaleProbe.phase, ScaleProbe.holdElapsed, ScaleProbe.holdFrames = "hold", 0, 0
    if ScaleProbe.inspectReady then log(string.format("capture %s in 3..2..1", tostring(step.id))) end
end
local function updateInternal(dt)
    if not ScaleProbe.running then return end
    dt = tonumber(dt) or 0
    if ScaleProbe.phase == "prepare" then
        ScaleProbe.prepareElapsed = (ScaleProbe.prepareElapsed or 0) + dt
        local seatIndex, seat, vc, model = findProbeTarget(ScaleProbe.vehicle, true)
        if seatIndex == nil and ScaleProbe.prepareElapsed >= ScaleProbe.PREPARE_STYLE_GRACE_MS then
            seatIndex, seat, vc, model = findProbeTarget(ScaleProbe.vehicle, false)
            if seatIndex ~= nil then log(string.format("model ready (style not fully loaded after %sms, proceeding)", formatNumber(ScaleProbe.PREPARE_STYLE_GRACE_MS))) end
        end
        if seatIndex ~= nil then
            ScaleProbe.seatIndex, ScaleProbe.seat, ScaleProbe.vehicleCharacter, ScaleProbe.playerModel = seatIndex, seat, vc, model
            ScaleProbe.anchorNode, ScaleProbe.rig = getAnchorNode(ScaleProbe.vehicle, seatIndex, seat)
            log(string.format("model ready: seat %d model='%s' skeleton='%s' mesh='%s'", seatIndex, getNodeName(model.rootNode), getNodeName(model.skeleton), getNodeName(model.mesh)))
            prepareInspectCamera()
            ScaleProbe.stepIndex, ScaleProbe.phase = 1, "next"
            return
        end
        if ScaleProbe.prepareElapsed >= ScaleProbe.PREPARE_TIMEOUT_MS then
            log(string.format("aborted: character model not loaded within %sms", formatNumber(ScaleProbe.PREPARE_TIMEOUT_MS)))
            ScaleProbe.finish(false)
        end
        return
    end
    if ScaleProbe.phase == "next" then
        if ScaleProbe.currentStep == nil then startStep() end
        return
    end
    if ScaleProbe.phase ~= "hold" then return end
    local step = ScaleProbe.currentStep
    if step == nil then ScaleProbe.phase = "next"; return end
    ScaleProbe.holdElapsed = (ScaleProbe.holdElapsed or 0) + dt
    ScaleProbe.holdFrames = (ScaleProbe.holdFrames or 0) + 1
    if ScaleProbe.inspectReady and UP.Tuning ~= nil and type(UP.Tuning.refreshInspect) == "function" then
        local ok, _, activeName, reasserted = UP.safeCall(UP.Tuning.refreshInspect)
        if ok and reasserted == true and not step.cameraReassertLogged then
            step.cameraReassertLogged = true
            log(string.format("%s camera reasserted (active=%s)", tostring(step.id), tostring(activeName)))
        end
    end
    if step.pendingShot ~= nil then updatePendingShot(step, dt) end
    local views = ScaleProbe.CAPTURE_VIEWS or {}
    if ScaleProbe.inspectReady and step.pendingShot == nil and ScaleProbe.holdElapsed >= ScaleProbe.SCREENSHOT_DELAY_MS
        and (ScaleProbe.holdFrames or 0) >= 1 and (step.captureIndex or 0) < #views then
        local view = views[(step.captureIndex or 0) + 1]
        local pending = startScreenshot(step.id, view)
        if pending.immediateFail then
            finalizeScreenshot(step.id, view, false, pending.method, 0, pending.path, pending.activeName, pending.reason)
            step.captureIndex = (step.captureIndex or 0) + 1
        else step.pendingShot = pending end
    end
    local complete = not ScaleProbe.inspectReady or (step.captureIndex or 0) >= #views
    if ScaleProbe.holdElapsed >= ScaleProbe.HOLD_MS and step.pendingShot == nil and complete then advanceStep() end
end
---Stop the probe, stop the inspect camera and restore preview state.
function ScaleProbe.finish(success)
    if not ScaleProbe.running and ScaleProbe.phase == nil then return end
    if ScaleProbe.createdSession and UP.Tuning ~= nil then UP.safeCall(UP.Tuning.stop)
    elseif ScaleProbe.startedInspect and UP.Tuning ~= nil then UP.safeCall(UP.Tuning.stopInspect) end
    if ScaleProbe.preActive == false and EnterablePassenger ~= nil and EnterablePassenger.DEBUG_ACTIVE == true and UP.Debug ~= nil then UP.safeCall(UP.Debug.toggle) end
    if g_currentMission ~= nil and type(g_currentMission.removeUpdateable) == "function" then UP.safeCall(g_currentMission.removeUpdateable, g_currentMission, ScaleProbe) end
    if success and not ScaleProbe.summaryLogged then ScaleProbe.summaryLogged = true; UP.safeCall(logSummary) end
    ScaleProbe.running, ScaleProbe.phase, ScaleProbe.currentStep = false, nil, nil
    local summary = formatScreenshotSummary()
    if success then log(string.format("done %s%s", summary, isRunInvalid() and " INVALID (no valid visual evidence)" or ""))
    else log(string.format("done (aborted) %s", summary)) end
    ScaleProbe.inspectReady, ScaleProbe.stepQueue = false, nil
end
---Start the scripted batch capture session.
function ScaleProbe.runBatch()
    if g_dedicatedServer ~= nil then return false, "unavailable on dedicated server" end
    if ScaleProbe.running then return false, "probe already running" end
    if UP.Debug == nil or type(UP.Debug.resolveTargetVehicle) ~= "function" then return false, "Debug module unavailable" end
    if EnterablePassenger == nil then return false, "EnterablePassenger unavailable" end
    if g_currentMission == nil or type(g_currentMission.addUpdateable) ~= "function" then return false, "mission addUpdateable unavailable" end
    local stepQueue = {}
    if type(ScaleProbe.STEPS) == "table" then
        for i, step in ipairs(ScaleProbe.STEPS) do
            if type(step) == "table" then
                local copy = {}
                for k, v in pairs(step) do copy[k] = v end
                copy.id = copy.id or tostring(i)
                stepQueue[#stepQueue + 1] = copy
            end
        end
    end
    if #stepQueue == 0 then local message = "no capture steps configured"; warn(message); return false, message end
    local vehicle = UP.Debug.resolveTargetVehicle()
    if vehicle == nil then local message = "no vehicle with passenger seats within 20 m"; warn(message); return false, message end
    local preActive = EnterablePassenger.DEBUG_ACTIVE == true
    local preInspect = UP.Tuning ~= nil and UP.Tuning.inspect ~= nil
    local hadSession = UP.Tuning ~= nil and UP.Tuning.session ~= nil
    if not preActive then
        UP.safeCall(UP.Debug.toggle)
        if EnterablePassenger.DEBUG_ACTIVE ~= true then local message = "could not enable preview (no style or target)"; warn(message); return false, message end
    elseif type(UP.Debug.resolveStyle) == "function" then
        local seats = vehicle.spec_enterablePassenger ~= nil and vehicle.spec_enterablePassenger.passengerSeats or {}
        local anyModel = false
        for _, seat in ipairs(seats) do
            local vc = seat ~= nil and seat.vehicleCharacter or nil
            if vc ~= nil and vc.playerModel ~= nil then anyModel = true; break end
        end
        if not anyModel then
            local style = UP.Debug.resolveStyle(vehicle)
            if style ~= nil then for i = 1, #seats do UP.safeCall(vehicle.setPassengerSeatCharacter, vehicle, i, style) end end
        end
    end
    ScaleProbe.vehicle = vehicle
    ScaleProbe.preActive, ScaleProbe.preInspect, ScaleProbe.hadSessionBefore = preActive, preInspect, hadSession
    ScaleProbe.startedInspect, ScaleProbe.createdSession = false, false
    ScaleProbe.inspectReady, ScaleProbe.screenshotWarned, ScaleProbe.screenshotStatus = false, false, nil
    ScaleProbe.screenshotsOk, ScaleProbe.screenshotsFailed = 0, 0
    ScaleProbe.seatIndex, ScaleProbe.seat, ScaleProbe.vehicleCharacter, ScaleProbe.playerModel = nil, nil, nil, nil
    ScaleProbe.anchorNode, ScaleProbe.rig = nil, nil
    ScaleProbe.stepQueue, ScaleProbe.stepIndex, ScaleProbe.currentStep = stepQueue, 0, nil
    ScaleProbe.phase, ScaleProbe.prepareElapsed, ScaleProbe.holdElapsed = "prepare", 0, 0
    ScaleProbe.summaryLogged, ScaleProbe.running = false, true
    local addOk, addErr = UP.safeCall(g_currentMission.addUpdateable, g_currentMission, ScaleProbe)
    if not addOk then
        ScaleProbe.running, ScaleProbe.phase, ScaleProbe.stepQueue = false, nil, nil
        if not preActive and EnterablePassenger.DEBUG_ACTIVE == true then UP.safeCall(UP.Debug.toggle) end
        local message = "could not register updateable: " .. tostring(addErr); warn(message); return false, message
    end
    log(string.format("capture validation api: fileExists=%s getFileSize=%s io.open=disabled", type(fileExists), type(getFileSize)))
    log(string.format("start vehicle=%s preview=%s prePreview=%s steps=%d views=%s",
        getVehicleLabel(vehicle), preActive and "already-on" or "turned-on",
        preActive and "on" or "off", #stepQueue, table.concat(ScaleProbe.CAPTURE_VIEWS, ",")))
    return true, "scale probe batch started"
end
---Console command upScaleProbeBatch callback.
function ScaleProbe:consoleCommandProbeBatch()
    if g_dedicatedServer ~= nil then return "unavailable on dedicated server" end
    local ok, message = UP.safeCall(ScaleProbe.runBatch)
    if not ok then
        warn("console command failed: " .. tostring(message))
        return "error: " .. tostring(message)
    end
    return tostring(message)
end
---Updateable entry point (dt in milliseconds).
function ScaleProbe:update(dt)
    if not ScaleProbe.running then return end
    local ok, err = UP.safeCall(updateInternal, dt)
    if not ok then
        warn("error: " .. tostring(err))
        UP.safeCall(ScaleProbe.finish, false)
    end
end
if g_dedicatedServer == nil then
    if addConsoleCommand ~= nil then
        local ok, err = UP.safeCall(addConsoleCommand, "upScaleProbeBatch",
            "Run the scripted batch scale probe (dev-only diagnostic)", "consoleCommandProbeBatch", ScaleProbe)
        if not ok and not ScaleProbe.REGISTER_WARNED and UP.warn ~= nil then
            ScaleProbe.REGISTER_WARNED = true
            UP.warn("could not register upScaleProbeBatch: " .. tostring(err))
        end
    end
elseif UP.log ~= nil then
    UP.log("dedicated server detected; scale probe disabled")
end
