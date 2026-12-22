--[[
    FS25 Universal Passengers
    CharacterScaler: applies characterScale to the character using a selectable
    exactly-once recipe/method (default recipe GEO+ROOT).

    Engine model (plan section 10.16.1, consistent with all six earlier rounds):
      - skinned vertices are computed in skeleton-relative space and drawn
        through the skinned mesh's component transform, so the mesh component
        root's scale reaches the skin (exactly once);
      - rigid bone-attached parts (hat/hair/glasses) are drawn through their
        bone-chain world transforms, so they follow scale applied to a single
        node of their parent chain;
      - scaling several nested hierarchy levels at once multiplies factors
        (s^2/s^3), which can never be uniform -- hence the exactly-once rule.
        This supersedes the earlier "combined consistent-scale" design.

    Recipes (Ctrl+F6 next, wrapping; exactly-once candidates only):
      1 GEO        -> geo        (mesh component root only)
      2 GEO+ROOT   -> geoRoot    (default; mesh component root + model root)
      3 GEO+SKEL   -> geoSkel    (mesh component root + skeleton node)
      4 GEO+ANCHOR -> geoAnchor  (mesh component root + rig character anchor)

    Methods:
      "geo"        -> mesh component root
      "geoRoot"    -> mesh component root + playerModel.rootNode
      "geoSkel"    -> mesh component root + playerModel.skeleton
      "geoAnchor"  -> mesh component root + context.anchorNode
      "perBone"    -> per-bone proportional local-translation scaling of the
                      skeleton component subtree (translation only; probe V5)
      "combined"   -> deduplicated union of selected combined members
                      (deprecated; kept parseable/config-compatible, unreachable
                      from hotkeys)
      "skeleton"   -> playerModel.skeleton
      "components" -> every live playerModel.components[i].node
      "root"       -> playerModel.rootNode
      "anchor"     -> context.anchorNode (rig character anchor)
      "link"       -> parent of playerModel.skeleton (characterLinkNode), with
                      local translation scaled so geometry pivots around the
                      model/rig origin instead of characterLinkNode's offset
                      (experimental standalone diagnostic)

    Every recipe/membership change atomically re-composes: all previously
    applied targets are reset to base scale/translation before the stored scale
    is applied to the new full set. Diagnostics and recipe/method choices are
    dev-only and never persisted (config characterScaleMethod reproduces them
    on cold load).
]]

UP = UP or {}
UP.CharacterScaler = UP.CharacterScaler or {}

local CharacterScaler = UP.CharacterScaler

CharacterScaler.METHODS = {"combined", "skeleton", "components", "root", "anchor", "link", "geo", "geoRoot", "geoSkel", "geoAnchor", "perBone"}
CharacterScaler.MEMBER_ORDER = {"skeleton", "components", "root", "anchor"}
CharacterScaler.RECIPES = {
    {name = "GEO", spec = "geo"},
    {name = "GEO+ROOT", spec = "geoRoot"},
    {name = "GEO+SKEL", spec = "geoSkel"},
    {name = "GEO+ANCHOR", spec = "geoAnchor"}
}
CharacterScaler.recipeIndex = 2
CharacterScaler.method = "geoRoot"
CharacterScaler.combinedMembers = {skeleton = true, components = true, root = true, anchor = true}
CharacterScaler.combinedMemberCursor = 1
CharacterScaler.modelStates = setmetatable({}, {__mode = "k"})
CharacterScaler.lastResolveOk = true
CharacterScaler.lastAncestryWarnKey = nil

local function isLiveNode(node)
    return node ~= nil and node ~= 0 and entityExists(node)
end

local function getNodeName(node)
    if node == nil or node == 0 then
        return "?"
    end
    if getName ~= nil then
        local ok, name = pcall(getName, node)
        if ok and name ~= nil then
            return tostring(name)
        end
    end
    return "?"
end
CharacterScaler.getNodeName = getNodeName

local function getParentSafe(node)
    if node == nil or node == 0 or type(getParent) ~= "function" then
        return nil
    end
    local ok, parent = pcall(getParent, node)
    if not ok then
        return nil
    end
    return parent
