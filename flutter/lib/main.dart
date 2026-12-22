// The sample's one screen: a button that connects an account through
// Multifactor's window, then what the server's confirm answered. The words
// on it are this sample developer's own.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

import 'connect.dart';

/// The samples' server (../server). Yours here.
const serverHost = 'phone-samples.example.com';
const server = 'https://$serverHost';

void main() => runApp(const SampleApp());

sealed class ScreenState {
  const ScreenState();
}

final class Ready extends ScreenState {
  const Ready();
}

final class Working extends ScreenState {
  const Working();
}

final class Done extends ScreenState {
  const Done(this.connected);
  final Connected connected;
}

final class NothingWasShared extends ScreenState {
  const NothingWasShared();
}

Future<Map<String, dynamic>> send(Call call) async {
  final response = await http.post(call.url, headers: Call.headers, body: call.body);
  if (response.statusCode != 200) throw Exception('The server answered ${response.statusCode}');
  return jsonDecode(response.body) as Map<String, dynamic>;
}

/// Opens the window and confirms what the person shared.
Future<ScreenState> connect() async {
  // The app's one-time value: 32 random bytes, kept in memory for this request.
  final appValue = AppValue.make();
  final portal = await send(portalCall(server, appValue.fingerprint));
  final pending = PendingRequest(portal['portal'] as String, DateTime.now());

  // multifactor-docs:start open-sheet
  // Open the window in the phone's own browser sheet: the shared kind, never
  // a private one and never a web view of the app's own.
  String? returned;
  try {
    returned = await FlutterWebAuth2.authenticate(
      url: portal['url'] as String,
      callbackUrlScheme: 'https',
      options: const FlutterWebAuth2Options(
        httpsHost: serverHost,
        httpsPath: returnPath,
        preferEphemeral: false,
      ),
    );
  } on PlatformException catch (error) {
    if (error.code != 'CANCELED') rethrow;
    returned = null; // Cancel: nothing was shared.
  }
  // multifactor-docs:end

  // multifactor-docs:start take-return
  // Take the portal and the receipt only from the sheet's own result, for
  // this request, once, then confirm on your server with the receipt and
  // the app's value.
  final taken = pending.accept(returned, DateTime.now());
  if (taken == null) return const NothingWasShared();
  final answer = await send(confirmCall(server, taken.portal, taken.receipt, appValue.value));
  // multifactor-docs:end
  return Done(readConnected(answer));
}

class SampleApp extends StatelessWidget {
  const SampleApp({super.key, this.initial = const Ready()});

  final ScreenState initial;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Phone sample',
        theme: ThemeData(useMaterial3: true, brightness: Brightness.light),
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: SampleScreen(initial: initial),
      );
}

class SampleScreen extends StatefulWidget {
  const SampleScreen({super.key, this.initial = const Ready()});

  final ScreenState initial;

  @override
  State<SampleScreen> createState() => _SampleScreenState();
}

class _SampleScreenState extends State<SampleScreen> {
  late ScreenState state = widget.initial;

  Future<void> onConnect() async {
    setState(() => state = const Working());
    ScreenState next;
    try {
      next = await connect();
    } catch (_) {
      next = const NothingWasShared();
    }
    if (mounted) setState(() => state = next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final current = state;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              if (current is Done) ...[
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${current.connected.service} is connected',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        accessLine(current.connected.access, current.connected.expiresAt),
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'You can also stop sharing in Multifactor.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ],
              if (current is NothingWasShared)
                const Text('Nothing was shared', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const Spacer(),
              FilledButton(
                onPressed: current is Working ? null : onConnect,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text('Connect with Multifactor'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
