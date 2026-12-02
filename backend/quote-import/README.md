# 报价目录与价目导入

本目录是完整模板和合成测试数据。生产环境请在单独目录准备经过业务审核的规格与价目，CSV 使用 UTF-8 并保留表头。

| 文件 | 内容 |
| --- | --- |
| `types.csv` / `brands.csv` | 产品类型和品牌 ID、名称、排序 |
| `items.csv` | 商品分类、型号、品牌、类型及启停 |
| `variants.csv` | SKU、所属商品、销售单位、启停和分类专用技术字段 |
| `compatibility.csv` | 模组、电源、接收卡、处理器、箱体的兼容关系 |
| `priceBooks.csv` | 人民币价目表、优先级与允许读取的角色 |
| `prices.csv` | SKU、单位、金额分、税口径、税率、来源和生效区间 |
| `rules.json` | 默认品项、默认控制方式、带载档位、辅材、备品、金额舍入与有效期 |

布尔值填写 `true` 或 `false`，多值字段用 `|` 分隔。尺寸和功率采用小数文本，像素、回路等填写整数。价目来源需保留可审核的供应商或采购记录引用。税口径为 `exclusive` 或 `inclusive`，税率使用基点（13% 填 `1300`）。时间使用含毫秒的 UTC ISO 8601，起始时间包含在区间内，结束时间排除；结束列留空表示无上限。同一 SKU 可在不同价目表内取价。系统优先匹配访问者角色，再按优先级数字升序取当前生效价，数字相同按价目表 ID 排序。

从仓库根目录执行：

```sh
node backend/scripts/quote-import.mjs backend/quote-import check
node backend/scripts/quote-import.mjs backend/quote-import preflight demo
node backend/scripts/quote-import.mjs backend/quote-import publish demo
```

`check` 本地解析文件和预检，`preflight` 在云端复核并返回当前发布版本，`publish` 显式提交完整版本。云端命令读取环境变量 `QUOTE_ADMIN_TOKEN`，使用具备 `quote:publish` 权限的账号会话。报错时 `issues` 给出字段路径和错误码。若复核后有另一批成功发布，重新预检并核对变更后再提交。目录、价目和规则分别保留版本标识，同次发布的三部分在一个原子操作中生效。

`demo` 是隔离通道。正式发布时改用自有数据目录和 `production` 通道。演示金额仅供程序测试。

参考站一次性采集见[报价目录快照](reference/dzping/README.md)，含四种模组类型及八项屏体设置的公开来源数据。
