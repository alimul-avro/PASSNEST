/// Safe, offline hostname normalization, Punycode/IDN conversion, and domain
/// matching used by both Android and Windows autofill.
///
/// Security invariants:
///  * Never uses substring matching (`contains`).
///  * Converts internationalized domain names to ASCII Punycode (RFC 3492) so
///    homograph / lookalike domains (e.g. Cyrillic `аpple.com`) never collide
///    with ASCII domains (`apple.com`).
///  * Treats multi-tenant hosting suffixes (`github.io`, `vercel.app`, etc.) as
///    effective public suffixes so `a.github.io` never matches `b.github.io`.
///  * Matches IPv4, IPv6 and `localhost` strictly by exact host.
class DomainMatcher {
  const DomainMatcher._();

  /// Multi-label public suffixes and multi-tenant hosting domains where
  /// subdomains represent independent security boundaries.
  static const Set<String> _multiPartPublicSuffixes = <String>{
    // Country-code second-level domains
    'co.uk', 'org.uk', 'ac.uk', 'gov.uk', 'me.uk', 'net.uk',
    'com.au', 'net.au', 'org.au', 'edu.au', 'gov.au',
    'co.jp', 'ne.jp', 'or.jp', 'ac.jp', 'go.jp',
    'com.br', 'net.br', 'org.br', 'gov.br',
    'com.cn', 'net.cn', 'org.cn', 'gov.cn', 'edu.cn',
    'com.hk', 'org.hk', 'edu.hk', 'gov.hk',
    'com.sg', 'org.sg', 'edu.sg', 'gov.sg',
    'co.in', 'net.in', 'org.in', 'ac.in', 'gov.in',
    'co.nz', 'net.nz', 'org.nz', 'govt.nz',
    'co.za', 'org.za', 'gov.za',
    'com.bd', 'org.bd', 'edu.bd', 'gov.bd', 'net.bd',
    'com.mx', 'org.mx', 'gob.mx',
    'com.tr', 'org.tr', 'gov.tr',
    'com.tw', 'org.tw', 'edu.tw', 'gov.tw',
    'com.ar', 'org.ar', 'gob.ar',
    'co.kr', 'or.kr', 'go.kr',
    'com.my', 'org.my', 'gov.my',
    'com.ph', 'org.ph', 'gov.ph',
    'com.pk', 'org.pk', 'gov.pk',
    'com.ua', 'org.ua', 'gov.ua',
    'co.id', 'or.id', 'go.id',
    'co.il', 'org.il', 'gov.il',
    'com.ng', 'org.ng', 'gov.ng',
    'com.eg', 'org.eg', 'gov.eg',
    'com.sa', 'org.sa', 'gov.sa',
    'com.vn', 'org.vn', 'gov.vn',
    // Multi-tenant hosting platforms (each subdomain is a separate tenant)
    'github.io',
    'gitlab.io',
    'pages.dev',
    'workers.dev',
    'netlify.app',
    'vercel.app',
    'herokuapp.com',
    'appspot.com',
    'firebaseapp.com',
    'web.app',
    'blogspot.com',
    'wordpress.com',
    'azurewebsites.net',
    'cloudfront.net',
    's3.amazonaws.com',
    'amazonaws.com',
    'fly.dev',
    'onrender.com',
    'railway.app',
    'surge.sh',
  };

