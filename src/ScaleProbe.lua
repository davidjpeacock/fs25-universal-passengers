--[[
    FS25 Universal Passengers
    ScaleProbe: characterScale experiment harness (plan §10.16 + probe v3).

    Ctrl+F5 / ScaleProbe.run() starts the interactive A/B probe:
      - preview is forced on and one inspect camera is reused;
      - the incumbent (starts at V0 baseline) is compared against each
        agent-defined screening candidate B, auto-alternating A/B on
        AB_SWITCH_MS while the Help Menu shows the active side and keys;
      - responses are accepted only after one full A/B cycle: THIS
        (Ctrl+F2) resolves to A or B for the image on screen, Same (Ctrl+F3)
        and Neither (Ctrl+F4) keep the incumbent, and B promotes the
        candidate; the first response advances automatically;
      - on the first screening win the probe locks that method/pose and
        immediately switches to adaptive local refinement (one-parameter
        scale neighbors in a preferred direction, then the opposite
        direction and ordered steps, then reserved vertical-offset deltas),
        deduping evaluated signatures and skipping already-tested options;
      - if screening candidates are all rejected, local refinement runs
        around the surviving incumbent (baseline uses REFINEMENT_BASE_SPEC);
      - the final winner is logged with config-ready characterScale /
        characterScaleMethod parameters.

    Console command upScaleProbeBatch / ScaleProbe.runBatch() retains the
    prior scripted batch matrix (V0-V22 + V99 old ALL control, all selected
    inspect views) with the same queued sandbox-safe capture validation.

    Screenshots use renderScreenshot (1920x1080 png, Screenshot Studio's
    proven editor args) with saveScreenshot as fallback, validated
    asynchronously on disk (missing files fail; fileExists is authoritative
    when no size API is exposed, since FS25's sandbox forbids read modes and
    io.open is never used). All state is local scene graph only, pcall-guarded,
    never persisted, and a no-op on dedicated servers.
]]

UP = UP or {}
UP.ScaleProbe = UP.ScaleProbe or {}

local ScaleProbe = UP.ScaleProbe

ScaleProbe.HOLD_MS = 3000
ScaleProbe.SCREENSHOT_DELAY_MS = 1500
ScaleProbe.SCREENSHOT_VALIDATE_MS = 2500
ScaleProbe.CAPTURE_VIEWS = {"side", "front", "driver"}
ScaleProbe.AB_SWITCH_MS = 1500
ScaleProbe.DEFAULT_VIEW = "side"
-- Interactive snapshot capture is optional and agent-configurable. When
-- disabled (default), interactive runs are not marked INVALID for having no
-- PNGs. When enabled, A/B/winner snapshots use the same sandbox-safe queue.
ScaleProbe.INTERACTIVE_CAPTURE = false
ScaleProbe.INTERACTIVE_CAPTURE_DELAY_MS = 300
-- Agent-editable local refinement around the locked method/pose. Disable with
-- REFINEMENT_ENABLED = false. Each refinement trial changes exactly one local
-- parameter: scale first (preferred direction by REFINEMENT_SCALE_STEP, then
-- opposite direction and the ordered REFINEMENT_SCALE_STEPS deltas), then
-- REFINEMENT_VERTICAL_OFFSETS deltas (scalar or vector) while keeping scale.
ScaleProbe.REFINEMENT_ENABLED = true
ScaleProbe.REFINEMENT_BASE_SPEC = "geoRoot"
ScaleProbe.REFINEMENT_SCALE_STEP = 0.05
ScaleProbe.REFINEMENT_SCALE_STEPS = {0.05, -0.05, 0.10, -0.10}
ScaleProbe.REFINEMENT_VERTICAL_OFFSETS = {}
ScaleProbe.INTERACTIVE_MAX_TRIALS = 200
ScaleProbe.INTERACTIVE_START_ID = nil
ScaleProbe.VIEW_PRESETS = {
    {"side", "front", "driver"},
    {"side", "front"},
    {"side"},
    {"front"},
    {"driver"},
    {"side", "driver"},
    {"front", "driver"}
}
ScaleProbe.viewPresetIndex = 1
ScaleProbe.PREPARE_TIMEOUT_MS = 15000
ScaleProbe.PREPARE_STYLE_GRACE_MS = 5000
ScaleProbe.PROBE_SCALE = 1.15
ScaleProbe.DRIFT_THRESHOLD = 0.02
ScaleProbe.UNIFORM_REL_TOLERANCE = 0.06
ScaleProbe.REGISTER_WARNED = false

local function formatViewPresetLabel(views)
    if views == nil or #views == 0 then
        return "none"
    end
    if #views == #(ScaleProbe.CAPTURE_VIEWS or {}) then
        return "all"
    end
    return table.concat(views, "+")
end

---Return the currently selected inspect views (canonical order subset).
-- @return table views
function ScaleProbe.getSelectedViews()
    local presets = ScaleProbe.VIEW_PRESETS or {}
    local index = tonumber(ScaleProbe.viewPresetIndex) or 1
    if index < 1 or index > #presets then
        index = 1
    end
    return presets[index] or ScaleProbe.CAPTURE_VIEWS or {"side", "front", "driver"}
end

---Return the Help Menu label for the selected views ("all" or "side+front").
-- @return string
function ScaleProbe.getSelectedViewsLabel()
    return formatViewPresetLabel(ScaleProbe.getSelectedViews())
end

