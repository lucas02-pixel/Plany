local Home = {}
Home.__index = Home
local utf8 = require("utf8")

function Home.new(ui, onCreate, onOpen, onOpenFile)
    return setmetatable({
        ui = ui,
        onCreate = onCreate,
        onOpen = onOpen,
        onOpenFile = onOpenFile,
        sheets = {},
        modal = false,
        modalMode = nil,
        name = "",
        filePath = "",
        cursor = 1,
        error = nil,
        mouseX = -1,
        mouseY = -1
    }, Home)
end

function Home:addSheet(name, grid)
    local sheet = {name = name, grid = grid}
    table.insert(self.sheets, 1, sheet)
    return sheet
end

function Home:drawButton(x, y, width, height, label, active)
    self.ui:rect(x, y, width, height, active and "accent" or "accentSoft", 8)
    self.ui:text(label, x + 18, y + 13, active and "onAccent" or "accent", self.ui.boldFont)
end

function Home:draw()
    local width, height = love.graphics.getDimensions()
    local center = width / 2
    self.ui:rect(0, 0, width, height, "background")

    self.ui:rect(center - 27, 38, 54, 54, "accentSoft", 15)
    self.ui:rect(center - 13, 51, 26, 28, "accent", 6)
    self.ui:rect(center - 7, 57, 14, 4, "background", 2)
    self.ui:rect(center - 7, 57, 4, 17, "background", 2)
    self.ui:rect(center - 7, 57, 14, 4, "background", 2)
    self.ui:rect(center + 3, 59, 4, 6, "accent", 2)

    self.ui:color("text")
    love.graphics.setFont(self.ui.titleFont)
    love.graphics.printf("Plany", 0, 106, width, "center")
    self.ui:color("muted")
    love.graphics.setFont(self.ui.font)
    love.graphics.printf("Planilhas claras, organizadas e sem fórmulas.", 0, 148, width, "center")

    local cardWidth = math.min(540, width - 48)
    local cardX = center - cardWidth / 2
    local cardY = 205
    self.ui:rect(cardX, cardY, cardWidth, 126, "surface", 12)
    self.ui:outline(cardX, cardY, cardWidth, 126, "line", 12)
    self.ui:text("Comece uma nova planilha", cardX + 24, cardY + 22, "text", self.ui.boldFont)
    self.ui:text("Crie uma nova ou abra um arquivo existente.", cardX + 24, cardY + 48, "muted", self.ui.smallFont)
    local buttonWidth = (cardWidth - 60) / 2
    local createX = cardX + 24
    local openX = createX + buttonWidth + 12
    self:drawButton(
        createX,
        cardY + 76,
        buttonWidth,
        38,
        "+   Nova planilha",
        self.mouseX >= createX and self.mouseX <= createX + buttonWidth and self.mouseY >= cardY + 76 and self.mouseY <= cardY + 114
    )
    self:drawButton(
        openX,
        cardY + 76,
        buttonWidth,
        38,
        "Abrir arquivo",
        self.mouseX >= openX and self.mouseX <= openX + buttonWidth and self.mouseY >= cardY + 76 and self.mouseY <= cardY + 114
    )

    if #self.sheets > 0 then
        local listY = cardY + 158
        self.ui:text("Recentes", cardX + 2, listY, "text", self.ui.boldFont)
        for index, sheet in ipairs(self.sheets) do
            local y = listY + 32 + (index - 1) * 54
            self.ui:rect(cardX, y, cardWidth, 46, "surface", 7)
            self.ui:rect(cardX + 16, y + 13, 20, 20, "accentSoft", 4)
            self.ui:color("accent")
            love.graphics.setLineWidth(1)
            love.graphics.rectangle("line", cardX + 20, y + 17, 12, 12, 2, 2)
            love.graphics.line(cardX + 26, y + 17, cardX + 26, y + 29)
            love.graphics.line(cardX + 20, y + 23, cardX + 32, y + 23)
            self.ui:text(sheet.name, cardX + 46, y + 14, "text", self.ui.font)
            self.ui:text(tostring(#sheet.grid.rows) .. " linhas", cardX + cardWidth - 90, y + 14, "muted", self.ui.smallFont)
        end
    end

    if self.modal then
        self:drawModal(width, height)
    end
end

function Home:drawModal(screenWidth, screenHeight)
    love.graphics.setColor(0, 0, 0, 0.32)
    love.graphics.rectangle("fill", 0, 0, screenWidth, screenHeight)
    local opening = self.modalMode == "open"
    local width = math.min(opening and 560 or 420, screenWidth - 32)
    local height = opening and 226 or 190
    local x, y = (screenWidth - width) / 2, (screenHeight - height) / 2
    self.ui:rect(x, y, width, height, "background", 12)
    self.ui:outline(x, y, width, height, "line", 12)
    self.ui:text(opening and "Abrir planilha" or "Nova planilha", x + 24, y + 22, "text", self.ui.boldFont)
    self.ui:text(
        opening and "Cole o caminho completo de um arquivo .plany ou .xlsx."
            or "Dê um nome para sua planilha.",
        x + 24,
        y + 52,
        "muted",
        self.ui.smallFont
    )
    self.ui:rect(x + 24, y + 82, width - 48, 40, "surface", 6)
    self.ui:outline(x + 24, y + 82, width - 48, 40, "accent", 6)
    local input = opening and self.filePath or self.name
    local inputX = x + 36
    local inputY = y + 94
    love.graphics.setScissor(x + 30, y + 84, width - 60, 36)
    self.ui:text(input, inputX, inputY, "text")
    local caretX = inputX + self.ui.font:getWidth(input:sub(1, self.cursor - 1))
    self.ui:line(caretX, y + 91, caretX, y + 111, "accent", 1.5)
    love.graphics.setScissor()
    if opening then
        self.ui:text("Ctrl+V para colar  ·  Enter para abrir  ·  Esc para cancelar", x + 24, y + 132, "muted", self.ui.smallFont)
    end
    if self.error then
        self.ui:text(self.error, x + 24, opening and y + 151 or y + 128, "danger", self.ui.smallFont)
    else
        if not opening then
            self.ui:text("Enter para criar  ·  Esc para cancelar", x + 24, y + 132, "muted", self.ui.smallFont)
        end
    end
    if opening then
        self:drawButton(x + 24, y + height - 46, 112, 34, "Cancelar", self.mouseX >= x + 24 and self.mouseX <= x + 136 and self.mouseY >= y + height - 46 and self.mouseY <= y + height - 12)
    end
    local buttonY = y + height - 46
    local buttonX = x + width - 150
    self:drawButton(
        buttonX,
        buttonY,
        126,
        34,
        opening and "Abrir arquivo" or "Criar",
        self.mouseX >= buttonX and self.mouseX <= buttonX + 126 and self.mouseY >= buttonY and self.mouseY <= buttonY + 34
    )
end

function Home:beginCreate()
    self.modal = true
    self.modalMode = "create"
    self.name = ""
    self.cursor = 1
    self.error = nil
    love.keyboard.setTextInput(true)
end

function Home:beginOpen()
    self.modal = true
    self.modalMode = "open"
    self.filePath = ""
    self.cursor = 1
    self.error = nil
    love.keyboard.setTextInput(true)
end

function Home:finishCreate()
    local name = self.name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        self.error = "Digite um nome para continuar."
        return false
    end
    self.modal = false
    self.modalMode = nil
    love.keyboard.setTextInput(false)
    self.onCreate(name)
    return true
end

function Home:finishOpen()
    local path = self.filePath:gsub("^%s+", ""):gsub("%s+$", "")
    path = path:match('^"(.*)"$') or path
    if path == "" then
        self.error = "Cole ou digite o caminho do arquivo."
        return false
    end
    local sheet, err = self.onOpenFile(path)
    if not sheet then
        self.error = err or "Não foi possível carregar o arquivo."
        return false
    end
    self.modal = false
    self.modalMode = nil
    love.keyboard.setTextInput(false)
    self.onOpen(sheet)
    return true
end

function Home:mousemoved(x, y)
    self.mouseX, self.mouseY = x, y
end

function Home:mousepressed(x, y, button)
    if button ~= 1 then
        return true
    end
    local width, height = love.graphics.getDimensions()
    if self.modal then
        local opening = self.modalMode == "open"
        local modalWidth = math.min(opening and 560 or 420, width - 32)
        local modalHeight = opening and 226 or 190
        local modalX, modalY = (width - modalWidth) / 2, (height - modalHeight) / 2
        local buttonY = modalY + modalHeight - 46
        if opening and x >= modalX + 24 and x <= modalX + 136 and y >= buttonY and y <= buttonY + 34 then
            self.modal = false
            self.modalMode = nil
            self.error = nil
            love.keyboard.setTextInput(false)
        elseif x >= modalX + modalWidth - 150 and x <= modalX + modalWidth - 24
            and y >= buttonY and y <= buttonY + 34 then
            if opening then
                self:finishOpen()
            else
                self:finishCreate()
            end
        elseif y >= modalY + 82 and y <= modalY + 122 then
            local input = opening and self.filePath or self.name
            self.cursor = #input + 1
            love.keyboard.setTextInput(true)
        end
        return true
    end

    local cardWidth = math.min(540, width - 48)
    local cardX, cardY = width / 2 - cardWidth / 2, 205
    local buttonWidth = (cardWidth - 60) / 2
    local createX = cardX + 24
    local openX = createX + buttonWidth + 12
    if x >= createX and x <= createX + buttonWidth and y >= cardY + 76 and y <= cardY + 114 then
        self:beginCreate()
        return true
    end
    if x >= openX and x <= openX + buttonWidth and y >= cardY + 76 and y <= cardY + 114 then
        self:beginOpen()
        return true
    end
    if #self.sheets > 0 then
        local listY = cardY + 158
        for index, sheet in ipairs(self.sheets) do
            local rowY = listY + 32 + (index - 1) * 54
            if x >= cardX and x <= cardX + cardWidth and y >= rowY and y <= rowY + 46 then
                self.onOpen(sheet)
                return true
            end
        end
    end
    return true
end

function Home:textinput(text)
    if not self.modal then
        return
    end
    local input = self.modalMode == "open" and self.filePath or self.name
    local before = input:sub(1, self.cursor - 1)
    local after = input:sub(self.cursor)
    input = before .. text .. after
    if self.modalMode == "open" then
        self.filePath = input
    else
        self.name = input
    end
    self.cursor = self.cursor + #text
    self.error = nil
end

function Home:keypressed(key)
    if not self.modal then
        return
    end
    if love.keyboard.isDown("lctrl", "rctrl") then
        if key == "v" and love.system and love.system.getClipboardText then
            local clipboard = love.system.getClipboardText()
            if clipboard then
                self:textinput(clipboard:gsub("[\r\n]+$", ""))
            end
        elseif key == "a" then
            if self.modalMode == "open" then
                self.filePath = ""
            else
                self.name = ""
            end
            self.cursor = 1
            self.error = nil
        end
        return
    end
    if key == "escape" then
        self.modal = false
        self.modalMode = nil
        self.error = nil
        love.keyboard.setTextInput(false)
    elseif key == "return" or key == "kpenter" then
        if self.modalMode == "open" then
            self:finishOpen()
        else
            self:finishCreate()
        end
    elseif key == "backspace" and self.cursor > 1 then
        local input = self.modalMode == "open" and self.filePath or self.name
        local startIndex = utf8.offset(input, -1, self.cursor)
        if startIndex then
            input = input:sub(1, startIndex - 1) .. input:sub(self.cursor)
            if self.modalMode == "open" then
                self.filePath = input
            else
                self.name = input
            end
            self.cursor = startIndex
            self.error = nil
        end
    elseif key == "left" then
        local input = self.modalMode == "open" and self.filePath or self.name
        local previous = utf8.offset(input, -1, self.cursor)
        if previous then
            self.cursor = previous
        end
    else
        local input = self.modalMode == "open" and self.filePath or self.name
        if key == "right" and self.cursor <= #input then
            self.cursor = utf8.offset(input, 2, self.cursor) or (#input + 1)
        end
    end
end

return Home
