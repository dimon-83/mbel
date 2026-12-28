// SPDX-License-Identifier: Apache-2.0
// eKuiper-compatible hash builtins: MD5, SHA-1, SHA-256/384/512 and
// CRC32 (IEEE). Pure MoonBit so they build on all three targets with the
// pinned toolchain (which predates moonbitlang/core/crypto).

///|
fn ek_be32(data : Array[Byte], off : Int32) -> UInt32 {
  (data[off].to_uint() << 24) |
  (data[off + 1].to_uint() << 16) |
  (data[off + 2].to_uint() << 8) |
  data[off + 3].to_uint()
}

///|
fn ek_le32(data : Array[Byte], off : Int32) -> UInt32 {
  data[off].to_uint() |
  (data[off + 1].to_uint() << 8) |
  (data[off + 2].to_uint() << 16) |
  (data[off + 3].to_uint() << 24)
}

///|
fn ek_be64(data : Array[Byte], off : Int32) -> UInt64 {
  (ek_be32(data, off).to_uint64() << 32) | ek_be32(data, off + 4).to_uint64()
}

///|
fn ek_rotl32(x : UInt32, n : Int32) -> UInt32 {
  if n == 0 {
    x
  } else {
    (x << n) | (x >> (32 - n))
  }
}

///|
fn ek_rotr32(x : UInt32, n : Int32) -> UInt32 {
  if n == 0 {
    x
  } else {
    (x >> n) | (x << (32 - n))
  }
}

///|
fn ek_rotr64(x : UInt64, n : Int32) -> UInt64 {
  if n == 0 {
    x
  } else {
    (x >> n) | (x << (64 - n))
  }
}

///|
fn ek_append_u32_be(out : Array[Byte], v : UInt32) -> Unit {
  out.push(((v >> 24) & 0xFFU).to_byte())
  out.push(((v >> 16) & 0xFFU).to_byte())
  out.push(((v >> 8) & 0xFFU).to_byte())
  out.push((v & 0xFFU).to_byte())
}

///|
fn ek_append_u32_le(out : Array[Byte], v : UInt32) -> Unit {
  out.push((v & 0xFFU).to_byte())
  out.push(((v >> 8) & 0xFFU).to_byte())
  out.push(((v >> 16) & 0xFFU).to_byte())
  out.push(((v >> 24) & 0xFFU).to_byte())
}

///|
fn ek_append_u64_be(out : Array[Byte], v : UInt64) -> Unit {
  ek_append_u32_be(out, (v >> 32).to_uint())
  ek_append_u32_be(out, v.to_uint())
}

///|
fn ek_bytes_copy(data : Bytes) -> Array[Byte] {
  let out : Array[Byte] = []
  for i in 0..<data.length() {
    out.push(data[i])
  }
  out
}

// --- MD5 ---------------------------------------------------------------

