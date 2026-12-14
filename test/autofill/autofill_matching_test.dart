import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/autofill/autofill_matcher.dart';
import 'package:passnest/autofill/autofill_models.dart';
import 'package:passnest/autofill/domain_matcher.dart';
import 'package:passnest/domain/models/record_type.dart';
import 'package:passnest/domain/models/vault_field.dart';
import 'package:passnest/domain/models/vault_record.dart';

import '../helpers/test_support.dart';

void main() {
  group('DomainMatcher safety & normalization', () {
    test(
        'normalizes URLs, ports, paths, trailing dots and rejects dangerous schemes',
        () {
      expect(DomainMatcher.normalizeHost('HTTPS://GitHub.COM:443/login?next=/'),
          'github.com');
      expect(DomainMatcher.normalizeHost('example.com.'), 'example.com');
      expect(DomainMatcher.normalizeHost('javascript:alert(1)'), isNull);
      expect(DomainMatcher.normalizeHost('data:text/html,hi'), isNull);
      expect(DomainMatcher.normalizeHost('chrome://settings'), isNull);
      expect(DomainMatcher.normalizeHost('file:///etc/passwd'), isNull);
      expect(
          DomainMatcher.normalizeHost('android://com.github.android'), isNull);
    });

    test('handles exact, www, subdomain and multi-part public suffixes safely',
        () {
      expect(
        DomainMatcher.matchHost(
          targetHost: 'github.com',
          savedUrl: 'https://github.com/login',
        ),
        HostMatchKind.exactHost,
      );
      expect(
        DomainMatcher.matchHost(
          targetHost: 'www.example.com',
          savedUrl: 'https://example.com',
        ),
        HostMatchKind.equivalentWww,
      );
      expect(
        DomainMatcher.matchHost(
          targetHost: 'accounts.google.com',
          savedUrl: 'https://google.com',
        ),
        HostMatchKind.subdomain,
      );
      expect(
        DomainMatcher.matchHost(
          targetHost: 'login.bbc.co.uk',
          savedUrl: 'https://bbc.co.uk',
        ),
        HostMatchKind.subdomain,
      );
      // Distinct domains sharing a country second-level suffix MUST NOT match.
      expect(
        DomainMatcher.matchHost(
          targetHost: 'evil.co.uk',
          savedUrl: 'https://bbc.co.uk',
        ),
        HostMatchKind.none,
      );
    });

    test(
        'isolates multi-tenant hosting subdomains (github.io, vercel.app, etc.)',
        () {
      expect(
        DomainMatcher.matchHost(
          targetHost: 'attacker.github.io',
          savedUrl: 'https://victim.github.io',
        ),
        HostMatchKind.none,
      );
      expect(
        DomainMatcher.matchHost(
          targetHost: 'app1.vercel.app',
          savedUrl: 'https://app2.vercel.app',
        ),
        HostMatchKind.none,
      );
      expect(
        DomainMatcher.matchHost(
          targetHost: 'victim.github.io',
          savedUrl: 'https://victim.github.io/login',
        ),
        HostMatchKind.exactHost,
      );
    });

    test('rejects lookalike domains and never uses substring matching', () {
      const lookalikes = <String>[
        'github.com.evil.com',
        'evilgithub.com',
        'my-github.com',
        'github.org',
        'github.co',
      ];
      for (final bad in lookalikes) {
        expect(
          DomainMatcher.matchHost(
            targetHost: bad,
            savedUrl: 'https://github.com',
          ),
          HostMatchKind.none,
          reason: '$bad must never match github.com',
        );
      }
    });

    test('handles IDN / Punycode safely and rejects homograph lookalikes', () {
      final puny = DomainMatcher.normalizeHost('https://münchen.de/login');
      expect(puny, 'xn--mnchen-3ya.de');
      expect(
        DomainMatcher.matchHost(
          targetHost: 'münchen.de',
          savedUrl: 'https://xn--mnchen-3ya.de',
        ),
        HostMatchKind.exactHost,
      );

      // Cyrillic 'а' (U+0430) homograph of 'apple.com'
      const homograph = 'https://\u0430pple.com/login';
      expect(DomainMatcher.normalizeHost(homograph), startsWith('xn--'));
      expect(
        DomainMatcher.matchHost(
          targetHost: homograph,
          savedUrl: 'https://apple.com',
        ),
        HostMatchKind.none,
      );
    });

    test('matches IP addresses and localhost strictly by exact host', () {
      expect(
        DomainMatcher.matchHost(
          targetHost: '192.168.1.10',
          savedUrl: 'http://192.168.1.10:8080',
        ),
        HostMatchKind.exactHost,
      );
      expect(
        DomainMatcher.matchHost(
          targetHost: '192.168.1.11',
          savedUrl: 'http://192.168.1.10',
        ),
        HostMatchKind.none,
      );
      expect(
        DomainMatcher.matchHost(
          targetHost: 'localhost',
          savedUrl: 'http://localhost:3000',
        ),
        HostMatchKind.exactHost,
      );
    });
  });

  group('AutofillMatcher credential ranking & Android packages', () {
    test(
        'supports multiple accounts per site and ranks exact + favorites first',
        () {
      final records = <VaultRecord>[
        sampleLogin(
          title: 'GitHub Subdomain',
          username: 'sub@example.com',
          password: 'Sub!Password1',
          website: 'https://gist.github.com',
        ),
        sampleLogin(
          title: 'GitHub Personal',
          username: 'personal@example.com',
          password: 'Pers!Password2',
          website: 'https://github.com',
        ),
        sampleLogin(
          title: 'GitHub Work',
          username: 'work@example.com',
          password: 'Work!Password3',
          website: 'https://github.com/login',
          favorite: true,
        ),
        sampleLogin(
          title: 'Unrelated Site',
          username: 'other@example.com',
          password: 'Other!Password4',
          website: 'https://gitlab.com',
        ),
      ];

      final matches = AutofillMatcher.findMatches(
        query: const AutofillQuery(url: 'https://github.com/session'),
        records: records,
      );

      expect(matches.length, 3);
      expect(matches[0].record.title, 'GitHub Work');
      expect(matches[0].matchType, AutofillMatchType.exactHost);
      expect(matches[1].record.title, 'GitHub Personal');
      expect(matches[2].record.title, 'GitHub Subdomain');
    });

    test('matches Android app packages explicitly and via curated official map',
        () {
      final appRecord = VaultRecord.create(
        type: RecordType.login,
        title: 'Internal App',
      )
          .withFieldValue('username', 'staff@corp.test')
          .withFieldValue('password', 'Corp!Pass99')
          .withFieldValue('website', 'android://com.corp.internal');

      final githubWebRecord = sampleLogin(
        title: 'GitHub Web',
        username: 'octo',
        password: 'Octo!Pass1',
        website: 'https://github.com',
      );

      final customPkgRecord = VaultRecord(
        id: 'custom-pkg-1',
        type: RecordType.login,
        title: 'Custom Pkg',
        fields: const <VaultField>[
          VaultField(
              key: 'username',
              label: 'Username',
              value: 'u1',
              kind: FieldKind.text),
          VaultField(
              key: 'password',
              label: 'Password',
              value: 'P@ss1234',
              kind: FieldKind.secret,
              sensitive: true),
          VaultField(
              key: 'website', label: 'Website', value: '', kind: FieldKind.url),
          VaultField(
              key: 'androidPackage',
              label: 'Android Package',
              value: 'com.demo.banking',
              kind: FieldKind.text,
              isCustom: true),
        ],
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      );

      final all = <VaultRecord>[appRecord, githubWebRecord, customPkgRecord];

      final directMatch = AutofillMatcher.findMatches(
        query: const AutofillQuery(androidPackage: 'com.corp.internal'),
        records: all,
      );
      expect(directMatch.single.matchType, AutofillMatchType.exactPackage);

      final curatedMatch = AutofillMatcher.findMatches(
        query: const AutofillQuery(androidPackage: 'com.github.android'),
        records: all,
      );
      expect(curatedMatch.single.record.title, 'GitHub Web');
      expect(curatedMatch.single.matchType, AutofillMatchType.knownAppDomain);

      final customMatch = AutofillMatcher.findMatches(
        query: const AutofillQuery(androidPackage: 'com.demo.banking'),
        records: all,
      );
      expect(customMatch.single.record.id, 'custom-pkg-1');
    });

    test('resolveCredential refuses cross-domain record IDs', () {
      final github = sampleLogin(
        title: 'GitHub',
        username: 'dev',
        password: 'SecretPassword!9',
        website: 'https://github.com',
      );

      final denied = AutofillMatcher.resolveCredential(
        recordId: github.id,
        query: const AutofillQuery(url: 'https://evil-phishing.example.com'),
        records: <VaultRecord>[github],
      );
      expect(denied, isNull);

      final allowed = AutofillMatcher.resolveCredential(
        recordId: github.id,
        query: const AutofillQuery(url: 'https://github.com/login'),
        records: <VaultRecord>[github],
      );
      expect(allowed, isNotNull);
      expect(allowed!.password, 'SecretPassword!9');
    });
  });
}
