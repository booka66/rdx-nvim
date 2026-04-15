-- rdx.nvim — Run Redo bazel tests from Neovim, RDX-style.

local M = {}
local ns = vim.api.nvim_create_namespace("rdx")

-- ── path helpers ──────────────────────────────────────────────────────────

local function find_ancestor(path, filename)
  local dir = vim.fn.fnamemodify(path, ":h")
  while dir ~= "/" and dir ~= "" do
    if vim.fn.filereadable(dir .. "/" .. filename) == 1 then
      return dir
    end
    local parent = vim.fn.fnamemodify(dir, ":h")
    if parent == dir then break end
    dir = parent
  end
  return nil
end

local function detect_test_type(path)
  if path:match("/pe2e/") or path:match("%.pe2e%.spec%.tsx?$") then
    return "playwright_test"
  elseif path:match("%.it%.spec%.tsx?$") then
    return "it_test"
  elseif path:match("%.e2e%.spec%.tsx?$") then
    return "e2e_test"
  else
    return "unit_test"
  end
end

local function get_target(path)
  if path == "" then return nil, "buffer has no file" end
  local ws = find_ancestor(path, "WORKSPACE.bazel")
      or find_ancestor(path, "WORKSPACE")
      or find_ancestor(path, "MODULE.bazel")
  if not ws then return nil, "workspace root not found" end
  local build_dir = find_ancestor(path, "BUILD.bazel")
      or find_ancestor(path, "BUILD")
  if not build_dir then return nil, "BUILD.bazel not found" end
  local rel = build_dir:sub(#ws + 2)
  if rel == "" then return nil, "BUILD at workspace root — ambiguous target" end
  return "//" .. rel .. ":" .. detect_test_type(path), nil
end

-- ── test scanning ─────────────────────────────────────────────────────────

local KEYWORDS = { "describe", "it", "test" }

local function match_test(line)
  for _, kw in ipairs(KEYWORDS) do
    local pat = "^%s*" .. kw .. "[%.%w]*%s*%(%s*['\"`]([^'\"`]+)"
    local name = line:match(pat)
    if name then
      local after = line:match("^%s*" .. kw .. "(.)")
      if after == "(" or after == "." or after == " " or after == "\t" then
        return kw, name
      end
    end
  end
  return nil, nil
end

local function scan_tests(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local out = {}
  for i, line in ipairs(lines) do
    local kind, name = match_test(line)
    if kind then
      table.insert(out, { lnum = i, kind = kind, name = name })
    end
  end
  return out
end

local function nearest(bufnr, lnum, kinds)
  local tests = scan_tests(bufnr)
  local best
  for _, t in ipairs(tests) do
    if t.lnum <= lnum and kinds[t.kind] then
      best = t
    end
  end
  return best
end

-- ── runner ────────────────────────────────────────────────────────────────

local function run_bazel(target, filter, cwd)
  local cmd = string.format(
    "bazel test %s --nocache_test_results --test_filter=%s",
    target,
    vim.fn.shellescape(filter)
  )
  vim.notify("[rdx] " .. cmd, vim.log.levels.INFO)
  vim.cmd("botright 15split")
  vim.cmd("enew")
  vim.fn.termopen(cmd, { cwd = cwd })
  vim.cmd("startinsert")
end

local function prep(kinds_for_nearest)
  local path = vim.api.nvim_buf_get_name(0)
  local target, err = get_target(path)
  if not target then
    vim.notify("[rdx] " .. err, vim.log.levels.ERROR)
    return nil
  end
  local ws = find_ancestor(path, "WORKSPACE.bazel")
      or find_ancestor(path, "WORKSPACE")
      or find_ancestor(path, "MODULE.bazel")
  return { path = path, target = target, ws = ws, kinds = kinds_for_nearest }
end

function M.run_nearest()
  local p = prep({ it = true, test = true })
  if not p then return end
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local t = nearest(0, lnum, p.kinds)
  if not t then
    vim.notify("[rdx] no it()/test() found at or above cursor", vim.log.levels.WARN)
    return
  end
  run_bazel(p.target, t.name, p.ws)
end

function M.run_describe()
  local p = prep({ describe = true })
  if not p then return end
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local t = nearest(0, lnum, p.kinds)
  if not t then
    vim.notify("[rdx] no describe() found at or above cursor", vim.log.levels.WARN)
    return
  end
  run_bazel(p.target, t.name, p.ws)
end

function M.run_file()
  local p = prep({})
  if not p then return end
  local fname = vim.fn.fnamemodify(p.path, ":t:r") -- strips only final .ts/.tsx
  run_bazel(p.target, fname, p.ws)
end

function M.show_target()
  local path = vim.api.nvim_buf_get_name(0)
  local target, err = get_target(path)
  if not target then
    vim.notify("[rdx] " .. err, vim.log.levels.ERROR)
    return
  end
  vim.notify("[rdx] target: " .. target, vim.log.levels.INFO)
end

-- ── virtual-text "code lens" ──────────────────────────────────────────────

function M.refresh_lens(bufnr)
  bufnr = bufnr or 0
  if not vim.api.nvim_buf_is_valid(bufnr) then return end
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  local tests = scan_tests(bufnr)
  for _, t in ipairs(tests) do
    local label = t.kind == "describe" and "▶ run describe" or "▶ run test"
    vim.api.nvim_buf_set_extmark(bufnr, ns, t.lnum - 1, 0, {
      virt_text = { { label, "Comment" } },
      virt_text_pos = "eol",
    })
  end
end

-- ── setup ─────────────────────────────────────────────────────────────────

function M.setup(opts)
  opts = opts or {}

  vim.api.nvim_create_user_command("RdxTest", M.run_nearest, { desc = "rdx: run nearest it/test" })
  vim.api.nvim_create_user_command("RdxTestDescribe", M.run_describe, { desc = "rdx: run nearest describe" })
  vim.api.nvim_create_user_command("RdxTestFile", M.run_file, { desc = "rdx: run whole spec file" })
  vim.api.nvim_create_user_command("RdxTarget", M.show_target, { desc = "rdx: show resolved bazel target" })
  vim.api.nvim_create_user_command("RdxLens", function() M.refresh_lens(0) end, { desc = "rdx: refresh lens" })

  if opts.lens ~= false then
    local grp = vim.api.nvim_create_augroup("RdxLens", { clear = true })
    vim.api.nvim_create_autocmd({ "BufEnter", "BufWritePost", "TextChanged", "TextChangedI" }, {
      group = grp,
      pattern = { "*.spec.ts", "*.spec.tsx" },
      callback = function(args) M.refresh_lens(args.buf) end,
    })
  end

  if opts.keymaps ~= false then
    local grp = vim.api.nvim_create_augroup("RdxKeys", { clear = true })
    vim.api.nvim_create_autocmd("FileType", {
      group = grp,
      pattern = { "typescript", "typescriptreact" },
      callback = function(args)
        local map = function(lhs, rhs, desc)
          vim.keymap.set("n", lhs, rhs, { buffer = args.buf, desc = desc })
        end
        map("<leader>rt", M.run_nearest, "rdx: run nearest test")
        map("<leader>rd", M.run_describe, "rdx: run describe")
        map("<leader>rf", M.run_file, "rdx: run file")
        map("<leader>r?", M.show_target, "rdx: show target")
      end,
    })
  end
end

return M
