# 墨读 (Modu Reader)

**轻小说文库 Flutter 客户端的界面 + 阅读（Legado）的书源规则引擎 = 墨读。**

- 作者：阜羊
- 当前版本：v1.0.8（versionCode 2026132046）
- 平台：Android / iOS / HarmonyOS（主要维护 Android）
- 许可证：GPL-3.0（上游版权与第三方许可保留，见 [LICENSE](LICENSE) / [NOTICE](NOTICE) / ssets/licenses/）

## 功能亮点

- **前文回溯**（v1.0.8）：阅读时长按选中词句，从当前已读位置往前逐章检索，只显示读到这里之前的出现处，绝不剧透；命中可一键跳回并高亮。长按选区扩成整句零命中时自动降级为 4–10 字片段重查；在线书默认只查已缓存章节。
- 书源：书源搜索 / 发现 / 订阅 / 登录 / 换源 / 自动清理失效源。
- 阅读：本地书导入、听书、排版、标注、书签、统计、小组件。

## 仓库内容

这是 v1.0.8 的源码快照（含 v1.0.7 的全部能力与上游仓库结构）。
- README.md：上游项目原始说明（已改品牌与链接）
- 融合说明-墨读.md：融合方案、全部改动、实机验证与已知边界
- 交付说明-给协作者.md：环境、构建命令、代码结构、坑
- patches/：v1.0.7 相对基线的 diff 与提交记录
- docs/：书源适配、构建发布、声望等文档

## 构建

详见 [交付说明-给协作者.md](交付说明-给协作者.md)。简要：

`powershell
flutter pub get
flutter build apk --release --target-platform=android-arm64,android-arm,android-x64
`

签名：把你自己生成的 ndroid/key.properties 和 *.jks 放到 ndroid/ 下（这两个文件已从此公开仓库排除）。没有配置时会用 debug 签名。

## 上游

- 轻小说文库 Flutter 客户端（UI / 阅读器）
- 阅读 Legado（书源规则引擎，按协议重写成 Kotlin）

上游的开源许可、第三方组件与贡献者版权分别保留。