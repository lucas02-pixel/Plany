local UI = {}
UI.__index = UI

local palettes = {
    light = {
        background = {1, 1, 1},
        surface = {0.973, 0.980, 0.988},
        surfaceAlt = {0.945, 0.957, 0.973},
        text = {0.09, 0.16, 0.27},
        muted = {0.42, 0.49, 0.58},
        line = {0.886, 0.91, 0.94},
        accent = {0.231, 0.51, 0.965},
        accentSoft = {0.89, 0.93, 1},
        onAccent = {1, 1, 1},
        onDark = {1, 1, 1},
        sidebar = {0.059, 0.09, 0.165},
        sidebarMuted = {0.62, 0.68, 0.78},
        tooltip = {0.10, 0.14, 0.21},
        danger = {0.78, 0.22, 0.25}
    },
    dark = {
        background = {0.075, 0.09, 0.13},
        surface = {0.105, 0.13, 0.18},
        surfaceAlt = {0.14, 0.17, 0.23},
        text = {0.89, 0.92, 0.96},
        muted = {0.60, 0.66, 0.74},
        line = {0.20, 0.24, 0.31},
        accent = {0.34, 0.62, 1},
        accentSoft = {0.14, 0.22, 0.34},
        onAccent = {1, 1, 1},
        onDark = {1, 1, 1},
        sidebar = {0.059, 0.09, 0.165},
        sidebarMuted = {0.62, 0.68, 0.78},
        tooltip = {0.10, 0.14, 0.21},
        danger = {1, 0.43, 0.43}
    }
}

function UI.new()
    local self = setmetatable({}, UI)
    self.themeName = "light"
    self.colors = palettes.light
    self.font = love.graphics.newFont(13)
    self.smallFont = love.graphics.newFont(11)
    self.boldFont = love.graphics.newFont(13)
    self.titleFont = love.graphics.newFont(30)
    self.boldFont:setFilter("linear", "linear")
    return self
end

function UI:setTheme(themeName)
    if not palettes[themeName] then
        return false
    end
    self.themeName = themeName
    self.colors = palettes[themeName]
    return true
end

function UI:toggleTheme()
    self:setTheme(self.themeName == "light" and "dark" or "light")
end

function UI:clear()
    local color = self.colors.background
    love.graphics.clear(color[1], color[2], color[3], 1)
end

function UI:color(name, alpha)
    local color = self.colors[name]
    love.graphics.setColor(color[1], color[2], color[3], alpha or 1)
end

function UI:text(text, x, y, colorName, font)
    self:color(colorName or "text")
    love.graphics.setFont(font or self.font)
    love.graphics.print(tostring(text or ""), math.floor(x), math.floor(y))
end

function UI:line(x1, y1, x2, y2, colorName, width)
    self:color(colorName or "line")
    love.graphics.setLineWidth(width or 1)
    love.graphics.line(x1, y1, x2, y2)
end

function UI:rect(x, y, w, h, colorName, radius)
    self:color(colorName)
    if radius and radius > 0 then
        love.graphics.rectangle("fill", x, y, w, h, radius, radius)
    else
        love.graphics.rectangle("fill", x, y, w, h)
    end
end

function UI:outline(x, y, w, h, colorName, radius, lineWidth)
    self:color(colorName)
    love.graphics.setLineWidth(lineWidth or 1)
    if radius and radius > 0 then
        love.graphics.rectangle("line", x, y, w, h, radius, radius)
    else
        love.graphics.rectangle("line", x, y, w, h)
    end
end

function UI:drawCheckbox(x, y, checked, compact)
    local size = compact and 15 or 17
    if checked then
        self:rect(x, y, size, size, "accent", 3)
        self:color("background")
        love.graphics.setLineWidth(1.7)
        love.graphics.line(x + 3.5, y + 8, x + 6.5, y + 11, x + 12, y + 4)
    else
        self:outline(x, y, size, size, "muted", 3, 1)
    end
end

return UI
