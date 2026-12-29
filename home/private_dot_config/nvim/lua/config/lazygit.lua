-- lazygit in a floating terminal (no plugin needed), plus dotfiles helpers.
-- Push/pull go through git itself: ssh keys for Forgejo, `gh auth login` for GitHub.
local M = {}

M.dotfiles = vim.fn.expand("~/.local/share/chezmoi")

-- Open lazygit for `dir` (default: the repo of the current file, else cwd).
function M.open(dir)
	if vim.fn.executable("lazygit") == 0 then
		vim.notify("lazygit isn't installed: sudo pacman -S lazygit", vim.log.levels.WARN)
		return
	end
	if not dir then
		local file = vim.api.nvim_buf_get_name(0)
		dir = (file ~= "" and vim.fn.filereadable(file) == 1) and vim.fn.fnamemodify(file, ":p:h") or vim.fn.getcwd()
	end
	-- Open the repo's top folder. Not in a repo (start page, ~, files outside git):
	-- use the dotfiles instead of letting lazygit offer to create a new repo.
	local top = vim.fn.systemlist({ "git", "-C", dir, "rev-parse", "--show-toplevel" })[1]
	if vim.v.shell_error ~= 0 or not top or top == "" then
		if dir ~= M.dotfiles and vim.fn.isdirectory(M.dotfiles .. "/.git") == 1 then
			vim.notify("not in a git repo: opening dotfiles")
			return M.open(M.dotfiles)
		end
		vim.notify("not in a git repo: " .. dir, vim.log.levels.WARN)
		return
	end
	dir = top
	local w = math.floor(vim.o.columns * 0.92)
	local h = math.floor(vim.o.lines * 0.88)
	local buf = vim.api.nvim_create_buf(false, true)
	local win = vim.api.nvim_open_win(buf, true, {
		relative = "editor", style = "minimal", border = "rounded",
		width = w, height = h,
		col = math.floor((vim.o.columns - w) / 2), row = math.floor((vim.o.lines - h) / 2),
	})
	vim.fn.jobstart({ "lazygit" }, {
		term = true,
		cwd = dir,
		on_exit = function()
			if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
			if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
			vim.cmd("silent! checktime") -- reload buffers lazygit changed (checkout, pull, discard)
		end,
	})
	vim.cmd("startinsert")
end

-- Saving a file in the chezmoi source applies just that file to ~ right away.
-- Delete this autocmd if you'd rather run `chezmoi apply` yourself.
vim.api.nvim_create_autocmd("BufWritePost", {
	pattern = M.dotfiles .. "/home/*",
	callback = function(ev)
		local src = vim.fn.fnamemodify(ev.file, ":p")
		vim.system({ "chezmoi", "apply", "--force", "--source-path", src }, { text = true }, function(r)
			vim.schedule(function()
				if r.code == 0 then
					vim.notify("chezmoi: applied " .. vim.fn.fnamemodify(src, ":t"))
				else
					vim.notify("chezmoi apply failed:\n" .. (r.stderr or ""), vim.log.levels.ERROR)
				end
			end)
		end)
	end,
})

return M
