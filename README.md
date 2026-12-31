<p align="center"><img src="Resources/AppIcon.svg" width="64" height="64" alt=""></p>
<h1 align="center">MarketBar</h1>
<p align="center"><strong>简体中文</strong> · <a href="README.en.md" lang="en">English</a></p>

MarketBar 在 Mac 菜单栏显示自选价格。点开可查看全部报价、涨跌幅和更新时间。

## 设置自选

点「编辑自选」，用空格或逗号分隔代码，最多保存 12 个。点击每行左侧的图钉，选择要在菜单栏显示的品种。取消固定后，报价仍在自选列表里。

例如，输入 `AAPL, MSFT, NVDA`，保存后点击图钉，就能把选中的股票放到菜单栏。其他品种的代码格式见[行情来源与时段](docs/DATA_SOURCES.md)。

菜单栏会缩短较长的品种名称。同名时会加上类别后缀，股票保留原代码。空间不足时，`+2` 表示还有两个品种可在列表中查看。只有编辑自选时才会显示完整代码。

点开菜单栏，在自选列表中查看每个品种的信号格。绿色表示推送及时，黄色表示更新变慢或正在使用快照，红色表示连接中断或报价明显滞后，灰色表示休市或暂无可用数据。把指针停在信号格上可以查看原因。

自选列表和显示偏好保存在本机，获取报价时会向相应的数据源发送品种代码。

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
