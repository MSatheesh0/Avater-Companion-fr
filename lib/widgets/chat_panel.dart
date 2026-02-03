import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:iconsax/iconsax.dart';
import 'dart:ui';
import 'package:lottie/lottie.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/xtts_service.dart';
import '../screens/voice_selection_screen.dart';
import '../screens/analysis_screen.dart';
import '../services/localization_service.dart';
import '../services/settings_service.dart';

// Conditional import for web-specific functionality
import 'download_helper_stub.dart'
    if (dart.library.html) 'download_helper_web.dart'
    if (dart.library.io) 'download_helper_mobile.dart';

class ChatPanel extends StatefulWidget {
  final VoidCallback onClose;
  final Function(String, String, String, double, String) onMessageSent;
  final String? initialMode;
  final Color? headerColor;
  final Color? backgroundColor;

  const ChatPanel({
    super.key,
    required this.onClose,
    required this.onMessageSent,
    this.initialMode,
    this.headerColor,
    this.backgroundColor,
  });

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _storage = const FlutterSecureStorage();
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final XTTSService _xttsService = XTTSService();
  
  List<dynamic> _conversations = [];
  List<dynamic> _messages = [];
  String? _selectedConversationId;
  late String _selectedMode;
  bool _isLoadingConversations = true;
  bool _isLoadingMessages = false;
  bool _isSending = false;
  bool _isHistoryView = false;
  
  // Speech to text
  final SpeechToText _speechToText = SpeechToText();
  bool _speechEnabled = false;
  bool _isListening = false;
  String _lastWords = '';

  // Voice Reply
  bool _isVoiceReplyEnabled = false;

  static const List<String> _modes = ['Funny', 'Search', 'Mental Health', 'Study'];
  
  String _getModeLabel(String mode, AppLocalizations l10n) {
    switch (mode) {
      case 'Funny': return l10n.translate('funny');
      case 'Search': return l10n.translate('search');
      case 'Mental Health': return l10n.translate('mental_health');
      case 'Study': return l10n.translate('study');
      default: return mode;
    }
  }

  @override
  void initState() {
    super.initState();
    _selectedMode = widget.initialMode ?? 'Mental Health';
    _fetchConversations();
    _initSpeech();
    _initVoice();
  }

  Future<void> _initVoice() async {
    await _xttsService.init();
    setState(() {
      _isVoiceReplyEnabled = true; // XTTS doesn't have ttsEnabledForChatbot setting
    });
  }

  Future<void> _toggleVoiceReply() async {
    setState(() => _isVoiceReplyEnabled = !_isVoiceReplyEnabled);
  }

  void _initSpeech() async {
    try {
      if (!kIsWeb) {
        var status = await Permission.microphone.status;
        if (!status.isGranted) {
          status = await Permission.microphone.request();
          if (!status.isGranted) {
            debugPrint('Microphone permission denied');
            setState(() => _speechEnabled = false);
            return;
          }
        }
      }

      var hasSpeech = await _speechToText.initialize(
        onStatus: (status) {
          debugPrint('Speech status: $status');
          if (status == 'done' || status == 'notListening') {
            if (mounted) setState(() => _isListening = false);
          }
        },
        onError: (error) {
          debugPrint('Speech error: $error');
          if (mounted) setState(() => _isListening = false);
        },
      );
      
      if (!hasSpeech) {
        debugPrint('Speech recognition not available');
      }
      
      if (mounted) {
        setState(() {
          _speechEnabled = hasSpeech;
        });
      }
    } catch (e) {
      debugPrint('Speech initialization failed: $e');
      if (mounted) {
        setState(() {
          _speechEnabled = false;
        });
      }
    }
  }

