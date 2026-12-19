import 'dart:convert';

/// 酷我 musicUrl 查询的 DES-类 64 位加密实现。
///
/// 从 musicdl 的 KUWO 工具逻辑移植（只保留查询加密能力，不复制下载/歌词流程）。
/// 加密算法使用自建 64-bit 位变换，因此采用 BigInt 保证与参考实现的位宽一致。
class KuwoCrypto {
  KuwoCrypto._();

  static const List<int> _arrayLs = [1,1,2,2,2,2,2,2,1,2,2,2,2,2,2,1];
  static const List<int> _arrayLsMask = [0,1048577,3145731];
  static const List<int> _arrayE = [31,0,1,2,3,4,-1,-1,3,4,5,6,7,8,-1,-1,7,8,9,10,11,12,-1,-1,11,12,13,14,15,16,-1,-1,15,16,17,18,19,20,-1,-1,19,20,21,22,23,24,-1,-1,23,24,25,26,27,28,-1,-1,27,28,29,30,31,30,-1,-1];
  static const List<int> _arrayIp1 = [39,7,47,15,55,23,63,31,38,6,46,14,54,22,62,30,37,5,45,13,53,21,61,29,36,4,44,12,52,20,60,28,35,3,43,11,51,19,59,27,34,2,42,10,50,18,58,26,33,1,41,9,49,17,57,25,32,0,40,8,48,16,56,24];
  static const List<int> _arrayIp2 = [57,49,41,33,25,17,9,1,59,51,43,35,27,19,11,3,61,53,45,37,29,21,13,5,63,55,47,39,31,23,15,7,56,48,40,32,24,16,8,0,58,50,42,34,26,18,10,2,60,52,44,36,28,20,12,4,62,54,46,38,30,22,14,6];
  static const List<int> _arrayP = [15,6,19,20,28,11,27,16,0,14,22,25,4,17,30,9,1,7,23,13,31,26,2,8,18,12,29,5,21,10,3,24];
  static const List<int> _arrayPc1 = [56,48,40,32,24,16,8,0,57,49,41,33,25,17,9,1,58,50,42,34,26,18,10,2,59,51,43,35,62,54,46,38,30,22,14,6,61,53,45,37,29,21,13,5,60,52,44,36,28,20,12,4,27,19,11,3];
  static const List<int> _arrayPc2 = [13,16,10,23,0,4,-1,-1,2,27,14,5,20,9,-1,-1,22,18,11,3,25,7,-1,-1,15,6,26,19,12,1,-1,-1,40,51,30,36,46,54,-1,-1,29,39,50,44,32,47,-1,-1,43,48,38,55,33,52,-1,-1,45,41,49,35,28,31,-1,-1];
  static const List<List<int>> _sbox = [[14,4,3,15,2,13,5,3,13,14,6,9,11,2,0,5,4,1,10,12,15,6,9,10,1,8,12,7,8,11,7,0,0,15,10,5,14,4,9,10,7,8,12,3,13,1,3,6,15,12,6,11,2,9,5,0,4,2,11,14,1,7,8,13],[15,0,9,5,6,10,12,9,8,7,2,12,3,13,5,2,1,14,7,8,11,4,0,3,14,11,13,6,4,1,10,15,3,13,12,11,15,3,6,0,4,10,1,7,8,4,11,14,13,8,0,6,2,15,9,5,7,1,10,12,14,2,5,9],[10,13,1,11,6,8,11,5,9,4,12,2,15,3,2,14,0,6,13,1,3,15,4,10,14,9,7,12,5,0,8,7,13,1,2,4,3,6,12,11,0,13,5,14,6,8,15,2,7,10,8,15,4,9,11,5,9,0,14,3,10,7,1,12],[7,10,1,15,0,12,11,5,14,9,8,3,9,7,4,8,13,6,2,1,6,11,12,2,3,0,5,14,10,13,15,4,13,3,4,9,6,10,1,12,11,0,2,5,0,13,14,2,8,15,7,4,15,1,10,7,5,6,12,11,3,8,9,14],[2,4,8,15,7,10,13,6,4,1,3,12,11,7,14,0,12,2,5,9,10,13,0,3,1,11,15,5,6,8,9,14,14,11,5,6,4,1,3,10,2,12,15,0,13,2,8,5,11,8,0,15,7,14,9,4,12,7,10,9,1,13,6,3],[12,9,0,7,9,2,14,1,10,15,3,4,6,12,5,11,1,14,13,0,2,8,7,13,15,5,4,10,8,3,11,6,10,4,6,11,7,9,0,6,4,2,13,1,9,15,3,8,15,3,1,14,12,5,11,0,2,12,14,7,5,10,8,13],[4,1,3,10,15,12,5,0,2,11,9,6,8,7,6,9,11,4,12,15,0,3,10,5,14,13,7,8,13,14,1,2,13,6,14,9,4,1,2,14,11,13,5,0,1,10,8,3,0,11,3,5,9,4,15,2,7,8,12,15,10,7,6,12],[13,7,10,0,6,9,5,15,8,4,3,10,11,14,12,5,2,11,9,6,15,12,0,3,4,1,14,13,1,2,7,8,1,2,12,15,10,4,0,3,13,14,6,9,7,8,9,6,15,1,5,12,3,10,14,5,8,7,11,0,4,13,2,11]];

