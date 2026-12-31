# 环境与配置


在 expr 中,"环境"是带类型的(Go struct 或 map),配置是编译期选项集合。mbel 只有**一种数据环境**——普通的 `@ast.Value`,通常是对象;配置放在引擎实例上。文末对照表给出 expr 各选项在 mbel 的状态。

## 环境即数据

每次求值接收一个上下文值。没有 struct 环境,没有反射:成员访问、索引、遍历只作用于数据对象与数组(Go 反射是已文档化的裁剪——env 值不能携带方法,因此数据值上的方法调用不受支持)。

用 MoonBit 值构造上下文:

```moonbit
let ctx = @ast.ObjectVal([
  ("name", @ast.StrVal("Archer")),
  ("age", @ast.NumVal(36.0)),
  ("tags", @ast.ArrayVal([@ast.StrVal("agent"), @ast.StrVal("spy")])),
  ("nil_v", @ast.NullVal),
])
```

或从 JSON 文本解析(CLI 上下文,或 `@builtin.json_to_value`):

```moonbit
let j = @json.parse("{\"user\": {\"age\": 36}}") catch { _ => abort("bad json") }
let ctx = @builtin.json_to_value(j) // ObjectVal[("user", ObjectVal[("age", IntVal 36)])]
```

JSON 映射:`null` → `NullVal`,**取整数值且在 ±(2^53 − 1) 内的数字 → `IntVal`**(精确;`5` 与 `5.0` 在 JSON 层不可区分,都映射为 `IntVal`),其余数字 → 浮点 `NumVal`,字符串/布尔/数组/对象 1:1 映射。达到或超过 2^53 的整数保持 `NumVal` 并损失精度——double 在那里会撞名(2^53 + 1 与 2^53 解析成同一个 double),边界因此拒绝背负它保证不了的精确性。int64 以内的精确大整数仍来自整数字面量与整数运算(见[语言定义](language-definition.md)→ 类型)。

表达式内:

```text
name          # 上下文键查找            -> "Archer"
user.age      # 成员访问                 -> 36
tags[0]       # 数组下标                 -> "agent"
user["age"]   # 字符串下标               -> 36
'agent' in tags                               -> true
$env          # 整个上下文作为一个值
len($env)     # 上下文键的数量
```

`$env` 求值为根上下文(仅用户变量——内置不在其中)。`let` 绑定在其作用域内遮蔽上下文键。

## 缺失键:Eval 模式 vs Compile 模式

- `Engine::eval_expr`(Eval 模式,对应 expr 的 `expr.Eval`):缺失键求值为 nil/undefined——动态、不报错:`missing ?? "fallback"` → `"fallback"`。
- `Engine::eval_expr_checked`(Compile 模式,对应 expr 的 `expr.Compile`):checker 校验每个顶层标识符必须能解析到上下文键、注册的函数/transform/聚合或 `let` 绑定;否则报 `unknown name <name>`(expr 文案)。对可能缺席的名字,在上下文中显式放入键(可为 nil)。
- `Engine::compile_expr` / `Engine::compile_expr_checked`(编译一次,Eval / Compile 模式):缺失键规则与 `eval_expr` / `eval_expr_checked` 相同,但静态检查只在编译期跑一次。`compile_expr_checked` 用编译期 `ctx` 做名字检查(句柄保留该 ctx 供 `Expression::compile` 重检);之后 `Expression::eval` 使用运行时上下文,不会重做名字检查。详见[快速上手](getting-started.md)的"编译一次,多次求值"。
- `Engine::check_expr_checked`(Compile 模式,只检查):执行与 `eval_expr_checked` 相同的解析、静态类型检查和名字检查,但不求值、也不做常量折叠。仅在运行时值上才失败的表达式——对未知形状做 JSONPath 查询、非法 base64、自定义回调——可以通过此入口。发布期尚无真实记录时用它做静态校验。需要可复用的 checked 表达式请用 `compile_expr_checked`,不要用 `check_expr_checked` 加经典 `Engine::compile`。
- `Engine::eval`(legacy Jexl 方言):JS 语义——缺失键为 undefined,比较与下钻按 JavaScript 行为。

## 实例状态与隔离

每个 `Engine` 拥有自己的 grammar:运算符/函数/transform 注册表与缓存。修改只影响该实例:

```moonbit
let a = @engine.new()
let b = @engine.new()
@engine.Engine::add_transform(a, "shout", fn(args) { ... })
@engine.Engine::remove_op(a, "+")

@engine.Engine::eval(a, "\"hey\"|shout", ctx) // 可用
@engine.Engine::eval(b, "1+2", ctx)           // 可用(b 不受影响)
```

