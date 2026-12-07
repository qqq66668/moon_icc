///|
/// `para` 参数化曲线的完整回归测试（ICC.1:2010-12 表 68，函数类型 0..4）。
///
/// 这套测试是为一次真实漏检补的：旧实现里
/// - 函数类型 3（5 参数 g,a,b,c,d）误读 `p[5]`（不存在的第六参数）→ **数组越界崩溃**；
/// - 函数类型 2（4 参数 g,a,b,c）漏掉 `+ c` 常数项 → **颜色明显偏暗**。
/// 而当时的测试只覆盖类型 0（1 参数）与类型 4（7 参数），中间三个类型零覆盖，
/// 于是这两个 bug 一路进到正式验收。下面五条用例逐个类型钉住。

///|
/// 构造一个只含 `para` tag 的最小 ICC profile 字节流。
///
/// 布局：128 字节头 + tag 表（1 项）+ tag 数据（`para` + 4 字节保留 + 函数类型 2B
/// + 2B 保留 + 参数 N×4B）。
fn make_para_profile(function_type : Int32, params : Array[Double]) -> Bytes {
  // para tag 数据布局：4 签名 + 4 保留 + 2 函数类型 + 2 保留 + N×4 参数
  let data_len = 12 + params.length() * 4
  let tag_offset = 128 + 4 + 12
  let total = tag_offset + data_len
  let buf = @buffer.Buffer()
  let put_u32 = fn(v : Int32) { buf.write_uint_be(v.reinterpret_as_uint()) }
  let put_u16 = fn(v : Int32) {
    buf.write_uint16_be(v.reinterpret_as_uint().to_uint16())
  }
  let put_sig = fn(s : String) { buf.write_bytesview(@utf8.encode(s)) }
  put_u32(total) // size
  put_u32(0) // cmmType
  put_u32(0x04300000) // version 4.3
  put_sig("mntr") // deviceClass
  put_sig("RGB ") // colorSpace
  put_sig("XYZ ") // pcs
  put_u16(2026)
  put_u16(1)
  put_u16(1)
  put_u16(0)
  put_u16(0)
  put_u16(0) // dateTime
  put_sig("acsp") // signature
  put_u32(0) // platform
  put_u32(0) // flags
  put_u32(0) // manufacturer
  put_u32(0) // model
  put_u32(0) // attributes hi
  put_u32(0) // attributes lo
  put_u32(0) // renderingIntent
  put_u32(63190) // illuminant X = 0.9642
  put_u32(65536) // illuminant Y = 1.0
  put_u32(54061) // illuminant Z = 0.8249
  put_u32(0) // creator
  for i = 0; i < 16; i = i + 1 {
    buf.write_byte(b'\x00') // profileId
  }
  for i = 0; i < 28; i = i + 1 {
    buf.write_byte(b'\x00') // reserved
  }
  // ---- tag 表 ----
  put_u32(1) // tagCount
  put_sig("rTRC")
  put_u32(tag_offset)
  put_u32(data_len)
  // ---- para tag 数据 ----
  put_sig("para")
  put_u32(0) // 保留位
  put_u16(function_type)
  put_u16(0) // 保留位
  for v in params {
    put_u32((v * 65536.0).to_int())
  }
  let out = buf.to_bytes()
  if out.length() != total {
    abort("构造失败：期望 \{total} 字节，实际 \{out.length()}")
  }
  out
}

///|
/// 从构造好的 profile 里解析 `rTRC` 并求值。
fn eval_para(
  function_type : Int32,
  params : Array[Double],
  x : Double,
) -> Double raise IccError {
  let data = make_para_profile(function_type, params)
  let profile = Profile::parse(data)
  let entry = match profile.find_tag("rTRC") {
    Some(t) => t
    None =>
      raise BadTagData(tag="rTRC", reason="构造的 profile 里没有 rTRC")
  }
  let curve = parse_para_tag(data, entry)
  curve.evaluate(x)
}

///|
fn near_para(a : Double, b : Double, tol : Double) -> Bool {
  (a - b).abs() <= tol
}

///|
/// 类型 0：单参数 gamma，`Y = X^g`。
test "para 类型0: 单参数 gamma" {
  if !near_para(eval_para(0, [2.0], 0.5), 0.25, 1.0e-6) {
    fail("gamma 2.0 在 x=0.5 处应为 0.25")
  }
  if !near_para(eval_para(0, [2.0], 1.0), 1.0, 1.0e-9) {
    fail("gamma 2.0 在 x=1.0 处应为 1.0")
  }
}

