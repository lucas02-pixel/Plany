local Grid = {}
Grid.__index = Grid
local utf8 = require("utf8")

local SIDEBAR_WIDTH = 60
local ROW_HEADER_WIDTH = 48
local TOPBAR_HEIGHT = 40
local HEADER_HEIGHT = TOPBAR_HEIGHT + 44
local ROW_HEIGHT = 40
local FOOTER_HEIGHT = 48
local COLUMN_TYPES = {"texto", "numero", "checkbox", "status"}
local TYPE_LABELS = {
    texto = "Texto",
    numero = "Número",
    checkbox = "Checkbox",
    status = "Status"
}
local CALCULATIONS = {
    {label = "Somar", symbol = "+"},
    {label = "Subtrair", symbol = "-"},
    {label = "Multiplicar", symbol = "x"},
    {label = "Dividir", symbol = "/"}
}
local STATUS_COLORS = {
    ["Concluído"] = {0.15, 0.60, 0.40},
    ["Em andamento"] = {0.18, 0.43, 0.82},
    ["Pendente"] = {0.73, 0.48, 0.13}
}
local HISTORY_LIMIT = 50

local function copyRow(row)
    local copy = {}
    for index, value in pairs(row) do
        copy[index] = value
    end
    return copy
end

local function copyRows(rows)
    local copy = {}
    for index, row in ipairs(rows) do
        copy[index] = row
    end
    return copy
end

local function copyColumns(columns)
    local copy = {}
    for index, column in ipairs(columns) do
        copy[index] = {}
        for key, value in pairs(column) do
            if key == "calculation" and value then
                copy[index][key] = {
                    operation = value.operation,
                    leftColumn = value.leftColumn,
                    rightColumn = value.rightColumn
                }
            else
                copy[index][key] = value
            end
        end
    end
    return copy
end

local function parseNumber(value)
    if type(value) == "number" then
        return value
    end
    local text = tostring(value or ""):gsub("%s", ""):gsub("^R%$", "")
    text = text:gsub("[^%d,%.%-]", "")
    if text:find(",", 1, true) then
        text = text:gsub("%.", ""):gsub(",", ".")
    end
    return tonumber(text)
end

local function formatCurrency(value)
    local whole, cents = string.format("%.2f", math.abs(value)):match("^(%d+)%.(%d+)$")
    whole = whole:reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("%.$", "")
    return (value < 0 and "-R$ " or "R$ ") .. whole .. "," .. cents
end

function Grid.new(ui, name)
    local self = setmetatable({}, Grid)
    self.ui = ui
    self.name = name or "Planilha sem título"
    self.columns = {
        {name = "Valor A", width = 200, type = "numero"},
        {name = "Valor B", width = 200, type = "numero"}
    }
    self.rows = {}
    self.selectedRow = 1
    self.selectedColumn = 1
    self.scrollX = 0
    self.scrollY = 0
    self.view = "Todos"
    self.checkedOnly = false
    self.editing = nil
    self.headerEditing = nil
    self.editError = nil
    self.lastClick = nil
    self.lastHeaderClick = nil
    self.dragColumn = nil
    self.contextMenu = nil
    self.calculationBuilder = nil
    self.calculationMessage = nil
    self.filterText = ""
    self.sortColumn = nil
    self.sortDirection = nil
    self.undoStack = {}
    self.redoStack = {}
    self.progressMaxCache = {}
    self.mouseX = -1
    self.mouseY = -1
    self:refreshVisibleRows()
    return self
end

function Grid:captureState()
    return {
        columns = copyColumns(self.columns),
        rows = copyRows(self.rows),
        selectedRow = self.selectedRow,
        selectedColumn = self.selectedColumn,
        sortColumn = self.sortColumn,
        sortDirection = self.sortDirection,
        view = self.view,
        checkedOnly = self.checkedOnly,
        filterText = self.filterText,
        scrollX = self.scrollX,
        scrollY = self.scrollY,
        calculationMessage = self.calculationMessage
    }
end

