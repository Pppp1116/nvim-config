-- Feature extraction for an existing Blink menu. Pass the original menu order,
-- the typed prefix and the user's acceptance counts keyed by completion identity.
local M = {}
local semantic = require("customcomplete.semantic")
local syntax = require("customcomplete.syntax")

function M.acceptance_key(item)
    local details = type(item.labelDetails) == 'table' and item.labelDetails or {}
    return vim.json.encode({
        item.source_id or '', item.client_name or '', item.kind or 0, item.label,
        details.description or '', details.detail or '', item.detail or '',
    })
end

local function common_prefix_length(a, b)
    local a_pos = vim.str_utf_pos(a)
    local b_pos = vim.str_utf_pos(b)

    for i = 1, math.min(#a_pos, #b_pos) do
        local a_char = a:sub(a_pos[i], (a_pos[i + 1] or #a + 1) - 1)
        local b_char = b:sub(b_pos[i], (b_pos[i + 1] or #b + 1) - 1)

        if a_char ~= b_char then
            return i - 1
        end
    end

    return math.min(#a_pos, #b_pos)
end

function M.buffer_counts(bufnr, cursor)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, cursor[1], false)
    -- Exclude the incomplete identifier at the cursor. Only preceding text is counted.
    lines[#lines] = (lines[#lines] or ''):sub(1, cursor[2]):gsub('[A-Za-z_0-9]+$', '')
    local counts = {}
    for word in table.concat(lines, '\n'):gmatch('%f[%w_][A-Za-z_][A-Za-z_0-9]*%f[^%w_]') do
        counts[word] = (counts[word] or 0) + 1
    end
    return counts
end

function M.extract(items, query, accepted_counts, bufnr, cursor)
    local counts = M.buffer_counts(bufnr, cursor)
    local features = {}
    local query_length = vim.str_utfindex(query, 'utf-32')
    local lower_query = vim.fn.tolower(query)
    local syntax_context = syntax.at_cursor(bufnr, cursor)
    local language = vim.bo[bufnr].filetype
    local file = vim.api.nvim_buf_get_name(bufnr)
    local current = language == "python" and semantic.python_module(file) or nil
    for rank, item in ipairs(items) do
        local label = item.label
        features[rank] = {
            score = item.score or 0,
            display_rank = rank,
            previous_acceptance_count = accepted_counts[M.acceptance_key(item)] or 0,
            exact = item.exact == true,
            buffer_occurrence_count = counts[label] or 0,
            candidate_length = vim.str_utfindex(label, 'utf-32'),
            query_length = query_length,
            common_prefix_length = common_prefix_length(query, label),
            case_insensitive_common_prefix_length = common_prefix_length(lower_query, vim.fn.tolower(label)),
            completion_kind = item.source_id == 'lsp' and type(item.kind) == 'number'
                and item.kind % 1 == 0 and item.kind >= 1 and item.kind <= 25 and item.kind or -1,
            syntax_context = syntax_context,
        }
        for name, value in pairs(semantic.extract(item, language, file, current)) do
            features[rank][name] = value
        end
    end
    return features
end

return M
