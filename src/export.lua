local Export = {}

local function xmlEscape(value)
    return tostring(value or "")
        :gsub("[%z\1-\8\11\12\14-\31]", "")
        :gsub("&", "&amp;")
        :gsub("<", "&lt;")
        :gsub(">", "&gt;")
        :gsub('"', "&quot;")
        :gsub("'", "&apos;")
end

local function jsonEscape(value)
    return '"' .. tostring(value or ""):gsub('[%z\1-\31\\"]', function(character)
        local replacements = {
            ['"'] = '\\"',
            ["\\"] = "\\\\",
            ["\b"] = "\\b",
            ["\f"] = "\\f",
            ["\n"] = "\\n",
            ["\r"] = "\\r",
            ["\t"] = "\\t"
        }
        return replacements[character] or string.format("\\u%04x", string.byte(character))
    end) .. '"'
end

local function isFinite(number)
    return number == number and number ~= math.huge and number ~= -math.huge
end

local function jsonValue(value)
    if type(value) == "string" then
        return jsonEscape(value)
    elseif type(value) == "boolean" then
        return value and "true" or "false"
    elseif type(value) == "number" then
        if not isFinite(value) then
            return nil, "A planilha contém um número que não pode ser exportado."
        end
        return string.format("%.17g", value)
    elseif value == nil then
        return "null"
    end
    return nil, "A planilha contém um valor incompatível com o formato Plany."
end

function Export.toPlany(grid)
    local columns = {}
    for columnIndex, column in ipairs(grid.columns) do
        local calculation = "null"
        if column.calculation then
            calculation = string.format(
                '{"operation":%d,"leftColumn":%d,"rightColumn":%d}',
                column.calculation.operation,
                column.calculation.leftColumn,
                column.calculation.rightColumn
            )
        end
        columns[columnIndex] = string.format(
            '{"name":%s,"width":%s,"type":%s,"format":%s,"progress":%s,"calculation":%s}',
            jsonEscape(column.name),
            tostring(column.width),
            jsonEscape(column.type),
            column.format and jsonEscape(column.format) or "null",
            column.progress and "true" or "false",
            calculation
        )
    end

    local rows = {}
    for rowIndex, row in ipairs(grid.rows) do
        local values = {}
        for columnIndex = 1, #grid.columns do
            local encoded, err = jsonValue(row[columnIndex])
            if not encoded then
                return nil, err
            end
            values[columnIndex] = encoded
        end
        rows[rowIndex] = "[" .. table.concat(values, ",") .. "]"
    end

    return string.format(
        '{"format":"plany","version":1,"name":%s,"columns":[%s],"rows":[%s]}',
        jsonEscape(grid.name),
        table.concat(columns, ","),
        table.concat(rows, ",")
    )
end

local function columnName(index)
    local result = ""
    while index > 0 do
        local remainder = (index - 1) % 26
        result = string.char(65 + remainder) .. result
        index = math.floor((index - 1) / 26)
    end
    return result
end

local function spreadsheetCell(reference, value, column)
    local style = column.format == "moeda" and ' s="1"' or ""
    if type(value) == "number" and isFinite(value) then
        return '<c r="' .. reference .. '"' .. style .. '><v>'
            .. string.format("%.17g", value) .. "</v></c>"
    elseif type(value) == "boolean" then
        return '<c r="' .. reference .. '" t="b"><v>' .. (value and "1" or "0") .. "</v></c>"
    end
    return '<c r="' .. reference .. '" t="inlineStr"><is><t xml:space="preserve">'
        .. xmlEscape(value) .. "</t></is></c>"
end

local function makeWorksheet(grid)
    local rows = {}
    local headers = {}
    for columnIndex, column in ipairs(grid.columns) do
        headers[columnIndex] = spreadsheetCell(columnName(columnIndex) .. "1", column.name, {})
    end
    rows[1] = '<row r="1">' .. table.concat(headers) .. "</row>"

    for rowIndex, row in ipairs(grid.rows) do
        local cells = {}
        for columnIndex, column in ipairs(grid.columns) do
            cells[columnIndex] = spreadsheetCell(
                columnName(columnIndex) .. tostring(rowIndex + 1),
                row[columnIndex],
                column
            )
        end
        rows[rowIndex + 1] = '<row r="' .. tostring(rowIndex + 1) .. '">'
            .. table.concat(cells) .. "</row>"
    end

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        .. '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        .. "<sheetData>" .. table.concat(rows) .. "</sheetData></worksheet>"
end

