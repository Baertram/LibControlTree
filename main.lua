local lib = {}
--local df = function(...) end

local CONTROL_TYPE_NAMES = {
    --[[-1]] [-1] = 'Invalid',
    --[[ 0]] [0] = 'Control',
    --[[ 1]] 'Label',
    --[[ 2]] 'DebugText',
    --[[ 3]] 'Texture',
    --[[ 4]] 'TopLevelControl',
    --[[ 5]] 'RootWindow',
    --[[ 6]] 'TextBuffer',
    --[[ 7]] 'Button',
    --[[ 8]] 'StatusBar',
    --[[ 9]] 'EditBox',
    --[[10]] 'Cooldown',
    --[[11]] 'Tooltip',
    --[[12]] 'Scroll',
    --[[13]] 'Slider',
    --[[14]] 'Backdrop',
    --[[15]] 'MapDisplay',
    --[[16]] 'ColorSelect',
    --[[17]] 'Line',
    --[[18]] 'Compass',
    --[[19]] 'TextureComposite',
    --[[20]] 'Polygon',
    --[[21]] 'Vector',
    --[[22]] 'Canvas',
}

local addonName = 'LibControlTree'
local EVENT_NAMESPACE = addonName

local sv

local LibControlTree_TLC              = LibControlTree_TLC
local HIGHLIGHT_CONTROL               = LibControlTreeHighlight
local CONTROL_HIGHLIGHT_CONTROL       = LibControlTreeControlHighlight
local CONTROL_LISTING_SCROLLABLE_LIST = LibControlTree_TLC:GetNamedChild("ListingScrollableList")
local CONTROLNAME_CONTROL             = LibControlTree_TLC:GetNamedChild("ControlName")
local CONTROL_KEYBIND                 = LibControlTree_TLC:GetNamedChild("Keybind")
local CONTROL_KEYBIND_LABEL           = CONTROL_KEYBIND:GetNamedChild("Label")

local CONTROL_TREE_ROWS

local previousMOCTLC
local controlToOpen
local CURRENT_TREE

--Libraries
local libSurfaceTools = LibSurfaceTools


--Contains string patterns of control names that should not highlight once mouse is moved over their control in the tree
local CONTROL_HIGHLIGHT_SUPPRESSED = {
    --Controls using fixed names:
    ['ZgooFrame'] = true,
    ['ZgooEventTracker'] = true,
    ['LibControlTree_TLC'] = true,
    ['tbugGlobalInspector'] = true,
    --Controls using patterns:
    ['^tbugTabWindow%d+$'] = true,
}

-- ----------------------------------------------------------------------------
local registry = {}
local function _setKeybind(labelText, source)
    CONTROL_KEYBIND:SetHidden(false)
    -- LibControlTree_TLCKeybindLabel:SetText(('Build tree for %s'):format(control:GetName()))
    CONTROL_KEYBIND_LABEL:SetText(labelText)
    registry[source] = true
end

local function _hideKeybind(source)
    if not registry[source] then return end

    CONTROL_KEYBIND:SetHidden(true)
    registry[source] = nil
end


local function followTheMouse(control)
    control:SetAnchorOffsets(GetUIMousePosition())
end

