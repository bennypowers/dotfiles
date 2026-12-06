--- Prompt editor for pi's external editor (Ctrl+G / `app.editor.external`).
---
--- pi writes the prompt to `<tmpdir>/pi-editor-XXXXXX/prompt.md` and spawns
--- `$EDITOR` on it, inheriting pi's cwd. When nvim opens that file we turn
--- the buffer into a comfortable prompt editor:
---
---   * markdown highlighting (treesitter) plus `@path` mention highlighting
---   * fuzzy `@` path completion from `git ls-files` (walks the tree as
---     fallback), popping the native completion menu as you type
---   * live word/char count in the lualine status bar, `<C-s>` to save and
---     hand back
---   * prose-friendly options: wrap, no comments, no swapfile, no modeline

local M = {}

M.AT_PATTERN = '@\\w[\\w._~/-]\\+'

--- True when path looks like pi's external-editor temp file.
function M.is_prompt_file(path)
  if not path or path == '' then return false end
  local normalized = vim.fs.normalize(path)
  if vim.fn.fnamemodify(normalized, ':t') ~= 'prompt.md' then return false end
  local dir = vim.fs.dirname(normalized)
  return dir ~= nil and dir:match('pi%-editor%-.+$') ~= nil
end

-- ---------------------------------------------------------------------------
-- file candidates for @ completion
-- ---------------------------------------------------------------------------

local file_cache = { at = 0, files = nil }
local CACHE_TTL_MS = 10000
local MAX_WALKED_FILES = 20000
local MAX_WALK_DEPTH = 32
local MAX_SUGGESTIONS = 25

local SKIP_DIRS = {
  ['.git'] = true,
  node_modules = true,
  dist = true,
  build = true,
  target = true,
  ['.venv'] = true,
  __pycache__ = true,
}

local function walk(root)
  local files, count = {}, 0
  local visited = {}
  local function scan(dir, depth)
    if count >= MAX_WALKED_FILES or depth > MAX_WALK_DEPTH then return end
    -- guard against symlink loops
    local real = vim.uv.fs_realpath(dir)
    if real then
      if visited[real] then return end
      visited[real] = true
    end
    local fs = vim.loop.fs_scandir(dir)
    if not fs then return end
    while true do
      local name, type_ = vim.loop.fs_scandir_next(fs)
      if not name then break end
      if SKIP_DIRS[name] then
        -- skip
      elseif type_ == 'directory' then
        scan(dir .. '/' .. name, depth + 1)
      elseif type_ == 'file' then
        count = count + 1
        files[#files + 1] = vim.fs.relpath(root, dir .. '/' .. name)
      end
    end
  end
  scan(root, 0)
  return files
end

--- Git-tracked (plus untracked, non-ignored) files, falling back to a
--- bounded directory walk. Cached regardless of source.
local function collect_files(cwd)
  local now = vim.uv.now()
  if file_cache.files and now - file_cache.at < CACHE_TTL_MS then
    return file_cache.files
  end
  local files
  local out = vim.fn.systemlist({ 'git', '-C', cwd, 'ls-files', '--cached', '--others', '--exclude-standard' })
  if vim.v.shell_error == 0 and #out > 0 then files = out end
  if not files then files = walk(cwd) end
  file_cache = { at = now, files = files }
  return files
end

local function candidates(cwd, query)
  local files = collect_files(cwd)
  if not files or #files == 0 then return {} end

  local scored = {}
  local q = query:lower()
  for _, file in ipairs(files) do
    local lower = file:lower()
    local score
    if q == '' then
      score = 1
    else
      -- subsequence match: prefix and consecutive-run bonuses
      local qi, prev = 1, 0
      for i = 1, #lower do
        if lower:sub(i, i) == q:sub(qi, qi) then
          score = (score or 0) + 1 + (i == prev + 1 and 3 or 0) + (i == 1 and 5 or 0)
          prev = i
          qi = qi + 1
          if qi > #q then break end
        end
      end
      if qi <= #q then
        score = nil -- incomplete match
      else
        score = score - #file * 0.001 -- prefer shorter paths on ties
      end
    end
    if score then scored[#scored + 1] = { score = score, file = file } end
  end

  table.sort(scored, function(a, b) return a.score > b.score end)

  local items = {}
  for i = 1, math.min(MAX_SUGGESTIONS, #scored) do
    items[i] = scored[i].file
  end
  return items
end

-- ---------------------------------------------------------------------------
-- @ completion
-- ---------------------------------------------------------------------------

--- Token like `@src/for` directly before the cursor, or nil.
local function at_token(line, col)
  return line:sub(1, col):match('@[%w._~%-/]*$')
end

--- Pop the native completion menu for the `@path` token before the cursor.
function M.complete()
  if vim.fn.pumvisible() == 1 then return end
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2] -- 0-based, after last typed char
  local token = at_token(line, col)
  if not token then return end

  local items = candidates(vim.fn.getcwd(), token:sub(2))
  if #items == 0 then return end

  -- 1-based column where the token starts
  local startcol = vim.fn.col('.') - #token + 1
  if startcol < 1 then return end
  -- items are bare paths: vim keeps the non-keyword `@` and replaces only
  -- the keyword portion after it with the chosen item
  pcall(vim.fn.complete, startcol, items)
end

-- ---------------------------------------------------------------------------
-- highlight + stats
-- ---------------------------------------------------------------------------

function M.attach_window(win)
  if win == 0 then win = vim.api.nvim_get_current_win() end
  local buf = vim.api.nvim_win_get_buf(win)
  if not vim.b[buf].prompt_editor then return end
  if vim.b[buf].prompt_match_win == win then return end
  vim.b[buf].prompt_match_win = win
  vim.fn.matchadd('PromptEditorAtPath', M.AT_PATTERN, -1, win)
end

--- Ruler suffix: `12w · 340c`.
function M.stats()
  local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')
  local words = 0
  for _ in text:gmatch('%S+') do words = words + 1 end
  return ('%dw · %dc'):format(words, #text)
end

-- ---------------------------------------------------------------------------
-- setup
-- ---------------------------------------------------------------------------

function M.setup(buf)
  buf = buf == 0 and vim.api.nvim_get_current_buf() or buf
  if vim.b[buf].prompt_editor then return end
  vim.b[buf].prompt_editor = true

  vim.bo[buf].swapfile = false
  vim.bo[buf].modeline = false
  vim.bo[buf].textwidth = 0
  vim.bo[buf].formatoptions = 'nj'
  vim.wo[0].wrap = true
  vim.wo[0].colorcolumn = ''

  -- `@path` highlighting, scoped to windows showing this buffer
  vim.api.nvim_set_hl(0, 'PromptEditorAtPath', { default = true, link = '@markup.link' })
  M.attach_window(0)

  -- `@` completion as you type
  vim.api.nvim_create_autocmd('TextChangedI', {
    buffer = buf,
    callback = M.complete,
  })

  -- save and hand the prompt back to pi (exit 0)
  vim.keymap.set({ 'n', 'i' }, '<C-s>', '<cmd>update<bar>quit<cr>',
    { buffer = buf, desc = 'Save prompt and return to pi' })
end

return M