local bitLibrary = bit32
if not bitLibrary then
    local loaded, library = pcall(require, "bit")
    if loaded then
        bitLibrary = library
    end
end

local function xor32(left, right)
    if bitLibrary then
        local result = bitLibrary.bxor(left, right)
        return result < 0 and result + 4294967296 or result
    end
    local result, bitValue = 0, 1
    for _ = 1, 32 do
        if left % 2 ~= right % 2 then
            result = result + bitValue
        end
        left, right, bitValue = math.floor(left / 2), math.floor(right / 2), bitValue * 2
    end
    return result
end

local crcTable = {}
for index = 0, 255 do
    local value = index
    for _ = 1, 8 do
        if value % 2 == 1 then
            value = xor32(math.floor(value / 2), 3988292384)
        else
            value = math.floor(value / 2)
        end
    end
    crcTable[index] = value
end

local function crc32(data)
    local crc = 4294967295
    for index = 1, #data do
        local tableIndex = xor32(crc % 256, data:byte(index))
        crc = xor32(math.floor(crc / 256), crcTable[tableIndex])
    end
    return xor32(crc, 4294967295)
end

local function u16(value)
    return string.char(value % 256, math.floor(value / 256) % 256)
end

local function u32(value)
    return u16(value % 65536) .. u16(math.floor(value / 65536))
end

local function zipStore(files)
    local localRecords, centralRecords = {}, {}
    local offset = 0
    for _, file in ipairs(files) do
        local name, data = file[1], file[2]
        local checksum = crc32(data)
        local localHeader = u32(67324752) .. u16(20) .. u16(0) .. u16(0) .. u16(0) .. u16(0)
            .. u32(checksum) .. u32(#data) .. u32(#data) .. u16(#name) .. u16(0)
            .. name .. data
        local centralHeader = u32(33639248) .. u16(20) .. u16(20) .. u16(0) .. u16(0)
            .. u16(0) .. u16(0) .. u32(checksum) .. u32(#data) .. u32(#data)
            .. u16(#name) .. u16(0) .. u16(0) .. u16(0) .. u16(0) .. u32(0)
            .. u32(offset) .. name
        localRecords[#localRecords + 1] = localHeader
        centralRecords[#centralRecords + 1] = centralHeader
        offset = offset + #localHeader
    end
    local centralDirectory = table.concat(centralRecords)
    local endRecord = u32(101010256) .. u16(0) .. u16(0) .. u16(#files) .. u16(#files)
        .. u32(#centralDirectory) .. u32(offset) .. u16(0)
    return table.concat(localRecords) .. centralDirectory .. endRecord
end

function Export.toXlsx(grid)
    for _, row in ipairs(grid.rows) do
        for columnIndex, value in ipairs(row) do
            if type(value) == "number" and not isFinite(value) then
                return nil, "A planilha contém um número que não pode ser exportado."
            end
        end
    end

    local files = {
        {"[Content_Types].xml", '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            .. '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            .. '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
            .. '<Default Extension="xml" ContentType="application/xml"/>'
            .. '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
            .. '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
            .. '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
            .. "</Types>"},
        {"_rels/.rels", '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            .. '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            .. '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
            .. "</Relationships>"},
        {"xl/workbook.xml", '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            .. '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
            .. ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
            .. '<sheets><sheet name="Planilha" sheetId="1" r:id="rId1"/></sheets></workbook>'},
        {"xl/_rels/workbook.xml.rels", '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            .. '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            .. '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
            .. '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
            .. "</Relationships>"},
        {"xl/styles.xml", '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            .. '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            .. '<numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;R$&quot; #,##0.00"/></numFmts>'
            .. '<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>'
            .. '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
            .. '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
            .. '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
            .. '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
            .. '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs>'
            .. '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
            .. "</styleSheet>"},
        {"xl/worksheets/sheet1.xml", makeWorksheet(grid)}
    }
    return zipStore(files)
end

function Export.filename(name, extension)
    local safeName = tostring(name or "Planilha")
        :gsub('[<>:"/\\|%?%*%z\1-\31]', "_")
        :gsub("%s+$", "")
        :gsub("^%s+", "")
    if safeName == "" then
        safeName = "Planilha"
    end
    return safeName .. extension
end

return Export