///|
/// 类型 1：3 参数 `Y = (aX+b)^g`（X >= -b/a），否则 0。
test "para 类型1: 三参数幂律" {
  // g=1, a=1, b=0 → 恒等
  if !near_para(eval_para(1, [1.0, 1.0, 0.0], 0.4), 0.4, 1.0e-6) {
    fail("恒等三参数在 x=0.4 处应为 0.4")
  }
  // g=2, a=1, b=0 → x^2
  if !near_para(eval_para(1, [2.0, 1.0, 0.0], 0.5), 0.25, 1.0e-6) {
    fail("g=2 三参数在 x=0.5 处应为 0.25")
  }
  // 断点以下 → 0；g=1,a=1,b=-0.5 断点 0.5，x=0.25 → 0
  if !near_para(eval_para(1, [1.0, 1.0, -0.5], 0.25), 0.0, 1.0e-9) {
    fail("断点 -b/a=0.5 以下应为 0")
  }
  // 断点边界：x=-b/a=0.5 时 (aX+b)=0，上段与下段都为 0（连续）
  if !near_para(eval_para(1, [1.0, 1.0, -0.5], 0.5), 0.0, 1.0e-9) {
    fail("断点 x=-b/a=0.5 处应为 0")
  }
}

///|
/// 类型 2：4 参数 `Y = (aX+b)^g + c`（X >= -b/a），否则 `Y = c`。
///
/// **这条是本次漏检的核心**：旧实现漏了 `+ c`，并误用 `cX` 作下段。
///
/// 全部常数取 1/65536 的整数倍，避开 `s15Fixed16` 量化误差：
/// - 上段：g=2, a=1, b=0, c=0.0625 → x=0.5 得 0.25+0.0625 = 0.3125
/// - 下段：取 b 为负使断点 `-b/a = 0.5` 为正，x=0.25 得常数 c
test "para 类型2: 四参数必须含常数项 c" {
  // 上段：(aX+b)^g + c
  let y = eval_para(2, [2.0, 1.0, 0.0, 0.0625], 0.5)
  if !near_para(y, 0.3125, 1.0e-6) {
    fail("四参数在 x=0.5 处应为 0.25 + 0.0625 = 0.3125，实际 \{y}")
  }
  // 若漏掉 +c，结果会小 0.0625 —— 这正是"明显错误颜色"的来源
  if (y - 0.25).abs() < 1.0e-6 {
    fail(
      "四参数漏掉了常数项 c（当前输出与不含 +c 的结果相同）",
    )
  }
  // 下段：-b/a = 0.5，x=0.25 < 0.5 → 常数 c
  let low = eval_para(2, [2.0, 1.0, -0.5, 0.0625], 0.25)
  if !near_para(low, 0.0625, 1.0e-6) {
    fail("四参数在断点以下应为常数 c=0.0625，实际 \{low}")
  }
  // 旧实现把它写成 c*X，会得到 0.0625*0.25 = 0.015625
  if (low - 0.0625 * 0.25).abs() < 1.0e-6 {
    fail("四参数下段误用了 c*X（旧实现的 bug）")
  }
  // 断点边界：x=-b/a=0.5 走 (aX+b)^g+c 分支；此时 (aX+b)=0，值为 c
  let edge = eval_para(2, [2.0, 1.0, -0.5, 0.0625], 0.5)
  if !near_para(edge, 0.0625, 1.0e-6) {
    fail(
      "四参数在断点 x=-b/a=0.5 处应为 0^2 + c = 0.0625，实际 \{edge}",
    )
  }
}

///|
/// 类型 3：5 参数 `Y = (aX+b)^g`（X >= d），否则 `Y = cX`。
///
/// **这条是本次崩溃的复现**：旧实现读 `p[5]`（不存在的第六参数）→ 越界。
test "para 类型3: 五参数不得读取第六参数" {
  let g = 1.0
  let a = 1.0
  let b = 0.0
  let c = 0.5
  let d = 0.5
  // X >= d 分支：Y = (aX+b)^g = x
  if !near_para(eval_para(3, [g, a, b, c, d], 0.75), 0.75, 1.0e-6) {
    fail("五参数在 x=0.75（>=d）处应为 0.75")
  }
  // X < d 分支：Y = cX = 0.5x
  if !near_para(eval_para(3, [g, a, b, c, d], 0.25), 0.125, 1.0e-6) {
    fail("五参数在 x=0.25（<d）处应为 0.125")
  }
  // 边界：x = d 走 >= 分支
  if !near_para(eval_para(3, [g, a, b, c, d], 0.5), 0.5, 1.0e-6) {
    fail("五参数在 x=d 处应走 (aX+b)^g 分支")
  }
}

