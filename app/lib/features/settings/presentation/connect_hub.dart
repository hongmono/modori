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
      setState(() => error = 'https로 시작하는 ts.net 주소를 입력해 주세요.');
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
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          if (isMac) const MacTitleRow(child: SizedBox.shrink()),
          Expanded(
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
                      const Text('Tailscale에 로그인한 뒤 서버를 설치한 컴퓨터에서 받은 주소를 입력해 주세요.'),
                      const SizedBox(height: 24),
                      TextField(
                        controller: address,
                        enabled: !busy,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(labelText: '허브 서버 주소', errorText: error, border: const OutlineInputBorder()),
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
        ],
      ),
    ),
  );
}
