--[[
    FS25 Universal Passengers
    ProbeHud: lightweight mouse-clickable HUD for the interactive A/B probe.

    Displays the current trial, which image is on screen (A or B), and three
    large buttons: Pick A, Pick B, Same / unsure. The button matching the
    currently displayed side is highlighted and labeled "PICK THIS IMAGE"; the
    other candidate button is labeled "Pick ... instead". Buttons unlock only
    after the probe's one full A/B cycle and click through to
    ScaleProbe.submitResponse(). Keyboard bindings remain as fallbacks.

    The HUD hooks FSBaseMission.draw and FSBaseMission.mouseEvent, shows the
    mouse cursor while active (restoring the previous state on close), consumes
    clicks inside the panel, and is a no-op on dedicated servers. All state is
    local/session-only and never persisted or synced.
]]

UP = UP or {}
UP.ProbeHud = UP.ProbeHud or {}

local ProbeHud = UP.ProbeHud

ProbeHud.active = false
ProbeHud.hoverButton = nil
ProbeHud.pressedButton = nil
ProbeHud.mouseX = nil
ProbeHud.mouseY = nil
ProbeHud.currentTrialKey = nil
ProbeHud.clickedTrialKey = nil
ProbeHud.lastChoice = nil
ProbeHud.cursorCaptured = false
ProbeHud.lastShowMouseCursor = nil
ProbeHud.drawHooked = false
ProbeHud.mouseHooked = false
ProbeHud.warned = false

local ALIGN_LEFT = (RenderText ~= nil and RenderText.ALIGN_LEFT) or 0
local ALIGN_CENTER = (RenderText ~= nil and RenderText.ALIGN_CENTER) or 1
local ALIGN_RIGHT = (RenderText ~= nil and RenderText.ALIGN_RIGHT) or 2
local VERTICAL_ALIGN_BASELINE = (RenderText ~= nil and RenderText.VERTICAL_ALIGN_BASELINE) or 0
local VERTICAL_ALIGN_MIDDLE = (RenderText ~= nil and RenderText.VERTICAL_ALIGN_MIDDLE) or 1

local COLOR = {
    panelBg = {0.025, 0.030, 0.040, 0.90},
    panelBorderIdle = {0.35, 0.38, 0.45, 0.95},
    panelBorderA = {0.20, 0.65, 1.00, 0.98},
    panelBorderB = {1.00, 0.62, 0.15, 0.98},
    accentA = {0.35, 0.80, 1.00, 1.00},
    accentB = {1.00, 0.72, 0.25, 1.00},
    text = {1.00, 1.00, 1.00, 1.00},
    textDim = {0.68, 0.71, 0.76, 1.00},
    textDisabled = {0.45, 0.47, 0.52, 1.00},
    buttonDisabled = {0.10, 0.11, 0.13, 0.88},
    buttonNeutral = {0.16, 0.18, 0.22, 0.94},
    buttonNeutralHover = {0.23, 0.26, 0.32, 0.98},
    buttonNeutralPressed = {0.10, 0.12, 0.16, 0.98},
    buttonCurrent = {0.10, 0.42, 0.18, 0.98},
    buttonCurrentHover = {0.14, 0.55, 0.24, 1.00},
    buttonCurrentPressed = {0.07, 0.30, 0.13, 1.00},
    buttonSame = {0.22, 0.19, 0.30, 0.94},
    buttonSameHover = {0.30, 0.26, 0.40, 0.98},
    buttonSamePressed = {0.15, 0.13, 0.22, 0.98},
    currentBorder = {0.45, 1.00, 0.55, 1.00},
    hoverBorder = {0.90, 0.92, 1.00, 0.95},
    statusReady = {0.65, 1.00, 0.72, 1.00},
    statusWait = {1.00, 0.85, 0.45, 1.00},
}

local function warnOnce(message)
    if not ProbeHud.warned and UP.warn ~= nil then
        ProbeHud.warned = true
        UP.warn("probe HUD: " .. tostring(message))
    end
