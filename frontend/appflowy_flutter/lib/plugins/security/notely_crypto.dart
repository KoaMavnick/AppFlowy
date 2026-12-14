import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';

/// Pure-Dart offline cryptographic primitives for Notely local-at-rest security:
/// - PBKDF2-HMAC-SHA256 (RFC 2898) key derivation
/// - AES-256-GCM (NIST SP 800-38D) authenticated encryption with 12-byte IV
///   and 16-byte authentication tag.
class NotelyCrypto {
  const NotelyCrypto._();

  static final Random _rng = Random.secure();

  static Uint8List randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _rng.nextInt(256);
    }
    return out;
  }

  static bool constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// Derives a [keyLength]-byte key from [password] and [salt] using
  /// PBKDF2-HMAC-SHA256.
  static Uint8List pbkdf2Sha256({
    required String password,
    required Uint8List salt,
    int iterations = 60000,
    int keyLength = 32,
  }) {
    final passBytes = utf8.encode(password);
    final hmac = Hmac(sha256, passBytes);
    final blocks = (keyLength / 32).ceil();
    final derived = Uint8List(blocks * 32);

    for (var b = 1; b <= blocks; b++) {
      final initBlock = Uint8List(salt.length + 4)
        ..setRange(0, salt.length, salt)
        ..[salt.length] = (b >> 24) & 0xff
        ..[salt.length + 1] = (b >> 16) & 0xff
        ..[salt.length + 2] = (b >> 8) & 0xff
        ..[salt.length + 3] = b & 0xff;

      var u = Uint8List.fromList(hmac.convert(initBlock).bytes);
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < 32; j++) {
          t[j] ^= u[j];
        }
      }
      derived.setRange((b - 1) * 32, b * 32, t);
    }

    return Uint8List.sublistView(derived, 0, keyLength);
  }

  /// Encrypts [plaintext] using AES-256-GCM with 32-byte [key], 12-byte [iv],
  /// and optional [aad]. Returns ciphertext followed by 16-byte GCM tag.
  static Uint8List aes256GcmEncrypt({
    required Uint8List key,
    required Uint8List iv,
    required Uint8List plaintext,
    Uint8List? aad,
  }) {
    if (key.length != 32) {
      throw ArgumentError.value(key.length, 'key', 'Expected 32-byte AES-256 key');
    }
    if (iv.length != 12) {
      throw ArgumentError.value(iv.length, 'iv', 'Expected 12-byte GCM IV');
    }
    final rk = _expandKey256(key);
    final h = _encryptBlock(Uint8List(16), rk);

    // J0 = IV || 0x00000001
    final j0 = Uint8List(16)
      ..setRange(0, 12, iv)
      ..[15] = 1;

    final ctr = Uint8List.fromList(j0);
    _inc32(ctr);
    final ciphertext = _gctr(rk, ctr, plaintext);

    final tagMask = _encryptBlock(j0, rk);
    final s = _ghash(h, aad ?? Uint8List(0), ciphertext);
    final tag = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      tag[i] = s[i] ^ tagMask[i];
    }

    final out = Uint8List(ciphertext.length + 16)
      ..setRange(0, ciphertext.length, ciphertext)
      ..setRange(ciphertext.length, ciphertext.length + 16, tag);
    return out;
  }

  /// Decrypts [ciphertextWithTag] (ciphertext || 16-byte tag) using AES-256-GCM.
  /// Throws [StateError] if authentication tag fails.
  static Uint8List aes256GcmDecrypt({
    required Uint8List key,
    required Uint8List iv,
    required Uint8List ciphertextWithTag,
    Uint8List? aad,
  }) {
    if (key.length != 32) {
      throw ArgumentError.value(key.length, 'key', 'Expected 32-byte AES-256 key');
    }
    if (iv.length != 12) {
      throw ArgumentError.value(iv.length, 'iv', 'Expected 12-byte GCM IV');
    }
    if (ciphertextWithTag.length < 16) {
      throw StateError('Invalid AES-GCM payload (missing auth tag).');
    }

    final ctLen = ciphertextWithTag.length - 16;
    final ciphertext = Uint8List.sublistView(ciphertextWithTag, 0, ctLen);
    final providedTag = Uint8List.sublistView(ciphertextWithTag, ctLen);

    final rk = _expandKey256(key);
    final h = _encryptBlock(Uint8List(16), rk);
    final j0 = Uint8List(16)
      ..setRange(0, 12, iv)
      ..[15] = 1;

    final tagMask = _encryptBlock(j0, rk);
    final s = _ghash(h, aad ?? Uint8List(0), ciphertext);
    final expectedTag = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      expectedTag[i] = s[i] ^ tagMask[i];
    }

    if (!constantTimeEquals(providedTag, expectedTag)) {
      throw StateError('Authentication failed: wrong password or corrupted data.');
    }

    final ctr = Uint8List.fromList(j0);
    _inc32(ctr);
    return _gctr(rk, ctr, ciphertext);
  }

  static String encryptTextWithPassword({
    required String plaintext,
    required String password,
    int iterations = 60000,
  }) {
    final salt = randomBytes(16);
    final iv = randomBytes(12);
    final key = pbkdf2Sha256(
      password: password,
      salt: salt,
      iterations: iterations,
    );
    final sealed = aes256GcmEncrypt(
      key: key,
      iv: iv,
      plaintext: Uint8List.fromList(utf8.encode(plaintext)),
    );
    return jsonEncode({
      'v': 1,
      'alg': 'AES-256-GCM',
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iter': iterations,
      'salt': base64Encode(salt),
      'iv': base64Encode(iv),
      'data': base64Encode(sealed),
    });
  }

  static String decryptTextWithPassword({
    required String envelopeJson,
    required String password,
  }) {
    final map = jsonDecode(envelopeJson) as Map<String, dynamic>;
    final iter = (map['iter'] as num?)?.toInt() ?? 60000;
    final salt = base64Decode(map['salt'] as String);
    final iv = base64Decode(map['iv'] as String);
    final sealed = base64Decode(map['data'] as String);
    final key = pbkdf2Sha256(
      password: password,
      salt: Uint8List.fromList(salt),
      iterations: iter,
    );
    final plainBytes = aes256GcmDecrypt(
      key: key,
      iv: Uint8List.fromList(iv),
      ciphertextWithTag: Uint8List.fromList(sealed),
    );
    return utf8.decode(plainBytes);
  }

  // ---- Internal AES-256 & GHASH GF(2^128) ----

  static const List<int> _sbox = [
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static const List<int> _rcon = [
    0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40,
    0x80, 0x1b, 0x36, 0x6c, 0xd8, 0xab, 0x4d, 0x9a,
  ];

  static Uint32List _expandKey256(Uint8List key) {
    final w = Uint32List(60);
    for (var i = 0; i < 8; i++) {
      w[i] = (key[4 * i] << 24) |
          (key[4 * i + 1] << 16) |
          (key[4 * i + 2] << 8) |
          key[4 * i + 3];
    }
    for (var i = 8; i < 60; i++) {
      var temp = w[i - 1];
      if (i % 8 == 0) {
        temp = ((temp << 8) | (temp >>> 24)) & 0xffffffff;
        temp = (_sbox[(temp >> 24) & 0xff] << 24) |
            (_sbox[(temp >> 16) & 0xff] << 16) |
            (_sbox[(temp >> 8) & 0xff] << 8) |
            _sbox[temp & 0xff];
        temp ^= _rcon[i ~/ 8] << 24;
      } else if (i % 8 == 4) {
        temp = (_sbox[(temp >> 24) & 0xff] << 24) |
            (_sbox[(temp >> 16) & 0xff] << 16) |
            (_sbox[(temp >> 8) & 0xff] << 8) |
            _sbox[temp & 0xff];
      }
      w[i] = (w[i - 8] ^ temp) & 0xffffffff;
    }
    return w;
  }

  static int _xtime(int a) {
    final shifted = (a << 1) & 0xff;
    return (a & 0x80) != 0 ? (shifted ^ 0x1b) : shifted;
  }

  static int _mul(int a, int b) {
    var res = 0;
    var aa = a;
    var bb = b;
    for (var i = 0; i < 8; i++) {
      if ((bb & 1) != 0) res ^= aa;
      aa = _xtime(aa);
      bb >>= 1;
    }
    return res;
  }

  static Uint8List _encryptBlock(Uint8List input, Uint32List w) {
    final s = Uint8List.fromList(input);

    void addRoundKey(int round) {
      final base = round * 4;
      for (var c = 0; c < 4; c++) {
        final kw = w[base + c];
        s[c * 4] ^= (kw >> 24) & 0xff;
        s[c * 4 + 1] ^= (kw >> 16) & 0xff;
        s[c * 4 + 2] ^= (kw >> 8) & 0xff;
        s[c * 4 + 3] ^= kw & 0xff;
      }
    }

    addRoundKey(0);
    for (var round = 1; round <= 14; round++) {
      for (var i = 0; i < 16; i++) {
        s[i] = _sbox[s[i]];
      }
      // ShiftRows (column-major layout: index = c*4 + r)
      var t = s[1];
      s[1] = s[5];
      s[5] = s[9];
      s[9] = s[13];
      s[13] = t;

      t = s[2];
      s[2] = s[10];
      s[10] = t;
      t = s[6];
      s[6] = s[14];
      s[14] = t;

      t = s[15];
      s[15] = s[11];
      s[11] = s[7];
      s[7] = s[3];
      s[3] = t;

      if (round < 14) {
        for (var c = 0; c < 4; c++) {
          final b = c * 4;
          final a0 = s[b];
          final a1 = s[b + 1];
          final a2 = s[b + 2];
          final a3 = s[b + 3];
          s[b] = _mul(a0, 2) ^ _mul(a1, 3) ^ a2 ^ a3;
          s[b + 1] = a0 ^ _mul(a1, 2) ^ _mul(a2, 3) ^ a3;
          s[b + 2] = a0 ^ a1 ^ _mul(a2, 2) ^ _mul(a3, 3);
          s[b + 3] = _mul(a0, 3) ^ a1 ^ a2 ^ _mul(a3, 2);
        }
      }
      addRoundKey(round);
    }
    return s;
  }

  static void _inc32(Uint8List counterBlock) {
    for (var i = 15; i >= 12; i--) {
      counterBlock[i] = (counterBlock[i] + 1) & 0xff;
      if (counterBlock[i] != 0) break;
    }
  }

  static Uint8List _gctr(Uint32List rk, Uint8List icb, Uint8List x) {
    if (x.isEmpty) return Uint8List(0);
    final cb = Uint8List.fromList(icb);
    final out = Uint8List(x.length);
    for (var offset = 0; offset < x.length; offset += 16) {
      final ks = _encryptBlock(cb, rk);
      final end = (offset + 16 < x.length) ? offset + 16 : x.length;
      for (var i = offset; i < end; i++) {
        out[i] = x[i] ^ ks[i - offset];
      }
      _inc32(cb);
    }
    return out;
  }

  static Uint8List _gfMult(Uint8List x, Uint8List y) {
    final z = Uint8List(16);
    final v = Uint8List.fromList(y);
    for (var i = 0; i < 16; i++) {
      final xi = x[i];
      for (var bit = 7; bit >= 0; bit--) {
        if (((xi >> bit) & 1) != 0) {
          for (var j = 0; j < 16; j++) {
            z[j] ^= v[j];
          }
        }
        final lsb = v[15] & 1;
        for (var j = 15; j > 0; j--) {
          v[j] = ((v[j] >> 1) | ((v[j - 1] & 1) << 7)) & 0xff;
        }
        v[0] = (v[0] >> 1) & 0xff;
        if (lsb != 0) v[0] ^= 0xe1;
      }
    }
    return z;
  }

  static Uint8List _ghash(Uint8List h, Uint8List aad, Uint8List ct) {
    var y = Uint8List(16);
    void feedPadded(Uint8List data) {
      for (var off = 0; off < data.length; off += 16) {
        final end = (off + 16 < data.length) ? off + 16 : data.length;
        for (var i = off; i < end; i++) {
          y[i - off] ^= data[i];
        }
        y = _gfMult(y, h);
      }
    }

    feedPadded(aad);
    feedPadded(ct);

    final lenBlock = Uint8List(16);
    final aadBits = aad.length * 8;
    final ctBits = ct.length * 8;
    for (var i = 0; i < 8; i++) {
      lenBlock[7 - i] = (aadBits >> (i * 8)) & 0xff;
      lenBlock[15 - i] = (ctBits >> (i * 8)) & 0xff;
    }
    for (var i = 0; i < 16; i++) {
      y[i] ^= lenBlock[i];
    }
    return _gfMult(y, h);
  }
}
