# rdx.nvim

Run Redo Bazel tests from Neovim, the way the RDX VSCode extension does.

Given a spec file, it figures out:

- the **workspace root** (nearest `WORKSPACE.bazel` / `WORKSPACE` / `MODULE.bazel`)
- the **package** (nearest `BUILD.bazel`)
- the **test type** from the path/filename:
  - `*.it.spec.ts` → `:it_test`
  - `*.e2e.spec.ts` → `:e2e_test`
  - anything under `pe2e/` or `*.pe2e.spec.ts` → `:playwright_test`
  - everything else → `:unit_test`

and runs:

```
bazel test //<pkg>:<kind> --nocache_test_results --test_filter='<name>'
```

in a bottom `:terminal` split, from the workspace root.

## Install

Drop it in your runtimepath. With lazy.nvim:

```lua
{ dir = "~/rdx-nvim", ft = { "typescript", "typescriptreact" } }
```

With packer:

```lua
use "~/rdx-nvim"
```

Or just symlink:

```bash
ln -s ~/rdx-nvim ~/.local/share/nvim/site/pack/plugins/start/rdx-nvim
```

No setup call required — defaults auto-register on load. To customize:

```lua
require("rdx").setup({
  lens = true,       -- virtual-text "▶ run test" markers (default: on)
  keymaps = true,    -- <leader>r{t,d,f,?} on TS buffers (default: on)
})
```

## Commands

| Command            | What it runs                                         |
| ------------------ | ---------------------------------------------------- |
| `:RdxTest`         | Nearest enclosing `it(…)` / `test(…)` above cursor   |
| `:RdxTestDescribe` | Nearest enclosing `describe(…)` above cursor         |
| `:RdxTestFile`     | Whole file (filter = filename minus extension)       |
| `:RdxTarget`       | Echo the resolved `//pkg:kind` target                |
| `:RdxLens`         | Refresh the virtual-text run markers in current buf  |

## Default keymaps (TS/TSX buffers)

| Key          | Command              |
| ------------ | -------------------- |
| `<leader>rt` | `:RdxTest`           |
| `<leader>rd` | `:RdxTestDescribe`   |
| `<leader>rf` | `:RdxTestFile`       |
| `<leader>r?` | `:RdxTarget`         |

## Examples

Cursor inside `auth/oauth1/src/request.spec.ts`, on a test named
`"should add OAuth parameters to request with client credentials"`:

```
:RdxTest
→ bazel test //auth/oauth1:unit_test --nocache_test_results \
    --test_filter='should add OAuth parameters to request with client credentials'
```

Inside `redo/server/src/models/return/credit-final-sale.it.spec.ts`:

```
:RdxTestFile
→ bazel test //redo/server:it_test --nocache_test_results \
    --test_filter='credit-final-sale.it.spec'
```

Inside `redo/merchant/app/pe2e/support-ai/conversations/conversation-replies/sms/sms-reply.spec.ts`:

```
:RdxTest   (on an it() with name "Should complete SMS reply workflow")
→ bazel test //redo/merchant/app:playwright_test --nocache_test_results \
    --test_filter='Should complete SMS reply workflow'
```

## Caveats

- Test name detection is a line-based regex. Names split across lines or built
  from template literals with `${…}` interpolation won't be extracted cleanly.
- "Nearest" = scan top-to-bottom, keep the last match at or above cursor. In
  deeply nested `describe` blocks this picks the innermost preceding one,
  which is almost always what you want for `it`, but can miss the outer
  `describe` if your cursor is past it. If that bites, run `:RdxTestFile`.
- First run per package will spend time spinning up bazel & sandbox — that's
  bazel, not this plugin.
