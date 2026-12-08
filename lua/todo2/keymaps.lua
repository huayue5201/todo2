-- lua/todo2/keymaps.lua
-- TODO 文件内核心映射（buffer-local），由插件自动提供。
-- 全局 <leader>m* 映射不在此处，由用户按需自行配置。
--
-- 这里只放「只在 TODO 文件里才有意义」的动作；通用的智能键（<CR>/<BS>/<S-Tab>）
-- 由 plugin/todo2.lua 按普通文件 buffer 统一挂载，查看窗口的 `q` 由窗口自己挂。
--
-- M.map() 给用户映射加「场景约束」，避免把一个只在 TODO 文件里才有意义的动作
-- （筛选 / 排序 / 改日期……）装到全局，在任何 buffer 里都占着一个按键。
-- 见 :h todo2-keymaps-scope 与 examples/keymaps.lua。

local M = {}

local file = require("todo2.utils.file")

--- 一条映射的适用场景：
---   global —— 任何 buffer（打开视图、文件、git 等不需要光标任务的命令）
---   todo   —— 只在 TODO 文件里（筛选 / 排序 / 同步当前文件）
---   code   —— 只在普通代码/文本文件里（从代码行建任务、把代码行绑到任务）
---   edit   —— TODO 文件和普通文件都算（需要「光标处任务」的动作）
---@alias Todo2MapScope "global"|"todo"|"code"|"edit"
local SCOPES = { global = true, todo = true, code = true, edit = true }

---@type { lhs: string, rhs: any, mode: string|string[], opts: table, scope: Todo2MapScope }[]
local user_maps = {}

---当前 buffer 是否落在某个作用域内。
---@param scope Todo2MapScope
---@param buf number
---@return boolean
local function in_scope(scope, buf)
	if scope == "global" then
		return true
	end
	local path = vim.api.nvim_buf_get_name(buf)
	local is_todo = file.is_todo_file(path)
	if scope == "todo" then
		return is_todo
	end
	local ordinary = vim.bo[buf].buftype == "" and path ~= ""
	if scope == "code" then
		return ordinary and not is_todo
	end
	return is_todo or ordinary -- edit
end

---把已注册的映射铺到某个 buffer（只铺适用场景内的）。
---@param buf number
local function apply_to_buffer(buf)
	for _, m in ipairs(user_maps) do
		if in_scope(m.scope, buf) then
			vim.keymap.set(m.mode, m.lhs, m.rhs, vim.tbl_extend("force", m.opts, { buffer = buf }))
		end
	end
end

local user_autocmd

local function ensure_user_autocmd()
	if user_autocmd then
		return
	end
	user_autocmd = vim.api.nvim_create_autocmd("BufEnter", {
		group = vim.api.nvim_create_augroup("Todo2ScopedKeymaps", { clear = true }),
		callback = function(args)
			apply_to_buffer(args.buf)
		end,
	})
end

---注册一条带场景约束的用户映射（替代裸 vim.keymap.set）。
---
---```lua
---local km = require("todo2.keymaps")
---km.map("<leader>mtf", "<cmd>TodoFilter<cr>", { desc = "todo2: filter", scope = "todo" })
---km.map("<leader>mts", "<cmd>TodoStatus<cr>", { desc = "todo2: status", scope = "edit" })
---km.map("<leader>md", "<cmd>Todo<cr>", { desc = "todo2: drawer" })
---```
---
---`scope` 省略时为 `global`；其余字段与 |vim.keymap.set()| 相同
---（`buffer` 由这里管理，传了也会被忽略）。
---@param lhs string
---@param rhs string|function
---@param opts? table { desc?, scope?: Todo2MapScope, mode?: string|string[], silent?, nowait?, remap? }
function M.map(lhs, rhs, opts)
	opts = vim.deepcopy(opts or {})
	local scope = opts.scope or "global"
	if not SCOPES[scope] then
		vim.notify(("todo2.keymaps: unknown scope %q (global|todo|code|edit)"):format(tostring(scope)), vim.log.levels.ERROR)
		return
	end
	opts.scope = nil
	local mode = opts.mode or "n"
	opts.mode = nil
	opts.buffer = nil

	if scope == "global" then
		vim.keymap.set(mode, lhs, rhs, opts)
		return
	end

	user_maps[#user_maps + 1] = { lhs = lhs, rhs = rhs, mode = mode, opts = opts, scope = scope }
	ensure_user_autocmd()
	-- 当前 buffer 已经存在（配置在启动时执行），立即生效，不必等下一次 BufEnter
	apply_to_buffer(vim.api.nvim_get_current_buf())
end

function M.setup()
	vim.api.nvim_create_autocmd("BufEnter", {
		pattern = file.todo_autocmd_pattern(),
		callback = function(args)
			local buf = args.buf
			-- 惰性加载 handlers，避免 setup 时连带加载重模块
			local handlers = require("todo2.handlers")

			-- 新增任务统一用 <localleader>（buffer 局部，避免抢占全局 <leader>n 笔记组）
			vim.keymap.set("n", "<localleader>n", handlers.ui_insert_task, { buffer = buf, desc = "New task" })
			vim.keymap.set("n", "<localleader>nc", handlers.ui_insert_subtask, { buffer = buf, desc = "New subtask" })
			vim.keymap.set(
				"n",
				"<localleader>ns",
				handlers.ui_insert_sibling,
				{ buffer = buf, desc = "New sibling task" }
			)
			-- 派给 ask-agent（未安装时它会自行提示并返回）
			vim.keymap.set("n", "<localleader>a", function()
				require("todo2.integrations.ask_agent").ask()
			end, { buffer = buf, desc = "Ask an agent about this task" })
			vim.keymap.set(
				"v",
				"<CR>",
				handlers.ui_toggle_selected,
				{ buffer = buf, desc = "Toggle selected tasks' status" }
			)
		end,
	})
end

return M
