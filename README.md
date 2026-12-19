# Legado Flutter

基于 [Legado](https://github.com/gedoor/legado) 的跨平台 Flutter 阅读器，支持本地阅读、用户导入的书源和 RSS 订阅。请仅使用有权访问和使用的内容。

## 功能特性

- **书源管理**: 导入/导出/编辑/验证书源
- **多规则引擎**: 支持 CSS/XPath/JSONPath/正则/JavaScript 规则解析
- **RSS订阅**: RSS源管理与文章阅读
- **阅读器**: 翻页动画、字体设置、背景主题、阅读进度
- **TTS朗读**: 系统TTS、HTTP TTS
- **同步功能**: WebDAV同步、进度同步
- **反爬虫**: Cookie管理、User-Agent轮换、频率控制

## 技术栈

| 分类 | 技术 |
|------|------|
| 框架 | Flutter 3.41.7（与 CI 一致） |
| 状态管理 | Provider |
| 路由 | go_router |
| 网络 | Dio |
| 数据库 | sqflite |
| JS引擎 | flutter_js |

## 快速开始

```bash
# 获取源码
git clone https://github.com/ZeaoZhang/legado_flutter.git
cd legado_flutter

# 环境检查
flutter doctor

# 获取依赖
flutter pub get

# 代码生成
flutter pub run build_runner build --delete-conflicting-outputs

# 运行 iOS
flutter run -d ios

# 运行 macOS
flutter run -d macos
```

## 项目结构

```
lib/
├── apis/           # API层
│   ├── source/     # 书源规则引擎
│   ├── network/    # 网络请求
│   └── sync/       # 同步服务
├── models/         # 数据模型
├── repositories/   # 数据访问层
├── services/       # 业务服务
│   ├── script/     # 规则解析器
│   └── javascript/ # JS引擎
├── providers/      # 状态管理
├── pages/          # 页面组件
└── utils/          # 工具类
```

## 文档

| 文档 | 说明 |
|------|------|
| [书源规则](docs/booksource_rule.md) | 书源规则语法说明 |
| [RSS规则](docs/rss_rule.md) | RSS源规则语法说明 |
| [iOS构建](docs/iOS_BUILD_GUIDE.md) | iOS构建指南 |
| [反爬虫](docs/anti_crawler_guide.md) | 反爬虫处理说明 |
| [Web API](docs/WEB_API_GUIDE.md) | Web调试API说明 |
| [Flutter MCP E2E](docs/flutter_mcp_e2e.md) | Flutter MCP 界面自动化测试入口与连接流程 |

## 测试

`test/fixtures/` 下的书源和 RSS 样本仅用于兼容性测试，不随应用分发。认证信息、会话标识和设备参数使用合成值，不保证可联网访问。不要提交个人凭据、真实请求日志或签名文件。Apple 平台真机签名请在本地选择开发团队。

```bash
# 运行所有测试
flutter test

# 运行集成测试
flutter test test/integration/

# 运行规则解析器测试
flutter test test/services/script/
```

## 参考资料

- [Legado 原版](https://github.com/gedoor/legado)
- [Legado 官方文档](https://www.yuque.com/legado/wiki)

## License

本项目代码采用 [GNU GPL v3.0](LICENSE)。第三方依赖、字体、网页资源和测试样本的权利归各自权利人所有，不因本仓库的许可声明而改变。
