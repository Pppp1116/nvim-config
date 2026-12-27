-- Load a folded-normalization checkpoint exported as JSON. LuaJIT performs
-- the dense forward pass locally, with no subprocess or LSP call per menu.
local M = {}

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

function M.load(path)
    local file = assert(io.open(path, 'r'))
    local contents = file:read('*a')
    file:close()
    local model = vim.json.decode(contents)
    assert(type(model.features) == 'table' and #model.features > 0, 'missing model feature order')
    assert(type(model.layers) == 'table' and #model.layers > 0, 'missing model layers')
    local width = #model.features
    for _, layer in ipairs(model.layers) do
        assert(#layer.weight == #layer.bias and #layer.bias > 0, 'invalid model layer dimensions')
        for index, row in ipairs(layer.weight) do
            assert(#row == width and finite(layer.bias[index]), 'invalid model layer')
            for _, value in ipairs(row) do assert(finite(value), 'invalid model weight') end
        end
        width = #layer.bias
    end
    assert(width == 1, 'model must have one output')
    return model
end

function M.scores(model, rows)
    local scores, a, b = {}, {}, {}
    for i, row in ipairs(rows) do
        local input = {}
        for j, name in ipairs(model.features) do
            local value = row[name]
            if type(value) == 'boolean' then value = value and 1 or 0 end
            assert(finite(value), 'missing or invalid feature: ' .. name)
            input[j] = value
        end
        local current, output = input, a
        for layer_index, layer in ipairs(model.layers) do
            for j, weight in ipairs(layer.weight) do
                local value = layer.bias[j]
                for k = 1, #weight do value = value + weight[k] * current[k] end
                output[j] = layer_index < #model.layers and math.max(0, value) or value
            end
            current = output
            output = output == a and b or a
        end
        assert(finite(current[1]), 'non-finite model score')
        scores[i] = current[1]
    end
    return scores
end

function M.rank(model, items, rows)
    assert(#items == #rows, 'candidate count mismatch')
    local scores = M.scores(model, rows)
    local order, ranked = {}, {}
    for i = 1, #items do order[i] = i end
    table.sort(order, function(a, b)
        if scores[a] == scores[b] then return a < b end
        return scores[a] > scores[b]
    end)
    for i, index in ipairs(order) do ranked[i] = items[index] end
    return ranked
end

return M
