import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/domain/models/vault_category.dart';
import 'package:passnest/domain/models/vault_document.dart';
import 'package:passnest/domain/otp/otp_setup.dart';
import 'package:passnest/export/csv_export.dart';

import '../helpers/test_support.dart';

void main() {
  test('writes the columns of KeePassXC, and quotes what needs it', () {
    final work = VaultCategory.create('Work');
    final mail = VaultCategory.create('Mail', parentId: work.id);
    final login = sampleLogin(
      title: 'A "quoted", name',
      password: 'a,b"c',
      notes: 'two\nlines',
      categoryId: mail.id,
    );
    final document = VaultDocument.empty()
      ..categories.addAll(<VaultCategory>[work, mail])
      ..records.add(login.copyWith(
          fields: <dynamic>[
        ...login.fields,
        OtpSetup.toField('JBSWY3DPEHPK3PXP'),
      ].cast()))
      ..trash.add(sampleLogin(title: 'Deleted'));
    final text = CsvExport.write(document);
    expect(
        text,
        startsWith(
            '"Group","Title","Username","Password","URL","Notes","TOTP","Icon","Last Modified","Created"\r\n'
            '"Root/Work/Mail","A ""quoted"", name","octocat@example.com","a,b""c","https://github.com","two\nlines","otpauth://totp/'));
    expect(text, contains('secret=JBSWY3DPEHPK3PXP'));
    expect(
        text, matches(RegExp(r',"[-\dT:]{19}Z","2026-01-02T03:04:05Z"\r\n$')));
    expect(text, isNot(contains('Deleted')));
  });
}
