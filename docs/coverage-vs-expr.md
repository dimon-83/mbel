# expr 语言定义覆盖对照(mbel vs expr-lang)

对照基准:https://expr-lang.org/docs/language-definition 与
expr 仓库 docs/language-definition.md(commit 4b31df3, v1.17.8)。
测试证据:mbel 219 个 test 函数(`moon test` 常规计数 198 + 21 个
bench 经 `moon bench` 运行)——lexer_test 21 / parser_test 29 /
evaluator_test 28 / expr_test 42(parser 14 · eval 17 · opcode 4 ·
typed 4 · checker 4)/expr 白盒 3(lexer_wbtest)/engine_test 96(API 26 ·
预算 7 · builtin 16 · 聚合 10 · 对拍 9 · 稳定性 3 · 预算 parity 4 ·
bench 21);三目标(native / wasm-gc / js)均 198/198;另与真实 Jexl 的差分
corpus(3360+ 表达式,byte-identical)。双引擎性能/稳定性实测见 §7。
语法层覆盖更新:2026-09-06 4.4.1(lexer)+4.4.2(parser+求值)交付,
本轮(§1-§3)❌ 行大量转 ✅;未标"4.4.x"的行已实现。

图例:✅ 已实现且有测试 | 🟡 部分/语义受限 | ❌ 未实现

## 1. 字面量与数据结构

| 特性 | 状态 | 测试证据 | 备注 |
|---|---|---|---|
| 整数(十进制) | ✅ | lexer_test (21), corpus | JS double 承载,±2^53 内精确;expr 前端另有 Int64 字面量 EInt(4.4.3 前折叠为 NumVal) |
| 浮点 | ✅ | corpus `0.1+0.2` 等 | 正确舍入解析;最短格式输出 |
| hex/oct/bin/`_` 分隔 | ✅ | lexer_wbtest, parser_test, eval_test | 0x/0o/0b 与 `_`(expr 前端词法) |
| 指数字面量 `1e9` | ✅ | parser_test `1.5e-3` | 含 `E`/`e`/符号指数 |
| `.5` 形式 | ✅ | parser_test `.5` | 仅数字起始上下文词法化为浮点(与成员 `.` 区分) |
| 字符串 '…' / "…" | ✅ | lexer_test, corpus | 单双引号同一转义集 |
| 转义 `\xNN \uXXXX \u{…}` 八进制 | ✅ | lexer_wbtest, eval_test | 含 `\UXXXXXXXX`;非法转义/孤立代理/越界码点=词法错误(expr 语义) |
| 原始字符串 `` `…` `` | ✅ | lexer_wbtest, parser_test | 反引号内无转义,`` 双写转义反引号,允许真实换行 |
| 字节串 b"…" | ✅ | lexer_wbtest, eval_test, check_test | 词法/解析 ✅(`b"…"`/`B'…'`,转义=简单集+`\xNN`+八进制≤`\377`,`\u` 拒绝,非 ASCII 按 UTF-8 编码);求值 ✅(BytesVal:字节相等/len/索引含负索引/切片/聚合迭代/toJSON=base64/type()="array";见 §6.2 收尾②) |
| 布尔 true/false | ✅ | lexer_test | |
| nil | ✅ | eval_test `nil contains…` | nil 字面量(expr 前端)+NullVal 运行时存在 |
| 数组 [1,2,3] | ✅ | parser_test, corpus | |
| map {a:1, 'b':2} | ✅ | parser_test, corpus | key: ident/string/number/括号表达式 |
| 注释 // /* */ | ✅ | parser_test(lexer 层) | 行注释与块注释(块注释跨行计数正确) |

## 2. 运算符

