-- Turn pi's external-editor buffers (Ctrl+G writes <tmpdir>/pi-editor-*/prompt.md)
-- into a proper prompt editor. See lua/prompt-editor.lua.

local au = vim.api.nvim_create_autocmd

au({ 'BufReadPost', 'BufNewFile' }, {
  desc = 'Prompt editor for pi external editor',
  callback = function(ev)
    local prompt_editor = require 'prompt-editor'
    if prompt_editor.is_prompt_file(ev.match) then prompt_editor.setup(ev.buf) end
  end,
})

-- Re-highlight @paths when a prompt buffer opens in another window.
au('BufWinEnter', {
  desc = 'Prompt editor @path highlighting',
  callback = function(ev)
    if vim.b[ev.buf].prompt_editor then require 'prompt-editor'.attach_window(0) end
  end,
})

vim.api.nvim_create_user_command('PromptEdit', function()
  require 'prompt-editor'.setup(0)
end, { desc = 'Turn the current buffer into a pi prompt editor' })