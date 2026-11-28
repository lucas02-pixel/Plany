local Sidebar = {}
Sidebar.__index = Sidebar
local Export = require("src.export")

local WIDTH = 60
local PANEL_WIDTH = 220
local ICONS = {
    {id = "views", label = "Visualizações", y = 82},
    {id = "filters", label = "Filtros", y = 138},
    {id = "add", label = "Adicionar", y = 194},
    {id = "settings", label = "Configurações", y = 250}
}

function Sidebar.new(ui, grid, onHome)
    return setmetatable({
        ui = ui,
        grid = grid,
        onHome = onHome,
        openPanel = nil,
        mouseX = -1,
        mouseY = -1
    }, Sidebar)
end

function Sidebar:isPanelOpen()
    return self.openPanel ~= nil
end

function Sidebar:closePanel()
    self.openPanel = nil
end

function Sidebar:iconAt(x, y)
    if x < 0 or x >= WIDTH then
        return nil
    end
    for _, icon in ipairs(ICONS) do
        if y >= icon.y and y < icon.y + 44 then
            return icon
        end
    end
end

function Sidebar:panelItems()
    if self.openPanel == "views" then
        return {
            {label = "Todos os registros", action = "view", value = "Todos"},
            {label = "Em andamento", action = "view", value = "Em andamento"},
            {label = "Concluídos", action = "view", value = "Concluídos"}
        }
    elseif self.openPanel == "filters" then
        return {
            {label = "Somente marcados", action = "checked", selected = self.grid.checkedOnly},
            {label = "Limpar filtros", action = "clear"}
        }
    elseif self.openPanel == "add" then
        return {
            {label = "Nova linha", action = "addRow"},
            {label = "Nova coluna", action = "addColumn"},
            {label = "Criar cálculo", action = "calculation"},
            {label = "Exportar Excel (.xlsx)", action = "exportXlsx"},
            {label = "Exportar arquivo .plany", action = "exportPlany"},
            {label = "Abrir pasta de exportação", action = "openExports"}
        }
    elseif self.openPanel == "settings" then
        return {
            {label = self.ui.themeName == "light" and "Tema escuro" or "Tema claro", action = "theme"}
        }
    end
    return {}
end

function Sidebar:panelBounds()
    local items = self:panelItems()
    local panelHeight = 72 + #items * 40 + 16
    if self.grid.exportMessage then
        panelHeight = panelHeight + 76
    end
    local _, screenHeight = love.graphics.getDimensions()
    return WIDTH, 12, PANEL_WIDTH, math.min(panelHeight, screenHeight - 24)
end

function Sidebar:mousepressed(x, y, button)
    if self.grid.calculationBuilder and x < WIDTH then
        return true
    end
    if button ~= 1 then
        return x < WIDTH or (self.openPanel and x >= WIDTH and x < WIDTH + PANEL_WIDTH) or false
    end

    if x < WIDTH then
        if y < 68 then
            self.openPanel = nil
            if self.onHome then
                self.onHome()
            end
            return true
        end
        local icon = self:iconAt(x, y)
        if icon then
            self.openPanel = self.openPanel == icon.id and nil or icon.id
        else
            self.openPanel = nil
        end
        return true
    end

    if self.openPanel then
        local px, py, pw, ph = self:panelBounds()
        if x >= px and x <= px + pw and y >= py and y <= py + ph then
            local items = self:panelItems()
            local itemIndex = math.floor((y - py - 58) / 40) + 1
            local item = items[itemIndex]
            if item and y >= py + 58 and y <= py + 58 + #items * 40 then
                self:activate(item)
            end
            return true
        end
        self.openPanel = nil
    end
    return false
end

function Sidebar:activate(item)
    if item.action == "view" then
        self.grid:setView(item.value)
    elseif item.action == "checked" then
        self.grid:toggleCheckedOnly()
    elseif item.action == "clear" then
        self.grid:clearFilters()
    elseif item.action == "addRow" then
        self.grid:addRow()
        self.openPanel = nil
    elseif item.action == "addColumn" then
        self.grid:addColumn()
        self.openPanel = nil
    elseif item.action == "calculation" then
        self.grid:openCalculationBuilder()
        self.openPanel = nil
    elseif item.action == "exportXlsx" then
        self:export("xlsx")
    elseif item.action == "exportPlany" then
        self:export("plany")
    elseif item.action == "openExports" then
        self:openExportFolder()
    elseif item.action == "theme" then
        self.ui:toggleTheme()
    end