---Cycle the probe view preset (Ctrl+F1 / UP_PROBE_VIEWS).
-- @param integer|nil direction 1 = next (default), -1 = previous
-- @return string label, table views
function ScaleProbe.cycleViewPreset(direction)
    local presets = ScaleProbe.VIEW_PRESETS or {}
    if #presets == 0 then
        return "all", ScaleProbe.getSelectedViews()
    end
    local index = tonumber(ScaleProbe.viewPresetIndex) or 1
    if index < 1 or index > #presets then
        index = 1
    end
    local step = tonumber(direction) or 1
    if step < 0 then
        step = -1
    else
        step = 1
    end
    index = ((index - 1 + step) % #presets) + 1
    ScaleProbe.viewPresetIndex = index
    local views = presets[index]
    return formatViewPresetLabel(views), views
end

ScaleProbe.running = false
ScaleProbe.phase = nil
ScaleProbe.results = {}
ScaleProbe.mode = nil
ScaleProbe.interactive = nil
ScaleProbe.finalWinner = nil
ScaleProbe.interactiveCaptureConfigured = false

local function log(message)
    if UP.log ~= nil then
        UP.log("[UPPROBE] " .. tostring(message))
    end
end

local function warn(message)
    if UP.warn ~= nil then
        UP.warn("[UPPROBE] " .. tostring(message))
    end
end

local function formatNumber(value)
    if value == nil then
        return "n/a"
    end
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
    if vector == nil then
        return "n/a"
    end
    return formatNumber(vector[1]) .. " " .. formatNumber(vector[2]) .. " " .. formatNumber(vector[3])
end

local function isLiveNode(node)
    return node ~= nil and node ~= 0 and entityExists(node)
end

local function getNodeName(node)
    if UP.CharacterScaler ~= nil and type(UP.CharacterScaler.getNodeName) == "function" then
        return UP.CharacterScaler.getNodeName(node)
    end
    if node == nil or node == 0 then
        return "?"
    end
    local ok, name = pcall(getName, node)
    if ok and name ~= nil then
        return tostring(name)
    end
    return "?"
end

local function getParentName(node)
    if node == nil or node == 0 or type(getParent) ~= "function" then
        return "?"
    end
    local ok, parent = pcall(getParent, node)
    if not ok or parent == nil or parent == 0 then
        return "?"
    end
    return getNodeName(parent)
end

local function worldPos(node)
    if not isLiveNode(node) or type(getWorldTranslation) ~= "function" then
        return nil
    end
    local ok, x, y, z = pcall(getWorldTranslation, node)
    if ok and x ~= nil and y ~= nil and z ~= nil then
        return {x, y, z}
    end
    return nil
end

local function distance(a, b)
    if a == nil or b == nil then
        return nil
    end
    local dx, dy, dz = a[1] - b[1], a[2] - b[2], a[3] - b[3]
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function vectorMagnitude(vector)
    if vector == nil then
        return 0
    end
    return math.sqrt((vector[1] or 0) ^ 2 + (vector[2] or 0) ^ 2 + (vector[3] or 0) ^ 2)
end

local function getLocalScale(node)
    if not isLiveNode(node) or type(getScale) ~= "function" then
        return nil
    end
    local ok, x, y, z = pcall(getScale, node)
    if ok and x ~= nil then
        return {x, y, z}
    end
    return nil
end

local function getWorldScale(node)
    local sx, sy, sz = 1, 1, 1
    local current = node
    local guard = 0
    while isLiveNode(current) and guard < 1000 and type(getScale) == "function" do
        local ok, x, y, z = pcall(getScale, current)
        if ok and x ~= nil then
            sx, sy, sz = sx * x, sy * y, sz * z
        end
        if type(getParent) ~= "function" then
            break
        end
        local parentOk, parent = pcall(getParent, current)
        if not parentOk or not isLiveNode(parent) or parent == current then
            break
        end
        current = parent
        guard = guard + 1
    end
    return {sx, sy, sz}
end

local function averageScale(scaleVec)
    if scaleVec == nil then
        return nil
    end
    return ((scaleVec[1] or 1) + (scaleVec[2] or 1) + (scaleVec[3] or 1)) / 3
end

local function getChildren(node)
    local children = {}
    if not isLiveNode(node) or getNumOfChildren == nil or getChildAt == nil then
        return children
    end
    local okCount, childCount = pcall(getNumOfChildren, node)
    if not okCount or type(childCount) ~= "number" then
        return children
    end
    for i = 0, childCount - 1 do
        local okChild, child = pcall(getChildAt, node, i)
        if okChild and isLiveNode(child) then
            table.insert(children, child)
        end
    end
    return children
end

local function collectDescendants(rootNode, cap)
    local nodes = {}
    if not isLiveNode(rootNode) then
        return nodes
    end
    cap = cap or 20
    local queue = getChildren(rootNode)
    local head = 1
    while head <= #queue and #nodes < cap do
        local current = queue[head]
        head = head + 1
        table.insert(nodes, current)
        for _, child in ipairs(getChildren(current)) do
            if #nodes + (#queue - head) >= cap * 4 then
                break
            end
            table.insert(queue, child)
        end
    end
    return nodes
end

local function findNodeByName(rootNode, wantedLower, depthCap, nodeCap)
    if not isLiveNode(rootNode) then
        return nil
    end
    local count = 0
    local function visit(node, depth)
        if not isLiveNode(node) or depth > (depthCap or 10) or count >= (nodeCap or 500) then
            return nil
        end
        count = count + 1
        local name = tostring(getNodeName(node)):lower()
        if name == wantedLower or name:sub(-(#wantedLower + 1)) == "_" .. wantedLower then
            return node
        end
        for _, child in ipairs(getChildren(node)) do
            local found = visit(child, depth + 1)
            if found ~= nil then
                return found
            end
        end
        return nil
    end
    return visit(rootNode, 0)
end

local function meanDistance(nodes, referencePos)
    if referencePos == nil or nodes == nil or #nodes == 0 then
        return nil
    end
    local total = 0
    local count = 0
    for _, node in ipairs(nodes) do
        local pos = worldPos(node)
        local d = distance(pos, referencePos)
        if d ~= nil then
            total = total + d
            count = count + 1
        end
    end
    if count == 0 then
        return nil
    end
    return total / count
end

local function findAttachmentsBranch(playerModel)
    if UP.CharacterScaler ~= nil and type(UP.CharacterScaler.findAttachmentsBranch) == "function" then
        return UP.CharacterScaler.findAttachmentsBranch(playerModel)
    end
    return nil
end

local function getVehicleLabel(vehicle)
    if UP.Debug ~= nil and type(UP.Debug.getVehicleLabel) == "function" then
        return UP.Debug.getVehicleLabel(vehicle)
    end
    local filename = vehicle ~= nil and vehicle.configFileName or "unknown"
    filename = tostring(filename):gsub("\\", "/")
    return filename:match("([^/]+)$") or filename
end

local function getAnchorNode(vehicle, seatIndex, seat)
    local record = UP.SeatInjector ~= nil and UP.SeatInjector.injectedVehicles[vehicle] or nil
    local rig = type(record) == "table" and record.rigs ~= nil and record.rigs[seatIndex] or nil
    if rig ~= nil and rig.nodes ~= nil and isLiveNode(rig.nodes.character) then
        return rig.nodes.character
    end
    if seat ~= nil and seat.vehicleCharacter ~= nil then
        return seat.vehicleCharacter.characterNode
    end
    return nil
end

local function findProbeTarget(vehicle, requireStyleReady)
    local spec = vehicle ~= nil and vehicle.spec_enterablePassenger or nil
    local seats = spec ~= nil and spec.passengerSeats or nil
    if seats == nil then
        return nil
    end
    for i, seat in ipairs(seats) do
        local vehicleCharacter = seat ~= nil and seat.vehicleCharacter or nil
        local playerModel = vehicleCharacter ~= nil and vehicleCharacter.playerModel or nil
        if playerModel ~= nil
            and isLiveNode(playerModel.rootNode)
            and isLiveNode(playerModel.skeleton)
            and isLiveNode(playerModel.mesh) then
            local styleReady = vehicleCharacter.isStyleLoaded == true or playerModel.isStyleFullyLoaded == true
            if not requireStyleReady or styleReady then
                return i, seat, vehicleCharacter, playerModel
            end
        end
    end
    return nil
end

local function buildInitialSteps()
    local s = ScaleProbe.PROBE_SCALE
    return {
        {id = "V0", name = "baseline", kind = "baseline", scale = 1.0},
        {id = "V1", name = "geo", spec = "geo", scale = s},
        {id = "V2", name = "perBone", spec = "perBone", scale = s},
        {id = "V3", name = "geoPerBone", spec = "geoPerBone", scale = s},
        {id = "V4", name = "perBone+styleRoots", spec = "composite:perBone+styleRoots", scale = s},
        {id = "V5", name = "geo+attachments", spec = "composite:geo+attachments", scale = s},
        {id = "V6", name = "geo+styleRoots", spec = "composite:geo+styleRoots", scale = s},
        {id = "V7", name = "geo+styleRoots+perBone", spec = "composite:geo+styleRoots+perBone", scale = s},
        {id = "V8", name = "geo+characterLink", spec = "composite:geo+characterLink", scale = s},
        {id = "V9", name = "geo+skeletonRoot", spec = "composite:geo+skeletonRoot", scale = s},
        {id = "V10", name = "geo+animationRoot", spec = "composite:geo+animationRoot", scale = s},
        {id = "V11", name = "geo+playerF", spec = "composite:geo+playerF", scale = s},
        {id = "V12", name = "geo+anchor", spec = "composite:geo+anchor", scale = s},
        {id = "V13", name = "attachments", spec = "attachments", scale = s},
        {id = "V14", name = "styleRoots", spec = "styleRoots", scale = s},
        {id = "V15", name = "characterLink", spec = "characterLink", scale = s},
        {id = "V16", name = "animationRoot", spec = "animationRoot", scale = s},
        {id = "V17", name = "playerF", spec = "playerF", scale = s},
        {id = "V18", name = "skeletonRoot", spec = "skeletonRoot", scale = s},
        {id = "V19", name = "anchor", spec = "anchor", scale = s},
        {id = "V20", name = "styleRoots+characterLink", spec = "composite:styleRoots+characterLink", scale = s},
        {id = "V21", name = "geo+attachments+styleRoots", spec = "composite:geo+attachments+styleRoots", scale = s},
        {id = "V22", name = "geo+perBone+animationRoot", spec = "composite:geo+perBone+animationRoot", scale = s},
        {id = "V99", name = "ALL", spec = "combined:skeleton+components+root+anchor",
            scale = s, control = true}
    }
end

---Build the default interactive tournament candidate list.
-- Agent-editable: each entry may set id, name, label, scale, spec,
-- verticalOffset (reserved), and view. The first entry is the baseline
-- incumbent unless INTERACTIVE_START_ID selects another id.
-- @return table candidates
function ScaleProbe.buildInteractivePlan()
    local plan = {}
    for _, step in ipairs(buildInitialSteps()) do
        local scale = step.scale or 1.0
        plan[#plan + 1] = {
            id = step.id,
            name = step.name,
            label = string.format("%s s=%s", tostring(step.name), formatNumber(scale)),
            kind = step.kind,
            scale = scale,
            spec = step.spec,
            control = step.control == true,
            verticalOffset = nil,
            view = ScaleProbe.DEFAULT_VIEW or "side"
        }
    end
    return plan
end

---Build the default screening candidate list (agent-editable).
-- Default reuses buildInteractivePlan(); override either builder to customize.
-- @return table candidates
function ScaleProbe.buildScreeningPlan()
    if type(ScaleProbe.buildInteractivePlan) == "function" then
        return ScaleProbe.buildInteractivePlan()
    end
    return {}
end

local function getCandidateShortLabel(candidate)
    if candidate == nil then
        return "?"
    end
    local name = candidate.name or candidate.label or "?"
    return string.format("%s %s", tostring(candidate.id or "?"), tostring(name))
end

local function getCandidateLogLabel(candidate)
    if candidate == nil then
        return "?"
    end
    local id = tostring(candidate.id or "?")
    if candidate.label ~= nil then
        local label = tostring(candidate.label)
        if label:sub(1, #id + 1) == id .. " " then
            return label
        end
        return id .. " " .. label
    end
    return string.format("%s %s s=%s", id,
        tostring(candidate.name or "?"), formatNumber(candidate.scale or 1.0))
end

local function getCandidateView(candidate)
    if candidate ~= nil and candidate.view ~= nil then
        return tostring(candidate.view)
    end
    return tostring(ScaleProbe.DEFAULT_VIEW or "side")
end

local function formatOffsetValue(offset)
    if offset == nil then
        return "0"
    end
    if type(offset) == "table" then
        return formatVector(offset)
    end
    return formatNumber(tonumber(offset) or 0)
end

local function getCandidateEffectiveSpec(candidate)
    if candidate ~= nil and candidate.kind ~= "baseline" and candidate.spec ~= nil then
        return tostring(candidate.spec)
    end
    return tostring(ScaleProbe.REFINEMENT_BASE_SPEC or "geoRoot")
end

---Build the stable candidate signature used for dedupe/termination.
-- @param table|nil candidate
-- @return string signature (spec|scale|verticalOffset|view)
function ScaleProbe.getCandidateSignature(candidate)
    if candidate == nil then
        return "?"
    end
    return string.format("%s|s=%s|vo=%s|view=%s",
        getCandidateEffectiveSpec(candidate),
        formatNumber(tonumber(candidate.scale) or 1.0),
        formatOffsetValue(candidate.verticalOffset),
        getCandidateView(candidate))
end

local function getCandidateBaseName(candidate)
    if candidate == nil then
        return "winner"
    end
    local name = tostring(candidate.name or candidate.label or candidate.id or "winner")
    name = name:gsub(" verticalOffset=.*$", "")
    name = name:gsub(" s=%-?%d+%.?%d*$", "")
    if name == "" then
        name = tostring(candidate.id or "winner")
    end
    return name
end

local function formatChangeText(change)
    if type(change) ~= "table" then
        return tostring(change or "none")
    end
    local kind = tostring(change.kind or "?")
    if kind == "scale" then
        local delta = tonumber(change.delta) or 0
        local sign = delta >= 0 and "+" or ""
        return string.format("scale%s%s from=%s to=%s", sign, formatNumber(delta),
            formatNumber(tonumber(change.from) or 0), formatNumber(tonumber(change.to) or 0))
    elseif kind == "verticalOffset" then
        local sign = ""
        if type(change.delta) == "number" and change.delta >= 0 then
            sign = "+"
        end
        return string.format("verticalOffset%s%s from=%s to=%s", sign,
            formatOffsetValue(change.delta), formatOffsetValue(change.from),
            formatOffsetValue(change.to))
    end
    return string.format("%s from=%s to=%s", kind,
        formatOffsetValue(change.from), formatOffsetValue(change.to))
end

local function addVerticalOffset(baseOffset, delta)
    if type(delta) == "table" then
        local base = {0, 0, 0}
        if type(baseOffset) == "table" then
            base = {tonumber(baseOffset[1]) or 0, tonumber(baseOffset[2]) or 0,
                tonumber(baseOffset[3]) or 0}
        elseif baseOffset ~= nil then
            local scalar = tonumber(baseOffset) or 0
            base = {scalar, scalar, scalar}
        end
        return {
            base[1] + (tonumber(delta[1]) or 0),
            base[2] + (tonumber(delta[2]) or 0),
            base[3] + (tonumber(delta[3]) or 0)
        }
    end
    if delta == nil then
        return nil
    end
    local base = 0
    if type(baseOffset) == "table" then
        base = tonumber(baseOffset[2]) or 0
    elseif baseOffset ~= nil then
        base = tonumber(baseOffset) or 0
    end
    return base + (tonumber(delta) or 0)
end

local function buildScaleDeltas(preferredDir)
    local dir = tonumber(preferredDir) or 1
    if dir < 0 then
        dir = -1
    else
        dir = 1
    end
    local step = math.abs(tonumber(ScaleProbe.REFINEMENT_SCALE_STEP) or 0.05)
    local deltas = {}
    local seen = {}
    local function add(delta)
        delta = tonumber(delta) or 0
        if math.abs(delta) < 0.000001 then
            return
        end
        local key = string.format("%.4f", delta)
        if not seen[key] then
            seen[key] = true
            deltas[#deltas + 1] = delta
        end
    end
    if step > 0 then
        add(dir * step)
        add(-dir * step)
    end
    for _, delta in ipairs(ScaleProbe.REFINEMENT_SCALE_STEPS or {}) do
        add(delta)
    end
    return deltas
end

local function roundNumber(value)
    return math.floor((tonumber(value) or 0) * 1000000 + 0.5) / 1000000
end

local function buildRefinementCandidates(incumbent, options)
    local candidates = {}
    if ScaleProbe.REFINEMENT_ENABLED ~= true or incumbent == nil then
        return candidates
    end
    options = options or {}
    local evaluated = options.evaluated or {}
    local rejected = options.rejected or {}
    local incumbentSignature = ScaleProbe.getCandidateSignature(incumbent)
    local baseScale = tonumber(incumbent.scale) or 1.0
    local baseSpec = getCandidateEffectiveSpec(incumbent)
    local baseView = getCandidateView(incumbent)
    local baseName = getCandidateBaseName(incumbent)
    local nextId = tonumber(options.nextId) or 1
    local function isTested(signature)
        return signature == incumbentSignature or evaluated[signature] == true
            or rejected[signature] == true
    end
    local function makeCandidate(fields)
        local candidate = {
            id = string.format("R%d", nextId),
            name = fields.name,
            label = fields.label,
            scale = fields.scale,
            spec = baseSpec,
            verticalOffset = fields.verticalOffset,
            view = baseView,
            phase = "refinement",
            change = fields.change
        }
        local signature = ScaleProbe.getCandidateSignature(candidate)
        if isTested(signature) then
            return false
        end
        nextId = nextId + 1
        candidates[#candidates + 1] = candidate
        return true
    end
    for _, delta in ipairs(buildScaleDeltas(options.preferredScaleDir)) do
        local newScale = roundNumber(baseScale + delta)
        if newScale > 0.05 then
            local label = string.format("%s s=%s", baseName, formatNumber(newScale))
            makeCandidate({
                name = label,
                label = label,
                scale = newScale,
                verticalOffset = incumbent.verticalOffset,
                change = {kind = "scale", delta = delta, from = baseScale, to = newScale}
            })
        end
    end
    for _, delta in ipairs(ScaleProbe.REFINEMENT_VERTICAL_OFFSETS or {}) do
        local newOffset = addVerticalOffset(incumbent.verticalOffset, delta)
        if newOffset ~= nil then
            local offsetText = formatOffsetValue(newOffset)
            makeCandidate({
                name = string.format("%s verticalOffset=%s", baseName, offsetText),
                label = string.format("%s s=%s verticalOffset=%s", baseName,
                    formatNumber(baseScale), offsetText),
                scale = baseScale,
                verticalOffset = newOffset,
                change = {kind = "verticalOffset", delta = delta,
                    from = incumbent.verticalOffset, to = newOffset}
            })
        end
    end
    return candidates
end

---Build the next untested local refinement candidate around the incumbent.
-- Each candidate changes exactly one local parameter (scale, then reserved
-- vertical offset) while keeping the incumbent's spec/view/method fixed.
-- @param table|nil incumbent
-- @param table|nil options {evaluated, rejected, preferredScaleDir, nextId}
-- @return table|nil candidate
function ScaleProbe.buildNextRefinementCandidate(incumbent, options)
    local candidates = buildRefinementCandidates(incumbent, options)
    return candidates[1]
end

---Build all untested local refinement candidates around a winner.
-- Compatibility/diagnostic helper for the ordered local neighbors; the
-- interactive state machine asks buildNextRefinementCandidate() one at a time.
-- @param table|nil winner
-- @param table|nil options
-- @return table candidates
function ScaleProbe.buildRefinementPlan(winner, options)
    return buildRefinementCandidates(winner, options)
end

local function getProbeModel()
    return ScaleProbe.playerModel
end

local function resetProbeScale()
    local playerModel = getProbeModel()
    if playerModel ~= nil and UP.CharacterScaler ~= nil then
        pcall(UP.CharacterScaler.resetScale, playerModel)
    end
end

local function getShotDirectory()
    if type(getUserProfileAppPath) ~= "function" then
        return nil
    end
    local ok, base = pcall(getUserProfileAppPath)
    if not ok or base == nil then
        return nil
    end
    local modSettings = base .. "modSettings/"
    local dir = modSettings .. "UniversalPassengers/"
    if type(createFolder) == "function" then
        pcall(createFolder, modSettings)
        pcall(createFolder, dir)
    end
    return dir
end

-- Sandbox-safe screenshot validation. Never calls io.open in any mode
-- (FS25 rejects non-write opens, and the read-open fallback previously
-- clobbered capture files). When a real size API exists, use it; otherwise
-- accept a present file via fileExists-only validation (ScreenshotStudio
-- precedent).
local function validateScreenshotFile(path)
    local exists = nil
    if type(fileExists) == "function" then
        local ok, result = pcall(fileExists, path)
        if ok then
            exists = result == true
        end
    end
    if exists == false then
        return false, 0, "missing"
    end
    if type(getFileSize) == "function" then
        local ok, size = pcall(getFileSize, path)
        if ok and type(size) == "number" then
            if size <= 0 then
                return false, 0, "empty"
            end
            return true, size, "getFileSize"
        end
    end
    if exists == true then
        return true, 0, "fileExists"
    end
    return false, 0, "unverified"
end

local function logValidationCapability()
    log(string.format("capture validation api: fileExists=%s getFileSize=%s io.open=disabled",
        type(fileExists), type(getFileSize)))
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
    local pathText = path ~= nil and path or "none"
    local methodText = method ~= nil and method or "none"
    local suffix = ""
    if not okResult and reason ~= nil then
        suffix = " reason=" .. tostring(reason)
    end
    log(string.format("screenshot %s view=%s result=%s method=%s size=%d path=%s activeCam=%s%s",
        tostring(stepId), tostring(view or "?"), okResult and "ok" or "fail", methodText, size or 0,
        pathText, tostring(activeName or "nil"), suffix))
    return okResult
end

-- Two-phase capture start: switch inspect view, launch renderScreenshot
-- (saveScreenshot fallback) and return a pendingShot record; validation happens
-- per frame in update.
local function startScreenshot(stepId, view)
    local activeName = "nil"
    local poseOk = false
    local viewReason = nil
    if ScaleProbe.inspectReady and UP.Tuning ~= nil then
        if type(UP.Tuning.setInspectView) == "function" then
            local switchCallOk, switched, switchMessage = pcall(UP.Tuning.setInspectView, view)
            if not switchCallOk then
                viewReason = "inspect view switch error: " .. tostring(switched)
            elseif switched ~= true then
                viewReason = string.format("inspect view '%s' unavailable: %s",
                    tostring(view), tostring(switchMessage))
            end
        else
            viewReason = "inspect view switching unavailable"
        end
        if viewReason == nil and type(UP.Tuning.refreshInspect) == "function" then
            local callOk, activeOk, name = pcall(UP.Tuning.refreshInspect)
            if callOk then
                poseOk = activeOk == true
                activeName = tostring(name or "nil")
            else
                activeName = "error"
            end
        elseif type(UP.Tuning.refreshInspect) == "function" then
            local callOk, _, name = pcall(UP.Tuning.refreshInspect)
            if callOk then
                activeName = tostring(name or "nil")
            end
        end
    end

    if not ScaleProbe.inspectReady then
        return {immediateFail = true, view = view, reason = "inspect not ready", method = "none",
            path = nil, activeName = activeName}
    end
    if viewReason ~= nil then
        return {immediateFail = true, view = view, reason = viewReason, method = "none",
            path = nil, activeName = activeName}
    end
    if not poseOk then
        return {immediateFail = true, view = view, reason = "inspect camera not active", method = "none",
            path = nil, activeName = activeName}
    end
    local dir = getShotDirectory()
    if dir == nil then
        return {immediateFail = true, view = view, reason = "profile path unavailable", method = "none",
            path = nil, activeName = activeName}
    end

    local path = string.format("%sprobe_%s_%s.png", dir, tostring(stepId), tostring(view))
    local method = nil
    local callReason = nil

    if type(renderScreenshot) == "function" then
        method = "render_png"
        log(string.format("screenshot %s view=%s attempt method=render_png path=%s",
            tostring(stepId), tostring(view), path))
        local callOk, result = pcall(renderScreenshot, path, 1920, 1080, 1920 / 1080,
            "png", 0, 0.0, 0.0, 0.0, 0.0, 3, 12, false)
        if not callOk then
            callReason = "renderScreenshot error: " .. tostring(result)
        elseif result == false then
            callReason = "renderScreenshot returned false"
        end
        if callReason ~= nil then
            log(string.format("screenshot %s view=%s render_png failed (%s), falling back to saveScreenshot",
                tostring(stepId), tostring(view), tostring(callReason)))
        end
    end

    if method == nil or callReason ~= nil then
        if type(saveScreenshot) ~= "function" then
            if method == nil then
                callReason = "renderScreenshot/saveScreenshot unavailable"
            else
                callReason = callReason .. "; saveScreenshot unavailable"
            end
            return {immediateFail = true, view = view, reason = callReason, method = method or "none",
                path = path, activeName = activeName}
        end
        method = "saveScreenshot"
        log(string.format("screenshot %s view=%s attempt method=saveScreenshot path=%s",
            tostring(stepId), tostring(view), path))
        local callOk, result = pcall(saveScreenshot, path)
        if not callOk then
            callReason = "saveScreenshot error: " .. tostring(result)
        elseif result == false then
            callReason = "saveScreenshot returned false"
        else
            callReason = nil
        end
    end

    return {
        view = view,
        path = path,
        method = method,
        elapsed = 0,
        activeName = activeName,
        callReason = callReason
    }
end

local function updatePendingShot(step, dt)
    local pending = step.pendingShot
    if pending == nil then
        return
    end
    pending.elapsed = (pending.elapsed or 0) + dt
    local valid, fileSize, how = validateScreenshotFile(pending.path)
    if valid then
        step.screenshotResult = finalizeScreenshot(step.id, pending.view, true, pending.method,
            fileSize or 0, pending.path, pending.activeName, nil)
        step.pendingShot = nil
        step.captureIndex = (step.captureIndex or 0) + 1
    elseif pending.elapsed >= ScaleProbe.SCREENSHOT_VALIDATE_MS then
        local reason = pending.callReason
        if reason == nil then
            reason = "file validation failed (" .. tostring(how) .. ")"
        end
        step.screenshotResult = finalizeScreenshot(step.id, pending.view, false, pending.method,
            0, pending.path, pending.activeName, reason)
        step.pendingShot = nil
        step.captureIndex = (step.captureIndex or 0) + 1
    end
end

local function prepareInspectCamera()
    if UP.Tuning == nil then
        ScaleProbe.inspectReady = false
        ScaleProbe.screenshotStatus = "unavailable"
        log("screenshots unavailable: inspect camera not verified active (Tuning unavailable)")
        return
    end
    local hadSession = UP.Tuning.session ~= nil
    local callOk, startOk, message = pcall(UP.Tuning.startInspect)
    if callOk and startOk == true then
        ScaleProbe.inspectReady = true
        if ScaleProbe.preInspect ~= true then
            ScaleProbe.startedInspect = true
        end
        if not hadSession and UP.Tuning.session ~= nil then
            ScaleProbe.createdSession = true
        end
    else
        ScaleProbe.inspectReady = false
        ScaleProbe.screenshotStatus = "unavailable"
        if not hadSession and UP.Tuning.session ~= nil then
            ScaleProbe.createdSession = true
        end
        local detail = nil
        if callOk then
            detail = message
        else
            detail = startOk
        end
        local suffix = ""
        if detail ~= nil and tostring(detail) ~= "" then
            suffix = " (" .. tostring(detail) .. ")"
        end
        log("screenshots unavailable: inspect camera not verified active" .. suffix)
    end
end

local function getScreenshotCounts()
    return ScaleProbe.screenshotsOk or 0, ScaleProbe.screenshotsFailed or 0
end

local function formatScreenshotSummary()
    local okCount, failedCount = getScreenshotCounts()
    if ScaleProbe.mode == "interactive" and ScaleProbe.interactiveCaptureConfigured ~= true then
        return string.format("screenshots=off (ok=%d, failed=%d)", okCount, failedCount)
    end
    local status = okCount > 0 and "OK" or "FAIL"
    local extra = ""
    if ScaleProbe.screenshotStatus == "unavailable" then
        extra = ", unavailable"
    end
    return string.format("screenshots=%s (ok=%d, failed=%d%s)", status, okCount, failedCount, extra)
end

local function isRunInvalid()
    local okCount = getScreenshotCounts()
    if ScaleProbe.mode == "interactive" then
        if ScaleProbe.interactiveCaptureConfigured ~= true then
            return false
        end
        return okCount == 0
    end
    return okCount == 0
end

local function getAnimationInfo(vehicleCharacter, playerModel)
    local info = {
        useAnimation = vehicleCharacter ~= nil and vehicleCharacter.useAnimation == true,
        useIdleAnimation = vehicleCharacter ~= nil and vehicleCharacter.useIdleAnimation == true,
        vcCharsetId = vehicleCharacter ~= nil and vehicleCharacter.animationCharsetId or nil,
        charsetId = nil,
        track0Enabled = nil,
        clipIndex = nil,
        clipName = nil,
        clipCount = nil,
        active = false
    }
    local skeleton = playerModel ~= nil and playerModel.skeleton or nil
    if type(getAnimCharacterSet) == "function" and isLiveNode(skeleton) then
        local ok, charset = pcall(getAnimCharacterSet, skeleton)
        if ok then
            info.charsetId = charset
        end
        if info.charsetId ~= nil and info.charsetId ~= 0 then
            if type(isAnimTrackEnabled) == "function" then
                local eOk, enabled = pcall(isAnimTrackEnabled, info.charsetId, 0)
                if eOk then
                    info.track0Enabled = enabled == true
                end
            end
            if type(getAnimNumOfClips) == "function" then
                local cOk, count = pcall(getAnimNumOfClips, info.charsetId)
                if cOk then
                    info.clipCount = count
                end
            end
            if type(getAnimTrackAssignedClip) == "function" then
                local aOk, clipIndex = pcall(getAnimTrackAssignedClip, info.charsetId, 0)
                if aOk then
                    info.clipIndex = clipIndex
                end
            end
            if info.clipIndex ~= nil and type(getAnimClipName) == "function" then
                local nOk, clipName = pcall(getAnimClipName, info.charsetId, info.clipIndex)
                if nOk then
                    info.clipName = clipName
                end
            end
        end
    end
    info.active = info.useAnimation or info.useIdleAnimation
        or (info.vcCharsetId ~= nil and info.vcCharsetId ~= 0)
        or info.track0Enabled == true
    return info
end

local function logAnimationInfo(step, info)
    log(string.format(
        "%s perBone: animation charset=%s vcCharset=%s useAnimation=%s useIdleAnimation=%s track0Enabled=%s clipCount=%s clip=%s:%s -> %s",
        tostring(step.id), tostring(info.charsetId), tostring(info.vcCharsetId),
        tostring(info.useAnimation), tostring(info.useIdleAnimation),
        tostring(info.track0Enabled), tostring(info.clipCount),
        tostring(info.clipIndex), tostring(info.clipName),
        info.active and "per-frame reapply enabled" or "per-frame reapply skipped"))
end

local function captureBaseline(playerModel)
    local origins = UP.CharacterScaler.getOriginPositions(playerModel)
    local baseline = {
        skeletonPos = origins ~= nil and origins.skeletonPos or nil,
        meshPos = origins ~= nil and origins.meshPos or nil
    }
    ScaleProbe.baseline = baseline

    local skeletonLandmarks = {}
    if isLiveNode(playerModel.skeleton) then
        skeletonLandmarks = collectDescendants(playerModel.skeleton, 20)
    end
    local attachmentsBranch = findAttachmentsBranch(playerModel)
    local rigidNodes = {}
    local rigidBranch = "none"
    if attachmentsBranch ~= nil then
        rigidBranch = getNodeName(attachmentsBranch)
        rigidNodes = collectDescendants(attachmentsBranch, 20)
        if #rigidNodes == 0 then
            rigidNodes = {attachmentsBranch}
        end
    else
        local meshRoot = UP.CharacterScaler.findComponentRootOf(playerModel.mesh, playerModel)
        if isLiveNode(meshRoot) then
            rigidNodes = collectDescendants(meshRoot, 20)
            rigidBranch = "fallback:" .. getNodeName(meshRoot)
        end
    end

    local bodyRoot = UP.CharacterScaler.findComponentRootOf(playerModel.mesh, playerModel)
    if not isLiveNode(bodyRoot) then
        bodyRoot = playerModel.mesh
    end
    local bodyBaseWorld = isLiveNode(bodyRoot) and averageScale(getWorldScale(bodyRoot)) or nil
    local styleNodes, styleEntries = UP.CharacterScaler.collectStyleRoots(playerModel)
    local styleBaseWorld = {}
    for _, node in ipairs(styleNodes) do
        styleBaseWorld[node] = averageScale(getWorldScale(node)) or 1
    end

    local boneBaseMean = meanDistance(skeletonLandmarks, baseline.skeletonPos)
    local rigidBaseMean = meanDistance(rigidNodes, baseline.skeletonPos)
    ScaleProbe.measurements = {
        skeletonLandmarks = skeletonLandmarks,
        rigidNodes = rigidNodes,
        boneBaseMean = boneBaseMean,
        rigidBaseMean = rigidBaseMean,
        bodyRoot = bodyRoot,
        bodyBaseWorld = bodyBaseWorld,
        styleNodes = styleNodes,
        styleEntries = styleEntries,
        styleBaseWorld = styleBaseWorld
    }
    log(string.format("measure: skeletonLandmarks=%d rigidNodes=%d rigidBranch='%s' boneBaseMean=%s rigidBaseMean=%s bodyRoot='%s' bodyBase=%s styleNodes=%d",
        #skeletonLandmarks, #rigidNodes, tostring(rigidBranch),
        formatNumber(boneBaseMean), formatNumber(rigidBaseMean),
        getNodeName(bodyRoot), formatNumber(bodyBaseWorld), #styleNodes))

    local hierarchyParts = {}
    local function addHierarchy(label, node)
        if isLiveNode(node) then
            hierarchyParts[#hierarchyParts + 1] = string.format("%s='%s' parent='%s'",
                label, getNodeName(node), getParentName(node))
        end
    end
    addHierarchy("anchor", ScaleProbe.anchorNode)
    addHierarchy("playerF", playerModel.rootNode)
    addHierarchy("GEO", bodyRoot)
    addHierarchy("skeleton", playerModel.skeleton)
    addHierarchy("characterLink", UP.CharacterScaler.getCharacterLinkNode(playerModel))
    local animRoot = UP.CharacterScaler.resolveAnimationRoot(playerModel)
    addHierarchy("animationRoot", animRoot)
    addHierarchy("attachments", attachmentsBranch)
    if #hierarchyParts == 0 then
        hierarchyParts[1] = "none"
    end
    log("hierarchy: " .. table.concat(hierarchyParts, "; "))

    local styleParts = {}
    for _, entry in ipairs(styleEntries) do
        styleParts[#styleParts + 1] = string.format("%s='%s' parent='%s'",
            entry.field, getNodeName(entry.node), getParentName(entry.node))
    end
    if #styleParts == 0 then
        styleParts[1] = "none"
    end
    log(string.format("hierarchy style(%d): %s", #styleNodes, table.concat(styleParts, "; ")))
end

local function computeRatio(nodes, baseMean, referencePos)
    if baseMean == nil or baseMean < 0.000001 or referencePos == nil then
        return nil
    end
    local currentMean = meanDistance(nodes, referencePos)
    if currentMean == nil then
        return nil
    end
    return currentMean / baseMean
end

local function computeBodyRatio(measurements)
    if measurements == nil or not isLiveNode(measurements.bodyRoot) then
        return nil
    end
    local base = measurements.bodyBaseWorld
    if base == nil or base < 0.000001 then
        return nil
    end
    local current = averageScale(getWorldScale(measurements.bodyRoot))
    if current == nil then
        return nil
    end
    return current / base
end

local function computeStyleRatio(measurements)
    if measurements == nil then
        return nil
    end
    local nodes = measurements.styleNodes or {}
    local baseMap = measurements.styleBaseWorld or {}
    local total = 0
    local count = 0
    for _, node in ipairs(nodes) do
        if isLiveNode(node) then
            local base = baseMap[node] or 1
            if base < 0.000001 then
                base = 1
            end
            local current = averageScale(getWorldScale(node))
            if current ~= nil then
                total = total + current / base
                count = count + 1
            end
        end
    end
    if count == 0 then
        return nil
    end
    return total / count
end

local function identityText(playerModel)
    local skeletonNode = playerModel.skeleton
    local componentNodes = UP.CharacterScaler.collectComponentNodes(playerModel)
    local componentsRoot1 = componentNodes[1]
    local meshComponentRoot = UP.CharacterScaler.findComponentRootOf(playerModel.mesh, playerModel)
    local skeletonComponentRoot = UP.CharacterScaler.findComponentRootOf(playerModel.skeleton, playerModel)
    return string.format(
        "skeletonNode='%s' parent='%s' compRoot1='%s' parent='%s' same=%s skelCompRoot='%s' meshCompRoot='%s' skelCompRootEq=%s",
        getNodeName(skeletonNode), getParentName(skeletonNode),
        getNodeName(componentsRoot1), getParentName(componentsRoot1),
        tostring(skeletonNode ~= nil and skeletonNode == componentsRoot1),
        getNodeName(skeletonComponentRoot), getNodeName(meshComponentRoot),
        tostring(skeletonComponentRoot ~= nil and skeletonComponentRoot == skeletonNode))
end

local function logResolvedNodes(step, playerModel)
    local state = UP.CharacterScaler.modelStates[playerModel]
    local nodes = step.resolvedNodes or (state ~= nil and state.lastNodes) or {}
    local parts = {}
    local limit = 30
    for i, node in ipairs(nodes) do
        if i > limit then
            break
        end
        local localScale = getLocalScale(node)
        local worldScale = getWorldScale(node)
        parts[#parts + 1] = string.format("%s local=(%s) world=(%s) parent='%s'",
            getNodeName(node), formatVector(localScale), formatVector(worldScale),
            getParentName(node))
    end
    if #parts == 0 then
        parts[1] = "none"
    end
    local suffix = #nodes > limit and string.format(" ... (+%d more)", #nodes - limit) or ""
    log(string.format("%s resolved(%d): %s%s", tostring(step.id), #nodes,
        table.concat(parts, "; "), suffix))

    local origins = UP.CharacterScaler.getOriginPositions(playerModel)
    if origins ~= nil then
        log(string.format("%s origins: skel='%s' local=(%s) world=(%s) pos=(%s); mesh='%s' local=(%s) world=(%s) pos=(%s)",
            tostring(step.id),
            getNodeName(origins.skeletonRoot), formatVector(getLocalScale(origins.skeletonRoot)),
            formatVector(getWorldScale(origins.skeletonRoot)), formatVector(origins.skeletonPos),
            getNodeName(origins.meshComponentRoot), formatVector(getLocalScale(origins.meshComponentRoot)),
            formatVector(getWorldScale(origins.meshComponentRoot)), formatVector(origins.meshPos)))
    end
    log(string.format("%s identity: %s", tostring(step.id), identityText(playerModel)))
end

local function recordStep(step)
    local playerModel = getProbeModel()
    local stepId = step.id
    local result = {
        id = stepId,
        name = step.name,
        scale = step.scale,
        control = step.control == true,
        compensated = step.compensate == true,
        applyFailed = step.applyFailed == true,
        boneRatio = nil,
        rigidRatio = nil,
        bodyRatio = nil,
        styleRatio = nil,
        nested = false,
        uniformPass = false,
        drift = step.drift == true,
        pivotDeltas = step.pivotDeltas
    }

    local state = playerModel ~= nil and UP.CharacterScaler.modelStates[playerModel] or nil
    local nodes = step.resolvedNodes or (state ~= nil and state.lastNodes) or {}
    local scaledNodes = nil
    if state ~= nil and state.lastScaledNodes ~= nil then
        scaledNodes = state.lastScaledNodes
    elseif step.kind ~= "baseline" and state == nil and nodes ~= nil and #nodes > 0 then
        scaledNodes = nodes
    else
        scaledNodes = {}
    end
    local ancestryPairs = UP.CharacterScaler.getAncestryPairs(scaledNodes)
    local nestCount = #ancestryPairs
    result.nested = nestCount > 0

    if not step.applyFailed and playerModel ~= nil then
        local origins = UP.CharacterScaler.getOriginPositions(playerModel)
        local skeletonPos = origins ~= nil and origins.skeletonPos or nil
        if step.kind ~= "baseline" then
            local measurements = ScaleProbe.measurements
            if measurements ~= nil then
                result.boneRatio = computeRatio(measurements.skeletonLandmarks,
                    measurements.boneBaseMean, skeletonPos)
                result.rigidRatio = computeRatio(measurements.rigidNodes,
                    measurements.rigidBaseMean, skeletonPos)
                result.bodyRatio = computeBodyRatio(measurements)
                result.styleRatio = computeStyleRatio(measurements)
            end
        else
            result.boneRatio = 1.0
            result.rigidRatio = 1.0
            result.bodyRatio = 1.0
            local measurements = ScaleProbe.measurements
            if measurements ~= nil and #(measurements.styleNodes or {}) > 0 then
                result.styleRatio = 1.0
            end
        end

        if step.kind ~= "baseline" and step.scale ~= nil then
            local tolerance = step.scale * ScaleProbe.UNIFORM_REL_TOLERANCE
            local function near(value)
                return value ~= nil and math.abs(value - step.scale) <= tolerance
            end
            local styleOk = result.styleRatio == nil or near(result.styleRatio)
            result.uniformPass = near(result.boneRatio) and near(result.rigidRatio)
                and near(result.bodyRatio) and styleOk and not result.nested
        end

        logResolvedNodes(step, playerModel)
    end

    local nodeNames = {}
    for _, node in ipairs(nodes) do
        nodeNames[#nodeNames + 1] = getNodeName(node)
    end
    if #nodeNames == 0 then
        nodeNames[1] = "none"
    end
    local ancestryText = nestCount > 0 and table.concat(ancestryPairs, "; ") or "none"
    if nestCount > 0 then
        local scaledNames = {}
        for _, node in ipairs(scaledNodes) do
            scaledNames[#scaledNames + 1] = string.format("%s world=(%s)",
                getNodeName(node), formatVector(getWorldScale(node)))
        end
        log(string.format("%s double-scale candidate: %s; scaledNodes='%s'",
            tostring(stepId), ancestryText, table.concat(scaledNames, ", ")))
    end

    local ratioSuffix = ""
    if result.applyFailed then
        ratioSuffix = " apply=failed"
    elseif result.compensated then
        ratioSuffix = " comp=1"
    end
    local uniformText = "FAIL"
    if result.uniformPass then
        uniformText = "PASS"
    elseif result.nested then
        uniformText = "FAIL(nested)"
    end
    log(string.format("%s %s s=%s: bone=%s rigid=%s body=%s style=%s nodes='%s' ancestry=%s nest=%s uniform=%s%s",
        tostring(stepId), tostring(step.name), formatNumber(step.scale),
        formatNumber(result.boneRatio), formatNumber(result.rigidRatio),
        formatNumber(result.bodyRatio), formatNumber(result.styleRatio),
        table.concat(nodeNames, ", "), ancestryText,
        nestCount > 0 and tostring(nestCount) or "none",
        uniformText, ratioSuffix))

    table.insert(ScaleProbe.results, result)
    return result
end


local function specUsesPerBone(parsed)
    if parsed == nil then
        return false
    end
    if parsed.method == "perBone" or parsed.method == "geoPerBone" then
        return true
    end
    for _, selector in ipairs(parsed.selectors or {}) do
        if selector == "perBone" then
            return true
        end
    end
    return false
end

-- Interactive A/B tournament state machine ----------------------------------

local function refreshHelp()
    if UP.Tuning ~= nil and type(UP.Tuning.updateHelp) == "function" then
        pcall(UP.Tuning.updateHelp)
    end
end

local function enqueueInteractiveCapture(stepId, view, delay)
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    interactive.captures = interactive.captures or {}
    interactive.captures[#interactive.captures + 1] = {
        id = stepId,
        view = view,
        elapsed = 0,
        started = false,
        pendingShot = nil,
        captureIndex = 0,
        delay = delay
    }
end

local function updateInteractiveCaptures(dt)
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    local captures = interactive.captures
    if captures == nil or #captures == 0 then
        return
    end
    local keep = {}
    for _, capture in ipairs(captures) do
        capture.elapsed = (capture.elapsed or 0) + dt
        local delay = capture.delay
        if delay == nil then
            delay = ScaleProbe.INTERACTIVE_CAPTURE_DELAY_MS
        end
        if not capture.started and capture.elapsed >= delay then
            capture.started = true
            local pending = startScreenshot(capture.id, capture.view)
            if pending.immediateFail then
                finalizeScreenshot(capture.id, capture.view, false, pending.method,
                    0, pending.path, pending.activeName, pending.reason)
                capture.done = true
            else
                capture.pendingShot = pending
            end
        end
        if capture.pendingShot ~= nil then
            updatePendingShot(capture, dt)
            if capture.pendingShot == nil then
                capture.done = true
            end
        end
        if not capture.done then
            keep[#keep + 1] = capture
        end
    end
    interactive.captures = keep
end

local function applyInteractiveCandidate(candidate)
    local state = {
        parsedSpec = nil,
        usesPerBone = false,
        perFrameReapply = false,
        applyFailed = false,
        baseline = false
    }
    resetProbeScale()
    local playerModel = getProbeModel()
    if candidate == nil or playerModel == nil then
        state.applyFailed = true
        return state
    end
    if candidate.kind == "baseline" or candidate.spec == nil or candidate.scale == nil then
        state.baseline = true
        return state
    end
    local parsed, parseErr = UP.CharacterScaler.parseMethodSpec(candidate.spec)
    if parsed == nil then
        state.applyFailed = true
        log(string.format("candidate %s apply failed: %s", tostring(candidate.id), tostring(parseErr)))
        return state
    end
    state.parsedSpec = parsed
    state.usesPerBone = specUsesPerBone(parsed)
    local ok, applied, nodes = pcall(UP.CharacterScaler.applyScale,
        playerModel, candidate.scale, {anchorNode = ScaleProbe.anchorNode}, parsed)
    if not ok or applied ~= true then
        state.applyFailed = true
        local detail = nodes
        if not ok or detail == nil then
            detail = UP.CharacterScaler.lastResolveError or detail or "no target"
        end
        log(string.format("candidate %s apply failed: %s", tostring(candidate.id), tostring(detail)))
    else
        state.resolvedNodes = nodes
        if state.usesPerBone then
            local animInfo = getAnimationInfo(ScaleProbe.vehicleCharacter, playerModel)
            logAnimationInfo(candidate, animInfo)
            state.perFrameReapply = animInfo.active
        end
    end
    return state
end

local function logInteractiveWinner()
    local winner = ScaleProbe.finalWinner
    if winner == nil then
        log("interactive winner: none")
        return
    end
    local scale = tonumber(winner.scale) or 1.0
    local method = winner.spec or ScaleProbe.REFINEMENT_BASE_SPEC or "geoRoot"
    local view = getCandidateView(winner)
    local verticalSuffix = ""
    if winner.verticalOffset ~= nil then
        if type(winner.verticalOffset) == "table" then
            verticalSuffix = string.format(' verticalOffset="%s"',
                formatVector(winner.verticalOffset))
        else
            verticalSuffix = string.format(' verticalOffset="%s"',
                formatNumber(tonumber(winner.verticalOffset) or 0))
        end
    end
    log(string.format("interactive winner: %s scale=%s method=%s view=%s%s",
        getCandidateLogLabel(winner), formatNumber(scale), tostring(method), tostring(view),
        verticalSuffix))
    log(string.format('final: characterScale="%s" characterScaleMethod="%s" candidate=%s label="%s" view=%s%s',
        formatNumber(scale), tostring(method), tostring(winner.id),
        tostring(winner.name or winner.label or ""), tostring(view), verticalSuffix))
end

---Return a compact snapshot of the active interactive trial for the Help Menu.
-- @return table|nil help {phase, trial, total, showing, labelA, labelB, ready, view}
function ScaleProbe.getInteractiveHelp()
    if ScaleProbe.mode ~= "interactive" or ScaleProbe.interactive == nil then
        return nil
    end
    local interactive = ScaleProbe.interactive
    local trial = interactive.currentTrial
    local help = {
        active = true,
        phase = interactive.phase,
        trial = trial ~= nil and trial.number or 0,
        total = trial ~= nil and (trial.total or 0) or 0,
        showing = trial ~= nil and trial.showing or nil,
        ready = trial ~= nil and (trial.abSwitches or 0) >= 2,
        view = trial ~= nil and trial.view or nil
    }
    if trial ~= nil then
        help.labelA = getCandidateShortLabel(trial.a)
        help.labelB = getCandidateShortLabel(trial.b)
    end
    return help
end

local function finishInteractive(winner)
    local interactive = ScaleProbe.interactive
    ScaleProbe.finalWinner = winner
    if interactive ~= nil then
        interactive.winner = winner
        interactive.incumbent = winner
        interactive.incumbentSignature = ScaleProbe.getCandidateSignature(winner)
        interactive.currentTrial = nil
        interactive.currentCandidate = nil
    end
    if ScaleProbe.interactiveCaptureConfigured and interactive ~= nil then
        local view = getCandidateView(winner)
        if ScaleProbe.inspectReady and UP.Tuning ~= nil
            and type(UP.Tuning.setInspectView) == "function" then
            pcall(UP.Tuning.setInspectView, view)
        end
        applyInteractiveCandidate(winner)
        enqueueInteractiveCapture("winner", view, 0)
        interactive.finishing = true
        refreshHelp()
        return
    end
    ScaleProbe.finish(true)
end

local function getTrialChangeText(candidate, phase)
    if candidate == nil then
        return "none"
    end
    if phase == "refinement" and type(candidate.change) == "table" then
        return formatChangeText(candidate.change)
    end
    if candidate.kind == "baseline" then
        return "baseline"
    end
    return "method:" .. tostring(candidate.spec or ScaleProbe.REFINEMENT_BASE_SPEC or "geoRoot")
end

local function startInteractiveTrial(candidate, phase)
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    phase = phase or interactive.phase or "screening"
    local maxTrials = tonumber(ScaleProbe.INTERACTIVE_MAX_TRIALS) or 200
    if (interactive.trialCounter or 0) >= maxTrials then
        log(string.format("interactive cap reached max=%d winner=%s", maxTrials,
            tostring(interactive.incumbent ~= nil and interactive.incumbent.id or "none")))
        finishInteractive(interactive.incumbent)
        return
    end
    local a = interactive.incumbent
    if candidate == nil or a == nil then
        finishInteractive(a)
        return
    end
    interactive.phase = phase
    interactive.trialCounter = (interactive.trialCounter or 0) + 1
    local trialNumber = interactive.trialCounter
    local b = candidate
    local view = getCandidateView(b)
    if ScaleProbe.inspectReady and UP.Tuning ~= nil
        and type(UP.Tuning.setInspectView) == "function" then
        local callOk, switched, switchMessage = pcall(UP.Tuning.setInspectView, view)
        if not callOk or switched ~= true then
            log(string.format("trial=%d view=%s switch failed: %s",
                trialNumber, tostring(view),
                tostring(callOk and switchMessage or switched)))
        end
    end
    local stateA = applyInteractiveCandidate(a)
    local changeText = getTrialChangeText(b, phase)
    local trial = {
        number = trialNumber,
        phase = phase,
        a = a,
        b = b,
        view = view,
        change = b.change,
        changeText = changeText,
        showing = "A",
        abSwitches = 1,
        elapsed = 0,
        pendingResponse = nil,
        stateA = stateA,
        stateB = nil,
        cameraReassertLogged = false
    }
    interactive.currentTrial = trial
    interactive.currentCandidate = b
    interactive.evaluated = interactive.evaluated or {}
    interactive.evaluated[ScaleProbe.getCandidateSignature(b)] = true
    log(string.format('trial=%d phase=%s view=%s change=%s A="%s" B="%s" pair=%s,%s',
        trial.number, tostring(phase), tostring(view), changeText,
        getCandidateLogLabel(a), getCandidateLogLabel(b),
        tostring(a.id), tostring(b.id)))
    log(string.format("show=%s trial=%d side=A showing=A", tostring(view), trial.number))
    if ScaleProbe.interactiveCaptureConfigured then
        enqueueInteractiveCapture(string.format("trial%02d_A", trial.number), view)
    end
    refreshHelp()
end

local function switchInteractiveSide(trial)
    local nextSide = trial.showing == "A" and "B" or "A"
    trial.showing = nextSide
    local candidate = nextSide == "A" and trial.a or trial.b
    local state = applyInteractiveCandidate(candidate)
    if nextSide == "A" then
        trial.stateA = state
    else
        trial.stateB = state
    end
    trial.abSwitches = (trial.abSwitches or 0) + 1
    trial.cameraReassertLogged = false
    log(string.format("show=%s trial=%d side=%s showing=%s", tostring(trial.view), trial.number, nextSide, nextSide))
    if ScaleProbe.interactiveCaptureConfigured then
        enqueueInteractiveCapture(string.format("trial%02d_%s", trial.number, nextSide), trial.view)
    end
    refreshHelp()
end

local function logRefinementStart(interactive)
    local incumbent = interactive ~= nil and interactive.incumbent or nil
    if incumbent == nil then
        return
    end
    log(string.format("interactive refinement start base=%s scale=%s method=%s view=%s",
        tostring(incumbent.id), formatNumber(tonumber(incumbent.scale) or 1.0),
        getCandidateEffectiveSpec(incumbent), getCandidateView(incumbent)))
end

local function startNextRefinementTrial()
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    local incumbent = interactive.incumbent
    if ScaleProbe.REFINEMENT_ENABLED ~= true then
        finishInteractive(incumbent)
        return
    end
    local nextId = (interactive.refinementCounter or 0) + 1
    local candidate = ScaleProbe.buildNextRefinementCandidate(incumbent, {
        evaluated = interactive.evaluated,
        rejected = interactive.rejectedForIncumbent,
        preferredScaleDir = interactive.preferredScaleDir,
        nextId = nextId
    })
    if candidate == nil then
        finishInteractive(incumbent)
        return
    end
    interactive.refinementCounter = nextId
    startInteractiveTrial(candidate, "refinement")
end

local function enterRefinement(reason)
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    local incumbent = interactive.incumbent
    if incumbent == nil then
        finishInteractive(nil)
        return
    end
    if ScaleProbe.REFINEMENT_ENABLED ~= true then
        finishInteractive(incumbent)
        return
    end
    interactive.phase = "refinement"
    interactive.preferredScaleDir = 1
    interactive.rejectedForIncumbent = {}
    interactive.incumbentSignature = ScaleProbe.getCandidateSignature(incumbent)
    interactive.visitedIncumbents = interactive.visitedIncumbents or {}
    interactive.visitedIncumbents[interactive.incumbentSignature] = true
    interactive.evaluated = interactive.evaluated or {}
    interactive.evaluated[interactive.incumbentSignature] = true
    logRefinementStart(interactive)
    startNextRefinementTrial()
end

local function startNextScreeningTrial()
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    local plan = interactive.screeningPlan or {}
    local incumbent = interactive.incumbent
    local incumbentSignature = ScaleProbe.getCandidateSignature(incumbent)
    interactive.evaluated = interactive.evaluated or {}
    local index = interactive.screeningIndex or 1
    while index <= #plan do
        local candidate = plan[index]
        index = index + 1
        interactive.screeningIndex = index
        if candidate ~= nil then
            local signature = ScaleProbe.getCandidateSignature(candidate)
            if signature ~= incumbentSignature and interactive.evaluated[signature] ~= true then
                startInteractiveTrial(candidate, "screening")
                return
            end
            log(string.format("screening skip candidate=%s reason=evaluated",
                tostring(candidate.id)))
        end
    end
    enterRefinement("screening-exhausted")
end

local function completeInteractiveTrial(choice)
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    local trial = interactive.currentTrial
    if trial == nil then
        return
    end
    local incumbent = trial.a
    local candidate = trial.b
    local winner = choice == "B" and candidate or incumbent
    local sigB = ScaleProbe.getCandidateSignature(candidate)
    log(string.format("trial=%d phase=%s view=%s A=%s B=%s choice=%s winner=%s",
        trial.number, tostring(trial.phase), tostring(trial.view),
        tostring(trial.a.id), tostring(trial.b.id),
        tostring(choice), tostring(winner.id)))
    table.insert(ScaleProbe.results, {
        trial = trial.number,
        phase = trial.phase,
        view = trial.view,
        a = trial.a.id,
        b = trial.b.id,
        choice = choice,
        winner = winner.id,
        change = trial.changeText
    })
    interactive.currentTrial = nil
    interactive.currentCandidate = nil
    interactive.evaluated = interactive.evaluated or {}
    interactive.evaluated[sigB] = true
    interactive.rejectedForIncumbent = interactive.rejectedForIncumbent or {}
    if choice == "B" then
        interactive.incumbent = candidate
        interactive.incumbentSignature = sigB
        interactive.visitedIncumbents = interactive.visitedIncumbents or {}
        interactive.visitedIncumbents[sigB] = true
        if trial.phase == "screening" then
            enterRefinement("screening-win")
            return
        end
        interactive.rejectedForIncumbent = {}
        local change = candidate ~= nil and candidate.change or nil
        if type(change) == "table" and change.kind == "scale" then
            local delta = tonumber(change.delta) or 0
            if delta > 0 then
                interactive.preferredScaleDir = 1
            elseif delta < 0 then
                interactive.preferredScaleDir = -1
            end
        end
        startNextRefinementTrial()
        return
    end
    interactive.rejectedForIncumbent[sigB] = true
    interactive.incumbent = incumbent
    interactive.incumbentSignature = ScaleProbe.getCandidateSignature(incumbent)
    if trial.phase == "screening" then
        startNextScreeningTrial()
        return
    end
    startNextRefinementTrial()
end

local function beginInteractiveSession()
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    ScaleProbe.phase = "interactive"
    interactive.phase = "screening"
    if #(interactive.screeningPlan or {}) > 0 then
        startNextScreeningTrial()
    else
        enterRefinement("screening-empty")
    end
end

local function updateInteractive(dt)
    local interactive = ScaleProbe.interactive
    if interactive == nil then
        return
    end
    if interactive.finishing then
        if ScaleProbe.inspectReady and UP.Tuning ~= nil
            and type(UP.Tuning.refreshInspect) == "function" then
            pcall(UP.Tuning.refreshInspect)
        end
        updateInteractiveCaptures(dt)
        if #(interactive.captures or {}) == 0 then
            ScaleProbe.finish(true)
        end
        return
    end
    local trial = interactive.currentTrial
    if trial == nil then
        if interactive.phase == "screening" then
            startNextScreeningTrial()
        else
            startNextRefinementTrial()
        end
        return
    end
    if trial.pendingResponse ~= nil then
        completeInteractiveTrial(trial.pendingResponse)
        return
    end
    local candidate = trial.showing == "A" and trial.a or trial.b
    local state = trial.showing == "A" and trial.stateA or trial.stateB
    if state ~= nil and state.perFrameReapply and state.parsedSpec ~= nil
        and candidate ~= nil and candidate.scale ~= nil then
        local playerModel = getProbeModel()
        if playerModel ~= nil then
            pcall(UP.CharacterScaler.applyScale, playerModel, candidate.scale,
                {anchorNode = ScaleProbe.anchorNode}, state.parsedSpec)
        end
    end
    if ScaleProbe.inspectReady and UP.Tuning ~= nil
        and type(UP.Tuning.refreshInspect) == "function" then
        local callOk, activeOk, activeName, reasserted = pcall(UP.Tuning.refreshInspect)
        if callOk and reasserted == true and not trial.cameraReassertLogged then
            trial.cameraReassertLogged = true
            log(string.format("trial=%d camera reasserted (active=%s)",
                trial.number, tostring(activeName)))
        end
    end
    updateInteractiveCaptures(dt)
    trial.elapsed = (trial.elapsed or 0) + dt
    local guard = 0
    while trial.pendingResponse == nil and trial.elapsed >= ScaleProbe.AB_SWITCH_MS
        and guard < 50 do
        guard = guard + 1
        trial.elapsed = trial.elapsed - ScaleProbe.AB_SWITCH_MS
        switchInteractiveSide(trial)
    end
end

---Record a response for the current interactive trial.
-- Accepts "A", "B", or "same"; ignored until one full A/B cycle has shown.
-- @param string choice
-- @return boolean accepted, string|nil message
function ScaleProbe.submitResponse(choice)
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    if ScaleProbe.mode ~= "interactive" or not ScaleProbe.running then
        return false, "no active interactive probe"
    end
    local interactive = ScaleProbe.interactive
    local trial = interactive ~= nil and interactive.currentTrial or nil
    if trial == nil then
        return false, "no active trial"
    end
    local normalized = tostring(choice or ""):lower()
    if normalized == "a" then
        normalized = "A"
    elseif normalized == "b" then
        normalized = "B"
    elseif normalized == "this" then
        normalized = "this"
    elseif normalized == "same" or normalized == "s" or normalized == "unsure" then
        normalized = "same"
    elseif normalized == "neither" or normalized == "n" then
        normalized = "neither"
    else
        return false, "unknown response"
    end
    local resolved = normalized
    if normalized == "this" then
        if trial.showing == "A" then
            resolved = "A"
        elseif trial.showing == "B" then
            resolved = "B"
        else
            return false, "no active image"
        end
    end
    if trial.pendingResponse ~= nil then
        return false, "response already recorded"
    end
    if (trial.abSwitches or 0) < 2 then
        log(string.format("response ignored trial=%d side=%s choice=%s reason=not-ready",
            trial.number, tostring(trial.showing), normalized))
        return false, "trial not ready"
    end
    trial.pendingResponse = resolved
    return true, resolved
end

local function advanceStep()
    ScaleProbe.stepIndex = (ScaleProbe.stepIndex or 0) + 1
    ScaleProbe.currentStep = nil
    ScaleProbe.phase = "next"
    ScaleProbe.holdElapsed = 0
end

local function startStep()
    local step = ScaleProbe.stepQueue[ScaleProbe.stepIndex]
    if step == nil then
        ScaleProbe.finish(true)
        return
    end
    ScaleProbe.currentStep = step
    step.resolvedNodes = nil
    step.applyFailed = false
    step.drift = false
    step.pivotDeltas = nil
    step.perFrameReapply = false
    step.usesPerBone = false
    step.parsedSpec = nil
    step.cameraReassertLogged = false
    step.screenshotResult = nil
    step.pendingShot = nil
    step.captureIndex = 0

    resetProbeScale()

    local playerModel = getProbeModel()
    local origins = UP.CharacterScaler.getOriginPositions(playerModel)
    if step.kind == "baseline" then
        captureBaseline(playerModel)
        step.pivotDeltas = {{0, 0, 0}, {0, 0, 0}}
        log(string.format("%s pivot: skelRoot delta=%s geoRoot delta=%s",
            tostring(step.id),
            formatVector(step.pivotDeltas[1]), formatVector(step.pivotDeltas[2])))
    else
        local parsed, parseErr = UP.CharacterScaler.parseMethodSpec(step.spec)
        if parsed == nil then
            step.applyFailed = true
            log(string.format("%s apply failed: %s", tostring(step.id), tostring(parseErr)))
        else
            step.parsedSpec = parsed
            step.usesPerBone = specUsesPerBone(parsed)
            local context = {anchorNode = ScaleProbe.anchorNode}
            local ok, applied, nodes = pcall(UP.CharacterScaler.applyScale,
                playerModel, step.scale, context, parsed)
            if not ok or applied ~= true then
                step.applyFailed = true
                local detail = nodes
                if not ok or detail == nil then
                    detail = UP.CharacterScaler.lastResolveError or detail or "no target"
                end
                log(string.format("%s apply failed: %s", tostring(step.id), tostring(detail)))
            else
                step.resolvedNodes = nodes
            end
        end

        local baseline = ScaleProbe.baseline or {}
        local skelDelta, geoDelta = UP.CharacterScaler.getOriginDeltas(playerModel, baseline)
        if step.compensate and not step.applyFailed then
            log(string.format("%s pivot pre: skelRoot delta=%s geoRoot delta=%s",
                tostring(step.id), formatVector(skelDelta), formatVector(geoDelta)))
            local compOk, info = pcall(UP.CharacterScaler.applyPivotCompensation, playerModel, baseline)
            if compOk and info ~= nil then
                skelDelta = info.skelAfter or {0, 0, 0}
                geoDelta = info.geoAfter or {0, 0, 0}
                log(string.format("%s compensation adjusted='%s' skelAfter=%s geoAfter=%s",
                    tostring(step.id), table.concat(info.adjusted or {}, ","),
                    formatVector(skelDelta), formatVector(geoDelta)))
            else
                log(string.format("%s compensation failed: %s", tostring(step.id), tostring(info)))
            end
        end
        if step.pivotDeltas == nil then
            step.pivotDeltas = {skelDelta, geoDelta}
        end
        step.drift = vectorMagnitude(skelDelta) > ScaleProbe.DRIFT_THRESHOLD
            or vectorMagnitude(geoDelta) > ScaleProbe.DRIFT_THRESHOLD
        log(string.format("%s pivot: skelRoot delta=%s geoRoot delta=%s",
            tostring(step.id), formatVector(skelDelta), formatVector(geoDelta)))

        if step.usesPerBone then
            local vehicle = ScaleProbe.vehicle
            local seat = vehicle ~= nil and vehicle.spec_enterablePassenger ~= nil
                and vehicle.spec_enterablePassenger.passengerSeats[ScaleProbe.seatIndex] or nil
            local vehicleCharacter = seat ~= nil and seat.vehicleCharacter or nil
            local animInfo = getAnimationInfo(vehicleCharacter, playerModel)
            logAnimationInfo(step, animInfo)
            step.perFrameReapply = animInfo.active
        end
    end

    if step.applyFailed then
        recordStep(step)
        advanceStep()
        return
    end

    ScaleProbe.phase = "hold"
    ScaleProbe.holdElapsed = 0
    ScaleProbe.holdFrames = 0
    if ScaleProbe.inspectReady then
        log(string.format("capture %s in 3..2..1", tostring(step.id)))
    end
end

local function logSummary()
    if ScaleProbe.mode == "interactive" then
        log(string.format("summary: %s", formatScreenshotSummary()))
        logInteractiveWinner()
        if isRunInvalid() then
            log("INVALID (no valid visual evidence)")
        end
        return
    end
    local parts = {}
    local winner = nil
    for _, result in ipairs(ScaleProbe.results) do
        local uniformText = "FAIL"
        if result.uniformPass then
            uniformText = "PASS"
        elseif result.nested then
            uniformText = "FAIL(nested)"
        end
        parts[#parts + 1] = string.format("%s %s bone=%s rigid=%s body=%s style=%s nest=%s uniform=%s%s",
            result.id, result.name,
            formatNumber(result.boneRatio), formatNumber(result.rigidRatio),
            formatNumber(result.bodyRatio), formatNumber(result.styleRatio),
            result.nested and "yes" or "no",
            uniformText,
            result.compensated and " comp=1" or "")
        if result.uniformPass and winner == nil then
            winner = result
        end
    end
    log("summary: " .. table.concat(parts, "; ") .. "; " .. formatScreenshotSummary())
    if winner ~= nil then
        log(string.format("winner: %s %s (s=%s)", winner.id, winner.name, formatNumber(winner.scale)))
    else
        log("winner: none")
    end
    if isRunInvalid() then
        log("INVALID (no valid visual evidence)")
    end
end

local function updateInternal(dt)
    if not ScaleProbe.running then
        return
    end
    dt = tonumber(dt) or 0

    if ScaleProbe.phase == "prepare" then
        ScaleProbe.prepareElapsed = (ScaleProbe.prepareElapsed or 0) + dt
        local seatIndex, seat, vehicleCharacter, playerModel = findProbeTarget(ScaleProbe.vehicle, true)
        if seatIndex == nil and ScaleProbe.prepareElapsed >= ScaleProbe.PREPARE_STYLE_GRACE_MS then
            seatIndex, seat, vehicleCharacter, playerModel = findProbeTarget(ScaleProbe.vehicle, false)
            if seatIndex ~= nil then
                log(string.format("model ready (style not fully loaded after %sms, proceeding)",
                    formatNumber(ScaleProbe.PREPARE_STYLE_GRACE_MS)))
            end
        end
        if seatIndex ~= nil then
            ScaleProbe.seatIndex = seatIndex
            ScaleProbe.seat = seat
            ScaleProbe.vehicleCharacter = vehicleCharacter
            ScaleProbe.playerModel = playerModel
            ScaleProbe.anchorNode = getAnchorNode(ScaleProbe.vehicle, seatIndex, seat)
            log(string.format("model ready: seat %d model='%s' skeleton='%s' mesh='%s'",
                seatIndex, getNodeName(playerModel.rootNode),
                getNodeName(playerModel.skeleton), getNodeName(playerModel.mesh)))
            prepareInspectCamera()
            if ScaleProbe.mode == "interactive" then
                beginInteractiveSession()
            else
                ScaleProbe.stepIndex = 1
                ScaleProbe.phase = "next"
            end
            return
        end
        if ScaleProbe.prepareElapsed >= ScaleProbe.PREPARE_TIMEOUT_MS then
            log(string.format("aborted: character model not loaded within %sms",
                formatNumber(ScaleProbe.PREPARE_TIMEOUT_MS)))
            ScaleProbe.finish(false)
        end
        return
    end

    if ScaleProbe.mode == "interactive" then
        updateInteractive(dt)
        return
    end

    if ScaleProbe.phase == "next" then
        if ScaleProbe.currentStep == nil then
            startStep()
        end
        return
    end

    if ScaleProbe.phase == "hold" then
        local step = ScaleProbe.currentStep
        if step == nil then
            ScaleProbe.phase = "next"
            return
        end
        ScaleProbe.holdElapsed = (ScaleProbe.holdElapsed or 0) + dt
        ScaleProbe.holdFrames = (ScaleProbe.holdFrames or 0) + 1

        if step.perFrameReapply and step.parsedSpec ~= nil and step.scale ~= nil then
            local playerModel = getProbeModel()
            if playerModel ~= nil then
                pcall(UP.CharacterScaler.applyScale, playerModel, step.scale,
                    {anchorNode = ScaleProbe.anchorNode}, step.parsedSpec)
            end
        end

        if ScaleProbe.inspectReady and UP.Tuning ~= nil
            and type(UP.Tuning.refreshInspect) == "function" then
            local callOk, activeOk, activeName, reasserted = pcall(UP.Tuning.refreshInspect)
            if callOk and reasserted == true and not step.cameraReassertLogged then
                step.cameraReassertLogged = true
                log(string.format("%s camera reasserted (active=%s)",
                    tostring(step.id), tostring(activeName)))
            end
        end

        if step.pendingShot ~= nil then
            updatePendingShot(step, dt)
        end

        local captureViews = ScaleProbe.runViews
            or (ScaleProbe.getSelectedViews and ScaleProbe.getSelectedViews())
            or ScaleProbe.CAPTURE_VIEWS or {}
        local captureCount = #captureViews
        if ScaleProbe.inspectReady and step.pendingShot == nil
            and ScaleProbe.holdElapsed >= ScaleProbe.SCREENSHOT_DELAY_MS
            and (ScaleProbe.holdFrames or 0) >= 1
            and (step.captureIndex or 0) < captureCount then
            local view = captureViews[(step.captureIndex or 0) + 1]
            local pending = startScreenshot(step.id, view)
            if pending.immediateFail then
                step.screenshotResult = finalizeScreenshot(step.id, view, false, pending.method,
                    0, pending.path, pending.activeName, pending.reason)
                step.captureIndex = (step.captureIndex or 0) + 1
            else
                step.pendingShot = pending
            end
        end

        local capturesComplete = not ScaleProbe.inspectReady
            or (step.captureIndex or 0) >= captureCount
        if ScaleProbe.holdElapsed >= ScaleProbe.HOLD_MS and step.pendingShot == nil
            and capturesComplete then
            recordStep(step)
            resetProbeScale()
            advanceStep()
        end
    end
end

---Stop the probe, reset scale, stop inspect camera and restore preview state.
-- @param boolean success
function ScaleProbe.finish(success)
    if not ScaleProbe.running and ScaleProbe.phase == nil then
        return
    end
    pcall(resetProbeScale)

    if ScaleProbe.createdSession and UP.Tuning ~= nil then
        pcall(UP.Tuning.stop)
    elseif ScaleProbe.startedInspect and UP.Tuning ~= nil then
        pcall(UP.Tuning.stopInspect)
    end

    if ScaleProbe.preActive == false and EnterablePassenger ~= nil
        and EnterablePassenger.DEBUG_ACTIVE == true and UP.Debug ~= nil then
        pcall(UP.Debug.toggle)
    end

    if g_currentMission ~= nil and type(g_currentMission.removeUpdateable) == "function" then
        pcall(g_currentMission.removeUpdateable, g_currentMission, ScaleProbe)
    end

    if success and not ScaleProbe.summaryLogged then
        ScaleProbe.summaryLogged = true
        pcall(logSummary)
    end

    ScaleProbe.running = false
    ScaleProbe.phase = nil
    ScaleProbe.currentStep = nil
    local shotSummary = formatScreenshotSummary()
    if success then
        if isRunInvalid() then
            log(string.format("done %s INVALID (no valid visual evidence)", shotSummary))
        else
            log(string.format("done %s", shotSummary))
        end
    else
        log(string.format("done (aborted) %s", shotSummary))
    end
    ScaleProbe.mode = nil
    ScaleProbe.interactive = nil
    ScaleProbe.finalWinner = nil
    ScaleProbe.interactiveCaptureConfigured = false
    refreshHelp()
end

---Start the probe session (interactive tournament or scripted batch).
-- @param string mode "interactive" | "batch"
-- @return boolean ok, string message
local function startProbeSession(mode)
    if g_dedicatedServer ~= nil then
        return false, "unavailable on dedicated server"
    end
    if ScaleProbe.running then
        return false, "probe already running"
    end
    if UP.Debug == nil or type(UP.Debug.resolveTargetVehicle) ~= "function" then
        return false, "Debug module unavailable"
    end
    if EnterablePassenger == nil then
        return false, "EnterablePassenger unavailable"
    end
    if UP.CharacterScaler == nil then
        return false, "CharacterScaler unavailable"
    end
    if g_currentMission == nil or type(g_currentMission.addUpdateable) ~= "function" then
        return false, "mission addUpdateable unavailable"
    end

    local interactivePlan = nil
    if mode == "interactive" then
        interactivePlan = ScaleProbe.buildScreeningPlan()
        if type(interactivePlan) ~= "table" or #interactivePlan == 0 then
            return false, "no interactive candidates configured"
        end
    end

    local vehicle = UP.Debug.resolveTargetVehicle()
    if vehicle == nil then
        local message = "no vehicle with passenger seats within 20 m"
        warn(message)
        return false, message
    end

    local preActive = EnterablePassenger.DEBUG_ACTIVE == true
    local preInspect = UP.Tuning ~= nil and UP.Tuning.inspect ~= nil
    local hadSession = UP.Tuning ~= nil and UP.Tuning.session ~= nil

    if not preActive then
        pcall(UP.Debug.toggle)
        if EnterablePassenger.DEBUG_ACTIVE ~= true then
            local message = "could not enable preview (no style or target)"
            warn(message)
            return false, message
        end
    else
        -- Preview already on: make sure the target vehicle actually has a
        -- character loading (it may have been toggled on for another vehicle).
        local spec = vehicle.spec_enterablePassenger
        local seats = spec ~= nil and spec.passengerSeats or {}
        local anyModel = false
        for _, seat in ipairs(seats) do
            local vehicleCharacter = seat ~= nil and seat.vehicleCharacter or nil
            if vehicleCharacter ~= nil and vehicleCharacter.playerModel ~= nil then
                anyModel = true
                break
            end
        end
        if not anyModel and type(UP.Debug.resolveStyle) == "function" then
            local style = UP.Debug.resolveStyle(vehicle)
            if style ~= nil then
                for i = 1, #seats do
                    pcall(vehicle.setPassengerSeatCharacter, vehicle, i, style)
                end
            end
        end
    end

    ScaleProbe.vehicle = vehicle
    ScaleProbe.preActive = preActive
    ScaleProbe.preInspect = preInspect
    ScaleProbe.hadSessionBefore = hadSession
    ScaleProbe.startedInspect = false
    ScaleProbe.createdSession = false
    ScaleProbe.inspectReady = false
    ScaleProbe.screenshotWarned = false
    ScaleProbe.screenshotStatus = nil
    ScaleProbe.screenshotsOk = 0
    ScaleProbe.screenshotsFailed = 0
    ScaleProbe.seatIndex = nil
    ScaleProbe.seat = nil
    ScaleProbe.vehicleCharacter = nil
    ScaleProbe.playerModel = nil
    ScaleProbe.anchorNode = nil
    ScaleProbe.baseline = nil
    ScaleProbe.measurements = nil
    local selectedViews = ScaleProbe.getSelectedViews()
    local runViews = {}
    for i, view in ipairs(selectedViews) do
        runViews[i] = view
    end
    ScaleProbe.runViews = runViews
    ScaleProbe.mode = mode
    ScaleProbe.interactive = nil
    ScaleProbe.finalWinner = nil
    ScaleProbe.interactiveCaptureConfigured = false
    local interactiveStartInfo = nil
    if mode == "interactive" then
        local startCandidate = interactivePlan[1]
        if ScaleProbe.INTERACTIVE_START_ID ~= nil then
            for _, candidate in ipairs(interactivePlan) do
                if tostring(candidate.id) == tostring(ScaleProbe.INTERACTIVE_START_ID) then
                    startCandidate = candidate
                    break
                end
            end
        end
        local screeningPlan = {}
        for _, candidate in ipairs(interactivePlan) do
            if candidate ~= startCandidate then
                screeningPlan[#screeningPlan + 1] = candidate
            end
        end
        local uniqueViews = {}
        local seenViews = {}
        for _, candidate in ipairs(interactivePlan) do
            local view = getCandidateView(candidate)
            if not seenViews[view] then
                seenViews[view] = true
                uniqueViews[#uniqueViews + 1] = view
            end
        end
        local startSignature = ScaleProbe.getCandidateSignature(startCandidate)
        local evaluated = {}
        evaluated[startSignature] = true
        ScaleProbe.interactive = {
            phase = "screening",
            incumbent = startCandidate,
            incumbentSignature = startSignature,
            screeningPlan = screeningPlan,
            screeningIndex = 1,
            currentCandidate = nil,
            currentTrial = nil,
            evaluated = evaluated,
            visitedIncumbents = {[startSignature] = true},
            preferredScaleDir = 1,
            rejectedForIncumbent = {},
            trialCounter = 0,
            refinementCounter = 0,
            captures = {},
            finishing = false,
            winner = nil
        }
        ScaleProbe.interactiveCaptureConfigured = ScaleProbe.INTERACTIVE_CAPTURE == true
        ScaleProbe.stepQueue = {}
        ScaleProbe.stepIndex = 0
        interactiveStartInfo = {
            screening = #interactivePlan,
            trials = #screeningPlan,
            refinement = ScaleProbe.REFINEMENT_ENABLED == true and "local" or "off",
            views = table.concat(uniqueViews, ",")
        }
    else
        ScaleProbe.stepQueue = buildInitialSteps()
        ScaleProbe.stepIndex = 0
    end
    ScaleProbe.currentStep = nil
    ScaleProbe.phase = "prepare"
    ScaleProbe.prepareElapsed = 0
    ScaleProbe.holdElapsed = 0
    ScaleProbe.summaryLogged = false
    ScaleProbe.results = {}
    ScaleProbe.running = true

    local addOk, addErr = pcall(g_currentMission.addUpdateable, g_currentMission, ScaleProbe)
    if not addOk then
        ScaleProbe.running = false
        ScaleProbe.phase = nil
        ScaleProbe.mode = nil
        ScaleProbe.interactive = nil
        ScaleProbe.interactiveCaptureConfigured = false
        if not preActive and EnterablePassenger.DEBUG_ACTIVE == true then
            pcall(UP.Debug.toggle)
        end
        local message = "could not register updateable: " .. tostring(addErr)
        warn(message)
        return false, message
    end

    log(string.format("start vehicle=%s preview=%s prePreview=%s", getVehicleLabel(vehicle),
        preActive and "already-on" or "turned-on", preActive and "on" or "off"))
    log(string.format("config views=%s", table.concat(ScaleProbe.runViews, ",")))
    if mode == "interactive" then
        log(string.format("interactive start screening=%d refinement=%s views=%s trials=%d",
            interactiveStartInfo.screening, interactiveStartInfo.refinement,
            interactiveStartInfo.views, interactiveStartInfo.trials))
        if ScaleProbe.interactiveCaptureConfigured then
            logValidationCapability()
        end
        refreshHelp()
        return true, "interactive scale probe started"
    end
    logValidationCapability()
    return true, "scale probe started"
end

---Run the interactive A/B tournament probe (console command / Ctrl+F4).
-- @return boolean ok, string message
function ScaleProbe.run()
    return startProbeSession("interactive")
end

---Run the scripted batch matrix probe (console-only dev entry).
-- @return boolean ok, string message
function ScaleProbe.runBatch()
    return startProbeSession("batch")
end

---Console command upScaleProbe callback (interactive A/B tournament).
function ScaleProbe:consoleCommandProbe()
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, message = pcall(ScaleProbe.run)
    if not ok then
        warn("console command failed: " .. tostring(message))
        return "error: " .. tostring(message)
    end
    return tostring(message)
end

---Console command upScaleProbeBatch callback (scripted batch matrix).
function ScaleProbe:consoleCommandProbeBatch()
    if g_dedicatedServer ~= nil then
        return "unavailable on dedicated server"
    end
    local ok, message = pcall(ScaleProbe.runBatch)
    if not ok then
        warn("console command failed: " .. tostring(message))
        return "error: " .. tostring(message)
    end
    return tostring(message)
end

---Updateable entry point (dt in milliseconds).
-- @param float dt
function ScaleProbe:update(dt)
    if not ScaleProbe.running then
        return
    end
    local ok, err = pcall(updateInternal, dt)
    if not ok then
        warn("error: " .. tostring(err))
        pcall(ScaleProbe.finish, false)
    end
end

if g_dedicatedServer == nil then
    if addConsoleCommand ~= nil then
        local ok, err = pcall(addConsoleCommand,
            "upScaleProbe",
            "Run the interactive A/B characterScale probe (dev-only diagnostic)",
            "consoleCommandProbe", ScaleProbe)
        if not ok and not ScaleProbe.REGISTER_WARNED and UP.warn ~= nil then
            ScaleProbe.REGISTER_WARNED = true
            UP.warn("could not register upScaleProbe: " .. tostring(err))
        end
        local batchOk, batchErr = pcall(addConsoleCommand,
            "upScaleProbeBatch",
            "Run the scripted batch characterScale probe (dev-only diagnostic)",
            "consoleCommandProbeBatch", ScaleProbe)
        if not batchOk and not ScaleProbe.REGISTER_WARNED and UP.warn ~= nil then
            ScaleProbe.REGISTER_WARNED = true
            UP.warn("could not register upScaleProbeBatch: " .. tostring(batchErr))
        end
    end
elseif UP.log ~= nil then
    UP.log("dedicated server detected; scale probe disabled")
end
