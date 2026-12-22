--[[
    FS25 Universal Passengers
    CharacterScaler: applies uniform characterScale to the character skeleton
    (or a dev-only diagnostic method; see below).

    Skeleton-only rationale (corrected per plan section 10.13.1 evidence):
    skinned body/clothing vertices ignore container-node scale on mesh/style
    nodes (v0.2.5.0 moved only the rigid hat) AND ignore the skeleton node's
    scale (v0.2.6.0 moved only rigid bone-attached parts like hat/hair). The
    only build that visibly scaled the skinned body was v0.2.4.0, whose
    catch-all set included the player i3d component root nodes. The
    "components" method isolates that set (scale playerModel.components[i].node).

    The scaled target is selected by CharacterScaler.method (default
    "skeleton" until verification picks a winner):
      "skeleton"   -> playerModel.skeleton
      "components" -> every live playerModel.components[i].node
      "root"       -> playerModel.rootNode
      "anchor"     -> context.anchorNode (rig character anchor)
    METHOD order is the hotkey cycle order (Ctrl+F6 / upScaleMethod). The
    method is a dev-only diagnostic and is never persisted.
]]

UP = UP or {}
UP.CharacterScaler = UP.CharacterScaler or {}

local CharacterScaler = UP.CharacterScaler

CharacterScaler.METHODS = {"skeleton", "components", "root", "anchor"}
CharacterScaler.method = "skeleton"
CharacterScaler.modelStates = setmetatable({}, {__mode = "k"})

local function isLiveNode(node)
    return node ~= nil and node ~= 0 and entityExists(node)
end

local function collectComponentNodes(playerModel)
    local nodes = {}
    local components = playerModel ~= nil and playerModel.components or nil
    if type(components) ~= "table" then
        return nodes
    end

    local function addEntry(entry)
        local node = nil
        if type(entry) == "table" then
            node = entry.node
        elseif type(entry) == "number" then
            node = entry
        end
        if isLiveNode(node) then
            table.insert(nodes, node)
        end
    end

    if #components > 0 then
        for _, entry in ipairs(components) do
            addEntry(entry)
        end
    else
        for _, entry in pairs(components) do
            addEntry(entry)
        end
    end
    return nodes
end

---Resolve the scale target node list for the active method.
-- @param table playerModel
-- @param table|nil context {anchorNode = rig character anchor}
-- @return table nodes (may be empty), string method
function CharacterScaler.resolveTarget(playerModel, context)
    local method = CharacterScaler.method or "skeleton"
    if playerModel == nil then
        return {}, method
    end
    if method == "skeleton" then
        return {playerModel.skeleton}, method
    elseif method == "components" then
        return collectComponentNodes(playerModel), method
    elseif method == "root" then
        return {playerModel.rootNode}, method
    elseif method == "anchor" then
        local anchorNode = context ~= nil and context.anchorNode or nil
        return {anchorNode}, method
    end
    return {}, method
end

---Apply a uniform scale to the character scale target node(s).
-- @param table playerModel
-- @param number scale
-- @param table|nil context {anchorNode = rig character anchor}
-- @return boolean applied, table|nil nodes
function CharacterScaler.applyScale(playerModel, scale, context)
    if playerModel == nil or scale == nil then
        return false, nil
    end

    local candidateNodes, method = CharacterScaler.resolveTarget(playerModel, context)
    local nodes = {}
    for _, node in ipairs(candidateNodes or {}) do
        if isLiveNode(node) then
            table.insert(nodes, node)
        end
    end
    if #nodes == 0 then
        if UP.warn ~= nil then
            UP.warn(string.format("characterScale: target node missing for method '%s'", tostring(method)))
        end
        return false, nil
    end

    local state = CharacterScaler.modelStates[playerModel]
    if state == nil then
        state = {baseScales = {}}
        CharacterScaler.modelStates[playerModel] = state
    end

    for _, node in ipairs(nodes) do
        local base = state.baseScales[node]
        if base == nil then
            local sx, sy, sz = getScale(node)
            base = {sx or 1, sy or 1, sz or 1}
            state.baseScales[node] = base
        end
        setScale(node, base[1] * scale, base[2] * scale, base[3] * scale)
    end

    state.lastScale = scale
    state.lastNodes = nodes
    state.lastNode = #nodes == 1 and nodes[1] or nil
    return true, nodes
end

---Advance to the next scale method (wraps around METHODS order).
-- @return string method
function CharacterScaler.cycleMethod()
    local methods = CharacterScaler.METHODS
    local current = CharacterScaler.method
    local nextIndex = 1
    for i, method in ipairs(methods) do
        if method == current then
            nextIndex = (i % #methods) + 1
            break
        end
    end
    CharacterScaler.method = methods[nextIndex]
    return CharacterScaler.method
end

---Reset a model's scaled target node(s) to their captured base scales.
-- @param table playerModel
function CharacterScaler.resetScale(playerModel)
    if playerModel == nil then
        return
    end
    local state = CharacterScaler.modelStates[playerModel]
    if state == nil then
        return
    end
    for node, base in pairs(state.baseScales) do
        if entityExists(node) then
            setScale(node, base[1], base[2], base[3])
        end
    end
    state.lastScale = 1.0
end
