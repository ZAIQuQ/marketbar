# 行情与数据说明

美股报价来自 Yahoo Finance 的公开推送和备用快照。推送使用数据源给出的涨跌幅。备用快照在盘前和盘中使用前收盘价，盘后使用常规时段收盘价。应用优先采用数据源提供的交易时段，缺失时按纽约时间估算，节假日和提前收盘可能有误差。

现货和永续报价来自 OKX 公开的 `tickers` 频道。涨跌幅相对 24 小时前的价格。小数位数按最小报价单位确定，优先使用最近成功读取的精度。

启动时和运行期间约每分钟请求一次备用快照。旧报价不会覆盖新报价。同一时间的推送优先于快照。数据源可能延迟或中断。

信号格按每个品种分别显示。推送时间与本机接收时间相差不到 1 秒时为绿色，达到 1 秒时为黄色，达到 3 秒时为红色。这个时间差会受数据源和两端时钟影响。备用快照显示黄色。连续报价超过 4 秒未更新时转黄，达到 15 秒时转红。股票休市时显示灰色。

屏幕亮起时，固定的连续报价停更 4 秒后，应用会额外请求备用快照。如果快照确认推送落后，应用会尝试恢复推送。自动恢复最多每 30 秒触发一次。

自选、固定项、显示偏好和报价精度保存在本机。应用不再写入分钟线归档。菜单栏简称只影响显示，行情请求仍会把对应代码发送给数据源。应用不会主动把菜单栏显示的品种名称写入系统日志。

## 代码格式

美股直接输入股票代码。其他品种请按数据源的格式填写，例如现货用 `BTC-USDT`，永续用 `BTC-USDT-SWAP`。两者在菜单栏单独显示时都简写为 `BTC`，同时显示时分别标为 `BTC·S` 和 `BTC·P`。编辑自选时能看到完整列表，分享截图前请留意。

## 协议参考

Swift 解析器参考以下公开资料中的端点与字段定义，未引入第三方运行库：

- [yfinance WebSocket 实现](https://github.com/ranaroussi/yfinance/blob/main/yfinance/live.py)：`version=2` 连接、订阅格式、JSON 包裹的 base64 protobuf。
- [yfinance pricing.proto](https://github.com/ranaroussi/yfinance/blob/main/yfinance/pricing.proto)：字段编号与类型；时间字段为以毫秒计的 ZigZag `sint64`。
- [yahoo-live yaticker.proto](https://github.com/open-wallstreet/yahoo-live/blob/master/proto/yaticker.proto)：`marketHours` 枚举，0 为盘前、1 为常规、2 为盘后、3 为未细分的延长时段。
- [yfinance 图表实现](https://github.com/ranaroussi/yfinance/blob/main/yfinance/scrapers/history.py)：图表参数与盘前盘后数据获取。

这些资料描述公开接口的使用方式，不构成 Yahoo 的稳定协议承诺。代码许可与行情数据的使用权限分别适用，参见[第三方声明](../THIRD_PARTY_NOTICES.md)。
