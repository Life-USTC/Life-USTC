# Life@USTC

## 简介

Life@USTC 是一个非官方的应用，旨在帮助科大学生获取日常学业相关信息。

用户可在应用内方便查看课表、成绩、考试安排、作业安排等。

[App Store](https://apps.apple.com/us/app/life-ustc/id1660437438)

## 本地构建

在 macOS 上安装 Xcode、XcodeGen 和 `Packages/LifeCoreSDK/Mobile/go.mod`
指定的 Go 版本。首次生成项目或更新 Go 依赖后，先构建本仓库的 Swift 绑定。

```sh
scripts/prepare-core-sdk.sh
xcodegen --spec project.yml
```

生成的项目使用本地 `Packages/LifeCoreSDK`。其 Go 模块锁定 [Core SDK](https://github.com/Life-USTC/core-sdk) 版本，
构建脚本用该版本生成 XCFramework 和绑定测试 fixture。应用、测试和截图流程
均从源码构建绑定。运行 `swift test --package-path Packages/LifeCoreSDK`
可以验证 macOS 绑定。

## 截图

| <img src="./Docs/Assets/Screenshot-01.png" /> | <img src="./Docs/Assets/Screenshot-02.png" /> | <img src="./Docs/Assets/Screenshot-03.png" /> | <img src="./Docs/Assets/Screenshot-04.png" /> |
| --------------------------------------------- | --------------------------------------------- | --------------------------------------------- | --------------------------------------------- |

## 功能

- [x] 统一身份认证系统登录
- [x] 校车查询
- [x] RSS 消息源

### 本科生

- [x] 课表
- [x] 成绩
- [x] 考试
- [x] 作业

### 研究生

- [x] 课表

### TODO

- [ ] APN Push 消息推送
