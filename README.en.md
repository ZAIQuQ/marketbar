<p align="center"><img src="Resources/AppIcon.svg" width="64" height="64" alt=""></p>
<h1 align="center">MarketBar</h1>
<p align="center"><a href="README.md" lang="zh-CN">简体中文</a> · <strong>English</strong></p>

MarketBar shows live prices in the Mac menu bar. Click it to see your full watchlist, percentage changes and quote times. The interface is in Simplified Chinese.

## Watchlist

Click **编辑自选** to edit up to 12 symbols separated by spaces or commas. Use the pin beside each row to show or hide that price in the menu bar.

| Input | Instrument | Menu label |
| --- | --- | --- |
| `AMD` | US stock | AMD |
| `BTC-USDT` or `BTCUSDT` | Spot | BTC |
| `BTW-USDT-SWAP` or `BTWUSDT` | Perpetual | BTW |
| `SOXL-USDT-SWAP` or `SOXLUSDT` | Perpetual | SOXL |

When labels collide, spot prices get a `·S` suffix and perpetuals get `·P`. Stock symbols stay unchanged. A count such as `+2` means two additional prices are available in the popover. The editor shows full identifiers.

`◌` indicates a disconnected feed, `≈` a snapshot and `旧` a quote older than 60 seconds. See [data sources](docs/DATA_SOURCES.md).

## Install from source

On macOS 13 or later with Swift 5.9 or newer, run these commands from the repository root.

```sh
bash scripts/check.sh
bash scripts/install.sh
```

The installer launches `~/Applications/MarketBar.app` with your existing watchlist and pins. Previous history files stay on disk. Run `bash scripts/build-app.sh` to build without installing.

## Star History

<a href="https://www.star-history.com/#ZAIQuQ/marketbar&amp;Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=ZAIQuQ/marketbar&amp;type=date&amp;legend=top-left&amp;theme=dark">
    <img src="https://api.star-history.com/chart?repos=ZAIQuQ/marketbar&amp;type=date&amp;legend=top-left" width="680" alt="GitHub star history for MarketBar">
  </picture>
</a>

[Report an issue](https://github.com/ZAIQuQ/marketbar/issues) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