单实例内求值是原子的——求值过程中不存在挂起点——因此并发模型是:**并行发生在实例之间**(如每 worker 一个实例),绝不共享一个实例。注册的回调同步执行;回调内不得在求值中阻塞于异步 I/O。

## 预算(资源限制)

每个实例带三个预算,用 `Engine::set_limits(max_nodes, max_depth, max_steps)` 设置;`0` 关闭该项。默认:节点 10000、深度 10000、步数 1000000。

| 预算 | 执行点 | 失败消息 |
|---|---|---|
| `max_nodes` | 解析期:表达式节点/token 上限(经典方言与标准方言;标准方言按 AST 节点计,另有递归/嵌套护栏) | `expression is too large (more than N nodes)` / `expression is too deeply nested` |
| `max_depth` | 求值期,**两引擎一致**(tree-walk 递归;字节码携带逐指令源 AST 深度) | `expression is too deep (more than N levels)` |
| `max_steps` | 求值期分配点(数组、对象、range、切片、过滤器) | `memory budget exceeded` |

Range 另有 1e6 元素硬上限。解析预算保护 MoonBit 固定 wasm 栈:过深嵌套(括号/一元链)、超大程序、超出 int64 的整数字面量都在解析期被拒绝。

### 观察门禁执行

上面那些失败消息是固定契约,不带计数。用它看门禁是否触发:

```moonbit
@engine.Engine::budget_stats(inst)        // [("depth", 2), ("nodes", 1)]
@engine.Engine::reset_budget_stats(inst)  // 采集进监控指标后清零
```

每项是 `(原因, 次数)`,按首次触发顺序;`原因` 取 `nodes`、`nesting`、`depth`、`steps`、`memory`、`value_nesting`、`flatten_depth`。普通错误(语法、类型、未知名字)不计入。返回的是快照副本。

门禁有两条边界需要明确写出来:

- **宿主注册的回调不在预算内。** 用 `add_function`/`add_transform`/`add_binary_op` 注册的函数、转换、运算符在"不透明回调边界"后执行宿主代码,引擎无法核算其分配与 CPU;而**表达式定义的函数**(`add_expression_functions`)由引擎求值,因此受预算约束。另外 `0` 会完全关闭某一项——把 `set_limits` 暴露给不可信输入时要当心。
- **`max_steps` 是分配预算,不是 CPU 预算。** 它在分配点(数组、对象、range、切片、过滤器)计费;纯计算型的长表达式不被它计量。

### 回收引擎状态

实例在两次求值之间保留的唯一状态是编译好的 `matches` 模式缓存(用 `Engine::clear_caches()` 清空)。该缓存有容量上限;但如果嵌入方喂入无界的动态 pattern,应自行定期清理。

## 配置选项:expr vs mbel

expr 选项 | mbel 状态
---|---
`expr.Env(env)` 类型化 struct/map 环境 | 无 struct 环境。上下文永远是数据(`@ast.Value`);见[环境即数据](#环境即数据)
`expr.AllowUndefinedVariables` | 即 Eval 模式的默认行为;严格入口(`eval_expr_checked`)按上下文校验名字——需要放行就加 nil 键
`expr.AsBool/AsInt/AsFloat64/AsAny/AsKind` 返回类型断言 | 无编译期返回类型断言。结果即引擎类型化值(`@ast.Value`);用 `type()` 或 kind 匹配
`expr.WithContext("ctx")` | 不可用(无用户函数上下文注入)
`expr.ConstExpr("fib")` 编译期求值 | 部分:引擎自动对纯字面量子树做常量折叠(`evaluator.constant_fold`);无逐函数 opt-in 标记
`expr.Patch(...)` AST 改写 | 不可用——见 [Patch](patch.md)
`expr.Timezone(...)` / 时区对象 | 最小集:`now()`、`duration()`、`date()`(ISO)、`timezone()` = UTC + 固定偏移 IANA 子集(无夏令时的 +08:00/+09:00 时区);无 time.Time 对象,完整 tzdata(含夏令时)为已文档化裁剪
`expr.Optimize`(12 pass) | 仅常量折叠;其余 optimizer pass 在路线图上
`expr.MaxNodes` | `set_limits(max_nodes, ...)`(默认 10000)
内存预算(1e6 单位) | `set_limits(..., max_steps)` 在分配点计费

上述每一项偏离的理由记录在 docs/expr-gap-analysis.md。
