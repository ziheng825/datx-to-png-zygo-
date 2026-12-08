# DATX to PNG

把支持的 ZYGO `.datx` 表面高度数据批量导出为白底黑框 PNG。每张图包含二维高度图、前角居中的三维图和共用的高度色标。适合离线查看和比较表面形貌，不需要安装 Mx。

## Windows 用户：下载后直接使用

1. 在本仓库 **Releases** 中下载 `datx-to-png-v1.0.0-windows-x64.zip`。不要选 GitHub 自动生成的 `Source code (zip)`，后者不含运行环境。
2. 完整解压，进入 `DATX` 文件夹，保留旁边的 `runtime` 文件夹。
3. 把一个 `.datx` 或整个数据文件夹拖到 `拖入导出图片.bat`；不想显示底部粗糙度和处理说明，可用 `拖入导出图片_无底部文字.bat`。也可以双击 BAT 选择文件夹。
4. 按提示选择色标范围（最低到最高、最大绝对值对称、99% 细节）和高度单位（自动、nm 或 µm）。
5. 结果保存在输入位置的 `DATX_PNG` 文件夹。输入目录会递归处理；已有同名结果会跳过，不修改输入文件。

## 从源码运行

本版免安装包在 Windows x64、Python 3.13 环境下制作。下面是 Windows PowerShell 示例；请把 `sample.datx` 替换为自己的文件或文件夹：

```powershell
py -3.13 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe datx_png.py --mx-800um --choose-scale "sample.datx"
```

非交互示例：不加底部文字，色标按最低到最高，Z 单位为纳米。

```powershell
.\.venv\Scripts\python.exe datx_png.py --mx-800um --scale-mode minmax --height-unit nm --no-footer "sample.datx"
```

运行 `python datx_png.py --help` 可查看全部参数。源码目录中的 BAT 调用系统 Python；使用虚拟环境时建议直接执行上述命令。

## 适用范围与结果解释

- 读取单个 `Data/Surface` 高度数据集，需支持的像素横向标定及 `NanoMeters` 高度单位。不是所有 DATX 变体都支持；800 µm 预设要求横向像素为正方形。
- 两个拖拽入口均使用去平面、800 µm 离线近似滤波和缺测点插值。`Sa`、`Sq`、`Sz` 根据处理后的表面计算，**含插值点**，不保证与 Mx 的结果一致。关闭底部文字仅影响显示。
- 色标参考 ZYGO 风格，并非官方调色表。绿色接近相对零高度，颜色过渡宽度按各测点有效高度的绝对值第 98 百分位调整。色标上下限和颜色过渡宽度是两项不同的设置；同色不一定表示不同图片上相同的绝对高度。
- 工具不附带实验数据、商业 Mx 软件或其授权文件。本项目为独立工具，与 ZYGO 无官方关联。
