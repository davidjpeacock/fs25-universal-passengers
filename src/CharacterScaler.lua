--[[
    FS25 Universal Passengers
    CharacterScaler: applies uniform characterScale to the character using a
    selectable target recipe/method (default recipe 1 = ALL).

    Evidence summary (plan sections 10.11-10.15):
      - mesh/style container scale is bypassed for skinned geometry
        (v0.2.5.0 moved only the rigid hat)
      - skeleton-only scale moves only rigid bone-attached parts such as
        hat/hair; skinned body/clothing stays frozen (v0.2.6.0)
      - components scale isolates the player i3d component roots
        (v0.2.7.0; the set that moved skinned geometry in v0.2.4.0)
      - no single method scales the whole character acceptably, so the
        "combined" method applies several methods' targets simultaneously at
        one consistent scale value.

    Recipes (Ctrl+F6 next / Ctrl+F4 previous, wrapping both ways):
      1 ALL        -> combined:skeleton+components+root+anchor (default)
      2 SKEL+COMP  -> combined:skeleton+components
      3 SKELETON   -> skeleton
      4 COMPONENTS -> components
      5 ROOT       -> root
      6 ANCHOR     -> anchor
      7 LINK       -> link

    Methods:
      "combined"   -> deduplicated union of the selected combined members'
                      resolved target nodes
      "skeleton"   -> playerModel.skeleton
      "components" -> every live playerModel.components[i].node
      "root"       -> playerModel.rootNode
      "anchor"     -> context.anchorNode (rig character anchor)
      "link"       -> parent of playerModel.skeleton (characterLinkNode), with
                      local translation scaled so geometry pivots around the
                      model/rig origin instead of characterLinkNode's offset
                      (experimental standalone diagnostic)

    Every recipe/membership change atomically re-composes: all previously
    applied targets are reset to base scale before the stored scale is applied
    to the new full set. Custom combined sets remain console-only via
    upScaleCombine. Recipe/membership choices are dev-only diagnostics and are
    never persisted (config characterScaleMethod reproduces them on cold load).
]]

UP = UP or {}
UP.CharacterScaler = UP.CharacterScaler or {}

local CharacterScaler = UP.CharacterScaler

CharacterScaler.METHODS = {"combined", "skeleton", "components", "root", "anchor", "link"}
CharacterScaler.MEMBER_ORDER = {"skeleton", "components", "root", "anchor"}
CharacterScaler.RECIPES = {
    {name = "ALL", spec = "combined:skeleton+components+root+anchor"},
    {name = "SKEL+COMP", spec = "combined:skeleton+components"},
    {name = "SKELETON", spec = "skeleton"},
    {name = "COMPONENTS", spec = "components"},
    {name = "ROOT", spec = "root"},
    {name = "ANCHOR", spec = "anchor"},
    {name = "LINK", spec = "link"}
}
CharacterScaler.recipeIndex = 1
CharacterScaler.method = "combined"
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

local function getCharacterLinkNode(playerModel)
    local skeleton = playerModel ~= nil and playerModel.skeleton or nil
    if not isLiveNode(skeleton) then
        return nil
    end
    if type(getParent) ~= "function" then
        return nil
    end
    local ok, parent = pcall(getParent, skeleton)
    if not ok or not isLiveNode(parent) then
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

local function isAncestorOf(ancestor, node)
    if ancestor == nil or node == nil or ancestor == node then
        return false
    end
    if type(getParent) ~= "function" then
        return false
    end
    local current = node
    local guard = 0
    while current ~= nil and guard < 1000 do
        local ok, parent = pcall(getParent, current)
        if not ok then
            return false
        end
        if parent == ancestor then
            return true
        end
        if parent == nil or parent == 0 or parent == current then
            return false
        end
        current = parent
        guard = guard + 1
    end
    return false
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
    for i = 1, #nodes - 1 do
        for j = i + 1, #nodes do
            local a, b = nodes[i], nodes[j]
            if isAncestorOf(a, b) then
                UP.log(string.format(
                    "TUNE combined ancestry warning: '%s' is an ancestor of '%s' (possible double-scale — judge visually)",
                    getNodeName(a), getNodeName(b)))
            elseif isAncestorOf(b, a) then
                UP.log(string.format(
                    "TUNE combined ancestry warning: '%s' is an ancestor of '%s' (possible double-scale — judge visually)",
                    getNodeName(b), getNodeName(a)))
            end
        end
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

---Return the next combined member that Ctrl+F4 will toggle.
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

    -- Point the next-toggle cursor at the first member not currently active
    -- (wraps to the first member when all are active).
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

---Toggle the next combined member (fixed order) then advance the cursor.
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
    method = method:lower()

    local validMethod = false
    for _, candidate in ipairs(CharacterScaler.METHODS or {}) do
        if candidate == method then
            validMethod = true
            break
        end
    end
    if not validMethod then
        return nil, "unknown method '" .. tostring(spec) .. "'"
    end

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
    local method = CharacterScaler.method or "combined"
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

    local method = CharacterScaler.method or "combined"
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
    for node, baseTranslation in pairs(state.baseTranslations or {}) do
        if entityExists(node) then
            setTranslation(node, baseTranslation[1], baseTranslation[2], baseTranslation[3])
        end
    end
    state.lastScale = 1.0
    state.lastNodes = {}
    state.lastNode = nil
end
