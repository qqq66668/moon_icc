#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成合成的 CMYK LUT profile（**不复制任何第三方 profile 数据**）。

用途：为 `testdata/README.md` 的许可整改路径提供真正可执行的替代样本。
`cmyk_printer.icc` 来自 Windows 驱动目录，文件内声明 Microsoft 版权、
未找到允许再分发的明文许可；本脚本用一个公开的解析式油墨模型从零生成
`mft2`（lut16Type）LUT，因此产物是本仓库自有数据，不含第三方版权。

模型（仅用于测试夹具，不是印刷标准）：

- 设备 CMYK → 线性 sRGB：`R=(1-C)(1-K)`、`G=(1-M)(1-K)`、`B=(1-Y)(1-K)`；
- 线性 sRGB → XYZ(D50)：标准 sRGB 原色矩阵（Bradford 适应到 D50）；
- XYZ → Lab：CIE Lab，D50 白点；
- 逆方向：Lab → XYZ → 线性 RGB → CMYK（上述模型的解析逆）。

产出：

- ICC v2.0、设备类 `prtr`、色空间 `CMYK`、PCS `Lab `；
- `A2B0`（4→3，3³ 网格）与 `B2A0`（3→4，9³ 网格），均为 `mft2`；
- `desc` / `cprt` / `wtpt` / `bkpt` 齐备。

用法：
    python tools/gen_cmyk_lut_profile.py

输出：
    testdata/synth_cmyk.icc