  static final BigInt _mask64 = (BigInt.one << 64) - BigInt.one;
  static final BigInt _mask32 = (BigInt.one << 32) - BigInt.one;

  static String encryptQuery(String query) =>
      base64.encode(_encrypt(utf8.encode(query)));

  static BigInt _u64(BigInt value) => value & _mask64;
  static BigInt _u32(BigInt value) => value & _mask32;

  static BigInt _bitTransform(List<int> array, int count, BigInt value) {
    var out = BigInt.zero;
    for (var i = 0; i < count; i++) {
      final src = array[i];
      if (src >= 0 && (value & (BigInt.one << src)) != BigInt.zero) {
        out |= BigInt.one << i;
      }
    }
    return _u64(out);
  }

  static BigInt _bytesToLeBigInt(List<int> bytes) {
    var out = BigInt.zero;
    for (var i = 0; i < bytes.length && i < 8; i++) {
      out |= BigInt.from(bytes[i] & 0xff) << (i * 8);
    }
    return _u64(out);
  }

  static List<BigInt> _subkeys(BigInt key, int mode) {
    var l = _bitTransform(_arrayPc1, 56, key);
    final states = <BigInt>[];
    for (var i = 0; i < 16; i++) {
      final r = _arrayLs[i];
      final mask = BigInt.from(_arrayLsMask[r]);
      final a = _u64((l & mask) << (28 - r));
      final b = _u64((l & (_mask64 ^ mask)) >> r);
      l = _u64(a | b);
      states.add(l);
    }
    final longs = states.map((s) => _bitTransform(_arrayPc2, 64, s)).toList();
    if (mode == 1) return longs.reversed.toList(growable: false);
    return longs;
  }

  static BigInt _des64(List<BigInt> longs, BigInt value) {
    final ip = _bitTransform(_arrayIp2, 64, value);
    var left = _u32(ip);
    var right = _u32(ip >> 32);
    for (var i = 0; i < 16; i++) {
      final r = _bitTransform(_arrayE, 64, right) ^ longs[i];
      final pR = List<int>.generate(
        8,
        (j) => ((r >> (j * 8)) & BigInt.from(0xff)).toInt(),
        growable: false,
      );
      var sOut = BigInt.zero;
      for (var sbi = 7; sbi >= 0; sbi--) {
        sOut = (sOut << 4) | BigInt.from(_sbox[sbi][pR[sbi]] & 0xf);
      }
      final next = _u32(left ^ _u32(_bitTransform(_arrayP, 32, sOut)));
      left = right;
      right = next;
    }
    final swapped = [right, left];
    final out = ((swapped[1] << 32) & _mask64) | (swapped[0] & _mask32);
    return _u64(_bitTransform(_arrayIp1, 64, out));
  }

  static List<int> _encrypt(List<int> message) {
    final key = _bytesToLeBigInt(utf8.encode('ylzsxkwm'));
    final keys = _subkeys(key, 0);
    final full = message.length ~/ 8;
    final remainder = message.length % 8;
    final padLength = remainder == 0 ? 8 : 8 - remainder;
    final padded = <int>[...message, ...List<int>.filled(padLength, 0)];
    final out = <int>[];
    for (var blockIndex = 0; blockIndex <= full; blockIndex++) {
      final offset = blockIndex * 8;
      if (offset + 8 > padded.length) break;
      final block = _bytesToLeBigInt(padded.sublist(offset, offset + 8));
      final encrypted = _des64(keys, block);
      for (var j = 0; j < 8; j++) {
        out.add(((encrypted >> (j * 8)) & BigInt.from(0xff)).toInt());
      }
    }
    return out;
  }
}
