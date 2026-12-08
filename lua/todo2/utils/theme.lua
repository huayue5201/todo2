-- lua/todo2/utils/theme.lua
-- 主题色解析：所有展示色优先从当前 colorscheme 的高亮组采样，
-- 取不到（无色或组不存在）才退回内置值。这样换主题后颜色自动跟随。

local M = {}

local function to_hex(value)
	if type(value) == "number" then
		return string.format("#%06x", value)
	end
	return nil
end

---取某个高亮组的属性值（#rrggbb）
---@param group string
---@param attr "fg"|"bg"|"sp"
---@return string|nil
function M.attr(group, attr)
	if not group or group == "" then
		return nil
	end
	local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = group, link = false })
	if not ok or type(hl) ~= "table" then
		return nil
	end
	return to_hex(hl[attr])
end

local function first(groups, attr, fallback)
	if type(groups) == "string" then
		groups = { groups }
	end
	for _, group in ipairs(groups or {}) do
		local color = M.attr(group, attr)
		if color then
			return color
		end
	end
	return fallback
end

---取前景色：groups 可以是单个组名或按优先级排列的组名列表
---@param groups string|string[]
---@param fallback string|nil
---@return string|nil
function M.fg(groups, fallback)
	return first(groups, "fg", fallback)
end

---取背景色
---@param groups string|string[]
---@param fallback string|nil
---@return string|nil
function M.bg(groups, fallback)
	return first(groups, "bg", fallback)
end

---取特殊色（undercurl 等）
---@param groups string|string[]
---@param fallback string|nil
---@return string|nil
function M.sp(groups, fallback)
	return first(groups, "sp", fallback)
end

---------------------------------------------------------------------
-- 状态色
---------------------------------------------------------------------
-- 未配置 color / hl 时按顺序回退到的语义组与内置色
local STATUS_GROUPS = { "DiagnosticOk", "Special", "DiagnosticError", "DiagnosticInfo", "DiagnosticWarn" }
local STATUS_FALLBACK = { "#51cf66", "#f5c2e7", "#ff6b6b", "#7aa2f7", "#e0af68" }

---解析状态定义的颜色：
---  color  显式值（"auto" 视为自动）
---  hl     从该高亮组取前景色
---  都没有  按状态在循环里的位置取语义色
---@param def table { color?: string, hl?: string }
---@param index integer|nil
---@return string
function M.status_color(def, index)
	local color = def.color
	if color and color ~= "" and color ~= "auto" then
		return color
	end

	local i = ((math.max(tonumber(index) or 1, 1) - 1) % #STATUS_GROUPS) + 1
	if def.hl and def.hl ~= "" then
		return M.fg(def.hl, STATUS_FALLBACK[i])
	end
	return M.fg(STATUS_GROUPS[i], STATUS_FALLBACK[i])
end

return M
