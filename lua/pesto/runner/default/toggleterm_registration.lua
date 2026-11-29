--- Registers the build terminal with toggleterm.nvim, so that toggleterm's
--- pickers, `:<id>ToggleTerm` and toggle mappings reach it.
---
--- Pesto keeps its own job and window: the registered terminal is a single
--- toggleterm `Terminal` that is pointed at each new build's buffer, and whose
--- `open`, `close` and `is_open` drive the build window. Letting toggleterm
--- manage that window itself would size it with toggleterm's split size and,
--- on close, record its height as the size of every other horizontal terminal.
--- Other directions (float, tab, vertical) are left to toggleterm.
---@class pesto.ToggletermRegistration
---@field private _build_window_manager pesto.BuildWindowManager
---@field private _term table|nil The registered toggleterm `Terminal`
---@field private _warned boolean
local ToggletermRegistration = {}
ToggletermRegistration.__index = ToggletermRegistration

---@param build_window_manager pesto.BuildWindowManager
---@return pesto.ToggletermRegistration
function ToggletermRegistration:new(build_window_manager)
  local o = setmetatable({}, ToggletermRegistration)
  o._build_window_manager = build_window_manager
  o._term = nil
  o._warned = false
  return o
end

---@private
---@param msg string
function ToggletermRegistration:_warn_once(msg)
  if not self._warned then
    self._warned = true
    vim.notify('Pesto: ' .. msg, vim.log.levels.WARN)
  end
end

---@param buf_id integer
---@return integer|nil
local function current_tab_window(buf_id)
  for _, win_id in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_buf(win_id) == buf_id then
      return win_id
    end
  end
end

---@private
---@param terminal table The `toggleterm.terminal` module
---@param id integer
function ToggletermRegistration:_create(terminal, id)
  local Terminal = terminal.Terminal
  local build_window_manager = self._build_window_manager
  local term = Terminal:new({ id = id, direction = 'horizontal' })

  function term.is_open(t)
    if t.direction ~= 'horizontal' then
      return Terminal.is_open(t)
    end
    local win_id = current_tab_window(t.bufnr)
    if win_id then
      t.window = win_id
    end
    return win_id ~= nil
  end

  function term.open(t, size, direction)
    if direction then
      t:change_direction(direction)
    end
    if t.direction ~= 'horizontal' then
      return Terminal.open(t, size, direction)
    end
    build_window_manager:open_build_term()
    build_window_manager:view_build_term()
    if t:is_open() then
      vim.api.nvim_set_current_win(t.window)
    end
    if t.on_open then
      t:on_open()
    end
  end

  function term.close(t)
    if t.direction ~= 'horizontal' then
      return Terminal.close(t)
    end
    if t.on_close then
      t:on_close()
    end
    if t:is_open() then
      -- Fails only for the last window of the tab, which then stays open.
      pcall(vim.api.nvim_win_close, t.window, false)
    end
  end

  -- `__add` is toggleterm's internal registration; `Terminal:new` alone does
  -- not list a terminal.
  term:__add()
  return term
end

---@class pesto.ToggletermRegistration.RegisterOpts
---@field id integer toggleterm ID to register the build terminal under
---@field hidden boolean
---@field buf_id integer
---@field job_id integer
---@field name string

--- Points the registered terminal at a new build, registering it first if
--- needed.
---@param opts pesto.ToggletermRegistration.RegisterOpts
function ToggletermRegistration:register(opts)
  local ok, terminal = pcall(require, 'toggleterm.terminal')
  if not ok then
    self:_warn_once('`build_term_toggleterm` is set, but toggleterm.nvim is not installed')
    return
  end

  local term = terminal.get(opts.id, true)
  if term ~= nil and term ~= self._term then
    self:_warn_once(
      string.format(
        'toggleterm terminal %d already exists; not registering the build terminal',
        opts.id
      )
    )
    return
  end
  if term == nil then
    -- Never registered, or shut down from toggleterm since.
    term = self:_create(terminal, opts.id)
    self._term = term
  end

  term.bufnr = opts.buf_id
  term.job_id = opts.job_id
  term.window = nil
  term.name = opts.name
  term.display_name = opts.name
  term.hidden = opts.hidden
  if term.on_create then
    term:on_create()
  end
end

return ToggletermRegistration
