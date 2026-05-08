
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../../core/theme/app_colors.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/animated_background.dart';
import '../../services/api_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Main chat screen
// ─────────────────────────────────────────────────────────────────────────────
class AIChatScreen extends StatefulWidget {
  const AIChatScreen({super.key});
  @override
  State<AIChatScreen> createState() => _AIChatScreenState();
}

class _AIChatScreenState extends State<AIChatScreen>
    with TickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechEnabled = false;

  final FlutterTts _tts = FlutterTts();
  String? _speakingId;

  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  bool isLoading = false;
  List<Map<String, String>> _history = [];
  List<Map<String, String>> _messages = [
    {
      'role': 'ai',
      'id': 'welcome',
      'text': '👋 Hello! I\'m **DevOpsGPT AI**\n\n'
          'I have access to your real server data. Ask me:\n'
          '• *"Summarize my alerts"*\n'
          '• *"What\'s wrong with my servers?"*\n'
          '• *"Why is CPU high?"*\n'
          '• *"Show recent logs"*\n\n'
          '🎤 Tap the **mic button** to speak your question!',
    }
  ];

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 1.0, end: 1.3).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
    _initSpeech();
    _initTts();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _speech.stop();
    _tts.stop();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initSpeech() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      if (mounted) setState(() => _speechEnabled = false);
      return;
    }
    final ok = await _speech.initialize(
      onError: (e) => debugPrint('STT error: $e'),
      debugLogging: false,
    );
    if (mounted) setState(() => _speechEnabled = ok);
  }

  Future<void> _initTts() async {
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(0.48);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);
    _tts.setCompletionHandler(() {
      if (mounted) setState(() => _speakingId = null);
    });
    _tts.setCancelHandler(() {
      if (mounted) setState(() => _speakingId = null);
    });
    _tts.setErrorHandler((_) {
      if (mounted) setState(() => _speakingId = null);
    });
  }

  // Strip markdown so TTS reads cleanly
  static String stripMd(String t) => t
      .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'\*(.+?)\*'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'`(.+?)`'), (m) => m[1] ?? '')
      .replaceAllMapped(RegExp(r'\[(.+?)\]\(.+?\)'), (m) => m[1] ?? '')
      .replaceAll(RegExp(r'#+\s?'), '')
      .replaceAll(RegExp(r'^\s*[-*]\s', multiLine: true), '')
      .replaceAll(RegExp(r'\bi-[0-9a-f]{8,17}\b'), '')
      .replaceAll('•', '').replaceAll('`', '')
      .replaceAll('*', '').replaceAll('#', '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();

  // Open voice popup
  Future<void> _openVoicePopup() async {
    if (!_speechEnabled) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Microphone not available. Check app permissions.'),
      ));
      return;
    }
    await _tts.stop();
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => _VoicePopup(
        speech: _speech,
        tts: _tts,
        pulseAnim: _pulseAnim,
        history: _history,
        onExchange: (userText, aiReply) {
          if (!mounted) return;
          setState(() {
            _messages.add({
              'role': 'user',
              'id': DateTime.now().millisecondsSinceEpoch.toString(),
              'text': userText,
            });
            _messages.add({
              'role': 'ai',
              'id': (DateTime.now().millisecondsSinceEpoch + 1).toString(),
              'text': aiReply,
            });
          });
          _scrollToBottom();
        },
      ),
    );
  }

  Future<void> _toggleSpeak(String id, String text) async {
    if (_speakingId == id) {
      await _tts.stop();
      setState(() => _speakingId = null);
    } else {
      await _tts.stop();
      setState(() => _speakingId = id);
      await _tts.speak(stripMd(text));
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 200), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    final msgId = DateTime.now().millisecondsSinceEpoch.toString();
    setState(() {
      _messages.add({'role': 'user', 'id': msgId, 'text': text});
      isLoading = true;
    });
    _scrollToBottom();
    _history.add({'role': 'user', 'content': text});
    try {
      final response =
          await ApiService.sendAiMessageWithHistory(text, _history);
      Map<String, dynamic> aiData = response;
      if (response.containsKey('body') && response['body'] is String) {
        aiData = jsonDecode(response['body']) as Map<String, dynamic>;
      }
      final reply = aiData['explanation'] ??
          '${aiData['root_cause'] ?? ''}\nFix: ${aiData['suggested_fix'] ?? ''}';
      _history.add({'role': 'assistant', 'content': reply});
      final replyId = DateTime.now().millisecondsSinceEpoch.toString();
      setState(() {
        _messages.add({'role': 'ai', 'id': replyId, 'text': reply});
        isLoading = false;
      });
      _scrollToBottom();
    } catch (e) {
      _history.removeLast();
      setState(() {
        _messages.add({
          'role': 'ai',
          'id': DateTime.now().millisecondsSinceEpoch.toString(),
          'text': '⚠️ Connection error. Please try again.\n\n*Error: $e*',
        });
        isLoading = false;
      });
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppTheme.textPrimary(context);
    final textMuted = AppTheme.textMuted(context);
    final textSecondary = AppTheme.textSecondary(context);

    return AnimatedBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(children: [
            // App bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: AppColors.primaryGradient),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.smart_toy_rounded,
                          color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('AI Assistant',
                            style: GoogleFonts.inter(
                                color: textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.bold)),
                        Row(children: [
                          Text('DevOpsGPT · Voice Ready',
                              style: GoogleFonts.inter(
                                  color: textMuted, fontSize: 10)),
                          const SizedBox(width: 4),
                          Icon(Icons.mic_rounded,
                              color: _speechEnabled
                                  ? AppColors.success
                                  : Colors.grey,
                              size: 10),
                        ]),
                      ],
                    ),
                  ]),
                  GestureDetector(
                    onTap: () {
                      _tts.stop();
                      setState(() {
                        _messages = [{
                          'role': 'ai',
                          'id': 'welcome',
                          'text': '👋 Hello! I\'m **DevOpsGPT AI**\n\nAsk me anything!\n\n🎤 Tap the **mic** to speak.',
                        }];
                        _history = [];
                        _speakingId = null;
                      });
                    },
                    child: GlassCard(
                      padding: const EdgeInsets.all(8),
                      borderRadius: 20,
                      child: const Icon(Icons.refresh_rounded,
                          color: AppColors.accent, size: 18),
                    ),
                  ),
                ],
              ),
            ),

            // Quick chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                _chip(context, '📊 Summarize alerts'),
                _chip(context, '🔴 Why CPU high?'),
                _chip(context, '📋 Recent logs'),
                _chip(context, '🖥️ Server status'),
                _chip(context, '🔧 Available fixes'),
              ]),
            ),

            const SizedBox(height: 8),

            // Messages
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _messages.length,
                itemBuilder: (ctx, i) {
                  final m = _messages[i];
                  return _buildBubble(ctx,
                      id: m['id'] ?? i.toString(),
                      text: m['text']!,
                      isUser: m['role'] == 'user');
                },
              ),
            ),

            // Loading
            if (isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 4),
                child: Row(children: [
                  GlassCard(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    child: Row(children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: AppColors.accent),
                      ),
                      const SizedBox(width: 10),
                      Text('AI thinking…',
                          style: TextStyle(
                              color: textSecondary, fontSize: 13)),
                    ]),
                  ),
                ]),
              ),

            // Input bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: GlassCard(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                child: Row(children: [
                  // Mic button → opens voice popup
                  GestureDetector(
                    onTap: isLoading ? null : _openVoicePopup,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: AppColors.accent.withValues(alpha: 0.3)),
                      ),
                      child: Icon(
                        _speechEnabled
                            ? Icons.mic_none_rounded
                            : Icons.mic_off_rounded,
                        color: _speechEnabled
                            ? AppColors.accent
                            : Colors.grey,
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Text field
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      style: TextStyle(color: textPrimary, fontSize: 14),
                      onSubmitted: (_) => sendMessage(),
                      maxLines: null,
                      decoration: InputDecoration(
                        hintText: 'Ask about your servers…',
                        hintStyle:
                            TextStyle(color: textMuted, fontSize: 14),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Send button
                  GestureDetector(
                    onTap: isLoading ? null : sendMessage,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: isLoading
                            ? null
                            : const LinearGradient(
                                colors: AppColors.primaryGradient),
                        color: isLoading ? textMuted : null,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.send_rounded,
                          color: Colors.white, size: 18),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildBubble(BuildContext ctx,
      {required String id,
      required String text,
      required bool isUser}) {
    final isDark = Theme.of(ctx).brightness == Brightness.dark;
    final textPrimary = AppTheme.textPrimary(ctx);
    final glassBorder = AppTheme.glassBorder(ctx);
    final aiBg = isDark
        ? AppColors.darkGlassWhite
        : const Color(0xFFFFFFFF);
    final codeBg = isDark
        ? Colors.black.withValues(alpha: 0.4)
        : const Color(0xFFE8EDF5);
    final isSpeaking = _speakingId == id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: AppColors.primaryGradient),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.smart_toy_rounded,
                  color: Colors.white, size: 16),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isUser
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(ctx).size.width * 0.75),
                  decoration: BoxDecoration(
                    gradient: isUser
                        ? const LinearGradient(
                            colors: AppColors.primaryGradient,
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight)
                        : null,
                    color: isUser ? null : aiBg,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(isUser ? 16 : 4),
                      bottomRight: Radius.circular(isUser ? 4 : 16),
                    ),
                    border:
                        isUser ? null : Border.all(color: glassBorder),
                    boxShadow: isUser
                        ? null
                        : [
                            BoxShadow(
                                color:
                                    Colors.black.withValues(alpha: 0.06),
                                blurRadius: 8,
                                offset: const Offset(0, 2))
                          ],
                  ),
                  child: isUser
                      ? Text(text,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 14))
                      : MarkdownBody(
                          data: text,
                          shrinkWrap: true,
                          styleSheet: MarkdownStyleSheet(
                            p: TextStyle(
                                color: textPrimary,
                                fontSize: 14,
                                height: 1.5),
                            h1: GoogleFonts.inter(
                                color: textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.bold),
                            h2: GoogleFonts.inter(
                                color: textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.bold),
                            h3: GoogleFonts.inter(
                                color: AppColors.accent,
                                fontSize: 13,
                                fontWeight: FontWeight.bold),
                            strong: TextStyle(
                                color: isDark
                                    ? AppColors.accent
                                    : AppColors.purple,
                                fontWeight: FontWeight.bold),
                            em: TextStyle(
                                color: AppTheme.textSecondary(ctx),
                                fontStyle: FontStyle.italic),
                            code: TextStyle(
                                color: AppColors.accent,
                                backgroundColor: codeBg,
                                fontSize: 12,
                                fontFamily: 'monospace'),
                            codeblockDecoration: BoxDecoration(
                              color: codeBg,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            listBullet: const TextStyle(
                                color: AppColors.accent),
                            blockquote: TextStyle(
                                color: AppTheme.textSecondary(ctx)),
                          ),
                        ),
                ),
                // Listen/Stop button under AI bubbles
                if (!isUser) ...[
                  const SizedBox(height: 4),
                  GestureDetector(
                    onTap: () => _toggleSpeak(id, text),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isSpeaking
                            ? AppColors.accent.withValues(alpha: 0.15)
                            : AppTheme.glassWhite(ctx),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSpeaking
                              ? AppColors.accent.withValues(alpha: 0.5)
                              : AppTheme.glassBorder(ctx),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isSpeaking
                                ? Icons.stop_rounded
                                : Icons.volume_up_rounded,
                            color: isSpeaking
                                ? AppColors.accent
                                : AppTheme.textMuted(ctx),
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isSpeaking ? 'Stop' : 'Listen',
                            style: TextStyle(
                              color: isSpeaking
                                  ? AppColors.accent
                                  : AppTheme.textMuted(ctx),
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (isUser) const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _chip(BuildContext ctx, String label) {
    return GestureDetector(
      onTap: () {
        _controller.text = label
            .replaceAll('📊 ', '')
            .replaceAll('🔴 ', '')
            .replaceAll('📋 ', '')
            .replaceAll('🖥️ ', '')
            .replaceAll('🔧 ', '');
        sendMessage();
      },
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.glassWhite(ctx),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.glassBorder(ctx)),
        ),
        child: Text(label,
            style: TextStyle(
                color: AppTheme.textPrimary(ctx), fontSize: 12)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Voice Popup Widget
// Opens as a dialog. Listens → sends to AI → speaks the reply automatically.
// ─────────────────────────────────────────────────────────────────────────────
class _VoicePopup extends StatefulWidget {
  final stt.SpeechToText speech;
  final FlutterTts tts;
  final Animation<double> pulseAnim;
  final List<Map<String, String>> history;
  final void Function(String userText, String aiReply) onExchange;

  const _VoicePopup({
    required this.speech,
    required this.tts,
    required this.pulseAnim,
    required this.history,
    required this.onExchange,
  });

  @override
  State<_VoicePopup> createState() => _VoicePopupState();
}

enum _PopupPhase { idle, listening, thinking, speaking, done }

class _VoicePopupState extends State<_VoicePopup> {
  _PopupPhase _phase = _PopupPhase.idle;
  String _spokenText = '';
  String _aiReply    = '';

  @override
  void initState() {
    super.initState();
    // Auto-start listening when popup opens
    WidgetsBinding.instance.addPostFrameCallback((_) => _startListening());
  }

  @override
  void dispose() {
    widget.speech.stop();
    widget.tts.stop();
    super.dispose();
  }

  // ── Step 1: Listen ──────────────────────────────
  Future<void> _startListening() async {
    setState(() {
      _phase      = _PopupPhase.listening;
      _spokenText = '';
      _aiReply    = '';
    });

    await widget.speech.listen(
      onResult: (result) {
        if (!mounted) return;
        setState(() => _spokenText = result.recognizedWords);
      },
      listenFor: const Duration(seconds: 30),
      pauseFor:  const Duration(seconds: 3),
      localeId:  'en_US',
      listenOptions: stt.SpeechListenOptions(partialResults: true),
      onSoundLevelChange: null,
    );

    // Poll until speech engine stops
    while (widget.speech.isListening) {
      await Future.delayed(const Duration(milliseconds: 200));
    }

    if (!mounted) return;
    final words = _spokenText.trim();
    if (words.isEmpty) {
      setState(() => _phase = _PopupPhase.idle);
      return;
    }
    await _sendToAI(words);
  }

  // ── Step 2: Send to AI ──────────────────────────
  Future<void> _sendToAI(String userText) async {
    setState(() => _phase = _PopupPhase.thinking);

    widget.history.add({'role': 'user', 'content': userText});

    try {
      final response = await ApiService.sendAiMessageWithHistory(
          userText, widget.history);
      Map<String, dynamic> aiData = response;
      if (response.containsKey('body') && response['body'] is String) {
        aiData = jsonDecode(response['body']) as Map<String, dynamic>;
      }
      final reply = aiData['explanation'] ??
          '${aiData['root_cause'] ?? ''}\nFix: ${aiData['suggested_fix'] ?? ''}';

      widget.history.add({'role': 'assistant', 'content': reply});
      widget.onExchange(userText, reply);

      if (!mounted) return;
      setState(() {
        _aiReply = reply;
        _phase   = _PopupPhase.speaking;
      });

      // ── Step 3: Speak the reply ─────────────────
      await widget.tts.speak(_AIChatScreenState.stripMd(reply));
      widget.tts.setCompletionHandler(() {
        if (mounted) setState(() => _phase = _PopupPhase.done);
      });
    } catch (e) {
      widget.history.removeLast();
      if (!mounted) return;
      setState(() {
        _aiReply = '⚠️ Error: $e';
        _phase   = _PopupPhase.done;
      });
    }
  }

  Future<void> _stopSpeaking() async {
    await widget.tts.stop();
    if (mounted) setState(() => _phase = _PopupPhase.done);
  }

  @override
  Widget build(BuildContext context) {
    final isDark      = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = AppTheme.textPrimary(context);
    final textMuted   = AppTheme.textMuted(context);
    final dialogBg    = isDark
        ? const Color(0xFF0D1424).withValues(alpha: 0.97)
        : Colors.white.withValues(alpha: 0.97);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 24, vertical: 80),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        decoration: BoxDecoration(
          color: dialogBg,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.3)),
          boxShadow: [
            BoxShadow(
              color: AppColors.accent.withValues(alpha: 0.15),
              blurRadius: 40,
              spreadRadius: 4,
            )
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Header ──────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 20, 0),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: AppColors.primaryGradient),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.mic_rounded,
                        color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Text('Voice Assistant',
                      style: GoogleFonts.inter(
                          color: textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.bold)),
                  const Spacer(),
                  IconButton(
                    onPressed: () {
                      widget.speech.stop();
                      widget.tts.stop();
                      Navigator.pop(context);
                    },
                    icon: Icon(Icons.close_rounded,
                        color: textMuted, size: 22),
                  ),
                ],
              ),
            ),

            // ── Mic orb ──────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: GestureDetector(
                onTap: () {
                  if (_phase == _PopupPhase.speaking) {
                    _stopSpeaking();
                  } else if (_phase == _PopupPhase.idle ||
                      _phase == _PopupPhase.done) {
                    _startListening();
                  } else if (_phase == _PopupPhase.listening) {
                    widget.speech.stop();
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: _phase == _PopupPhase.listening ||
                            _phase == _PopupPhase.speaking
                        ? const LinearGradient(
                            colors: AppColors.primaryGradient,
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight)
                        : null,
                    color: _phase == _PopupPhase.listening ||
                            _phase == _PopupPhase.speaking
                        ? null
                        : AppColors.accent.withValues(alpha: 0.1),
                    border: Border.all(
                      color: _phase == _PopupPhase.listening ||
                              _phase == _PopupPhase.speaking
                          ? AppColors.accent
                          : AppColors.accent.withValues(alpha: 0.3),
                      width: _phase == _PopupPhase.listening ||
                              _phase == _PopupPhase.speaking
                          ? 3
                          : 1.5,
                    ),
                    boxShadow: _phase == _PopupPhase.listening ||
                            _phase == _PopupPhase.speaking
                        ? [
                            BoxShadow(
                              color: AppColors.accent
                                  .withValues(alpha: 0.4),
                              blurRadius: 30,
                              spreadRadius: 8,
                            )
                          ]
                        : null,
                  ),
                  child: _phase == _PopupPhase.thinking
                      ? const Center(
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child: CircularProgressIndicator(
                              color: AppColors.accent,
                              strokeWidth: 3,
                            ),
                          ),
                        )
                      : ScaleTransition(
                          scale: _phase == _PopupPhase.listening ||
                                  _phase == _PopupPhase.speaking
                              ? widget.pulseAnim
                              : const AlwaysStoppedAnimation(1.0),
                          child: Icon(
                            _phase == _PopupPhase.speaking
                                ? Icons.volume_up_rounded
                                : _phase == _PopupPhase.listening
                                    ? Icons.mic_rounded
                                    : Icons.mic_none_rounded,
                            color: _phase == _PopupPhase.listening ||
                                    _phase == _PopupPhase.speaking
                                ? Colors.white
                                : AppColors.accent,
                            size: 48,
                          ),
                        ),
                ),
              ),
            ),

            // ── Status label ─────────────────────
            Text(
              _phase == _PopupPhase.idle
                  ? 'Tap mic to speak'
                  : _phase == _PopupPhase.listening
                      ? 'Listening… tap to stop'
                      : _phase == _PopupPhase.thinking
                          ? 'AI is thinking…'
                          : _phase == _PopupPhase.speaking
                              ? 'Speaking… tap to stop'
                              : 'Tap mic to ask again',
              style: GoogleFonts.inter(color: textMuted, fontSize: 13),
            ),

            const SizedBox(height: 16),

            // ── Scrollable content ────────────────
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // What you said
                    if (_spokenText.isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.accent
                              .withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: AppColors.accent
                                  .withValues(alpha: 0.2)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.person_rounded,
                                color: AppColors.accent, size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(_spokenText,
                                  style: TextStyle(
                                      color: textPrimary,
                                      fontSize: 13,
                                      fontStyle: FontStyle.italic)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // AI reply
                    if (_aiReply.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.purple
                              .withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: AppColors.purple
                                  .withValues(alpha: 0.2)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Icon(Icons.smart_toy_rounded,
                                  color: AppColors.purple, size: 16),
                              const SizedBox(width: 6),
                              Text('AI Response',
                                  style: TextStyle(
                                      color: AppColors.purple,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold)),
                              const Spacer(),
                              // Replay / stop button
                              GestureDetector(
                                onTap: () async {
                                  if (_phase == _PopupPhase.speaking) {
                                    _stopSpeaking();
                                  } else {
                                    setState(() =>
                                        _phase = _PopupPhase.speaking);
                                    await widget.tts.speak(
                                        _AIChatScreenState
                                            .stripMd(_aiReply));
                                    widget.tts.setCompletionHandler(() {
                                      if (mounted) {
                                        setState(() =>
                                            _phase = _PopupPhase.done);
                                      }
                                    });
                                  }
                                },
                                child: Icon(
                                  _phase == _PopupPhase.speaking
                                      ? Icons.stop_circle_rounded
                                      : Icons.replay_rounded,
                                  color: AppColors.purple,
                                  size: 20,
                                ),
                              ),
                            ]),
                            const SizedBox(height: 8),
                            Text(_aiReply,
                                style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 13,
                                    height: 1.5)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