end

local function normalizePixels(x, y)
    if type(getNormalizedScreenValues) == "function" then
        local ok, nx, ny = pcall(getNormalizedScreenValues, x or 0, y or 0)
        if ok and nx ~= nil and ny ~= nil then
            return nx, ny
        end
    end
    return (x or 0) / 1920, (y or 0) / 1080
end

local function getInteractiveHelp()
    if UP.ScaleProbe == nil or type(UP.ScaleProbe.getInteractiveHelp) ~= "function" then
        return nil
    end
    local ok, state = pcall(UP.ScaleProbe.getInteractiveHelp)
    if ok and type(state) == "table" then
        return state
    end
    return nil
end

---Compute the panel and button rectangles in normalized screen coordinates.
-- @return table layout
function ProbeHud.computeLayout()
    local panelW, panelH = normalizePixels(1040, 210)
    local _, bottomOffset = normalizePixels(0, 72)
    local safeY = tonumber(g_safeFrameOffsetY) or 0
    local panelX = 0.5 - panelW * 0.5
    local panelY = safeY + bottomOffset
    local paddingX = normalizePixels(24, 0)
    local gapX = normalizePixels(12, 0)
    local sameW = normalizePixels(190, 0)
    local btnH = normalizePixels(0, 72)
    local btnY = panelY + normalizePixels(0, 54)
    local innerW = panelW - paddingX * 2
    local abW = (innerW - gapX * 2 - sameW) * 0.5
    local buttons = {
        A = {
            x = panelX + paddingX,
            y = btnY,
            w = abW,
            h = btnH,
            id = "A",
            choice = "A"
        },
        B = {
            x = panelX + paddingX + abW + gapX,
            y = btnY,
            w = abW,
            h = btnH,
            id = "B",
            choice = "B"
        },
        SAME = {
            x = panelX + panelW - paddingX - sameW,
            y = btnY,
            w = sameW,
            h = btnH,
            id = "SAME",
            choice = "same"
        }
    }
    local layout = {
        panelX = panelX,
        panelY = panelY,
        panelW = panelW,
        panelH = panelH,
        paddingX = paddingX,
        buttons = buttons,
        headerY = panelY + panelH - normalizePixels(0, 32),
        candidateY = panelY + panelH - normalizePixels(0, 64),
        statusY = panelY + normalizePixels(0, 30),
        headerSize = select(2, normalizePixels(0, 29)),
        labelSize = select(2, normalizePixels(0, 18)),
        buttonTopSize = select(2, normalizePixels(0, 19)),
        buttonSubSize = select(2, normalizePixels(0, 14)),
        statusSize = select(2, normalizePixels(0, 17))
    }
    ProbeHud.layout = layout
    return layout
end

local function pointInRect(x, y, rect)
    return x ~= nil and y ~= nil and rect ~= nil
        and x >= rect.x and x <= rect.x + rect.w
        and y >= rect.y and y <= rect.y + rect.h
end

local function findButtonAt(x, y)
    local layout = ProbeHud.layout or ProbeHud.computeLayout()
    for _, id in ipairs({"A", "B", "SAME"}) do
        local rect = layout.buttons[id]
        if pointInRect(x, y, rect) then
            return id, rect
        end
    end
    return nil, nil
end

local function pointInPanel(x, y, layout)
    return x ~= nil and y ~= nil
        and x >= layout.panelX and x <= layout.panelX + layout.panelW
        and y >= layout.panelY and y <= layout.panelY + layout.panelH
end

local function drawRect(x, y, w, h, corner, color)
    if type(drawFilledRectRound) ~= "function" then
        return
    end
    pcall(drawFilledRectRound, x, y, w, h, corner or 0.5,
        color[1] or 1, color[2] or 1, color[3] or 1, color[4] or 1)
end

