--[[
    FS25 Universal Passengers
    CharacterScaler: applies uniform characterScale to the actual HumanModel
    asset nodes (skeleton, mesh, style parts such as clothing and headgear).
    Scaling the external character anchor alone does not reliably reach these
    nodes, so each top-level asset root is scaled explicitly.
]]

UP = UP or {}
UP.CharacterScaler = UP.CharacterScaler or {}

local CharacterScaler = UP.CharacterScaler

CharacterScaler.STYLE_FIELDS = {
    "faceNode",
    "hairNode",
    "headgearNode",
    "glassesNode",
    "facegearNode",
    "beardNode",
    "topNode",
    "glovesNode",
    "bottomNode",
    "footwearNode",
    "onepieceNode"
}

CharacterScaler.modelStates = setmetatable({}, {__mode = "k"})

local function isAncestorOf(ancestor, node)
    if ancestor == nil or node == nil then
        return false
    end
    local current = node
    for _ = 1, 100 do
        if current == nil or current == 0 then
            return false
        end
        local parent = getParent(current)
        if parent == nil or parent == 0 then
            return false
        end
        if parent == ancestor then
            return true
        end
        current = parent
    end
    return false
end

---Collect top-level asset root nodes of a HumanModel.
-- @param table playerModel
-- @return table roots
function CharacterScaler.collectAssetRoots(playerModel)
    if playerModel == nil then
        return {}
    end

    local candidates = {}
    local seen = {}
    local function add(node)
        if node ~= nil and node ~= 0 and not seen[node] and entityExists(node) then
            seen[node] = true
            table.insert(candidates, node)
        end
    end

    add(playerModel.skeleton)
    add(playerModel.mesh)
    for _, field in ipairs(CharacterScaler.STYLE_FIELDS) do
        add(playerModel[field])
    end

    -- Include direct children of the model root (except ancestors of skeleton/mesh)
    -- to catch any additional body parts not covered by the named style fields.
    local rootNode = playerModel.rootNode
    if rootNode ~= nil and rootNode ~= 0 and entityExists(rootNode) then
        local childCount = getNumOfChildren(rootNode)
        for i = 0, childCount - 1 do
            local child = getChildAt(rootNode, i)
            if child ~= nil and child ~= 0 then
                if not isAncestorOf(child, playerModel.skeleton)
                    and not isAncestorOf(child, playerModel.mesh) then
                    add(child)
                end
            end
        end
    end

    if #candidates == 0 then
        add(rootNode)
        return candidates
    end

    local roots = {}
    for _, node in ipairs(candidates) do
        local hasCandidateAncestor = false
        for _, other in ipairs(candidates) do
            if other ~= node and isAncestorOf(other, node) then
                hasCandidateAncestor = true
                break
            end
        end
        if not hasCandidateAncestor then
            table.insert(roots, node)
        end
    end

    return roots
end

---Apply a uniform scale to all top-level character asset roots.
-- @param table playerModel
-- @param number scale
-- @return boolean applied, table roots
function CharacterScaler.applyScale(playerModel, scale)
    if playerModel == nil or scale == nil then
        return false, {}
    end

    local roots = CharacterScaler.collectAssetRoots(playerModel)
    if #roots == 0 then
        return false, {}
    end

    local state = CharacterScaler.modelStates[playerModel]
    if state == nil then
        state = {baseScales = {}}
        CharacterScaler.modelStates[playerModel] = state
    end

    for _, node in ipairs(roots) do
        local base = state.baseScales[node]
        if base == nil then
            local sx, sy, sz = getScale(node)
            base = {sx or 1, sy or 1, sz or 1}
            state.baseScales[node] = base
        end
        setScale(node, base[1] * scale, base[2] * scale, base[3] * scale)
    end

    state.lastScale = scale
    state.lastRoots = roots
    return true, roots
end

---Reset a model's asset roots to their captured base scales.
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
