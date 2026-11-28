local Import = {}

local JSON_NULL = {}
local MAX_FILE_SIZE = 134217728
local MAX_MEMBER_SIZE = 67108864
local MAX_ZIP_ENTRIES = 4096
local MAX_ROWS = 100000
local MAX_COLUMNS = 1024
local MAX_CELLS = 5000000
local VALID_TYPES = {texto = true, numero = true, checkbox = true, status = true}

local function utf8Character(codepoint)
    if codepoint <= 127 then
        return string.char(codepoint)
    elseif codepoint <= 2047 then
        return string.char(192 + math.floor(codepoint / 64), 128 + codepoint % 64)
    elseif codepoint <= 65535 then
        return string.char(
            224 + math.floor(codepoint / 4096),
            128 + math.floor(codepoint / 64) % 64,
            128 + codepoint % 64
        )
    end
    return string.char(
        240 + math.floor(codepoint / 262144),
        128 + math.floor(codepoint / 4096) % 64,
        128 + math.floor(codepoint / 64) % 64,
        128 + codepoint % 64
    )
end

local function parseJson(text)
    local position = 1
    local function skipWhitespace()
        while text:sub(position, position):match("[ \t\r\n]") do
            position = position + 1
        end
    end

    local parseValue
    local function parseString()
        if text:sub(position, position) ~= '"' then
            return nil, "Esperava uma string."
        end
        position = position + 1
        local parts = {}
        while position <= #text do
            local character = text:sub(position, position)
            if character == '"' then
                position = position + 1
                return table.concat(parts)
            elseif character == "\\" then
                local escape = text:sub(position + 1, position + 1)
                local replacements = {
                    ['"'] = '"',
                    ["\\"] = "\\",
                    ["/"] = "/",
                    b = "\b",
                    f = "\f",
                    n = "\n",
                    r = "\r",
                    t = "\t"
                }
                if replacements[escape] then
                    parts[#parts + 1] = replacements[escape]
                    position = position + 2
                elseif escape == "u" then
                    local hex = text:sub(position + 2, position + 5)
                    local codepoint = tonumber(hex, 16)
                    if not codepoint then
                        return nil, "Sequência Unicode inválida no JSON."
                    end
                    position = position + 6
                    if codepoint >= 55296 and codepoint <= 56319 then
                        if text:sub(position, position + 1) == "\\u" then
                            local low = tonumber(text:sub(position + 2, position + 5), 16)
                            if low and low >= 56320 and low <= 57343 then
                                codepoint = 65536 + (codepoint - 55296) * 1024 + (low - 56320)
                                position = position + 6
                            else
                                return nil, "Par substituto Unicode inválido no JSON."
                            end
                        else
                            return nil, "Par substituto Unicode incompleto no JSON."
                        end
                    elseif codepoint >= 56320 and codepoint <= 57343 then
                        return nil, "Par substituto Unicode inválido no JSON."
                    end
                    parts[#parts + 1] = utf8Character(codepoint)
                else
                    return nil, "Escape inválido no JSON."
                end
            else
                if string.byte(character) < 32 then
                    return nil, "Caractere de controle inválido no JSON."
                end
                parts[#parts + 1] = character
                position = position + 1
            end
        end
        return nil, "String JSON não terminada."
    end

    local function parseArray()
        position = position + 1
        skipWhitespace()
        local result = {}
        if text:sub(position, position) == "]" then
            position = position + 1
            return result
        end
        while position <= #text do
            local value, err = parseValue()
            if err then return nil, err end
            result[#result + 1] = value
            skipWhitespace()
            local separator = text:sub(position, position)
            if separator == "]" then
                position = position + 1
                return result
            elseif separator ~= "," then
                return nil, "Esperava ',' ou ']' no array JSON."
            end
            position = position + 1
            skipWhitespace()
        end
        return nil, "Array JSON não terminado."
    end

    local function parseObject()
        position = position + 1
        skipWhitespace()
        local result = {}
        if text:sub(position, position) == "}" then
            position = position + 1
            return result
        end
        while position <= #text do
            local key, keyError = parseString()
            if keyError then return nil, keyError end
            skipWhitespace()
            if text:sub(position, position) ~= ":" then
                return nil, "Esperava ':' no objeto JSON."
            end
            position = position + 1
            skipWhitespace()
            local value, valueError = parseValue()
            if valueError then return nil, valueError end
            result[key] = value
            skipWhitespace()
            local separator = text:sub(position, position)
            if separator == "}" then
                position = position + 1
                return result
            elseif separator ~= "," then
                return nil, "Esperava ',' ou '}' no objeto JSON."
            end
            position = position + 1
            skipWhitespace()
        end
        return nil, "Objeto JSON não terminado."
    end

    parseValue = function()
        skipWhitespace()
        local character = text:sub(position, position)
        if character == '"' then
            return parseString()
        elseif character == "{" then
            return parseObject()
        elseif character == "[" then
            return parseArray()
        elseif text:sub(position, position + 3) == "true" then
            position = position + 4
            return true
        elseif text:sub(position, position + 4) == "false" then
            position = position + 5
            return false
        elseif text:sub(position, position + 3) == "null" then
            position = position + 4
            return JSON_NULL
        end
        local start = position
        if text:sub(position, position) == "-" then
            position = position + 1
        end
        local firstDigit = text:sub(position, position)
        if firstDigit == "0" then
            position = position + 1
            if text:sub(position, position):match("%d") then
                return nil, "Número JSON com zero inicial inválido."
            end
        elseif firstDigit:match("[1-9]") then
            repeat
                position = position + 1
            until not text:sub(position, position):match("%d")
        else
            position = start
            return nil, "Valor JSON inválido na posição " .. tostring(position) .. "."
        end
        if text:sub(position, position) == "." then
            position = position + 1
            if not text:sub(position, position):match("%d") then
                return nil, "Número JSON inválido."
            end
            repeat
                position = position + 1
            until not text:sub(position, position):match("%d")
        end
        local exponent = text:sub(position, position)
        if exponent == "e" or exponent == "E" then
            position = position + 1
            local sign = text:sub(position, position)
            if sign == "+" or sign == "-" then
                position = position + 1
            end
            if not text:sub(position, position):match("%d") then
                return nil, "Expoente JSON inválido."
            end
            repeat
                position = position + 1
            until not text:sub(position, position):match("%d")
        end
        local number = tonumber(text:sub(start, position - 1))
        if number and number ~= math.huge and number ~= -math.huge then
            return number
        end
        return nil, "Valor JSON inválido na posição " .. tostring(start) .. "."
    end

    if text:sub(1, 3) == "\239\187\191" then
        position = 4
    end
    local value, err = parseValue()
    if err then return nil, err end
    skipWhitespace()
    if position <= #text then
        return nil, "Há conteúdo inesperado após o JSON."
    end
    return value
end

local function validatePlany(data)
    if type(data) ~= "table" or data.format ~= "plany" or data.version ~= 1 then
        return nil, "O arquivo não é um formato Plany compatível."
    end
    if type(data.name) ~= "string" or type(data.columns) ~= "table"
        or type(data.rows) ~= "table" or #data.columns == 0 then
        return nil, "O arquivo Plany não contém colunas ou dados válidos."
    end
    if #data.columns > MAX_COLUMNS or #data.rows > MAX_ROWS
        or #data.columns * #data.rows > MAX_CELLS then
        return nil, "A planilha excede o limite de importação."
    end

    local columns = {}
    for columnIndex, source in ipairs(data.columns) do
        if type(source) ~= "table" or type(source.name) ~= "string"
            or type(source.width) ~= "number" or source.width ~= source.width
            or source.width == math.huge or source.width == -math.huge
            or not VALID_TYPES[source.type] then
            return nil, "A coluna " .. tostring(columnIndex) .. " está inválida."
        end
        local column = {
            name = source.name,
            width = math.max(80, math.min(1000, source.width)),
            type = source.type,
            format = source.format == "moeda" and "moeda" or nil,
            progress = source.progress == true
        }
        if source.calculation ~= JSON_NULL and source.calculation ~= nil then
            local calculation = source.calculation
            if type(calculation) ~= "table"
                or type(calculation.operation) ~= "number"
                or calculation.operation < 1 or calculation.operation > 4
                or calculation.operation % 1 ~= 0
                or type(calculation.leftColumn) ~= "number"
                or type(calculation.rightColumn) ~= "number"
                or calculation.leftColumn < 1 or calculation.leftColumn > #data.columns
                or calculation.rightColumn < 1 or calculation.rightColumn > #data.columns
                or calculation.leftColumn >= columnIndex or calculation.rightColumn >= columnIndex
                or calculation.leftColumn == columnIndex or calculation.rightColumn == columnIndex then
                return nil, "A definição de cálculo da coluna " .. tostring(columnIndex) .. " está inválida."
            end
            column.calculation = {
                operation = calculation.operation,
                leftColumn = calculation.leftColumn,
                rightColumn = calculation.rightColumn
            }
        end
        columns[columnIndex] = column
    end

    local rows = {}
    for rowIndex, source in ipairs(data.rows) do
        if type(source) ~= "table" then
            return nil, "A linha " .. tostring(rowIndex) .. " está inválida."
        end
        local row = {}
        for columnIndex = 1, #columns do
            local value = source[columnIndex]
            if value == JSON_NULL or value == nil then
                row[columnIndex] = ""
            elseif type(value) == "string" or type(value) == "number" or type(value) == "boolean" then
                row[columnIndex] = value
            else
                return nil, "A célula da linha " .. tostring(rowIndex) .. " está inválida."
            end
        end
        rows[rowIndex] = row
    end
    return {name = data.name, columns = columns, rows = rows}
end

local function readU16(data, position)
    local first, second = data:byte(position, position + 1)
    if not second then return nil end
    return first + second * 256
end

local function readU32(data, position)
    local a, b, c, d = data:byte(position, position + 3)
    if not d then return nil end
    return a + b * 256 + c * 65536 + d * 16777216
end

local function readFile(path)
    local file, err = io.open(path, "rb")
    if not file then
        return nil, "Não foi possível abrir o arquivo: " .. tostring(err)
    end
    local size = file:seek("end")
    if not size or size > MAX_FILE_SIZE then
        file:close()
        return nil, "O arquivo excede o limite de 128 MB."
    end
    file:seek("set", 0)
    local data, readError = file:read("*a")
    file:close()
    if not data then
        return nil, "Falha ao ler o arquivo: " .. tostring(readError)
    end
    return data
end

local function zipEntries(data)
    local minimum = math.max(1, #data - 65557)
    local eocd
    for position = #data - 21, minimum, -1 do
        if data:sub(position, position + 3) == "PK\5\6" then
            eocd = position
            break
        end
    end
    if not eocd then
        return nil, "O arquivo Excel não contém um índice ZIP válido."
    end

    local count = readU16(data, eocd + 10)
    local directorySize = readU32(data, eocd + 12)
    local directoryOffset = readU32(data, eocd + 16)
    if not count or count > MAX_ZIP_ENTRIES or not directorySize or not directoryOffset
        or directoryOffset + directorySize > #data then
        return nil, "O índice ZIP do arquivo Excel está inválido."
    end

    local entries, position = {}, directoryOffset + 1
    for _ = 1, count do
        if data:sub(position, position + 3) ~= "PK\1\2" then
            return nil, "Uma entrada ZIP do arquivo Excel está inválida."
        end
        local flags = readU16(data, position + 8)
        local method = readU16(data, position + 10)
        local compressedSize = readU32(data, position + 20)
        local uncompressedSize = readU32(data, position + 24)
        local nameLength = readU16(data, position + 28)
        local extraLength = readU16(data, position + 30)
        local commentLength = readU16(data, position + 32)
        local localOffset = readU32(data, position + 42)
        if not flags or not method or not compressedSize or not uncompressedSize
            or not nameLength or not extraLength or not commentLength or not localOffset then
            return nil, "Os metadados ZIP do arquivo Excel estão incompletos."
        end
        if compressedSize > MAX_MEMBER_SIZE or uncompressedSize > MAX_MEMBER_SIZE then
            return nil, "Uma parte do arquivo Excel excede o limite de 64 MB."
        end
        local name = data:sub(position + 46, position + 45 + nameLength)
        entries[name] = {
            flags = flags,
            method = method,
            compressedSize = compressedSize,
            uncompressedSize = uncompressedSize,
            localOffset = localOffset
        }
        position = position + 46 + nameLength + extraLength + commentLength
    end
    return entries
end

local function unzipEntry(data, entry)
    if not entry then
        return nil, "O arquivo Excel está sem uma parte obrigatória."
    end
    if entry.flags % 2 == 1 then
        return nil, "Arquivos Excel protegidos por senha não são suportados."
    end
    if entry.method ~= 0 and entry.method ~= 8 then
        return nil, "O arquivo Excel usa um método de compactação não suportado."
    end
    local offset = entry.localOffset + 1
    if data:sub(offset, offset + 3) ~= "PK\3\4" then
        return nil, "O conteúdo ZIP do arquivo Excel está inválido."
    end
    local nameLength = readU16(data, offset + 26)
    local extraLength = readU16(data, offset + 28)
    if not nameLength or not extraLength then
        return nil, "O cabeçalho ZIP do arquivo Excel está incompleto."
    end
    local dataStart = offset + 30 + nameLength + extraLength
    local compressed = data:sub(dataStart, dataStart + entry.compressedSize - 1)
    if #compressed ~= entry.compressedSize then
        return nil, "Uma parte do arquivo Excel está truncada."
    end
    if entry.method == 0 then
        if #compressed ~= entry.uncompressedSize then
            return nil, "O tamanho de uma parte do arquivo Excel não confere."
        end
        return compressed
    end
    if not love.data or type(love.data.decompress) ~= "function" then
        return nil, "Este LÖVE não disponibiliza descompactação para arquivos Excel."
    end
    local ok, result = pcall(love.data.decompress, "string", "deflate", compressed, entry.uncompressedSize)
    if not ok or type(result) ~= "string" then
        return nil, "Não foi possível descompactar uma parte do arquivo Excel."
    end
    if #result ~= entry.uncompressedSize then
        return nil, "O tamanho descompactado do arquivo Excel não confere."
    end
    return result
end

local function xmlDecode(value)
    return value:gsub("&(#x[%x]+);", function(code)
        local point = tonumber(code:sub(3), 16)
        if point and point <= 1114111 and not (point >= 55296 and point <= 57343) then
            return utf8Character(point)
        end
        return ""
    end):gsub("&(#%d+);", function(code)
        local point = tonumber(code:sub(2))
        if point and point <= 1114111 and not (point >= 55296 and point <= 57343) then
            return utf8Character(point)
        end
        return ""
    end):gsub("&quot;", '"')
        :gsub("&apos;", "'")
        :gsub("&lt;", "<")
        :gsub("&gt;", ">")
        :gsub("&amp;", "&")
end

local function xmlAttribute(attributes, name)
    local escapedName = name:gsub("([^%w])", "%%%1")
    local value = attributes:match(escapedName .. '%s*=%s*"([^"]*)"')
    return value and xmlDecode(value) or nil
end

local function elementText(body, tag)
    local escapedTag = tag:gsub("([^%w])", "%%%1")
    local value = body:match("<" .. escapedTag .. "[^>]*>([%s%S]-)</" .. escapedTag .. ">")
    return value and xmlDecode(value) or nil
end

local function resolveTarget(target)
    local path = target:sub(1, 1) == "/" and target:sub(2) or "xl/" .. target
    local parts = {}
    for part in path:gmatch("[^/]+") do
        if part == ".." then
            table.remove(parts)
        elseif part ~= "." then
            parts[#parts + 1] = part
        end
    end
    return table.concat(parts, "/")
end

local function sharedStrings(xml)
    local values = {}
    if not xml then return values end
    for item in xml:gmatch("<si[^>]*>([%s%S]-)</si>") do
        local pieces = {}
        for text in item:gmatch("<t[^>]*>([%s%S]-)</t>") do
            pieces[#pieces + 1] = xmlDecode(text)
        end
        values[#values + 1] = table.concat(pieces)
    end
    return values
end

local function columnIndex(reference)
    local letters = reference:match("^([A-Z]+)")
    if not letters then return nil end
    local index = 0
    for position = 1, #letters do
        index = index * 26 + string.byte(letters, position) - 64
    end
    return index
end

local function readCellValue(attributes, body, strings)
    local kind = xmlAttribute(attributes, "t")
    if kind == "inlineStr" then
        local pieces = {}
        for text in body:gmatch("<t[^>]*>([%s%S]-)</t>") do
            pieces[#pieces + 1] = xmlDecode(text)
        end
        return table.concat(pieces)
    end
    local value = elementText(body, "v")
    if not value then return "" end
    if kind == "s" then
        local shared = strings[(tonumber(value) or -1) + 1]
        return shared or ""
    elseif kind == "b" then
        return value == "1"
    elseif kind == "str" or kind == "e" then
        return value
    end
    local number = tonumber(value)
    return number or value
end

local function currencyStyles(xml)
    local formats = {}
    if not xml then return {} end
    for attributes in xml:gmatch("<numFmt%s+([^>]-)/>") do
        local id = tonumber(xmlAttribute(attributes, "numFmtId"))
        local code = xmlAttribute(attributes, "formatCode") or ""
        if id and (code:find("R%$", 1) or code:find("%$", 1) or code:find("€", 1)) then
            formats[id] = true
        end
    end
    for _, id in ipairs({5, 6, 7, 8, 41, 42, 44}) do
        formats[id] = true
    end
    local styles = {}
    local cellXfs = xml:match("<cellXfs[^>]*>([%s%S]-)</cellXfs>") or ""
    local index = 0
    for attributes in cellXfs:gmatch("<xf%s+([^>]-)/>") do
        local formatId = tonumber(xmlAttribute(attributes, "numFmtId")) or 0
        styles[index] = formats[formatId] == true
        index = index + 1
    end
    return styles
end

local function parseWorksheet(xml, strings, currencyStyleMap)
    local headers, rowValues, currencyColumns = {}, {}, {}
    local maximumColumn, maximumRow = 0, 1
    for attributes, body in xml:gmatch("<row([^>]*)>([%s%S]-)</row>") do
        local rowNumber = tonumber(xmlAttribute(attributes, "r")) or (maximumRow + 1)
        if rowNumber > MAX_ROWS + 1 then
            return nil, "A planilha Excel excede o limite de 100.000 linhas."
        end
        maximumRow = math.max(maximumRow, rowNumber)
        local cells = {}
        local position = 1
        while true do
            local start = body:find("<c", position, true)
            if not start then break end
            local tagEnd = body:find(">", start, true)
            if not tagEnd then break end
            local cellAttributes = body:sub(start + 2, tagEnd - 1)
            local empty = cellAttributes:match("/%s*$") ~= nil
            local cellBody, nextPosition
            if empty then
                cellAttributes = cellAttributes:gsub("/%s*$", "")
                cellBody, nextPosition = "", tagEnd + 1
            else
                local closeStart = body:find("</c>", tagEnd + 1, true)
                if not closeStart then
                    return nil, "Uma célula no arquivo Excel não foi fechada."
                end
                cellBody = body:sub(tagEnd + 1, closeStart - 1)
                nextPosition = closeStart + 4
            end
            local reference = xmlAttribute(cellAttributes, "r")
            local col = reference and columnIndex(reference)
            if col then
                if col > MAX_COLUMNS then
                    return nil, "A planilha Excel excede o limite de 1.024 colunas."
                end
                maximumColumn = math.max(maximumColumn, col)
                cells[col] = readCellValue(cellAttributes, cellBody, strings)
                local styleIndex = tonumber(xmlAttribute(cellAttributes, "s"))
                if styleIndex and currencyStyleMap[styleIndex] and type(cells[col]) == "number" then
                    currencyColumns[col] = true
                end
            end
            position = nextPosition
        end
        if rowNumber == 1 then
            headers = cells
        elseif rowNumber > 1 then
            rowValues[rowNumber - 1] = cells
        end
    end

    if maximumColumn == 0 or next(headers) == nil then
        return nil, "A primeira aba do arquivo Excel não tem uma linha de cabeçalho."
    end
    if maximumColumn * math.max(0, maximumRow - 1) > MAX_CELLS then
        return nil, "A planilha Excel excede o limite de 5 milhões de células."
    end

    local columns = {}
    for col = 1, maximumColumn do
        local name = headers[col]
        if type(name) ~= "string" or name == "" then
            name = "Coluna " .. tostring(col)
        else
            name = tostring(name)
        end
        local kind = "texto"
        for row = 2, maximumRow do
            local value = rowValues[row - 1] and rowValues[row - 1][col]
            if value ~= nil and value ~= "" then
                if type(value) == "number" then
                    kind = "numero"
                elseif type(value) == "boolean" then
                    kind = "checkbox"
                end
                break
            end
        end
        columns[col] = {
            name = name,
            width = 180,
            type = kind,
            format = currencyColumns[col] and "moeda" or nil
        }
    end

    local rows = {}
    for sourceRow = 2, maximumRow do
        local source = rowValues[sourceRow - 1] or {}
        local row = {}
        for col = 1, maximumColumn do
            local value = source[col]
            if value == nil then
                value = columns[col].type == "checkbox" and false or ""
            end
            row[col] = value
        end
        rows[#rows + 1] = row
    end
    return {name = "Planilha importada do Excel", columns = columns, rows = rows}
end

local function importXlsx(data)
    local entries, err = zipEntries(data)
    if not entries then return nil, err end

    local workbook, workbookError = unzipEntry(data, entries["xl/workbook.xml"])
    if not workbook then return nil, workbookError end
    local relationshipId
    for attributes in workbook:gmatch("<sheet%s+([^>]-)/?>") do
        relationshipId = xmlAttribute(attributes, "r:id")
        if relationshipId then break end
    end
    if not relationshipId then
        return nil, "O arquivo Excel não possui uma aba que possa ser aberta."
    end

    local relationships, relationshipError = unzipEntry(data, entries["xl/_rels/workbook.xml.rels"])
    if not relationships then return nil, relationshipError end
    local worksheetPath
    for attributes in relationships:gmatch("<Relationship%s+([^>]-)/>") do
        if xmlAttribute(attributes, "Id") == relationshipId then
            local target = xmlAttribute(attributes, "Target")
            if target then worksheetPath = resolveTarget(target) end
            break
        end
    end
    if not worksheetPath then
        return nil, "Não foi possível localizar a primeira aba do arquivo Excel."
    end

    local worksheet, worksheetError = unzipEntry(data, entries[worksheetPath])
    if not worksheet then return nil, worksheetError end
    local strings = {}
    if entries["xl/sharedStrings.xml"] then
        local xml, stringsError = unzipEntry(data, entries["xl/sharedStrings.xml"])
        if not xml then return nil, stringsError end
        strings = sharedStrings(xml)
    end
    local styles = {}
    if entries["xl/styles.xml"] then
        local xml, stylesError = unzipEntry(data, entries["xl/styles.xml"])
        if not xml then return nil, stylesError end
        styles = currencyStyles(xml)
    end
    return parseWorksheet(worksheet, strings, styles)
end

function Import.load(path)
    if type(path) ~= "string" or path:gsub("%s", "") == "" then
        return nil, "Digite o caminho completo do arquivo."
    end
    local extension = path:match("%.([^%.\\/]+)$")
    extension = extension and extension:lower()
    if extension ~= "plany" and extension ~= "xlsx" then
        return nil, "Formato não suportado. Escolha um arquivo .plany ou .xlsx."
    end
    local contents, err = readFile(path)
    if not contents then return nil, err end
    if extension == "plany" then
        local data, parseError = parseJson(contents)
        if not data then
            return nil, "Arquivo .plany inválido: " .. tostring(parseError)
        end
        return validatePlany(data)
    else
        local imported, importError = importXlsx(contents)
        if not imported then return nil, importError end
        local filename = path:gsub("\\", "/"):match("([^/]+)$") or "Planilha"
        imported.name = filename:gsub("%.[^%.]*$", "")
        return imported
    end
end

return Import
