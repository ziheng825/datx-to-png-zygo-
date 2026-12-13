# DATX Studio

Windows 桌面版 ZYGO DATX 表面形貌批量导出工具。界面使用 Flutter，HDF5 读取、滤波和绘图由随程序打包的 Python 后端完成。

## 适用范围

**目前仅适用于平面样品。球面、非球面、自由曲面等曲率表面尚未适配。** 当前处理流程会拟合并去除一个平面，不会按样品的理论曲率进行面形校正，因此不能直接用于曲面样品的面形、粗糙度或去除机理评价。

**目前仅支持高斯滤波。** 当前实现对应 Gaussian Spline Fixed 的离线近似，中值滤波、低通滤波、小波滤波及其他滤波类型尚未适配。

## Windows 用户

在仓库的 **Releases** 页面下载最新的 Windows x64 免安装 ZIP，完整解压后运行 `DATX Studio.exe`。不要只复制 EXE，旁边由发布包提供的 `data` 和 `backend` 目录必须保留。

## 功能

- 选择多个 `.datx` 文件或包含 DATX 的文件夹
- 单独选择 PNG 输出目录
- 去除形状、高通开关、自定义截止波长、缺测填充
- 界面显示与常用 Mx 设置对应的去除形状、高斯样条固定、截止波长和内部/外部缺测填充
- 可交互三维预览：左键拖动旋转、滚轮缩放、重置视角
- 三维预览使用高分辨率轻量网格，拖动时自动降低细节保证流畅
- 三维预览精度可选标准、高清和超清，默认高清
- 三维高度比例可调，默认 55%，避免深坑造成过度放大
- Zygo、C1、Viridis、Turbo、RdBu、Coolwarm、灰度和地形配色
- 标准配色同样突出零附近主体高度，深坑和尖峰仍保留在完整色标范围内
- 最低到最高、正负最大值、99% 细节和自定义固定色标
- 自动、nm、µm 高度单位
- 页脚开关、覆盖策略、实时进度、日志和结果预览

## 开发运行

```powershell
flutter pub get
flutter run -d windows
```

源码运行时需要把便携 Python 运行时放到 `backend/runtime`，其中应包含 `python.exe`、依赖库和 Tcl/Tk。
源码仓库不会提交 `backend/runtime`、`build` 或 `dist`。

## 构建

完整构建会执行静态分析、Flutter 测试、后端端到端测试和 Windows Release 编译：

```powershell
.\tool\build_release.ps1 -Version 1.3.0
```

如果 Release 已编译，只需重新打包：

```powershell
.\tool\package_release.ps1 -Version 1.3.0
```

产物位于 `dist`。ZIP 内必须保留 `data` 和 `backend` 两个目录，不能只复制 EXE。

## 结果边界

800 µm 高通滤波是离线近似，不是 ZYGO Mx 官方算法。工具生成的 Sa、Sq、Sz 包含插值点，正式论文数据仍应以相同设置的 Mx 结果为准。本项目不包含实验数据、商业 Mx 软件或授权文件。