///|
fn ek_md5_sum(data : Bytes) -> Bytes {
  let msg = ek_bytes_copy(data)
  let bits = data.length().to_int64() * 8L
  msg.push(0x80U.to_byte())
  while (msg.length() + 8) % 64 != 0 {
    msg.push(0U.to_byte())
  }
  ek_append_u32_le(msg, bits.to_uint64().to_uint())
  ek_append_u32_le(msg, (bits >> 32).to_uint64().to_uint())
  let s : Array[Int32] = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5,
    9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16,
    23, 4, 11, 16, 23, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
  ]
  let k : Array[UInt32] = [
    0xd76aa478U, 0xe8c7b756U, 0x242070dbU, 0xc1bdceeeU, 0xf57c0fafU, 0x4787c62aU,
    0xa8304613U, 0xfd469501U, 0x698098d8U, 0x8b44f7afU, 0xffff5bb1U, 0x895cd7beU,
    0x6b901122U, 0xfd987193U, 0xa679438eU, 0x49b40821U, 0xf61e2562U, 0xc040b340U,
    0x265e5a51U, 0xe9b6c7aaU, 0xd62f105dU, 0x02441453U, 0xd8a1e681U, 0xe7d3fbc8U,
    0x21e1cde6U, 0xc33707d6U, 0xf4d50d87U, 0x455a14edU, 0xa9e3e905U, 0xfcefa3f8U,
    0x676f02d9U, 0x8d2a4c8aU, 0xfffa3942U, 0x8771f681U, 0x6d9d6122U, 0xfde5380cU,
    0xa4beea44U, 0x4bdecfa9U, 0xf6bb4b60U, 0xbebfbc70U, 0x289b7ec6U, 0xeaa127faU,
    0xd4ef3085U, 0x04881d05U, 0xd9d4d039U, 0xe6db99e5U, 0x1fa27cf8U, 0xc4ac5665U,
    0xf4292244U, 0x432aff97U, 0xab9423a7U, 0xfc93a039U, 0x655b59c3U, 0x8f0ccc92U,
    0xffeff47dU, 0x85845dd1U, 0x6fa87e4fU, 0xfe2ce6e0U, 0xa3014314U, 0x4e0811a1U,
    0xf7537e82U, 0xbd3af235U, 0x2ad7d2bbU, 0xeb86d391U,
  ]
  let mut a0 = 0x67452301U
  let mut b0 = 0xefcdab89U
  let mut c0 = 0x98badcfeU
  let mut d0 = 0x10325476U
  let blocks = msg.length() / 64
  for block in 0..<blocks {
    let m : Array[UInt32] = []
    for j in 0..<16 {
      m.push(ek_le32(msg, block * 64 + j * 4))
    }
    let mut a = a0
    let mut b = b0
    let mut c = c0
    let mut d = d0
    for i in 0..<64 {
      let (f, g) = if i < 16 {
        ((b & c) | ((b ^ 0xFFFFFFFFU) & d), i)
      } else if i < 32 {
        ((d & b) | ((d ^ 0xFFFFFFFFU) & c), (5 * i + 1) % 16)
      } else if i < 48 {
        (b ^ c ^ d, (3 * i + 5) % 16)
      } else {
        (c ^ (b | (d ^ 0xFFFFFFFFU)), 7 * i % 16)
      }
      let temp = f + a + k[i] + m[g]
      a = d
      d = c
      c = b
      b = b + ek_rotl32(temp, s[i])
    }
    a0 = a0 + a
    b0 = b0 + b
    c0 = c0 + c
    d0 = d0 + d
  }
  let out : Array[Byte] = []
  ek_append_u32_le(out, a0)
  ek_append_u32_le(out, b0)
  ek_append_u32_le(out, c0)
  ek_append_u32_le(out, d0)
  Bytes::from_array(out)
}

// --- SHA-1 -------------------------------------------------------------

///|
fn ek_sha1_sum(data : Bytes) -> Bytes {
  let msg = ek_bytes_copy(data)
  let bits = data.length().to_int64() * 8L
  msg.push(0x80U.to_byte())
  while (msg.length() + 8) % 64 != 0 {
    msg.push(0U.to_byte())
  }
  ek_append_u32_be(msg, (bits >> 32).to_uint64().to_uint())
  ek_append_u32_be(msg, bits.to_uint64().to_uint())
  let mut h0 = 0x67452301U
  let mut h1 = 0xefcdab89U
  let mut h2 = 0x98badcfeU
  let mut h3 = 0x10325476U
  let mut h4 = 0xc3d2e1f0U
  let blocks = msg.length() / 64
  for block in 0..<blocks {
    let w : Array[UInt32] = []
    for j in 0..<16 {
      w.push(ek_be32(msg, block * 64 + j * 4))
    }
    for j in 16..<80 {
      w.push(ek_rotl32(w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16], 1))
    }
    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    for j in 0..<80 {
      let (f, kk) = if j < 20 {
        ((b & c) | ((b ^ 0xFFFFFFFFU) & d), 0x5a827999U)
      } else if j < 40 {
        (b ^ c ^ d, 0x6ed9eba1U)
      } else if j < 60 {
        ((b & c) | (b & d) | (c & d), 0x8f1bbcdcU)
      } else {
        (b ^ c ^ d, 0xca62c1d6U)
      }
      let temp = ek_rotl32(a, 5) + f + e + kk + w[j]
      e = d
      d = c
      c = ek_rotl32(b, 30)
      b = a
      a = temp
    }
    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
  }
  let out : Array[Byte] = []
  ek_append_u32_be(out, h0)
  ek_append_u32_be(out, h1)
  ek_append_u32_be(out, h2)
  ek_append_u32_be(out, h3)
  ek_append_u32_be(out, h4)
  Bytes::from_array(out)
}

// --- SHA-256 -----------------------------------------------------------

