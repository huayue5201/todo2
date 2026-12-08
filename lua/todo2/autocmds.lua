-- lua/todo2/autocmds.lua
-- 统一事件处理：TODO 文件 + 代码文件渲染

local M = {}

local events = require("todo2.core.events")
local id = require("todo2.utils.id")
local autosave = require("todo2.core.autosave")
local core = require("todo2.store.task.core")
local format = require("todo2.utils.format")
local due_utils = require("todo2.utils.due")
local sync = require("todo2.core.sync")
local conceal = require("todo2.render.conceal")
local buffer = require("todo2.utils.buffer")
local file = require("todo2.utils.file")
local config = require("todo2.config")
local code_render = require("todo2.render.code_render")
local code_tracker = require("todo2.core.code_tracker")
local code_block = require("todo2.code_block")
local constants = require("todo2.constants")

local async_util = require("todo2.utils.async")

local augroup = vim.api.nvim_create_augroup("Todo2", { clear = true })
local debounce_tasks = {}

--- 扫描 TODO 文件中的所有任务 ID
---@param bufnr number
---@return string[]
local function scan_todo_ids(bufnr)
	local ids = {}
	local lines = buffer.get_lines(bufnr)

	for _, line in ipairs(lines) do
		local task_id = id.extract_id_from_line(line)
		if task_id then
			ids[task_id] = true
		end
	end

	local result = {}
	for task_id in pairs(ids) do
		table.insert(result, task_id)
	end
	return result
end

--- 渲染单个 buffer（TODO 文件走同步+conceal，代码文件走 extmark 标记）。
--- 提取为公共函数：既被 BufRead 自动渲染使用，也供惰性入口手动调用。
function M.render_buffer(buf)
	if not buffer.is_valid(buf) then
		return
	end

	-- 标记已渲染：会话恢复（resession 加载期间 eventignore=all）会吞掉 BufRead，
	-- 由 BufEnter/TabEnter 补渲染时用此标记去重。
	pcall(function()
		vim.b[buf].todo2_rendered = true
	end)

	local path = buffer.get_path(buf)
	local nvim_store = require("todo2.store.nvim_store")
	local in_project = path ~= "" and nvim_store.path_in_current_project(path)

	if file.is_todo_file(path) then
		-- ⭐ 同步存储（建立索引和父子关系，否则进度条/统计会显示“暂无任务”）
		pcall(sync.sync_todo_file, path)

		events.emit("initial_render", {
			file = path,
			bufnr = buf,
			changed_ids = scan_todo_ids(buf),
		})
		conceal.apply_buffer_conceal(buf)

		-- git 集成：打开即可增量同步（默认 manual，避免大仓库每次打开都跑 git）
		if config.get("git.trigger") == "on_open" then
			async_util.defer(function()
				pcall(require("todo2.handlers.git").sync, { silent = true })
			end)
		end
	else
		-- render_file 自己会拒绝「当前项目里没有本文件锚点」的破坏性清空；
		-- 记录标记是在哪个项目下渲染的，项目根切回后据此强制重绘
		code_render.render_file(buf)
		vim.b[buf].todo2_render_project = in_project and nvim_store.project_key() or nil
	end
end

--- 本 buffer 的代码标记是否需要在项目根切回后重绘。
--- 仅在「文件属于当前项目，但标记是在别的项目下渲染/未渲染」时为真。
---@param buf integer
---@return boolean
local function code_project_stale(buf)
	if not buffer.is_valid(buf) then
		return false
	end
	local path = buffer.get_path(buf)
	if path == "" or file.is_todo_file(path) then
		return false
	end
	local nvim_store = require("todo2.store.nvim_store")
	return nvim_store.path_in_current_project(path)
		and vim.b[buf].todo2_render_project ~= nvim_store.project_key()
end

