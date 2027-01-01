# Life@USTC

## 简介

Life@USTC 是面向中国科学技术大学学生的非官方应用，可查看课表、成绩、考试和作业安排。

[App Store](https://apps.apple.com/us/app/life-ustc/id1660437438)

## 本地构建

在 macOS 上安装 Xcode、XcodeGen 和 `Packages/LifeCoreSDK/Mobile/go.mod`
指定的 Go 版本。首次生成项目或更新 Go 依赖后，先构建本仓库的 Swift 绑定。

```sh
scripts/prepare-core-sdk.sh
xcodegen --spec project.yml
```

生成的项目使用本地 `Packages/LifeCoreSDK`。Go 模块锁定 [Core SDK](https://github.com/Life-USTC/core-sdk) 版本，构建脚本据此生成 XCFramework 和绑定测试数据。应用、测试和截图流程均从源码构建绑定。运行 `swift test --package-path Packages/LifeCoreSDK` 可验证 macOS 绑定。

## 截图

| <img src="./Docs/Assets/Screenshot-01.png" /> | <img src="./Docs/Assets/Screenshot-02.png" /> | <img src="./Docs/Assets/Screenshot-03.png" /> | <img src="./Docs/Assets/Screenshot-04.png" /> |
| --------------------------------------------- | --------------------------------------------- | --------------------------------------------- | --------------------------------------------- |

## 功能

- [x] 统一身份认证系统登录
- [x] 校车查询
- [x] RSS 订阅阅读

### 本科生

- [x] 课表
- [x] 成绩
- [x] 考试
- [x] 作业

### 研究生

- [x] 课表

<a name="todo"></a>

### 计划功能

- [ ] APNs 通知推送
