return {
  'nvim-tree/nvim-tree.lua',
  version = '*',
  lazy = false,
  dependencies = {
    'nvim-tree/nvim-web-devicons',
  },
  config = function()
    -- disable netrw at the very start of your init.lua
    vim.g.loaded_netrw = 1
    vim.g.loaded_netrwPlugin = 1

    -- set termguicolors to enable highlight groups
    vim.opt.termguicolors = true

    vim.api.nvim_set_keymap('n', '<C-\\>', ':NvimTreeToggle<CR>', { noremap = true, silent = true })

    -- close neovim if NvimTree is the last buffer
    vim.cmd([[
      autocmd BufEnter * ++nested if winnr('$') == 1 && bufname() == 'NvimTree_' . tabpagenr() | quit | endif
    ]])

    -- nvim-tree renames open buffers with nvim_buf_set_name(), which keeps the old
    -- filetype (e.g. a .js renamed to .tsx stays "javascript") and never tells LSP
    -- servers (ts_ls, Copilot) that the old file was closed. Instead, close the buffers
    -- before the rename (so servers get didClose for the old path) and open them again
    -- afterwards, so filetype detection runs and every client attaches from scratch.
    local pending

    local function is_under(name, path)
      return name == path or vim.startswith(name, path .. '/')
    end

    local function reopen(path, wins)
      if #wins == 0 then
        vim.cmd.badd(vim.fn.fnameescape(path))
        return
      end
      for _, w in ipairs(wins) do
        if vim.api.nvim_win_is_valid(w.win) then
          vim.api.nvim_win_call(w.win, function()
            vim.cmd.edit(vim.fn.fnameescape(path))
          end)
          pcall(vim.api.nvim_win_set_cursor, w.win, w.cursor)
        end
      end
    end

    local api = require('nvim-tree.api')

    api.events.subscribe(api.events.Event.WillRenameNode, function(data)
      pending = { old = data.old_name, new = data.new_name, bufs = {} }
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        local name = vim.api.nvim_buf_get_name(buf)
        -- modified buffers are left to nvim-tree's default handling, to never lose changes
        if is_under(name, data.old_name) and vim.api.nvim_buf_is_loaded(buf)
            and vim.bo[buf].buftype == '' and not vim.bo[buf].modified then
          local wins = {}
          local placeholder
          for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            if not placeholder then
              placeholder = vim.api.nvim_create_buf(false, true)
              vim.bo[placeholder].bufhidden = 'wipe'
            end
            table.insert(wins, { win = win, cursor = vim.api.nvim_win_get_cursor(win) })
            vim.api.nvim_win_set_buf(win, placeholder)
          end
          table.insert(pending.bufs, { name = name, wins = wins })
          vim.api.nvim_buf_delete(buf, { force = true })
        end
      end

      -- NodeRenamed is dispatched synchronously right after a successful rename, so if
      -- the reopen hasn't happened by now the rename failed: restore the old buffers.
      vim.schedule(function()
        if not pending then return end
        for _, b in ipairs(pending.bufs) do reopen(b.name, b.wins) end
        pending = nil
      end)
    end)

    api.events.subscribe(api.events.Event.NodeRenamed, function(data)
      if not pending or pending.old ~= data.old_name then return end
      local p = pending
      pending = nil
      vim.schedule(function()
        for _, b in ipairs(p.bufs) do
          reopen(data.new_name .. b.name:sub(#p.old + 1), b.wins)
        end
      end)
    end)

    require('nvim-tree').setup {
      update_focused_file = {
        enable = true,
      },
      view = {
        width = 40,
        side = 'left',
      },
      actions = {
        open_file = {
          quit_on_open = true
        }
      },
      update_focused_file = {
        enable = true,
        update_root = true,
      }
    }
  end,
}
