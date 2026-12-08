-- lua/todo2/utils/tree.lua
-- 树形缩进前缀构建（drawer / viewer 共用，字形来自 icons.tree 配置）

local M = {}

local config = require("todo2.config")

--- 构建树形缩进前缀
--- 无连接符的「缩进标记」风格（同 neo-tree / nvim-tree 的 indent markers）：
--- 每层 2 列，未收尾的层画竖线 "│ "，末节点那一层留空 "  "。
--- 竖线落在上一级折叠图标的下方，子节点图标每层右移 2 列。
--- @param depth integer 缩进深度
--- @param stack boolean[] 每层是否为最后一个节点的标记栈
--- @return string
function M.build_indent(depth, stack)
	if depth <= 0 then
		return ""
	end

	local indent = config.get("icons.tree") or {}
	local parts = {}

	for i = 1, depth do
		if i == depth then
			parts[i] = stack[i] and indent.last or indent.middle
		else
			parts[i] = stack[i] and indent.ws or indent.top
		end
	end

	return table.concat(parts)
end

return M
