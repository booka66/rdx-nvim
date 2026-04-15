if vim.g.loaded_rdx then return end
vim.g.loaded_rdx = true

-- Register commands immediately with default opts. Users who want to pass
-- options can call require("rdx").setup({...}) themselves, which will clobber
-- these with their own config.
require("rdx").setup({})