  /// Well-known Android packages mapped to their official web domains.
  /// Strictly curated — never inferred via unsafe substring checks.
  static const Map<String, List<String>> wellKnownAndroidPackages =
      <String, List<String>>{
    'com.github.android': <String>['github.com'],
    'com.google.android.gm': <String>['google.com', 'gmail.com'],
    'com.google.android.apps.docs': <String>['google.com'],
    'com.twitter.android': <String>['x.com', 'twitter.com'],
    'com.instagram.android': <String>['instagram.com'],
    'com.facebook.katana': <String>['facebook.com'],
    'com.facebook.orca': <String>['facebook.com', 'messenger.com'],
    'com.linkedin.android': <String>['linkedin.com'],
    'com.reddit.frontpage': <String>['reddit.com'],
    'com.discord': <String>['discord.com'],
    'com.spotify.music': <String>['spotify.com'],
    'com.netflix.mediaclient': <String>['netflix.com'],
    'com.amazon.mShop.android.shopping': <String>['amazon.com'],
    'com.microsoft.office.outlook': <String>[
      'outlook.com',
      'live.com',
      'microsoft.com'
    ],
    'com.microsoft.teams': <String>['microsoft.com', 'teams.microsoft.com'],
    'ch.protonmail.android': <String>['proton.me', 'protonmail.com'],
    'me.proton.android.drive': <String>['proton.me', 'protonmail.com'],
    'com.Slack': <String>['slack.com'],
    'com.dropbox.android': <String>['dropbox.com'],
    'com.paypal.android.p2pmobile': <String>['paypal.com'],
    'com.airbnb.android': <String>['airbnb.com'],
    'com.ubercab': <String>['uber.com'],
    'com.ebay.mobile': <String>['ebay.com'],
    'com.pinterest': <String>['pinterest.com'],
    'com.zhiliaoapp.musically': <String>['tiktok.com'],
    'com.snapchat.android': <String>['snapchat.com'],
    'com.twitch.android.app': <String>['twitch.tv'],
    'com.valvesoftware.android.steam.community': <String>[
      'steampowered.com',
      'steamcommunity.com'
    ],
    'com.notion.id': <String>['notion.so'],
    'com.figma.mirror': <String>['figma.com'],
    'com.atlassian.android.jira.core': <String>['atlassian.com'],
    'com.bitwarden.desktop': <String>['bitwarden.com'],
  };

  /// Extracts an `android://` package identifier if [rawUrl] uses the Android
  /// app URI scheme (for example `android://com.example.app` or
  /// `androidapp://com.example.app`).
  static String? extractAndroidPackage(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final lower = trimmed.toLowerCase();
    for (final prefix in const <String>['android://', 'androidapp://']) {
      if (lower.startsWith(prefix)) {
        var pkg = trimmed.substring(prefix.length).trim();
        // Strip optional hash prefix like `android://hash@com.example.app`
        final at = pkg.lastIndexOf('@');
        if (at >= 0) {
          pkg = pkg.substring(at + 1);
        }
        final slash = pkg.indexOf('/');
        if (slash >= 0) {
          pkg = pkg.substring(0, slash);
        }
        if (isValidAndroidPackage(pkg)) {
          return pkg;
        }
      }
    }
    return null;
  }

  static final RegExp _androidPkgPattern =
      RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$');

  static bool isValidAndroidPackage(String value) =>
      _androidPkgPattern.hasMatch(value.trim());

  /// Normalizes a raw URL or bare hostname into a canonical lowercase ASCII
  /// Punycode hostname. Returns `null` if invalid, dangerous, or non-web.
  static String? normalizeHost(String rawInput) {
    var trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    // Reject non-web schemes that must never match web logins.
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('javascript:') ||
        lower.startsWith('data:') ||
        lower.startsWith('file:') ||
        lower.startsWith('about:') ||
        lower.startsWith('chrome:') ||
        lower.startsWith('edge:') ||
        lower.startsWith('brave:') ||
        lower.startsWith('moz-extension:') ||
        lower.startsWith('chrome-extension:') ||
        lower.startsWith('android://') ||
        lower.startsWith('androidapp://')) {
      return null;
    }

    // Reject embedded whitespace or control characters.
    if (RegExp(r'[\s\x00-\x1F]').hasMatch(trimmed)) {
      return null;
    }

    if (!trimmed.contains('://')) {
      trimmed = 'https://$trimmed';
    }

    Uri? uri;
    try {
      uri = Uri.parse(trimmed);
    } on FormatException {
      return null;
    }

    if (uri.hasScheme && uri.scheme != 'http' && uri.scheme != 'https') {
      return null;
    }

    // Extract raw authority host before Uri percent-encodes Unicode so we can
    // run RFC 3492 Punycode cleanly.
    var host = _extractRawHost(trimmed) ?? uri.host;
    host = host.trim().toLowerCase();
    while (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.isEmpty) {
      return null;
    }

    // IPv6 literal
    if (host.startsWith('[') && host.endsWith(']')) {
      final inner = host.substring(1, host.length - 1);
      return inner.contains(':') ? inner : null;
    }
    if (host.contains(':')) {
      // Bare IPv6 address (e.g. ::1)
      return host;
    }