///|
/// 类型 4：7 参数 `Y = (aX+b)^g + e`（X >= d），否则 `Y = cX + f`。
///
/// 常数取 1/65536 的倍数（e=0.09375=6144/65536，f=0.03125=2048/65536），
/// 避免量化误差吃掉断言。
test "para 类型4: 七参数完整形式" {
  let g = 1.0
  let a = 1.0
  let b = 0.0
  let c = 0.5
  let d = 0.5
  let e = 0.09375
  let f = 0.03125
  if !near_para(eval_para(4, [g, a, b, c, d, e, f], 0.75), 0.84375, 1.0e-6) {
    fail("七参数在 x=0.75（>=d）处应为 x+e=0.84375")
  }
  if !near_para(eval_para(4, [g, a, b, c, d, e, f], 0.25), 0.15625, 1.0e-6) {
    fail("七参数在 x=0.25（<d）处应为 0.5x+0.03125=0.15625")
  }
  // 断点边界：x=d=0.5 走 (aX+b)^g+e 分支，得 0.5+0.09375=0.59375；
  // 若误走 cX+f 分支会得到 0.28125，两者相差 0.3125，不可能被容差吃掉。
  if !near_para(eval_para(4, [g, a, b, c, d, e, f], 0.5), 0.59375, 1.0e-6) {
    fail("七参数在 x=d=0.5 处应走 (aX+b)^g+e 分支")
  }
}

///|
/// 真实 sRGB 曲线的四参数形态：`(aX+b)^g + c`，常数项 `c = -(b^g)` 保证 `X=0` 连续。
///
/// 期望值由独立 Python 计算（不经过被测代码）：
///   `c = -(0.055/1.055)^2.4 ≈ -0.0008338051`
///   X=0.5 -> 0.2132073354，X=1.0 -> 0.9991661949
///
/// 这条用例直接对应验收报告里的「四参数曲线漏掉常数项并产生明显错误颜色」：
/// 漏掉 `+c` 时 X=1.0 会得到 1.0000000000（看似"对"），而 X=0 得到 0.0008338
/// （黑位不归零，正是肉眼可见的偏色）。
test "para 类型2: 真实 sRGB 参数连续性" {
  let g = 2.4
  let a = 1.0 / 1.055
  let b = 0.055 / 1.055
  let c = -0.0008338051
  // 黑位必须接近归零。
  // 容差 1e-5 是给 s15Fixed16 量化留的：c = -0.0008338051 存成 -55/65536 = -0.000839，
  // 残差约 9.5e-6。旧实现漏掉 +c 时这里是 8.34e-4，比容差大两个数量级，仍能抓住。
  let y0 = eval_para(2, [g, a, b, c], 0.0)
  if !near_para(y0, 0.0, 1.0e-5) {
    fail(
      "sRGB 四参数在 X=0 处应接近归零，实际 \{y0}（漏掉常数项 c 会导致 8.34e-4）",
    )
  }
  if y0.abs() > 1.0e-4 {
    fail(
      "sRGB 四参数黑位偏色过大: \{y0}（漏掉常数项 c 的表现）",
    )
  }
  // 中灰
  let y5 = eval_para(2, [g, a, b, c], 0.5)
  if !near_para(y5, 0.2132073354, 1.0e-4) {
    fail("sRGB 四参数在 X=0.5 处应约 0.2132073，实际 \{y5}")
  }
  // 白点
  let y1 = eval_para(2, [g, a, b, c], 1.0)
  if !near_para(y1, 0.9991661949, 1.0e-4) {
    fail("sRGB 四参数在 X=1.0 处应约 0.9991662，实际 \{y1}")
  }
}

///|
/// 五种参数个数的曲线都必须在 [0,1] 全区间连续可求值，不越界。
///
/// 这条是「崩溃不得再回来」的兜底：对每个类型扫 101 个采样点。
test "para 全类型: 0..1 全区间可求值不崩溃" {
  let cases : Array[(Int32, Array[Double])] = [
    (0, [2.2]),
    (1, [1.0, 1.0, 0.0]),
    (2, [2.4, 1.0 / 1.055, 0.055 / 1.055, 3416.0 / 65536.0]),
    (3, [1.0, 1.0, 0.0, 0.5, 0.5]),
    (4, [1.0, 1.0, 0.0, 0.5, 0.5, 0.1, 0.02]),
  ]
  for c in cases {
    for i = 0; i <= 100; i = i + 1 {
      let x = i.to_double() / 100.0
      let y = eval_para(c.0, c.1, x)
      if y.is_nan() || y.is_inf() {
        fail("类型 \{c.0} 在 x=\{x} 处求值非法: \{y}")
      }
    }
  }
}
