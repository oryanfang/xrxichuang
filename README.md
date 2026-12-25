# 西窗

**Weather, sunlight and moonlight on your iOS home screen** · [简体中文](README.zh-CN.md)

Icon shadows and a thin bright edge slowly follow the sun and moon of a city you choose. When it rains outside, it rains on your home screen, and droplets stay on the glass after the rain stops. At first you will barely notice it. After a while, one look at the home screen tells you whether the day is overcast.

西窗 (Xi Chuang) means "west window". It comes from a poem Li Shangyin wrote on a rainy night over a thousand years ago, hoping to one day sit by the west window with someone he missed and talk about that night.

<p align="center">
  <img src="docs/screenshots/day.png" width="32%" alt="Settings by day">
  <img src="docs/screenshots/night.png" width="32%" alt="Settings at night">
</p>
<p align="center">
  <img src="docs/screenshots/icon.png" width="80%" alt="The 西窗 icon at different times and in different weather">
</p>

For **roothide** jailbreaks. Made for iOS 17 and **only tested on iOS 17.3.1 (iPhone 15 Pro Max)**; other versions and models may not work. The app is in Chinese and English and follows the system language by default.

## Features

**Light**
- The direction and length of shadows and bright edges are calculated from the real position of the sun and moon, and look different in clear, partly cloudy and overcast weather.
- Adjust how dark the shadows are, hold the light at a fixed time, or add warm light around sunrise and sunset (off by default).
- The home screen dims after dark, by an amount you choose.
- The 西窗 icon shows your wallpaper through it, like a folder, and its light changes too.

**Weather**
- Rain, snow, fog and thunderstorms follow the real weather in your city. Light, moderate and heavy rain each look different.
- Droplets stay after rain, dry slowly, and can be wiped away with a finger. You choose how long they last.
- Every effect can be turned off, and so can following the weather.

**Preview**
- See each kind of weather on a small home screen, and drag the timeline to watch the light from morning to night.

## Before you install

- **Photosensitivity**: thunderstorms include brief changes in brightness. You can turn this off in About. It is turned off automatically when the system's Dim Flashing Lights setting is on.
- **Battery**: light and shadow change slowly and update only now and then. Moving weather such as rain, snow and fog uses noticeably more: 100–200 mA above overcast on an iPhone 15 Pro Max while the home screen is showing. It only moves while you are looking at the home screen, and pauses in Low Power Mode by default.
- If you use an icon theme, the 西窗 icon may not display correctly.

## Privacy

Nothing is collected, and there is no server of its own.
- You pick a city saved in the system Weather app, or tap Use My Current Location. It locates you once, only when you tap. The coordinates are rounded to about 1 km and kept on the phone; the rounded coordinates are sent to Apple to look up the place name. If you never tap it, location is not used, and it is never used in the background.
- Weather comes from Apple's weather service on the device, which receives the coordinates of the chosen city. If the time zone is missing, it is looked up through Apple as well.
- GitHub is contacted only when you tap Check for updates.
- Copy diagnostic info includes the version, model and settings, not your city.

## Install

Add the repo `https://oryanfang.github.io/repo/` in Sileo or Zebra and install **西窗**. You can also download the `.deb` from [Releases](https://github.com/oryanfang/xrxichuang/releases).

roothide only (package architecture `iphoneos-arm64e`). To build it yourself, see [BUILDING.md](BUILDING.md).

## Support

西窗 is free. If you like it, you can buy the author a coffee with WeChat, or give the repository a star.

<p align="center"><img src="docs/wechat-reward.jpg" width="240" alt="WeChat reward code"></p>

## Credits

- Weather data from [Apple Weather](https://weatherkit.apple.com/legal-attribution.html).
- Sun and moon positions are ported from [SunCalc](https://github.com/mourner/suncalc) (BSD-2-Clause).
- The droplets were informed by [Codrops RainEffect](https://github.com/codrops/RainEffect) and [raindrop-fx](https://github.com/SardineFish/raindrop-fx) (MIT).
- The typeface is a renamed subset of [Source Han Serif](https://github.com/adobe-fonts/source-han-serif) (SIL OFL 1.1).

Full third-party licenses are in [THIRD_PARTY.md](App/Resources/THIRD_PARTY.md).

## License

Licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE): free for personal study, research and other noncommercial use; commercial use is not allowed. Third-party parts keep their own licenses.