    // Convert IDN labels to ASCII Punycode.
    final labels = host.split('.');
    final asciiLabels = <String>[];
    for (final rawLabel in labels) {
      if (rawLabel.isEmpty) {
        return null;
      }
      final encoded = _encodeDomainLabel(rawLabel);
      if (encoded == null || encoded.isEmpty || encoded.length > 63) {
        return null;
      }
      asciiLabels.add(encoded);
    }

    final normalized = asciiLabels.join('.');
    if (normalized.length > 253) {
      return null;
    }
    return normalized;
  }

  /// Extracts the host portion of `scheme://[userinfo@]host[:port][/path]`
  /// without percent-encoding non-ASCII characters.
  static String? _extractRawHost(String urlWithScheme) {
    final schemeEnd = urlWithScheme.indexOf('://');
    if (schemeEnd < 0) {
      return null;
    }
    var rest = urlWithScheme.substring(schemeEnd + 3);
    // Cut at path / query / fragment
    final endMatch = RegExp(r'[/?#]').firstMatch(rest);
    if (endMatch != null) {
      rest = rest.substring(0, endMatch.start);
    }
    // Strip userinfo if present (note: userinfo@host)
    final atIndex = rest.lastIndexOf('@');
    if (atIndex >= 0) {
      rest = rest.substring(atIndex + 1);
    }
    if (rest.isEmpty) {
      return null;
    }
    if (rest.startsWith('[')) {
      final closeBracket = rest.indexOf(']');
      if (closeBracket < 0) {
        return null;
      }
      return rest.substring(0, closeBracket + 1);
    }
    final colon = rest.lastIndexOf(':');
    if (colon >= 0) {
      final portPart = rest.substring(colon + 1);
      if (RegExp(r'^\d+$').hasMatch(portPart)) {
        rest = rest.substring(0, colon);
      }
    }
    return rest;
  }

  static bool isIpAddress(String host) {
    if (host.contains(':')) {
      return true;
    }
    final parts = host.split('.');
    if (parts.length != 4) {
      return false;
    }
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255) {
        return false;
      }
    }
    return true;
  }

  /// Computes the effective registrable domain (eTLD+1) for a normalized ASCII
  /// host. Returns `null` for IP addresses, `localhost`, single-label hosts, or
  /// bare public suffixes.
  static String? registrableDomain(String normalizedHost) {
    if (normalizedHost.isEmpty ||
        normalizedHost == 'localhost' ||
        isIpAddress(normalizedHost)) {
      return null;
    }
    final labels = normalizedHost.split('.');
    if (labels.length < 2) {
      return null;
    }

    // Check longest matching multi-part public suffix (2 or 3 labels).
    if (labels.length >= 4) {
      final last3 = labels.sublist(labels.length - 3).join('.');
      if (_multiPartPublicSuffixes.contains(last3)) {
        return labels.sublist(labels.length - 4).join('.');
      }
    }
    if (labels.length >= 3) {
      final last2 = labels.sublist(labels.length - 2).join('.');
      if (_multiPartPublicSuffixes.contains(last2)) {
        return labels.sublist(labels.length - 3).join('.');
      }
    }
    // If the entire host IS a multi-part public suffix (e.g. `co.uk` or
    // `github.io`), it has no registrable domain.
    if (_multiPartPublicSuffixes.contains(normalizedHost)) {
      return null;
    }

    return labels.sublist(labels.length - 2).join('.');
  }

  /// Evaluates how safely [savedUrl] matches [targetHost].
  static HostMatchKind matchHost({
    required String targetHost,
    required String savedUrl,
  }) {
    final normalizedTarget = normalizeHost(targetHost);
    final normalizedSaved = normalizeHost(savedUrl);
    if (normalizedTarget == null || normalizedSaved == null) {
      return HostMatchKind.none;
    }

    if (normalizedTarget == normalizedSaved) {
      return HostMatchKind.exactHost;
    }

    // IP addresses and localhost require exact equality only.
    if (normalizedTarget == 'localhost' ||
        normalizedSaved == 'localhost' ||
        isIpAddress(normalizedTarget) ||
        isIpAddress(normalizedSaved)) {
      return HostMatchKind.none;
    }

    // Check registrable domain equality (strict label boundaries).
    final targetReg = registrableDomain(normalizedTarget);
    final savedReg = registrableDomain(normalizedSaved);
    if (targetReg == null || savedReg == null || targetReg != savedReg) {
      return HostMatchKind.none;
    }

    // Both belong to the exact same registrable domain (e.g. `accounts.google.com`
    // and `google.com`, or `www.example.com` and `login.example.com`).
    if (normalizedTarget == 'www.$normalizedSaved' ||
        normalizedSaved == 'www.$normalizedTarget') {
      return HostMatchKind.equivalentWww;
    }

    if (normalizedTarget.endsWith('.$normalizedSaved') ||
        normalizedSaved.endsWith('.$normalizedTarget')) {
      return HostMatchKind.subdomain;
    }

    return HostMatchKind.sameRegistrableDomain;
  }

  /// Encodes a single domain label to lowercase ASCII, using RFC 3492 Punycode
  /// (`xn--...`) when non-ASCII code points are present.
  static String? _encodeDomainLabel(String label) {
    final lower = label.toLowerCase();
    var allAscii = true;
    for (final unit in lower.codeUnits) {
      if (unit > 0x7F) {
        allAscii = false;
        break;
      }
    }
    if (allAscii) {
      if (!RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$').hasMatch(lower)) {
        return null;
      }
      return lower;
    }
    final puny = _punycodeEncode(lower);
    if (puny == null) {
      return null;
    }
    return 'xn--$puny';
  }

  /// RFC 3492 Punycode encoder for a single Unicode label.
  static String? _punycodeEncode(String input) {
    const int base = 36;
    const int tMin = 1;
    const int tMax = 26;
    const int skew = 38;
    const int damp = 700;
    const int initialBias = 72;
    const int initialN = 128;

    final codePoints = input.runes.toList(growable: false);
    final output = StringBuffer();

    var basicCount = 0;
    for (final cp in codePoints) {
      if (cp < 0x80) {
        if (!_isAllowedPunycodeAscii(cp)) {
          return null;
        }
        output.writeCharCode(cp);
        basicCount++;
      }
    }
    var handled = basicCount;
    if (basicCount > 0) {
      output.write('-');
    }

    var n = initialN;
    var delta = 0;
    var bias = initialBias;

    int adapt(int d, int numPoints, bool firstTime) {
      var val = firstTime ? d ~/ damp : d >> 1;
      val += val ~/ numPoints;
      var k = 0;
      while (val > ((base - tMin) * tMax) ~/ 2) {
        val ~/= (base - tMin);
        k += base;
      }
      return k + (((base - tMin + 1) * val) ~/ (val + skew));
    }

    int encodeDigit(int d) {
      if (d < 26) {
        return d + 0x61; // 'a'..'z'
      }
      return d - 26 + 0x30; // '0'..'9'
    }

    while (handled < codePoints.length) {
      var m = 0x110000;
      for (final cp in codePoints) {
        if (cp >= n && cp < m) {
          m = cp;
        }
      }
      if (m == 0x110000) {
        return null;
      }
      delta += (m - n) * (handled + 1);
      n = m;

      for (final cp in codePoints) {
        if (cp < n) {
          delta++;
        } else if (cp == n) {
          var q = delta;
          var k = base;
          while (true) {
            final t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias);
            if (q < t) {
              break;
            }
            output.writeCharCode(encodeDigit(t + ((q - t) % (base - t))));
            q = (q - t) ~/ (base - t);
            k += base;
          }
          output.writeCharCode(encodeDigit(q));
          bias = adapt(delta, handled + 1, handled == basicCount);
          delta = 0;
          handled++;
        }
      }
      delta++;
      n++;
    }
    return output.toString();
  }

  static bool _isAllowedPunycodeAscii(int cp) =>
      (cp >= 0x61 && cp <= 0x7A) || (cp >= 0x30 && cp <= 0x39) || cp == 0x2D;
}

enum HostMatchKind {
  none,
  sameRegistrableDomain,
  subdomain,
  equivalentWww,
  exactHost;

  int get priority {
    switch (this) {
      case HostMatchKind.none:
        return 0;
      case HostMatchKind.sameRegistrableDomain:
        return 1;
      case HostMatchKind.subdomain:
        return 2;
      case HostMatchKind.equivalentWww:
        return 3;
      case HostMatchKind.exactHost:
        return 4;
    }
  }

  bool get isMatch => this != HostMatchKind.none;
}
