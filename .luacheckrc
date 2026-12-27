-- Neovim embeds LuaJIT and exposes its API through the vim global.
std = "luajit"
globals = { "vim" }
-- Keep this check focused on correctness, not line wrapping.
max_line_length = false
max_code_line_length = false
max_string_line_length = false
max_comment_line_length = false
