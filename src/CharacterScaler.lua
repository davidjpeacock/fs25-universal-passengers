--[[
    FS25 Universal Passengers
    CharacterScaler: applies uniform characterScale to the character skeleton.

    Skeleton-only rationale (see plan section 10.12.1 evidence): skinned
    body/clothing vertices are driven by bone-skinning. Scaling container
    nodes (mesh/style nodes) is bypassed for skinned geometry (v0.2.5.0 moved
    only the rigid hat), while the skeleton node is the only lever that scales
    the whole skinned body (v0.2.4.0). Scaling rigid style nodes separately
    double-scales bone-attached parts such as the hat, and scaling the
    skeleton root moves bone pivots.

    The scaled target is selected by CharacterScaler.method:
      "skeleton" (default) -> playerModel.skeleton
      "root"               -> playerModel.rootNode
      "anchor"             -> context.anchorNode (rig character anchor)
    The method is a dev-only diagnostic (upScaleMethod console command);
    "skeleton" is the intended shipping behavior.
]]

UP = UP or {}
UP.CharacterScaler = UP.CharacterScaler or {}

local CharacterScaler = UP.CharacterScaler

CharacterScaler.method = "skeleton"
CharacterScaler.modelStates = setmetatable({}, {__mode = "k"})

---Resolve the scale target node for the active method.
-- @param table playerModel
-- @param table|nil context {anchorNode = rig character anchor}
-- @return integer|nil node, string method
function CharacterScaler.resolveTarget(playerModel, context)
    local method = CharacterScaler.method or "skeleton"
    if playerModel == nil then
        return nil, method
    end
    if method == "skeleton" then
        return playerModel.skeleton, method
    elseif method == "root" then
        return playerModel.rootNode, method
    elseif method == "anchor" then
        local anchorNode = context ~= nil and context.anchorNode or nil
        return anchorNode, method
    end
    return nil, method
end

---Apply a uniform scale to the character scale target node.
-- @param table playerModel
-- @param number scale
-- @param table|nil context {anchorNode = rig character anchor}
-- @return boolean applied, integer|nil node
function CharacterScaler.applyScale(playerModel, scale, context)
    if playerModel == nil or scale == nil then
        return false, nil
    end

    local node, method = CharacterScaler.resolveTarget(playerModel, context)
    if node == nil or node == 0 or not entityExists(node) then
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

    local base = state.baseScales[node]
    if base == nil then
        local sx, sy, sz = getScale(node)
        base = {sx or 1, sy or 1, sz or 1}
        state.baseScales[node] = base
    end
    setScale(node, base[1] * scale, base[2] * scale, base[3] * scale)

    state.lastScale = scale
    state.lastNode = node
    return true, node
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
