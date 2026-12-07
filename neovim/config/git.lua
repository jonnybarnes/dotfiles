-- Git lookups shared by the plugin configs.
local M = {}

-- A remote's cached HEAD, or nil if it has none. Kept current by
-- fetch.followRemoteHEAD in the gitconfig and by `git sync`; without
-- those this is whatever the default branch was at clone time.
local function remote_head(remote)
  local prefix = 'refs/remotes/' .. remote .. '/'
  -- --quiet so a remote with no cached HEAD stays silent rather than having its
  -- error text come back as the branch name.
  local ref = vim.fn.systemlist('git symbolic-ref --quiet ' .. prefix .. 'HEAD')[1]
  if not ref or ref:sub(1, #prefix) ~= prefix then
    return nil
  end
  return ref:sub(#prefix + 1)
end

-- The base branch name varies per repo (main, master, totara-20, ...), so ask a
-- remote rather than hardcoding one. origin first: in the fork workflow that is
-- my fork, and `git sync` keeps its default branch level with upstream's. Only
-- then upstream, then whatever remotes exist - `git remote` sorts them
-- alphabetically, so first-available on its own can hand back a colleague's fork.
function M.default_branch()
  local candidates = { 'origin', 'upstream' }
  vim.list_extend(candidates, vim.fn.systemlist('git remote'))
  for _, remote in ipairs(candidates) do
    local branch = remote_head(remote)
    if branch then
      return branch
    end
  end
  return ''
end

return M