end

---Collect all live nodes from playerModel.components (array or dictionary).
-- @param table playerModel
-- @return table nodes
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
CharacterScaler.collectComponentNodes = collectComponentNodes

---Find the component root ancestor of a node (node itself included).
-- Walks getParent from node and returns the first node present in the live
-- playerModel.components node set (node-identity compare); nil-guarded.
-- @param entityId node
-- @param table playerModel
-- @return entityId|nil componentRoot
function CharacterScaler.findComponentRootOf(node, playerModel)
    if not isLiveNode(node) or playerModel == nil then
        return nil
    end
    local componentNodes = collectComponentNodes(playerModel)
    if #componentNodes == 0 then
        return nil
    end
    local componentSet = {}
    for _, componentNode in ipairs(componentNodes) do
        componentSet[componentNode] = true
    end

    local current = node
    local guard = 0
    while isLiveNode(current) and guard < 1000 do
        if componentSet[current] then
            return current
        end
        local parent = getParentSafe(current)
        if not isLiveNode(parent) or parent == current then
            return nil
        end
        current = parent
        guard = guard + 1
    end
    return nil
end

---Collect a node's subtree (breadth-first) up to a node cap.
-- @param entityId rootNode
-- @param integer cap
-- @param boolean includeRoot
-- @return table nodes
local function collectSubtreeNodes(rootNode, cap, includeRoot)
    local nodes = {}
    if not isLiveNode(rootNode) then
        return nodes
    end
    cap = cap or 1000
    local queue = {}
    if includeRoot then
        nodes[1] = rootNode
        queue[1] = rootNode
    else
        if getNumOfChildren ~= nil and getChildAt ~= nil then
            local childCount = getNumOfChildren(rootNode) or 0
            for i = 0, childCount - 1 do
                local child = getChildAt(rootNode, i)
                if isLiveNode(child) then
                    table.insert(queue, child)
                    table.insert(nodes, child)
                    if #nodes >= cap then
                        return nodes
                    end
                end
            end
        end
    end

    local head = 1
    while head <= #queue and #nodes < cap do
        local current = queue[head]
        head = head + 1
        if getNumOfChildren ~= nil and getChildAt ~= nil then
            local childCount = getNumOfChildren(current) or 0
            for i = 0, childCount - 1 do
                local child = getChildAt(current, i)
                if isLiveNode(child) then
                    table.insert(queue, child)
                    table.insert(nodes, child)
                    if #nodes >= cap then
                        return nodes
                    end
                end
            end
        end
    end
    return nodes
end
CharacterScaler.collectSubtreeNodes = collectSubtreeNodes

local function deduplicateNodes(candidates)
    local result = {}
    local seen = {}
    for _, node in ipairs(candidates or {}) do
        if isLiveNode(node) and not seen[node] then
            seen[node] = true
            table.insert(result, node)
        end
    end
    return result
end

local function getCharacterLinkNode(playerModel)
    local skeleton = playerModel ~= nil and playerModel.skeleton or nil
    if not isLiveNode(skeleton) then
        return nil
    end
    local parent = getParentSafe(skeleton)
    if not isLiveNode(parent) then
        return nil
    end
    -- Only the runtime characterLinkNode counts; if the skeleton is linked
    -- directly under rootNode (animated/real-player path), "root" is the
    -- closer diagnostic.
    if parent == playerModel.rootNode then
        return nil
    end
    return parent
end

