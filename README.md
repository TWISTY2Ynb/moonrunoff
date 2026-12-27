# MoonRunoff：非寿险赔款发展与准备金

MoonRunoff 用 MoonBit 实现累计已支付赔款三角、确定性准备金模型、未来支付分解和历史留出回测。准备金分析人员、暴露量数据工程师和模型复核人员可以复用同一组校验与数值 API，也可以通过 JSON 请求引擎集成到服务或命令行任务。代码采用 MIT 许可证。

- 模块：`TWISTY2Ynb/moonrunoff@0.1.12`
- [GitHub 源码](https://github.com/TWISTY2Ynb/moonrunoff)
- [MoonCakes 中文说明及 API](https://mooncakes.io/docs/TWISTY2Ynb/moonrunoff)
- [CI](https://github.com/TWISTY2Ynb/moonrunoff/actions/workflows/ci.yml)
- [数值合同](docs/architecture.md)、[请求协议](docs/request.md)、[查重与参考边界](docs/competition/duplicate-check.md)、[验证方法](docs/verification.md)

> 0.1.12 澄清工具链要求，更新安装和快速开始说明。公开 API 和数值行为不变。详见[更新记录](CHANGELOG.md)。

> 0.1.9 修正了按窗口拟合时示例丢失微小增长的问题。累计因子和已报告比例分别从保留增长量的乘积计算，不再逐期舍入。正的发展增量在缩放、重述或组合后完全消失时会报错（主动置零权重除外）。使用 `audit:true` 可查看自动选择的 `factor_excess`。CLI 拒绝多余参数；模型和先验必须写在请求 JSON 中。

## 已实现的完整范围

|输入和任务|处理|输出|
|---|---|---|
|准备金分析员的累计或增量赔款|校验三角、选择 volume/simple/regression 因子、Chain Ladder 投影|每事故期已付/最终赔款/未付准备金，发展期和支付日历|
|数据工程师的先验最终赔款或暴露量|BF、迭代 Benktander、Cape Cod|统一估计对象、可对账现金流、JSON/CSV|
|模型复核者的历史数据和因子选择|最近窗口、配对排除、手工因子、历史截面重新拟合、单因子压力|原始残差、留出 MAE/RMSE/WAPE、准备金变化|

此外提供组合相加、按事故期重述、完整累计投影和按远期利率贴现。贴现仅是确定性现金流运算；原始准备金不自动贴现。

## 环境和安装

推荐工具链与验证基线：**`moonc >= 1.0.0-rc3`**。运行 `moon version --all`，查看 `moonc` 一行的编译器版本，不要用 `moon` 的版本号判断。

CI 固定使用 `moonc v1.0.0-rc3+59b6157b9`、`moon 0.1.20261218`、`moonrun 0.1.20261218`。库只依赖工具链自带的 `moonbitlang/core`。以下示例默认使用 wasm-gc；JavaScript 后端的 CI 使用 Node.js 22，原生后端需要 C 编译工具链。

在自己的 MoonBit 模块根目录运行以下命令。若 MoonCakes 尚未收录指定版本，或你只想试用示例和 CLI，可[直接运行源码示例](#从源码运行三条工作流)，无需添加依赖。

```sh
moon update
moon add TWISTY2Ynb/moonrunoff@0.1.12
```

## 快速开始

安装依赖后，在你的模块根目录下新建 `demo/` 目录，放入以下两个文件。

`demo/moon.pkg`：

```moonbit
import {
  "TWISTY2Ynb/moonrunoff" @runoff,
}

pkgtype(kind: "executable")
```

`demo/main.mbt`：

```moonbit
fn main raise {
  let t = @runoff.Triangle::new([
    [100.0, 150.0, 180.0],
    [120.0, 180.0],
    [140.0],
  ])
  let p = @runoff.Pattern::fit(t)
  let estimate = @runoff.chain_ladder(t, p)
  assert_true((estimate.total_reserve() - 148.0).abs() < 1.0e-9)
  assert_true(estimate.reconcile().balanced)
  println(estimate.to_json())
}
```

在模块根目录执行 `moon run demo`，或在 `demo/` 中执行 `moon run .`。输出的 `moonrunoff/v1` JSON 中，按事故期的最终赔款约为 `[180,216,252]`，未付准备金约为 `[0,36,112]`，`total_reserve` 约为 `148`。Double 有舍入误差，比较结果时请使用容差。

## 从源码运行三条工作流

```sh
git clone https://github.com/TWISTY2Ynb/moonrunoff.git
cd moonrunoff
moon run examples/claims
moon run examples/exposure
moon run examples/review
```

`claims` 从坐标 CSV 导入并估计 CL、对账、输出 JSON；`exposure` 在同一三角上分别运行 BF、Benktander 和 Cape Cod；`review` 使用因子窗口/手工覆盖和尾因子，输出残差、历史留出与压力报告。当前源码中，`review` 在相同尾因子 1.05 下分别断言全量、最近两对、再覆盖最后一期的准备金约为 535.7701、569.2414、392.6966。历史留出结果是按各时间截面独立重拟合的基线，不是对整套覆盖方案的回测。每个例子含结果断言，失败时进程返回非零。

下文的 CLI 示例和开发命令都在 MoonRunoff 源码根目录执行。

## 0.1.5 请求校验：整数不能靠舍入得到

`recent`、`iterations`、`excluded` 的两个坐标和 `overrides` 的发展期索引按 JSON 数字的原始十进制值检查。例如 `10e-1` 等于整数 1，可以使用；`1.00000000000000001` 与 `1e-400` 即使转成 Double 后分别得到 1 和 0，也会被拒绝。赔款金额与因子仍按 Double 处理。

## 0.1.4 数值修复：零权重末期不再中断报告

旧版可能在合法十进制因子、末期发展因子为 1 且尾因子为 1 时，将累计舍入差额扣到零权重支付上，导致报告异常。0.1.4 改为按条件权重逐期分配剩余准备金；最后一个实际支付期领取剩余预算，零权重期间保持零，不靠放宽负数容差或吞掉异常修复。

以下最小样例同时覆盖默认自动拟合入口（四后端 CI 均执行相应回归）。Windows PowerShell 5.1 用户请按下文 [CLI 与服务接入](#cli-与服务接入) 的方式转义双引号：

```sh
moon run cmd/moonrunoff -- --request '{"triangle":[[1,1.001,1.1011,1.1011],[1,1.001,1.1011],[1,1.001],[1]]}'
```

最年轻事故期的准备金约为 `0.1011`，未来发展期支付约为 `[0.001, 0.1001, 0]`；应输出完整 `moonrunoff/v1` 报告。零发展不应产生负支付；Double 精度下按容差对账，不承诺十进制精确会计。

## CLI 与服务接入

本文所有 `sh` / `bash` 代码块中的 JSON 参数适用于 Bash 和 PowerShell 7.3+（默认的非 `Legacy` 参数传递模式），用单引号括起整个 JSON：

```sh
moon run cmd/moonrunoff -- --request '{"triangle":[[100,150,180],[120,180],[140]]}'
moon run cmd/moonrunoff -- --request '{"triangle":[[100,150,180],[120,180],[140]],"estimator":"bornhuetter-ferguson","prior":[200,220,240]}'
moon run cmd/moonrunoff -- --request '{"triangle":[[100,150,180],[120,190],[140]],"action":"backtest"}'
moon run cmd/moonrunoff -- --request '{"triangle":[[100,150,180],[120,180],[140]],"action":"stress","shock":0.02}'
```

**Windows PowerShell 5.1 或 `Legacy` 模式**：调用 `moon.exe` 时，外层仍用单引号，本文示例的 JSON 内部双引号改写为 `\"`，否则可能被移除。例如：

```powershell
moon.exe run cmd/moonrunoff -- --request '{\"triangle\":[[100,150,180],[120,180],[140]]}'
```

两种写法的第一个准备金样例都应得到约 `148`。反斜杠仅用于旧版命令行，不属于 JSON 内容。

CLI 只接受一组 `--request` 加一个 JSON 对象；模型参数必须写在 JSON 内。前置、后置或重复参数均报错。显式 `factors` 不能再与 `average` 同用。

**复核排除项（0.1.6）**：

```bash
moon run cmd/moonrunoff -- --request '{"triangle":[[10,100,100],[10,20],[10]],"action":"diagnostics","excluded":[[0,0]],"audit":true}'
```

全量 `scope=all_observed` 仍包括被排除的配对，3 对残差为 80、0、0，MAE 约 26.67。`audit.fit` 仅统计实际拟合的 2 对，MAE 和 RMSE 均为 0。显式因子没有拟合样本时该项为 `null`，不能解释成拟合完美。审计模式会回显先验或暴露量，记录报告前请确认数据可披露。字段定义见[请求协议](docs/request.md)。

从 0.1.6 起，CLI 对非法请求或参数报告错误并以状态 2 退出，不依赖未捕获异常。请先检查退出码，再解析成功时的 JSON。错误通过 `eprintln` 输出；固定 RC3 的 wasm-gc 后端会回落到标准输出，其他三个后端写入标准错误流。嵌入服务时直接调用 `execute_request(text)` 接收 `RunoffError`，或调用 `execute_request_result(text)` 得到版本化错误 JSON；后者只返回字符串，不替宿主设置退出码。CLI 不读文件、不联网，不把请求写入磁盘；大批量或敏感数据推荐直接调用库，不通过命令行参数传递。

## 因子选择和先验模型

`selected_factors(t, average=Volume, recent=2, excluded=[(1,0)], overrides=[(2,1.1)])` 返回逐发展期的 factor、样本数、零基数计数和分子/分母；坐标均从 0 开始。`recent=0` 使用全部配对；最近窗口按原始事故期选择，随后应用排除，不回填更早配对。手工覆盖对应统计样本数为 0，明确表示没有拟合。

拟合时请直接使用 `Pattern::fit(t, recent=2, excluded=[(1,0)], overrides=[(2,1.1)], tail=1.05)`（0.1.9 起支持与请求相同的选择控制），或直接发送请求。`selected_factors` 用于查看统计量，不要将其 `factor` 列传给 `Pattern::new` 代替拟合。接近 1 的拟合因子可能显示为 1，但增长量仍为正。保存模式时请用 `Pattern::to_json` / `Pattern::from_json`，不要只复制显示因子重新构造；手填的因子 1 始终表示无增长。

`Pattern::new(factors, tail=1.05)` 构造固定模式。CDF 包含尾因子一次。`bornhuetter_ferguson(t,p,prior)` 的 prior 是预期最终赔款，不是保费；`benktander(...,iterations=2)` 从 prior 出发执行两次 BF，次数为 1–1000；`cape_cod(t,p,exposure)` 要求每个暴露量严格为正，返回拟合赔付率和估计。

`estimate.payments()` 给出 origin/age/calendar/amount/is_tail；尾支付位于 age=n 单独标记，不挤入最后一个观测发展期。BF 等模型的准备金按同一模式的剩余发展权重分配，并非把 CL 现金流直接照搬。`calendar_payments()` 数组索引为从 0 开始的日历期；历史期为 0。`discounted_reserves(rates)` 接受 n 个远期利率，第一项作用于第一个未来日历期，负利率必须大于 -1。

## 数据合同与失败行为

- 阶数 2–128；第 i 行恰有 n−i 个单元格；只接受有限、非负、同行不下降的累计已付赔款。增量模式也要求每个增量非负。不接受内部缺失、负追偿和不规则三角。
- `Triangle` 和 `Pattern` 复制构造输入及导出数组。单位由调用者统一，Double 不用于精确货币记账。
- x=0 的发展配对跳过并披露；没有正基数配对时拒绝估计，需要显式因子覆盖。回归遇极端尺度时分子和分母使用同一归一化口径，详见数值合同。溢出、零分母和非法选择会返回分类错误，不输出看似有效的 Infinity/NaN。
- JSON/CSV 最多 1 Mi 个 UTF-16 代码单元；JSON 深度最多 16、拒绝重复键；CSV 最多 8256 个单元格，要求 `origin,age,value` 表头，不支持引号、注释和额外列。
- 错误分类为 Shape、Value、Selection、Numerical、Parse。错误文本用于诊断，不作为稳定机器协议。
- 回测仅预测下一条已知对角线中已存在事故期的单元格，最早事故期缺乏下一期因子、新事故期没有历史基数，均不纳入。每个截面重新拟合；未来观测不会参与拟合。
- 残差是描述统计，不是 Mack 标准误；不提供 bootstrap、风险资本分位数、自动尾拟合、寿险生命表、IFRS/监管合规或财务建议。历史准确不证明模式适用于未来。

## 开发和复现

`tools/check_toolchain.py` 保留了历史兼容下限，不能代替对[当前验证基线](#环境和安装)的核对。请先查看 `moon version --all` 输出的 `moonc` 行。

```sh
python tools/check_toolchain.py
python -m unittest discover -s tools -p 'test_*.py'
python -O -m unittest discover -s tools -p 'test_*.py'
moon info
moon fmt --check
moon check --deny-warn
moon test --deny-warn
moon build --deny-warn
python tools/cli_contract.py --target wasm-gc
python tools/differential.py
python tools/cashflow_differential.py --target wasm-gc
moon test --deny-warn --enable-coverage
moon coverage report -- -f summary
```

四个目标使用 `--target wasm-gc|wasm|js|native`。CI 在每个目标执行 check/build/test、三个例子和 CLI；在 wasm-gc 上额外执行标准库 Fraction 独立差分和覆盖率报告。差分生成固定种子的 12 个 2–9 阶正整数三角，3 类平均 × 4 类模型，共 144 组请求，不依赖复制自上游的数据夹具。更多结果、平台边界和审计口径见[验证说明](docs/verification.md)。

## 许可证、参考与 AI 使用

原创实现采用 [MIT](LICENSE)。数学方法及功能范围参考 [chainladder-python](https://github.com/casact/chainladder-python)（MPL-2.0）和 [R ChainLadder](https://github.com/mages/ChainLadder)（GPL）；没有复制它们的实现、注释或数据。core 为 MoonBit 官方运行依赖。权利边界见 [NOTICE](NOTICE.md)。AI 参与选题检索、设计、代码、测试和文档，验证记录以实际命令和 CI 结果为准。