function Grid:recordUndo()
    self.undoStack[#self.undoStack + 1] = self:captureState()
    if #self.undoStack > HISTORY_LIMIT then
        table.remove(self.undoStack, 1)
    end
    self.redoStack = {}
end

function Grid:restoreState(state)
    self.columns = copyColumns(state.columns)
    self.rows = copyRows(state.rows)
    self.selectedRow = state.selectedRow
    self.selectedColumn = state.selectedColumn
    self.sortColumn = state.sortColumn
    self.sortDirection = state.sortDirection
    self.view = state.view
    self.checkedOnly = state.checkedOnly
    self.filterText = state.filterText
    self.scrollX = state.scrollX
    self.scrollY = state.scrollY
    self.calculationMessage = state.calculationMessage
    self.editing = nil
    self.headerEditing = nil
    self.contextMenu = nil
    self.calculationBuilder = nil
    self.progressMaxCache = {}
    love.keyboard.setTextInput(false)
    self.selectedColumn = math.max(1, math.min(self.selectedColumn, #self.columns))
    self.selectedRow = math.max(1, math.min(self.selectedRow, math.max(1, #self.rows)))
    self:refreshVisibleRows()
    self:keepSelectionVisible()
end

function Grid:undo()
    local state = table.remove(self.undoStack)
    if not state then
        return false
    end
    self.redoStack[#self.redoStack + 1] = self:captureState()
    if #self.redoStack > HISTORY_LIMIT then
        table.remove(self.redoStack, 1)
    end
    self:restoreState(state)
    return true
end

function Grid:redo()
    local state = table.remove(self.redoStack)
    if not state then
        return false
    end
    self.undoStack[#self.undoStack + 1] = self:captureState()
    if #self.undoStack > HISTORY_LIMIT then
        table.remove(self.undoStack, 1)
    end
    self:restoreState(state)
    return true
end

function Grid:invalidateProgressCache()
    self.progressMaxCache = {}
end

function Grid:progressMaximum(columnIndex)
    local cached = self.progressMaxCache[columnIndex]
    if cached ~= nil then
        return cached
    end
    local maximum = 0
    for _, row in ipairs(self.rows) do
        local value = parseNumber(row[columnIndex])
        if value and value > maximum then
            maximum = value
        end
    end
    self.progressMaxCache[columnIndex] = maximum
    return maximum
end

function Grid:toggleCheckbox(rowIndex, columnIndex)
    local row = self.rows[rowIndex]
    if not row or not self.columns[columnIndex] or self.columns[columnIndex].calculation then
        return false
    end
    self:recordUndo()
    row = copyRow(row)
    self.rows[rowIndex] = row
    row[columnIndex] = row[columnIndex] ~= true
    self:recalculateCalculations()
    self:refreshVisibleRows()
    return true
end

function Grid:refreshVisibleRows()
    self.visibleRows = {}
    local statusColumn
    local checkboxColumn
    for index, column in ipairs(self.columns) do
        if column.type == "status" and not statusColumn then
            statusColumn = index
        elseif column.type == "checkbox" and not checkboxColumn then
            checkboxColumn = index
        end
    end
    for rowIndex, row in ipairs(self.rows) do
        local matches = true
        if self.view == "Em andamento" then
            matches = statusColumn ~= nil and row[statusColumn] == "Em andamento"
        elseif self.view == "Concluídos" then
            matches = statusColumn ~= nil and row[statusColumn] == "Concluído"
        end
        if matches and self.checkedOnly then
            matches = checkboxColumn ~= nil and row[checkboxColumn] == true
        end
        if matches and self.filterText ~= "" then
            local needle = string.lower(self.filterText)
            matches = false
            for columnIndex = 1, #self.columns do
                if string.find(string.lower(tostring(row[columnIndex] or "")), needle, 1, true) then
                    matches = true
                    break
                end
            end
        end
        if matches then
            self.visibleRows[#self.visibleRows + 1] = rowIndex
        end
    end
    self:clampScroll()
end

function Grid:getViewport()
    local width, height = love.graphics.getDimensions()
    local contentX = SIDEBAR_WIDTH + ROW_HEADER_WIDTH
    local footerY = math.max(HEADER_HEIGHT, height - FOOTER_HEIGHT)
    return {
        width = width,
        height = height,
        contentX = contentX,
        contentY = HEADER_HEIGHT,
        contentWidth = math.max(0, width - contentX),
        contentHeight = math.max(0, footerY - HEADER_HEIGHT),
        footerY = footerY
    }
end

function Grid:contentWidth()
    local total = 0
    for _, column in ipairs(self.columns) do
        total = total + column.width
    end
    return total
end

function Grid:visibleColumnRange(view)
    local left = self.scrollX
    local right = left + view.contentWidth
    local columnStart = 0
    local first, last, firstOffset
    for index, column in ipairs(self.columns) do
        local columnEnd = columnStart + column.width
        if columnEnd > left and columnStart < right then
            first = first or index
            firstOffset = firstOffset or columnStart
            last = index
        end
        if columnStart >= right then
            break
        end
        columnStart = columnEnd
    end
    return first or 1, last or 0, firstOffset or 0
end

function Grid:clampScroll()
    local view = self:getViewport()
    self.scrollX = math.max(0, math.min(self.scrollX, math.max(0, self:contentWidth() - view.contentWidth)))
    self.scrollY = math.max(0, math.min(self.scrollY, math.max(0, #self.visibleRows * ROW_HEIGHT - view.contentHeight)))
end

function Grid:draw()
    local view = self:getViewport()
    self:clampScroll()
    self:drawHeader(view)
    self:drawRows(view)
    self:drawFooter(view)
    self:drawContextMenu()
    self:drawCalculationBuilder()
end

function Grid:drawHeader(view)
    self.ui:rect(SIDEBAR_WIDTH, 0, view.width - SIDEBAR_WIDTH, HEADER_HEIGHT, "surface")
    self.ui:rect(SIDEBAR_WIDTH, 0, ROW_HEADER_WIDTH, HEADER_HEIGHT, "surface")
    self.ui:rect(SIDEBAR_WIDTH + 14, 11, 20, 20, "accentSoft", 5)
    self.ui:color("accent")
    love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", SIDEBAR_WIDTH + 18, 15, 12, 12, 2, 2)
    love.graphics.line(SIDEBAR_WIDTH + 24, 15, SIDEBAR_WIDTH + 24, 27)
    love.graphics.line(SIDEBAR_WIDTH + 18, 21, SIDEBAR_WIDTH + 30, 21)
    local buttonX = view.width - 172
    love.graphics.setScissor(SIDEBAR_WIDTH + 42, 0, math.max(0, buttonX - SIDEBAR_WIDTH - 50), TOPBAR_HEIGHT)
    self.ui:text(self.name, SIDEBAR_WIDTH + 42, 13, "text", self.ui.boldFont)
    love.graphics.setScissor()
    self.ui:rect(buttonX, 6, 158, 28, "accent", 6)
    self.ui:color("onAccent")
    love.graphics.setFont(self.ui.font)
    love.graphics.printf("+  Criar cálculo", buttonX + 6, 12, 146, "center")
    self.ui:line(SIDEBAR_WIDTH, TOPBAR_HEIGHT, view.width, TOPBAR_HEIGHT, "line")
    self.ui:line(SIDEBAR_WIDTH, HEADER_HEIGHT - 1, view.width, HEADER_HEIGHT - 1, "line")
    self.ui:line(view.contentX - 1, TOPBAR_HEIGHT, view.contentX - 1, view.footerY, "line")
    self.ui:text("#", SIDEBAR_WIDTH + 18, TOPBAR_HEIGHT + 15, "muted", self.ui.smallFont)

    love.graphics.setScissor(view.contentX, TOPBAR_HEIGHT, view.contentWidth, HEADER_HEIGHT - TOPBAR_HEIGHT)
    local firstColumn, lastColumn, firstOffset = self:visibleColumnRange(view)
    local x = view.contentX + firstOffset - self.scrollX
    for index = firstColumn, lastColumn do
        local column = self.columns[index]
        local cellLeft = math.max(x, view.contentX)
        local cellRight = math.min(x + column.width, view.contentX + view.contentWidth)
        if cellRight > cellLeft then
            love.graphics.setScissor(cellLeft, TOPBAR_HEIGHT, cellRight - cellLeft, HEADER_HEIGHT - TOPBAR_HEIGHT)
            if self.headerEditing and self.headerEditing.column == index then
                self.ui:rect(x + 5, TOPBAR_HEIGHT + 5, column.width - 10, 32, "background", 4)
                self.ui:outline(x + 5, TOPBAR_HEIGHT + 5, column.width - 10, 32, "accent", 4)
                self.ui:text(self.headerEditing.value, x + 12, TOPBAR_HEIGHT + 13, "text")
            else
                self.ui:text(column.name, x + 14, TOPBAR_HEIGHT + 14, "text", self.ui.boldFont)
            end
            self:drawTypeMark(column, x + column.width - 22, TOPBAR_HEIGHT + 16)
            if self.sortColumn == index then
                self:drawSortIndicator(x + column.width - 42, TOPBAR_HEIGHT + 21)
            end
            self.ui:line(x + column.width, TOPBAR_HEIGHT, x + column.width, HEADER_HEIGHT, "line")
            love.graphics.setScissor(view.contentX, TOPBAR_HEIGHT, view.contentWidth, HEADER_HEIGHT - TOPBAR_HEIGHT)
        end
        x = x + column.width
    end
    love.graphics.setScissor()
end

function Grid:drawSortIndicator(x, y)
    self.ui:color("muted")
    if self.sortDirection == "desc" then
        love.graphics.polygon("fill", x, y, x + 9, y, x + 4.5, y + 5)
    else
        love.graphics.polygon("fill", x, y + 5, x + 9, y + 5, x + 4.5, y)
    end
end

function Grid:drawTypeMark(column, x, y)
    local kind = column.type
    if column.calculation then
        self.ui:color("accent")
        love.graphics.polygon("fill", x + 7, y, x + 1, y + 7, x + 5, y + 7, x + 3, y + 13, x + 10, y + 5, x + 6, y + 5)
        return
    end
    self.ui:color("muted")
    if kind == "numero" then
        love.graphics.setFont(self.ui.smallFont)
        love.graphics.print(column.format == "moeda" and "R$" or "#", x, y)
    elseif kind == "checkbox" then
        self.ui:outline(x, y + 1, 11, 11, "muted", 2)
    elseif kind == "status" then
        love.graphics.circle("fill", x + 5, y + 6, 4)
    else
        love.graphics.setFont(self.ui.smallFont)
        love.graphics.print("T", x, y)
    end
end

function Grid:drawRows(view)
    self.ui:rect(SIDEBAR_WIDTH, HEADER_HEIGHT, view.width - SIDEBAR_WIDTH, view.footerY - HEADER_HEIGHT, "background")
    local firstIndex = math.floor(self.scrollY / ROW_HEIGHT) + 1
    local offsetY = -(self.scrollY % ROW_HEIGHT)
    local visibleCount = math.ceil((self.scrollY % ROW_HEIGHT + view.contentHeight) / ROW_HEIGHT)
    local firstColumn, lastColumn, firstOffset = self:visibleColumnRange(view)
    love.graphics.setScissor(SIDEBAR_WIDTH, HEADER_HEIGHT, view.width - SIDEBAR_WIDTH, view.contentHeight)
    for offset = 0, visibleCount - 1 do
        local visibleIndex = firstIndex + offset
        local rowIndex = self.visibleRows[visibleIndex]
        if not rowIndex then
            break
        end
        local y = HEADER_HEIGHT + offsetY + offset * ROW_HEIGHT
        local row = self.rows[rowIndex]
        local isSelected = rowIndex == self.selectedRow
        if isSelected then
            self.ui:rect(SIDEBAR_WIDTH, y, view.width - SIDEBAR_WIDTH, ROW_HEIGHT, "accentSoft")
        end
        local rowTop = math.max(y, HEADER_HEIGHT)
        local rowBottom = math.min(y + ROW_HEIGHT, view.footerY)
        love.graphics.setScissor(SIDEBAR_WIDTH, rowTop, ROW_HEADER_WIDTH, rowBottom - rowTop)
        if self.mouseX >= SIDEBAR_WIDTH and self.mouseX < view.width
            and self.mouseY >= y and self.mouseY < y + ROW_HEIGHT then
            self:drawDeleteRowButton(SIDEBAR_WIDTH + 13, y + 9)
        else
            self.ui:text(string.format("%02d", visibleIndex), SIDEBAR_WIDTH + 13, y + 13, "muted", self.ui.smallFont)
        end
        love.graphics.setScissor(SIDEBAR_WIDTH, HEADER_HEIGHT, view.width - SIDEBAR_WIDTH, view.contentHeight)
        self.ui:line(SIDEBAR_WIDTH, y + ROW_HEIGHT, view.width, y + ROW_HEIGHT, "line")

        local x = view.contentX + firstOffset - self.scrollX
        for columnIndex = firstColumn, lastColumn do
            local column = self.columns[columnIndex]
            local cellLeft = math.max(x, view.contentX)
            local cellRight = math.min(x + column.width, view.contentX + view.contentWidth)
            local cellTop = math.max(y, HEADER_HEIGHT)
            local cellBottom = math.min(y + ROW_HEIGHT, view.footerY)
            if cellRight > cellLeft and cellBottom > cellTop then
                self.ui:line(x + column.width, y, x + column.width, y + ROW_HEIGHT, "line")
                if rowIndex == self.selectedRow and columnIndex == self.selectedColumn then
                    self.ui:outline(x + 1, y + 1, column.width - 2, ROW_HEIGHT - 2, "accent", 0, 2)
                end
                love.graphics.setScissor(cellLeft, cellTop, cellRight - cellLeft, cellBottom - cellTop)
                self:drawCell(row, rowIndex, column, columnIndex, x, y, view)
                love.graphics.setScissor(SIDEBAR_WIDTH, HEADER_HEIGHT, view.width - SIDEBAR_WIDTH, view.contentHeight)
            end
            x = x + column.width
        end
    end

    function Grid:drawDeleteRowButton(x, y)
        self.ui:rect(x, y, 22, 22, "accentSoft", 5)
        self.ui:color("danger")
        love.graphics.setLineWidth(1.3)
        love.graphics.line(x + 6, y + 7, x + 16, y + 7)
        love.graphics.line(x + 8, y + 5, x + 14, y + 5)
        love.graphics.rectangle("line", x + 7, y + 8, 8, 9, 1, 1)
        love.graphics.line(x + 10, y + 10, x + 10, y + 15)
        love.graphics.line(x + 12, y + 10, x + 12, y + 15)
    end
    love.graphics.setScissor()
    if #self.rows == 0 then
        self:drawEmptyState(view)
    end
end

function Grid:drawEmptyState(view)
    local centerX = view.contentX + view.contentWidth / 2
    local centerY = HEADER_HEIGHT + view.contentHeight / 2
    self.ui:rect(centerX - 28, centerY - 58, 56, 48, "accentSoft", 10)
    self.ui:color("accent")
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", centerX - 17, centerY - 47, 34, 26, 4, 4)
    love.graphics.line(centerX - 17, centerY - 38, centerX + 17, centerY - 38)
    love.graphics.line(centerX - 6, centerY - 38, centerX - 6, centerY - 21)
    self.ui:color("text")
    love.graphics.setFont(self.ui.boldFont)
    love.graphics.printf("Sua planilha começa aqui", centerX - 180, centerY + 3, 360, "center")
    self.ui:color("muted")
    love.graphics.setFont(self.ui.smallFont)
    love.graphics.printf("Adicione uma linha e clique em qualquer célula para escrever.", centerX - 240, centerY + 28, 480, "center")
    self.ui:rect(centerX - 83, centerY + 56, 166, 38, "accent", 7)
    self.ui:color("onAccent")
    love.graphics.setFont(self.ui.font)
    love.graphics.printf("+   Adicionar primeira linha", centerX - 78, centerY + 67, 156, "center")
end

function Grid:drawCell(row, rowIndex, column, columnIndex, x, y, view)
    local value = row[columnIndex]
    if self.editing and self.editing.row == rowIndex and self.editing.column == columnIndex then
        self.ui:rect(x + 2, y + 2, column.width - 4, ROW_HEIGHT - 4, "background")
        self.ui:outline(x + 1, y + 1, column.width - 2, ROW_HEIGHT - 2, "accent", 0, 2)
        local text = self.editing.value
        self.ui:text(text, x + 12 - self.editing.offset, y + 12, "text")
        local textWidth = self.ui.font:getWidth(text:sub(1, self.editing.cursor - 1))
        self.ui:line(x + 12 + textWidth - self.editing.offset, y + 9, x + 12 + textWidth - self.editing.offset, y + 30, "accent", 1.5)
        return
    end

    if column.type == "checkbox" then
        self.ui:drawCheckbox(x + 13, y + 11, value == true, true)
    elseif column.type == "status" then
        local color = STATUS_COLORS[value]
        if color then
            love.graphics.setColor(color[1], color[2], color[3], 0.13)
            love.graphics.rectangle("fill", x + 10, y + 9, math.min(column.width - 20, self.ui.font:getWidth(tostring(value)) + 18), 22, 5, 5)
            love.graphics.setColor(color[1], color[2], color[3], 1)
            love.graphics.setFont(self.ui.smallFont)
            love.graphics.print(tostring(value), x + 18, y + 13)
        else
            self.ui:text(value, x + 12, y + 12, "text")
        end
    elseif column.type == "numero" then
        local number = parseNumber(value)
        if not number then
            self.ui:text(value, x + 12, y + 12, "text")
            return
        end
        if column.progress then
            local maximum = self:progressMaximum(columnIndex)
            if maximum > 0 and number > 0 then
                local ratio = math.min(1, number / maximum)
                self.ui:color("accent", 0.12)
                love.graphics.rectangle("fill", x + 4, y + 6, math.max(1, (column.width - 8) * ratio), 28, 4, 4)
            end
        end
        self.ui:color(column.calculation and "accent" or "text")
        love.graphics.setFont(self.ui.font)
        local display = column.format == "moeda" and formatCurrency(number) or string.format("%g", number)
        love.graphics.printf(display, x + 8, y + 12, column.width - 20, "right")
    else
        self.ui:text(value, x + 12, y + 12, "text")
    end
end

function Grid:drawFooter(view)
    self.ui:rect(SIDEBAR_WIDTH, view.footerY, view.width - SIDEBAR_WIDTH, FOOTER_HEIGHT, "surface")
    self.ui:line(SIDEBAR_WIDTH, view.footerY, view.width, view.footerY, "line")
    self.ui:rect(SIDEBAR_WIDTH, view.footerY, ROW_HEADER_WIDTH, FOOTER_HEIGHT, "surface")
    self.ui:text(tostring(#self.visibleRows) .. " registros", SIDEBAR_WIDTH + 8, view.footerY + 17, "muted", self.ui.smallFont)
    local column = self.columns[self.selectedColumn]
    local hint = self.calculationMessage or "Combine duas colunas pelo botão Criar cálculo."
    if column and column.type == "numero" and column.format == "moeda" then
        local total = 0
        for _, rowIndex in ipairs(self.visibleRows) do
            total = total + (parseNumber(self.rows[rowIndex][self.selectedColumn]) or 0)
        end
        hint = "Total de " .. column.name .. ": " .. formatCurrency(total)
    end
    local hintX = SIDEBAR_WIDTH + ROW_HEADER_WIDTH + 12
    love.graphics.setScissor(hintX, view.footerY, math.max(0, view.width - hintX), FOOTER_HEIGHT)
    self.ui:text(hint, hintX, view.footerY + 17, "muted", self.ui.smallFont)
    love.graphics.setScissor()
end

function Grid:calculationLayout()
    local screenWidth, screenHeight = love.graphics.getDimensions()
    local width = math.min(580, screenWidth - 32)
    local height = math.min(430, screenHeight - 24)
    local x, y = (screenWidth - width) / 2, (screenHeight - height) / 2
    local gap = 7
    local buttonWidth = (width - 48 - gap * (#CALCULATIONS - 1)) / #CALCULATIONS
    return {
        x = x,
        y = y,
        width = width,
        height = height,
        operationY = y + 91,
        operationHeight = 34,
        operationWidth = buttonWidth,
        operationGap = gap,
        leftY = y + 158,
        rightY = y + 218,
        selectorHeight = 36,
        nameY = y + height - 122,
        nameHeight = 36,
        previewY = y + height - 78,
        cancelY = y + height - 44,
        createY = y + height - 44
    }
end

function Grid:drawCalculationBuilder()
    local builder = self.calculationBuilder
    if not builder then return end

    local layout = self:calculationLayout()
    local x, y, width, height = layout.x, layout.y, layout.width, layout.height
    love.graphics.setColor(0, 0, 0, 0.58)
    love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    self.ui:rect(x + 4, y + 6, width, height, "sidebar", 12)
    self.ui:rect(x, y, width, height, "background", 12)
    self.ui:outline(x, y, width, height, "line", 12)
    self.ui:text("Criar cálculo entre colunas", x + 24, y + 18, "text", self.ui.boldFont)
    self.ui:text("Escolha a operação e os campos pelas setas. O resultado atualiza sozinho.", x + 24, y + 46, "muted", self.ui.smallFont)
    self.ui:text("O QUE VOCÊ QUER FAZER?", x + 24, y + 72, "muted", self.ui.smallFont)

    for index, calculation in ipairs(CALCULATIONS) do
        local bx = x + 24 + (index - 1) * (layout.operationWidth + layout.operationGap)
        local selected = builder.operation == index
        self.ui:rect(bx, layout.operationY, layout.operationWidth, layout.operationHeight, selected and "accent" or "surface", 6)
        self.ui:outline(bx, layout.operationY, layout.operationWidth, layout.operationHeight, selected and "accent" or "line", 6)
        self.ui:color(selected and "onAccent" or "text")
        love.graphics.setFont(self.ui.smallFont)
        love.graphics.printf(calculation.label, bx + 3, layout.operationY + 10, layout.operationWidth - 6, "center")
    end

    self:drawColumnSelector("PRIMEIRO VALOR", builder.leftColumn, x + 24, layout.leftY, width - 48, layout.selectorHeight)
    self:drawColumnSelector("SEGUNDO VALOR", builder.rightColumn, x + 24, layout.rightY, width - 48, layout.selectorHeight)

    self.ui:text("NOME DA COLUNA DE RESULTADO", x + 24, layout.nameY - 19, "muted", self.ui.smallFont)
    self.ui:rect(x + 24, layout.nameY, width - 48, layout.nameHeight, "surface", 6)
    self.ui:outline(x + 24, layout.nameY, width - 48, layout.nameHeight, builder.nameFocused and "accent" or "line", 6)
    local outputName = builder.outputName ~= "" and builder.outputName or "Ex.: Total"
    local outputColor = builder.outputName ~= "" and "text" or "muted"
    self.ui:text(outputName, x + 36, layout.nameY + 10, outputColor)
    if builder.nameFocused then
        local prefix = builder.outputName:sub(1, builder.nameCursor - 1)
        local caretX = x + 36 + self.ui.font:getWidth(prefix)
        self.ui:line(caretX, layout.nameY + 8, caretX, layout.nameY + 28, "accent", 1.5)
    end

    local leftName = self.columns[builder.leftColumn].name
    local rightName = self.columns[builder.rightColumn].name
    local outputPreview = builder.outputName ~= "" and builder.outputName or "Resultado"
    local descriptions = {
        "somar " .. leftName .. " com " .. rightName,
        "subtrair " .. rightName .. " de " .. leftName,
        "multiplicar " .. leftName .. " por " .. rightName,
        "dividir " .. leftName .. " por " .. rightName
    }
    self.ui:text("Em cada linha, " .. descriptions[builder.operation] .. " e guardar em " .. outputPreview .. ".", x + 24, layout.previewY, "accent", self.ui.smallFont)
    if builder.error then
        self.ui:text(builder.error, x + 24, layout.previewY + 18, "danger", self.ui.smallFont)
    end

    self.ui:rect(x + 24, layout.cancelY, 92, 32, "surface", 6)
    self.ui:outline(x + 24, layout.cancelY, 92, 32, "line", 6)
    self.ui:text("Cancelar", x + 43, layout.cancelY + 9, "text", self.ui.smallFont)
    self.ui:rect(x + width - 164, layout.createY, 140, 32, "accent", 6)
    self.ui:color("onAccent")
    love.graphics.setFont(self.ui.smallFont)
    love.graphics.printf("Criar coluna", x + width - 158, layout.createY + 9, 128, "center")
end

function Grid:drawColumnSelector(label, selectedColumn, x, y, width, height)
    self.ui:text(label, x, y - 18, "muted", self.ui.smallFont)
    self.ui:rect(x, y, width, height, "surface", 6)
    self.ui:outline(x, y, width, height, "line", 6)
    self.ui:rect(x + 4, y + 4, 30, height - 8, "surfaceAlt", 4)
    self.ui:rect(x + width - 34, y + 4, 30, height - 8, "surfaceAlt", 4)
    self.ui:text("<", x + 14, y + 10, "accent", self.ui.boldFont)
    self.ui:text(">", x + width - 23, y + 10, "accent", self.ui.boldFont)
    self.ui:text(self.columns[selectedColumn].name, x + 48, y + 10, "text", self.ui.boldFont)
end

function Grid:openCalculationBuilder()
    if self.editing and not self:finishEditing() then
        return false
    end
    if self.headerEditing and not self:finishHeaderEditing() then
        return false
    end
    local leftColumn = self.selectedColumn
    self.calculationBuilder = {
        operation = 1,
        leftColumn = leftColumn,
        rightColumn = (leftColumn % #self.columns) + 1,
        outputName = "",
        nameCursor = 1,
        nameFocused = true
    }
    love.keyboard.setTextInput(true)
    return true
end

function Grid:cycleCalculationColumn(key, direction)
    local builder = self.calculationBuilder
    local column = builder[key]
    builder[key] = ((column - 1 + direction) % #self.columns) + 1
end

function Grid:createCalculation()
    local builder = self.calculationBuilder
    local left = self.columns[builder.leftColumn]
    local right = self.columns[builder.rightColumn]
    local name = builder.outputName:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        name = "Resultado"
    end
    if builder.leftColumn == builder.rightColumn then
        builder.error = "Escolha duas colunas diferentes."
        return false
    end

    self:recordUndo()
    local newIndex = #self.columns + 1
    self.columns[newIndex] = {
        name = name,
        width = 180,
        type = "numero",
        calculation = {
            operation = builder.operation,
            leftColumn = builder.leftColumn,
            rightColumn = builder.rightColumn
        }
    }
    self:recalculateCalculations()
    self:refreshVisibleRows()
    self.selectedColumn = newIndex
    self:keepSelectionVisible()
    local descriptions = {
        "somar " .. left.name .. " com " .. right.name,
        "subtrair " .. right.name .. " de " .. left.name,
        "multiplicar " .. left.name .. " por " .. right.name,
        "dividir " .. left.name .. " por " .. right.name
    }
    self.calculationMessage = name .. ": Plany vai " .. descriptions[builder.operation] .. "."
    self.calculationBuilder = nil
    love.keyboard.setTextInput(false)
    return true
end

function Grid:recalculateCalculations()
    self:invalidateProgressCache()
    for columnIndex, column in ipairs(self.columns) do
        local calculation = column.calculation
        if calculation then
            for rowIndex, row in ipairs(self.rows) do
                local left = parseNumber(row[calculation.leftColumn])
                local right = parseNumber(row[calculation.rightColumn])
                local result
                if left and right then
                    if calculation.operation == 1 then
                        result = left + right
                    elseif calculation.operation == 2 then
                        result = left - right
                    elseif calculation.operation == 3 then
                        result = left * right
                    elseif calculation.operation == 4 and right ~= 0 then
                        result = left / right
                    end
                end
                result = result or ""
                if row[columnIndex] ~= result then
                    row = copyRow(row)
                    row[columnIndex] = result
                    self.rows[rowIndex] = row
                end
            end
        end
    end
end

function Grid:obsoleteCalculationMousepressed(x, y, button)
    if button ~= 1 then return true end
    local builder = self.calculationBuilder
    local layout = self:calculationLayout()
    local panelX, panelY, width = layout.x, layout.y, layout.width

    if x >= panelX + 24 and x <= panelX + 116 and y >= layout.cancelY and y <= layout.cancelY + 32 then
        self.calculationBuilder = nil
        love.keyboard.setTextInput(false)
        return true
    end

    function Grid:obsoleteMousepressed(x, y, button)
        if self.calculationBuilder then
            return self:calculationMousepressed(x, y, button)
        end
        if self.headerEditing and not self:finishHeaderEditing() then
            return true
        end
        if self.summaryMenu then
            self.summaryMenu = nil
            return true
        end
        if button == 1 and y < TOPBAR_HEIGHT and x >= love.graphics.getWidth() - 172 then
            self:openCalculationBuilder()
            return true
        end
        if self.contextMenu then
            local menu = self.contextMenu
            local items = self:contextMenuItems(menu.column)
            local menuX, menuY = menu.drawX or menu.x, menu.drawY or menu.y
            if button == 1 and x >= menuX and x <= menuX + 214 and y >= menuY and y <= menuY + #items * 34 then
                local item = items[math.floor((y - menuY) / 34) + 1]
                self.contextMenu = nil
                if item then
                    if item.action == "type" then
                        self:setColumnType(menu.column, item.type)
                    elseif item.action == "currency" then
                        local column = self.columns[menu.column]
                        column.format = column.format == "moeda" and nil or "moeda"
                    elseif item.action == "calculation" then
                        self.selectedColumn = menu.column
                        self:openCalculationBuilder()
                    end
                end
            else
                self.contextMenu = nil
            end
            return true
        end

        local view = self:getViewport()
        if button == 2 and y >= TOPBAR_HEIGHT and y < HEADER_HEIGHT and x >= view.contentX then
            local columnIndex = self:columnAt(x)
            if columnIndex then
                self.contextMenu = {x = x, y = HEADER_HEIGHT, column = columnIndex}
                return true
            end
        end

        if self.dragColumn then
            return true
        end
        if button == 1 and y >= TOPBAR_HEIGHT and y < HEADER_HEIGHT and x >= view.contentX then
            local columnIndex, onEdge = self:columnAt(x)
            if columnIndex then
                local _, columnRight = self:columnBounds(columnIndex)
                if x >= columnRight - 34 and x <= columnRight then
                    self.contextMenu = {x = x - 24, y = HEADER_HEIGHT, column = columnIndex}
                    return true
                end
            end
            if columnIndex and onEdge then
                self.dragColumn = {index = columnIndex, startX = x, startWidth = self.columns[columnIndex].width}
                return true
            end
            if columnIndex then
                local now = love.timer.getTime()
                local isDouble = self.lastHeaderClick
                    and self.lastHeaderClick.column == columnIndex
                    and now - self.lastHeaderClick.time < 0.35
                self.lastHeaderClick = {column = columnIndex, time = now}
                if isDouble then
                    if self.editing and not self:finishEditing() then
                        return true
                    end
                    local column = self.columns[columnIndex]
                    self.headerEditing = {
                        column = columnIndex,
                        value = column.name,
                        cursor = #column.name + 1
                    }
                    love.keyboard.setTextInput(true)
                end
                return true
            end
        end

        if button == 1 and #self.rows == 0 then
            local centerX = view.contentX + view.contentWidth / 2
            local centerY = HEADER_HEIGHT + view.contentHeight / 2
            if x >= centerX - 83 and x <= centerX + 83 and y >= centerY + 56 and y <= centerY + 94 then
                self:addRow()
                return true
            end
        end

        if button == 1 then
            local rowIndex, columnIndex = self:cellAt(x, y)
            if rowIndex then
                if self.editing and not self:finishEditing() then
                    return true
                end
                self.editError = nil
                self.selectedRow, self.selectedColumn = rowIndex, columnIndex
                local column = self.columns[columnIndex]
                if column.calculation then
                    return true
                end
                if column.type == "checkbox" then
                    self.rows[rowIndex][columnIndex] = self.rows[rowIndex][columnIndex] ~= true
                    self:refreshVisibleRows()
                    return true
                end
                local now = love.timer.getTime()
                local isDouble = self.lastClick
                    and self.lastClick.row == rowIndex
                    and self.lastClick.column == columnIndex
                    and now - self.lastClick.time < 0.35
                self.lastClick = {row = rowIndex, column = columnIndex, time = now}
                if isDouble then
                    self:startEditing()
                else
                    self.editing = nil
                    love.keyboard.setTextInput(false)
                end
                return true
            end
        end
    end
    if x >= panelX + width - 164 and x <= panelX + width - 24 and y >= layout.createY and y <= layout.createY + 32 then
        self:createCalculation()
        return true
    end
    if y >= layout.operationY and y <= layout.operationY + layout.operationHeight then
        for index = 1, #CALCULATIONS do
            local bx = panelX + 24 + (index - 1) * (layout.operationWidth + layout.operationGap)
            if x >= bx and x <= bx + layout.operationWidth then
                builder.operation = index
                builder.error = nil
                return true
            end
        end
    end
    if x >= panelX + 24 and x <= panelX + width - 24 then
        if y >= layout.leftY and y <= layout.leftY + layout.selectorHeight then
            if x <= panelX + 64 then
                self:cycleCalculationColumn("leftColumn", -1)
            elseif x >= panelX + width - 58 then
                self:cycleCalculationColumn("leftColumn", 1)
            end
            builder.error = nil
            return true
        elseif y >= layout.rightY and y <= layout.rightY + layout.selectorHeight then
            if x <= panelX + 64 then
                self:cycleCalculationColumn("rightColumn", -1)
            elseif x >= panelX + width - 58 then
                self:cycleCalculationColumn("rightColumn", 1)
            end
            builder.error = nil
            return true
        elseif y >= layout.nameY and y <= layout.nameY + layout.nameHeight then
            builder.nameFocused = true
            builder.nameCursor = #builder.outputName + 1
            return true
        end
    end
    return true
end

function Grid:drawContextMenu()
    local menu = self.contextMenu
    if not menu then
        return
    end
    local items = self:contextMenuItems(menu.column)
    local x, y, width, rowHeight = menu.x, menu.y, 214, 34
    local screenWidth, screenHeight = love.graphics.getDimensions()
    local height = #items * rowHeight
    x = math.max(4, math.min(x, screenWidth - width - 4))
    y = math.max(4, math.min(y, screenHeight - height - 4))
    menu.drawX, menu.drawY = x, y
    self.ui:rect(x + 2, y + 3, width, height, "sidebar", 7)
    self.ui:rect(x, y, width, height, "background", 7)
    self.ui:outline(x, y, width, height, "line", 7)
    for index, item in ipairs(items) do
        local itemY = y + (index - 1) * rowHeight
        if item.selected then
            self.ui:rect(x + 4, itemY + 2, width - 8, rowHeight - 4, "accentSoft", 4)
        end
        self.ui:text(item.label, x + 14, itemY + 10, item.disabled and "muted" or "text", self.ui.smallFont)
    end
end

function Grid:contextMenuItems(columnIndex)
    local column = self.columns[columnIndex]
    if not column then
        return {}
    end
    local items = {}
    for _, kind in ipairs(COLUMN_TYPES) do
        local label = TYPE_LABELS[kind]
        if column.calculation then
            label = kind == "numero" and "Fixar resultado como número" or ("Converter resultado para " .. label)
        end
        items[#items + 1] = {
            label = label,
            action = "type",
            type = kind,
            selected = column.type == kind and (not column.calculation or kind == "numero")
        }
    end
    if column.type == "numero" then
        items[#items + 1] = {
            label = column.format == "moeda" and "Usar formato numérico" or "Formatar como moeda (R$)",
            action = "currency",
            selected = column.format == "moeda"
        }
        items[#items + 1] = {
            label = column.progress and "Ocultar barra de progresso" or "Mostrar barra de progresso",
            action = "progress",
            selected = column.progress
        }
    end
    if not column.calculation then
        items[#items + 1] = {label = "Criar cálculo...", action = "calculation"}
    end
    items[#items + 1] = {
        label = #self.columns == 1 and "Mantenha ao menos uma coluna" or "Excluir coluna",
        action = "deleteColumn",
        disabled = #self.columns == 1
    }
    return items
end

function Grid:setColumnType(columnIndex, kind)
    local column = self.columns[columnIndex]
    if not column or (column.type == kind and not column.calculation) then
        return false
    end
    self:recordUndo()
    column.calculation = nil
    column.type = kind
    if kind ~= "numero" then
        column.format = nil
        column.progress = nil
    else
        for rowIndex, row in ipairs(self.rows) do
            row = copyRow(row)
            local number = parseNumber(row[columnIndex])
            if number then
                row[columnIndex] = number
            end
            self.rows[rowIndex] = row
        end
    end
    if kind == "checkbox" then
        for rowIndex, row in ipairs(self.rows) do
            row = copyRow(row)
            local value = row[columnIndex]
            local number = parseNumber(value)
            row[columnIndex] = value == true or value == "true" or (number ~= nil and number ~= 0)
            self.rows[rowIndex] = row
        end
    elseif kind == "texto" or kind == "status" then
        for rowIndex, row in ipairs(self.rows) do
            row = copyRow(row)
            if type(row[columnIndex]) == "number" then
                row[columnIndex] = tostring(row[columnIndex])
            end
            self.rows[rowIndex] = row
        end
    end
    self:recalculateCalculations()
    self:refreshVisibleRows()
    return true
end

function Grid:columnBounds(columnIndex)
    local x = self:getViewport().contentX - self.scrollX
    for index = 1, columnIndex - 1 do
        x = x + self.columns[index].width
    end
    return x, x + self.columns[columnIndex].width
end

function Grid:columnAt(x)
    local startX = self:getViewport().contentX - self.scrollX
    for index, column in ipairs(self.columns) do
        local edge = startX + column.width
        if math.abs(edge - x) <= 6 then
            return index, true
        end
        if x >= startX and x < edge then
            return index, false
        end
        startX = edge
    end
end

function Grid:cellAt(x, y)
    local view = self:getViewport()
    if x < view.contentX or x >= view.width or y < HEADER_HEIGHT or y >= view.footerY then
        return nil
    end
    local visibleIndex = math.floor((y - HEADER_HEIGHT + self.scrollY) / ROW_HEIGHT) + 1
    local rowIndex = self.visibleRows[visibleIndex]
    local columnIndex = self:columnAt(x)
    if rowIndex and columnIndex then
        return rowIndex, columnIndex
    end
end

function Grid:obsoleteGridMousepressed(x, y, button)
    if self.headerEditing and not self:finishHeaderEditing() then
        return true
    end
    if self.summaryMenu then
        local menu = self.summaryMenu
        local options = self:summaryOptions(self.columns[menu.column])
        local menuX, menuY = menu.drawX or menu.x, menu.drawY or menu.y - #options * 30
        if button == 1 and x >= menuX and x <= menuX + 150 and y >= menuY and y <= menuY + #options * 30 then
            local option = options[math.floor((y - menuY) / 30) + 1]
            if option then
                self.columns[menu.column].summary = option
            end
            self.summaryMenu = nil
            return true
        end
        self.summaryMenu = nil
    end

    if self.contextMenu then
        local menu = self.contextMenu
        local menuX, menuY = menu.drawX or menu.x, menu.drawY or menu.y
        if button == 1 and x >= menuX and x <= menuX + 172 and y >= menuY and y <= menuY + #COLUMN_TYPES * 34 then
            local kindIndex = math.floor((y - menuY) / 34) + 1
            local column = self.columns[menu.column]
            column.type = COLUMN_TYPES[kindIndex]
            column.summary = column.type == "numero" and "Soma"
                or column.type == "checkbox" and "Marcados"
                or "Contagem"
            self.contextMenu = nil
            self.editError = nil
            self:refreshVisibleRows()
        else
            self.contextMenu = nil
        end
        return true
    end

    local view = self:getViewport()
    if button == 2 and y >= TOPBAR_HEIGHT and y < HEADER_HEIGHT and x >= view.contentX then
        local columnIndex = self:columnAt(x)
        if columnIndex then
            self.contextMenu = {x = x, y = HEADER_HEIGHT, column = columnIndex}
            return true
        end
    end

    if button == 1 and y >= view.footerY and y < view.height and x >= view.contentX then
        local columnIndex = self:columnAt(x)
        if columnIndex then
            self.summaryMenu = {x = x, y = view.footerY, column = columnIndex}
            return true
        end
        return true
    end

    if self.dragColumn then
        return true
    end
    if button == 1 and y >= TOPBAR_HEIGHT and y < HEADER_HEIGHT and x >= view.contentX then
        local columnIndex, onEdge = self:columnAt(x)
        if columnIndex and onEdge then
            self.dragColumn = {index = columnIndex, startX = x, startWidth = self.columns[columnIndex].width}
            return true
        end
        if columnIndex then
            local now = love.timer.getTime()
            local isDouble = self.lastHeaderClick
                and self.lastHeaderClick.column == columnIndex
                and now - self.lastHeaderClick.time < 0.35
            self.lastHeaderClick = {column = columnIndex, time = now}
            if isDouble then
                if self.editing and not self:finishEditing() then
                    return true
                end
                local column = self.columns[columnIndex]
                self.headerEditing = {
                    column = columnIndex,
                    value = column.name,
                    cursor = #column.name + 1
                }
                love.keyboard.setTextInput(true)
            end
            return true
        end
    end

    if button == 1 and #self.rows == 0 then
        local centerX = view.contentX + view.contentWidth / 2
        local centerY = HEADER_HEIGHT + view.contentHeight / 2
        if x >= centerX - 83 and x <= centerX + 83 and y >= centerY + 56 and y <= centerY + 94 then
            self:addRow()
            return true
        end
    end

    if button == 1 then
        local rowIndex, columnIndex = self:cellAt(x, y)
        if rowIndex then
            if self.editing and not self:finishEditing() then
                return true
            end
            self.editError = nil
            self.selectedRow, self.selectedColumn = rowIndex, columnIndex
            local column = self.columns[columnIndex]
            if column.type == "checkbox" then
                self.rows[rowIndex][columnIndex] = self.rows[rowIndex][columnIndex] ~= true
                self:refreshVisibleRows()
                return true
            end
            local now = love.timer.getTime()
            local isDouble = self.lastClick
                and self.lastClick.row == rowIndex
                and self.lastClick.column == columnIndex
                and now - self.lastClick.time < 0.35
            self.lastClick = {row = rowIndex, column = columnIndex, time = now}
            if isDouble then
                self:startEditing()
            else
                self.editing = nil
                love.keyboard.setTextInput(false)
            end
            return true
        end
    end
end

function Grid:mousereleased(_, _, button)
    if button == 1 then
        self.dragColumn = nil
    end
end

function Grid:mousemoved(x, y)
    self.mouseX, self.mouseY = x, y
    if self.dragColumn then
        local column = self.columns[self.dragColumn.index]
        column.width = math.max(80, self.dragColumn.startWidth + x - self.dragColumn.startX)
        self:clampScroll()
    end
end

function Grid:wheelmoved(x, y)
    if self.calculationBuilder then
        return
    end
    if love.keyboard.isDown("lshift", "rshift") then
        self.scrollX = self.scrollX - y * ROW_HEIGHT
    else
        self.scrollY = self.scrollY - y * ROW_HEIGHT
        if x ~= 0 then
            self.scrollX = self.scrollX + x * 50
        end
    end
    self:clampScroll()
end

function Grid:startEditing()
    local row = self.rows[self.selectedRow]
    local column = self.columns[self.selectedColumn]
    if not row or not column or column.type == "checkbox" or column.calculation then
        return
    end
    self.editing = {
        row = self.selectedRow,
        column = self.selectedColumn,
        value = tostring(row[self.selectedColumn] or ""),
        cursor = #tostring(row[self.selectedColumn] or "") + 1,
        offset = 0
    }
    self.editError = nil
    love.keyboard.setTextInput(true)
end

function Grid:beginTyping(text)
    if not self.rows[self.selectedRow] then
        return false
    end
    if self.columns[self.selectedColumn].calculation then
        return false
    end
    if self.columns[self.selectedColumn].type == "checkbox" then
        self:toggleCheckbox(self.selectedRow, self.selectedColumn)
        return true
    end
    self:startEditing()
    if self.editing then
        self.editing.value = ""
        self.editing.cursor = 1
        self.editing.offset = 0
        self:textinput(text)
    end
    return true
end

function Grid:finishEditing()
    if not self.editing then
        return true
    end

    local editing = self.editing
    local column = self.columns[editing.column]
    local value = editing.value
    if column.type == "numero" and value ~= "" then
        local number = parseNumber(value)
        if number then
            value = number
        end
    end
    local row = self.rows[editing.row]
    if row and row[editing.column] ~= value then
        self:recordUndo()
        row = copyRow(row)
        row[editing.column] = value
        self.rows[editing.row] = row
    end
    self.editing = nil
    self.editError = nil
    love.keyboard.setTextInput(false)
    self:recalculateCalculations()
    self:refreshVisibleRows()
    return true
end

function Grid:finishHeaderEditing()
    if not self.headerEditing then
        return true
    end
    local name = self.headerEditing.value:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        return false
    end
    local column = self.columns[self.headerEditing.column]
    if column and column.name ~= name then
        self:recordUndo()
        column.name = name
    end
    self.headerEditing = nil
    love.keyboard.setTextInput(false)
    return true
end

function Grid:textinput(text)
    if self.calculationBuilder then
        local builder = self.calculationBuilder
        local before = builder.outputName:sub(1, builder.nameCursor - 1)
        local after = builder.outputName:sub(builder.nameCursor)
        builder.outputName = before .. text .. after
        builder.nameCursor = builder.nameCursor + #text
        builder.nameFocused = true
        builder.error = nil
        return
    end
    if self.headerEditing then
        local editing = self.headerEditing
        local before = editing.value:sub(1, editing.cursor - 1)
        local after = editing.value:sub(editing.cursor)
        editing.value = before .. text .. after
        editing.cursor = editing.cursor + #text
        return
    end
    if not self.editing then
        self:beginTyping(text)
        return
    end
    local editing = self.editing
    local before = editing.value:sub(1, editing.cursor - 1)
    local after = editing.value:sub(editing.cursor)
    editing.value = before .. text .. after
    editing.cursor = editing.cursor + #text
    editing.offset = math.max(0, self.ui.font:getWidth(editing.value) - self.columns[editing.column].width + 30)
    self.editError = nil
end

function Grid:moveSelection(rowDelta, columnDelta)
    local visiblePosition = 1
    for index, rowIndex in ipairs(self.visibleRows) do
        if rowIndex == self.selectedRow then
            visiblePosition = index
            break
        end
    end
    visiblePosition = math.max(1, math.min(#self.visibleRows, visiblePosition + rowDelta))
    self.selectedRow = self.visibleRows[visiblePosition] or self.selectedRow
    self.selectedColumn = math.max(1, math.min(#self.columns, self.selectedColumn + columnDelta))
    self:keepSelectionVisible()
end

function Grid:keepSelectionVisible()
    local view = self:getViewport()
    local visiblePosition = 1
    for index, rowIndex in ipairs(self.visibleRows) do
        if rowIndex == self.selectedRow then
            visiblePosition = index
            break
        end
    end
    local y = (visiblePosition - 1) * ROW_HEIGHT
    if y < self.scrollY then
        self.scrollY = y
    elseif y + ROW_HEIGHT > self.scrollY + view.contentHeight then
        self.scrollY = y + ROW_HEIGHT - view.contentHeight
    end
    local x = 0
    for index = 1, self.selectedColumn - 1 do
        x = x + self.columns[index].width
    end
    local colWidth = self.columns[self.selectedColumn].width
    if x < self.scrollX then
        self.scrollX = x
    elseif x + colWidth > self.scrollX + view.contentWidth then
        self.scrollX = x + colWidth - view.contentWidth
    end
    self:clampScroll()
end

function Grid:keypressed(key)
    if self.calculationBuilder then
        local builder = self.calculationBuilder
        if key == "escape" then
            self.calculationBuilder = nil
            love.keyboard.setTextInput(false)
        elseif key == "return" or key == "kpenter" then
            self:createCalculation()
        elseif key == "backspace" and builder.nameCursor > 1 then
            local startIndex = utf8.offset(builder.outputName, -1, builder.nameCursor)
            if startIndex then
                builder.outputName = builder.outputName:sub(1, startIndex - 1) .. builder.outputName:sub(builder.nameCursor)
                builder.nameCursor = startIndex
            end
        elseif key == "left" then
            local previous = utf8.offset(builder.outputName, -1, builder.nameCursor)
            if previous then builder.nameCursor = previous end
        elseif key == "right" and builder.nameCursor <= #builder.outputName then
            builder.nameCursor = utf8.offset(builder.outputName, 2, builder.nameCursor) or (#builder.outputName + 1)
        elseif key == "a" and love.keyboard.isDown("lctrl", "rctrl") then
            builder.outputName, builder.nameCursor = "", 1
        end
        return
    end
    if love.keyboard.isDown("lctrl", "rctrl") and (key == "z" or key == "y") then
        if self.editing then
            self:finishEditing()
        end
        if self.headerEditing then
            self:finishHeaderEditing()
        end
        self.contextMenu = nil
        if key == "z" then
            self:undo()
        else
            self:redo()
        end
        return
    end
    if self.contextMenu then
        if key == "escape" then
            self.contextMenu = nil
        end
        return
    end
    if self.headerEditing then
        if key == "return" or key == "kpenter" then
            self:finishHeaderEditing()
        elseif key == "escape" then
            self.headerEditing = nil
            love.keyboard.setTextInput(false)
        elseif key == "backspace" and self.headerEditing.cursor > 1 then
            local editing = self.headerEditing
            local startIndex = utf8.offset(editing.value, -1, editing.cursor)
            if startIndex then
                editing.value = editing.value:sub(1, startIndex - 1) .. editing.value:sub(editing.cursor)
                editing.cursor = startIndex
            end
        elseif key == "left" then
            local previous = utf8.offset(self.headerEditing.value, -1, self.headerEditing.cursor)
            if previous then self.headerEditing.cursor = previous end
        elseif key == "right" and self.headerEditing.cursor <= #self.headerEditing.value then
            self.headerEditing.cursor = utf8.offset(self.headerEditing.value, 2, self.headerEditing.cursor) or (#self.headerEditing.value + 1)
        end
        return
    end
    if self.editing then
        if key == "return" or key == "kpenter" then
            self:finishEditing()
        elseif key == "escape" then
            self.editing = nil
            self.editError = nil
            love.keyboard.setTextInput(false)
        elseif key == "backspace" then
            local editing = self.editing
            if editing.cursor > 1 then
                local startIndex = utf8.offset(editing.value, -1, editing.cursor)
                if startIndex then
                    editing.value = editing.value:sub(1, startIndex - 1) .. editing.value:sub(editing.cursor)
                    editing.cursor = startIndex
                    editing.offset = math.max(0, self.ui.font:getWidth(editing.value) - self.columns[editing.column].width + 30)
                end
            end
            self.editError = nil
        elseif key == "left" then
            local previous = utf8.offset(self.editing.value, -1, self.editing.cursor)
            if previous then
                self.editing.cursor = previous
            end
        elseif key == "right" then
            if self.editing.cursor <= #self.editing.value then
                self.editing.cursor = utf8.offset(self.editing.value, 2, self.editing.cursor) or (#self.editing.value + 1)
            end
        elseif key == "tab" then
            if self:finishEditing() then
                self:moveSelection(0, love.keyboard.isDown("lshift", "rshift") and -1 or 1)
            end
        end
        return
    end

    if key == "return" or key == "kpenter" then
        if self.columns[self.selectedColumn].type == "checkbox" then
            self:toggleCheckbox(self.selectedRow, self.selectedColumn)
        else
            self:startEditing()
        end
    elseif key == "tab" then
        self:moveSelection(0, love.keyboard.isDown("lshift", "rshift") and -1 or 1)
    elseif key == "up" then
        self:moveSelection(-1, 0)
    elseif key == "down" then
        self:moveSelection(1, 0)
    elseif key == "left" then
        self:moveSelection(0, -1)
    elseif key == "right" then
        self:moveSelection(0, 1)
    end
end

function Grid:addRow()
    self:recordUndo()
    local row = {}
    for index, column in ipairs(self.columns) do
        if column.type == "checkbox" then
            row[index] = false
        else
            row[index] = ""
        end
    end
    self.rows[#self.rows + 1] = row
    self:recalculateCalculations()
    self.view, self.checkedOnly, self.filterText = "Todos", false, ""
    self:refreshVisibleRows()
    self.selectedRow, self.selectedColumn = #self.rows, 1
    self:keepSelectionVisible()
    self:startEditing()
end

function Grid:addColumn()
    self:recordUndo()
    local index = #self.columns + 1
    self.columns[index] = {name = "Coluna " .. index, width = 150, type = "texto", summary = "Contagem"}
    for rowIndex, row in ipairs(self.rows) do
        row = copyRow(row)
        row[index] = ""
        self.rows[rowIndex] = row
    end
    self.selectedColumn = index
    self:keepSelectionVisible()
end

function Grid:deleteRow(rowIndex)
    if not self.rows[rowIndex] then
        return false
    end
    self:recordUndo()
    table.remove(self.rows, rowIndex)
    if self.selectedRow == rowIndex then
        self.selectedRow = math.min(rowIndex, math.max(1, #self.rows))
    elseif self.selectedRow > rowIndex then
        self.selectedRow = self.selectedRow - 1
    end
    self.editing = nil
    self:recalculateCalculations()
    self:refreshVisibleRows()
    self:keepSelectionVisible()
    return true
end

function Grid:deleteColumn(columnIndex)
    if #self.columns <= 1 or not self.columns[columnIndex] then
        return false
    end
    self:recordUndo()
    table.remove(self.columns, columnIndex)
    for rowIndex, row in ipairs(self.rows) do
        row = copyRow(row)
        table.remove(row, columnIndex)
        self.rows[rowIndex] = row
    end
    for _, column in ipairs(self.columns) do
        local calculation = column.calculation
        if calculation then
            if calculation.leftColumn == columnIndex or calculation.rightColumn == columnIndex then
                column.calculation = nil
            else
                if calculation.leftColumn > columnIndex then
                    calculation.leftColumn = calculation.leftColumn - 1
                end
                if calculation.rightColumn > columnIndex then
                    calculation.rightColumn = calculation.rightColumn - 1
                end
            end
        end
    end
    if self.selectedColumn == columnIndex then
        self.selectedColumn = math.min(columnIndex, #self.columns)
    elseif self.selectedColumn > columnIndex then
        self.selectedColumn = self.selectedColumn - 1
    end
    if self.sortColumn == columnIndex then
        self.sortColumn, self.sortDirection = nil, nil
    elseif self.sortColumn and self.sortColumn > columnIndex then
        self.sortColumn = self.sortColumn - 1
    end
    self.editing = nil
    self:recalculateCalculations()
    self:refreshVisibleRows()
    self:keepSelectionVisible()
    return true
end

function Grid:sortByColumn(columnIndex)
    local column = self.columns[columnIndex]
    if not column then
        return false
    end
    local direction = self.sortColumn == columnIndex and self.sortDirection == "asc" and "desc" or "asc"
    local selectedRow = self.rows[self.selectedRow]
    self:recordUndo()
    local decorated = {}
    for index, row in ipairs(self.rows) do
        decorated[index] = {row = row, originalIndex = index}
    end
    table.sort(decorated, function(left, right)
        local a, b = left.row[columnIndex], right.row[columnIndex]
        local aEmpty = a == nil or a == ""
        local bEmpty = b == nil or b == ""
        if aEmpty ~= bEmpty then
            return not aEmpty
        end

        local less, equal
        if column.type == "checkbox" then
            local aChecked, bChecked = a == true, b == true
            less = aChecked ~= bChecked and not aChecked
            equal = aChecked == bChecked
        elseif column.type == "numero" then
            local aNumber, bNumber = parseNumber(a), parseNumber(b)
            if aNumber and bNumber then
                less, equal = aNumber < bNumber, aNumber == bNumber
            elseif aNumber ~= nil or bNumber ~= nil then
                less, equal = aNumber ~= nil, false
            else
                local aText = string.lower(tostring(a or ""))
                local bText = string.lower(tostring(b or ""))
                less, equal = aText < bText, aText == bText
            end
        else
            local aText = string.lower(tostring(a or ""))
            local bText = string.lower(tostring(b or ""))
            less, equal = aText < bText, aText == bText
        end
        if equal then
            return left.originalIndex < right.originalIndex
        end
        if direction == "asc" then
            return less
        end
        return not less
    end)
    self.rows = {}
    self.selectedRow = 1
    for index, item in ipairs(decorated) do
        self.rows[index] = item.row
        if item.row == selectedRow then
            self.selectedRow = index
        end
    end
    self.sortColumn = columnIndex
    self.sortDirection = direction
    self:refreshVisibleRows()
    self:keepSelectionVisible()
    return true
end

function Grid:setView(viewName)
    self.view = viewName
    self:refreshVisibleRows()
end

function Grid:toggleCheckedOnly()
    self.checkedOnly = not self.checkedOnly
    self:refreshVisibleRows()
end

function Grid:clearFilters()
    self.view = "Todos"
    self.checkedOnly = false
    self.filterText = ""
    self:refreshVisibleRows()
end

function Grid:calculationMousepressed(x, y, button)
    if button ~= 1 then return true end
    local builder = self.calculationBuilder
    local layout = self:calculationLayout()
    local panelX, width = layout.x, layout.width

    if x >= panelX + 24 and x <= panelX + 116 and y >= layout.cancelY and y <= layout.cancelY + 32 then
        self.calculationBuilder = nil
        love.keyboard.setTextInput(false)
        return true
    end
    if x >= panelX + width - 164 and x <= panelX + width - 24 and y >= layout.createY and y <= layout.createY + 32 then
        self:createCalculation()
        return true
    end
    if y >= layout.operationY and y <= layout.operationY + layout.operationHeight then
        for index = 1, #CALCULATIONS do
            local bx = panelX + 24 + (index - 1) * (layout.operationWidth + layout.operationGap)
            if x >= bx and x <= bx + layout.operationWidth then
                builder.operation = index
                return true
            end
        end
    end
    if x >= panelX + 24 and x <= panelX + width - 24 then
        if y >= layout.leftY and y <= layout.leftY + layout.selectorHeight then
            if x <= panelX + 64 then
                self:cycleCalculationColumn("leftColumn", -1)
            elseif x >= panelX + width - 58 then
                self:cycleCalculationColumn("leftColumn", 1)
            end
            return true
        elseif y >= layout.rightY and y <= layout.rightY + layout.selectorHeight then
            if x <= panelX + 64 then
                self:cycleCalculationColumn("rightColumn", -1)
            elseif x >= panelX + width - 58 then
                self:cycleCalculationColumn("rightColumn", 1)
            end
            return true
        elseif y >= layout.nameY and y <= layout.nameY + layout.nameHeight then
            builder.nameFocused = true
            builder.nameCursor = #builder.outputName + 1
            return true
        end
    end
    return true
end

function Grid:mousepressed(x, y, button)
    if self.calculationBuilder then
        return self:calculationMousepressed(x, y, button)
    end
    if self.headerEditing and not self:finishHeaderEditing() then
        return true
    end
    if button == 1 and y < TOPBAR_HEIGHT and x >= love.graphics.getWidth() - 172 then
        self:openCalculationBuilder()
        return true
    end
    if self.contextMenu then
        local menu = self.contextMenu
        local items = self:contextMenuItems(menu.column)
        local menuX, menuY = menu.drawX or menu.x, menu.drawY or menu.y
        if button == 1 and x >= menuX and x <= menuX + 214 and y >= menuY and y <= menuY + #items * 34 then
            local item = items[math.floor((y - menuY) / 34) + 1]
            self.contextMenu = nil
            if item and not item.disabled then
                if self.editing then
                    self:finishEditing()
                end
                if item.action == "type" then
                    self:setColumnType(menu.column, item.type)
                elseif item.action == "currency" then
                    self:recordUndo()
                    local column = self.columns[menu.column]
                    column.format = column.format == "moeda" and nil or "moeda"
                elseif item.action == "progress" then
                    self:recordUndo()
                    local column = self.columns[menu.column]
                    column.progress = not column.progress
                    self:invalidateProgressCache()
                elseif item.action == "calculation" then
                    self.selectedColumn = menu.column
                    self:openCalculationBuilder()
                elseif item.action == "deleteColumn" then
                    self:deleteColumn(menu.column)
                end
            end
        else
            self.contextMenu = nil
        end
        return true
    end

    local view = self:getViewport()
    if button == 2 and y >= TOPBAR_HEIGHT and y < HEADER_HEIGHT and x >= view.contentX then
        local columnIndex = self:columnAt(x)
        if columnIndex then
            self.contextMenu = {x = x, y = HEADER_HEIGHT, column = columnIndex}
            return true
        end
    end
    if self.dragColumn then return true end

    if button == 1 and y >= TOPBAR_HEIGHT and y < HEADER_HEIGHT and x >= view.contentX then
        local columnIndex, onEdge = self:columnAt(x)
        if columnIndex then
            local _, columnRight = self:columnBounds(columnIndex)
            if x >= columnRight - 26 and x <= columnRight - 10 then
                self.contextMenu = {x = x - 24, y = HEADER_HEIGHT, column = columnIndex}
                return true
            end
        end
        if columnIndex and onEdge then
            self.dragColumn = {index = columnIndex, startX = x, startWidth = self.columns[columnIndex].width}
            return true
        end
        if columnIndex then
            if self.editing and not self:finishEditing() then
                return true
            end
            local now = love.timer.getTime()
            local isDouble = self.lastHeaderClick
                and self.lastHeaderClick.column == columnIndex
                and now - self.lastHeaderClick.time < 0.35
            self.lastHeaderClick = {column = columnIndex, time = now}
            self:sortByColumn(columnIndex)
            if isDouble then
                local column = self.columns[columnIndex]
                self.headerEditing = {column = columnIndex, value = column.name, cursor = #column.name + 1}
                love.keyboard.setTextInput(true)
            end
            return true
        end
    end

    if y >= HEADER_HEIGHT and y < view.footerY and x >= SIDEBAR_WIDTH and x < view.contentX then
        local visibleIndex = math.floor((y - HEADER_HEIGHT + self.scrollY) / ROW_HEIGHT) + 1
        local rowIndex = self.visibleRows[visibleIndex]
        local rowY = HEADER_HEIGHT + (visibleIndex - 1) * ROW_HEIGHT - self.scrollY
        if button == 1 and rowIndex and x >= SIDEBAR_WIDTH + 13 and x <= SIDEBAR_WIDTH + 35
            and y >= rowY + 9 and y <= rowY + 31 then
            if self.editing then
                self:finishEditing()
            end
            self:deleteRow(rowIndex)
        end
        return true
    end

    if button == 1 and #self.rows == 0 then
        local centerX = view.contentX + view.contentWidth / 2
        local centerY = HEADER_HEIGHT + view.contentHeight / 2
        if x >= centerX - 83 and x <= centerX + 83 and y >= centerY + 56 and y <= centerY + 94 then
            self:addRow()
            return true
        end
    end

    if button == 1 then
        local rowIndex, columnIndex = self:cellAt(x, y)
        if rowIndex then
            if self.editing and not self:finishEditing() then return true end
            self.editError = nil
            self.selectedRow, self.selectedColumn = rowIndex, columnIndex
            local column = self.columns[columnIndex]
            if column.calculation then return true end
            if column.type == "checkbox" then
                self:toggleCheckbox(rowIndex, columnIndex)
                return true
            end
            local now = love.timer.getTime()
            local isDouble = self.lastClick
                and self.lastClick.row == rowIndex
                and self.lastClick.column == columnIndex
                and now - self.lastClick.time < 0.35
            self.lastClick = {row = rowIndex, column = columnIndex, time = now}
            if isDouble then
                self:startEditing()
            else
                self.editing = nil
                love.keyboard.setTextInput(false)
            end
            return true
        end
    end
end

return Grid