local function resolveGeoTargets(method, playerModel, context)
    local meshComponentRoot = CharacterScaler.findComponentRootOf(playerModel.mesh, playerModel)
    if not isLiveNode(meshComponentRoot) then
        if UP.warn ~= nil then
            UP.warn(string.format("characterScale: mesh component root not found for method '%s'",
                tostring(method)))
        end
        return {}
    end
    if method == "geo" then
        return {meshComponentRoot}
    elseif method == "geoRoot" then
        if not isLiveNode(playerModel.rootNode) then
            if UP.warn ~= nil then
                UP.warn("characterScale: model rootNode missing for method 'geoRoot'")
            end
            return {}
        end
        return deduplicateNodes({meshComponentRoot, playerModel.rootNode})
    elseif method == "geoSkel" then
        if not isLiveNode(playerModel.skeleton) then
            if UP.warn ~= nil then
                UP.warn("characterScale: skeleton node missing for method 'geoSkel'")
            end
            return {}
        end
        return deduplicateNodes({meshComponentRoot, playerModel.skeleton})
    elseif method == "geoAnchor" then
        local anchorNode = context ~= nil and context.anchorNode or nil
        if not isLiveNode(anchorNode) then
            if UP.warn ~= nil then
                UP.warn("characterScale: rig anchor node missing for method 'geoAnchor'")
            end
            return {}
        end
        return deduplicateNodes({meshComponentRoot, anchorNode})
    end
    return {}
end

local function resolveTargetForMethod(method, playerModel, context, members)
    if playerModel == nil then
        return {}
    end
    if method == "link" then
        return {getCharacterLinkNode(playerModel)}
    elseif method == "skeleton" then
        return {playerModel.skeleton}
    elseif method == "components" then
        return collectComponentNodes(playerModel)
    elseif method == "root" then
        return {playerModel.rootNode}
    elseif method == "anchor" then
        local anchorNode = context ~= nil and context.anchorNode or nil
        return {anchorNode}
    elseif method == "geo" or method == "geoRoot" or method == "geoSkel" or method == "geoAnchor" then
        return resolveGeoTargets(method, playerModel, context)
    elseif method == "perBone" then
        local skeletonComponentRoot = CharacterScaler.findComponentRootOf(playerModel.skeleton, playerModel)
        if not isLiveNode(skeletonComponentRoot) then
            if UP.warn ~= nil then
                UP.warn("characterScale: skeleton component root not found for method 'perBone'")
            end
            return {}
        end
        return collectSubtreeNodes(skeletonComponentRoot, 1000, true)
    elseif method == "combined" then
        local memberSet = members or CharacterScaler.combinedMembers or {}
        local union = {}
        local seen = {}
        for _, member in ipairs(CharacterScaler.MEMBER_ORDER or {}) do
            if memberSet[member] then
                local memberNodes = resolveTargetForMethod(member, playerModel, context, nil)
                local liveCount = 0
                for _, node in ipairs(memberNodes or {}) do
                    if isLiveNode(node) then
                        liveCount = liveCount + 1
                        if not seen[node] then
                            seen[node] = true
                            table.insert(union, node)
                        end
                    end
                end
                if liveCount == 0 and UP.warn ~= nil then
                    UP.warn(string.format("characterScale: target node missing for method '%s'",
                        tostring(member)))
                end
            end
        end
        return union
    end
    return {}
end

---Check whether ancestor is a strict ancestor of node in the scene graph.
-- @param entityId ancestor
-- @param entityId node
-- @return boolean
function CharacterScaler.isAncestorOf(ancestor, node)
    if not isLiveNode(ancestor) or not isLiveNode(node) or ancestor == node then
        return false
    end
    local current = node
    local guard = 0
    while isLiveNode(current) and guard < 1000 do
        local parent = getParentSafe(current)
        if not isLiveNode(parent) then
            return false
        end
        if parent == ancestor then
            return true
        end
        if parent == current then
            return false
        end
        current = parent
        guard = guard + 1
    end
    return false
end

---Return ancestor/descendant pair descriptions for a node list.
-- @param table nodes
-- @return table pairs e.g. {"'playerF' is an ancestor of 'GEO'"}
function CharacterScaler.getAncestryPairs(nodes)
    local pairs = {}
    if nodes == nil or #nodes < 2 then
        return pairs
    end
    for i = 1, #nodes - 1 do
        for j = i + 1, #nodes do
            local a, b = nodes[i], nodes[j]
            if CharacterScaler.isAncestorOf(a, b) then
                table.insert(pairs, string.format("'%s' is an ancestor of '%s'",
                    getNodeName(a), getNodeName(b)))
            elseif CharacterScaler.isAncestorOf(b, a) then
                table.insert(pairs, string.format("'%s' is an ancestor of '%s'",
                    getNodeName(b), getNodeName(a)))
            end
        end
    end
    return pairs
