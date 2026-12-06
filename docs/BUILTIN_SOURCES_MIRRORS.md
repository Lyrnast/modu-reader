# 内置书源「逻辑源 + 镜像列表」数据草案对照表

- 生成日期：2026-12-06｜基线 `ec80c01`
- 原文件：`assets/book_sources/builtin_sources.json`（27 条，未改动）
- 新文件：`docs/builtin_sources_mirrors_draft.json`（草案，未覆盖原文件）
- 归并结果：**27 条原始入口 → 18 个逻辑源**（5 组镜像 + 13 个单体/存疑）

## 一、判定依据（不靠名称）

对每条书源取搜索规则的 `bookList` 模板，去掉域名部分后做 md5 指纹。**只有组内指纹完全一致的才合并**；名称相同但指纹不同的，列入存疑、保持独立。

## 二、归并对照表

| 原始 # | 原始名称 | 原始域名 | 归入逻辑源 | 置信度 | 依据 |
|---:|---|---|---|---|---|
| 0 | 酷书阁 | `https://www.kushuge.com` | 酷书阁 | single | 全库仅一条该站点入口 |
| 1 | 茶马小说 | `https://www.chamabooks.net` | 茶马小说 | single | 全库仅一条该站点入口 |
| 2 | 圣武书屋 | `https://www.sswsk.com/` | 圣武书屋 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 17 | 圣武书屋 | `https://www.swskc.com/` | 圣武书屋 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 3 | 四月天网 | `https://www.4yt.net` | 四月天网 | single | 全库仅一条该站点入口 |
| 4 | 万相书城 | `https://www.wxsck.com` | 万相书城 | single | 全库仅一条该站点入口 |
| 5 | 五二书库 | `https://www.po5.net` | 五二书库 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 6 | 五二书库 | `https://www.po.net` | 五二书库 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 8 | 五二书库 | `https://po.net` | 五二书库 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 7 | 夜伴书屋 | `https://www.ybswa.com` | 夜伴书屋 | single | 全库仅一条该站点入口 |
| 9 | 思兔阅读 | `https://www.sto66.com` | 思兔阅读 | single | 全库仅一条该站点入口 |
| 10 | 阅友小说 | `https://sma.yueyouxs.com` | 阅友小说 | single | 全库仅一条该站点入口 |
| 11 | 独步小说 | `https://www.dbxsn.com` | 独步小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 22 | 独步小说 | `https://www.dbxsd.com` | 独步小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 12 | 速读谷 | `https://sudugu520.com` | 速读谷 | single | 全库仅一条该站点入口 |
| 13 | 菠萝包轻小说 | `https://api.sfacg.com` | 菠萝包轻小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 15 | 菠萝包轻小说 | `https://api.sfacg.com已校验` | 菠萝包轻小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 20 | 菠萝包轻小说 | `https://minipapi.sfacg.com` | 菠萝包轻小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 26 | 菠萝包轻小说 | `https://m.sfacg.com` | 菠萝包轻小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 14 | 开心文学网 | `https://www.kxwx.org` | 开心文学网 | single | 全库仅一条该站点入口 |
| 16 | 笔趣阁 | `https://www.biquge5200.cc` | 笔趣阁 | single | 全库仅一条该站点入口 |
| 18 | 看书 | `https://www.uukan.org` | 看书 | single | 全库仅一条该站点入口 |
| 19 | 错层小说 | `https://m.cuoceng.com/` | 错层小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 23 | 错层小说 | `https://www.cuoceng.org/` | 错层小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 24 | 错层小说网 | `https://m.cuoceng.org/` | 错层小说 | high | 规则指纹完全一致（搜索 bookList 模板去域名后相同） |
| 21 | 墨阁阅读 | `https://web.plent.top/reader-source/main/public` | 墨阁阅读 | single | 全库仅一条该站点入口 |
| 25 | 五二 | `https://www.52shuku.net/` | 五二 | suspect | 名称与五二书库同源，但搜索规则指纹不同，按「不凭名称合并」保持独立 |

## 三、镜像组明细

### 五二书库（3 个入口，指纹 `ce3c3ce7`）

- `https://www.po5.net`（第 5 条，主入口）
- `https://www.po.net`（第 6 条）
- `https://po.net`（第 8 条）

### 菠萝包轻小说（4 个入口，指纹 `a4dbe12f`）

- `https://api.sfacg.com`（第 13 条，主入口）
- `https://api.sfacg.com已校验`（第 15 条）
- `https://minipapi.sfacg.com`（第 20 条）
- `https://m.sfacg.com`（第 26 条）

### 错层小说（3 个入口，指纹 `c6bb377f`）

- `https://m.cuoceng.com/`（第 19 条，主入口）
- `https://www.cuoceng.org/`（第 23 条）
- `https://m.cuoceng.org/`（第 24 条）

### 独步小说（2 个入口，指纹 `9196e973`）

- `https://www.dbxsn.com`（第 11 条，主入口）
- `https://www.dbxsd.com`（第 22 条）

### 圣武书屋（2 个入口，指纹 `8f45cbdc`）

- `https://www.sswsk.com/`（第 2 条，主入口）
- `https://www.swskc.com/`（第 17 条）

## 四、存疑（未合并）

- **五二** `https://www.52shuku.net/`（第 25 条）：名称与五二书库同源，但搜索规则指纹不同，按「不凭名称合并」保持独立。
  - 指纹 `f0f60216`，与五二书库组的 `ce3c3ce7` 不同，故不并入。

## 五、单体逻辑源（全库只有一条入口）

酷书阁（第 0 条）、茶马小说（第 1 条）、四月天网（第 3 条）、万相书城（第 4 条）、夜伴书屋（第 7 条）、思兔阅读（第 9 条）、阅友小说（第 10 条）、速读谷（第 12 条）、开心文学网（第 14 条）、笔趣阁（第 16 条）、看书（第 18 条）、墨阁阅读（第 21 条）

## 六、校验方式

```bash
python -c "import json;d=json.load(open('docs/builtin_sources_mirrors_draft.json'));print(d['originalCount'], d['logicalCount'], len(d['sources']))"
```

生成脚本里带断言：所有原始索引必须被恰好覆盖一次，任何一条丢失或重复归属都会直接抛错。
