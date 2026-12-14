# Life@USTC

Life@USTC 是面向中国科学技术大学学生的非官方 iPhone 和 iPad 应用。
[App Store 下载](https://apps.apple.com/us/app/life-ustc/id1660437438)

## 从哪里开始

以下说明对应本仓库的源码版本。App Store 上的版本可能有所不同。

| 想做什么 | 在欢迎页选择 | 接下来 |
| --- | --- | --- |
| 查课程、校车或活动 | 暂不登录，先浏览 | 在「校园」打开「课程目录」或「校车时间表」，在「活动」浏览校园活动。 |
| 管理教学班订阅和待办 | 登录 | 使用 Life@USTC 账号，在「工作台」管理订阅和待办，在「日历」查看课程与考试。订阅教学班不会改变学校的选课结果。 |
| 导入学校课表 | 连接教务服务 | 选择「学生类别」并通过学校统一身份认证。支持本科生和研究生课表，本科生还可查看成绩、考试和 Blackboard 作业。 |

登录 Life@USTC 后，课表和考试以订阅的教学班为准。未登录时可从教务系统导入本地课表。
在「校园」中打开「通知」可阅读 RSS 订阅。应用暂不支持 APNs 消息推送。

开发前可查阅[功能与验证指南](Docs/features.md)和[课程与教学班的界面规范](Docs/catalog-identity.md)。
[服务端能力对照表](Docs/server-capabilities.json)列出了各项功能的代码入口和对应的服务端版本。

## 本地构建

在 macOS 上安装 Xcode、XcodeGen 和 `Packages/LifeClientCore/Mobile/go.mod`
指定的 Go 版本。首次生成项目或更新 Go 依赖后，先构建本仓库的 Swift 绑定。

```sh
scripts/prepare-client-core.sh
xcodegen --spec project.yml
```

生成的项目使用本地 `Packages/LifeClientCore`。其 Go 模块锁定共用库版本，
构建脚本用该版本生成 XCFramework 和绑定测试 fixture。应用、测试和截图流程
均从源码构建绑定。运行 `swift test --package-path Packages/LifeClientCore`
可以验证 macOS 绑定。

如需一次完成绑定构建、项目生成和 Debug 编译，可在仓库根目录运行
`scripts/build.sh`。脚本会在检测到 `xcode-build-server` 时生成编辑器配置，
在检测到 `xcbeautify` 时格式化构建日志。两者都可以省略。

### 在 Linux 或 macOS 上运行基础测试

在仓库根目录运行以下命令即可检查 Go 适配层和构建脚本，无需安装 Xcode。
首次运行或更新 Go 依赖后，先用 `--fixtures-only` 生成测试数据。Go 的
`-race` 检查需要启用 cgo 并安装 C 编译器。

```sh
export GOCACHE="$PWD/Packages/LifeClientCore/.build/go-cache"
export GOMODCACHE="$PWD/Packages/LifeClientCore/.build/go-mod-cache"
scripts/prepare-client-core.sh --fixtures-only
go -C Packages/LifeClientCore/Mobile test -race -count=1 ./...
go -C Packages/LifeClientCore/Mobile vet ./...
python3 -B -m unittest discover -s scripts/tests -p 'test_*.py'
```

Swift 绑定和模拟器测试仍需在 macOS 上按上面的步骤构建 XCFramework。

## 截图

| <img src="./Docs/Assets/Screenshot-01.png" /> | <img src="./Docs/Assets/Screenshot-02.png" /> | <img src="./Docs/Assets/Screenshot-03.png" /> | <img src="./Docs/Assets/Screenshot-04.png" /> |
| --------------------------------------------- | --------------------------------------------- | --------------------------------------------- | --------------------------------------------- |
