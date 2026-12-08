-- lua/todo2/render/highlights.lua
-- 精简版：只保留当前 todo2 架构需要的高亮组
--
-- 颜色策略：所有颜色都从当前 colorscheme 的语义高亮组采样（见 utils/theme），
-- 采不到才用内置回退色；换主题时由 ColorScheme 自动重算，无需用户配置。
-- 想固定自己的颜色，直接 `:hi TodoDue guifg=#xxxxxx` 即可（换主题后会被重算，
-- 需要长期固定请用 ColorScheme 自动命令重新覆盖）。

local M = {}

local config = require("todo2.config")
local core_status = require("todo2.core.status")
local theme = require("todo2.utils.theme")

---------------------------------------------------------------------
-- HSL → HEX（主题没提供可用颜色时的兜底）
---------------------------------------------------------------------
function M.hsl_to_hex(h, s, l)
	local function f(n)
		local k = (n + h / 30) % 12
		local a = s * math.min(l, 1 - l)
		local c = l - a * math.max(-1, math.min(math.min(k - 3, 9 - k), 1))
		return math.floor(c * 255 + 0.5)
	end
	return string.format("#%02x%02x%02x", f(0), f(8), f(4))
end

---------------------------------------------------------------------
-- 主题色生成（checkbox / 状态）
---------------------------------------------------------------------
function M.generate_theme_color(kind)
	local h = 120
	local s = (kind == "done") and 0.70 or 0.20
	local l = (vim.o.background == "dark") and ((kind == "done") and 0.75 or 0.55)
		or ((kind == "done") and 0.35 or 0.25)
	return M.hsl_to_hex(h, s, l)
end

---------------------------------------------------------------------
-- 静态高亮（颜色全部来自主题）
---------------------------------------------------------------------
---@return table<string, table>
function M.static_highlights()
	local comment = theme.fg("Comment", "#868e96")
	local dim = theme.fg({ "NonText", "Comment" }, "#565f89")
	local time = theme.fg("Comment", "#8a8a8a")
	local meta_id = theme.fg({ "Comment", "NonText" }, "#697b96")
	local tag = theme.fg({ "Special", "Identifier", "DiagnosticInfo" }, "#7dcfff")
	local blue = theme.fg({ "Function", "Directory", "DiagnosticInfo" }, "#7aa2f7")
	local green = theme.fg({ "DiagnosticOk", "String", "DiagnosticInfo" }, "#73daca")
	local warn = theme.fg({ "DiagnosticWarn", "WarningMsg" }, "#e0af68")
	local danger = theme.fg({ "DiagnosticError", "ErrorMsg" }, "#f7768e")

	return {
		-- 完成状态
		TodoCompleted = { fg = comment, strikethrough = true, italic = true },
		TodoStrikethrough = { fg = comment, strikethrough = true },

		-- 完成任务正文随动变暗（无删除线）
		TodoDescCompleted = { fg = comment },

		-- 有正文的标识图标
		TodoDescIcon = { fg = dim },

		-- 时间戳统一高亮
		TodoTime = { fg = time },

		-- 代码端虚拟行箭头（上方 󱞡 / 下方 󱞽）
		TodoCodeRenderArrow = { fg = dim },

		-- 同一代码行多任务被折叠时的「+N」提示
		TodoCodeRenderMore = { fg = dim, italic = true },

		-- 同一代码行内后代任务的层级前缀（└）
		TodoCodeRenderTree = { fg = dim },

		-- 任务标签（真实文本，多值）
		TodoTag = { fg = tag, italic = true },

		-- 到期日（纯日期字段）：常规 / 临近 / 过期
		TodoDue = { fg = blue },
		TodoDueSoon = { fg = warn },
		TodoDueOverdue = { fg = danger, bold = true },

		-- 行尾元数据块：键名加粗，值按语义着色（时间戳统一 TodoTime）
		TodoMetaKey = { fg = dim, bold = true },
		TodoMetaId = { fg = meta_id, italic = true },
		TodoMetaStart = { fg = green },

		-- 代码锚点失联提示
		TodoAnchorLost = { fg = warn },

		-- 全局视图（:TodoGlobal）
		TodoGlobalHeader = { fg = dim, italic = true },
		TodoGlobalProject = { fg = blue, bold = true },
		TodoGlobalBlocked = { fg = danger },

		-- 代码锚点精确列：只做 token 区间标记，不占宽度；
		-- 下划线颜色由 setup_status_highlights 生成 TodoCodeAnchorSpan<Status> 覆盖。
		TodoCodeAnchorSpan = { undercurl = true, sp = theme.sp({ "DiagnosticWarn", "WarningMsg" }, "#ffaa00"), bold = true },
	}
