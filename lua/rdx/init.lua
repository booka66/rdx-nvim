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

-- ── easter eggs ───────────────────────────────────────────────────────────

local WARMUP_QUIPS = {
  "waking the daemon…",
  "consulting the sandbox spirits…",
  "bazel is thinking real hard…",
  "asking the BUILD graph nicely…",
  "warming up 4000 node_modules you'll never see…",
  "fetching the ghost of npm past…",
  "yes, it's this slow on purpose…",
  "convincing hermetic build to trust your filesystem…",
  "spinning up a fresh universe…",
  "telling jest that yes, it exists…",
}

local STREAK_TAUNTS = {
  [3]  = "(×3) third time's the charm?",
  [5]  = "(×5) definition of insanity",
  [7]  = "(×7) have you tried `console.log`?",
  [10] = "(×10) maybe it IS the test",
  [15] = "(×15) ok but have you tried crying",
  [20] = "(×20) genuine concern now",
}

local streaks = {}          -- [filter] = count
local fancy_lens = false    -- toggled by konami
local konami_buf = ""
local KONAMI = "kkjjhlhlba"

local function next_quip()
  return WARMUP_QUIPS[math.random(#WARMUP_QUIPS)]
end

local function streak_suffix(filter)
  streaks[filter] = (streaks[filter] or 0) + 1
  local n = streaks[filter]
  -- exact-match taunts, else fall back to highest <= n
  if STREAK_TAUNTS[n] then return " " .. STREAK_TAUNTS[n] end
  return ""
end

local function is_friday_afternoon()
  local t = os.date("*t")
  return t.wday == 6 and t.hour >= 15
end

local function friday_guard(target)
  if not (target:match(":playwright_test$") or target:match(":e2e_test$")) then
    return true
  end
  if not is_friday_afternoon() then return true end
  local choice = vim.fn.confirm(
    "it's Friday afternoon. running E2E tests anyway?",
    "&yes\n&no", 2
  )
  return choice == 1
end

-- ── runner ────────────────────────────────────────────────────────────────

local function run_bazel(target, filter, cwd)
  if not friday_guard(target) then
    vim.notify("[rdx] friday saved you. go home.", vim.log.levels.INFO)
    return
  end
  local cmd = string.format(
    "bazel test %s --nocache_test_results --test_filter=%s",
    target,
    vim.fn.shellescape(filter)
  )
  local msg = string.format("[rdx] %s — %s%s", next_quip(), cmd, streak_suffix(filter))
  vim.notify(msg, vim.log.levels.INFO)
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
  local fname = vim.fn.fnamemodify(p.path, ":t:r")
  run_bazel(p.target, fname, p.ws)
end

function M.run_yolo()
  local p = prep({})
  if not p then return end
  local tests = scan_tests(0)
  local its = {}
  for _, t in ipairs(tests) do
    if t.kind == "it" or t.kind == "test" then
      table.insert(its, t)
    end
  end
  if #its == 0 then
    vim.notify("[rdx] no tests to yolo", vim.log.levels.WARN)
    return
  end
  local pick = its[math.random(#its)]
  vim.notify("[rdx] 🎲 yolo: " .. pick.name, vim.log.levels.INFO)
  run_bazel(p.target, pick.name, p.ws)
end

-- ── tsconfig exclude toggle ───────────────────────────────────────────────

function M.toggle_tsconfig_exclude()
  local path = vim.api.nvim_buf_get_name(0)
  if path == "" then
    vim.notify("[rdx] buffer has no file", vim.log.levels.ERROR)
    return
  end
  local dir = find_ancestor(path, "tsconfig.json")
  if not dir then
    vim.notify("[rdx] tsconfig.json not found", vim.log.levels.ERROR)
    return
  end
  local file = dir .. "/tsconfig.json"
  local lines = vim.fn.readfile(file)

  local start_i, end_i
  for i, line in ipairs(lines) do
    if not start_i and line:match('"exclude"%s*:%s*%[') then
      start_i = i
      if line:match('%]') then end_i = i; break end
    elseif start_i and line:match('%]') then
      end_i = i
      break
    end
  end
  if not start_i or not end_i then
    vim.notify("[rdx] no exclude array in " .. file, vim.log.levels.WARN)
    return
  end

  local inner_first, inner_last = start_i + 1, end_i - 1
  if inner_first > inner_last then
    vim.notify("[rdx] exclude array is empty", vim.log.levels.WARN)
    return
  end

  local all_commented = true
  for i = inner_first, inner_last do
    local l = lines[i]
    if l:match("%S") and not l:match("^%s*//") then
      all_commented = false
      break
    end
  end

  for i = inner_first, inner_last do
    local l = lines[i]
    if l:match("%S") then
      if all_commented then
        lines[i] = l:gsub("^(%s*)//%s?", "%1", 1)
      else
        lines[i] = l:gsub("^(%s*)(%S)", "%1// %2", 1)
      end
    end
  end

  vim.fn.writefile(lines, file)
  vim.notify(
    string.format("[rdx] %s exclude in %s",
      all_commented and "uncommented" or "commented out", file),
    vim.log.levels.INFO
  )
  vim.cmd("checktime")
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

local function lens_label(kind)
  if fancy_lens then
    return kind == "describe" and "🌟 describe mission" or "🚀 blast off"
  end
  return kind == "describe" and "▶ run describe" or "▶ run test"
end

function M.refresh_lens(bufnr)
  bufnr = bufnr or 0
  if not vim.api.nvim_buf_is_valid(bufnr) then return end
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  local tests = scan_tests(bufnr)
  for _, t in ipairs(tests) do
    vim.api.nvim_buf_set_extmark(bufnr, ns, t.lnum - 1, 0, {
      virt_text = { { lens_label(t.kind), "Comment" } },
      virt_text_pos = "eol",
    })
  end
end

local function refresh_all_lenses()
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then
      local name = vim.api.nvim_buf_get_name(b)
      if name:match("%.spec%.tsx?$") then M.refresh_lens(b) end
    end
  end
end

-- ── konami listener ───────────────────────────────────────────────────────

local function konami_init()
  local kns = vim.api.nvim_create_namespace("rdx_konami")
  vim.on_key(function(_, typed)
    if not typed or #typed ~= 1 then return end
    if vim.api.nvim_get_mode().mode ~= "n" then return end
    konami_buf = (konami_buf .. typed):sub(-#KONAMI)
    if konami_buf == KONAMI then
      fancy_lens = not fancy_lens
      konami_buf = ""
      vim.notify(
        "[rdx] 🚀 konami mode " .. (fancy_lens and "ON" or "OFF"),
        vim.log.levels.INFO
      )
      refresh_all_lenses()
    end
  end, kns)
end

-- ── setup ─────────────────────────────────────────────────────────────────

function M.setup(opts)
  opts = opts or {}
  math.randomseed(os.time())

  vim.api.nvim_create_user_command("RdxTest", M.run_nearest, { desc = "rdx: run nearest it/test" })
  vim.api.nvim_create_user_command("RdxTestDescribe", M.run_describe, { desc = "rdx: run nearest describe" })
  vim.api.nvim_create_user_command("RdxTestFile", M.run_file, { desc = "rdx: run whole spec file" })
  vim.api.nvim_create_user_command("RdxYolo", M.run_yolo, { desc = "rdx: run random test from file" })
  vim.api.nvim_create_user_command("RdxTarget", M.show_target, { desc = "rdx: show resolved bazel target" })
  vim.api.nvim_create_user_command("RdxToggleExclude", M.toggle_tsconfig_exclude, { desc = "rdx: toggle tsconfig exclude" })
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
        map("<leader>ry", M.run_yolo, "rdx: yolo")
        map("<leader>r?", M.show_target, "rdx: show target")
        map("<leader>rT", M.toggle_tsconfig_exclude, "rdx: toggle tsconfig exclude")
      end,
    })
  end

  if opts.konami ~= false then konami_init() end
end

return M
