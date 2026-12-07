# 测试用 ICC profile 的来源与许可

本目录下的 profile **仅作为测试夹具**，不作为色彩管理数据使用。
下面逐个列出**来源**与 profile 文件内 `cprt`/`desc` 字段的**原始声明**（可用
`moon run cmd/main -- parse <文件>` 复现，或见下表引文），以便任何使用方判断许可状况。

| 文件 | 来源 | 文件内 `cprt` / `desc` 声明 |
|------|------|------------------------------|
| `srgb.icc` | `C:\Windows\System32\spool\drivers\color\sRGB Color Space Profile.icm` | `desc`＝"sRGB IEC61966-2.1"；`cprt`＝**"Copyright (c) 1998 Hewlett-Packard Company"** |
| `display.icc` | 同上目录，由本机显示器的校色软件生成 | `cprt`＝"No copyright. Created with DisplayCAL 3.8.9.3 and ArgyllCMS 2.1.2"（**未主张版权**） |
| `cmyk_printer.icc` | 同上目录的打印机 profile（v2.0，CMYK，PCS 为 Lab） | `desc`＝"Agfa : Swop Standard"；`cprt`＝**"Copyright (c) 2000 Microsoft Corporation"** |
| `test4.icc` | [Little-CMS](https://github.com/mm2/Little-CMS) 仓库 `testbed/test4.icc`，**pin 至 commit `3b7adc1a6cbd1001df6bf12612a5daaac790fa97`**（`master` 分支；该文件最后一次变更为 2011-05-26，此后内容未变） | Little-CMS 以 **MIT 许可**发布（声明全文见本文件末尾）；profile 自带 `desc`＝"Test profile, not suitable for real use" |
| `xyz_lut.icc` | 本仓库合成，生成脚本 `tools/gen_xyz_lut_profile.py` | 本仓库自有产物，**无第三方版权** |
| `synth_srgb.icc` | 本仓库合成，生成脚本 `tools/gen_matrix_trc_profile.py` | 本仓库自有产物，**无第三方版权**（标准 sRGB 原色与 TRC 公式，未复制任何第三方 profile 数据） |
| `synth_cmyk.icc` | 本仓库合成，生成脚本 `tools/gen_cmyk_lut_profile.py` | 本仓库自有产物，**无第三方版权**（解析式油墨模型，`mft2` A2B0/B2A0） |
| `named_lab.icc` | 本仓库合成，生成脚本 `tools/gen_named_profile.py` | 本仓库自有产物，**无第三方版权**（`nmcl` 类，PCS 为 `Lab `） |
| `named_xyz.icc` | 同上 | 同上（PCS 为 `XYZ `，与 `named_lab.icc` 同一组色名与设备坐标） |

> **关于三个带第三方版权的文件（`srgb.icc` / `display.icc` / `cmyk_printer.icc`）**：
> 它们随 Windows 驱动/ICC 生态分发，此处仅作为**测试输入**（读取，不修改、不再分发派生作品），
> 版权与许可归各自权利人所有；本项目**不对这些文件主张任何权利**。
> 如需完全避免第三方资源，可改用 `tools/gen_*` 生成的合成 profile 替换（代价是失去真实 profile 的覆盖）。

## Windows 来源文件的再分发许可说明（重要）

三个来自 Windows 系统的 profile（`srgb.icc`、`display.icc`、`cmyk_printer.icc`）
**在再分发许可上是有瑕疵的，本节如实说明**：

| 文件 | 文件内 `cprt` 声明 | 再分发状况 |
|---|---|---|
| `srgb.icc` | "Copyright (c) 1998 Hewlett-Packard Company" | **未找到 HP 或 Microsoft 就该文件发布的、允许在本项目 Apache-2.0 仓库内再分发的明文许可**。它的分发依附于 Windows / ICC 生态，不是独立授权的开源素材。 |
| `display.icc` | "No copyright. Created with DisplayCAL 3.8.9.3 and ArgyllCMS 2.1.2" | 文件明确**未主张版权**（"No copyright"），再分发风险最低；但它由本机校色软件生成，其生成工具（DisplayCAL / ArgyllCMS）的许可不约束**输出产物**。 |
| `cmyk_printer.icc` | "Copyright (c) 2000 Microsoft Corporation" | **未找到 Microsoft 就该文件发布的、允许在第三方仓库再分发的明文许可**。 |

**结论与处置**：

1. 本项目对这些文件**只做读取，不修改、不再分发其派生作品**，且**不对其主张任何权利**；
2. 它们是「测试夹具」，不是项目的交付内容；即使移除，项目功能与测试的主体（合成 profile +
   Little-CMS 的 MIT 授权 `test4.icc`）仍然成立；
3. **若要彻底消除该许可瑕疵**，执行下列命令即可用合成夹具替换（会失去真实 Windows profile 的覆盖，
   但替代样本由本仓库脚本从公开定义重算，不含第三方数据）：

   ```bash
   # 1) 生成等价的 matrix/TRC 样本（标准 sRGB 原色 + 1024 项 TRC）
   python tools/gen_matrix_trc_profile.py    # -> testdata/synth_srgb.icc

   # 2) 生成 CMYK LUT 样本（解析式油墨模型，mft2 A2B0/B2A0）
   python tools/gen_cmyk_lut_profile.py      # -> testdata/synth_cmyk.icc

   # 3) 列出当前依赖这三个 Windows 文件的测试，逐个改写为合成夹具
   grep -rn "srgb.icc\|display.icc\|cmyk_printer.icc" --include=*.mbt .
   ```

   2026-12-07 在仓库根目录执行上述命令，命中位置（按文件归并）为：

   | 测试文件 | 依赖的文件 |
   |---|---|
   | `conformance_wbtest.mbt` | `srgb.icc`、`display.icc`、`cmyk_printer.icc`（设备类矩阵） |
   | `clut_wbtest.mbt` | `cmyk_printer.icc`、`srgb.icc` |
   | `cross_link_wbtest.mbt`、`cross_link_golden_wbtest.mbt` | `srgb.icc`、`cmyk_printer.icc` |
   | `gamut_device_wbtest.mbt` | `srgb.icc`、`display.icc`、`cmyk_printer.icc` |
   | `header_wbtest.mbt` | `srgb.icc`、`display.icc`、`cmyk_printer.icc` |
   | `intent_wbtest.mbt` | `srgb.icc`、`cmyk_printer.icc` |
   | `link_wbtest.mbt`、`link_golden_wbtest.mbt` | `srgb.icc`、`display.icc`、`cmyk_printer.icc` |
   | `named_color_wbtest.mbt` | `srgb.icc`（负例：无 `ncl2`） |
   | `proofing_wbtest.mbt` | `srgb.icc`、`display.icc`、`cmyk_printer.icc` |
   | `transform_wbtest.mbt` | `srgb.icc`、`display.icc`、`cmyk_printer.icc` |

   迁移时应按此表逐文件替换：matrix/TRC 用途改用 `synth_srgb.icc`，CMYK LUT 用途改用
   `synth_cmyk.icc`（真实 v4 LUT 仍保留 MIT 的 `test4.icc`），并同步更新
   `CONFORMANCE.md` 中引用这些样本的数字。`display.icc` 的文件内声明为
   "No copyright"，替换优先级低于 `srgb.icc` / `cmyk_printer.icc`。

4. **若后续要求完全无第三方素材**，应优先做第 3 条，而不是给这三个文件补一个不存在的许可证声明。

## 为什么需要 `test4.icc`

本机（以及 Windows 自带的驱动目录）里的 LUT 型 profile **全部是 ICC v2**（`mft1`/`mft2`）。
ICC v4 的 `mAB `（`lutAToBType`）与 `mBA `（`lutBToAType`）**没有样本就无法建立判据**，
所以引入了 Little-CMS 测试套件里这个 v4.2 的 profile：

- 设备色空间 `RGB `，PCS 为 `Lab `，设备类别 `spac`；
- `A2B0`（17³ CLUT）、`A2B1`（2³ CLUT + 参数曲线 + 矩阵）、
  `B2A0`（17³ CLUT）、`B2A1`（2³ CLUT + 矩阵 + 参数曲线）**四个 tag 都是 v4 类型**。

它覆盖了实现里最容易出错的两处：

1. `mAB `/`mBA ` 的**矩阵段没有类型签名头**（偏移直接指向 9 个 `s15Fixed16`）；
2. 内嵌曲线段**没有长度字段**（类型签名后的 4 字节是保留位），
   段长度只能按类型从内容推算，且 `para` 类型有 1/3/4/5/7 个参数五种形态。

## MIT 许可声明（Little-CMS）

```
MIT License

Copyright (c) 2023 Marti Maria Saguer

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject
to the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```
