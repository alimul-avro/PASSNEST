import '../models/vault_record.dart';

const String noSite = 'No website';

const Set<String> _secondLevel = <String>{
  'ac', 'co', 'com', 'edu', 'gov', 'net', 'org', //
};

/// The name of the website an item belongs to, such as `example.com` for
/// `https://login.example.com/a`.
String siteName(VaultRecord record) {
  var address = '';
  for (final field in record.fields) {
    if (field.key == 'website') {
      address = field.value.trim();
    }
  }
  if (address.isEmpty) {
    return noSite;
  }
  if (address.startsWith('androidapp://')) {
    return address.substring('androidapp://'.length);
  }
  final uri =
      Uri.tryParse(address.contains('://') ? address : 'https://$address');
  var host = (uri?.host ?? '').toLowerCase();
  if (host.isEmpty || host.contains('%')) {
    return address.toLowerCase();
  }
  if (RegExp(r'^[\d.]+$').hasMatch(host) || host.contains(':')) {
    return host;
  }
  if (host.startsWith('www.')) {
    host = host.substring(4);
  }
  final parts = host.split('.');
  if (parts.length <= 2) {
    return host;
  }
  final keep =
      parts.last.length == 2 && _secondLevel.contains(parts[parts.length - 2])
          ? 3
          : 2;
  return parts.sublist(parts.length - keep).join('.');
}
