<p align="center"><img src="Resources/AppIcon.svg" width="64" height="64" alt=""></p>
<h1 align="center">MarketBar</h1>
<p align="center"><strong>简体中文</strong> · <a href="README.en.md" lang="en">English</a></p>

MarketBar 在 Mac 菜单栏显示自选价格。点开可查看全部报价、涨跌幅和更新时间。

## 设置自选

点「编辑自选」，用空格或逗号分隔代码，最多保存 12 个。点击每行左侧的图钉，选择要在菜单栏显示的品种。取消固定后，报价仍在自选列表里。

| 输入 | 品种 | 菜单栏 |
| --- | --- | --- |
| `AMD` | 美股 | AMD |
| `BTC-USDT` 或 `BTCUSDT` | 现货 | BTC |
| `BTW-USDT-SWAP` 或 `BTWUSDT` | 永续 | BTW |
| `SOXL-USDT-SWAP` 或 `SOXLUSDT` | 永续 | SOXL |

同名品种同时显示时，现货加 `·S`，永续加 `·P`，股票保留原代码。菜单栏宽度有限时，`+2` 表示还有两个品种可在列表中查看。编辑自选时可看到完整代码。

`◌` 表示推送未连接，`≈` 表示备用快照，`旧` 表示报价时间距今超过 60 秒。详见[行情来源与时段](docs/DATA_SOURCES.md)。

## 安装

当前源码支持 macOS 13 及以上版本。安装 Xcode 或 Swift 5.9 及以上版本的命令行工具后，在仓库根目录运行以下命令。

```sh
bash scripts/check.sh
bash scripts/install.sh
```

应用安装到 `~/Applications/MarketBar.app`，自动沿用本机自选和固定项。升级会保留原有历史文件。只需生成应用包时运行 `bash scripts/build-app.sh`。

## Star History

<a href="https://www.star-history.com/#ZAIQuQ/marketbar&amp;Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=ZAIQuQ/marketbar&amp;type=date&amp;legend=top-left&amp;theme=dark">
    <img src="https://api.star-history.com/chart?repos=ZAIQuQ/marketbar&amp;type=date&amp;legend=top-left" width="680" alt="MarketBar 在 GitHub 上的星标趋势">
  </picture>
</a>

[反馈问题](https://github.com/ZAIQuQ/marketbar/issues) · [MIT 许可](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)