end

function Sidebar:openExportFolder()
    local directoryOk, directoryError = love.filesystem.createDirectory("exports")
    if not directoryOk then
        self.grid.exportMessage = "Falha ao criar pasta de exportação: " .. tostring(directoryError)
        return false
    end
    if not love.system or type(love.system.openURL) ~= "function" then
        self.grid.exportMessage = "Não foi possível abrir a pasta neste sistema."
        return false
    end

    local directory = love.filesystem.getSaveDirectory() .. "/exports"
    local uriPath = directory:gsub("\\", "/")
        :gsub("([^%w%-%._~/:])", function(character)
            return string.format("%%%02X", string.byte(character))
        end)
    local uri
    if uriPath:match("^%a:/") then
        uri = "file:///" .. uriPath
    elseif uriPath:sub(1, 1) == "/" then
        uri = "file://" .. uriPath
    else
        uri = "file:///" .. uriPath
    end

    local opened, openError = love.system.openURL(uri)
    if not opened then
        self.grid.exportMessage = "Falha ao abrir a pasta: " .. tostring(openError or "erro desconhecido")
        return false
    end
    self.grid.exportMessage = "Pasta de exportação aberta: " .. directory
    return true
end

function Sidebar:export(format)
    if self.grid.editing and not self.grid:finishEditing() then
        self.grid.exportMessage = "Finalize a edição antes de exportar."
        return false
    end
    if self.grid.headerEditing and not self.grid:finishHeaderEditing() then
        self.grid.exportMessage = "O nome da coluna não pode ficar vazio."
        return false
    end

    local extension = format == "xlsx" and ".xlsx" or ".plany"
    local filename = Export.filename(self.grid.name, extension)
    local data, err
    if format == "xlsx" then
        data, err = Export.toXlsx(self.grid)
    else
        data, err = Export.toPlany(self.grid)
    end
    if not data then
        self.grid.exportMessage = err or "Não foi possível gerar o arquivo."
        return false
    end

    local directoryOk, directoryError = love.filesystem.createDirectory("exports")
    if not directoryOk then
        self.grid.exportMessage = "Falha ao criar pasta de exportação: " .. tostring(directoryError)
        return false
    end
    local path = "exports/" .. filename
    local writeOk, writeResult = love.filesystem.write(path, data)
    if not writeOk then
        self.grid.exportMessage = "Falha ao salvar arquivo: " .. tostring(writeResult)
        return false
    end

    local saveDirectory = love.filesystem.getSaveDirectory()
    self.grid.exportMessage = filename .. " salvo em " .. saveDirectory .. "\\exports"
    self.openPanel = nil
    return true
end

function Sidebar:mousemoved(x, y)
    self.mouseX, self.mouseY = x, y
end

function Sidebar:wheelmoved(x, y)
    if x < WIDTH then
        return true
    end
    if self.openPanel then
        local px, py, pw, ph = self:panelBounds()
        if x >= px and x <= px + pw and y >= py and y <= py + ph then
            return true
        end
    end
    return false
end

function Sidebar:draw()
    local _, screenHeight = love.graphics.getDimensions()
    self.ui:rect(0, 0, WIDTH, screenHeight, "sidebar")
    self:drawLogo()
    self.ui:color("sidebarMuted")
    love.graphics.setLineWidth(1)
    love.graphics.line(12, 68, 48, 68)

    for _, icon in ipairs(ICONS) do
        local active = self.openPanel == icon.id
        local hovered = not self.openPanel and self:iconAt(self.mouseX, self.mouseY) == icon
        if active or hovered then
            self.ui:rect(8, icon.y + 2, 44, 40, "surfaceAlt", 9)
        end
        self:drawIcon(icon.id, 30, icon.y + 22, active or hovered)
    end

    if self.openPanel then
        self:drawPanel()
    else
        self:drawTooltip()
    end
end