///|
fn ek_sha256_sum(data : Bytes) -> Bytes {
  let msg = ek_bytes_copy(data)
  let bits = data.length().to_int64() * 8L
  msg.push(0x80U.to_byte())
  while (msg.length() + 8) % 64 != 0 {
    msg.push(0U.to_byte())
  }
  ek_append_u32_be(msg, (bits >> 32).to_uint64().to_uint())
  ek_append_u32_be(msg, bits.to_uint64().to_uint())
  let k : Array[UInt32] = [
    0x428a2f98U, 0x71374491U, 0xb5c0fbcfU, 0xe9b5dba5U, 0x3956c25bU, 0x59f111f1U,
    0x923f82a4U, 0xab1c5ed5U, 0xd807aa98U, 0x12835b01U, 0x243185beU, 0x550c7dc3U,
    0x72be5d74U, 0x80deb1feU, 0x9bdc06a7U, 0xc19bf174U, 0xe49b69c1U, 0xefbe4786U,
    0x0fc19dc6U, 0x240ca1ccU, 0x2de92c6fU, 0x4a7484aaU, 0x5cb0a9dcU, 0x76f988daU,
    0x983e5152U, 0xa831c66dU, 0xb00327c8U, 0xbf597fc7U, 0xc6e00bf3U, 0xd5a79147U,
    0x06ca6351U, 0x14292967U, 0x27b70a85U, 0x2e1b2138U, 0x4d2c6dfcU, 0x53380d13U,
    0x650a7354U, 0x766a0abbU, 0x81c2c92eU, 0x92722c85U, 0xa2bfe8a1U, 0xa81a664bU,
    0xc24b8b70U, 0xc76c51a3U, 0xd192e819U, 0xd6990624U, 0xf40e3585U, 0x106aa070U,
    0x19a4c116U, 0x1e376c08U, 0x2748774cU, 0x34b0bcb5U, 0x391c0cb3U, 0x4ed8aa4aU,
    0x5b9cca4fU, 0x682e6ff3U, 0x748f82eeU, 0x78a5636fU, 0x84c87814U, 0x8cc70208U,
    0x90befffaU, 0xa4506cebU, 0xbef9a3f7U, 0xc67178f2U,
  ]
  let mut h0 = 0x6a09e667U
  let mut h1 = 0xbb67ae85U
  let mut h2 = 0x3c6ef372U
  let mut h3 = 0xa54ff53aU
  let mut h4 = 0x510e527fU
  let mut h5 = 0x9b05688cU
  let mut h6 = 0x1f83d9abU
  let mut h7 = 0x5be0cd19U
  let blocks = msg.length() / 64
  for block in 0..<blocks {
    let w : Array[UInt32] = []
    for j in 0..<16 {
      w.push(ek_be32(msg, block * 64 + j * 4))
    }
    for j in 16..<64 {
      let s0 = ek_rotr32(w[j - 15], 7) ^
        ek_rotr32(w[j - 15], 18) ^
        (w[j - 15] >> 3)
      let s1 = ek_rotr32(w[j - 2], 17) ^
        ek_rotr32(w[j - 2], 19) ^
        (w[j - 2] >> 10)
      w.push(w[j - 16] + s0 + w[j - 7] + s1)
    }
    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut h = h7
    for j in 0..<64 {
      let s1 = ek_rotr32(e, 6) ^ ek_rotr32(e, 11) ^ ek_rotr32(e, 25)
      let ch = (e & f) ^ ((e ^ 0xFFFFFFFFU) & g)
      let temp1 = h + s1 + ch + k[j] + w[j]
      let s0 = ek_rotr32(a, 2) ^ ek_rotr32(a, 13) ^ ek_rotr32(a, 22)
      let maj = (a & b) ^ (a & c) ^ (b & c)
      let temp2 = s0 + maj
      h = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = b
      b = a
      a = temp1 + temp2
    }
    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + h
  }
  let out : Array[Byte] = []
  ek_append_u32_be(out, h0)
  ek_append_u32_be(out, h1)
  ek_append_u32_be(out, h2)
  ek_append_u32_be(out, h3)
  ek_append_u32_be(out, h4)
  ek_append_u32_be(out, h5)
  ek_append_u32_be(out, h6)
  ek_append_u32_be(out, h7)
  Bytes::from_array(out)
}

// --- SHA-512 / SHA-384 -------------------------------------------------

