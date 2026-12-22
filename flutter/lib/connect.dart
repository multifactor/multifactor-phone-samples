// What the sample does to connect an account, apart from its screen: the
// one-time value, the two calls to its server, and reading the sheet's
// return. main.dart opens the sheet with them. Plain Dart, so the tests run
// it as it is.

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// The return link the app's settings list, on the server's host.
const returnPath = '/multifactor/return';

/// How long a request stays open for its return: the window's own time to confirm.
const tenMinutes = Duration(minutes: 10);

String base64url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> fromBase64url(String text) => base64Url.decode(base64Url.normalize(text));

/// The app's one-time value: 32 random bytes, kept in memory for one request.
/// Its server is given only the fingerprint; the value itself goes with the
/// receipt, so only this copy of the app can finish the request it started.
class AppValue {
  AppValue(this.value);

  factory AppValue.make() {
    final random = Random.secure();
    return AppValue(base64url(List<int>.generate(32, (_) => random.nextInt(256))));
  }

  /// base64url, 43 characters.
  final String value;

  /// base64url of the SHA-384 of its bytes: what the portal is made with.
  String get fingerprint => fingerprintOf(value);

  static String fingerprintOf(String value) => base64url(sha384.convert(fromBase64url(value)).bytes);
}

/// What the sheet returned.
sealed class SheetReturn {
  const SheetReturn();
}

/// The person pressed Share: the portal and the one-time receipt.
final class Shared extends SheetReturn {
  const Shared(this.portal, this.receipt);
  final String portal;
  final String receipt;

  @override
  bool operator ==(Object other) => other is Shared && other.portal == portal && other.receipt == receipt;

  @override
  int get hashCode => Object.hash(portal, receipt);
}

/// Cancel, or a return with no receipt: nothing was shared.
final class NothingShared extends SheetReturn {
  const NothingShared();

  @override
  bool operator ==(Object other) => other is NothingShared;

  @override
  int get hashCode => 0;
}

/// Reads `portal` and `receipt` from the sheet's own result. A return for
/// another portal than the one this app opened, or with no receipt, is
/// nothing shared.
SheetReturn readReturn(String? returned, String openedPortal) {
  final query = returned == null ? null : Uri.tryParse(returned)?.queryParameters;
  final receipt = query?['receipt'];
  if (query == null || query['portal'] != openedPortal || receipt == null || receipt.isEmpty) {
    return const NothingShared();
  }
  return Shared(openedPortal, receipt);
}

/// The request this app has open: the only one a return may finish. On a
/// browser with no Auth Tab the return comes back as an App Link, which any
/// page could open; so a return is taken only for this request's portal,
/// once, within 10 minutes of opening it, and dropped otherwise.
class PendingRequest {
  PendingRequest(this.portal, this.openedAt);

  final String portal;
  final DateTime openedAt;
  bool _finished = false;

  Shared? accept(String? returned, DateTime now) {
    if (_finished || now.isBefore(openedAt) || now.difference(openedAt) > tenMinutes) return null;
    final taken = readReturn(returned, portal);
    if (taken is! Shared) return null;
    _finished = true;
    return taken;
  }
}

/// A call to the server, as it goes.
class Call {
  const Call(this.url, this.body);
  final Uri url;
  final String body;
  static const headers = {'content-type': 'application/json'};
}

/// POST /portal, with the value's fingerprint in the body.
Call portalCall(String server, String fingerprint) =>
    Call(Uri.parse('$server/portal'), jsonEncode({'app_value_fingerprint': fingerprint}));

/// POST /confirm, with the receipt and the value itself in the body, never in an address.
Call confirmCall(String server, String portal, String receipt, String appValue) => Call(
      Uri.parse('$server/confirm'),
      jsonEncode({'portal': portal, 'receipt': receipt, 'app_value': appValue}),
    );

/// What the server's confirm answered.
class Connected {
  const Connected(this.service, this.access, this.expiresAt);
  final String service;
  final String access;
  final DateTime? expiresAt;
}

Connected readConnected(Map<String, dynamic> answer) => Connected(
      answer['service'] as String,
      answer['access'] as String,
      answer['expires_at'] == null ? null : DateTime.parse(answer['expires_at'] as String),
    );

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The result's second line, in the sample developer's own words:
/// "Full access, until tomorrow at 2:30 PM". In the phone's own time zone.
String accessLine(String access, DateTime? expiresAt, {DateTime? now}) {
  final level = switch (access) {
    'read_only' => 'Read-only access',
    'read_write' => 'Read and write access',
    'full' => 'Full access',
    _ => 'Custom access',
  };
  if (expiresAt == null) return level;
  final end = expiresAt.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final hour = end.hour % 12 == 0 ? 12 : end.hour % 12;
  final at = '$hour:${end.minute.toString().padLeft(2, '0')} ${end.hour < 12 ? 'AM' : 'PM'}';
  bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  if (sameDay(end, today)) return '$level, until today at $at';
  if (sameDay(end, DateTime(today.year, today.month, today.day + 1))) return '$level, until tomorrow at $at';
  return '$level, until ${_weekdays[end.weekday - 1]}, ${_months[end.month - 1]} ${end.day} at $at';
}