--- 文件打开时统一渲染
function M.setup_initial_render()
	vim.api.nvim_create_autocmd({ "BufRead", "BufNewFile" }, {
		group = augroup,
		pattern = "*",
		callback = function(args)
			local buf = args.buf
			async_util.delay(50, function()
				M.render_buffer(buf)
			end)
		end,
	})

	-- 补渲染：resession 恢复会话时 `eventignore=all`，BufRead 不会触发；
	-- 首次进入该 tab/buffer 时渲染一次（此时 tab 的 tcd 已生效，store 绑定到正确项目）。
	local function render_once(buf)
		if not buffer.is_valid(buf) then
			return
		end
		if vim.bo[buf].buftype ~= "" or buffer.get_path(buf) == "" then
			return
		end
		-- 项目根切回该 buffer 所属项目（如从依赖库返回）时，即使已标记 rendered
		-- 也要重绘，恢复/校正标记
		if code_project_stale(buf) then
			M.render_buffer(buf)
			return
		end
		if vim.b[buf].todo2_rendered then
			return
		end
		M.render_buffer(buf)
	end

	vim.api.nvim_create_autocmd("BufEnter", {
		group = augroup,
		pattern = "*",
		callback = function(args)
			async_util.delay(50, function()
				render_once(args.buf)
			end)
		end,
	})

	vim.api.nvim_create_autocmd("TabEnter", {
		group = augroup,
		callback = function()
			local tab = vim.api.nvim_get_current_tabpage()
			async_util.delay(50, function()
				-- 期间又切走了：等下次进入该 tab 再渲染，避免用错 cwd 的 store
				if vim.api.nvim_get_current_tabpage() ~= tab then
					return
				end
				for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
					render_once(vim.api.nvim_win_get_buf(win))
				end
			end)
		end,
	})

	-- 项目根切换（:cd / :tcd；tab-workspace 跟随 c-] 跳转时也会触发）：
	-- 根切回本文件所属项目后，重绘被「别的项目」晾在一边的代码标记。
	vim.api.nvim_create_autocmd("DirChanged", {
		group = augroup,
		callback = function()
			async_util.delay(50, function()
				local nvim_store = require("todo2.store.nvim_store")
				local key = nvim_store.project_key()
				for _, buf in ipairs(vim.api.nvim_list_bufs()) do
					if vim.api.nvim_buf_is_loaded(buf) and buffer.is_valid(buf) and vim.b[buf].todo2_rendered then
						local path = buffer.get_path(buf)
						if
							path ~= ""
							and not file.is_todo_file(path)
							and vim.b[buf].todo2_render_project ~= key
							and nvim_store.path_in_current_project(path)
						then
							M.render_buffer(buf)
						end
					end
				end
			end)
		end,
	})
end

--- 文本变更时同步存储（仅 TODO 文件，仅同步内容不同步 checkbox）
function M.setup_text_change()
	vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
		group = augroup,
		pattern = file.todo_autocmd_pattern(),
		callback = function(args)
			local buf = args.buf
			if not buffer.is_valid(buf) then
				return
			end

			local path = buffer.get_path(buf)
			if path == "" then
				return
			end

			local cursor = vim.api.nvim_win_get_cursor(0)
			if not cursor then
				return
			end

			local line_num = cursor[1]
			local line = buffer.get_line(buf, line_num)
			if not line or line == "" then
				return
			end

			local parsed = format.parse_task_line(line)
			local changed_ids = {}

			if parsed and parsed.id then
				local task = core.get_task(parsed.id)
				if task then
					if parsed.content and parsed.content ~= task.core.content then
						core.update_content(parsed.id, parsed.content)
						table.insert(changed_ids, parsed.id)
					end
					-- 行内 @date 被手工改掉（增/删/改）时同步存储；非法值不落库
					local due = due_utils.is_date(parsed.due) and parsed.due or nil
					if due ~= task.core.due then
						core.set_due(parsed.id, due)
						if not vim.tbl_contains(changed_ids, parsed.id) then
							table.insert(changed_ids, parsed.id)
						end
					end
				end
			end

			if #changed_ids > 0 then
				events.emit("todo_edit", {
					file = path,
					bufnr = buf,
					changed_ids = changed_ids,
				})
			end

			conceal.apply_smart_conceal(buf, { line_num })
		end,
	})
end

--- 文件保存前同步（仅 TODO 文件）
function M.setup_write_pre()
	vim.api.nvim_create_autocmd("BufWritePre", {
		group = augroup,
		pattern = file.todo_autocmd_pattern(),
		callback = function(args)
			local buf = args.buf
			if not buffer.is_valid(buf) then
				return
			end

			-- 程序化写入（core/line_edit）自己算好了整行、并且写盘后立刻同步，跳过这里
			if vim.b[buf].todo2_programmatic_write then
				return
			end

			local path = buffer.get_path(buf)
			if path == "" then
				return
			end

			-- 保存前把各任务正文缩进规整到列表项内容列（同步执行，写盘即生效）
			if config.get("description.format_on_save") ~= false then
				require("todo2.handlers.description").format_buffer(buf)
			end

			-- 防抖：取消上一轮，300ms 后同步存储
			async_util.debounce(debounce_tasks, buf, 300, function()
				if buffer.is_valid(buf) then
					local result = sync.sync_todo_file(path)
					if #result.changed_ids > 0 then
						events.emit("todo_sync", {
							file = path,
							bufnr = buf,
							changed_ids = result.changed_ids,
						})
						conceal.apply_buffer_conceal(buf)
					end
				end
			end)
		end,
	})