end

local function logCombinedAncestry(nodes)
    if UP.log == nil or nodes == nil or #nodes < 2 then
        return
    end
    local sortedNames = {}
    for _, node in ipairs(nodes) do
        sortedNames[#sortedNames + 1] = getNodeName(node)
    end
    table.sort(sortedNames)
    local warnKey = tostring(CharacterScaler.method or "?") .. "|" .. table.concat(sortedNames, "|")
    if CharacterScaler.lastAncestryWarnKey == warnKey then
        return
    end
    CharacterScaler.lastAncestryWarnKey = warnKey
    for _, pairText in ipairs(CharacterScaler.getAncestryPairs(nodes)) do
        UP.log(string.format(
            "TUNE combined ancestry warning: %s (possible double-scale — judge visually)",
            pairText))
    end
end

---Return the ordered list of active combined member names.
-- @return table names
function CharacterScaler.getCombinedMemberNames()
    local names = {}
    for _, member in ipairs(CharacterScaler.MEMBER_ORDER or {}) do
        if CharacterScaler.combinedMembers[member] then
            table.insert(names, member)
        end
    end
    return names
end

---Format the active combined member set (e.g. "skeleton+components").
-- @return string
function CharacterScaler.formatCombinedSet()
    local names = CharacterScaler.getCombinedMemberNames()
    if #names == 0 then
        return "none"
    end
    return table.concat(names, "+")
end

---Return the next combined member that Ctrl+F4 used to toggle (legacy).
-- @return string member
function CharacterScaler.getNextCombinedMember()
    local order = CharacterScaler.MEMBER_ORDER or {}
    local cursor = CharacterScaler.combinedMemberCursor or 1
    if cursor < 1 or cursor > #order then
        cursor = 1
    end
    return order[cursor] or "?"
end

---Replace the combined member set with an exact list of member names.
-- Deprecated: kept for config/console compatibility (upScaleCombine).
-- @param table list Array of member names (e.g. {"skeleton", "root"})
-- @return boolean ok, string|nil error
function CharacterScaler.setCombinedMembers(list)
    if type(list) ~= "table" then
        return false, "combined member list must be a table"
    end
    if #list == 0 then
        return false, "combined member list must not be empty"
    end
    local valid = {}
    local order = CharacterScaler.MEMBER_ORDER or {}
    for _, member in ipairs(order) do
        valid[member] = true
    end
    for _, name in ipairs(list) do
        if not valid[name] then
            return false, string.format("unknown combined member '%s' (valid: %s)",
                tostring(name), table.concat(order, ", "))
        end
    end

    local newSet = {}
    for _, name in ipairs(list) do
        newSet[name] = true
    end
    for _, member in ipairs(order) do
        CharacterScaler.combinedMembers[member] = newSet[member] == true
    end

    local cursor = 1
    for i, member in ipairs(order) do
        if not CharacterScaler.combinedMembers[member] then
            cursor = i
            break
        end
    end
    CharacterScaler.combinedMemberCursor = cursor
    if CharacterScaler.method == "combined" and type(CharacterScaler.syncRecipeIndex) == "function" then
        CharacterScaler.syncRecipeIndex()
    end
    return true
end

---Legacy toggle-then-advance combined member helper (unreachable from hotkeys).
-- @return string toggledMember, table newMemberNames
function CharacterScaler.cycleCombinedMember()
    local order = CharacterScaler.MEMBER_ORDER or {}
    if #order == 0 then
        return "?", {}
    end
    local cursor = CharacterScaler.combinedMemberCursor or 1
    if cursor < 1 or cursor > #order then
        cursor = 1
    end
    local member = order[cursor]
    CharacterScaler.combinedMembers[member] = not CharacterScaler.combinedMembers[member]
    CharacterScaler.combinedMemberCursor = (cursor % #order) + 1
    return member, CharacterScaler.getCombinedMemberNames()
end

---Parse a characterScaleMethod spec ("combined:skeleton+components" or a
-- single method name).
-- @param string spec
-- @return table|nil parsed {method=..., members=...|nil}, string|nil error
function CharacterScaler.parseMethodSpec(spec)
    if spec == nil then
        return nil, "missing method spec"
    end
    local text = tostring(spec):gsub("%s+", "")
    if text == "" then
        return nil, "empty method spec"
    end

    local method, rest = text:match("^([^:]+):(.+)$")
    if method == nil then
        method = text
        rest = nil
    end
    local wantedMethod = method:lower()
    local canonicalMethod = nil
    for _, candidate in ipairs(CharacterScaler.METHODS or {}) do
        if tostring(candidate):lower() == wantedMethod then
            canonicalMethod = candidate
            break
        end
    end
    if canonicalMethod == nil then
        return nil, "unknown method '" .. tostring(spec) .. "'"
    end
    method = canonicalMethod

    if method == "combined" then
        local members = nil
        if rest ~= nil then
            members = {}
            for token in rest:gmatch("[^+]+") do
                local name = token:lower()
                local validMember = false
                for _, member in ipairs(CharacterScaler.MEMBER_ORDER or {}) do
                    if member == name then
                        validMember = true
                        break
                    end
                end
                if not validMember then
                    return nil, "unknown combined member '" .. tostring(name) .. "'"
                end
                members[name] = true
            end
        end
        return {method = method, members = members}
    end

    if rest ~= nil then
        return nil, "method '" .. method .. "' does not accept members"
    end
    return {method = method}
end

local function orderedMemberList(memberSet)
    local list = {}
    for _, member in ipairs(CharacterScaler.MEMBER_ORDER or {}) do
        if memberSet ~= nil and memberSet[member] then
            table.insert(list, member)
        end
    end
    return list
end

---Check whether the active combined membership matches a parsed member set.
-- @param table memberSet
-- @return boolean
function CharacterScaler.membersMatch(memberSet)
    if type(memberSet) ~= "table" then
        return false
    end
    for _, member in ipairs(CharacterScaler.MEMBER_ORDER or {}) do
        if (CharacterScaler.combinedMembers[member] == true) ~= (memberSet[member] == true) then
            return false
        end
    end
    return true
end

---Find a recipe by 1-based index or case-insensitive name.
-- @param number|string indexOrName
-- @return integer|nil index, table|nil recipe
function CharacterScaler.findRecipe(indexOrName)
    local recipes = CharacterScaler.RECIPES or {}
    if type(indexOrName) == "number" then
        local index = math.floor(indexOrName)
        if index >= 1 and index <= #recipes then
            return index, recipes[index]
        end
        return nil, nil
    end
    if type(indexOrName) == "string" then
        local wanted = indexOrName:gsub("^%s+", ""):gsub("%s+$", ""):upper()
        for i, recipe in ipairs(recipes) do
            if recipe.name:upper() == wanted then
                return i, recipe
            end
        end
    end
    return nil, nil
end

---Apply a named/indexed recipe: set method (and combined membership).
-- @param number|string indexOrName
-- @return string|nil name, string|nil spec, string|nil error
function CharacterScaler.applyRecipe(indexOrName)
    local index, recipe = CharacterScaler.findRecipe(indexOrName)
    if recipe == nil then
        return nil, nil, "unknown recipe '" .. tostring(indexOrName) .. "'"
    end
    local parsed, err = CharacterScaler.parseMethodSpec(recipe.spec)
    if parsed == nil then
        return nil, nil, err
    end
    if parsed.method == "combined" then
        local ok, setErr = CharacterScaler.setCombinedMembers(orderedMemberList(parsed.members or {}))
        if not ok then
            return nil, nil, setErr
        end
    end
    CharacterScaler.method = parsed.method
    CharacterScaler.recipeIndex = index
    return recipe.name, recipe.spec
end

---Point recipeIndex at the recipe matching the current method/membership,
-- if any (leaves it unchanged for custom console-only sets).
-- @return integer|nil index
function CharacterScaler.syncRecipeIndex()
    local method = CharacterScaler.method
    for i, recipe in ipairs(CharacterScaler.RECIPES or {}) do
        local parsed = CharacterScaler.parseMethodSpec(recipe.spec)
        if parsed ~= nil and parsed.method == method then
            if method ~= "combined" then
                CharacterScaler.recipeIndex = i
                return i
            elseif parsed.members ~= nil and CharacterScaler.membersMatch(parsed.members) then
                CharacterScaler.recipeIndex = i
                return i
            end
        end
    end
    return nil
end

---Cycle to the next/previous recipe (wraps both ways) and apply it.
-- @param integer|nil direction 1 = next (default), -1 = previous
-- @return integer|nil index, string|nil name, string|nil spec, string|nil error
function CharacterScaler.cycleRecipe(direction)
    local recipes = CharacterScaler.RECIPES or {}
    local count = #recipes
    if count == 0 then
        return nil, nil, nil, "no recipes defined"
    end
    local step = tonumber(direction) or 1
    if step < 0 then
        step = -1
    else
        step = 1
    end
    local index = CharacterScaler.recipeIndex or 1
    if index < 1 or index > count then
        index = 1
    end
    index = ((index - 1 + step) % count) + 1
    local name, spec, err = CharacterScaler.applyRecipe(index)
    if name == nil then
        return nil, nil, nil, err
    end
    return index, name, spec
end

---Resolve the scale target node list for the active method.
-- @param table playerModel
-- @param table|nil context {anchorNode = rig character anchor}
-- @return table nodes (may be empty), string method
function CharacterScaler.resolveTarget(playerModel, context)
    local method = CharacterScaler.method or "geoRoot"
    if playerModel == nil then
        return {}, method
    end
    return resolveTargetForMethod(method, playerModel, context, nil), method
end

---Apply a uniform scale to the character scale target node(s).
-- @param table playerModel
-- @param number scale
-- @param table|nil context {anchorNode = rig character anchor}
-- @param table|string|nil methodSpec Optional parsed spec or string
-- @return boolean applied, table|nil nodes
function CharacterScaler.applyScale(playerModel, scale, context, methodSpec)
    if playerModel == nil or scale == nil then
        return false, nil
    end

    local method = CharacterScaler.method or "geoRoot"
    local members = nil
    if type(methodSpec) == "table" then
        method = methodSpec.method or method
        members = methodSpec.members
    elseif type(methodSpec) == "string" then
        local parsed, err = CharacterScaler.parseMethodSpec(methodSpec)
        if parsed == nil then
            CharacterScaler.lastResolveOk = false
            if UP.warn ~= nil then
                UP.warn("characterScale: invalid method spec '" .. tostring(methodSpec) .. "': " .. tostring(err))
            end
            return false, nil
        end
        method = parsed.method
        members = parsed.members
    end

    local candidateNodes = resolveTargetForMethod(method, playerModel, context, members)
    local nodes = {}
    for _, node in ipairs(candidateNodes or {}) do
        if isLiveNode(node) then
            table.insert(nodes, node)
        end
    end
    if #nodes == 0 then
        CharacterScaler.lastResolveOk = false
        if UP.warn ~= nil then
            UP.warn(string.format("characterScale: target node missing for method '%s'", tostring(method)))
        end
        return false, nil
    end
    CharacterScaler.lastResolveOk = true

    if method == "combined" then
        logCombinedAncestry(nodes)
    end

    local state = CharacterScaler.modelStates[playerModel]
    if state == nil then
        state = {baseScales = {}, baseTranslations = {}}
        CharacterScaler.modelStates[playerModel] = state
    end
    if state.baseTranslations == nil then
        state.baseTranslations = {}
    end

    if method == "perBone" then
        -- Per-bone proportional scaling: scale each node's local translation
        -- only; never touch local scales (bones remain unit-scaled).
        for _, node in ipairs(nodes) do
            local baseTranslation = state.baseTranslations[node]
            if baseTranslation == nil then
                local tx, ty, tz = getTranslation(node)
                baseTranslation = {tx or 0, ty or 0, tz or 0}
                state.baseTranslations[node] = baseTranslation
            end
            setTranslation(node,
                baseTranslation[1] * scale,
                baseTranslation[2] * scale,
                baseTranslation[3] * scale)
        end
    else
        for _, node in ipairs(nodes) do
            local base = state.baseScales[node]
            if base == nil then
                local sx, sy, sz = getScale(node)
                base = {sx or 1, sy or 1, sz or 1}
                state.baseScales[node] = base
            end
            setScale(node, base[1] * scale, base[2] * scale, base[3] * scale)
            if method == "link" then
                local baseTranslation = state.baseTranslations[node]
                if baseTranslation == nil then
                    local tx, ty, tz = getTranslation(node)
                    baseTranslation = {tx or 0, ty or 0, tz or 0}
                    state.baseTranslations[node] = baseTranslation
                end
                -- Scale the skeleton subtree around the model/parent origin
                -- rather than around characterLinkNode's own offset.
                setTranslation(node,
                    baseTranslation[1] * scale,
                    baseTranslation[2] * scale,
                    baseTranslation[3] * scale)
            end
        end
    end

    state.lastScale = scale
    state.lastNodes = nodes
    state.lastNode = #nodes == 1 and nodes[1] or nil
    return true, nodes
end

local function worldPosSafe(node)
    if not isLiveNode(node) or type(getWorldTranslation) ~= "function" then
        return nil
    end
    local ok, x, y, z = pcall(getWorldTranslation, node)
    if ok and x ~= nil and y ~= nil and z ~= nil then
        return {x, y, z}
    end
    return nil
end

---Return current world positions of the two chain origins for pivot math.
-- @param table playerModel
-- @return table|nil {skeletonRoot, meshComponentRoot, skeletonPos, meshPos}
function CharacterScaler.getOriginPositions(playerModel)
    if playerModel == nil then
        return nil
    end
    local function worldPos(node)
        return worldPosSafe(node)
    end

    local meshRoot = CharacterScaler.findComponentRootOf(playerModel.mesh, playerModel)
    if not isLiveNode(meshRoot) then
        meshRoot = playerModel.mesh
    end
    local skeletonRoot = playerModel.skeleton
    return {
        skeletonRoot = skeletonRoot,
        meshComponentRoot = meshRoot,
        skeletonPos = worldPos(skeletonRoot),
        meshPos = worldPos(meshRoot)
    }
end

---Compute world deltas of the chain origins relative to a captured baseline.
-- @param table playerModel
-- @param table baseline {skeletonPos, meshPos}
-- @return table skeletonDelta, table meshDelta
function CharacterScaler.getOriginDeltas(playerModel, baseline)
    local zero = {0, 0, 0}
    if playerModel == nil or baseline == nil then
        return {0, 0, 0}, {0, 0, 0}
    end
    local current = CharacterScaler.getOriginPositions(playerModel)
    local function delta(currentPos, basePos)
        if currentPos == nil or basePos == nil then
            return {0, 0, 0}
        end
        return {
            currentPos[1] - basePos[1],
            currentPos[2] - basePos[2],
            currentPos[3] - basePos[3]
        }
    end
    return delta(current.skeletonPos, baseline.skeletonPos),
        delta(current.meshPos, baseline.meshPos)
end

---Pin a node's world position by adjusting its local translation (base captured
-- once for resetScale; reversible).
local function pinNodeWorld(state, node, targetPos)
    if state == nil or not isLiveNode(node) or targetPos == nil then
        return false
    end
    if state.baseTranslations[node] == nil then
        local tx, ty, tz = getTranslation(node)
        state.baseTranslations[node] = {tx or 0, ty or 0, tz or 0}
    end
    local parent = getParentSafe(node)
    if isLiveNode(parent) and type(worldToLocal) == "function" then
        local ok, lx, ly, lz = pcall(worldToLocal, parent, targetPos[1], targetPos[2], targetPos[3])
        if ok and lx ~= nil and ly ~= nil and lz ~= nil then
            setTranslation(node, lx, ly, lz)
            return true
        end
    end
    setTranslation(node, targetPos[1], targetPos[2], targetPos[3])
    return true
end

local function vectorMagnitude(v)
    if v == nil then
        return 0
    end
    return math.sqrt((v[1] or 0) ^ 2 + (v[2] or 0) ^ 2 + (v[3] or 0) ^ 2)
end

local function ancestorDistance(ancestor, node)
    if not isLiveNode(ancestor) or not isLiveNode(node) then
        return nil
    end
    if ancestor == node then
        return 0
    end
    local current = node
    local distance = 0
    local guard = 0
    while isLiveNode(current) and guard < 1000 do
        local parent = getParentSafe(current)
        if not isLiveNode(parent) then
            return nil
        end
        distance = distance + 1
        if parent == ancestor then
            return distance
        end
        if parent == current then
            return nil
        end
        current = parent
        guard = guard + 1
    end
    return nil
end

---Pin skeleton and mesh chain origins to their baseline world positions by
-- adjusting the scaled bone-chain node and the scaled mesh component root.
-- @param table playerModel
-- @param table baseline {skeletonPos, meshPos}
-- @return table|nil info {skelBefore, geoBefore, skelAfter, geoAfter, adjusted}
function CharacterScaler.applyPivotCompensation(playerModel, baseline)
    if playerModel == nil or baseline == nil then
        return nil
    end
    local state = CharacterScaler.modelStates[playerModel]
    if state == nil then
        return nil
    end
    local scaledNodes = state.lastNodes or {}
    local skeletonRoot = playerModel.skeleton
    local meshRoot = CharacterScaler.findComponentRootOf(playerModel.mesh, playerModel)
    if not isLiveNode(meshRoot) then
        meshRoot = playerModel.mesh
    end

    local skelBefore, geoBefore = CharacterScaler.getOriginDeltas(playerModel, baseline)
    local info = {
        skelBefore = skelBefore,
        geoBefore = geoBefore,
        adjusted = {}
    }

    -- Choose the scaled bone-chain node closest to the skeleton root (it is
    -- the node whose scale displaced the skeleton chain origin).
    local bestNode, bestDistance = nil, math.huge
    if isLiveNode(skeletonRoot) then
        for _, node in ipairs(scaledNodes) do
            local distance = ancestorDistance(node, skeletonRoot)
            if distance ~= nil and distance < bestDistance then
                bestDistance = distance
                bestNode = node
            end
        end
    end

    if bestNode ~= nil and baseline.skeletonPos ~= nil
        and vectorMagnitude(skelBefore) > 0.000001 then
        -- Shift the scaled bone-chain node by -skelDelta so the skeleton root
        -- origin returns to its baseline world position.
        local nodePos = worldPosSafe(bestNode)
        if nodePos ~= nil then
            local targetPos = {
                nodePos[1] - skelBefore[1],
                nodePos[2] - skelBefore[2],
                nodePos[3] - skelBefore[3]
            }
            if pinNodeWorld(state, bestNode, targetPos) then
                table.insert(info.adjusted, getNodeName(bestNode))
            end
        end
    end

    -- Pinning the skeleton chain node may also move the mesh component root
    -- (shared ancestor); pin its final world position afterwards.
    if isLiveNode(meshRoot) and baseline.meshPos ~= nil then
        local _, geoRemaining = CharacterScaler.getOriginDeltas(playerModel, baseline)
        if vectorMagnitude(geoRemaining) > 0.000001 then
            if pinNodeWorld(state, meshRoot, baseline.meshPos) then
                table.insert(info.adjusted, getNodeName(meshRoot))
            end
        end
    end

    local skelAfter, geoAfter = CharacterScaler.getOriginDeltas(playerModel, baseline)
    info.skelAfter = skelAfter
    info.geoAfter = geoAfter
    return info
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

---Reset a model's scaled target node(s) to their captured base scales and
-- translations (restores all pivot/per-bone/local translation edits).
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
    for node, baseTranslation in pairs(state.baseTranslations or {}) do
        if entityExists(node) then
            setTranslation(node, baseTranslation[1], baseTranslation[2], baseTranslation[3])
        end
    end
    state.lastScale = 1.0
    state.lastNodes = {}
    state.lastNode = nil
end
