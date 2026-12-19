import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/musicdl/sources/kuwo_crypto.dart';

void main() {
  test('kuwo query encryption matches musicdl reference', () {
    const query =
        'user=0&corp=kuwo&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk'
        '&p2p=1&type=convert_url2&sig=0&format=mp3&rid=228908';
    expect(
      KuwoCrypto.encryptQuery(query),
      '3HxQnWXTNdQ6RbicYxLOyHAu64fVpKoBz43BshH4RFaGBPBi+8dZdGuvz4Hu9TAfA75CH9prKR/wLP/IiYIvJoWxgCvU/gETNIqiGvqcuuscRcbgESVmpm7oNjCqzuWEIZJuWAS1Zw6vdYHlcEZ102pjSIhT5B3R',
    );
  });
}