end

---------------------------------------------------------------------
-- 动态进度条高亮
---------------------------------------------------------------------
-- 主题（如 night-owl.nvim）已经定义过就沿用主题色；自己写过的那份在换主题时重算
local progress_owned = {}
local function setup_progress_hl(name, color)
	if progress_owned[name] or vim.fn.hlexists(name) == 0 then
		vim.api.nvim_set_hl(0, name, { fg = color })
		progress_owned[name] = true
	end
end

function M.setup_dynamic_progress_highlights()
	setup_progress_hl("Todo2ProgressDone", theme.fg({ "DiagnosticOk", "String" }, M.generate_theme_color("done")))
	setup_progress_hl(
		"Todo2ProgressTodo",
		theme.fg({ "DiagnosticInfo", "Special", "Function" }, M.generate_theme_color("todo"))
	)
end

---------------------------------------------------------------------
-- 状态颜色（循环状态按主题语义色，终态灰色）
---------------------------------------------------------------------
function M.setup_status_highlights()
	local cycle = config.get("status.cycle") or {}
	for index, def in ipairs(cycle) do
		local hl_name = core_status.get_hl_group(def.label)
		local color = theme.status_color(def, index)
		vim.api.nvim_set_hl(0, hl_name, { fg = color })
		-- 代码锚点下划线跟随任务内容色，而不是固定琥珀色
		local anchor_hl = "TodoCodeAnchorSpan" .. def.label:gsub("^%l", string.upper)
		vim.api.nvim_set_hl(0, anchor_hl, { undercurl = true, sp = color, bold = true })
	end

	-- 固定终态图标高亮（灰色，无删除线；删除线由内容层单独处理）
	local function terminal_color(name)
		local def = config.get("status.terminal." .. name) or {}
		if def.color and def.color ~= "" and def.color ~= "auto" then
			return def.color
		end
		return theme.fg("Comment", "#868e96")
	end
	local terminal = {
		TodoStatusCompleted = terminal_color("completed"),
		TodoStatusArchived = terminal_color("archived"),
	}
	for name, color in pairs(terminal) do
		vim.api.nvim_set_hl(0, name, { fg = color })
		local anchor_hl = name:gsub("^TodoStatus", "TodoCodeAnchorSpan")
		vim.api.nvim_set_hl(0, anchor_hl, { undercurl = true, sp = color, bold = true })
	end
end

---------------------------------------------------------------------
-- 静态高亮初始化
---------------------------------------------------------------------
function M.setup_static_highlights()
	for name, hl in pairs(M.static_highlights()) do
		if hl then
			vim.api.nvim_set_hl(0, name, hl)
		end
	end
end

---------------------------------------------------------------------
-- 主题切换后重算（颜色是采样成字面值的，必须重来一遍）
---------------------------------------------------------------------
local autocmd_ready = false
local function ensure_autocmd()
	if autocmd_ready then
		return
	end
	autocmd_ready = true
	local group = vim.api.nvim_create_augroup("Todo2Highlights", { clear = true })
	vim.api.nvim_create_autocmd("ColorScheme", {
		group = group,
		callback = function()
			local ok, err = pcall(M.setup)
			if not ok then
				vim.notify("todo2: refresh highlights failed: " .. tostring(err), vim.log.levels.WARN)
			end
		end,
	})
end

---------------------------------------------------------------------
-- 初始化所有高亮
---------------------------------------------------------------------
function M.setup()
	ensure_autocmd()
	M.setup_static_highlights()
	M.setup_dynamic_progress_highlights()
	M.setup_status_highlights()
end

return M
