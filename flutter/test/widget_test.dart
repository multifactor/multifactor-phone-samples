// The sample's own rules, on its real code: the value's fingerprint (the shared
// test vector), the return taken from the sheet's result, a return with no
// receipt read as nothing shared, the receipt and the value sent in a body,
// a return taken only for its own request, once, within 10 minutes, and the
// screen's words before and after a share.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multifactor_phone_sample/connect.dart';
import 'package:multifactor_phone_sample/main.dart';

const portal = 'prt_K8wR2nX5vL1c';
const receipt = 'NjTT6VZ32NM0XEV2OtIKBJOecDyZkUp4Z3xwfzMqLRw';
const returned = 'https://samples.example/multifactor/return?portal=$portal&receipt=$receipt';

void main() {
  test("the fingerprint is the SHA-384 of the value's bytes", () {
    // packages/shared/lib/crypto/platform/cases.json, "confirm".
    expect(
      AppValue.fingerprintOf('zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs'),
      'mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc',
    );
  });

  test('each value is 32 fresh bytes', () {
    final one = AppValue.make();
    final two = AppValue.make();
    expect(fromBase64url(one.value), hasLength(32));
    expect(one.value, isNot(two.value));
    expect(one.fingerprint, hasLength(64));
  });

  test('the return gives the portal and the receipt', () {
    expect(readReturn(returned, portal), const Shared(portal, receipt));
  });

  test('a return with no receipt, or Cancel, is nothing shared', () {
    expect(readReturn('https://samples.example/multifactor/return?portal=$portal', portal), const NothingShared());
    expect(readReturn('https://samples.example/multifactor/return?portal=$portal&receipt=', portal), const NothingShared());
    expect(readReturn(null, portal), const NothingShared());
  });

  test('a return for another portal is nothing shared', () {
    expect(readReturn(returned, 'prt_other0000000'), const NothingShared());
  });

  test('a return is taken for its own request, once, within 10 minutes', () {
    final opened = DateTime(2026, 12, 11, 10);
    final pending = PendingRequest(portal, opened);
    expect(pending.accept(returned, opened.add(const Duration(minutes: 1))), const Shared(portal, receipt));
    expect(pending.accept(returned, opened.add(const Duration(minutes: 2))), isNull);
    expect(PendingRequest('prt_other0000000', opened).accept(returned, opened), isNull);
    expect(PendingRequest(portal, opened).accept(returned, opened.add(tenMinutes + const Duration(seconds: 1))), isNull);
  });

  test('the receipt and the value go in a body', () {
    final call = confirmCall('https://samples.example', portal, receipt, 'zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs');
    expect(call.url.toString(), 'https://samples.example/confirm');
    expect(call.url.query, isEmpty);
    expect(Call.headers['content-type'], 'application/json');
    expect(jsonDecode(call.body), {
      'portal': portal,
      'receipt': receipt,
      'app_value': 'zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs',
    });
  });

  test('the portal is made with the fingerprint only', () {
    final call = portalCall('https://samples.example', 'mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc');
    expect(call.url.toString(), 'https://samples.example/portal');
    expect(jsonDecode(call.body), {'app_value_fingerprint': 'mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc'});
  });

  test('the confirm answer is read', () {
    final connected = readConnected({'service': 'Amazon', 'access': 'full', 'expires_at': '2026-12-12T22:30:00.000Z'});
    expect(connected.service, 'Amazon');
    expect(connected.expiresAt, DateTime.utc(2026, 12, 12, 22, 30));
    expect(readConnected({'service': 'Amazon', 'access': 'full', 'expires_at': null}).expiresAt, isNull);
  });

  test('the access line says the level and the end', () {
    final now = DateTime(2026, 12, 11, 10); // Fri 10:00 AM, where the phone is
    final tomorrow = DateTime(2026, 12, 12, 14, 30); // Sat 2:30 PM
    expect(accessLine('full', tomorrow, now: now), 'Full access, until tomorrow at 2:30 PM');
    expect(accessLine('read_only', DateTime(2026, 12, 11, 11), now: now), 'Read-only access, until today at 11:00 AM');
    expect(accessLine('full', DateTime(2026, 12, 15, 14, 30), now: now), 'Full access, until Tue, Dec 15 at 2:30 PM');
    expect(accessLine('read_write', null, now: now), 'Read and write access');
  });

  testWidgets('the screen before a share has the one button', (tester) async {
    await tester.pumpWidget(const SampleApp());
    expect(find.widgetWithText(FilledButton, 'Connect with Multifactor'), findsOneWidget);
    expect(find.textContaining('is connected'), findsNothing);
  });

  testWidgets('the screen after a share says what the server confirmed', (tester) async {
    final connected = Connected('Amazon', 'full', DateTime.now().add(const Duration(days: 1)));
    await tester.pumpWidget(SampleApp(initial: Done(connected)));
    expect(find.text('Amazon is connected'), findsOneWidget);
    expect(find.textContaining('Full access, until tomorrow at'), findsOneWidget);
    expect(find.text('You can also stop sharing in Multifactor.'), findsOneWidget);
  });

  testWidgets('the screen after Cancel says nothing was shared', (tester) async {
    await tester.pumpWidget(const SampleApp(initial: NothingWasShared()));
    expect(find.text('Nothing was shared'), findsOneWidget);
  });
}
