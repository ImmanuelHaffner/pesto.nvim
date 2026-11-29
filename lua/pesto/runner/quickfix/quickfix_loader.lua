---@class pesto.QuickfixLoader.LoadQuickfixOpts
---@field build_event_tree pesto.BuildEventTree|nil
---@field progress_logs string[]|nil
---@field workspace_root string
--- Called once the first items are in the list, which is then the current one.
---@field on_first_quickfix_loaded function|nil
--- Called once loading has finished, whether or not it succeeded, with the ID
--- of the list the items went into.
---@field on_done fun(qf_id: integer)|nil

---@class pesto.QuickfixLoader
---@field private _action_logs_quickfix_item_loader pesto.ActionLogsQuickfixItemLoader
---@field private _progress_logs_quickfix_item_loader pesto.ProgressLogsQuickfixItemLoader
---@field private _internal_config pesto.InternalConfig
---@field private _has_sent_missing_client_notification boolean
local QuickfixLoader = {}
QuickfixLoader.__index = QuickfixLoader

---@param action_logs_quickfix_item_loader pesto.ActionLogsQuickfixItemLoader
---@param progress_logs_quickfix_item_loader pesto.ProgressLogsQuickfixItemLoader
---@param internal_config pesto.InternalConfig
---@return pesto.QuickfixLoader
function QuickfixLoader:new(
  action_logs_quickfix_item_loader,
  progress_logs_quickfix_item_loader,
  internal_config
)
  local o = setmetatable({}, QuickfixLoader)

  o._action_logs_quickfix_item_loader = action_logs_quickfix_item_loader
  o._progress_logs_quickfix_item_loader = progress_logs_quickfix_item_loader
  o._internal_config = internal_config
  o._has_sent_missing_client_notification = false

  return o
end

--- Loads the items into a new quickfix list at the end of the stack.
---@param opts pesto.QuickfixLoader.LoadQuickfixOpts
---@return integer qf_id ID of that list (see `:h quickfix-ID`)
function QuickfixLoader:load_quickfix(opts)
  -- A list of its own, addressed by ID: loading is asynchronous, so by the time
  -- items arrive the current list may belong to another build, or to the user.
  vim.fn.setqflist({}, ' ', {
    nr = '$',
    title = string.format('pesto: bazel build (%s)', vim.fn.fnamemodify(opts.workspace_root, ':~')),
  })
  local qf_id = vim.fn.getqflist({ nr = '$', id = 0 }).id

  ---@type boolean
  local called_on_first_quickfix_loaded = false

  local function on_items_loaded(qf_items)
    vim.fn.setqflist({}, 'a', { id = qf_id, items = qf_items })
    if not called_on_first_quickfix_loaded then
      local nr = vim.fn.getqflist({ id = qf_id, nr = 0 }).nr
      if nr > 0 then
        vim.cmd(string.format('silent %dchistory', nr))
      end
      if opts.on_first_quickfix_loaded ~= nil then
        opts.on_first_quickfix_loaded()
      end
      called_on_first_quickfix_loaded = true
    end
  end

  local function on_error(err)
    local BuildEventFileLoader = require('pesto.bazel.build_event_file_loader')
    if
      err == BuildEventFileLoader.BazelRemoteHelpersNotSetupError
      and not self._has_sent_missing_client_notification
    then
      vim.notify(
        table.concat({
          'Pesto: Cannot load quickfix',
          '',
          'Failed action logs are stored remotely, and a download client has not been configured.',
          "Run `:Pesto install-remote-apis-helpers` to use Pesto's default client.",
          'For more information see `:help pesto-bazel-remote-apis-helpers`.',
        }, '\n'),
        vim.log.levels.WARN
      )
      self._has_sent_missing_client_notification = true
    end
  end

  local called_on_done = false
  local function on_done()
    if not called_on_done then
      called_on_done = true
      if opts.on_done ~= nil then
        opts.on_done(qf_id)
      end
    end
  end

  local logger = require('pesto.logger')
  if opts.build_event_tree then
    logger.trace('Loading quickfix from action logs')
    self._action_logs_quickfix_item_loader:get_quickfix_items(
      opts.build_event_tree,
      on_items_loaded,
      on_error,
      on_done
    )
  elseif opts.progress_logs then
    logger.trace('Loading quickfix from progress output')
    -- Parsing progress logs is synchronous.
    self._progress_logs_quickfix_item_loader:get_quickfix_items(
      opts.progress_logs,
      opts.workspace_root,
      on_items_loaded,
      on_error
    )
    on_done()
  else
    logger.error(
      'Cannot load quickfix items. Must build_event_tree or progress_logs must be defined'
    )
    on_done()
  end
  return qf_id
end

return QuickfixLoader
