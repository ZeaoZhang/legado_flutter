# Flutter MCP E2E Workflow

本项目已提供 Flutter MCP 专用入口：

- `test_driver/mcp_driver_main.dart`

该入口会在应用启动前启用 `Flutter Driver extension`，用于让 Flutter MCP 执行：

- `waitFor`
- `tap`
- `enter_text`
- `scroll`
- `get_text`

注意：`enableFlutterDriverExtension()` 必须是该入口 `main()` 中的第一调用，不能延后到常规应用 bootstrap 之后。

## 为什么不用 `launch_app`

当前 Flutter MCP 的 `launch_app` 会先执行一次依赖解析。当前环境访问 `pub.dev` advisory 接口可能失败，导致应用在拿到 DTD URI 前退出。

因此推荐固定使用手动启动链路：

```bash
flutter run --no-pub --machine --print-dtd \
  --device-id macos \
  --target test_driver/mcp_driver_main.dart
```

说明：

- `--no-pub`：避免启动前重新访问 `pub.dev`
- `--machine --print-dtd`：输出 DTD URI，供 Flutter MCP 连接
- `--target test_driver/mcp_driver_main.dart`：启用 Flutter Driver extension

如果需要直接落到某个功能页，使用：

```bash
flutter run --no-pub --machine --print-dtd \
  --device-id macos \
  --target test_driver/mcp_driver_main.dart \
  --dart-define=LEGADO_E2E_MODE=true \
  --dart-define=LEGADO_INITIAL_ROUTE=/rss-sources
```

常用目标：

- `/rss-sources`
- `/sources`
- `/sources/import-export`
- `/settings`

建议自动化运行统一加上：

- `--dart-define=LEGADO_E2E_MODE=true`

该模式会关闭应用内 tickers，避免 Flutter Driver 因持续动画或加载指示器而长时间等待。搜索仍会按普通用户设置在命中一批结果后暂停；只有需要扫完整个书源列表时，才额外加：

- `--dart-define=LEGADO_E2E_DISABLE_BATCH_PAUSE=true`

还可以在 E2E 模式下直接指定导入数据，让页面启动后自动进入预览：

- `--dart-define=LEGADO_E2E_BOOK_SOURCE_FILE=/absolute/path/to/sources/booksource_18.json`
- `--dart-define=LEGADO_E2E_RSS_SOURCE_FILE=/absolute/path/to/sources/rss_48.json`
- `--dart-define=LEGADO_E2E_BOOK_SOURCE_JSON_BASE64=<base64-json>`
- `--dart-define=LEGADO_E2E_RSS_SOURCE_JSON_BASE64=<base64-json>`

说明：

- macOS 打包应用在某些运行方式下可能无法直接访问工作区路径。
- 自动化长链路优先使用 `*_JSON_BASE64` 方式，避免 macOS 沙盒读取工作区路径时触发 `PathAccessException: Operation not permitted`。
- 生成书源 base64 载荷示例：

```bash
B64=$(base64 < sources/booksource_18.json | tr -d '\n')
flutter run --no-pub --machine --print-dtd \
  --device-id macos \
  --target test_driver/mcp_driver_main.dart \
  --dart-define=LEGADO_E2E_MODE=true \
  --dart-define=LEGADO_INITIAL_ROUTE=/sources/import-export \
  --dart-define=LEGADO_E2E_BOOK_SOURCE_JSON_BASE64="$B64"
```

## 建议测试顺序

1. 先在 `macos` 上跑冒烟流程，确认主界面、书源导入、RSS 导入、阅读链路正常。
2. 使用 `sources/` 中的小规模数据集做首轮回归：
   - `sources/booksource_18.json`
   - `sources/rss_48.json`
3. 再扩展到中规模导入验证：
   - `sources/booksource_249.json`
   - `sources/rss_127.json`
4. 最后再做大规模导入和稳定性验证：
   - `sources/booksource_1046.json`

## 连接后首个检查项

连接 DTD 后优先验证三件事：

1. `get_runtime_errors` 返回空
2. `get_widget_tree` 能读到主界面树
3. `flutter_driver.waitFor` / `tap` 能成功执行

如果前两项通过但第三项失败，通常说明应用不是用 `test_driver/mcp_driver_main.dart` 启动的。
