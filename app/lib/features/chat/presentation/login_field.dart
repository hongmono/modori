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

/// The private dialog of a hub that does not send its own input surface yet.
class LoginField extends StatelessWidget {
  const LoginField({super.key, required this.name, required this.label, required this.long, required this.optional, required this.save});
  final String name, label;
  final bool long, optional;
  final ValueChanged<String> save;

  @override
  Widget build(BuildContext context) {
    final kind = _kind(name, label, long);
    return EntryField(
      label: optional ? '$label (선택)' : label,
      latin: kind != _Kind.other,
      obscured: true,
      reveal: kind == _Kind.password,
      required: !optional,
      maxLength: long ? 32000 : 4000,
      onSaved: save,
    );
  }
}

/// A labeled field. [latin] turns letters typed with the Korean layout into
/// the keys that were pressed. Values reported by [onChanged] and [onSaved]
/// are already converted.
class EntryField extends StatefulWidget {
  const EntryField({
    super.key,
    required this.label,
    this.initial = '',
    this.latin = false,
    this.obscured = false,
    this.reveal = true,
    this.multiline = false,
    this.required = false,
    this.enabled = true,
    this.maxLength = 4000,
    this.onChanged,
    this.onSubmitted,
    this.onSaved,
  });
  final String label, initial;
  final bool latin, obscured, reveal, multiline, required, enabled;
  final int maxLength;
  final ValueChanged<String>? onChanged, onSubmitted, onSaved;

  @override
  State<EntryField> createState() => _EntryFieldState();
}

class _EntryFieldState extends State<EntryField> {
  late final controller = TextEditingController(text: widget.initial)..addListener(changed);
  late String last = widget.initial;
  bool visible = false;

  String read(String? text) => widget.latin ? loginKeys(text ?? '') : text ?? '';

  // Keys handled below change the controller without calling the field's onChanged.
  void changed() {
    final text = read(controller.text);
    if (text == last) return;
    last = text;
    widget.onChanged?.call(text);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  KeyEventResult physicalKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final value = controller.value;
    if (!widget.enabled ||
        event is KeyUpEvent ||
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
    if (value.text.length - (selection.end - selection.start) < widget.maxLength) {
      controller.value = TextEditingValue(
        text: selection.textBefore(value.text) + letter + selection.textAfter(value.text),
        selection: TextSelection.collapsed(offset: selection.start + 1),
      );
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final private = widget.obscured || widget.latin;
    final multiline = widget.multiline && !widget.obscured;
    final field = LabeledInput(
      label: widget.label.isEmpty ? null : widget.label,
      child: TextFormField(
        buildCounter: LabeledInput.counter,
        controller: controller,
        enabled: widget.enabled,
        decoration: InputDecoration(
          suffixIcon: widget.obscured && widget.reveal
              ? IconButton(
                  tooltip: visible ? '비밀번호 숨기기' : '비밀번호 보기',
                  icon: Icon(visible ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => visible = !visible),
                )
              : null,
        ),
        obscureText: widget.obscured && !visible,
        autocorrect: !private,
        enableSuggestions: !private,
        enableIMEPersonalizedLearning: !private,
        autofillHints: null,
        smartDashesType: private ? SmartDashesType.disabled : null,
        smartQuotesType: private ? SmartQuotesType.disabled : null,
        keyboardType: widget.latin
            ? TextInputType.visiblePassword
            : multiline
            ? TextInputType.multiline
            : TextInputType.text,
        inputFormatters: widget.latin ? const [_LoginFormatter()] : null,
        minLines: multiline ? 2 : null,
        maxLines: multiline ? 6 : 1,
        maxLength: widget.maxLength,
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        validator: (v) {
          if (widget.required && (widget.obscured ? v ?? '' : (v ?? '').trim()).isEmpty) return '입력해 주세요';
          if (widget.latin && read(v).length > widget.maxLength) return '입력이 너무 길어요.';
          return null;
        },
        onFieldSubmitted: widget.onSubmitted == null ? null : (v) => widget.onSubmitted!(read(v)),
        // Confirm can run before the platform sends the final commit.
        onSaved: (v) => widget.onSaved?.call(read(v)),
      ),
    );
    if (!widget.latin) return field;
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
