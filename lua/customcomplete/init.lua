-- Integrate after Blink setup. The hook runs after Blink's existing fuzzy
-- sorts and max-items limits, but before Blink publishes its displayed menu.
local M = {}

function M.setup(opts)
    if M.configured then return end
    local list = require('blink.cmp.completion.list')
    local logger = require('customcomplete.logger')
    local ranker = require('customcomplete.ranker')
    local loaded, model = pcall(ranker.load, opts.model)
    if not loaded then
        vim.notify_once('CustomComplete model unavailable: ' .. tostring(model), vim.log.levels.WARN)
        model = nil
    end

    logger.set_managed()
    local blink_fuzzy = list.fuzzy
    list.fuzzy = function(context, items_by_source)
        local original = blink_fuzzy(context, items_by_source)
        local ok, rows = pcall(logger.capture, context, original)
        if not ok then
            vim.notify_once('CustomComplete logging unavailable: ' .. tostring(rows), vim.log.levels.WARN)
            return original
        end
        if not model or not rows or context.mode ~= 'default' or #original < 2 then
            return original
        end
        local ranked_ok, ranked = pcall(ranker.rank, model, original, rows)
        if not ranked_ok then
            vim.notify_once('CustomComplete ranking unavailable: ' .. tostring(ranked), vim.log.levels.WARN)
            return original
        end
        return ranked
    end

    -- The accept resolves asynchronously. Freeze the original Blink snapshot
    -- at selection time and log it only when Blink confirms successful insertion.
    local blink_accept = list.accept
    list.accept = function(accept_opts)
        accept_opts = accept_opts or {}
        local item = list.items[accept_opts.index or list.selected_item_idx]
        if not item then return blink_accept(accept_opts) end
        local match = logger.match(item)
        local mode = list.context and list.context.mode
        local forwarded = vim.tbl_extend('force', {}, accept_opts)
        forwarded.callback = function(...)
            local ok, err = pcall(logger.record_accept, item, match, mode)
            if not ok then
                vim.notify_once('CustomComplete acceptance logging failed: ' .. tostring(err), vim.log.levels.WARN)
            end
            if accept_opts.callback then accept_opts.callback(...) end
        end
        return blink_accept(forwarded)
    end
    M.configured = true
end

return M
