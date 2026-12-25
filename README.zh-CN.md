# 西窗

**让 iOS 桌面有天气、日光和月光** · [English](README.md)

图标的影子和一道细细的亮边，跟着你选的那座城市的太阳和月亮慢慢移动。外面下雨，桌面也下雨；雨停了，玻璃上还留着水珠。刚装上时几乎察觉不到，用久了，看一眼桌面就知道今天是不是阴天。

名字出自李商隐的《夜雨寄北》：「何当共剪西窗烛，却话巴山夜雨时。」

<p align="center">
  <img src="docs/screenshots/day-zh.png" width="32%" alt="白天的设置页">
  <img src="docs/screenshots/night-zh.png" width="32%" alt="夜里的设置页">
</p>
<p align="center">
  <img src="docs/screenshots/icon-zh.png" width="80%" alt="西窗的图标在不同时间和天气里的样子">
</p>

适用于 **roothide** 越狱。为 iOS 17 编写，**只在 iOS 17.3.1（iPhone 15 Pro Max）上测试过**，其他版本和机型可能不可用。界面有中文和英文，默认跟随系统。

## 功能

**光影**
- 影子和亮边的方向、长短由太阳和月亮的真实位置算出，晴天、多云、阴天各不相同。
- 影子深浅可调；可以把光影固定在某个时刻；日出日落时可以加一片暖光（默认关闭）。
- 天黑后自动调暗桌面，程度可调。
- 西窗自己的图标像文件夹一样透出壁纸，光影跟着变化。

**天气**
- 雨、雪、雾、雷雨跟随所选城市的真实天气。小雨、中雨、大雨各有各的样子。
- 雨后留下水珠，会慢慢变干，也可以用手指擦掉。停留多久可以选。
- 每一种都能单独关闭，也可以不跟随天气。

**预览**
- 在一个小桌面上看各种天气，拖动时间轴看从早到晚的光。

## 使用前请了解

- **光敏提示**：雷雨天气包含短暂的亮度变化，光敏患者可在「关于」中关闭。系统的「调暗闪烁灯光」打开时会自动关闭。
- **耗电**：光影变化很慢，隔一阵才更新一次。雨、雪、雾这类会动的天气明显更耗电，在 iPhone 15 Pro Max 上实测，停在桌面时比阴天多 100～200 mA。只在看着桌面时才动，低电量模式下默认暂停。
- 如果装了图标主题，西窗的图标可能显示不正常。

## 隐私

不收集任何信息，也没有自己的服务器。
- 城市可以从系统「天气」App 的收藏里选，也可以点「用我现在的位置」。只有点了才定位一次，坐标取整到约一公里后保存在手机上；查地名时会把取整后的坐标发给 Apple。不点就不使用定位，也不会在后台定位。
- 天气由系统的 Apple 天气服务提供，请求时会把所选城市的坐标发给 Apple；缺少时区时，也会用 Apple 的服务查询该城市的时区。
- 只有点「检查更新」时才会访问 GitHub。
- 「复制问题信息」包含版本、机型和设置，不含城市。

## 安装

在 Sileo 或 Zebra 添加软件源 `https://oryanfang.github.io/repo/`，安装 **西窗**。也可以在 [Releases](https://github.com/oryanfang/xrxichuang/releases) 下载 `.deb`。

只支持 roothide（包架构 `iphoneos-arm64e`）。自己构建见 [BUILDING.md](BUILDING.md)。

## 支持作者

西窗免费使用。如果你喜欢它，可以用微信扫码请作者喝杯咖啡（手机上可以长按保存图片，再用微信扫一扫从相册识别）。给仓库点个 Star 也是很大的支持。

<p align="center"><img src="docs/wechat-reward.jpg" width="240" alt="微信赞赏码"></p>

## 致谢

- 天气数据来自 [Apple Weather](https://weatherkit.apple.com/legal-attribution.html)。
- 太阳和月亮的位置移植自 [SunCalc](https://github.com/mourner/suncalc)（BSD-2-Clause）。
- 水珠的画法参考了 [Codrops RainEffect](https://github.com/codrops/RainEffect) 和 [raindrop-fx](https://github.com/SardineFish/raindrop-fx)（MIT）。
- 字体取自[思源宋体](https://github.com/adobe-fonts/source-han-serif)（SIL OFL 1.1），子集改名为 XiChuangSerif。

第三方许可全文见 [THIRD_PARTY.md](App/Resources/THIRD_PARTY.md)。

## 许可

采用 [PolyForm Noncommercial License 1.0.0](LICENSE)：个人学习、研究等非商业用途免费使用，禁止商业用途。第三方部分按各自的许可。