local function drawText(text, x, y, size, color, align, bold, vertical)
    if type(renderText) ~= "function" or text == nil or text == "" then
        return
    end
    if type(setTextColor) == "function" then
        pcall(setTextColor, color[1] or 1, color[2] or 1, color[3] or 1, color[4] or 1)
    end
    if type(setTextAlignment) == "function" then
        pcall(setTextAlignment, align or ALIGN_LEFT)
    end
    if type(setTextVerticalAlignment) == "function" then
        pcall(setTextVerticalAlignment, vertical or VERTICAL_ALIGN_BASELINE)
    end
    if type(setTextBold) == "function" then
        pcall(setTextBold, bold == true)
    end
    pcall(renderText, x, y, size, tostring(text))
end

local function resetTextState()
    if type(setTextAlignment) == "function" then
        pcall(setTextAlignment, ALIGN_LEFT)
    end
    if type(setTextVerticalAlignment) == "function" then
        pcall(setTextVerticalAlignment, VERTICAL_ALIGN_BASELINE)
    end
    if type(setTextBold) == "function" then
        pcall(setTextBold, false)
    end
    if type(setTextColor) == "function" then
        pcall(setTextColor, 1, 1, 1, 1)
    end
    if type(setTextWrapWidth) == "function" then
        pcall(setTextWrapWidth, 0)
    end
end

local function getButtonTexts(id, ready, showing, labelA, labelB)
    if not ready then
        if id == "A" then
            return "Pick A", tostring(labelA or "A")
        elseif id == "B" then
            return "Pick B", tostring(labelB or "B")
        end
        return "Same / unsure", "wait for A/B cycle"
    end
    if id == "A" then
        if showing == "A" then
            return ">> PICK THIS IMAGE - A", tostring(labelA or "A")
        end
        return "Pick A instead - A", tostring(labelA or "A")
    elseif id == "B" then
        if showing == "B" then
            return ">> PICK THIS IMAGE - B", tostring(labelB or "B")
        end
        return "Pick B instead - B", tostring(labelB or "B")
    end
    return "SAME / UNSURE", "keep current winner"
end

local function getButtonColors(id, ready, showing, hovered, pressed)
    if not ready then
        return COLOR.buttonDisabled
    end
    if id == "SAME" then
        if pressed then
            return COLOR.buttonSamePressed
        elseif hovered then
            return COLOR.buttonSameHover
        end
        return COLOR.buttonSame
    end
    local isCurrent = (id == "A" and showing == "A") or (id == "B" and showing == "B")
    if isCurrent then
        if pressed then
            return COLOR.buttonCurrentPressed
        elseif hovered then
            return COLOR.buttonCurrentHover
        end
        return COLOR.buttonCurrent
    end
    if pressed then
        return COLOR.buttonNeutralPressed
    elseif hovered then
        return COLOR.buttonNeutralHover
    end
    return COLOR.buttonNeutral
end

