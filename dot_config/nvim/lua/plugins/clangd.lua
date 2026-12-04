-- special handling for clangd to find compile_commands.json in parent directories
return {
  "AstroNvim/astrolsp",
  ---@type AstroLSPOpts|function
  opts = function(_, opts)
    opts.config = opts.config or {}
    opts.config.clangd = opts.config.clangd or {}

    -- Guard against upstream ever changing clangd.cmd from a table to a function
    local raw_cmd = opts.config.clangd.cmd
    local base_cmd = type(raw_cmd) == "table" and vim.deepcopy(raw_cmd) or { "clangd" }

    local default_root_dir = opts.config.clangd.root_dir
    local active_compile_dir = nil

    -- Helper: find the clangd client attached to the previous buffer, or fallback to any active client
    local function get_contextual_clangd_client()
      local alt_buf = vim.fn.bufnr "#"
      if alt_buf > 0 and vim.api.nvim_buf_is_valid(alt_buf) then
        local alt_client = vim.lsp.get_clients({ name = "clangd", bufnr = alt_buf })[1]
        if alt_client then return alt_client end
      end
      return vim.lsp.get_clients({ name = "clangd" })[1]
    end

    -- 1. Keep out-of-tree system/stdlib headers attached to the originating project's root_dir
    opts.config.clangd.root_dir = function(bufnr, on_dir)
      if not vim.fs.root(bufnr, "compile_commands.json") then
        local existing = get_contextual_clangd_client()
        if existing and existing.config and existing.config.root_dir then return on_dir(existing.config.root_dir) end
      end

      if type(default_root_dir) == "function" then
        default_root_dir(bufnr, on_dir)
      else
        local root = vim.fs.root(bufnr, default_root_dir or {
          ".clangd",
          ".clang-tidy",
          ".clang-format",
          "compile_commands.json",
          "compile_flags.txt",
          "configure.ac",
          ".git",
        })
        if root then on_dir(root) end
      end
    end

    -- 2. Dynamically prepend --compile-commands-dir when clangd starts
    opts.config.clangd.cmd = function(dispatchers, config)
      local cmd = vim.deepcopy(base_cmd)

      local start_dir = (config and config.root_dir) or vim.fs.dirname(vim.api.nvim_buf_get_name(0))
      if start_dir == "" then start_dir = vim.fn.getcwd() end

      local dir = vim.fs.root(start_dir, "compile_commands.json") or active_compile_dir
      if dir then
        active_compile_dir = dir
        -- Add the compile_commands.json directory to the command line arguments for clangd
        table.insert(cmd, 2, "--compile-commands-dir=" .. dir)
      end

      return vim.lsp.rpc.start(cmd, dispatchers, {
        cwd = config and config.cmd_cwd,
        env = config and config.cmd_env,
      })
    end
  end,
}
