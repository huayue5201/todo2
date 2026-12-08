-- test/project_switch.lua —— 项目根切换（c-] 跳到依赖库）不应抹掉代码锚点标记。
-- 运行：./scripts/test.sh project_switch
--
-- 回归背景：tab-workspace 会跟随 c-] 把 tab 根切到依赖库；旧实现里 todo2 在
-- 依赖库根下用「依赖库的 store」重绘原 buffer，查不到任务 → 清空全部 extmark，
-- 且 todo2_rendered 守卫阻止返回后重绘，只有重启 Neovim 才能恢复。

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.runtimepath:prepend(vim.fn.fnamemodify(root, ":h") .. "/nvim-store3")
vim.opt.runtimepath:prepend(root)

local base = vim.fn.tempname()
local A = base .. "/proj-a"
local D = base .. "/dep-lib"
vim.fn.mkdir(A, "p")
vim.fn.mkdir(D, "p")
vim.fn.writefile({ "local x = 1", "local y = 2" }, A .. "/a.lua")
vim.fn.writefile({ "local z = 9" }, D .. "/dep.lua")

vim.fn.chdir(A)
vim.o.hidden = true
require("todo2").setup({})

local fails = 0
local function check(name, cond, extra)
	if cond then
		print("PASS " .. name)
	else
		fails = fails + 1
		print("FAIL " .. name .. (extra and (" — " .. tostring(extra)) or ""))
	end
end

local ns = vim.api.nvim_create_namespace("code_render")
local function marks(buf)
	return #vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})
end

local a_buf = vim.fn.bufadd(A .. "/a.lua")
vim.fn.bufload(a_buf)
vim.api.nvim_set_current_buf(a_buf)
vim.wait(300)

require("todo2.creation.service").create_code_link(a_buf, 2, "abc123", "anchored task", function() end)
vim.wait(300)
require("todo2.render.code_render").render_file(a_buf)
check("initial markers rendered", marks(a_buf) == 1, marks(a_buf))

-- 模拟 c-] 跳进依赖库：tab 根被切到依赖库项目
vim.cmd("cd " .. vim.fn.fnameescape(D))
check("cwd switched to dependency project", vim.fn.resolve(vim.fn.getcwd()) == vim.fn.resolve(D), vim.fn.getcwd())

-- 依赖库项目下发起的重绘（BufWritePost / BufEnter / 手动）必须不清标记
require("todo2.autocmds").render_buffer(a_buf)
require("todo2.render.code_render").render_file(a_buf)
check("markers survive render under wrong project root", marks(a_buf) == 1, marks(a_buf))

-- 根切回原项目：DirChanged 应自愈重绘
vim.cmd("cd " .. vim.fn.fnameescape(A))
vim.wait(400)
check("markers restored after root returns", marks(a_buf) == 1, marks(a_buf))
check("render project rebound to original", vim.b[a_buf].todo2_render_project ~= nil)

print("")
if fails == 0 then
	print("ALL PASS")
else
	print(fails .. " FAILED")
	os.exit(1)
end