end

--- 文件保存后刷新（所有文件）
function M.setup_write_post()
	vim.api.nvim_create_autocmd("BufWritePost", {
		group = augroup,
		pattern = "*",
		callback = function(args)
			local buf = args.buf
			if not buffer.is_valid(buf) then
				return
			end

			-- 程序化写入（line_edit：状态写回 / 删除 / 移动）时 store 已同步，调用方也会
			-- 自己发事件刷新。这里再发一次 todo_save 会让该文件和所有关联文件（包括当前
			-- 代码 / 笔记 buffer）在 30ms 后再整体重绘一遍，与首轮重绘错开一次刷新 —— 这就是
			-- 切换状态时看到的闪烁。
			if vim.b[buf].todo2_programmatic_write then
				return
			end

			local path = buffer.get_path(buf)

			async_util.delay(30, function()
				if not buffer.is_valid(buf) then
					return
				end

				if file.is_todo_file(path) then
					events.emit("todo_save", {
						file = path,
						bufnr = buf,
						changed_ids = scan_todo_ids(buf),
					})
					conceal.apply_buffer_conceal(buf)
				else
					code_render.render_file(buf)
				end
			end)
		end,
	})
end

--- 退出插入模式时自动保存（仅 TODO 文件）
function M.setup_insert_leave()
	vim.api.nvim_create_autocmd("InsertLeave", {
		group = augroup,
		pattern = file.todo_autocmd_pattern(),
		callback = function()
			local buf = vim.api.nvim_get_current_buf()
			if not buffer.is_valid(buf) then
				return
			end

			if not vim.api.nvim_get_option_value("modified", { buf = buf }) then
				return
			end

			local path = buffer.get_path(buf)
			autosave.flush(buf, function(success, err)
				if success then
					events.emit("todo_autosave", {
						file = path,
						bufnr = buf,
						changed_ids = scan_todo_ids(buf),
					})
					conceal.apply_buffer_conceal(buf)
				elseif err then
					vim.notify("Autosave failed: " .. err, vim.log.levels.ERROR)
				end
			end)
		end,
	})
end

function M.cleanup(bufnr)
	if bufnr then
		async_util.cancel(debounce_tasks, bufnr)
	else
		for _, key in ipairs(vim.tbl_keys(debounce_tasks)) do
			async_util.cancel(debounce_tasks, key)
		end
	end
end

--- 进入窗口时确保 conceal 已为当前窗口设置。
--- buffer 可能在被显示之前就已加载/渲染（例如预览、同步或 AI/MCP 读取），
--- 此时窗口的 conceallevel 仍是 0，隐藏标记不会生效；也可能此前已应用过标签筛选，
--- 但重新打开（新窗口）时需要重新应用。
function M.setup_win_enter()
	vim.api.nvim_create_autocmd("BufWinEnter", {
		group = augroup,
		pattern = file.todo_autocmd_pattern(),
		callback = function(args)
			local buf = args.buf
			if not buffer.is_valid(buf) then
				return
			end
			-- 延迟到 BufRead 的 50ms 渲染之后再判断，避免对正常打开重复渲染
			async_util.delay(60, function()
				if not buffer.is_valid(buf) or vim.fn.bufwinid(buf) == -1 then
					return
				end
				local ns = constants.ns("conceal")
				local has_marks = #vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) > 0
				if not has_marks then
					M.render_buffer(buf)
				else
					pcall(function()
						conceal.setup_window_conceal(buf)
						require("todo2.render.filter").refresh(buf)
					end)
				end
			end)
		end,
	})
end

function M.setup()
	M.setup_initial_render()
	M.setup_text_change()
	M.setup_write_pre()
	M.setup_write_post()
	M.setup_insert_leave()
	M.setup_win_enter()
	code_tracker.setup()

	-- LSP 附加到 buffer 后，预取 documentSymbol 符号表，
	-- 使同步的 get_block_at_line / get_all_blocks 能命中 LSP 缓存
	vim.api.nvim_create_autocmd("LspAttach", {
		group = augroup,
		callback = function(args)
			async_util.delay(100, function()
				if buffer.is_valid(args.buf) then
					code_block.prefetch_symbols(args.buf)
				end
			end)
		end,
	})

	vim.api.nvim_create_autocmd("BufDelete", {
		group = augroup,
		callback = function(args)
			M.cleanup(args.buf)
			pcall(function()
				require("todo2.render.filter").clear(args.buf)
			end)
		end,
	})
end

return M
