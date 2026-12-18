import 'package:modori/core/ui/surface.dart';
import 'package:flutter/material.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';

import '../data/hub_address.dart';

class ConnectHub extends StatefulWidget {
  const ConnectHub({super.key});
  @override
  State<ConnectHub> createState() => _ConnectHubState();
}

class _ConnectHubState extends State<ConnectHub> {
  final address = TextEditingController(text: AppState.initialServer);
  bool busy = false;
  String? error;

  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  Future<void> connect() async {
    if (busy) return;
    final url = hubOrigin(address.text);
    if (url == null) {
      setState(() => error = '허브 이름(…ts.net)이나 설치할 때 나온 주소를 넣어 주세요.');
      return;
    }
    setState(() {
      error = null;
      busy = true;
    });
    try {
      await readApp(context).connectServer(url);
    } catch (_) {
      if (mounted) setState(() => error = '주소와 Tailscale 로그인 계정을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => MacWindowPage(
    child: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('허브에 연결', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  const Text('허브를 설치할 때 나온 주소나 허브 이름(내-컴퓨터.….ts.net)만 넣어도 돼요. 포트를 적지 않으면 기본 포트로 연결해요. 이 기기도 같은 계정으로 Tailscale에 로그인해 있어야 해요.'),
                  const SizedBox(height: 24),
                  TextField(
                    key: const ValueKey('hub-address'),
                    controller: address,
                    enabled: !busy,
                    keyboardType: TextInputType.url,
                    decoration: floatField(context, InputDecoration(labelText: '허브 주소', hintText: '내-컴퓨터.tail1234.ts.net', errorText: error), radius: 16),
                    onSubmitted: (_) => connect(),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: busy ? null : connect, child: Text(busy ? '확인 중…' : '연결하기')),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
