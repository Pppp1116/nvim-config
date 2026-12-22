local ranking = require('completion_ranking')
local config = require('blink.cmp.config').fuzzy
local fuzzy = require('blink.cmp.fuzzy')

local function item(score, sort_text, source, client)
  return { score = score, sortText = sort_text, source_id = source or 'lsp',
    client_name = client or 'rust-analyzer' }
end

-- Semantic relevance can break a close fuzzy match, but a much better
-- lexical match still wins. Unknown formats and other sources use raw scores.
local ordinary = item(30, '7ffffff6')
local relevant = item(25, '7fffffd6')
assert(ranking.compare(relevant, ordinary), 'semantic bonus did not improve the match')
assert(ranking.compare(item(40, '7ffffff6'), relevant), 'semantic bonus overwhelmed a strong fuzzy match')
assert(ranking.compare(item(31, 'ordinary'), ordinary), 'unrecognized sort text did not fall back to fuzzy score')
assert(ranking.compare(ordinary, item(29, '00000000')), 'unexpected numeric sort text distorted ranking')
assert(ranking.compare(ordinary, item(29, '7fffffd6', 'path')), 'path candidate received an LSP relevance bonus')
assert(ranking.compare(ordinary, item(29, '7fffffd6', 'lsp', 'clangd')), 'another LSP received a Rust bonus')

local function check_matcher()
  assert(vim.wait(2000, function() return fuzzy.implementation_type == 'rust' end, 20), 'expected Blink native matcher')
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  vim.bo.filetype = 'rust'
  assert(vim.deep_equal(config.sorts(), { 'exact', ranking.compare, 'sort_text', 'score', 'label' }))
  assert(config.use_proximity and not config.frecency.enabled, 'wrong Rust score boosts')
  assert(config.max_typos('abc') == 0 and config.max_typos('abcd') == 1 and config.max_typos('abcdefgh') == 2,
    'wrong Rust typo budget')

  local items = { { label = 'write', filterText = 'write', sortText = '7ffffff6', kind = 3,
    source_id = 'lsp', client_name = 'rust-analyzer' } }
  assert(#fuzzy.fuzzy('wrxe', 4, { lsp = items }, 'prefix') == 1, 'Rust typo was not recovered')

  vim.lsp.enable({ 'clangd', 'basedpyright', 'ruff', 'lua_ls', 'asm_lsp' }, false)
  for _, language in ipairs({ 'c', 'cpp', 'python', 'lua', 'asm', 'llvm', 'sh', 'json' }) do
    vim.bo.filetype = language
    assert(vim.deep_equal(config.sorts(), { 'exact', 'score', 'sort_text', 'label' }))
    assert(config.use_proximity and config.max_typos('abcdefgh') == 2, language .. ': shared ranking not enabled')
    assert(#fuzzy.fuzzy('wrxe', 4, { lsp = items }, 'prefix') == 1, language .. ': typo was not recovered')
  end

  vim.bo.buftype = 'nofile'
  assert(vim.deep_equal(config.sorts(), { 'exact', 'score', 'sort_text', 'label' }))
  assert(not config.use_proximity and config.max_typos('abcdefgh') == 0, 'file ranking leaked into a special buffer')
  assert(#fuzzy.fuzzy('wrxe', 4, { lsp = items }, 'prefix') == 0, 'special buffer typo matching changed')
end

vim.defer_fn(function()
  local ok, err = xpcall(check_matcher, debug.traceback)
  if not ok then vim.api.nvim_err_writeln(err); vim.cmd.cquit() end
  print('Shared completion ranking, Rust relevance, typo recovery and buffer isolation passed')
  vim.cmd('qa!')
end, 20)
