-- Stable categorical values shared by replay and live extraction.
local M = {
    unknown = -1,
    expression = 1,
    type_annotation = 2,
    member_access = 3,
    import = 4,
    declaration = 5,
    path_access = 6,
}

local function set(words)
    local result = {}
    for word in words:gmatch('%S+') do result[word] = true end
    return result
end

local imports = set([[
import_statement import_from_statement future_import_statement aliased_import
import_declaration import_spec import_spec_list import_clause import_from
import_header import_alias use_declaration use_list scoped_use_list
preproc_include
]])
local members = set([[
attribute field_expression field_access selector_expression member_expression
optional_member_expression dot_index_expression method_index_expression
member_access_expression
]])
local paths = set([[
scoped_identifier scoped_type_identifier qualified_identifier
qualified_type_identifier path_expression
]])
local types = set([[
type type_identifier primitive_type predefined_type type_annotation
type_arguments type_argument_list generic_type generic_type_with_turbofish
type_parameter type_parameters type_parameter_list type_constraint
reference_type pointer_type array_type tuple_type slice_type function_type
union_type intersection_type nullable_type optional_type type_descriptor
qualified_type type_expression
]])
local declarations = set([[
function_definition function_declaration function_item method_declaration
class_definition class_declaration struct_item enum_item trait_item type_item
type_alias_declaration interface_declaration module_declaration mod_item
variable_declarator let_declaration const_item static_item parameter
typed_parameter typed_default_parameter default_parameter parameter_declaration
short_var_declaration var_spec const_spec field_declaration declarator
assignment named_expression for_statement variable_list
]])
local declaration_fields = set('name pattern declarator left alias')
local type_fields = set('type return_type type_annotation type_parameters')
local expression_fields = set('value right argument arguments condition initializer default_value')
local expressions = set([[
argument_list arguments expression_statement expression_list assignment_statement
call call_expression function_call binary_operator binary_expression unary_operator
unary_expression comparison_operator boolean_operator return_statement
yield_expression await_expression subscript index_expression list dictionary
tuple array_expression struct_expression parenthesized_expression conditional_expression
block compound_statement
]])

local function child_field(parent, child, fields)
    for field in pairs(fields) do
        for _, value in ipairs(parent:field(field)) do
            if value:id() == child:id() then return true end
        end
    end
    return false
end

-- Incomplete edits often become ERROR nodes. Their anonymous grammar
-- tokens still distinguish import, member, path and assignment contexts.
local import_tokens = set('import from use #include')
local declaration_tokens = set('def class fn struct enum trait let var const local function interface type')
local expression_tokens = set('= ( [ return yield await + - * /')
local function error_context(node, row, col)
    local context, previous = M.unknown, nil
    for child in node:iter_children() do
        local start_row, start_col = child:range()
        if start_row > row or (start_row == row and start_col > col) then break end
        local kind = child:type()
        if kind == ';' or kind == '{' or kind == '}' then
            context = M.unknown
        elseif import_tokens[kind] and (kind ~= 'from' or context ~= M.expression) then
            context = M.import
        elseif context ~= M.import then
            if declaration_tokens[kind] then
                context = M.declaration
            elseif kind == '.' or kind == '->' then
                context = M.member_access
            elseif kind == '::' then
                context = M.path_access
            elseif kind == ':' and (context == M.declaration or (context == M.unknown and previous == 'identifier')) then
                context = M.type_annotation
            elseif expression_tokens[kind] then
                context = M.expression
            end
        end
        previous = kind
    end
    return context
end

function M.classify(node, row, col, bufnr)
    if not node then return M.unknown end
    local chain = {}
    while node do
        chain[#chain + 1] = node
        local kind = node:type()
        if kind:match('comment') then return M.unknown end
        if imports[kind] then return M.import end
        if kind == 'function_call' or kind == 'call_expression' then
            local language = vim.bo[bufnr].filetype
            if language == 'lua' or language == 'javascript' or language == 'javascriptreact'
                or language == 'typescript' or language == 'typescriptreact' then
                local callee = node:field('name')[1] or node:field('function')[1]
                if callee and (callee:type() == 'identifier' or callee:type() == 'import') then
                    local name = vim.treesitter.get_node_text(callee, bufnr)
                    if name == 'require' or name == 'import' then return M.import end
                end
            end
        end
        if kind == 'ERROR' and error_context(node, row, col) == M.import then return M.import end
        node = node:parent()
    end
    for i, current in ipairs(chain) do
        local kind = current:type()
        local parent = chain[i + 1]
        if members[kind] or kind == '.' or kind == '->' then
            return M.member_access
        end
        if paths[kind] or kind == '::' then return M.path_access end
        if types[kind] then return M.type_annotation end
        if parent then
            if child_field(parent, current, type_fields) then return M.type_annotation end
            if declarations[parent:type()] and child_field(parent, current, declaration_fields) then
                return M.declaration
            end
            if child_field(parent, current, expression_fields) then return M.expression end
        end
        if expressions[kind] or kind:match('_expression$') then return M.expression end
        if kind == 'ERROR' then return error_context(current, row, col) end
    end
    return M.unknown
end

function M.at_cursor(bufnr, cursor)
    local ok, value = pcall(function()
        local row, col = cursor[1] - 1, cursor[2]
        local parser = vim.treesitter.get_parser(bufnr)
        local trees = parser:parse()
        if not trees or not trees[1] then return M.unknown end
        local root = trees[1]:root()
        -- Completion cursors usually sit just after the typed identifier.
        -- At an empty prefix, a preceding punctuation token may carry context.
        local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
        local node = root:descendant_for_range(row, col, row, col)
        local preceding = line:sub(1, col):match('^.*%S')
        if preceding then
            local anchor = #preceding
            local prior = root:descendant_for_range(row, anchor - 1, row, anchor)
            if prior and prior:type() ~= root:type() then node = prior end
        end
        return M.classify(node, row, col, bufnr)
    end)
    return ok and value or M.unknown
end

return M
