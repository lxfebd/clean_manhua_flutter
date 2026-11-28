# 真网契约调度与豁免登记（P2-25）

原则：**默认 skip 的 live 测试必须要么有每日调度，要么在这里写明豁免原因。**
跳过不算通过，报告里的 `~N` 必须单独列示。

## 已纳入每日调度

| 分组 | 文件 | 调度 | 开关 |
|---|---|---|---|
| 内置源契约 | `test/verify_*.dart`（10 个文件） | `source-health.yml` → `live-contracts`，每天 02:30 北京时间 | `LIVE_SOURCE_TESTS=true` |
| 市场索引 | `test/market_live_index_test.dart` | `source-health.yml` → `market-contracts`，同一时间 | `XM_LIVE=1` |
| 市场漫画源 | `test/market_live_comic_sources_test.dart` | 同上 | `XM_LIVE=1` |
| 市场小说源 | `test/market_live_novel_sources_test.dart` | 同上 | `XM_LIVE=1` |
| 市场视频/DSL 源 | `test/market_live_video_sources_test.dart` | 同上 | `XM_LIVE=1` |

市场 job 逐文件记录 `+N / ~N / -N`，连续两次失败会开或刷新
`market-health` issue。内置源契约继续走原来的 `source-health` issue。

## 书面豁免

| 文件/用例 | 处理 | 原因 |
|---|---|---|
| `test/diagnose_source_local_test.dart` | 豁免每日调度 | 本地诊断工具，不是稳定契约；输出供人工排查，不适合当每日门禁 |
| `market_live_video_sources_test.dart` 中 `ashan_yy.json` | 只做 DSL 结构校验，豁免 live | 鞍山影院 CDN 对带 SNI 的 TLS 握手直接 RST，live 会恒红；结构校验仍每次执行 |
| 各市场 live 文件中的离线结构校验 | 不豁免，始终执行 | 不依赖网络，不应被 `XM_LIVE` 跳过 |

## 修改规则

新增默认 skip 的 live 文件时，必须同时做其中一件事：

1. 加入 `source-health.yml` 的某个每日 job；或
2. 在本文件登记豁免原因、范围与复查条件。

不允许只写一句「CI 不出网」就长期跳过。