---Draw the probe HUD panel (called from the FSBaseMission.draw hook).
function ProbeHud.draw()
    if not ProbeHud.active or g_dedicatedServer ~= nil then
        return
    end
    if g_gui ~= nil and type(g_gui.getIsGuiVisible) == "function" then
        local ok, visible = pcall(g_gui.getIsGuiVisible, g_gui)
        if ok and visible then
            return
        end
    end

    local layout = ProbeHud.computeLayout()
    local state = getInteractiveHelp()
    local hasTrial = state ~= nil and (state.trial or 0) > 0 and (state.total or 0) > 0
    local showing = hasTrial and state.showing or nil
    local ready = hasTrial and state.ready == true
    local labelA = hasTrial and tostring(state.labelA or "A") or "A"
    local labelB = hasTrial and tostring(state.labelB or "B") or "B"
    local phase = state ~= nil and state.phase or nil
    local trialNumber = hasTrial and (state.trial or 0) or 0
    local trialTotal = hasTrial and (state.total or 0) or 0

    local border = COLOR.panelBorderIdle
    if showing == "A" then
        border = COLOR.panelBorderA
    elseif showing == "B" then
        border = COLOR.panelBorderB
    end
    local borderPad = normalizePixels(3, 3)
    drawRect(layout.panelX - borderPad, layout.panelY - borderPad,
        layout.panelW + borderPad * 2, layout.panelH + borderPad * 2, 0.9, border)
    drawRect(layout.panelX, layout.panelY, layout.panelW, layout.panelH, 0.8, COLOR.panelBg)

    local trialText = ""
    if hasTrial then
        local phaseLabel = phase == "refinement" and "Refinement" or "Trial"
        trialText = string.format("%s %d/%d", phaseLabel, trialNumber, trialTotal)
    end
    drawText(trialText, layout.panelX + layout.paddingX, layout.headerY,
        layout.labelSize, COLOR.text, ALIGN_LEFT, true)

    local headerText = "PREPARING PROBE..."
    local headerColor = COLOR.textDim
    if hasTrial then
        headerText = string.format("NOW SHOWING: %s", tostring(showing or "?"))
        if showing == "A" then
            headerColor = COLOR.accentA
        elseif showing == "B" then
            headerColor = COLOR.accentB
        end
    end
    drawText(headerText, 0.5, layout.headerY, layout.headerSize,
        headerColor, ALIGN_CENTER, true)

    if hasTrial then
        local aColor = showing == "A" and COLOR.accentA or COLOR.textDim
        local bColor = showing == "B" and COLOR.accentB or COLOR.textDim
        drawText("A: " .. labelA, layout.panelX + layout.paddingX, layout.candidateY,
            layout.labelSize, aColor, ALIGN_LEFT, showing == "A")
        drawText("B: " .. labelB, layout.panelX + layout.panelW - layout.paddingX,
            layout.candidateY, layout.labelSize, bColor, ALIGN_RIGHT, showing == "B")
    end

    for _, id in ipairs({"A", "B", "SAME"}) do
        local rect = layout.buttons[id]
        local hovered = ProbeHud.hoverButton == id
        local pressed = ProbeHud.pressedButton == id
        local isCurrent = ready and ((id == "A" and showing == "A")
            or (id == "B" and showing == "B"))
        local pad = normalizePixels(2, 2)
        if isCurrent then
            drawRect(rect.x - pad, rect.y - pad, rect.w + pad * 2, rect.h + pad * 2,
                0.62, COLOR.currentBorder)
        elseif ready and hovered then
            drawRect(rect.x - pad, rect.y - pad, rect.w + pad * 2, rect.h + pad * 2,
                0.62, COLOR.hoverBorder)
        end
        local bg = getButtonColors(id, ready, showing, hovered, pressed)
        drawRect(rect.x, rect.y, rect.w, rect.h, 0.55, bg)
        local topText, subText = getButtonTexts(id, ready, showing, labelA, labelB)
        local topColor = ready and COLOR.text or COLOR.textDisabled
        local subColor = ready and COLOR.textDim or COLOR.textDisabled
        drawText(topText, rect.x + rect.w * 0.5, rect.y + rect.h * 0.62,
            layout.buttonTopSize, topColor, ALIGN_CENTER, true)
        drawText(subText, rect.x + rect.w * 0.5, rect.y + rect.h * 0.26,
            layout.buttonSubSize, subColor, ALIGN_CENTER, false)
    end

    local statusText = "Preparing probe..."
    local statusColor = COLOR.textDim
    if hasTrial then
        if not ready then
            local nextSide = showing == "A" and "B" or "A"
            statusText = string.format(
                "WAIT: showing %s -> %s... buttons unlock after one full A/B cycle",
                tostring(showing or "A"), nextSide)
            statusColor = COLOR.statusWait
        else
            statusText = string.format(
                "READY - click the green button to pick the image on screen (%s), or choose the other / Same",
                tostring(showing or "?"))
            statusColor = COLOR.statusReady
        end
    end
    drawText(statusText, 0.5, layout.statusY, layout.statusSize,
        statusColor, ALIGN_CENTER, ready)

    resetTextState()
end

