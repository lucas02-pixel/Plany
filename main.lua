local UI = require("src.ui")
local Grid = require("src.grid")
local Sidebar = require("src.sidebar")
local Home = require("src.home")
local Import = require("src.import")

local ui
local grid
local sidebar
local home
local activeSheet

function love.load()
    love.graphics.setDefaultFilter("linear", "linear")
    ui = UI.new()
    home = Home.new(ui, function(name)
        local newGrid = Grid.new(ui, name)
        activeSheet = home:addSheet(name, newGrid)
        grid = newGrid
        sidebar = Sidebar.new(ui, grid, function()
            if grid:finishEditing() and grid:finishHeaderEditing() then
                activeSheet = nil
                sidebar = nil
            end
        end)
        love.window.setTitle("Plany — " .. name)
    end, function(sheet)
        activeSheet = sheet
        grid = sheet.grid
        sidebar = Sidebar.new(ui, grid, function()
            if grid:finishEditing() and grid:finishHeaderEditing() then
                activeSheet = nil
                sidebar = nil
            end
        end)
        love.window.setTitle("Plany — " .. sheet.name)
    end, function(path)
        local data, err = Import.load(path)
        if not data then
            return nil, err
        end
        local loadedGrid = Grid.new(ui, data.name)
        loadedGrid.columns = data.columns
        loadedGrid.rows = data.rows
        loadedGrid:recalculateCalculations()
        loadedGrid:refreshVisibleRows()
        return home:addSheet(data.name, loadedGrid)
    end)
end

function love.draw()
    ui:clear()
    if activeSheet then
        grid:draw()
        sidebar:draw()
    else
        home:draw()
    end
end

function love.mousepressed(x, y, button)
    if not activeSheet then
        home:mousepressed(x, y, button)
        return
    end
    if sidebar:mousepressed(x, y, button) then
        return
    end
    grid:mousepressed(x, y, button)
end

function love.mousereleased(x, y, button)
    if activeSheet then
        grid:mousereleased(x, y, button)
    end
end

function love.mousemoved(x, y, dx, dy)
    if activeSheet then
        sidebar:mousemoved(x, y)
        grid:mousemoved(x, y, dx, dy)
    else
        home:mousemoved(x, y)
    end
end

function love.wheelmoved(x, y)
    if not activeSheet then
        return
    end
    local mx, my = love.mouse.getPosition()
    if sidebar:wheelmoved(mx, my) then
        return
    end
    grid:wheelmoved(x, y)
end

function love.keypressed(key, scancode, isrepeat)
    if not activeSheet then
        home:keypressed(key)
        return
    end
    if key == "escape" and sidebar:isPanelOpen() then
        sidebar:closePanel()
        return
    end
    grid:keypressed(key, scancode, isrepeat)
end

function love.textinput(text)
    if activeSheet then
        grid:textinput(text)
    else
        home:textinput(text)
    end
end

function love.focus(focused)
    if not focused and activeSheet then
        grid:finishEditing()
        grid:finishHeaderEditing()
    end
end