local function _startsWith(str, prefix)
    return str:sub(1, #prefix) == prefix
end

local function _getNameWithoutParentPrefix(control)
    local parentName = control:GetParent():GetName()
    local controlName = control:GetName()

    if _startsWith(controlName, parentName) then
        return controlName:sub(#parentName+1, -1)
    else
        return controlName
    end
end

local function BuildTree(control)
    if not control then return end

    if control == HIGHLIGHT_CONTROL then
        return nil  -- TODO: can cause problems in the future with continuous counting!
    end

    local branch = {
        _name = _getNameWithoutParentPrefix(control),
        _control = control,
    }

    local numChildren = control:GetNumChildren()

    if numChildren > 0 then
        branch.children = {}
        for i = 1, numChildren do
            branch.children[i] = BuildTree(control:GetChild(i))
        end
    end

    return branch
end

local function IsControlHighlightSuppressed(control)
    local name = control and control:GetName()
    if not name or name == "" then
        return false
    end

    -- 1. Direct name match
    if CONTROL_HIGHLIGHT_SUPPRESSED[name] then
        return true
    end

    -- 2. Pattern-match
    for pattern in pairs(CONTROL_HIGHLIGHT_SUPPRESSED) do
        if pattern:find("^[%^%%]") or pattern:find("%%") then
            if name:find(pattern) then
                return true
            end
        end
    end

    return false
end

-- ----------------------------------------------------------------------------

local function _shallowCopy(original)
    local copy = {}
    for i = 1, #original do
        copy[i] = original[i]
    end
    return copy
end

local function _clearNumericallyIndexedTableStartingFrom(tbl, startIndex)
    for i = startIndex, #tbl do
        tbl[i] = nil
    end
end

-- ----------------------------------------------------------------------------

local BRANCH = 1
local UNUSED = 2
local END = 3
local SKIP = 4

local function Update()
    -- if self:IsHidden() then
    --     self.dirty = true
    --     return
    -- end

    local tree = CURRENT_TREE

    local updateStart = GetGameTimeSeconds()

    local control = CONTROL_LISTING_SCROLLABLE_LIST
    local dataList = ZO_ScrollList_GetDataList(control)

    ZO_ScrollList_Clear(control)

    CONTROL_TREE_ROWS:Clear()

    local function CreateAndAddDataEntry(node, level, last, treeRow)
        local value = {node, level, last, treeRow}
        local entry = ZO_ScrollList_CreateDataEntry(1, value)

        dataList[#dataList+1] = entry
    end

    local function traverse(node, level, last, previousTreeRow)
        local newTreeRow = _shallowCopy(previousTreeRow)

        if level > #newTreeRow then
            if newTreeRow[level-1] == END then
                newTreeRow[level-1] = 0
            else
                newTreeRow[level-1] = SKIP
            end
        else
            _clearNumericallyIndexedTableStartingFrom(newTreeRow, level)
        end

        newTreeRow[level] = last and END or BRANCH

        CreateAndAddDataEntry(node, level, last, newTreeRow)

        if level == 1 and node.children then
            node.opened = true
        end

        if node.children and node.opened then
            local numChildren = #node.children
            for i = 1, numChildren do
                traverse(node.children[i], level+1, i == numChildren, newTreeRow)
            end
        end
    end

    traverse(tree, 1, true, {END})

    -- table.sort(dataList, function(l, r) return compareRecursive(l, r, sortingKeys, ascending, 1) end)

    local updateDuration = GetGameTimeSeconds() - updateStart
    df('Updated in %.2f ms', updateDuration * 1000)

    ZO_ScrollList_Commit(control)
end

local function CreateScrollListDataType()
    -- local function ShowRMBMenu(control, button)
    --     if button ~= MOUSE_BUTTON_INDEX_RIGHT then return end

    --     local data = control.dataEntry.data

    --     ClearMenu()

    --     local categories = ImpressiveStatsPlayersSV.categories
    --     local players = ImpressiveStatsPlayersSV.playerCategories

    --     for categoryIndex, categoryData in ipairs(categories) do
    --         local text = ('|c%s|t13:13:/art/fx/texture/whitesquare.dds:inheritcolor|t|r %s'):format(categoryData.color, categoryData.name)
    --         AddCustomMenuItem(text, function()
    --             local playerDisplayName = data[2]
    --             players[playerDisplayName] = categoryIndex

    --             -- GetControl(control, 'Mark'):SetHidden(false)
    --             -- GetControl(control, 'Mark'):SetColor(hex2rgb(categoryData.color))

    --             self:Update()
    --         end)
    --     end

    --     AddCustomMenuItem('Clear category', function()
    --         local playerDisplayName = data[2]
    --         players[playerDisplayName] = nil

    --         -- GetControl(control, 'Mark'):SetHidden(true)

    --         self:Update()
    --     end)

    --     ShowMenu()
    -- end

    local PLUS_TEXTURE = '/esoui/art/buttons/gamepad/switchpro/nav_switchpro_rs_plus.dds'
    local MINUS_TEXTURE = '/esoui/art/buttons/gamepad/switchpro/nav_switchpro_minus.dds'

    local function toggleLevel(control, button, ctrl, alt, shift, command)
        local node = control:GetParent().dataEntry.data[1]
        node.opened = not node.opened
        Update()
    end

    local function highlight(rowControl)
        local control = rowControl.dataEntry.data[1]._control

        CONTROL_HIGHLIGHT_CONTROL:SetParent(control)  -- TODO: do I need this?
        CONTROL_HIGHLIGHT_CONTROL:SetAnchorFill(control)
        CONTROL_HIGHLIGHT_CONTROL:SetHidden(false)
    end

    local function removeHighlight()
        -- HIGHLIGHT_CONTROL:SetParent(control)  -- TODO: do I need this?
        -- HIGHLIGHT_CONTROL:SetAnchorFill(control)
        CONTROL_HIGHLIGHT_CONTROL:SetHidden(true)
    end

    local function onMouseEnter(rowControl)
        highlight(rowControl)
        local control = rowControl.dataEntry.data[1]._control
        _setKeybind(control:GetName(), 'onmouseover')
    end

    local function onMouseExit()
        removeHighlight()
        _hideKeybind('onmouseover')
    end

    local function LayoutRow(rowControl, data, scrollList)
        local node = data[1]
        local isHidden = node._control:IsHidden()

        local label = GetControl(rowControl, 'Label')
        local name, color
        if isHidden then
            name = ('HIDDEN || %s'):format(node._name)
            color = {0.6, 0.6, 0.6}  -- TODO: define colors
        else
            name = ('%s'):format(node._name)
            color = {1, 1, 1}  -- TODO: define colors
        end
        label:SetText(name)
        label:SetColor(unpack(color))
        label:SetAnchorOffsets(data[2] * 25, 0)

        GetControl(rowControl, 'Type'):SetText(CONTROL_TYPE_NAMES[node._control:GetType()] or 'Unknown')

        local navigation = GetControl(rowControl, 'Navigation')
        if node.children and #node.children > 0 then
            if node.opened then
                navigation:SetTexture(MINUS_TEXTURE)
            else
                navigation:SetTexture(PLUS_TEXTURE)
            end
            navigation:SetHidden(false)
        else
            navigation:SetHidden(true)
        end

        -- do I need this? Rewriting handler probably fast anyway
        -- if not navigation:GetHandler('OnMouseDown') then
        -- end
        -- Ideally TODO: add handler on row creation, default ZOs function does not support it
        navigation:SetHandler('OnMouseDown', toggleLevel)

        -- if data[3] then
        --     navigation:SetTexture('LibControlTree/nav3.dds')
        -- else
        --     navigation:SetTexture('LibControlTree/nav2.dds')
        -- end

        --local dataList = ZO_ScrollList_GetDataList(scrollList)
        local index = rowControl.index

        -- d(dataList)
        -- d(index)

        rowControl:SetHandler('OnMouseDown', function(control, button, ctrl, alt, shift, command)
            if button == MOUSE_BUTTON_INDEX_LEFT then
                if not ctrl then return end
                local nodeCtrl = node._control

                if TBUG then
                    TBUG.doOpenNewInspector = false
                    TBUG.inspectResults('MOC', {}, nil, nodeCtrl, true, nodeCtrl)
                elseif ZGOO then
                    Zgoo:Main(nil, 1, nodeCtrl)
                end
            else
            --     -- rowControl:SetHandler('OnMouseDown', ShowRMBMenu)
            --     ShowRMBMenu(control, button)
            end
        end)

        rowControl:SetHandler('OnMouseEnter', onMouseEnter)
        rowControl:SetHandler('OnMouseExit', onMouseExit)

        local treeRow = data[4]
        for c = 1, #treeRow do
            if treeRow[c] ~= 0 then
                CONTROL_TREE_ROWS:Add(c, index, 0, 0, 25, 32, treeRow[c])
            end
        end
    end

	local control = CONTROL_LISTING_SCROLLABLE_LIST
	local typeId = 1
	local templateName = 'LibControlTree_RowTemplate'
	local height = 32
	local setupFunction = LayoutRow
	local hideCallback = nil
	local dataTypeSelectSound = nil
	local resetControlCallback = nil

	ZO_ScrollList_AddDataType(control, typeId, templateName, height, setupFunction, hideCallback, dataTypeSelectSound, resetControlCallback)

    -- local function foo(previouslySelectedData, selectedData, selectingDuringRebuild)
	-- end

	-- ZO_ScrollList_EnableSelection(control, 'ZO_ThinListHighlight', foo)
	-- ZO_ScrollList_SetDeselectOnReselect(control, true)

    -- have to keep them to scroll relative to these offsets
    local offsetX, offsetY = -4, 0
    CONTROL_TREE_ROWS = libSurfaceTools.Tools.RigidGrid(GetControl(CONTROL_LISTING_SCROLLABLE_LIST, 'Contents'), nil, 25, 32)
        :SetOffsets(offsetX, offsetY)
        :SetTexture('LibControlTree/textures/tree.dds', 2, 2)

    ZO_PostHookHandler(GetControl(control, 'ScrollBar'), 'OnValueChanged', function(_, value)
        CONTROL_TREE_ROWS:SetOffsets(offsetX, offsetY-value)
    end)
end

-- ----------------------------------------------------------------------------
local wasInitialized = false
local function checkInitDone()
    if wasInitialized then return end

    CreateScrollListDataType()
    wasInitialized = true
    lib.initialized = wasInitialized
end

local function DisplayTreeFor(controlOrControlName)
    local control = (type(controlOrControlName) == "string" and GetControl(controlOrControlName)) or controlOrControlName
    if control == nil then return end

    checkInitDone()

    local tree = BuildTree(control)

    -- Zgoo:Main(nil, 1, tree)

    CURRENT_TREE = tree
    lib.CurrentTree = CURRENT_TREE

    Update()
end
--GLOBAL_DISPLAY_TREE_FOR = DisplayTreeFor


local function handleHighlight()
    local MOcontrolTLC = moc() --WINDOW_MANAGER:GetMouseOverControl()

    -- followTheMouse(CONTROLNAME_CONTROL)

    -- TODO: !!! REFACTOR LOGIC

    if MOcontrolTLC == GuiRoot then
        previousMOCTLC = GuiRoot
        HIGHLIGHT_CONTROL:SetHidden(true)

        -- CONTROLNAME_CONTROL:SetHidden(true)
        _hideKeybind('update')

        controlToOpen = nil
        lib.ControlToOpen = nil
        return
    end

    if MOcontrolTLC == previousMOCTLC then return end
    previousMOCTLC = MOcontrolTLC

    while MOcontrolTLC:GetType() ~= CT_TOPLEVELCONTROL do
        MOcontrolTLC = MOcontrolTLC:GetParent()
    end

    if IsControlHighlightSuppressed(MOcontrolTLC) then
        HIGHLIGHT_CONTROL:SetHidden(true)

        -- CONTROLNAME_CONTROL:SetHidden(true)
        _hideKeybind('update')

        controlToOpen = nil
        lib.ControlToOpen = nil
        return
    end

    controlToOpen = MOcontrolTLC
    lib.ControlToOpen = controlToOpen
    HIGHLIGHT_CONTROL:SetParent(MOcontrolTLC)  -- TODO: do I need this?
    HIGHLIGHT_CONTROL:SetAnchorFill(MOcontrolTLC)
    HIGHLIGHT_CONTROL:SetHidden(false)

    -- CONTROLNAME_CONTROL:SetText(control:GetName())
    -- CONTROLNAME_CONTROL:SetHidden(false)
    _setKeybind(MOcontrolTLC:GetName(), 'update')
end

local function GlobalMouseClick(_, button, ctrl, alt, shift, command)
    -- df('MB: %s, ctrl: %s', tostring(button), tostring(ctrl))
    if button ~= MOUSE_BUTTON_INDEX_LEFT or not ctrl then return end
    if controlToOpen then DisplayTreeFor(controlToOpen) end
end

local function ShowHideUI(doShow)
    if doShow then
        LibControlTree_TLC:SetHidden(false)
        LibControlTree_TLC:ClearAnchors()
        LibControlTree_TLC:SetAnchor(TOPLEFT, GuiRoot, TOPLEFT, sv.posX, sv.posY)
        LibControlTree_TLC:SetMovable(true)
        LibControlTree_TLC:SetMouseEnabled(true)
        EVENT_MANAGER:RegisterForUpdate(EVENT_NAMESPACE, 0, handleHighlight)
        EVENT_MANAGER:RegisterForEvent(EVENT_NAMESPACE, EVENT_GLOBAL_MOUSE_UP, GlobalMouseClick)
    else
        EVENT_MANAGER:UnregisterForUpdate(EVENT_NAMESPACE)
        EVENT_MANAGER:UnregisterForEvent(EVENT_NAMESPACE, EVENT_GLOBAL_MOUSE_UP)
        HIGHLIGHT_CONTROL:SetHidden(true)
        LibControlTree_TLC:SetMovable(false)
        LibControlTree_TLC:SetMouseEnabled(false)
        LibControlTree_TLC:SetHidden(true)
    end
end

local function Toggle(controlOrControlName, overrideHidden)
    local hidden = overrideHidden
    if hidden == nil then hidden = LibControlTree_TLC:IsHidden() end
    if hidden then
        ShowHideUI(true)
        DisplayTreeFor(controlOrControlName)
    else
        ShowHideUI(false)
    end
end

local function RegisterSlashCommands()
    SLASH_COMMANDS['/ctrltreem'] = function()
        zo_callLater(function()
            Toggle(moc(), true)
        end, 1) --Open next frame so chat input has closed and mouse is not above the chat
    end
    SLASH_COMMANDS['/ctrltree']  = function() Toggle() end
end

local function OnAddonLoaded(_, addonName_)
    if addonName_ ~= addonName then return end
    EVENT_MANAGER:UnregisterForEvent(EVENT_NAMESPACE, EVENT_ADD_ON_LOADED)

    sv = ZO_SavedVars:NewAccountWide(EVENT_NAMESPACE .. "_SV", 1, "Settings", { posX = 100, posY = 200 }, GetWorldName(), "AllAccountsTheSame")


    LibControlTree_TLC:SetHandler("OnMoveStop", function()
        sv.posX = LibControlTree_TLC:GetLeft()
        sv.posY = LibControlTree_TLC:GetTop()
    end)
    -- EVENT_MANAGER:RegisterForUpdate(EVENT_NAMESPACE, 0, handleHighlight)
    RegisterSlashCommands()
end

-- ----------------------------------------------------------------------------
--API functions
function lib.IsUIHidden()
    return LibControlTree_TLC:IsHidden()
end

function lib.Show(controlOrControlName)
    ShowHideUI(true)
    DisplayTreeFor(controlOrControlName)
end

function lib.Hide()
    ShowHideUI(false)
end

function lib.Toggle(controlOrControlName)
    Toggle(controlOrControlName)
end

-- ----------------------------------------------------------------------------
--Global variable: LibControlTree
_G[addonName] = lib

-- ----------------------------------------------------------------------------
EVENT_MANAGER:RegisterForEvent(EVENT_NAMESPACE, EVENT_ADD_ON_LOADED, OnAddonLoaded)


-- TODO: update if control got update (hidden -> visible)
-- TODO: draw tree
