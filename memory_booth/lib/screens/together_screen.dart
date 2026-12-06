import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../main.dart' show fadeRoute;
import '../services/room_code.dart';
import '../services/together_service.dart';
import '../supabase_config.dart';
import '../theme.dart';
import '../widgets/theme_picker.dart';
import 'together_room_screen.dart';

/// Together Booth entry screen: Create a private 6-character room or
/// join an existing room using a room code / share link.
class TogetherScreen extends StatefulWidget {
  final String? initialRoomCode;
  const TogetherScreen({super.key, this.initialRoomCode});

  @override
  State<TogetherScreen> createState() => _TogetherScreenState();
}

class _TogetherScreenState extends State<TogetherScreen> {
  final _nameCtrl = TextEditingController();
  late final _codeCtrl = TextEditingController(text: widget.initialRoomCode ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _createRoom() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final room = await TogetherService.instance.createRoom(
        displayName: _nameCtrl.text,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        fadeRoute(TogetherRoomScreen(roomCode: room.code, initialRoom: room)),
      );
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinRoom() async {
    if (_busy) return;
    final code = normalizeRoomCode(_codeCtrl.text);
    if (!isValidRoomCode(code)) {
      setState(() => _error = 'Please enter a valid 6-character room code (letters & numbers).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final room = await TogetherService.instance.joinRoom(
        roomCode: code,
        displayName: _nameCtrl.text,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        fadeRoute(TogetherRoomScreen(roomCode: room.code, initialRoom: room)),
      );
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyError(Object e) {
    if (e is RoomException) return e.message;
    return e.toString().replaceFirst('Exception: ', '');
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context);
    final configured = TogetherService.isConfigured();
    final hasInitialCode = widget.initialRoomCode != null && widget.initialRoomCode!.isNotEmpty;

    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [t.bgTop, t.bgBottom],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _busy ? null : () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_rounded, color: t.ink),
                    ),
                    Expanded(
                      child: Text(
                        'Together Booth',
                        textAlign: TextAlign.center,
                        style: t.serif(22, style: t.captionItalic ? FontStyle.italic : null),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            hasInitialCode
                                ? 'You\'ve been invited to room ${widget.initialRoomCode}! Enter your name below to join.'
                                : 'Create a private room or enter a 6-character room code to capture memories together in real time.',
                            textAlign: TextAlign.center,
                            style: t.sans(14, color: t.ink.withValues(alpha: 0.85)).copyWith(height: 1.55),
                          ),
                          const SizedBox(height: 18),
                          if (!configured) _setupWarningCard(t),
                          if (_error != null) ...[
                            Container(
                              padding: const EdgeInsets.all(14),
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: t.accent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: t.button),
                              ),
                              child: Text(_error!, style: t.sans(13.5, weight: FontWeight.w600)),
                            ),
                          ],
                          _card(
                            t,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('YOUR NAME', style: t.sans(11, weight: FontWeight.w700, spacing: 2.5)),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _nameCtrl,
                                  enabled: !_busy,
                                  textCapitalization: TextCapitalization.words,
                                  maxLength: 24,
                                  style: t.sans(15, weight: FontWeight.w600),
                                  decoration: _inputDecoration(t, 'e.g. Alex').copyWith(counterText: ''),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          _card(
                            t,
                            highlight: !hasInitialCode,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text('✨', style: TextStyle(fontSize: 22)),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text('Create a Private Room', style: t.serif(20, weight: FontWeight.w700)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Generate a unique 6-character room code and shareable link for another participant.',
                                  style: t.sans(13, color: t.ink.withValues(alpha: 0.78)).copyWith(height: 1.45),
                                ),
                                const SizedBox(height: 14),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: t.button,
                                      foregroundColor: t.onButton,
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                    ),
                                    onPressed: (_busy || !configured) ? null : _createRoom,
                                    icon: _busy
                                        ? SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: t.onButton),
                                          )
                                        : const Icon(Icons.add_circle_outline_rounded, size: 18),
                                    label: Text(
                                      _busy ? 'Setting up room…' : 'Create a Room',
                                      style: t.sans(15, color: t.onButton, weight: FontWeight.w700),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          _card(
                            t,
                            highlight: hasInitialCode,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text('🔑', style: TextStyle(fontSize: 22)),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text('Enter Room Code', style: t.serif(20, weight: FontWeight.w700)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Enter the 6-character code shared by the host to join their session.',
                                  style: t.sans(13, color: t.ink.withValues(alpha: 0.78)),
                                ),
                                const SizedBox(height: 12),
                                TextField(
                                  controller: _codeCtrl,
                                  enabled: !_busy,
                                  textCapitalization: TextCapitalization.characters,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                                    LengthLimitingTextInputFormatter(6),
                                    _UpperCaseFormatter(),
                                  ],
                                  textAlign: TextAlign.center,
                                  style: t.sans(22, weight: FontWeight.w800, spacing: 6),
                                  decoration: _inputDecoration(t, 'A7K9M2'),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: t.ink,
                                      side: BorderSide(color: t.ink, width: 1.5),
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                    ),
                                    onPressed: (_busy || !configured) ? null : _joinRoom,
                                    icon: const Icon(Icons.login_rounded, size: 18),
                                    label: Text('Join a Room', style: t.sans(15, weight: FontWeight.w700)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 22),
                          const ThemePicker(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _setupWarningCard(BoothTheme t) {
    final detail = SupabaseConfig.configurationError ??
        'To sync rooms across devices, pass SUPABASE_URL and SUPABASE_ANON_KEY via --dart-define-from-file=.env.';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.button, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Supabase Setup Needed', style: t.serif(18, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            '$detail Also ensure Anonymous Sign-Ins is enabled and supabase_schema.sql has been executed.',
            style: t.sans(13, color: t.ink.withValues(alpha: 0.85)).copyWith(height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _card(BoothTheme t, {required Widget child, bool highlight = false}) => AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(t.radius.clamp(4.0, 28.0).toDouble()),
          border: Border.all(
            color: highlight ? t.button : t.ink.withValues(alpha: 0.2),
            width: highlight ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(color: t.ink.withValues(alpha: 0.08), blurRadius: 16, offset: const Offset(0, 6)),
          ],
        ),
        child: child,
      );

  InputDecoration _inputDecoration(BoothTheme t, String hint) => InputDecoration(
        hintText: hint,
        hintStyle: t.sans(15, color: t.ink.withValues(alpha: 0.35)),
        filled: true,
        fillColor: t.bgBottom.withValues(alpha: 0.55),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: t.ink.withValues(alpha: 0.25)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: t.ink.withValues(alpha: 0.25)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: t.button, width: 2),
        ),
      );
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