///|
fn ek_sha512_sum(data : Bytes, is384 : Bool) -> Bytes {
  let msg = ek_bytes_copy(data)
  let bits = data.length().to_int64() * 8L
  msg.push(0x80U.to_byte())
  while (msg.length() + 16) % 128 != 0 {
    msg.push(0U.to_byte())
  }
  ek_append_u64_be(msg, 0UL)
  ek_append_u64_be(msg, bits.to_uint64())
  let k : Array[UInt64] = [
    0x428a2f98d728ae22UL, 0x7137449123ef65cdUL, 0xb5c0fbcfec4d3b2fUL, 0xe9b5dba58189dbbcUL,
    0x3956c25bf348b538UL, 0x59f111f1b605d019UL, 0x923f82a4af194f9bUL, 0xab1c5ed5da6d8118UL,
    0xd807aa98a3030242UL, 0x12835b0145706fbeUL, 0x243185be4ee4b28cUL, 0x550c7dc3d5ffb4e2UL,
    0x72be5d74f27b896fUL, 0x80deb1fe3b1696b1UL, 0x9bdc06a725c71235UL, 0xc19bf174cf692694UL,
    0xe49b69c19ef14ad2UL, 0xefbe4786384f25e3UL, 0x0fc19dc68b8cd5b5UL, 0x240ca1cc77ac9c65UL,
    0x2de92c6f592b0275UL, 0x4a7484aa6ea6e483UL, 0x5cb0a9dcbd41fbd4UL, 0x76f988da831153b5UL,
    0x983e5152ee66dfabUL, 0xa831c66d2db43210UL, 0xb00327c898fb213fUL, 0xbf597fc7beef0ee4UL,
    0xc6e00bf33da88fc2UL, 0xd5a79147930aa725UL, 0x06ca6351e003826fUL, 0x142929670a0e6e70UL,
    0x27b70a8546d22ffcUL, 0x2e1b21385c26c926UL, 0x4d2c6dfc5ac42aedUL, 0x53380d139d95b3dfUL,
    0x650a73548baf63deUL, 0x766a0abb3c77b2a8UL, 0x81c2c92e47edaee6UL, 0x92722c851482353bUL,
    0xa2bfe8a14cf10364UL, 0xa81a664bbc423001UL, 0xc24b8b70d0f89791UL, 0xc76c51a30654be30UL,
    0xd192e819d6ef5218UL, 0xd69906245565a910UL, 0xf40e35855771202aUL, 0x106aa07032bbd1b8UL,
    0x19a4c116b8d2d0c8UL, 0x1e376c085141ab53UL, 0x2748774cdf8eeb99UL, 0x34b0bcb5e19b48a8UL,
    0x391c0cb3c5c95a63UL, 0x4ed8aa4ae3418acbUL, 0x5b9cca4f7763e373UL, 0x682e6ff3d6b2b8a3UL,
    0x748f82ee5defb2fcUL, 0x78a5636f43172f60UL, 0x84c87814a1f0ab72UL, 0x8cc702081a6439ecUL,
    0x90befffa23631e28UL, 0xa4506cebde82bde9UL, 0xbef9a3f7b2c67915UL, 0xc67178f2e372532bUL,
    0xca273eceea26619cUL, 0xd186b8c721c0c207UL, 0xeada7dd6cde0eb1eUL, 0xf57d4f7fee6ed178UL,
    0x06f067aa72176fbaUL, 0x0a637dc5a2c898a6UL, 0x113f9804bef90daeUL, 0x1b710b35131c471bUL,
    0x28db77f523047d84UL, 0x32caab7b40c72493UL, 0x3c9ebe0a15c9bebcUL, 0x431d67c49c100d4cUL,
    0x4cc5d4becb3e42b6UL, 0x597f299cfc657e2aUL, 0x5fcb6fab3ad6faecUL, 0x6c44198c4a475817UL,
  ]
  let mut h0 = if is384 { 0xcbbb9d5dc1059ed8UL } else { 0x6a09e667f3bcc908UL }
  let mut h1 = if is384 { 0x629a292a367cd507UL } else { 0xbb67ae8584caa73bUL }
  let mut h2 = if is384 { 0x9159015a3070dd17UL } else { 0x3c6ef372fe94f82bUL }
  let mut h3 = if is384 { 0x152fecd8f70e5939UL } else { 0xa54ff53a5f1d36f1UL }
  let mut h4 = if is384 { 0x67332667ffc00b31UL } else { 0x510e527fade682d1UL }
  let mut h5 = if is384 { 0x8eb44a8768581511UL } else { 0x9b05688c2b3e6c1fUL }
  let mut h6 = if is384 { 0xdb0c2e0d64f98fa7UL } else { 0x1f83d9abfb41bd6bUL }
  let mut h7 = if is384 { 0x47b5481dbefa4fa4UL } else { 0x5be0cd19137e2179UL }
  let blocks = msg.length() / 128
  for block in 0..<blocks {
    let w : Array[UInt64] = []
    for j in 0..<16 {
      w.push(ek_be64(msg, block * 128 + j * 8))
    }
    for j in 16..<80 {
      let s0 = ek_rotr64(w[j - 15], 1) ^
        ek_rotr64(w[j - 15], 8) ^
        (w[j - 15] >> 7)
      let s1 = ek_rotr64(w[j - 2], 19) ^
        ek_rotr64(w[j - 2], 61) ^
        (w[j - 2] >> 6)
      w.push(w[j - 16] + s0 + w[j - 7] + s1)
    }
    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut h = h7
    for j in 0..<80 {
      let s1 = ek_rotr64(e, 14) ^ ek_rotr64(e, 18) ^ ek_rotr64(e, 41)
      let ch = (e & f) ^ ((e ^ 0xFFFFFFFFFFFFFFFFUL) & g)
      let temp1 = h + s1 + ch + k[j] + w[j]
      let s0 = ek_rotr64(a, 28) ^ ek_rotr64(a, 34) ^ ek_rotr64(a, 39)
      let maj = (a & b) ^ (a & c) ^ (b & c)
      let temp2 = s0 + maj
      h = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = b
      b = a
      a = temp1 + temp2
    }
    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + h
  }
  let all : Array[Byte] = []
  ek_append_u64_be(all, h0)
  ek_append_u64_be(all, h1)
  ek_append_u64_be(all, h2)
  ek_append_u64_be(all, h3)
  ek_append_u64_be(all, h4)
  ek_append_u64_be(all, h5)
  ek_append_u64_be(all, h6)
  ek_append_u64_be(all, h7)
  let out : Array[Byte] = []
  let limit = if is384 { 48 } else { 64 }
  for i in 0..<limit {
    out.push(all[i])
  }
  Bytes::from_array(out)
}

