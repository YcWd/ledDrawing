# 早期目录的公开来源记录

核对日期 2026-12-02。首批包含七个可追溯硬件型号、两条厂商列出的辅材规格和三类待按工程选型的通用辅材。 这些资料属于已替换的早期版本。当前正式目录见下方发布说明。

| 已录入硬件 | 规格来源与计量口径 |
| --- | --- |
| LuckyLight MI-P2D5RGB32S12864SS | 320 × 160 mm、128 × 64 px、HUB75、5 V。按厂商最大功耗 360 W/㎡ × 单张面积 0.0512 ㎡，每张取 18.432 W。排线与 5 V 线采用同一规格书的配件页。 [LuckyLight 规格书](https://www.luckylight.cn/media/component/led-display-module-data-sheet/mi-p2d5rgb32s12864ss.pdf) |
| LuckyLight MO-P5RGB6432-8S-AA | 户外 P5，320 × 160 mm、64 × 32 px，HUB75。厂商公布的是整屏交流供电和 850 W/㎡ 最大功耗，按面积折算为 43.52 W，仅用于估算。DC 电压和电源选型待复核。 [LuckyLight 户外规格书](https://www.luckylight.cn/media/component/led-display-module-data-sheet/mo-p5rgb6432-8s-aa.pdf) |
| RGBLEDWORLD P2.5 软模组 | 320 × 160 mm 版本，128 × 64 px、HUB75、5 V，按该型号单板最大 25 W。 [RGBLEDWORLD 产品表](https://rgbledworld.com/p2.5-indoor-flexible-led-module/) |
| LED-CARD P1.25_COB | 320 × 160 mm、256 × 128 px、DC 5 V、34P。卖家给出单板 18 W 和 360 W/㎡，供电估算采用两者中较高的 18.432 W。 [LED-CARD 商品规格](https://www.led-card.com/product/p1-25-indoor-led-cob-modules/) |
| MEAN WELL LRS-200-5 | 5 V、40 A、200 W。与模组电压一致，用于供电候选计算。 [明纬规格书](https://www.meanwell.com.cn/upload/pdf/LRS-200/LRS-200-SPEC-CN.PDF) |
| NovaStar MRV336 | 256 × 256 px、12 路 HUB75。 [NovaStar 产品册](https://oss.novastar.tech/uploads/2024/06/%E5%9B%BD%E9%99%85%E4%BA%A7%E5%93%81%E5%86%8C-%E8%8B%B1%EF%BC%88%E9%80%9A%E7%94%A8%E7%89%88%EF%BC%89.pdf#page=34) |
| NovaStar VX400 Pro | 4 网口，整机 260 万像素，8 bit 输入下单口 65 万像素。 [NovaStar 规格书](https://oss.novastar.tech/uploads/2025/03/VX400-Pro-All-in-One-Controller-Specifications-V1.0.1.pdf#page=10) |

[公开参考价](market-reference.csv)保留原币种、查询日期和卖家。公开标价缺少人民币含税口径或确切采购条件，未进入用于签发的价目表。未找到与 LuckyLight 完整型号一致的公开价格。接收卡、处理器和模组的组合仍需核对扫描配置、接线、控制协议和固件版本，控制系统兼容关系待工程验证。结构、箱体、配电柜按项目选型，目录暂未新增具体型号。

## 当前正式目录

本目录 CSV 以 [dzping 一次性采集快照](../reference/dzping/README.md) 为准，包含 11 条品牌或分类记录、122 个商品及 132 个 SKU。海佳彩亮是默认电源品牌，诺瓦星云是默认控制系统品牌，配套耗材五项默认勾选。

`prices.csv` 为 132 个 SKU 提供人民币标准价。游客、普通成员和管理员均可查价及预览金额，普通成员登录后可保存和导出。报价以目录金额作为基价，按用户填写的税率和加价率计算。

报价按选定的电源带载档位向上取整。控制系统按品牌和接口选接收卡，按实际分配的网口数选处理器。预览和导出不显示通用复核提示。找不到满足带载要求的处理器时，报价表在该行显示「商品未入库，请联系客服」。部分处理器的像素容量资料不一致，目录未录入这些像素容量。

D1 通过新发布版本替换当前目录，保留旧版本与历史报价的关联。
