local M = {}

local function code_buffer()
  return vim.bo.filetype ~= '' and vim.bo.buftype == ''
    and vim.api.nvim_get_mode().mode ~= 'c' and vim.fn.win_gettype() ~= 'command'
end

local function combined_score(item)
  if item.source_id == 'lsp' and item.client_name == 'rust-analyzer' then
    local sort_text = item.sortText
    if type(sort_text) == 'string' and #sort_text == 8 and sort_text:match('^%x+$') then
      -- rust-analyzer encodes relevance in descending order in its hexadecimal
      -- sort text. Anchor ordinary suggestions at zero to retain source offsets.
      local relevance = 0x7ffffff6 - tonumber(sort_text, 16)
      if math.abs(relevance) <= 256 then return item.score + relevance * 0.25 end
    end
  end
  return item.score
end

function M.compare(a, b)
  local score_a, score_b = combined_score(a), combined_score(b)
  if score_a ~= score_b then return score_a > score_b end
end

function M.max_typos(keyword)
  return code_buffer() and math.floor(#keyword / 4) or 0
end

function M.sorts()
  local code = code_buffer()
  -- Blink resolves this callback immediately before reading the proximity flag.
  -- Keep the nearby-word boost scoped to ordinary file buffers.
  require('blink.cmp.config').fuzzy.use_proximity = code
  if code and vim.bo.filetype == 'rust' then return { 'exact', M.compare, 'sort_text', 'score', 'label' } end
  if vim.bo.filetype == 'rust' then return { 'exact', 'sort_text', 'score', 'label' } end
  return { 'exact', 'score', 'sort_text', 'label' }
end

return M