  void _startListening() async {
    if (!_speechEnabled) {
      _initSpeech();
      return;
    }

    if (_isListening || _speechToText.isListening) {
      _stopListening();
      return;
    }
    
    final langCode = SettingsService().locale.value.languageCode;
    final sttLocale = langCode == 'ta' ? 'ta-IN' : 
                     langCode == 'hi' ? 'hi-IN' : 
                     langCode == 'ar' ? 'ar-SA' :
                     langCode == 'zh' ? 'zh-CN' :
                     langCode == 'ja' ? 'ja-JP' :
                     langCode == 'ko' ? 'ko-KR' :
                     langCode == 'fr' ? 'fr-FR' :
                     langCode == 'de' ? 'de-DE' :
                     langCode == 'es' ? 'es-ES' : 'en-US';
    debugPrint('STT (Panel): Listening with locale: $sttLocale');

    await _speechToText.listen(
      onResult: (result) {
        if (mounted) {
          setState(() {
            _lastWords = result.recognizedWords;
            _messageController.text = _lastWords;
          });
        }
        
        if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
          _sendMessage();
        }
      },
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 5),
      partialResults: true,
      localeId: sttLocale,
      cancelOnError: true,
      listenMode: ListenMode.dictation,
    );
    setState(() => _isListening = true);
  }

  void _stopListening() async {
    await _speechToText.stop();
    setState(() => _isListening = false);
  }

  Future<void> _fetchConversations({bool autoSelect = true}) async {
    setState(() => _isLoadingConversations = true);
    try {
      final token = await _storage.read(key: 'jwt_token');
      final response = await http.get(
        Uri.parse('${ApiConstants.conversationsUrl}?mode=$_selectedMode'),
        headers: {'x-auth-token': token ?? ''},
      );

      if (response.statusCode == 200) {
        setState(() {
          _conversations = jsonDecode(response.body);
          _isLoadingConversations = false;
          // If we have conversations and none selected, select the first one
          if (autoSelect && _conversations.isNotEmpty && _selectedConversationId == null) {
            _selectConversation(_conversations[0]['_id']);
          }
        });
      }
    } catch (e) {
      debugPrint('Error fetching conversations: $e');
      setState(() => _isLoadingConversations = false);
    }
  }

  Future<void> _selectConversation(String id) async {
    setState(() {
      _selectedConversationId = id;
      _isLoadingMessages = true;
      _messages = [];
    });

    try {
      final token = await _storage.read(key: 'jwt_token');
      final response = await http.get(
        Uri.parse('${ApiConstants.messagesUrl}/$id'),
        headers: {'x-auth-token': token ?? ''},
      );

      if (response.statusCode == 200) {
        setState(() {
          _messages = jsonDecode(response.body);
          _isLoadingMessages = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Error fetching messages: $e');
      setState(() => _isLoadingMessages = false);
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _isSending) return;

    setState(() {
      _isSending = true;
      _messageController.clear();
      _messages.add({
        'sender': 'user',
        'message': text,
        'type': 'text',
        'createdAt': DateTime.now().toIso8601String(),
      });
      // Add a placeholder for AI response
      _messages.add({
        'sender': 'ai',
        'message': '', // Will be updated via stream
        'type': 'text',
        'createdAt': DateTime.now().toIso8601String(),
      });
    });
    _scrollToBottom();

    try {
      final token = await _storage.read(key: 'jwt_token');
      final request = http.Request('POST', Uri.parse(ApiConstants.chatMessageUrl));
      request.headers.addAll({
        'Content-Type': 'application/json',
        'x-auth-token': token ?? '',
      });
      request.body = jsonEncode({
        'message': text,
        'mode': _selectedMode,
        'conversationId': _selectedConversationId,
      });

      final client = http.Client();
      final streamedResponse = await client.send(request);

      String fullResponse = "";
      String currentEmotion = "neutral";
      String currentAction = "idle";
      double currentSpeed = 1.0;
      String currentEyeState = "normal";

      streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
          line = line.trim();
          if (line.startsWith('data:')) {
            // Robustly strip "data:" prefix
            String payload = line.replaceFirst(RegExp(r'^data:\s*'), '');
            
            // If it's just [DONE], ignore
            if (payload.trim() == '[DONE]') return;
            
            // Find the first '{' to ensure we have JSON
            final jsonStart = payload.indexOf('{');
            if (jsonStart == -1) return;
            
            final data = payload.substring(jsonStart).trim();
            debugPrint("Parsing SSE data: $data");
            
            try {
              if (data.isEmpty) return;
              final json = jsonDecode(data);
              
              if (json['type'] == 'metadata') {
                final metadata = json['payload'];
                final avatar = metadata['avatar'];
                
                currentEmotion = avatar['facialExpression'] ?? avatar['emotion'] ?? 'neutral';
                currentAction = avatar['animation'] ?? avatar['gesture'] ?? avatar['action'] ?? 'idle';
                currentSpeed = (avatar['speed'] as num?)?.toDouble() ?? 1.0;
                currentEyeState = avatar['eye_state'] ?? 'normal';

                // Trigger avatar update immediately
                widget.onMessageSent(fullResponse, currentAction, currentEmotion, currentSpeed, currentEyeState);
              } else if (json['type'] == 'text' || json.containsKey('content')) {
                final content = json['content'] as String;
                fullResponse += content;
                setState(() {
                  _messages.last['message'] = fullResponse;
                });
              }
              _scrollToBottom();
            } catch (e) {
              debugPrint("JSON Parse Error: $e. Data was: $data");
            }
          }
      }, onDone: () {
        setState(() {
          _isSending = false;
        });
        
        // Final update to ensure everything is synced
        widget.onMessageSent(fullResponse, currentAction, currentEmotion, currentSpeed, currentEyeState);
        
        if (_isVoiceReplyEnabled) {
          _xttsService.speak(fullResponse);
        }
        client.close();
      }, onError: (e) {
        debugPrint('Stream error: $e');
        setState(() => _isSending = false);
        client.close();
      });

    } catch (e) {
      debugPrint('Error sending message: $e');
      setState(() => _isSending = false);
    }
  }

  Future<void> _createNewChat() async {
    setState(() {
      _selectedConversationId = null;
      _messages = [];
      _isHistoryView = false;
    });
  }

  void _downloadChat() {
    if (_messages.isEmpty) return;
    final l10n = AppLocalizations.of(context);

    String chatContent = "${l10n.translate('chat_history')} - ${l10n.translate('select_mode')}: ${l10n.translate(_selectedMode.toLowerCase().replaceAll(' ', '_'))}\n";
    chatContent += "==========================================\n\n";

    for (var msg in _messages) {
      String sender = msg['sender'] == 'user' ? l10n.translate('you') : l10n.translate('ai');
      chatContent += "[$sender]: ${msg['message']}\n\n";
    }

    final filename = "chat_history_${DateTime.now().millisecondsSinceEpoch}.txt";
    downloadTextFile(chatContent, filename);
  }

  Future<void> _clearConversation() async {
    if (_selectedConversationId == null) return;

    try {
      final token = await _storage.read(key: 'jwt_token');
      final response = await http.delete(
        Uri.parse('${ApiConstants.conversationsUrl}/$_selectedConversationId'),
        headers: {'x-auth-token': token ?? ''},
      );

      if (response.statusCode == 200) {
        setState(() {
          _conversations.removeWhere((c) => c['_id'] == _selectedConversationId);
          _selectedConversationId = null;
          _messages = [];
        });
        if (_conversations.isNotEmpty) {
          _selectConversation(_conversations[0]['_id']);
        }
      }
    } catch (e) {
      debugPrint('Error clearing conversation: $e');
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _buildHistoryView() {
    if (_isLoadingConversations) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF2563EB)));
    }

    if (_conversations.isEmpty) {
      return Center(
        child: Text(
          AppLocalizations.of(context).translate('no_history'),
          style: const TextStyle(color: Color(0xFF6B7280), fontSize: 16),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: _conversations.length,
      itemBuilder: (context, index) {
        final conv = _conversations[index];
        final isSelected = _selectedConversationId == conv['_id'];
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final l10n = AppLocalizations.of(context);

        return GestureDetector(
          onTap: () {
            setState(() {
              _isHistoryView = false;
              _selectConversation(conv['_id']);
            });
          },
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isSelected 
                  ? (isDark ? Colors.blue[900]!.withOpacity(0.4) : Colors.white) 
                  : (isDark ? Colors.grey[850]!.withOpacity(0.3) : Colors.white.withOpacity(0.6)),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: isSelected ? (isDark ? Colors.blue[400]! : const Color(0xFF2563EB)) : Colors.transparent,
                width: isSelected ? 2 : 0,
              ),
              boxShadow: [
                BoxShadow(
                  color: (isDark ? Colors.black : const Color(0xFF2563EB)).withOpacity(0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.blue[900]! : const Color(0xFFBFDBFE)).withOpacity(0.5),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.chat_bubble_outline, color: isDark ? Colors.blue[300] : const Color(0xFF2563EB), size: 20),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        conv['title'] ?? l10n.translate('untitled_chat'),
                        style: TextStyle(
                          color: isDark ? Colors.white : const Color(0xFF1F2937),
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        conv['updatedAt'] != null 
                            ? SettingsService().formatDate(DateTime.parse(conv['updatedAt']).toLocal()) + ' ' + SettingsService().formatTime(DateTime.parse(conv['updatedAt']).toLocal())
                            : '',
                        style: TextStyle(color: isDark ? Colors.white54 : const Color(0xFF6B7280), fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                  onPressed: () {
                    _deleteConversation(conv['_id']);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _shareChat() async {
    if (_messages.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).translate('no_msg_share'))),
        );
      }
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              AppLocalizations.of(context).translate('share_chat_as'),
              style: const TextStyle(
                color: Color(0xFF1F2937),
                fontSize: 18, 
                fontWeight: FontWeight.bold
              ),
            ),
            const SizedBox(height: 20),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFBFDBFE),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.text_snippet_outlined, color: Color(0xFF2563EB)),
              ),
              title: Text(
                AppLocalizations.of(context).translate('text_format'), 
                style: const TextStyle(color: Color(0xFF1F2937), fontWeight: FontWeight.w500),
              ),
              onTap: () {
                Navigator.pop(context);
                _shareAsText();
              },
            ),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withOpacity(0.1), 
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.picture_as_pdf_outlined, color: Colors.redAccent),
              ),
              title: Text(
                AppLocalizations.of(context).translate('pdf_format'), 
                style: const TextStyle(color: Color(0xFF1F2937), fontWeight: FontWeight.w500),
              ),
              onTap: () {
                Navigator.pop(context);
                _shareAsPdf();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _shareAsText() {
    final l10n = AppLocalizations.of(context);
    String chatContent = _messages.map((m) {
      String sender = m['sender'] == 'user' ? l10n.translate('you') : l10n.translate('ai');
      return "$sender: ${m['message']}";
    }).join('\n\n');
    
    Share.share(chatContent, subject: l10n.translate('chat_conversation_subject'));
  }

  Future<void> _shareAsPdf() async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        build: (pw.Context pwContext) => [
          pw.Header(level: 0, child: pw.Text(AppLocalizations.of(context).translate('chat_conversation_header'))),
          ..._messages.map((m) {
            final l10n = AppLocalizations.of(context);
            return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 5),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    m['sender'] == 'user' ? '${l10n.translate('you')}:' : '${l10n.translate('ai')}:',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                  ),
                  pw.Text(m['message']),
                  pw.Divider(),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );

    await Printing.sharePdf(bytes: await pdf.save(), filename: 'ai_chat_conversation.pdf');
  }

  Future<void> _deleteConversation(String id) async {
    try {
      final token = await _storage.read(key: 'jwt_token');
      final response = await http.delete(
        Uri.parse('${ApiConstants.conversationsUrl}/$id'),
        headers: {'x-auth-token': token ?? ''},
      );

      if (response.statusCode == 200) {
        setState(() {
          _conversations.removeWhere((c) => c['_id'] == id);
          if (_selectedConversationId == id) {
            _selectedConversationId = null;
            _messages = [];
          }
        });
      }
    } catch (e) {
      debugPrint('Error deleting conversation: $e');
    }
  }

  void _showModeSelection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? Colors.grey[900] : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.translate('select_chat_mode'),
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF1F2937),
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 20),
            ..._modes.map((mode) => ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _selectedMode == mode 
                      ? const Color(0xFF2563EB) // Royal Blue for selected
                      : const Color(0xFFBFDBFE), // Light Blue for others
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.chat_bubble_outline,
                  color: _selectedMode == mode ? Colors.white : const Color(0xFF2563EB),
                  size: 20,
                ),
              ),
              title: Text(
                _getModeLabel(mode, l10n),
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF1F2937),
                  fontWeight: _selectedMode == mode ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              trailing: _selectedMode == mode 
                  ? Icon(Icons.check_circle, color: isDark ? Colors.blue[300]! : const Color(0xFF2563EB))
                  : null,
              onTap: () {
                setState(() {
                  _selectedMode = mode;
                  _selectedConversationId = null;
                  _messages = [];
                  _isHistoryView = false; // Force exit history view
                  _fetchConversations(autoSelect: false);
                });
                Navigator.pop(context);
              },
            )).toList(),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder(
      valueListenable: SettingsService().locale,
      builder: (context, locale, _) {
        return Container(
          width: MediaQuery.of(context).size.width,
          height: MediaQuery.of(context).size.height,
          decoration: BoxDecoration(
            color: isDark ? Theme.of(context).scaffoldBackgroundColor : (widget.backgroundColor ?? const Color(0xFFDCEEFF)),
          ),
          child: Stack(
            children: [
              // Star particles effect
              Positioned.fill(
                child: CustomPaint(
                  painter: StarPainter(isDark: isDark),
                ),
              ),
              Column(
                children: [
                  // Header
                  Container(
                    color: isDark ? Colors.black : (widget.headerColor ?? Colors.transparent),
                    child: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        child: Row(
                          children: [
                            // AI Avatar
                            Container(
                              height: 42,
                              width: 42,
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: (isDark || widget.headerColor != null ? Colors.white : const Color(0xFF2563EB)).withOpacity(0.3), width: 1),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: Lottie.asset(
                                  'assets/lottie/loading.json',
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) => const Icon(Icons.smart_toy_rounded, color: Colors.blue),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Title & Mode
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    l10n.translate('ai_chat_title'),
                                    style: TextStyle(
                                      color: isDark || widget.headerColor != null ? Colors.white : const Color(0xFF1F2937),
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    _getModeLabel(_selectedMode, l10n),
                                    style: TextStyle(
                                      color: isDark || widget.headerColor != null ? Colors.white70 : const Color(0xFF6B7280),
                                      fontSize: 11,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            // Action Buttons
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: (isDark || widget.headerColor != null ? Colors.white : const Color(0xFF2563EB)).withOpacity(0.1),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Voice Toggle
                                  IconButton(
                                    constraints: const BoxConstraints(),
                                    padding: const EdgeInsets.all(4),
                                    icon: Icon(
                                      _isVoiceReplyEnabled ? Iconsax.volume_high : Iconsax.volume_slash,
                                      color: isDark || widget.headerColor != null ? Colors.white : const Color(0xFF2563EB),
                                      size: 18,
                                    ),
                                    onPressed: _toggleVoiceReply,
                                  ),
                                  // New Chat
                                  IconButton(
                                    constraints: const BoxConstraints(),
                                    padding: const EdgeInsets.all(4),
                                    icon: Icon(Iconsax.add_circle, color: isDark || widget.headerColor != null ? Colors.white : const Color(0xFF2563EB), size: 18),
                                    onPressed: _createNewChat,
                                  ),
                                  // History
                                  IconButton(
                                    constraints: const BoxConstraints(),
                                    padding: const EdgeInsets.all(4),
                                    icon: Icon(
                                      _isHistoryView ? Iconsax.messages_1 : Iconsax.clock,
                                      color: isDark || widget.headerColor != null ? Colors.white : const Color(0xFF2563EB),
                                      size: 18,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _isHistoryView = !_isHistoryView;
                                        if (_isHistoryView) {
                                          _fetchConversations(autoSelect: false);
                                        }
                                      });
                                    },
                                  ),
                                  // More Menu
                                  PopupMenuButton<String>(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    icon: Icon(Iconsax.more, color: isDark || widget.headerColor != null ? Colors.white : const Color(0xFF2563EB), size: 18),
                                    onSelected: (value) {
                                      if (value == 'download') _downloadChat();
                                      if (value == 'share') _shareChat();
                                      if (value == 'analysis') {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(builder: (context) => const AnalysisScreen()),
                                        );
                                      }
                                    },
                                    itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                                      PopupMenuItem<String>(
                                        value: 'analysis',
                                        child: ListTile(
                                          leading: const Icon(Iconsax.graph, color: Color(0xFF6366F1)),
                                          title: Text(l10n.translate('view_analysis')),
                                          dense: true,
                                        ),
                                      ),
                                      PopupMenuItem<String>(
                                        value: 'download',
                                        child: ListTile(
                                          leading: const Icon(Iconsax.document_download, color: Color(0xFF6366F1)),
                                          title: Text(l10n.translate('download_chat')),
                                          dense: true,
                                        ),
                                      ),
                                      PopupMenuItem<String>(
                                        value: 'share',
                                        child: ListTile(
                                          leading: const Icon(Iconsax.share, color: Color(0xFF6366F1)),
                                          title: Text(l10n.translate('share_chat')),
                                          dense: true,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.all(4),
                              icon: Icon(Iconsax.close_circle, color: isDark || widget.headerColor != null ? Colors.white : const Color(0xFF2563EB), size: 20),
                              onPressed: widget.onClose,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                
              // Messages Area or History View
              Expanded(
                child: _isHistoryView
                    ? _buildHistoryView()
                    : _isLoadingMessages
                        ? const Center(child: CircularProgressIndicator(color: Color(0xFF2563EB)))
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                            itemCount: _messages.length,
                            itemBuilder: (context, index) {
                              final msg = _messages[index];
                              final isAi = msg['sender'] != 'user' && msg['sender'] != null;
                              
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  mainAxisAlignment: isAi ? MainAxisAlignment.start : MainAxisAlignment.end,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (isAi) ...[
                                      Container(
                                        height: 36,
                                        width: 36,
                                        decoration: BoxDecoration(
                                          color: Theme.of(context).colorScheme.primary.withOpacity(0.1),
                                          shape: BoxShape.circle,
                                        ),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(18),
                                          child: Lottie.asset(
                                            'assets/lottie/loading.json',
                                            fit: BoxFit.cover,
                                            errorBuilder: (context, error, stackTrace) => const Icon(Icons.smart_toy_rounded, color: Colors.blue),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    Flexible(
                                      child: TweenAnimationBuilder<double>(
                                        tween: Tween(begin: 0.0, end: 1.0),
                                        duration: const Duration(milliseconds: 400),
                                        curve: Curves.easeOutBack,
                                        builder: (context, value, childWidget) => Transform.scale(
                                          scale: value,
                                          alignment: isAi ? Alignment.bottomLeft : Alignment.bottomRight,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                                            decoration: BoxDecoration(
                                              color: isAi 
                                                  ? Theme.of(context).cardColor
                                                  : Theme.of(context).colorScheme.primary,
                                              borderRadius: BorderRadius.only(
                                                topLeft: const Radius.circular(20),
                                                topRight: const Radius.circular(20),
                                                bottomLeft: Radius.circular(isAi ? 4 : 20),
                                                bottomRight: Radius.circular(isAi ? 20 : 4),
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black.withOpacity(0.05),
                                                  blurRadius: 12,
                                                  offset: const Offset(0, 4),
                                                )
                                              ],
                                            ),
                                            child: Text(
                                              msg['message'],
                                              style: TextStyle(
                                                color: isAi ? Theme.of(context).colorScheme.onSurface : Colors.white,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w500,
                                                height: 1.4,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (!isAi) const SizedBox(width: 10),
                                  ],
                                ),
                              );
                            },
                          ),
              ),

              // Input Area
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: Colors.white.withOpacity(0.1)),
                      ),
                      child: Row(
                        children: [
                          // Mode Selection Button
                          IconButton(
                            icon: Icon(Iconsax.setting_4, color: Theme.of(context).colorScheme.primary),
                            onPressed: _showModeSelection,
                          ),
                          
                          // Input Field
                          Expanded(
                            child: TextField(
                              controller: _messageController,
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                              decoration: InputDecoration(
                                hintText: l10n.translate('type_message'),
                                hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4)),
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              onSubmitted: (_) => _sendMessage(),
                            ),
                          ),
                          
                          // Mic Button
                          IconButton(
                            icon: Icon(
                              _isListening ? Iconsax.microphone_2 : Iconsax.microphone,
                              color: _isListening ? Colors.redAccent : Theme.of(context).colorScheme.primary,
                            ),
                            onPressed: _isListening ? _stopListening : _startListening,
                          ),
                          
                          // Send Button
                          GestureDetector(
                            onTap: _sendMessage,
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Theme.of(context).colorScheme.primary.withOpacity(0.3),
                                    blurRadius: 8,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: const Icon(Iconsax.send_1, color: Colors.white, size: 20),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  },
);
}
}

class StarPainter extends CustomPainter {
  final bool isDark;
  StarPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = isDark ? Colors.white.withOpacity(0.2) : const Color(0xFF64748B).withOpacity(0.4);
    
    final stars = [
      Offset(size.width * 0.1, size.height * 0.2),
      Offset(size.width * 0.3, size.height * 0.1),
      Offset(size.width * 0.7, size.height * 0.15),
      Offset(size.width * 0.9, size.height * 0.3),
      Offset(size.width * 0.2, size.height * 0.5),
      Offset(size.width * 0.8, size.height * 0.6),
      Offset(size.width * 0.4, size.height * 0.8),
      Offset(size.width * 0.6, size.height * 0.9),
      Offset(size.width * 0.15, size.height * 0.75),
      Offset(size.width * 0.85, size.height * 0.1),
      Offset(size.width * 0.5, size.height * 0.4),
    ];
    for (var star in stars) {
      canvas.drawCircle(star, 1.5, paint); // Slightly larger stars
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