"""
import math
import os
import struct
import sys

sys.stdout.reconfigure(encoding="utf-8")

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "testdata", "synth_cmyk.icc")

D50 = (0.9642, 1.0, 0.8249)
# 标准 sRGB 原色经 Bradford 适应到 D50 的矩阵（行主序），与
# tools/gen_matrix_trc_profile.py 的计算结果一致。
M_RGB_TO_XYZ = (
    (0.4360879, 0.3850768, 0.1430352),
    (0.2225105, 0.7168863, 0.0606032),
    (0.0139260, 0.0970796, 0.7138944),
)


def mat_inv(m):
    det = (
        m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1])
        - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
        + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
    )
    return (
        (
            (m[1][1] * m[2][2] - m[1][2] * m[2][1]) / det,
            (m[0][2] * m[2][1] - m[0][1] * m[2][2]) / det,
            (m[0][1] * m[1][2] - m[0][2] * m[1][1]) / det,
        ),
        (
            (m[1][2] * m[2][0] - m[1][0] * m[2][2]) / det,
            (m[0][0] * m[2][2] - m[0][2] * m[2][0]) / det,
            (m[0][2] * m[1][0] - m[0][0] * m[1][2]) / det,
        ),
        (
            (m[1][0] * m[2][1] - m[1][1] * m[2][0]) / det,
            (m[0][1] * m[2][0] - m[0][0] * m[2][1]) / det,
            (m[0][0] * m[1][1] - m[0][1] * m[1][0]) / det,
        ),
    )


M_XYZ_TO_RGB = mat_inv(M_RGB_TO_XYZ)
LAB_MAX_V2 = 65280.0  # v2 Lab 的满量程 0xFF00


def sf16(x):
    return struct.pack(">i", int(round(x * 65536.0)))


def xyz_tag(x, y, z):
    return b"XYZ " + b"\0\0\0\0" + sf16(x) + sf16(y) + sf16(z)


def text_tag(text):
    raw = text.encode("ascii") + b"\0"
    payload = b"text" + b"\0\0\0\0" + raw
    return payload + b"\0" * ((4 - len(payload) % 4) % 4)


def desc_tag(text):
    raw = text.encode("ascii") + b"\0"
    payload = bytearray()
    payload += b"desc" + b"\0\0\0\0"
    payload += struct.pack(">I", len(raw))
    payload += raw
    payload += struct.pack(">II", 0, 0)
    payload += struct.pack(">HB", 0, 0)
    payload += b"\0" * 67
    payload += b"\0" * ((4 - len(payload) % 4) % 4)
    return bytes(payload)


def clamp01(v):
    return 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)


def cmyk_to_lab(c, m, y, k):
    r = (1.0 - c) * (1.0 - k)
    g = (1.0 - m) * (1.0 - k)
    b = (1.0 - y) * (1.0 - k)
    x = M_RGB_TO_XYZ[0][0] * r + M_RGB_TO_XYZ[0][1] * g + M_RGB_TO_XYZ[0][2] * b
    yy = M_RGB_TO_XYZ[1][0] * r + M_RGB_TO_XYZ[1][1] * g + M_RGB_TO_XYZ[1][2] * b
    z = M_RGB_TO_XYZ[2][0] * r + M_RGB_TO_XYZ[2][1] * g + M_RGB_TO_XYZ[2][2] * b
    eps = 216.0 / 24389.0
    kappa = 24389.0 / 27.0
    xr, yr, zr = x / D50[0], yy / D50[1], z / D50[2]

    def f(t):
        return t ** (1.0 / 3.0) if t > eps else (kappa * t + 16.0) / 116.0

    fx, fy, fz = f(xr), f(yr), f(zr)
    return 116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz)


def lab_to_cmyk(l, a, b):
    fy = (l + 16.0) / 116.0
    fx = fy + a / 500.0
    fz = fy - b / 200.0
    eps = 216.0 / 24389.0
    kappa = 24389.0 / 27.0

    def finv(t):
        t3 = t ** 3
        return t3 if t3 > eps else (116.0 * t - 16.0) / kappa

    x = finv(fx) * D50[0]
    yy = finv(fy) * D50[1]
    z = finv(fz) * D50[2]
    r = clamp01(M_XYZ_TO_RGB[0][0] * x + M_XYZ_TO_RGB[0][1] * yy + M_XYZ_TO_RGB[0][2] * z)
    g = clamp01(M_XYZ_TO_RGB[1][0] * x + M_XYZ_TO_RGB[1][1] * yy + M_XYZ_TO_RGB[1][2] * z)
    bb = clamp01(M_XYZ_TO_RGB[2][0] * x + M_XYZ_TO_RGB[2][1] * yy + M_XYZ_TO_RGB[2][2] * z)
    k = 1.0 - max(r, g, bb)
    if k >= 1.0 - 1e-9:
        return 0.0, 0.0, 0.0, 1.0
    denom = 1.0 - k
    c = clamp01((1.0 - r - k) / denom)
    m = clamp01((1.0 - g - k) / denom)
    y = clamp01((1.0 - bb - k) / denom)
    return c, m, y, k


def encode_lab(l, a, b):
    return (
        max(0, min(65535, int(round(l / 100.0 * LAB_MAX_V2)))),
        max(0, min(65535, int(round((a + 128.0) / 255.0 * LAB_MAX_V2)))),
        max(0, min(65535, int(round((b + 128.0) / 255.0 * LAB_MAX_V2)))),
    )


def build_mft2(input_channels, output_channels, grid, clut_nodes):
    body = bytearray()
    body += b"mft2" + b"\0\0\0\0"
    body += struct.pack(">BBBB", input_channels, output_channels, grid, 0)
    body += b"".join(sf16(v) for v in (1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0))
    body += struct.pack(">HH", 2, 2)  # 输入/输出表各 2 项
    for _ in range(input_channels):
        body += struct.pack(">HH", 0, 65535)
    expected = (grid ** input_channels) * output_channels
    assert len(clut_nodes) * output_channels == expected, (
        len(clut_nodes) * output_channels,
        expected,
    )
    for node in clut_nodes:
        body += b"".join(struct.pack(">H", v) for v in node)
    for _ in range(output_channels):
        body += struct.pack(">HH", 0, 65535)
    return bytes(body)


def build_a2b0(grid=3):
    nodes = []
    for ci in range(grid):
        for mi in range(grid):
            for yi in range(grid):
                for ki in range(grid):
                    c = ci / (grid - 1)
                    m = mi / (grid - 1)
                    y = yi / (grid - 1)
                    k = ki / (grid - 1)
                    nodes.append(encode_lab(*cmyk_to_lab(c, m, y, k)))
    return build_mft2(4, 3, grid, nodes)


def build_b2a0(grid=9):
    nodes = []
    for li in range(grid):
        for ai in range(grid):
            for bi in range(grid):
                l = 100.0 * li / (grid - 1)
                a = -128.0 + 255.0 * ai / (grid - 1)
                b = -128.0 + 255.0 * bi / (grid - 1)
                c, m, y, k = lab_to_cmyk(l, a, b)
                nodes.append(tuple(int(round(v * 65535.0)) for v in (c, m, y, k)))
    return build_mft2(3, 4, grid, nodes)


def build():
    tag_data = [
        (b"desc", desc_tag("Synthetic CMYK LUT profile generated by moon_icc tools")),
        (b"cprt", text_tag("Public domain test profile generated by moon_icc tools")),
        (b"wtpt", xyz_tag(*D50)),
        (b"bkpt", xyz_tag(0.0, 0.0, 0.0)),
        (b"A2B0", build_a2b0()),
        (b"B2A0", build_b2a0()),
    ]
    tag_data.sort(key=lambda item: item[0])

    n = len(tag_data)
    offset = 132 + n * 12
    entries = b""
    blob = b""
    for sig, data in tag_data:
        entries += sig + struct.pack(">II", offset, len(data))
        blob += data
        offset += len(data)
        while offset % 4:
            blob += b"\0"
            offset += 1

    hdr = bytearray(128)
    hdr[4:8] = b"prb "
    hdr[8:12] = struct.pack(">I", 0x02000000)  # v2.0.0.0
    hdr[12:16] = b"prtr"
    hdr[16:20] = b"CMYK"
    hdr[20:24] = b"Lab "
    hdr[24:36] = struct.pack(">6H", 2026, 12, 7, 0, 0, 0)
    hdr[36:40] = b"acsp"
    hdr[40:44] = b"    "
    hdr[68:80] = sf16(D50[0]) + sf16(D50[1]) + sf16(D50[2])
    hdr[80:84] = b"prb "

    out = bytes(hdr) + struct.pack(">I", n) + entries + blob
    out = struct.pack(">I", len(out)) + out[4:]
    with open(OUT, "wb") as f:
        f.write(out)
    print(f"已写出 {OUT}：{len(out)} 字节，{n} 个 tag")
    return out


if __name__ == "__main__":
    build()
