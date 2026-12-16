import 'package:flutter/material.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/ui/widgets.dart';

// The empty state of the approval inbox.
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key, required this.edge, this.onMenu});
  final double edge;
  final VoidCallback? onMenu;

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  static const _selection = ValueKey('approval-section');
  late bool _history = PageStorage.maybeOf(context)?.readState(context, identifier: _selection) as bool? ?? false;

  void _select(bool history) {
    PageStorage.maybeOf(context)?.writeState(context, history, identifier: _selection);
    setState(() => _history = history);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (isMac)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              MacFilter(label: '대기', selected: !_history, onTap: () => _select(false)),
              MacFilter(label: '기록', selected: _history, onTap: () => _select(true)),
            ],
          ),
        )
      else ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: PageHeader(title: '승인', onMenu: widget.onMenu),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(widget.edge - 12, 0, 8, 4),
          child: PillTabs<bool>(items: const [(false, '대기'), (true, '기록')], selected: _history, onSelect: _select),
        ),
      ],
      Expanded(
        child: isMac
            ? Center(
                child: SingleChildScrollView(
                  child: MacEmpty(
                    icon: _history ? Symbols.history : Symbols.verified_user,
                    title: _history ? '승인 기록 없음' : '승인 대기 없음',
                    detail: '보내기·배포·결제·삭제 같은 일은 여기서 승인하게 돼요. 승인함은 다음 단계에서 열려요.',
                  ),
                ),
              )
            : ListView(
                key: PageStorageKey('approvals-$_history'),
                padding: EdgeInsets.fromLTRB(widget.edge, 20, widget.edge, 24),
                children: [
                  DashedEmpty(
                    icon: _history ? Symbols.history : Symbols.verified_user,
                    title: _history ? '승인 기록 없음' : '승인 대기 없음',
                    body: '보내기·배포·결제·삭제 같은 일은 여기서 승인하게 돼요. 승인함은 다음 단계에서 열려요.',
                  ),
                ],
              ),
      ),
    ],
  );
}