---Activate one of the HUD buttons through the same response path as keys.
-- @param string buttonId "A" | "B" | "SAME"
-- @return boolean accepted
function ProbeHud.activateButton(buttonId)
    local state = getInteractiveHelp()
    if state == nil or (state.trial or 0) <= 0 or (state.total or 0) <= 0 then
        return false
    end
    local key = string.format("%s:%s", tostring(state.phase or ""), tostring(state.trial or 0))
    if ProbeHud.clickedTrialKey == key then
        return false
    end
    local choice = nil
    if buttonId == "A" then
        choice = "A"
    elseif buttonId == "B" then
        choice = "B"
    elseif buttonId == "SAME" then
        choice = "same"
    end
    if choice == nil or UP.ScaleProbe == nil
        or type(UP.ScaleProbe.submitResponse) ~= "function" then
        return false
    end
    local callOk, accepted = pcall(UP.ScaleProbe.submitResponse, choice)
    if callOk and accepted == true then
        ProbeHud.clickedTrialKey = key
        ProbeHud.lastChoice = choice
        return true
    end
    return false
end

---Handle mouse events for the HUD panel and buttons.
-- @return boolean eventUsed
function ProbeHud.mouseEvent(posX, posY, isDown, isUp, button, eventUsed)
    if not ProbeHud.active or g_dedicatedServer ~= nil then
        return eventUsed == true
    end
    if g_gui ~= nil and type(g_gui.getIsGuiVisible) == "function" then
        local ok, visible = pcall(g_gui.getIsGuiVisible, g_gui)
        if ok and visible then
            return eventUsed == true
        end
    end
    local layout = ProbeHud.layout or ProbeHud.computeLayout()
    ProbeHud.mouseX, ProbeHud.mouseY = posX, posY
    local hover = findButtonAt(posX, posY)
    ProbeHud.hoverButton = hover
    local leftButton = 1
    if Input ~= nil and Input.MOUSE_BUTTON_LEFT ~= nil then
        leftButton = Input.MOUSE_BUTTON_LEFT
    end
    local isLeft = button == nil or button == leftButton
    local insidePanel = pointInPanel(posX, posY, layout)
    if isLeft then
        if isDown then
            if hover ~= nil then
                ProbeHud.pressedButton = hover
            end
            if insidePanel then
                return true
            end
        end
        if isUp then
            local pressed = ProbeHud.pressedButton
            ProbeHud.pressedButton = nil
            if pressed ~= nil and hover == pressed then
                ProbeHud.activateButton(pressed)
                return true
            end
            if insidePanel or pressed ~= nil then
                return true
            end
        end
    end
    return eventUsed == true
end

---Advance HUD state (trial change resets click/hover state).
-- @param float dt
function ProbeHud.update(dt)
    if not ProbeHud.active then
        return
    end
    local state = getInteractiveHelp()
    local key = nil
    if state ~= nil and (state.trial or 0) > 0 and (state.total or 0) > 0 then
        key = string.format("%s:%s", tostring(state.phase or ""), tostring(state.trial or 0))
    end
    if key ~= ProbeHud.currentTrialKey then
        ProbeHud.currentTrialKey = key
        ProbeHud.clickedTrialKey = nil
        ProbeHud.pressedButton = nil
    end
    if ProbeHud.mouseX ~= nil and ProbeHud.mouseY ~= nil then
        ProbeHud.hoverButton = findButtonAt(ProbeHud.mouseX, ProbeHud.mouseY)
    end
end

local function acquireCursor()
    if g_inputBinding == nil or type(g_inputBinding.getShowMouseCursor) ~= "function" then
        return false
    end
    local ok, state = pcall(g_inputBinding.getShowMouseCursor, g_inputBinding)
    if not ok then
        return false
    end
    ProbeHud.lastShowMouseCursor = state == true
    if type(g_inputBinding.setShowMouseCursor) ~= "function" then
        return false
    end
    local setOk = pcall(g_inputBinding.setShowMouseCursor, g_inputBinding, true)
    if setOk then
        ProbeHud.cursorCaptured = true
        return true
    end
    return false
