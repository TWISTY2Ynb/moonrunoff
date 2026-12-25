# JSON 请求协议 v1

所有索引从 0 开始。输入根必须是对象，未知字段、重复键、无关模型字段均报错。字段类型不会按字符串自动转换。`recent`、`iterations`、`excluded` 两列及 `overrides` 第一列必须按 JSON 原始十进制数值精确为整数，再校验窗口、迭代次数或坐标边界。`1.0`、`10e-1`、`0.00100E+3` 均表示 1；`-0` 等于 0。`1.00000000000000001` 和 `1e-400` 不能依靠浮点舍入通过。该规则不把金额或覆盖因子限制为整数。

|字段|默认|合同|
|---|---|---|
|triangle|必填|二维数值上三角|
|incremental|false|true 时输入增量|
|action|reserve|reserve / diagnostics / backtest / stress|
|average|volume|volume / simple / regression|
|factors|自动拟合|n−1 个显式因子；不能和 average/recent/excluded/overrides 同用|
|tail|1|有限且≥1|
|recent|0|最近配对窗口，0 至三角阶数，0 使用全部|
|excluded|[]|[[origin,age],...]，重复项拒绝|
|overrides|[]|[[age,factor],...]，重复发展期拒绝|
|estimator|chain-ladder|chain-ladder / bornhuetter-ferguson / benktander / cape-cod|
|prior|BF/BK必填|n 个非负预期最终赔款|
|exposure|Cape Cod必填|n 个严格正暴露量|
|iterations|2|只用于 Benktander，1–1000|
|audit|false|0.1.6：reserve / diagnostics / stress 可请求选择审计；backtest 不接受此字段|
|shock|0.01|只用于 stress，非负单因子相对上调|

backtest 只接受 triangle/incremental/action/average，始终在每个历史截面重新拟合。diagnostics/stress 可指定发展模式和选择控制，不接受 estimator/prior/exposure/iterations。

reserve 返回 schema=moonrunoff/v1、estimator、origins、payments、total_latest/total_ultimate/total_reserve。diagnostics 返回 schema=moonrunoff/diagnostics/v1、配对数据及 MAE/RMSE。backtest 返回 moonrunoff/backtest/v1、逐留出单元格及 bias/MAE/RMSE/WAPE。WAPE=Σ绝对误差/Σ观测，分母 0 时 null。stress 返回 moonrunoff/stress/v1 和逐发展因子单独上调的结果；基准准备金 0 时 relative_change=null。`ratio`、`wape`、`relative_change` 沿用 MoonBit 可选值的 JSON 表示：无值时为 `null`，有值时为单元素数组，例如 `[1.5]`。

### 当前源码的审计与严格边界

- CLI 仅接受 `--request '<JSON>'`。JSON、裸三角和 CSV 数值均拒绝非零十进制数舍入为 0，例如 `-1e-400`；`-0` 与 `0.00e-400` 仍为 0。金额采用 Double，非整数金额不因这条规则被一概拒绝。
- `audit:true` 增加 `audit` 对象，含 `source`（`explicit` 或 `selected`）、`incremental`、`factors`、`tail`。自动选择时还含 `factor_excess`（0.1.7 起，逐期保留的增长量）、`average`、`recent`、`excluded`、`overrides`、`pairs_by_age` 和 `skipped_zero_by_age`。后两者按发展期排列，覆盖期计数为 0。按模型另列 `prior`、`iterations`、`exposure`、`rate`、`adjusted_exposure` 或 `shock`；可能含敏感数据，默认关闭。原三角需由调用者单独保存。
- 诊断的顶层指标始终针对全部观测配对，`scope=all_observed`。开启审计时每对含 `used_for_fit` 和 `selection_reason`，依次区分 `explicit`、`override`、`outside_window`、`excluded`、`zero_base`、`fitted`，先匹配的原因优先。`audit.fit` 仅在有实际拟合样本时给出 `count/mae/rmse`，否则为 `null`。库的 `diagnostics_json` 只接收现成模式，不猜测选择历史。
- 通过库直接构造 `StressResult` 时，名称须为 1–128 个代码单元，变化量及相对变化必须与基准和压力值一致。`HoldoutCell` 要求 `1 ≤ cutoff ≤ 126`、`1 ≤ origin ≤ cutoff`、`age=cutoff+1-origin`、同一截面与事故期唯一且误差等于预测减观测。传入的单元格可为子集。

错误 API execute_request_result 返回 moonrunoff/error/v1 和 error 字符串。错误分类 API 以 RunoffError 为准；不依赖运行时错误文本的精确格式。

CSV 输入是坐标长表，表头固定 origin,age,value，数据顺序无关，允许行尾 CRLF 和字段首尾空白，只容许最后一行空行。JSON 数字语法约束同样用于 CSV value。列值不支持引号。缺失坐标不能视为 0。

## 数值字段的使用（0.1.8）

- 读取压力报告时优先使用 `change`，不要对两个组合总额重新相减。例如 `{"triangle":[[1,1,1],[1e16,1e16],[1]],"action":"stress","factors":[2,2],"shock":0.25}` 中，第一种情景只影响最后一行，其变化为 1，两个组合总额却可能显示相同。相对变化按 `change/base_reserve` 计算。
- 模式序列化仍接受 `factors`、`tail` 两字段。若仅凭显示因子无法还原增长量，`Pattern::to_json` 另写 `factor_excess`。它须与因子等长、非负且按 Double 舍入后与因子一致。旧版严格读取器不认识这个可选字段；需要保留额外精度时请用 0.1.7 或更高版本读取。0.1.8 起，若尾部压力调整后的增长量无法从 `tail` 还原，模式 JSON 也会保存标量 `tail_excess`，要求非负且与 `tail` 一致；此时需要 0.1.8 或以上版本读取。两种增长量均不是请求参数，重跑请求应保留三角和选择控制。
- `adjusted_exposure` 是按原单位舍入的审计值。若它是次正规数，不宜再由该显示值重算 `rate`；模型在舍入前使用等比例缩放的分母。
