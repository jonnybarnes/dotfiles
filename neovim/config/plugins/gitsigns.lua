vim.pack.add({ 'https://github.com/lewis6991/gitsigns.nvim' })

local git = require('config.git')
local gitsigns = require('gitsigns')

gitsigns.setup()

-- Mapped globally rather than from on_attach. Gitsigns attaches asynchronously,
-- after which-key has already built its keymap tree for the buffer, and
-- which-key only rebuilds that on BufReadPost/BufNew/LspAttach - so
-- buffer-local maps added later never show up in its popup. The gitsigns API
-- no-ops in buffers it hasn't attached to, so global maps are safe.
local function map(mode, lhs, rhs, desc)
  vim.keymap.set(mode, lhs, rhs, { desc = desc })
end

-- Navigation, falling back to vim's own diff motions in diff mode
map('n', ']c', function()
  if vim.wo.diff then
    vim.cmd.normal({ ']c', bang = true })
  else
    gitsigns.nav_hunk('next')
  end
end, 'Next git hunk')

map('n', '[c', function()
  if vim.wo.diff then
    vim.cmd.normal({ '[c', bang = true })
  else
    gitsigns.nav_hunk('prev')
  end
end, 'Previous git hunk')

-- Actions
map('n', '<leader>hs', gitsigns.stage_hunk, 'Stage hunk')
map('n', '<leader>hr', gitsigns.reset_hunk, 'Reset hunk')

map('v', '<leader>hs', function()
  gitsigns.stage_hunk({ vim.fn.line('.'), vim.fn.line('v') })
end, 'Stage selected hunk')

map('v', '<leader>hr', function()
  gitsigns.reset_hunk({ vim.fn.line('.'), vim.fn.line('v') })
end, 'Reset selected hunk')

map('n', '<leader>hS', gitsigns.stage_buffer, 'Stage buffer')
map('n', '<leader>hR', gitsigns.reset_buffer, 'Reset buffer')
map('n', '<leader>hp', gitsigns.preview_hunk, 'Preview hunk')
map('n', '<leader>hd', gitsigns.diffthis, 'Diff against index')

map('n', '<leader>hb', function()
  gitsigns.blame_line({ full = true })
end, 'Blame line')

map('n', '<leader>hq', gitsigns.setqflist, 'Hunks to quickfix')

-- Base
-- Point the signs at a branch instead of the index, so walking the whole tree
-- shows what this branch changed. nil means the index, gitsigns' default.
local base = nil

map('n', '<leader>hm', function()
  vim.ui.input({ prompt = 'Signs against: ', default = git.default_branch() }, function(rev)
    if not rev or rev == '' then
      return
    end
    -- The merge base, not the branch tip: what this branch added, not what the
    -- base branch has moved on to since. vim.system rather than systemlist,
    -- which folds git's warnings on stderr into the sha.
    local result = vim.system({ 'git', 'merge-base', rev, 'HEAD' }, { text = true }):wait()
    if result.code ~= 0 then
      vim.notify('No merge base with ' .. rev .. ': ' .. vim.trim(result.stderr), vim.log.levels.ERROR)
      return
    end
    local sha = vim.trim(result.stdout)
    gitsigns.change_base(sha, true, function(err)
      if err then
        -- Gitsigns stops at the first buffer that cannot resolve the sha, such
        -- as a file open from another repo, leaving some buffers moved and
        -- some not. Put them all back rather than sit half way.
        gitsigns.reset_base(true)
        vim.notify('Signs left on the index: ' .. err, vim.log.levels.ERROR)
        return
      end
      base = sha
      -- Said out loud because nothing else shows a base is set, and while it
      -- is, stage and reset work on hunks against it, not against the index.
      vim.notify('Signs against ' .. rev .. '. Stage and reset now act on those hunks too')
    end)
  end)
end, 'Signs against branch')

map('n', '<leader>hM', function()
  base = nil
  gitsigns.reset_base(true)
end, 'Signs against index')

-- nvim-tree only colours working-tree status and cannot follow the base, so
-- this is the list of what the signs are showing. --relative because fzf-lua
-- opens paths from the cwd, and git prints them from the repo root.
map('n', '<leader>hf', function()
  require('fzf-lua').files({
    prompt = 'Changed> ',
    cmd = 'git diff --name-only --relative --diff-filter=d ' .. (base or ''),
  })
end, 'Files changed against base')

-- Toggles
map('n', '<leader>tb', gitsigns.toggle_current_line_blame, 'Toggle line blame')
map('n', '<leader>td', gitsigns.toggle_deleted, 'Toggle deleted lines')