end

local function releaseCursor()
    if not ProbeHud.cursorCaptured then
        return false
    end
    local restore = ProbeHud.lastShowMouseCursor == true
    if g_inputBinding ~= nil and type(g_inputBinding.setShowMouseCursor) == "function" then
        pcall(g_inputBinding.setShowMouseCursor, g_inputBinding, restore)
    end
    ProbeHud.cursorCaptured = false
    ProbeHud.lastShowMouseCursor = nil
    return true
end

local function safeDraw()
    if not ProbeHud.active then
        return
    end
    local ok, err = pcall(ProbeHud.draw)
    if not ok then
        warnOnce("draw failed: " .. tostring(err))
    end
end

local function installHooks()
    if g_dedicatedServer ~= nil then
        return
    end
    if FSBaseMission == nil or Utils == nil then
        return
    end
    if type(Utils.appendedFunction) == "function" and FSBaseMission.draw ~= nil
        and not ProbeHud.drawHooked then
        ProbeHud.drawHooked = true
        FSBaseMission.draw = Utils.appendedFunction(FSBaseMission.draw, function(mission)
            safeDraw()
        end)
    end
    if FSBaseMission.mouseEvent ~= nil and not ProbeHud.mouseHooked then
        ProbeHud.mouseHooked = true
        if type(Utils.overwrittenFunction) == "function" then
            FSBaseMission.mouseEvent = Utils.overwrittenFunction(FSBaseMission.mouseEvent,
                function(mission, superFunc, posX, posY, isDown, isUp, button, eventUsed)
                    local ok, consumed = pcall(ProbeHud.mouseEvent,
                        posX, posY, isDown, isUp, button, eventUsed)
                    if ok and consumed == true then
                        return true
                    end
                    return superFunc(mission, posX, posY, isDown, isUp, button, eventUsed)
                end)
        elseif type(Utils.prependedFunction) == "function" then
            FSBaseMission.mouseEvent = Utils.prependedFunction(FSBaseMission.mouseEvent,
                function(mission, posX, posY, isDown, isUp, button, eventUsed)
                    local ok, consumed = pcall(ProbeHud.mouseEvent,
                        posX, posY, isDown, isUp, button, eventUsed)
                    if ok and consumed == true then
                        return true
                    end
                end)
        elseif type(Utils.appendedFunction) == "function" then
            FSBaseMission.mouseEvent = Utils.appendedFunction(FSBaseMission.mouseEvent,
                function(mission, posX, posY, isDown, isUp, button, eventUsed)
                    pcall(ProbeHud.mouseEvent, posX, posY, isDown, isUp, button, eventUsed)
                end)
        end
    end
end

---Open/show the probe HUD and make the mouse cursor available.
function ProbeHud.open()
    if g_dedicatedServer ~= nil then
        return false
    end
    installHooks()
    ProbeHud.active = true
    ProbeHud.hoverButton = nil
    ProbeHud.pressedButton = nil
    ProbeHud.mouseX = nil
    ProbeHud.mouseY = nil
    ProbeHud.currentTrialKey = nil
    ProbeHud.clickedTrialKey = nil
    ProbeHud.lastChoice = nil
    ProbeHud.computeLayout()
    acquireCursor()
    return true
end

---Hide the probe HUD and restore the previous mouse cursor state.
function ProbeHud.close()
    if not ProbeHud.active and not ProbeHud.cursorCaptured then
        return
    end
    ProbeHud.active = false
    ProbeHud.hoverButton = nil
    ProbeHud.pressedButton = nil
    ProbeHud.mouseX = nil
    ProbeHud.mouseY = nil
    ProbeHud.currentTrialKey = nil
    ProbeHud.clickedTrialKey = nil
    releaseCursor()
end

---Return whether the probe HUD is currently active.
-- @return boolean
function ProbeHud.isOpen()
    return ProbeHud.active == true
end

installHooks()