function Sidebar:drawLogo()
    local x, y = 20, 19
    self.ui:rect(x, y, 20, 26, "accent", 5)
    self.ui:rect(x + 5, y + 5, 10, 4, "background", 2)
    self.ui:rect(x + 5, y + 5, 4, 16, "background", 2)
    self.ui:rect(x + 5, y + 5, 10, 4, "background", 2)
    self.ui:rect(x + 11, y + 7, 4, 6, "accent", 2)
end

function Sidebar:drawIcon(id, cx, cy, emphasized)
    local color = emphasized and "onDark" or "sidebarMuted"
    local g = love.graphics
    g.setLineWidth(1.7)
    self.ui:color(color)
    if id == "views" then
        g.rectangle("line", cx - 10, cy - 9, 20, 18, 3, 3)
        g.line(cx - 10, cy - 3, cx + 10, cy - 3)
        g.line(cx - 3, cy - 3, cx - 3, cy + 9)
        g.line(cx + 4, cy - 3, cx + 4, cy + 9)
    elseif id == "filters" then
        g.line(cx - 10, cy - 8, cx + 10, cy - 8)
        g.line(cx - 7, cy - 2, cx + 7, cy - 2)
        g.line(cx - 3, cy + 4, cx + 3, cy + 4)
        g.line(cx - 1, cy + 4, cx - 1, cy + 9)
        g.line(cx - 10, cy - 8, cx - 3, cy + 1)
        g.line(cx + 10, cy - 8, cx + 3, cy + 1)
    elseif id == "add" then
        g.circle("line", cx, cy, 10)
        g.line(cx - 5, cy, cx + 5, cy)
        g.line(cx, cy - 5, cx, cy + 5)
    else
        g.circle("line", cx, cy, 7)
        g.circle("fill", cx, cy, 2.5)
        for angle = 0, 7 do
            local a = angle * math.pi / 4
            g.line(cx + math.cos(a) * 8, cy + math.sin(a) * 8, cx + math.cos(a) * 10, cy + math.sin(a) * 10)
        end
    end
end

function Sidebar:drawTooltip()
    local icon = self:iconAt(self.mouseX, self.mouseY)
    if not icon then
        return
    end
    local width = self.ui.font:getWidth(icon.label) + 20
    local x, y = WIDTH + 10, icon.y + 5
    self.ui:rect(x + 2, y + 2, width, 32, "sidebar", 5)
    self.ui:rect(x, y, width, 32, "tooltip", 5)
    self.ui:text(icon.label, x + 10, y + 9, "onDark", self.ui.smallFont)
end

function Sidebar:drawPanel()
    local x, y, width, height = self:panelBounds()
    self.ui:rect(x + 3, y + 4, width, height, "sidebar", 8)
    self.ui:rect(x, y, width, height, "background", 8)
    self.ui:outline(x, y, width, height, "line", 8)
    local titles = {
        views = "Visualizações",
        filters = "Filtros rápidos",
        add = "Adicionar",
        settings = "Configurações"
    }
    self.ui:text(titles[self.openPanel] or "", x + 16, y + 17, "text", self.ui.boldFont)
    self.ui:line(x + 14, y + 48, x + width - 14, y + 48, "line")

    local items = self:panelItems()
    for index, item in ipairs(items) do
        local itemY = y + 58 + (index - 1) * 40
        if self.openPanel == "views" and self.grid.view == item.value then
            self.ui:rect(x + 8, itemY, width - 16, 36, "accentSoft", 5)
        elseif item.selected then
            self.ui:rect(x + 8, itemY, width - 16, 36, "accentSoft", 5)
        end
        self.ui:text(item.label, x + 16, itemY + 10, "text", self.ui.font)
        if self.openPanel == "filters" and item.action == "checked" then
            self.ui:drawCheckbox(x + width - 35, itemY + 10, item.selected, true)
        elseif self.openPanel == "views" and self.grid.view == item.value then
            self.ui:color("accent")
            love.graphics.circle("fill", x + width - 22, itemY + 18, 4)
        end
    end
    if self.grid.exportMessage then
        local messageY = y + 58 + #items * 40 + 4
        self.ui:line(x + 14, messageY - 5, x + width - 14, messageY - 5, "line")
        self.ui:color("muted")
        love.graphics.setFont(self.ui.smallFont)
        love.graphics.printf(
            self.grid.exportMessage,
            x + 14,
            messageY + 2,
            width - 28,
            "left"
        )
    end
end

return Sidebar
