local b64 = {}

-- encode selected text to base64
function b64.encode() b64.encdec(b64.enc) end

-- decode selected text from base64
-- opts.force: replace the text even if the decoded output is binary
function b64.decode(opts)
	opts = opts or {}
	local check = vim.g.b64_binary_check ~= false and vim.g.b64_binary_check ~= 0 and not opts.force
	b64.encdec(b64.dec, { check_text = check })
end

-- true if s is valid utf-8 without control chars (other than \t \n \r)
function b64.is_text(s)
	if s:find('[%z\1-\8\11\12\14-\31\127]') then return false end
	local i, n = 1, #s
	while i <= n do
		local c = s:byte(i)
		local len = c < 0x80 and 1
			or c >= 0xC2 and c <= 0xDF and 2
			or c >= 0xE0 and c <= 0xEF and 3
			or c >= 0xF0 and c <= 0xF4 and 4
			or nil
		if not len or i + len - 1 > n then return false end
		for j = i + 1, i + len - 1 do
			local cc = s:byte(j)
			if cc < 0x80 or cc > 0xBF then return false end
		end
		i = i + len
	end
	return true
end

-- get the current (or last) visual selection as a list of 0-indexed,
-- end-exclusive byte ranges: { { row, start_col, end_col }, ... }
local function get_region()
	local start, finish, mode
	local m = vim.fn.mode()
	if m == 'v' or m == 'V' or m == '\22' then
		-- still in visual mode (e.g. called from a <cmd> mapping)
		start, finish, mode = vim.fn.getpos('v'), vim.fn.getpos('.'), m
		vim.cmd('normal! \27')
	else
		-- called from a command or :<c-u> mapping, use last selection marks
		start, finish, mode = vim.fn.getpos("'<"), vim.fn.getpos("'>"), vim.fn.visualmode()
	end
	if mode == '' then return nil end

	local ranges = {}
	for _, pair in ipairs(vim.fn.getregionpos(start, finish, { type = mode, eol = false })) do
		local s, e = pair[1], pair[2]
		-- getregionpos columns are 1-based, inclusive and point at the last
		-- byte of the final character; empty lines come back as col 0
		local s_col = math.max(s[3] - 1, 0)
		local e_col = math.max(e[3], s_col)
		table.insert(ranges, { s[2] - 1, s_col, e_col })
	end
	return ranges, mode
end

-- set '< and '> to the text that now occupies the region and reselect it
local function reselect(row, col, lines)
	local last = lines[#lines]
	local end_row = row + #lines - 1
	local end_excl = (#lines == 1 and col or 0) + #last
	if end_excl == 0 and #lines == 1 then return end
	local line = vim.api.nvim_buf_get_lines(0, end_row, end_row + 1, true)[1]
	local end_col = math.max(end_excl - 1, 0)
	-- move back to the start of a multibyte char so the mark is on a char boundary
	end_col = end_col + vim.str_utf_start(line, end_col + 1)
	vim.api.nvim_buf_set_mark(0, '<', row + 1, col, {})
	vim.api.nvim_buf_set_mark(0, '>', end_row + 1, end_col, {})
	vim.cmd('normal! gv')
end

-- grab selected text and perform encode/decode in place
function b64.encdec(op, opts)
	opts = opts or {}
	if vim.fn.exists('*getregionpos') == 0 then
		vim.notify('b64.nvim requires Neovim 0.10+', vim.log.levels.ERROR)
		return
	end

	local ranges, mode = get_region()
	if not ranges or #ranges == 0 then return end

	local function transform(text)
		local ok, out = pcall(op, text)
		if not ok then
			vim.notify('b64: ' .. tostring(out), vim.log.levels.ERROR)
			return nil
		end
		if opts.check_text and not b64.is_text(out) then
			vim.notify(
				'b64: decoded output is gobbledygook (probably binary), buffer unchanged. Use :B64Decode! to force',
				vim.log.levels.WARN
			)
			return nil
		end
		return vim.split(out, '\n', { plain = true })
	end

	if mode == '\22' then
		-- blockwise: transform each row separately, bottom-up
		local results = {}
		for i, r in ipairs(ranges) do
			local text = vim.api.nvim_buf_get_text(0, r[1], r[2], r[1], r[3], {})[1]
			local res = transform(text)
			if not res then return end
			results[i] = res
		end
		for i = #ranges, 1, -1 do
			local r = ranges[i]
			vim.api.nvim_buf_set_text(0, r[1], r[2], r[1], r[3], results[i])
		end
		return
	end

	-- charwise / linewise: one contiguous range
	local first, last = ranges[1], ranges[#ranges]
	local text =
		table.concat(vim.api.nvim_buf_get_text(0, first[1], first[2], last[1], last[3], {}), '\n')
	local lines = transform(text)
	if not lines then return end
	vim.api.nvim_buf_set_text(0, first[1], first[2], last[1], last[3], lines)

	if vim.g.b64_select_after_serde == true or vim.g.b64_select_after_serde == 1 then
		reselect(first[1], first[2], lines)
	end
end

-- pure lua fallback for nvim < 0.10
-- http://lua-users.org/wiki/BaseSixtyFour
local dic = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'

local function lua_enc(data)
	return (
		(data:gsub('.', function(x)
			local r, b = '', x:byte()
			for i = 8, 1, -1 do
				r = r .. (b % 2 ^ i - b % 2 ^ (i - 1) > 0 and '1' or '0')
			end
			return r
		end) .. '0000'):gsub('%d%d%d?%d?%d?%d?', function(x)
			if #x < 6 then return '' end
			local c = 0
			for i = 1, 6 do
				c = c + (x:sub(i, i) == '1' and 2 ^ (6 - i) or 0)
			end
			return dic:sub(c + 1, c + 1)
		end) .. ({ '', '==', '=' })[#data % 3 + 1]
	)
end

local function lua_dec(data)
	data = string.gsub(data, '[^' .. dic .. '=]', '')
	return (
		data
			:gsub('.', function(x)
				if x == '=' then return '' end
				local r, f = '', (dic:find(x) - 1)
				for i = 6, 1, -1 do
					r = r .. (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and '1' or '0')
				end
				return r
			end)
			:gsub('%d%d%d?%d?%d?%d?%d?%d?', function(x)
				if #x ~= 8 then return '' end
				local c = 0
				for i = 1, 8 do
					c = c + (x:sub(i, i) == '1' and 2 ^ (8 - i) or 0)
				end
				return string.char(c)
			end)
	)
end

-- encoding
function b64.enc(data)
	if vim.base64 then return vim.base64.encode(data) end
	return lua_enc(data)
end

-- decoding (tolerates whitespace, url-safe alphabet and missing padding)
-- errors on invalid input
function b64.dec(data)
	data = data:gsub('%s', ''):gsub('-', '+'):gsub('_', '/')
	if #data % 4 ~= 0 then data = data .. string.rep('=', 4 - #data % 4) end
	if not data:match('^[A-Za-z0-9+/]*=?=?$') then error('invalid base64 input', 0) end
	if vim.base64 then return vim.base64.decode(data) end
	return lua_dec(data)
end

return b64