///|
fn ek_crc32(data : Bytes) -> UInt32 {
  let mut crc = 0xFFFFFFFFU
  for i in 0..<data.length() {
    crc = crc ^ data[i].to_uint()
    for _ in 0..<8 {
      if (crc & 1U) != 0U {
        crc = (crc >> 1) ^ 0xEDB88320U
      } else {
        crc = crc >> 1
      }
    }
  }
  crc ^ 0xFFFFFFFFU
}

///|
fn ek_hash_input(
  args : Array[@ast.Value],
  name : String,
) -> @ast.Value raise @evaluator.EvalError {
  if ek_any_null(args) {
    return @ast.NullVal
  }
  @ast.StrVal(ek_to_string(ek_arg(args, 0, name)))
}

///|
fn ekuiper_hash_functions() -> Array[(String, @evaluator.FnA)] {
  [
    (
      "md5",
      fn(args) {
        match ek_hash_input(args, "md5") {
          @ast.StrVal(s) =>
            @ast.StrVal(ek_hex_bytes(ek_md5_sum(utf8_encode(s))))
          _ => @ast.NullVal
        }
      },
    ),
    (
      "sha1",
      fn(args) {
        match ek_hash_input(args, "sha1") {
          @ast.StrVal(s) =>
            @ast.StrVal(ek_hex_bytes(ek_sha1_sum(utf8_encode(s))))
          _ => @ast.NullVal
        }
      },
    ),
    (
      "sha256",
      fn(args) {
        match ek_hash_input(args, "sha256") {
          @ast.StrVal(s) =>
            @ast.StrVal(ek_hex_bytes(ek_sha256_sum(utf8_encode(s))))
          _ => @ast.NullVal
        }
      },
    ),
    (
      "sha384",
      fn(args) {
        match ek_hash_input(args, "sha384") {
          @ast.StrVal(s) =>
            @ast.StrVal(ek_hex_bytes(ek_sha512_sum(utf8_encode(s), true)))
          _ => @ast.NullVal
        }
      },
    ),
    (
      "sha512",
      fn(args) {
        match ek_hash_input(args, "sha512") {
          @ast.StrVal(s) =>
            @ast.StrVal(ek_hex_bytes(ek_sha512_sum(utf8_encode(s), false)))
          _ => @ast.NullVal
        }
      },
    ),
    (
      "crc32",
      fn(args) {
        match ek_hash_input(args, "crc32") {
          @ast.StrVal(s) => {
            let crc = ek_crc32(utf8_encode(s))
            let hex = ek_format_uint64(crc.to_uint64(), 16).to_lower()
            @ast.StrVal(hex)
          }
          _ => @ast.NullVal
        }
      },
    ),
  ]
}