| 特性 | 状态 | 测试证据 | 备注 |
|---|---|---|---|
| 算术 + - * / | ✅ | evaluator_test, corpus | JS 语义(`/` 不恒 float) |
| 整除 // | ✅ | corpus `7//2`=3 | Math.floor |
| 取模 % | ✅ | corpus | 精确 fmod(Dekker) |
| 幂 ^ | 🟡 | corpus | Jexl legacy:左结合 50;expr 前端:`^`/`**` 右结合 100(下一行) |
| ** 幂 | ✅ | parser_test, eval_test | 右结合;`-2**2`=-(2**2)(一元 90<100);负指数合法 |
| 比较 == != < <= > >= | ✅ | evaluator_test, corpus | JS loose ==;expr 严格 → 4.4.5 |
| 逻辑 && \|\| ! | ✅ | evaluator_test(短路) | 惰性求值 |
| not / and / or 词形 | ✅ | parser_test | 关键字词法;`and`/`or` 二元(15/10),`not` 一元(50)+后缀否定 |
| in / not in | ✅ / ✅ | corpus, parser_test, check_test, typed_builtin_test | 后缀否定集=in/matches/contains/startsWith/endsWith;`a not in b`→`not (a in b)`;字符串上的 legacy `in` 为子串语义(expr 报错,差异记录);**数组成员类型检查对齐 expr**(Compile 模式:`1 in ["a"]` 报 `cannot use int as type string in array`),成员相等用与 `==` 同一套相等(`1 in [1.0]`=true,与 `1 == 1.0` 一致);**映射表/对象键成员已支持**(`"a" in {a:1}`=true,与 expr 及 JS 对象 `in` 语义一致),Compile 模式按键类型检查(`1 in {a:1}` 报 `cannot use int as type string in map key`) |
| ?? 空合并 | ✅ | eval_test | expr 混用限制已实现(`1 ?? 2 + 3` 解析报错,提示用括号);链式 `a ?? b ?? c` 合法;仅 nil/undefined 触发 |
| .. 范围 | ✅ | builtin_test | 1e6 内存预算;负边界合法,降序空 |
| 切片 [1:3] [:3] [3:] | ✅ | eval_test(双引擎) | expr 语义:负边界 len+x、越界 clamp、from>to 为空;数组+字符串(字符串按字符,mbel 注:expr 按字节,非 ASCII 差异记录) |
| 可选链 ?. /?.[ | ✅ | parser_test, eval_test `user?.name` | 求值走 nil-safe drill(与 mbel drill 语义一致) |
| 链式比较 a<b<c | ✅ | parser_test(结构) | `< > <= >=` 合取;`==`/`!=` 不链 |
| matches 正则 | ✅ | regex_re2_test(Go RE2 对拍 **174 例** × 双引擎), builtin_test, want 表 033/034 | 右操作数是 RE2 模式,经翻译层(evaluator/regex_translate.mbt)转 core 方言:简写类、`.`(不含换行,`(?s)` dot-all)、字符类首/末位 `-`、裸 `(?i)`/内联标志、`\xHH`/`\x{H…}`、`\Q…\E`、`(?P<name>…)`、**`\p{…}`/`\P{…}`(类别与脚本,表由 Go 的 unicode 包生成)** 均与 RE2 一致。剩余裁剪:`(?m)`、类内 `\D`/`\W`/`\S`、类内 `\Q…\E`、类内 `\P{…}`、`(?U)`、`(?i)` 作用域内 `(?-i)`;非法模式透传 core 诊断 |
| contains/startsWith/endsWith 运算符 | ✅ | eval_test, parser_test | expr 语义是**运算符**(非函数):infix、nil-safe(空操作数=false),双引擎注册 |
| 管道 \| | ✅ | parser_test, eval_test | expr 管道:`x\|f(a)` desugar 为 `f(x,a)`;RHS 必须是调用(`1\|2` 解析报错);需宿主注册函数/转换 |
| 一元 -/!(优先级) | ✅ | parser_test, eval_test | expr:一元 -/+ 90、not/! 50、幂 100 → `-2**2`=-(2**2)、`2**-2` 合法;Jexl legacy 词法负号保留 |

## 3. 表达式形式

| 特性 | 状态 | 备注 |
|---|---|---|
| 三元 ?: / Elvis ?: | ✅ | evaluator_test, corpus;expr 前端 elvis=`a ?: b`(真值取 a) |
| if/else 块 | ✅ | expr 前端(parser_test/eval_test):`if c { seq } else { seq }`——两分支花括号与 `else` 均必选,分支体=完整序列(let/嵌套 if 可用),整体是表达式(需括号嵌入);仅表达式起点接受 `if`;else-if 链递归 |
| let 声明 + ; 序列 | ✅ | expr 前端(parser_test/eval_test,双引擎):`let` 仅限 prec-0 位置(顶层/括号/参数/if 块);`x;y` 普通序列合法,结果为末值;词法作用域(内层遮蔽;Eval 模式允许重声明——checker 的"禁止重声明"待 4.4.4);谓词/过滤器可读外层 let |
| 谓词 {#…} + #/#acc/#index/省略 # | ✅ | 花括号包裹与省略形式均支持(parser_test/eval_test);`.field` 相对访问=指针成员;未知指针后缀(#age)解析报错 |
| 方法调用 foo.bar() | 🟡 语法✅ | 解析/管道目标均接受;求值=裁剪(数据值无方法,lower 报清晰错误)——expr 的 Go-reflect 方法调用对应裁剪项(§四),宿主注册函数池为替代路径 |
| $env | ✅ | expr 前端:eval_test——求值为根 ctx(用户变量视图,不含内置);成员/索引/keys/len 可用;不可声明 |
| 成员/索引/动态键 | ✅ | parser_test, corpus |
| 相对过滤器 [.x==1] | ✅ | Jexl 形式(expr 无此语法) |

## 4. 内置函数(64 个)

| 类 | 状态 | 详情 |
|---|---|---|
| 数学 8 | ✅ 8/8 | builtin_test;round=Go 半远离零 |
| 字符串 16 | ✅ 16/16 | upper/lower 仅 ASCII(差异记录) |
| 集合 12 | ✅ 12/12 | get 越界 nil;sort 数字/字符串 |
| 转换 9 | ✅ 9/9 | type() 对整数返回 "int"(4.4.3);float 在**标准方言报 "float"**(expr 名称)、经典方言报 "number"(JS 名称)——降层按方言改写;toJSON NaN→null(expr 报错);大 int64 JSON 精度损失已记录 |
| 位运算 8 | ✅ 8/8 | Int64 语义 |
| 时间 4 | 🟢 布局与偏移对齐 | now(可带 location)/duration/date(**expr 的 7 种 layout** + 调用方 layout + RFC3339 数字偏移)/timezone=UTC + 固定偏移 IANA 子集(无夏令时的 +08:00/+09:00 时区);三者统一为 **int64 纳秒**(与 Go `UnixNano`/`Duration` 同单位,故 `date(…)+duration("24h")` 是精确 int64 加法)。`date()` 支持 expr 的全部参数形态(位置参数在前/在后、layout、zone 名),location 偏移为墙钟字段默认解析偏移、字符串内数字偏移覆盖它。**Go 对拍 27 例**(tools/time_oracle,含闰年/非法日期/偏移/小数秒/RFC822-850-1123)。仍裁剪:完整 IANA 时区库(含夏令时的时区需 tzdata)、`Local`(需宿主 FFI)、无 time.Time 对象/方法 |
| 谓词聚合 15 | ✅ 15/15 | 函数式调用形式已交付(2026-09-06,如 `count(list, # > 2)`):# /#index/#acc 指针、省略 # 的相对访问、子 Program+类型化槽位;`{expr}` 花括号谓词形式已随 parser 重写交付(4.4.2,双引擎一致) |

## 5. 工程能力

| 特性 | 状态 | 备注 |
|---|---|---|
| 节点上限(1e4,可配) | ✅ | budget_test |
| 嵌套上限(1000;expr 无此项,wasm 栈必需) | ✅ | budget_test |
| 求值深度 + 步数预算(跨 filter 共享) | ✅ | budget_test, stability_test, budget_parity_test | 深度预算双引擎同语义:Vm 每条指令携带源 AST 深度(program.depths),仅当 max_depth 低于程序最大深度时逐指令检查(默认预算零开销);相对过滤器谓词按「每元素新求值器」重新计深,与 Walk 一致;expr 前端 parse 应用 max_nodes(节点数,迭代统计)与递归/深度护栏(嵌套约 500-1000 层) |
| env 白名单 / Strict | 🟡 严格模式 | `eval_expr_checked`/`compile_expr_checked_limited`(4.4.4 checker 阶段1):已知类型的运算符规则按 expr Compile 文案报错(`invalid operation: + (mismatched types int and string)`、`non-bool expression (type int) used as condition`、`in` 的成员类型检查);`eval_expr` 保持 Eval 模式(动态语义,与 expr 的 Eval/Compile 双模式对齐);env 白名单=阶段 2。**注:expr 不要求数组字面量元素同质**——异质字面量推断为 `array`/`UnknownN` 而非报错,mbel 与此一致 |
| 常量折叠 | ✅ | builtin_test fold 套件 |
| 12-pass optimizer 其余 | ❌ **不照搬(已实测)** | 仅常量折叠已交付。expr 的其余 pass 在 mbel 的契约下会改变可观测行为,实测反例:`len(filter(x,p))`→`count(x,p)` 会把错误文案从 `filter: first argument must be an array` 变成 `count: …`;`filter(x,p)[0]`→`find(x,p)` 未命中时 `undefined` vs `null` 不一致;`x in 1..3`→`x >= 1 && x <= 3` 在 `x=nil` 时把 `false` 变成 `invalid operation: nil >= int`;范围不物化的快路径会让 `x in 0..2000000` 不再触发 `memory budget exceeded`(安全测试断言该报错)。每个 pass 都需单独的语义/文案等价性证明 + 双引擎 parity,属独立立项;不做"看起来优化了"的移植。**行为抽样 ✅**:`TestOptimize` 全部 43 行在无 pass 下结果与 expr(带 pass)完全一致(`expr_test/optimizer_sample_test.mbt`) |
| 字节码 VM | ✅ v2(指令化) | 26 opcode(0-25)平行 Int 数组 + 编译期预解析 + 栈预分配 + 原生过滤器/聚合循环帧 + 词法作用域(局部变量槽/切片/env 指令,4.4.2);`Engine::set_engine(Walk \| Vm)`,默认 Walk;207 corpus + 手写用例 Walk vs Vm **真绿**(值+错误消息严格相等,NaN-aware;f37f10d 恢复端到端分发后首次为真,此前"假绿"见 §7 勘误);实测:迭代型负载 Vm 领先(过滤器 native −69% / wasm −39%,聚合 native −30~41%),微负载 Vm 落后(常量求值 +38~118%)——同批数据见 §7 |
| 编译错误 行:列\|…^ | ❌ | 4.4.1 位置信息 |
| 差分验证 harness | ✅ | tools/(expr 侧待 go 差分) |
| 并发模型 | ✅ 文档化 | wasm 单线程原子 eval;实例隔离测试 7 项 |

## 6. 剩余功能实现方案(阶段 4.3 剩余 + 4.4/4.5)

### 6.1 字节码 VM(4.3)——v1 + v2 已交付
**双引擎架构(2026-09-05/06,0010ef3/fce4d69 + 4.4.2)**:`evaluator/vm.mbt`。
26 opcode(0-25:CONST/LOADCTX/LOADREL/FETCH/CALLBINFN/CALLUNFN/
MATCHES/ANDJUMP/ORJUMP/COALESCE/JUMP/JUMPIFFALSE/ARRAY/OBJECT/
CALLFUNC/FILTERBEGIN/FILTEREND/FILTERSTATIC/LAZYBIN/LOADSLOT/
CALLAGG + 4.4.2 增 SLICE/LOADLOCAL/ADDLOCAL/POPLOCAL/ENV)编码为
平行 Int 数组(opcode+operand),常量池去重
(CVal/CAst/CKeys/CFn/CUFn/CAgg;CRaise 承载"抵达即 raise"的缺省分支);
编译期运算符预解析为直接函数引用(运行时零查找)、栈预分配+sp 指针
(编译期 max_stack 模拟)、patch 式跳转;语义函数单源
(apply_binary_op/call_pool_function/fetch_from/slice_value/
aggregate_call 由两引擎共享,指令只做调度);相对过滤器/静态索引
指令化(FILTERBEGIN/END、FILTERSTATIC),谓词聚合编译为 CALLAGG
子 Program + 单子 VM 跨元素复用(LOADSLOT 类型化槽位 #/#index/#acc),
子程序编译期继承外层 let(编译期 local_names 镜像运行时 locals,
LOADLOCAL 静态槽位解析,ADDLOCAL/POPLOCAL 维护词法作用域,ENV 推
根 ctx 供 `$env`);手动求值运算符(LAZYBIN)按需回调 tree-walk(共享
预算);CLI `argv[3]=vm` 可选。
深度预算修复(2026-09-06):Vm 运行时此前不执行 max_depth——现
Program 携带逐指令源 AST 深度(depths/max_node_depth,编译期
node_depth 记账;相对过滤器谓词按 Walk 的「每元素新求值器」重定基),
run_program 仅在 max_depth < 程序最大深度时逐指令检查,报错文案与
Walk 完全一致(expression is too deep (more than N levels))。
expr 前端 parse 预算(同日修复):eval_expr 应用实例 max_nodes(解析后
迭代统计节点数)与递归帧护栏 + AST 深度上限(≤1000 层,保护
lower/fold/eval 递归,对齐 legacy 嵌套预算;报错 too large / too
deeply nested)。证据:engine_test/budget_parity_test.mbt(4)。
剩余:Disassemble 输出。

**端到端分发补遗(f37f10d,2026-09-06)**:`Expression::eval` 自 4.3
引入 VM 起(0010ef3)到 f37f10d 前一直没有分发到 Vm——所有经
`Engine::eval`/`Expression::eval` 的"Vm"场景实际都在跑 Walk:
vm_parity"全绿"是假绿,fa21fe9 性能报告与 README 性能表的 Vm 列
(全部 ≈Walk±4%)因此失效。f37f10d 恢复分发,并修复该分发暴露的
调度缺陷:LOADSLOT 缺执行分支(谓词聚合报 unknown opcode)、
`&&`/`||`/`??` 急切编译两侧(短路失效)、elvis `?:` 真值分支结果
丢失、`?:`/`a ?:` 缺省分支静默 Undef 而非报错、FILTERBEGIN/END 的
pc 语义(相对括号过滤器栈下溢)。修复后 207 条 corpus + 全节点
手写用例的 Walk vs Vm 对拍**首次真正执行**且全绿(值+错误消息
严格相等,NaN-aware);性能与稳定性实测见 §7。

### 6.2 语言层(4.4)——交付状态与收尾清单(2026-09-07 修订,逐项状态见条目 8)

1. **✅ 已交付 4.4.1 lexer(2026-09-06,expr 前端)**:数字家族(hex/oct/
   bin/_/指数/`.5`)、字符串家族(单双引号同转义集:简单转义+`\xNN`+
   `\uXXXX`+`\UXXXXXXXX`+`\u{1-6 位}`+八进制 `\NNN`;非法转义/越界码点/
   孤立代理=词法错误)、原始反引号(`` 双写)、字节串(`b"…"`/`B'…'`:
   简单转义+`\xNN`+八进制≤`\377`,`\u` 拒绝,非 ASCII 按 UTF-8 编码;
   求值待 4.4.3 Bytes)、注释 `//` `/* */`、关键字词法(and/or/not/in/
   matches/contains/startsWith/endsWith/let/if/else/nil…)、Token 携带
   line/col(错误 `行:列`)。证据:expr/lexer_wbtest(3)。
2. **✅ 已交付 4.4.2 parser 重写 + 语法求值(2026-09-06,expr 前端)**
   :Pratt/递归下降已落地为 expr/ 包(ENode+lower 桥接 legacy 双引擎),
   覆盖:完整中缀表(右结合 `**`/`^` 100、`??` 500+混用报错、`..` 25、
   链式比较合取)、一元 90/50 优先级(`-2**2`=-(2**2))、not 后缀否定
   表(5 个)、三元/elvis、if/else(必选 else,块=序列)、let+`;` 序列
   (prec-0 位置,词法作用域,**双引擎求值**:新节点
   Sequence/VariableDeclarator + VM OP_SLICE/LOADLOCAL/ADDLOCAL/
   POPLOCAL/ENV;谓词子程序继承外层 let)、`{}` 谓词块、`?.`/`?.[`、
   切片(数组/字符串,expr 边界语义)、`$env`(求值为根 ctx)、管道
   desugar。方法调用=语法支持、求值裁剪(§3 行)。证据:parser_test
   14 + eval_test 17(全部双引擎 parity)。
   原设计要点(比较链合取、?? 规则、谓词作用域、jexl-legacy 双轨)已
   随实现落定,本节保留历史记录。
3. **🟡 4.4.3 值模型类型化——核心已交付(2026-09-06,3862565)**
   :Value 增加 IntVal(Int64);expr 整数字面量→IntVal,超出 int64 为
   解析错误;共享运算符按 expr 运行时类型化(`+ - *` 整数保型+Go 回绕、
   int/float 提升、`/` 恒 float 无除零错、`%` 仅整数+integer divide by
   zero、一元负号保型、跨类相等 false/排序与混合 `+` 报 invalid
   operation、int 边界 range 出 IntVal 数组);判别器=操作数含 IntVal
   (legacy 词法只产 NumVal → legacy 测试零改动)。内置/聚合返回类型化
   已完成(2026-09-06):len/count/indexOf/lastIndexOf/findIndex/
   findLastIndex/int() 恒返 int;abs/min/max 输入驱动(int 入 int 出);
   sum 整数列表保型;toJSON 改用精确 JSON writer(int64 全精度输出,
   NaN/Inf→null)。4.4.3 完成(含收尾② Bytes)。
4. **🟡 4.4.4 checker——阶段 1 已交付(2026-09-06)**:expr/check.mbt
   Nature 推断(字面量及传播)+ 运算符类型规则,按 expr **Compile 模式**
   文案报错;接入严格入口 `Engine::eval_expr_checked`(内部委托双引擎,
   与 eval_expr 的 Eval 模式对齐 expr 的 Eval/Compile 双模式)。剩余
   阶段 2 已完成(2026-09-06):let 绑定进入作用域静态定型(遮蔽重定
   型)、同质容器元素 Nature(`[]int` vs `[]string` 相等报错)、核心内置
   静态参数检查(len/int/float/abs/字符串/聚合首参,expr 文案)、严格
   模式 env 白名单(`eval_expr_checked` 未知顶层名报 "unknown name
   x";Eval 模式保持宽松缺失→nil)。阶段 1+2 完成。**定位错误已交付
   (收尾④)**:ENode 全节点位置化(EBinary=运算符 token,其余=起点),
   checker 报错按 expr FileError 布局输出 "msg (L:C) + 源码行 + caret"
   ——运算符不匹配/条件/内置参数三类 caret 位置经 expr Go oracle 实证。
   **例外:unknown name(引擎级 env 白名单,走 legacy AST)暂无位置**,
   见收尾清单④注。
5. **🟡 4.4.5 语义切换——API 已定型并锁定(2026-09-06)**:三入口文档化——
   `Engine::eval`(Jexl legacy 方言,JS 动态语义,差分 corpus+legacy 套件锁定)、
   `Engine::eval_expr`(expr 前端 **Eval 模式**:类型化运行时,无静态检查)、
   `Engine::eval_expr_checked`(expr 前端 **Compile 模式**:4.4.4 阶段 1 checker
   先行);均可在 Walk/Vm 上执行且受预算约束;README「Dialects and evaluation
   modes」+ 本表 §3/§4/§5 行同步。**未完成项已收尾(2026-09-07):legacy
   物理拆分经架构评审作废,Options 对齐经逐项审计关闭——见收尾清单③**。
6. **✅ 已交付(4.4.2,2026-09-06)**:谓词聚合 15——filter/map/all/… 与
   groupBy/sortBy/reduce 已以共享驱动+注入 runner 交付(tree-walk 每元素
   求值器 / VM 子 Program+单子 VM 复用),见 §4 行与 §7 实测。
7. **4.5 依赖(P2/P3,评审修订)**:正则——原"自实现/FFI 注入"方案已作废:
   `matches` 现直接使用 MoonBit core 正则引擎(`Regex::Regex`,求值期编译
   +缓存),此前误用 `Regex::string` 字面量构造器(等价于子串匹配,已修正)。
   core 不是 RE2,故新增翻译层 `evaluator/regex_translate.mbt`:简写类
   `\d \D \w \W \s \S`、`.`(RE2 不含换行,`(?s)` 恢复 dot-all)、字符类首/末位
   `-`、裸 `(?i)`/`(?i:…)`/`(?s)` 均改写为 core 等价形式;并逐例对拍 Go
   `regexp`(tools/regex_corpus.txt + tools/gen_regex_mbt.py →
   engine_test/regex_re2_test.mbt,174 例 × 双引擎)。明确裁剪:
   `(?m)`、类内 `\D`/`\W`/`\S`、类内 `\P{…}`、`(?U)`、`(?i)`
   作用域内的 `(?-i)`——一律报 `invalid regex: … (…)` 并点名构造,不做静默
   降级。注意 `\s` 必须译成 `[\t\n\f\r ]` 而非 `[[:space:]]`:Go 的 `\s`
   不含 `\v` 而 core 的 `[[:space:]]` 含(对拍时发现)。时间——civil
   日历(已有 days_from_civil 基础)+ 固定偏移;完整 tzdata 预留外部文件
   加载接口,可永不内置。时间项仍延后至核心稳定。
8. **4.4 收尾清单(2026-09-07 起逐项收尾,完成即更新)**:① 文档对齐 ✅(本文);
   ② Bytes 字节串求值 ✅(BytesVal 全链路:相等/len/索引/切片/聚合/toJSON/
   type()/string(),Checker BytesN 类型化,expr 文案 []uint8);③ legacy 物理拆分
   + Options 对齐 ✅ 作废/关闭——物理拆分与 typed-signal 共享核架构冲突
   (方言隔离=结构判别器,AGENTS.md 要求保留;拆分=复制求值路径,危及 corpus
   锁);Options 经 expr 19 个公开项逐项审计:语义类(env 白名单/AllowUndefined
   Variables)已被 Eval/Checked 双入口覆盖,Operator/Function 已有 per-instance
   注册,AsBool/AsInt/AsKind 等类型化输出与 Optimize/Patch 旋钮属 Go Compile
   API,不适用于 mbel 值语义运行时——审计表见 gap-analysis §5.2;④ checker 定位错误 ✅(ENode 位置化 + expr FileError 布局;注:unknown
   name 走引擎级 legacy AST 白名单,暂无位置——如需可把白名单迁入 checker
   并传 ctx 键,列为后续项);⑤ 4.4 gate 验收(§6.3):expr 官方 TestExpr 167
   行 want 表全量转写 + parser/checker/optimizer 表抽样 ≥60%(均已达成:
want 153/167、parser 96/105、checker 107/112、optimizer 43/43)。各项状态以本节标记与提交记录为准,发布时 CHANGELOG 同步。

### 6.3 覆盖率目标
4.4 gate(收尾清单 ⑤,2026-09-07 状态):TestExpr 167 行全量处置 ✅
(153 转写 + 14 文档化跳过,双引擎;正则修正后 033/034、`in` 映射表成员修正后 026、方言拆分后 len 的 049/050 均已转写);checker TestCheck 107/112 ✅;
parser TestParse ✅:上游 105 条输入已全部转写为 AST 形状对照
(96 匹配 + 9 条带原因跳过,`expr_test/parse_want_test.mbt`;上游真解析器
产出期望值,非手写)。optimizer 表抽样 ✅:`TestOptimize` 全部 43 行
**行为等价**抽样(43/43,双引擎;`expr_test/optimizer_sample_test.mbt`)——
不移植 pass,但结果必须一致,这正是该项该验的性质。4.5 后 builtin_test 904 行对齐。

> 转写来源与许可:TestExpr / TestCheck / TestParse 表、
> optimizer 的 TestOptimize 抽样表以及 `tools/time_oracle/main.go` 的
> date() 七种 layout 扫描取自 expr-lang/expr 的 commit `4b31df3`
> (即 tag v1.17.8 + 8;v1.17.8 tag 本身的 TestExpr 为 163 行,167 是
> `4b31df3` 的数字),上游为 MIT (Copyright (c) 2018 Anton Medvedev)。
> 上游版权与完整 MIT 文本见仓库根部
> [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md);上述文件
> (`expr_test/want_table_test.mbt`、`expr_test/checker_ok_test.mbt`、
> `expr_test/parse_want_data_test.mbt`、`expr_test/parse_want_test.mbt`、
> `tools/parse_corpus.txt`、`expr_test/optimizer_sample_data_test.mbt`、
> `tools/time_oracle/main.go`)的文件级声明为
> `Apache-2.0 AND MIT`,周边 MoonBit/Go 测试骨架仍为 Apache-2.0。

## 7. 双引擎实测:性能与稳定性对比(2026-09-06,f37f10d 后)

同批采集,`moon bench -p engine_test`(wasm-gc)/`--target js`/
`--target native`,每项 10×N runs,mean(σ 0.5-5%,见日志)。
**本表为 Vm 首次真正端到端执行的数据**(勘误见 §6.1):此前
fa21fe9/README 报告的两引擎"±4% 持平"是分发缺失的产物(两列实为
Walk),已失效。Δ 为 Vm 相对 Walk(Vm 慢为 +)。

| 场景(除注明均为预编译后求值) | 口径 | Walk | Vm | Δ |
|---|---|---|---|---|
| 端到端编译+求值(parse+fold[+codegen]) | native | 13.8 µs | 14.4 µs | +4.7% |
| | js (V8) | 5.45 µs | 7.05 µs | +29% |
| | wasm-gc | 6.33 µs | 6.37 µs | ≈0 |
| 短谓词过滤器 `items[.qty>2].price`(100 项) | native | 5.50 µs | 3.10 µs | **−44%** |
| | js | 4.68 µs | 4.64 µs | ≈0 |
| | wasm-gc | 4.48 µs | 3.72 µs | −17% |
| 长谓词过滤器(~12 指令/元素,100 项) | native | 24.6 µs | 7.60 µs | **−69%** |
| | js | 17.7 µs | 13.5 µs | −23% |
| | wasm-gc | 16.3 µs | 10.0 µs | −39% |
| 聚合 map(100 项) | native | 4.31 µs | 3.03 µs | **−30%** |
| | js | 4.42 µs | 4.50 µs | +2% |
| | wasm-gc | 3.57 µs | 3.33 µs | −7% |
| 聚合 filter+sum(100 项) | native | 7.02 µs | 4.17 µs | **−41%** |
| | js | 6.20 µs | 6.36 µs | +3% |
| | wasm-gc | 6.09 µs | 4.76 µs | −22% |
| 50 项链式(不可折叠) | native | 1.35 µs | 615 ns | **−55%** |
| | js | 1.33 µs | 1.02 µs | −23% |
| | wasm-gc | 1.60 µs | 846 ns | −47% |
| 三元+逻辑+`??` 链 | native | 112 ns | 85.8 ns | −23% |
| | js | 115 ns | 111 ns | −4% |
| | wasm-gc | 107 ns | 76.1 ns | −29% |
| 常量求值(折叠为单指令) | native | 22.9 ns | 50.0 ns | **+118%** |
| | js | 17.8 ns | 24.5 ns | +38% |
| | wasm-gc | 13.2 ns | 23.2 ns | +76% |
| 字符串内置链 | native | 520 ns | 540 ns | +3.7% |
| | js | 410 ns | 441 ns | +7.5% |
| | wasm-gc | 527 ns | 472 ns | −11% |
| toJSON/fromJSON 往返 | native | 839 ns | 932 ns | +11% |
| | js | 791 ns | 827 ns | +4.6% |
| | wasm-gc | 639 ns | 619 ns | −3% |

### 7.1 性能结论

1. **迭代型负载 Vm 显著领先,方向三口径一致**:过滤器(native −44%/
   −69%,wasm −17%/−39%,js ≈0/−23%)、聚合 map/filter+sum(native
   −30%/−41%)、50 项链(−55%/−47%/−23%)。来源是 v2 的原生过滤器/
   聚合循环帧与 CALLAGG 子 Program 复用——消除每元素 Evaluator
   分配,谓词越长、每元素指令越多,优势越大。此前"VM 与 Walk 持平"
   的结论是分发缺失造成的假象。
2. **微负载 Vm 落后(固定装配开销)**:常量求值 +38%(js)~+118%
   (native)、JSON 往返 +3~11%、字符串 +4~8%——每次 eval 的
   run_program 装配(VmState+栈预分配)按次计费;负载越"胖",摊销
   越充分。选型应按负载画像,而非假定 VM 恒快。
3. **宿主画像:收益 native ≥ wasm-gc > js(V8 JIT)**:JIT 把递归
   walk 优化掉大半,同时把 Vm 指令循环优势收窄(长谓词仅 −23%);
   wasm 解释器与 native 同序(−17~−47%)。与旧报告"wasm 上两引擎
   持平"的结论不同——那同样是假数据。
4. **编译端到端**:bytecode codegen 增量 js +29%(5.45→7.05µs)、
   native +4.7%、wasm ≈0;预编译后(热路径)不存在该成本。

### 7.2 稳定性对比(同一 7 场景套件,Walk 与 Vm 各自完整执行)

套件:engine_test/stability_test.mbt——`stability_suite(vm)` 把
同一组断言(引擎无关,任何引擎特有失稳表现为不对称失败)分别跑在
两引擎上,外加引擎间一致性测试(4 个代表性表达式,要求值与错误
消息逐字一致)。

| 场景 | 内容 | Walk | Vm |
|---|---|---|---|
| 1 实例隔离 | 实例 A 的 transform/运算符修改不泄漏到 B | ✅ | ✅ |
| 2 确定性 | 编译后表达式连续 500 次求值结果一致 | ✅ | ✅ |
| 3 预算不可绕过 | 100k 元素数组 filter 被共享步数预算截断 | ✅(报错一致) | ✅(报错一致) |
| 4 失败后恢复 | parse/transform/预算错误后实例仍可用 | ✅ | ✅ |
| 5 交错执行 | 200 次双实例交错 eval,无串扰 | ✅ | ✅ |
| 6 嵌套预算 | 1500 层括号优雅拒绝;199 项宽表达式正确 | ✅ | ✅ |
| 7 真实上下文 | 1000 条 JSON 记录安全求值 | ✅ | ✅ |
| 一致性 | `items[.qty>2].name ?? 'none'` 等 4 式:值/错误消息相同 | ✅(基准) | ✅ |

结论:两引擎在稳定性套件下无不对称失败;确定性、预算强制、失败
恢复、实例隔离能力均等;错误消息逐字一致由 vm_parity(207 corpus,
Err 分支比对)与稳定性场景 3/4 双重锁定。三目标(native/wasm-gc/js)
全量 184/184 含本套件。注:此前的"Vm 稳定性"运行同样受分发缺失
影响(f37f10d 前 Vm 列未真正执行),本表为修复后首次真实双引擎
结果。

复现:

    moon bench --target native -p engine_test   # native(C toolchain)
    moon bench --target js -p engine_test       # js(V8 JIT via node)
    moon bench -p engine_test                   # wasm-gc(moonrun)
    moon test --target native                   # 全量 184 回归(默认 wasm-gc)

### 7.3 标准方言编译一次复用:compile_expr / compile_expr_checked(2026-12-31,0.6.1 后)

背景:下游 `mbel-record` 每条 record 带 60 根 K 线数组
(`payload.closes/highs/lows/vols`),表达式含 `let` 与切片,例如
`let n = 60; sum(payload.closes[:n], #) / n`。此前只能用
`Engine::eval_expr` 每条 record parse+lower+fold+eval,或退回 classic
`Engine::compile`(Jexl 旧方言):后者预编译后热路径便宜,但不接受
`let`/切片(`Engine::compile(inst, "let n = 2; nums[:n]")` 报
`Invalid expression token: =`),而 `check_expr_checked` 却接受同一源码——
检查/运行方言错配。本小节实测新增的 `Engine::compile_expr(source)`
(Eval 模式)与 `Engine::compile_expr_checked(source, ctx)`(Compile 模式,
静态类型+名字检查一次)返回的可复用 `Expression`:编译一次,后续
`Expression::eval(ctx)` 复用已解析/折叠 AST;Vm 下首次 eval 编译字节码后
缓存(`Expression::program`)。`eval_expr`/`eval_expr_checked` 现委托同一
路径,所以 A 组与 C/D 组是同一 front end。

**表达式与 ctx**(bench 位于 `engine_test/bench_test.mbt` 末尾新增段):

| 标签 | 表达式 | 说明 |
|---|---|---|
| S1 | `let n = 60; sum(payload.closes[:n], #) / n` | let+切片均值(A1/C1/D1 及 Vm 对应项) |
| S2 | `let n = 20; let c = payload.closes[:n]; let h = payload.highs[:n]; let l = payload.lows[:n]; (sum(c, #) + sum(h, #) + sum(l, #)) / (3 * n)` | 20 根 rolling 典型价均值,多级投影 |
| B1 | `payload.close / payload.high` | classic 预编译标量对照 |
| B2 | `(sum(payload.closes, #) + sum(payload.highs, #) + sum(payload.lows, #)) / 180` | classic 无 let/切片,只能全量 60 槽 |
| C3 | `payload.close / payload.high` | B1 的标准方言等价式(compile_expr) |

ctx 为真实 record 形状:`{code, payload:{open,close,high,low,
closes[60],highs[60],lows[60],vols[60]}}`,数组元素均为 `NumVal`;预构建一次
复用,只计表达式成本。`test "bench record expressions evaluate to
expected values (walk+vm)"` 断言 S1/S2/B1/B2 经 `eval_expr`、
`compile_expr`、`compile_expr_checked`、classic `compile` 在 Walk 与 Vm
下均得到预期数值(105.3125、104.74583333333334、0.9852216748768473、
105.39583333333333)。

bench 标签/索引(`moon bench -p engine_test -f bench_test.mbt -i 21-45`;
索引 25 是上述普通验证 test,bench 时跳过):

| 组 | bench 名(前缀均为 `bench record `) | 索引 |
|---|---|---|
| A(Walk) | `A1 eval_expr let+slice (parse+eval per record)`、`A2 eval_expr rolling let+slice (parse+eval per record)` | 21–22 |
| B(Walk) | `B1 classic compile scalar ratio (precompiled)`、`B2 classic compile rolling full-60 (precompiled)` | 23–24 |
| C(Walk) | `C1 compile_expr let+slice (precompiled)`、`C2 compile_expr rolling (precompiled)`、`C3 compile_expr scalar ratio (precompiled)` | 26–27、30 |
| D(Walk) | `D1 compile_expr_checked let+slice (precompiled)`、`D2 compile_expr_checked rolling (precompiled)` | 28–29 |
| E(Walk) | `E1 compile_expr only (compile cost per call)`、`E2 compile_expr_checked only (compile cost per call)`、`E3 compile_expr rolling only (compile cost per call)`、`E4 compile_expr_checked rolling only (compile cost per call)` | 31–34 |
| A–E(Vm) | 同名加 `-vm` 后缀:`A1-vm`/`C1-vm`/`D1-vm`/`E1-vm`/`E2-vm`、`A2-vm`/`C2-vm`/`D2-vm`/`E3-vm`/`E4-vm` | 35–44 |

A 组为逐记录 `eval_expr`;B 组为 classic `compile` 预编译后反复
`Expression::eval`;C/D 组与 A 同表达式,分别经 `compile_expr` 与
`compile_expr_checked` 预编译;E1–E4 只编译不求值(Walk),
`E*-vm` 为 compile+首次 eval(含 Vm 字节码编译)的一次性成本。Walk 为
`bench_inst(false)`(默认引擎),Vm 为 `bench_inst(true)`。每项 `10×N` runs,
mean ± σ;三口径同机顺序采集(native → wasm-gc → js),采集时同机有其他
teammate 的 `moon test`,σ 与 range 见各表;最终三次运行期间 engine 源文件
hash 未变。

**基线(79533c5 engine/ 未含 T1,叠加本段 bench)与改动后 A/B 对照**
(Walk;A/B 同时确认 `eval_expr` 与 classic 路径未回归):

| bench | 口径 | 基线 | 改动后 | Δ |
|---|---|---|---|---|
| A1 eval_expr let+slice | native | 3.87 µs ± 14 ns | 3.85 µs ± 54 ns | −0.5% |
| | wasm-gc | 2.81 µs ± 16 ns | 2.83 µs ± 80 ns | +0.7% |
| | js | 3.90 µs ± 39 ns | 3.91 µs ± 44 ns | +0.3% |
| A2 eval_expr rolling | native | 9.86 µs ± 59 ns | 9.84 µs ± 64 ns | −0.2% |
| | wasm-gc | 7.71 µs ± 218 ns | 7.54 µs ± 84 ns | −2.2% |
| | js | 10.68 µs ± 354 ns | 10.16 µs ± 251 ns | −4.9% |
| B1 classic 标量 | native | 96.41 ns ± 4.16 ns | 92.53 ns ± 0.56 ns | −4.0% |
| | wasm-gc | 82.54 ns ± 0.23 ns | 82.80 ns ± 0.44 ns | +0.3% |
| | js | 96.38 ns ± 12.23 ns | 88.10 ns ± 0.26 ns | −8.6% |
| B2 classic 全量 60 槽 rolling | native | 3.46 µs ± 26 ns | 3.34 µs ± 50 ns | −3.5% |
| | wasm-gc | 2.34 µs ± 14 ns | 2.31 µs ± 14 ns | −1.3% |
| | js | 2.63 µs ± 74 ns | 2.53 µs ± 6 ns | −3.8% |

差值落在 −8.6%~+0.7%,多为 σ 内或基线采集时的并发负载(B1-js 基线 σ
12.23 ns≈13%,A2-js 基线 σ 354 ns≈3.3%);classic 路径未被本改动触及,
判定无系统性回归。

**Walk(默认引擎)主对比**(mean ± σ;索引 21–34):

| 场景 | native | wasm-gc | js |
|---|---|---|---|
| A1 eval_expr let+slice(每记录 parse+eval) | 3.85 µs ± 54 ns | 2.83 µs ± 80 ns | 3.91 µs ± 44 ns |
| C1 compile_expr let+slice(预编译 eval) | 1.34 µs ± 18 ns | 961.21 ns ± 6.19 ns | 1.70 µs ± 26 ns |
| D1 compile_expr_checked let+slice(预编译 eval) | 1.31 µs ± 6 ns | 968.14 ns ± 20.47 ns | 1.66 µs ± 5 ns |
| A2 eval_expr rolling(每记录 parse+eval) | 9.84 µs ± 64 ns | 7.54 µs ± 84 ns | 10.16 µs ± 251 ns |
| C2 compile_expr rolling(预编译 eval) | 1.71 µs ± 8 ns | 1.34 µs ± 15 ns | 2.40 µs ± 55 ns |
| D2 compile_expr_checked rolling(预编译 eval) | 1.74 µs ± 25 ns | 1.33 µs ± 3 ns | 2.27 µs ± 8 ns |
| B1 classic compile 标量(`payload.close / payload.high`) | 92.53 ns ± 0.56 ns | 82.80 ns ± 0.44 ns | 88.10 ns ± 0.26 ns |
| C3 compile_expr 标量(同 B1 表达式) | 95.92 ns ± 1.12 ns | 83.24 ns ± 0.51 ns | 87.39 ns ± 0.70 ns |
| B2 classic compile 全量 60 槽 rolling | 3.34 µs ± 50 ns | 2.31 µs ± 14 ns | 2.53 µs ± 6 ns |

编译一次性成本(Walk,只编译不求值;E 组):

| 场景 | native | wasm-gc | js |
|---|---|---|---|
| E1 compile_expr S1 | 2.42 µs ± 12 ns | 1.79 µs ± 30 ns | 2.01 µs ± 15 ns |
| E2 compile_expr_checked S1 | 3.09 µs ± 10 ns | 2.45 µs ± 58 ns | 4.83 µs ± 124 ns |
| E3 compile_expr S2 | 7.91 µs ± 201 ns | 5.99 µs ± 62 ns | 7.05 µs ± 61 ns |
| E4 compile_expr_checked S2 | 9.30 µs ± 19 ns | 7.71 µs ± 119 ns | 11.06 µs ± 383 ns |

**Vm(下游 mbel-record 实际引擎)对比**(mean ± σ;索引 35–44):

| 场景 | native | wasm-gc | js |
|---|---|---|---|
| A1-vm eval_expr let+slice(每记录 parse+eval) | 3.82 µs ± 14 ns | 4.45 µs ± 31 ns | 4.52 µs ± 33 ns |
| C1-vm compile_expr let+slice(预编译 eval) | 877.37 ns ± 5.33 ns | 2.28 µs ± 5 ns | 1.75 µs ± 43 ns |
| D1-vm compile_expr_checked let+slice(预编译 eval) | 854.92 ns ± 4.39 ns | 2.29 µs ± 20 ns | 1.76 µs ± 7 ns |
| E1-vm compile_expr+首次 eval(一次性) | 3.81 µs ± 15 ns | 4.55 µs ± 111 ns | 4.52 µs ± 60 ns |
| E2-vm compile_expr_checked+首次 eval(一次性) | 4.51 µs ± 14 ns | 5.11 µs ± 32 ns | 7.21 µs ± 89 ns |
| A2-vm eval_expr rolling(每记录 parse+eval) | 10.81 µs ± 85 ns | 10.00 µs ± 221 ns | 12.69 µs ± 592 ns |
| C2-vm compile_expr rolling(预编译 eval) | 1.45 µs ± 28 ns | 2.72 µs ± 11 ns | 2.60 µs ± 65 ns |
| D2-vm compile_expr_checked rolling(预编译 eval) | 1.43 µs ± 5 ns | 2.73 µs ± 27 ns | 2.61 µs ± 23 ns |
| E3-vm compile_expr+首次 eval rolling(一次性) | 10.73 µs ± 53 ns | 9.83 µs ± 123 ns | 12.31 µs ± 139 ns |
| E4-vm compile_expr_checked+首次 eval rolling(一次性) | 11.93 µs ± 37 ns | 11.71 µs ± 294 ns | 15.94 µs ± 429 ns |

**加速与摊销**:

- 每条 record 的节省(同表达式):S1 Walk 1.86–2.51 µs、S2 Walk
  6.20–8.13 µs;Vm S1 2.16–2.97 µs、S2 7.27–10.09 µs。
- 一次性编译成本:Walk E1/E2(S1)1.79–4.83 µs、E3/E4(S2)5.99–11.06 µs;
  其中 checked 比 unchecked 多出的静态检查为 S1 0.66–2.82 µs、
  S2 1.39–4.01 µs。Vm 一次性成本 E1-vm/E2-vm 为 S1 3.81–7.21 µs、
  E3-vm/E4-vm 为 S2 9.83–15.94 µs(含首次 eval 的字节码编译)。
- break-even(一次性成本 ÷ 每条节省;Vm 用 `E*-vm − 热 eval` 去掉首次
  eval 自身,得到纯一次性开销):

| 对 | native | wasm-gc | js |
|---|---|---|---|
| Walk A1→C1(E1) | 0.96 条 | 0.96 条 | 0.91 条 |
| Walk A1→D1(E2) | 1.22 条 | 1.32 条 | 2.15 条 |
| Walk A2→C2(E3) | 0.97 条 | 0.97 条 | 0.91 条 |
| Walk A2→D2(E4) | 1.15 条 | 1.24 条 | 1.40 条 |
| Vm A1-vm→C1-vm(E1-vm) | 1.00 条 | 1.05 条 | 1.00 条 |
| Vm A1-vm→D1-vm(E2-vm) | 1.23 条 | 1.31 条 | 1.97 条 |
| Vm A2-vm→C2-vm(E3-vm) | 0.99 条 | 0.98 条 | 0.96 条 |
| Vm A2-vm→D2-vm(E4-vm) | 1.12 条 | 1.24 条 | 1.32 条 |

- 即未检查路径在第 1 条 record 就回本(≈1 次),checked 路径
  1–2.2 条;对 60 条 record 的批次,Walk S1 总成本降为逐记录
  `eval_expr` 的 35–45%(2.25–2.86× 加速),Walk S2 为 19–25%
  (4.04–5.34×);Vm S1 为 24–53%(1.90–4.17×),Vm S2 为 15–29%
  (3.47–6.74×)。批量越大越接近热路径比值(S1 Walk 2.30–2.94×、
  Vm 1.94–4.47×;S2 Walk 4.23–5.75×、Vm 3.66–7.56×)。

**结论**:

1. **let/切片可用性**:classic `Engine::compile` 拒绝 `let n = 2; nums[:n]`
   (`Invalid expression token: =`),而 `check_expr_checked` 接受——新增
   `compile_expr`/`compile_expr_checked` 让检查与运行统一走标准方言:两条
   record 公式(S1/S2)均可编译一次重复 eval,Walk/Vm 结果与 `eval_expr`
   一致;classic 只能表达 B1/B2 这类无 let/切片写法(且 B2 无法截取窗口,
   只能对全量 60 槽求和,3.34/2.31/2.53 µs,与 C2 的 20 槽窗口不是同一
   工作量,不作同表达式对比)。
2. **编译开销按 record 摊销可忽略**:未检查 `compile_expr` 一次性
   1.79–2.42 µs(S1)/5.99–7.91 µs(S2),每条 record 省 1.86–8.13 µs
   (Walk)或 2.16–10.09 µs(Vm),break-even ≈1 条;checked 多付
   0.66–4.01 µs 静态检查,break-even 1.0–2.2 条。对 60 条 record 的批次
   总成本降 55–85%,不是"省一点";热路径比值在 Vm 上 native 最高
   (A1-vm→D1-vm 4.47×),wasm-gc/js 上 Vm 固定装配开销削弱收益
   (1.94–2.57×),但方向三口径一致。
3. **checked 静态检查只在编译期**:C1/C2 与 D1/D2 热 eval 时间在 σ 内相同
   (例如 wasm-gc C1 961.21 ns vs D1 968.14 ns;Vm C1-vm 2.28 µs vs
   D1-vm 2.29 µs);类型/未知名字/用户函数 arity 检查由
   `compile_expr_checked(source, ctx)` 一次付清,后续每条 record 不再检查。
4. **与 classic 预编译热路径持平**:同一标量表达式 B1 vs C3:native
   92.53 vs 95.92 ns(+3.7%)、wasm-gc 82.80 vs 83.24 ns(+0.5%)、
   js 88.10 vs 87.39 ns(−0.8%),即在获得 let/切片/谓词聚合的同时没有
   损失 classic 的预编译热路径。
5. **引擎口径**:默认 Walk 与下游 Vm 的加速方向一致;Vm 对这条含聚合的
   短表达式在 wasm-gc/js 上热 eval 反而比 Walk 慢(如 S1 wasm-gc Vm
   2.28 µs vs Walk 0.961 µs),但相对逐记录 `eval_expr` 仍大幅更快,
   break-even 仍约 1 条;native 上 Vm 热 eval 更快(877 ns vs 1.34 µs),
   与 §7.1"迭代负载 Vm 领先、宿主收益 native ≥ wasm-gc > js"一致。
   A1-vm 3.82–4.52 µs 与 A1 3.85–3.91 µs 基本同量级(Vm 逐记录还要付
   字节码编译)。
6. **噪声说明**:基线采集时同机有并行编译/测试任务;改动后终跑期间
   engine/*.mbt hash 不变。A/B 的 before/after 差在 −8.6%~+0.7%,
   判为噪声/基线负载(见上表 σ),无系统性回归;E4-js σ 383 ns(3.5%)、
   A2-js σ 251 ns(2.5%)波动较大,数值保留原样。

复现(记录 bench;旧 §7/§7.2 的 bench 索引 0–20 未改动):

    moon bench --target native -p engine_test -f bench_test.mbt -i 21-45
    moon bench -p engine_test -f bench_test.mbt -i 21-45                  # wasm-gc
    moon bench --target js -p engine_test -f bench_test.mbt -i 21-45
    moon test engine_test/bench_test.mbt --filter '*record expressions*' # bench 输入值校验
