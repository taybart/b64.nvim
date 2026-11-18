# b64.nvim

Base64 encode and decode inside of vim.

[example](https://user-images.githubusercontent.com/3513897/131199698-4001809a-bbf3-45cc-a8c4-7742483ff632.mp4)

#### Install

```lua
-- lazy
{ 'taybart/b64.nvim' }
```

```vim
" vim-plug
Plug 'taybart/b64.nvim'
```

#### Usage

Highlight some text then`:B64Encode<cr>` or `:B64Decode<cr>`

Programatically:

```lua
local p = 'hello world'
local b = require('b64').enc(p)
print(b) -- aGVsbG8gd29ybGQ=
p = require('b64').dec(b)
print(p) -- hello world
```

Text is replaced in place (charwise, linewise or blockwise selections), so
`vi"` then encode/decode works on the contents of a string. Decoding accepts
whitespace, the URL-safe alphabet (`-_`) and missing padding; invalid input
reports an error and leaves the buffer untouched.

Requires Neovim 0.10+.

#### Options

```lua
-- reselect the new text after encoding/decoding
vim.g.b64_select_after_serde = true

-- by default, decoding that produces binary (non-utf8 / control chars) warns
-- and leaves the buffer unchanged. force it once with :B64Decode! or
-- require('b64').decode({ force = true }), or turn the check off:
vim.g.b64_binary_check = false
```

#### Recommended Keymaps

```lua
vim.keymap.set('x', '<leader>be', function() require('b64').encode() end)
vim.keymap.set('x', '<leader>bd', function() require('b64').decode() end)
```

```vim
vnoremap <silent> <leader>be :<c-u>lua require("b64").encode()<cr>
vnoremap <silent> <leader>bd :<c-u>lua require("b64").decode()<cr>
```
