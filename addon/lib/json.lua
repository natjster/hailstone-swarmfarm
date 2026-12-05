-- A small, strict JSON encoder and decoder for shared profiles.
--
-- Shared text comes from other people, so it is only ever read as data: this parser walks the
-- characters itself and never hands text to Lua to run (Hailstone has no `load` anyway). It refuses
-- input over MAX_BYTES, nesting deeper than MAX_DEPTH and more than MAX_NODES values, so a hostile
-- paste cannot make it work for long. Pure: no Hailstone globals.

local M = {}

M.MAX_BYTES = 65535
M.MAX_DEPTH = 12
M.MAX_NODES = 6000

-- ------------------------------------------------------------------ encode

local ESCAPES = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f', ['\n'] = '\\n',
    ['\r'] = '\\r', ['\t'] = '\\t' }

local function encode_string(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
        return ESCAPES[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

-- A table whose keys are exactly 1..n is an array; any other table is an object with string keys.
local function is_array(t)
    local n = 0
    for k in pairs(t) do
        if math.type(k) ~= "integer" or k < 1 then return false end
        n = n + 1
    end
    for i = 1, n do
        if t[i] == nil then return false end
    end
    return true, n
end

local function encode_value(v, depth, out)
    if depth > M.MAX_DEPTH then error("too deeply nested", 0) end
    local t = type(v)
    if t == "nil" then
        out[#out + 1] = "null"
    elseif t == "boolean" then
        out[#out + 1] = v and "true" or "false"
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then error("not a finite number", 0) end
        if math.type(v) == "integer" then
            out[#out + 1] = string.format("%d", v)
        else
            out[#out + 1] = string.format("%.14g", v)
        end
    elseif t == "string" then
        out[#out + 1] = encode_string(v)
    elseif t == "table" then
        local arr, n = is_array(v)
        if arr and n > 0 then
            out[#out + 1] = "["
            for i = 1, n do
                if i > 1 then out[#out + 1] = "," end
                encode_value(v[i], depth + 1, out)
            end
            out[#out + 1] = "]"
        else
            local keys = {}
            for k in pairs(v) do
                if type(k) ~= "string" then error("object keys must be strings", 0) end
                keys[#keys + 1] = k
            end
            table.sort(keys) -- the same profile always gives the same text
            out[#out + 1] = "{"
            for i, k in ipairs(keys) do
                if i > 1 then out[#out + 1] = "," end
                out[#out + 1] = encode_string(k)
                out[#out + 1] = ":"
                encode_value(v[k], depth + 1, out)
            end
            out[#out + 1] = "}"
        end
    else
        error("cannot encode a " .. t, 0)
    end
end

-- Returns the JSON text, or nil and why.
function M.encode(value)
    local out = {}
    local ok, err = pcall(encode_value, value, 1, out)
    if not ok then return nil, err end
    return table.concat(out)
end

-- ------------------------------------------------------------------ decode

local Parser = {}
Parser.__index = Parser

function Parser:fail(msg)
    error(string.format("%s at character %d", msg, self.pos), 0)
end

function Parser:skip()
    self.pos = self.text:find("[^ \t\r\n]", self.pos) or (#self.text + 1)
end

function Parser:count()
    self.nodes = self.nodes + 1
    if self.nodes > M.MAX_NODES then self:fail("too many values") end
end

local function utf8_char(code)
    if code < 0x80 then return string.char(code) end
    if code < 0x800 then
        return string.char(0xC0 | (code >> 6), 0x80 | (code & 0x3F))
    end
    return string.char(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F))
end

local SIMPLE = { ['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t' }

function Parser:string()
    local text, pos = self.text, self.pos + 1 -- past the opening quote
    local parts = {}
    while true do
        local stop = text:find('["\\%c]', pos)
        if not stop then self.pos = pos; self:fail("unterminated string") end
        parts[#parts + 1] = text:sub(pos, stop - 1)
        local c = text:sub(stop, stop)
        if c == '"' then
            self.pos = stop + 1
            return table.concat(parts)
        elseif c == "\\" then
            local e = text:sub(stop + 1, stop + 1)
            if SIMPLE[e] then
                parts[#parts + 1] = SIMPLE[e]
                pos = stop + 2
            elseif e == "u" then
                local hex = text:sub(stop + 2, stop + 5)
                if not hex:match("^%x%x%x%x$") then self.pos = stop; self:fail("bad \\u escape") end
                local code = tonumber(hex, 16)
                -- Surrogates (characters outside the basic plane) are not needed for profiles.
                if code >= 0xD800 and code <= 0xDFFF then self.pos = stop; self:fail("unsupported character") end
                parts[#parts + 1] = utf8_char(code)
                pos = stop + 6
            else
                self.pos = stop
                self:fail("bad escape")
            end
        else
            self.pos = stop
            self:fail("control character in string")
        end
    end
end

function Parser:number()
    local s, e = self.text:find("^-?%d+%.?%d*[eE]?[-+]?%d*", self.pos)
    if not s then self:fail("bad number") end
    local raw = self.text:sub(s, e)
    if not raw:match("^-?%d+$") and not raw:match("^-?%d+%.%d+$") and not raw:match("^-?%d+%.?%d*[eE][-+]?%d+$") then
        self:fail("bad number")
    end
    local v = math.tointeger(tonumber(raw)) or tonumber(raw)
    if not v or v ~= v or v == math.huge or v == -math.huge then self:fail("bad number") end
    self.pos = e + 1
    return v
end

function Parser:value(depth)
    if depth > M.MAX_DEPTH then self:fail("too deeply nested") end
    self:count()
    self:skip()
    local c = self.text:sub(self.pos, self.pos)
    if c == "{" then
        local obj = {}
        self.pos = self.pos + 1
        self:skip()
        if self.text:sub(self.pos, self.pos) == "}" then
            self.pos = self.pos + 1
            return obj
        end
        while true do
            self:skip()
            if self.text:sub(self.pos, self.pos) ~= '"' then self:fail("expected a key") end
            local key = self:string()
            self:skip()
            if self.text:sub(self.pos, self.pos) ~= ":" then self:fail("expected ':'") end
            self.pos = self.pos + 1
            obj[key] = self:value(depth + 1)
            self:skip()
            local d = self.text:sub(self.pos, self.pos)
            self.pos = self.pos + 1
            if d == "}" then return obj end
            if d ~= "," then self.pos = self.pos - 1; self:fail("expected ',' or '}'") end
        end
    elseif c == "[" then
        local arr = {}
        self.pos = self.pos + 1
        self:skip()
        if self.text:sub(self.pos, self.pos) == "]" then
            self.pos = self.pos + 1
            return arr
        end
        while true do
            arr[#arr + 1] = self:value(depth + 1)
            self:skip()
            local d = self.text:sub(self.pos, self.pos)
            self.pos = self.pos + 1
            if d == "]" then return arr end
            if d ~= "," then self.pos = self.pos - 1; self:fail("expected ',' or ']'") end
        end
    elseif c == '"' then
        return self:string()
    elseif c == "-" or c:match("%d") then
        return self:number()
    elseif self.text:sub(self.pos, self.pos + 3) == "true" then
        self.pos = self.pos + 4
        return true
    elseif self.text:sub(self.pos, self.pos + 4) == "false" then
        self.pos = self.pos + 5
        return false
    elseif self.text:sub(self.pos, self.pos + 3) == "null" then
        self.pos = self.pos + 4
        return nil
    end
    self:fail("unexpected character")
end

-- Returns the value, or nil and why. Never runs any of the text.
function M.decode(text)
    if type(text) ~= "string" then return nil, "not text" end
    if #text > M.MAX_BYTES then return nil, "text is too long" end
    local p = setmetatable({ text = text, pos = 1, nodes = 0 }, Parser)
    local ok, v = pcall(function()
        local value = p:value(1)
        p:skip()
        if p.pos <= #text then p:fail("extra text after the value") end
        return value
    end)
    if not ok then return nil, v end
    return v
end

return M
