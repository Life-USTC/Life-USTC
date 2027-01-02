# Life@USTC

为中国科大学生开发的非官方 iPhone 和 iPad 应用。[在 App Store 下载](https://apps.apple.com/us/app/life-ustc/id1660437438)

本科生和研究生都可以查看课表。本科生还可以查成绩、考试安排和作业。应用也提供校车时刻表和校园新闻订阅。

<p>
  <img src="./Docs/Assets/Screenshot-01.png" width="24%" alt="首页的常用功能和近期课程" />
  <img src="./Docs/Assets/Screenshot-02.png" width="24%" alt="按星期和节次显示的课表" />
  <img src="./Docs/Assets/Screenshot-03.png" width="24%" alt="考试时间、地点和倒计时" />
  <img src="./Docs/Assets/Screenshot-04.png" width="24%" alt="按学期排列的成绩单" />
</p>

## 在 Mac 上构建

安装 Xcode、XcodeGen 和 [go.mod](Packages/LifeCoreSDK/Mobile/go.mod) 指定的 Go 版本。在仓库根目录依次生成 Swift 绑定和 Xcode 工程。

```sh
scripts/prepare-core-sdk.sh
xcodegen --spec project.yml
open Life-USTC.xcodeproj
```

更新 Go 依赖后，重新运行第一条命令。要单独验证 Swift 绑定，运行 `swift test --package-path Packages/LifeCoreSDK`。
