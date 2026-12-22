--[[
    FS25 Universal Passengers
    CharacterScaler: applies uniform characterScale to the rendered geometry
    nodes of the HumanModel: the body mesh plus the style part nodes (face,
    hair, headgear, glasses, facegear, beard, top, gloves, bottom, footwear,
    onepiece).

    Geometry-only rationale: scaling the skeleton root moves bone pivots while
    the skinned mesh scales around a different pivot, which opens seams between
    limb joints and double-scales bone-attached style nodes. Scaling only the
    rendered geometry around the same character origin keeps proportions
    uniform while bones, IK chains and idle animation stay valid.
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

---Collect rendered geometry nodes of a HumanModel.
-- Ordered, deduplicated list: playerModel.mesh followed by every existing
-- style field node. Skeleton/bone nodes and unrelated children are excluded.
-- @param table playerModel
-- @return table roots
function CharacterScaler.collectGeometryRoots(playerModel)
    if playerModel == nil then
        return {}
    end

    local roots = {}
    local seen = {}
    local function add(node)
        if node ~= nil and node ~= 0 and not seen[node] and entityExists(node) then
            seen[node] = true
            table.insert(roots, node)
        end
    end

    add(playerModel.mesh)
    for _, field in ipairs(CharacterScaler.STYLE_FIELDS) do
        add(playerModel[field])
    end

    return roots
end

---Apply a uniform scale to all rendered character geometry roots.
-- @param table playerModel
-- @param number scale
-- @return boolean applied, table roots
function CharacterScaler.applyScale(playerModel, scale)
    if playerModel == nil or scale == nil then
        return false, {}
    end

    local roots = CharacterScaler.collectGeometryRoots(playerModel)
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

---Reset a model's geometry roots to their captured base scales.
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
