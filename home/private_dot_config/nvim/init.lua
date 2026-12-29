-- neovim config (started from bread's: github.com/BreadOnPenguins/nvim)
-- keymaps: lua/config/mappings.lua · plugin settings: lua/plugins/
-- colors follow the wallpaper (pywal16), so there is no theme switcher.

-- vim-plug + plugins install themselves on the first start with internet.
-- Offline (fresh install without network) nvim still starts cleanly without
-- plugins and says how to get them. The offline ISO ships them preinstalled.
local data_dir = vim.fn.stdpath('data')
local plug_vim = data_dir .. '/site/autoload/plug.vim'
if vim.fn.filereadable(plug_vim) == 0 then
	vim.fn.system({ 'curl', '-fsLo', plug_vim, '--create-dirs', '--max-time', '15',
		'https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim' })
	vim.o.runtimepath = vim.o.runtimepath
end
local have_plug = vim.fn.filereadable(plug_vim) == 1
local have_plugins = vim.fn.isdirectory(data_dir .. '/plugged/lualine.nvim') == 1
if have_plug and not have_plugins then   -- first start: install, then reload this file
	vim.cmd('autocmd VimEnter * PlugInstall --sync | source $MYVIMRC')
end

vim.g.start_time = vim.fn.reltime()
vim.loader.enable()

if have_plug then
	local Plug = vim.fn['plug#']
	vim.call('plug#begin')
	Plug('uZer/pywal16.nvim', { ['as'] = 'pywal16' })     -- colors from the wallpaper
	Plug('goolord/alpha-nvim')                             -- start menu
	Plug('ibhagwan/fzf-lua')                               -- find files, grep, recent files
	Plug('nvim-tree/nvim-tree.lua')                        -- file tree
	Plug('nvim-tree/nvim-web-devicons')                    -- icons
	Plug('nvim-lualine/lualine.nvim')                      -- statusline
	Plug('romgrk/barbar.nvim')                             -- buffer tabs
	Plug('folke/which-key.nvim')                           -- shows leader mappings
	Plug('nvim-treesitter/nvim-treesitter', { ['branch'] = 'master' }) -- syntax (master: the config uses nvim-treesitter.configs, gone on main)
	Plug('lewis6991/gitsigns.nvim')                        -- git changes in the gutter
	Plug('windwp/nvim-autopairs')                          -- close brackets/quotes
	Plug('numToStr/Comment.nvim')                          -- gcc to comment
	Plug('catgoose/nvim-colorizer.lua')                    -- show #hex colors
	Plug('MeanderingProgrammer/render-markdown.nvim')      -- nicer markdown
	vim.call('plug#end')
end

require("config.mappings")
require("config.options")
require("config.autocmd")
require("config.lazygit")

if have_plugins then
	vim.cmd.colorscheme("pywal16")
	require("plugins.alpha")
	require("plugins.barbar")
	require("plugins.colorizer")
	require("plugins.comment")
	require("plugins.gitsigns")
	require("plugins.lualine")
	require("plugins.render-markdown")

	vim.defer_fn(function() -- non-essential, after the first screen is drawn
		require("plugins.autopairs")
		require("plugins.fzf-lua")
		require("plugins.nvim-tree")
		require("plugins.treesitter")
		require("plugins.which-key")
	end, 100)
elseif not have_plug then
	vim.schedule(function()
		vim.notify("nvim plugins aren't installed yet: connect to the internet and restart nvim (or run :PlugInstall)", vim.log.levels.WARN)
	end)
end
