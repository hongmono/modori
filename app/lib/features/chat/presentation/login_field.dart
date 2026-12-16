import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';

enum _Kind { password, credential, other }

// The wire format has no type. Never transliterate arbitrary free text.
_Kind _kind(String name, String label, bool long) {
  if (long) return _Kind.other;
  final title = label.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
  final key = name.replaceAll('_', '');
  if (RegExp(r'^(?:(?:old|new|current|confirm|user|login)?(?:password|passwd|pwd|pw)|pass|passphrase)$').hasMatch(key) ||
      RegExp(r'비밀번호|비번|패스워드|암호|password|passphrase').hasMatch(title)) {
    return _Kind.password;
  }
  if (RegExp(
        r'^(?:id|userid|user|username|login|loginid|account|email|mail|otp|totp|pin|code|authcode|securitycode|verificationcode|verifycode|passcode|otpcode|token|mfa)$',
      ).hasMatch(key) ||
      RegExp(r'아이디|이메일|사용자명|인증번호|인증코드|일회용번호|보안코드|^(?:id|email|username|otp|pin)$').hasMatch(title)) {
    return _Kind.credential;
  }
  return _Kind.other;
}

// Two-set Korean layout, in Unicode choseong, jungseong and jongseong order.
const _initial = 'rRseEfaqQtTdwWczxvg';
const _vowel = ['k', 'o', 'i', 'O', 'j', 'p', 'u', 'P', 'h', 'hk', 'ho', 'hl', 'y', 'n', 'nj', 'np', 'nl', 'b', 'm', 'ml', 'l'];
const _final = [
  '',
  'r',
  'R',
  'rt',
  's',
  'sw',
  'sg',
  'e',
  'f',
  'fr',
  'fa',
  'fq',
  'ft',
  'fx',
  'fv',
  'fg',
  'a',
  'q',
  'qt',
  't',
  'T',
  'd',
  'w',
  'c',
  'z',
  'x',
  'v',
  'g',
];
const _consonant = [
  'r',
  'R',
  'rt',
  's',
  'sw',
  'sg',
  'e',
  'E',
  'f',
  'fr',
  'fa',
  'fq',
  'ft',
  'fx',
  'fv',
  'fg',
  'a',
  'q',
  'Q',
  'qt',
  't',
  'T',
  'd',
  'w',
  'W',
  'c',
  'z',
  'x',
  'v',
  'g',
];

String _keys(int c) {
  if (c >= 0xac00 && c <= 0xd7a3) {
    final n = c - 0xac00;
    return _initial[n ~/ 588] + _vowel[n ~/ 28 % 21] + _final[n % 28];
  }
  if (c >= 0x3131 && c <= 0x314e) return _consonant[c - 0x3131];
  if (c >= 0x314f && c <= 0x3163) return _vowel[c - 0x314f];
  if (c >= 0x1100 && c <= 0x1112) return _initial[c - 0x1100];
  if (c >= 0x1161 && c <= 0x1175) return _vowel[c - 0x1161];
  if (c >= 0x11a8 && c <= 0x11c2) return _final[c - 0x11a7];
  return String.fromCharCode(c);
}

String loginKeys(String text) => text.codeUnits.map(_keys).join();

class _LoginFormatter extends TextInputFormatter {
  const _LoginFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    // The IME replaces its marked text on every keystroke. Wait for commit
    // instead of feeding an expanded syllable back into the composing range.
    if (!newValue.composing.isCollapsed) return newValue;
    final text = loginKeys(newValue.text);
    if (text == newValue.text) return newValue;
    int offset(int index) => index < 0 ? index : loginKeys(newValue.text.substring(0, index)).length;
    final selection = newValue.selection;
    return TextEditingValue(
      text: text,
      selection: selection.copyWith(baseOffset: offset(selection.baseOffset), extentOffset: offset(selection.extentOffset)),
    );
  }
}

class LoginField extends StatefulWidget {
  const LoginField({super.key, required this.name, required this.label, required this.long, required this.optional, required this.save});
  final String name, label;
  final bool long, optional;
  final ValueChanged<String> save;

  @override
  State<LoginField> createState() => _LoginFieldState();
}

class _LoginFieldState extends State<LoginField> {
  final controller = TextEditingController();
  late final kind = _kind(widget.name, widget.label, widget.long);
  bool visible = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  KeyEventResult physicalKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final value = controller.value;
    if (event is KeyUpEvent ||
        event.synthesized ||
        keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        !value.composing.isCollapsed ||
        !value.selection.isValid) {
      return KeyEventResult.ignored;
    }
    // USB HID assigns consecutive codes to A–Z. Leave shortcuts, punctuation,
    // dead keys and non-Korean layouts to the system input client.
    final index = event.physicalKey.usbHidUsage - PhysicalKeyboardKey.keyA.usbHidUsage;
    if (index < 0 || index >= 26) return KeyEventResult.ignored;
    final char = event.character;
    if (char != null && char.isNotEmpty && !RegExp(r'^[a-zA-Zㄱ-ㅣ가-힣ᄀ-ᇂ]$').hasMatch(char)) return KeyEventResult.ignored;
    final upper = keyboard.isShiftPressed != keyboard.lockModesEnabled.contains(KeyboardLockMode.capsLock);
    final letter = char != null && RegExp(r'^[a-zA-Z]$').hasMatch(char) ? char : String.fromCharCode((upper ? 65 : 97) + index);
    final selection = value.selection;
    if (value.text.length - (selection.end - selection.start) < 4000) {
      controller.value = TextEditingValue(
        text: selection.textBefore(value.text) + letter + selection.textAfter(value.text),
        selection: TextSelection.collapsed(offset: selection.start + 1),
      );
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final convert = kind != _Kind.other;
    final field = LabeledInput(
      label: widget.optional ? '${widget.label} (선택)' : widget.label,
      child: TextFormField(
        buildCounter: LabeledInput.counter,
        controller: controller,
        decoration: InputDecoration(
          suffixIcon: kind == _Kind.password
              ? IconButton(
                  tooltip: visible ? '비밀번호 숨기기' : '비밀번호 보기',
                  icon: Icon(visible ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => visible = !visible),
                )
              : null,
        ),
        obscureText: !visible,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        autofillHints: null,
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
        keyboardType: convert ? TextInputType.visiblePassword : TextInputType.text,
        inputFormatters: convert ? const [_LoginFormatter()] : null,
        maxLength: widget.long ? 32000 : 4000,
        validator: (v) {
          if (!widget.optional && (v ?? '').isEmpty) return '입력해 주세요';
          if (convert && loginKeys(v ?? '').length > 4000) return '입력이 너무 길어요.';
          return null;
        },
        // Confirm can run before the platform sends the final commit.
        onSaved: (v) => widget.save(convert ? loginKeys(v ?? '') : v ?? ''),
      ),
    );
    if (!convert) return field;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: isMac ? physicalKey : null,
      onFocusChange: (focused) {
        if (focused || !mounted) return;
        final value = controller.value;
        controller.value = const _LoginFormatter().formatEditUpdate(value, value.copyWith(composing: TextRange.empty));
      },
      child: field,
    );
  }
}
