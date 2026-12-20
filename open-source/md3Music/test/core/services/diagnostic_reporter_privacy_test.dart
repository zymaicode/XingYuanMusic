import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/core/services/diagnostic_reporter.dart';

void main() {
  test('诊断上报账号只保留类别，不保留原始 kg id', () {
    expect(DiagnosticReporter.diagnosticAccountLabel('local:guest'), 'guest');
    expect(DiagnosticReporter.diagnosticAccountLabel('guest'), 'guest');
    expect(DiagnosticReporter.diagnosticAccountLabel('kg:123456789'), 'member');
    expect(DiagnosticReporter.diagnosticAccountLabel('member'), 'member');
    expect(DiagnosticReporter.diagnosticAccountLabel(''), 'unknown');
    expect(DiagnosticReporter.diagnosticAccountLabel('weird:id'), 'unknown');
  });
}
