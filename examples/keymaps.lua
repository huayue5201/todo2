-- examples/keymaps.lua
--
-- 推荐键位（复制进你的配置，或直接 require）。
-- todo2 只注册 `:Todo` 系列命令和极少数「智能回退」键，不占用 <leader> 前缀。
--
-- 键位约定（一套可以推导出来的规则，不是零散记忆）：
--   全局 = <leader>m<组><动作>；抽屉里的单键 == 那个动作字母（大小写一致）。
--   组字母 = 语义域：t 任务 / f 文件 / v 视图 / a 归档 / l 链接 / g git。
--   例：抽屉 D 设到期日 ↔ <leader>mtD；抽屉 o 预览 ↔ <leader>mvo。
--   常规编辑区（TODO / .md / 代码）只占普通模式键，且未命中任务时回退原生行为；
--   Visual 模式一个都不占（d/y/c/> 保持原生），批量删除用 :'<,'>TodoDel。
--   抽屉里少数动作没有对应全局键（<CR> 切状态、<BS> 删任务、y/d/p 剪切粘贴、O 排序、
--   L 关联其它项目、R 刷新、折叠键 zi/zo/zc/zR/zM），它们只在一个地方有意义；
--   抽屉 C 的编辑区入口是内置的 <leader>mC（buffer 局部，不占原生 C）。
--
-- 场景约束（scope）——这里用 todo2.keymaps.map 而不是裸 vim.keymap.set：
--   "global"  任何 buffer 都能用：入口 / 视图 / 文件 / git / 维护
--   "edit"    需要「光标处任务」：TODO 行或代码锚点行都行
--   "todo"    只在 TODO 文件里有意义：筛选 / 排序 / 同步当前文件
--   "code"    只在代码/文本文件里有意义：从代码行建任务 / 把代码行绑到任务
-- 这样「筛选」之类的键不会在无关 buffer 里白占一个 <leader> 序列，
-- 也不会在按下去之后才发现「当前上下文不支持」。详见 :h todo2-keymaps-scope。

local kmap = require("todo2.keymaps")

local map = function(lhs, rhs, desc)
	kmap.map(lhs, rhs, { desc = "todo2: " .. desc })
end

local edit = function(lhs, rhs, desc)
	kmap.map(lhs, rhs, { desc = "todo2: " .. desc, scope = "edit" })
end

local todo = function(lhs, rhs, desc)
	kmap.map(lhs, rhs, { desc = "todo2: " .. desc, scope = "todo" })
end

local code = function(lhs, rhs, desc)
	kmap.map(lhs, rhs, { desc = "todo2: " .. desc, scope = "code" })
end

-- 入口 / 维护（任何 buffer）
map("<leader>md", "<cmd>Todo<cr>", "task drawer (project tree)")
map("<leader>mh", "<cmd>Todo help<cr>", "help (`:h todo2`)")
map("<leader>mR", "<cmd>TodoSync!<cr>", "reconcile store vs files")
map("<leader>mD", "<cmd>TodoDoctor<cr>", "self-check")
map("<leader>mH", "<cmd>checkhealth todo2<cr>", "health check")

-- 从代码行出发（只在代码/文本文件里）
code("<leader>mc", "<cmd>TodoAdd<cr>", "new task from this code line (`:TodoInsert` = plain task)")
code("<leader>mtl", "<cmd>TodoLink<cr>", "link this code line to a task")

-- 「光标处任务」组（TODO 行与代码锚点行通用；末位 == 抽屉键）
edit("<leader>mts", "<cmd>TodoStatus<cr>", "pick a status          (drawer s)")
edit("<leader>mtt", "<cmd>TodoTag<cr>", "edit tags             (drawer t)")
edit("<leader>mtD", "<cmd>TodoDue<cr>", "set/clear the due date (drawer D)")
edit("<leader>mtS", "<cmd>TodoStart<cr>", "set/clear the start date (drawer S)")
edit("<leader>mti", "<cmd>TodoSet<cr>", "status/tags/start/due in one panel (drawer i)")
edit("<leader>mte", "<cmd>TodoTask rename<cr>", "edit the task title    (drawer e)")
edit("<leader>mtE", "<cmd>TodoTask desc<cr>", "edit the task body     (drawer E)")
edit("<leader>mtc", "<cmd>TodoContext<cr>", "copy task context as Markdown (drawer c)")
edit("<leader>mtj", "<cmd>TodoJump<cr>", "jump between TODO task and code")
edit("<leader>max", "<cmd>TodoArchive<cr>", "archive the task group (drawer x)")
edit("<leader>mlL", "<cmd>TodoRel<cr>", "relate to a task in another project (drawer L)")

-- TODO 文件专属（离开 TODO 文件这些键不注册）
todo("<leader>mtf", "<cmd>TodoFilter<cr>", "filter (drawer f)")
todo("<leader>mtF", "<cmd>TodoFilter!<cr>", "clear the filter (drawer F)")
todo("<leader>mS", "<cmd>TodoSync<cr>", "rescan this TODO file into the store")
-- 抽屉排序只影响抽屉（抽屉里按 O 即可），没有全局键：不占序列。

-- 视图组（末位 == 抽屉键；任何 buffer）
map("<leader>mvo", "<cmd>TodoView float<cr>", "preview in a floating window (drawer o)")
map("<leader>mvP", "<cmd>TodoView preview<cr>", "smart preview TODO/code (drawer P: code only)")
map("<leader>mvs", "<cmd>TodoView split<cr>", "open in a horizontal split")
map("<leader>mvv", "<cmd>TodoView vsplit<cr>", "open in a vertical split")
map("<leader>mve", "<cmd>TodoView edit<cr>", "open for editing")
map("<leader>mvc", "<cmd>TodoCalendar<cr>", "calendar: pick a date / project timeline (drawer C)")
map("<leader>mvg", "<cmd>TodoGlobal<cr>", "global view: active tasks across all projects")

-- 文件组（末位 == 抽屉键；抽屉里在文件头按 a/r/d）
map("<leader>mfa", "<cmd>TodoFile new<cr>", "new TODO file (drawer a)")
map("<leader>mfr", "<cmd>TodoFile rename<cr>", "rename file (drawer r)")
map("<leader>mfd", "<cmd>TodoFile delete<cr>", "delete file (drawer d on a file header)")

-- 归档组（恢复 / 浏览不需要光标任务）
map("<leader>mau", "<cmd>TodoUnarchive<cr>", "restore archived tasks")
map("<leader>mav", "<cmd>TodoArchiveView<cr>", "browse the archive (tree)")
map("<leader>maq", "<cmd>TodoArchiveView!<cr>", "browse the archive (quickfix list)")

-- 链接组（任何 buffer）
map("<leader>mla", "<cmd>TodoLinks<cr>", "all code links (quickfix)")
map("<leader>mlb", "<cmd>TodoLinks!<cr>", "links in this buffer (loclist)")

-- git 组（抽屉内 gs/gr/gb 同字母；任何 buffer）
map("<leader>mgs", "<cmd>TodoGit sync<cr>", "apply commit-message references (drawer gs)")
map("<leader>mgr", "<cmd>TodoGit review<cr>", "check dirty files for task anchors (drawer gr)")
map("<leader>mgb", "<cmd>TodoGit blame<cr>", "history of this task's code (drawer gb)")

-- 说明：`TodoSort` 只影响抽屉，用抽屉里的 O；`TodoQuickfix` 与当前上下文相关，
-- 需要时直接用命令 `:TodoQuickfix`，不占用全局序列。
