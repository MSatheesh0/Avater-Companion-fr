import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants.dart';

/// Voice Service (TTS)
/// Primary: Voice.ai
class XTTSService {
  static final XTTSService _instance = XTTSService._internal();
  factory XTTSService() => _instance;
  XTTSService._internal();

  final AudioPlayer _audioPlayer = AudioPlayer();
  final _storage = const FlutterSecureStorage();
  
  // State
  bool _isInitialized = false;
  final ValueNotifier<bool> isSpeakingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<Map<String, String>?> activeVoiceDetails = ValueNotifier(null); // Metadata for UI
  String _gender = 'female';
  String? _voiceId;
  bool _isVoiceDynamic = false; // New: Auto-switch voice when avatar changes?

  // Getters
  bool get isSpeaking => isSpeakingNotifier.value;
  bool get isInitialized => _isInitialized;
  String get gender => _gender;
  String? get voiceId => _voiceId;
  bool get isVoiceDynamic => _isVoiceDynamic;

  Future<void> init() async {
    if (_isInitialized) {
      debugPrint("Voice: Already initialized, skipping...");
      return;
    }
    
    debugPrint("Voice: Initializing service...");
    
    // Load saved settings
    _gender = await _storage.read(key: 'voice_gender') ?? 'female';
    _voiceId = await _storage.read(key: 'voice_id');
    String? dynamicStr = await _storage.read(key: 'voice_dynamic');
    _isVoiceDynamic = dynamicStr == 'true';
    
    // Set up audio player listeners
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (state == PlayerState.playing) {
        isSpeakingNotifier.value = true;
        debugPrint("Voice: Started playing");
      } else if (state == PlayerState.completed || state == PlayerState.stopped) {
        isSpeakingNotifier.value = false;
        debugPrint("Voice: Stopped playing");
      }
    });

    _audioPlayer.onPlayerComplete.listen((_) {
      isSpeakingNotifier.value = false;
      debugPrint("Voice: Playback completed");
    });

    _isInitialized = true;
    debugPrint("Voice: Initialization complete.");
  }

  Future<void> setGender(String gender) async {
    if (_gender == gender) return;

    _gender = gender;
    _voiceId = null; // Reset voice ID
    
    await _storage.write(key: 'voice_gender', value: gender);
    
    // Clear specific voice selection when gender changes 
    // to prevent using a Female voice for a Male avatar (and vice versa)
    _voiceId = null; 
    await _storage.delete(key: 'voice_id');
    
    debugPrint("Voice: Gender changed to $gender. Cleared previous voice selection.");
  }

  Future<void> setVoiceId(String id) async {
    _voiceId = id;
    await _storage.write(key: 'voice_id', value: id);
    debugPrint("Voice: Set Voice ID to $id");
  }

  Future<void> setVoiceDynamic(bool enabled) async {
    _isVoiceDynamic = enabled;
    await _storage.write(key: 'voice_dynamic', value: enabled.toString());
    debugPrint("Voice: Dynamic Mode set to $enabled");
  }

  Future<List<Map<String, dynamic>>> getVoices() async {
    try {
      final token = await _storage.read(key: 'jwt_token');
      // Construct URL manually to match other endpoints pattern
      // Assuming ApiConstants doesn't have voiceListUrl yet
      final url = '${ApiConstants.baseUrl}/voice/voices'; 
      
      final response = await http.get(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'x-auth-token': token,
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['voices'] != null) {
          return List<Map<String, dynamic>>.from(data['voices']);
        }
      }
    } catch (e) {
      debugPrint("Voice: Failed to fetch voices: $e");
    }
    return [];
  }

  /// Auto-detect language from text
  String _detectLanguage(String text) {
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(text)) return 'ta';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(text)) return 'hi';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) return 'ar';
    if (RegExp(r'[\u4E00-\u9FFF]').hasMatch(text)) return 'zh';
    if (RegExp(r'[\u3040-\u30FF]').hasMatch(text)) return 'ja';
    if (RegExp(r'[\uAC00-\uD7AF]').hasMatch(text)) return 'ko';
    if (RegExp(r'[àâäéèêëîïôûùüç]', caseSensitive: false).hasMatch(text)) return 'fr';
    if (RegExp(r'[áéíóúüñ]', caseSensitive: false).hasMatch(text)) return 'es';
    if (RegExp(r'[äöüß]', caseSensitive: false).hasMatch(text)) return 'de';
    return 'en';
  }

  /// Speak text using backend TTS (Voice.ai)
  Future<void> speak(String text, {
    String? language, 
    double? speed, 
    double? pitch, 
    String? voiceId
  }) async {
    if (text.trim().isEmpty) {
      debugPrint("Voice: Empty text, skipping...");
      return;
    }

    await stop(); // Stop any ongoing playback

    try {
      // Auto-detect language if not provided
      final detectedLang = language ?? _detectLanguage(text);
      
      // Determine Voice ID logic:
      // 1. If specific voiceId passed (preview), use it.
      // 2. If Dynamic Mode is ON, send NULL (Backend picks random).
      // 3. Otherwise, use stored user preference.
      String? targetVoiceId = voiceId;
      if (targetVoiceId == null && !_isVoiceDynamic) {
        targetVoiceId = _voiceId;
      }
      
      debugPrint("Voice: Generating speech for: '$text' (lang: $detectedLang, gender: $_gender, voiceId: ${targetVoiceId ?? 'RANDOM/AUTO'})");

      // Get auth token
      final token = await _storage.read(key: 'jwt_token');
      if (token == null) {
        debugPrint("Voice: No auth token found");
        return;
      }

      // Call backend TTS endpoint
      final response = await http.post(
        Uri.parse(ApiConstants.voiceSpeakUrl),
        headers: {
          'Content-Type': 'application/json',
          'x-auth-token': token,
        },
        body: jsonEncode({
          'text': text,
          'language': detectedLang,
          'gender': _gender,
          'speed': speed,
          'pitch': pitch,
          'voiceId': targetVoiceId,
        }),
      ).timeout(const Duration(seconds: 60));

      if (response.statusCode == 200) {
        // Got audio bytes
        debugPrint("Voice: Received audio (${response.bodyBytes.length} bytes)");

        // Extract Metadata Headers
        final activeName = response.headers['x-active-voice-name'];
        if (activeName != null) {
           activeVoiceDetails.value = {
             'name': activeName,
             'id': response.headers['x-active-voice-id'] ?? '',
             'source': response.headers['x-active-voice-source'] ?? 'Unknown',
             'gender': response.headers['x-active-voice-gender'] ?? 'unknown',
           };
        }

        // Safety check for small responses (likely JSON errors)
        if (response.bodyBytes.length < 1000) {
           try {
             String possibleError = utf8.decode(response.bodyBytes);
             if (possibleError.trim().startsWith('{')) {
                debugPrint("Voice: Received JSON error instead of audio: $possibleError");
                return;
             }
           } catch (_) {} 
        }

        try {
          // Play audio from bytes
          if (kIsWeb) {
            // For web, use BytesSource
            await _audioPlayer.play(BytesSource(response.bodyBytes));
          } else {
            // For mobile, write to temp file and play
            final contentType = response.headers['content-type'];
            // Determine extension (wav, mp3, etc)
            final extension = (contentType != null && contentType.contains('wav')) ? 'wav' : 'mp3';
            
            final tempDir = Directory.systemTemp;
            // Use unique filenames to prevent caching issues
            final tempFile = File('${tempDir.path}/speech_${DateTime.now().millisecondsSinceEpoch}.$extension');
            await tempFile.writeAsBytes(response.bodyBytes);
            await _audioPlayer.play(DeviceFileSource(tempFile.path));
            
            // Clean up temp file after playback
            _audioPlayer.onPlayerComplete.listen((_) async {
              try {
                if (await tempFile.exists()) {
                  await tempFile.delete();
                }
              } catch (e) {
                debugPrint("Voice: Failed to delete temp file: $e");
              }
            });
          }
           debugPrint("Voice: ✓ Playback started");
        } catch (e) {
             debugPrint("Voice: Audio playback failed: $e");
        }

      } else if (response.statusCode == 503 || response.statusCode == 500 || response.statusCode == 502) {
        debugPrint("Voice: Service unavailable (${response.statusCode})");
        try {
          final error = jsonDecode(response.body);
          debugPrint("Voice Error: ${error['message']}");
          if (error['details'] != null) debugPrint("Details: ${error['details']}");
        } catch (_) {
           debugPrint("Raw Body: ${response.body}");
        }
      } else {
        debugPrint("Voice: Failed to generate speech (${response.statusCode})");
      }
    } catch (e) {
      debugPrint("Voice: Error generating/playing speech: $e");
    }
  }

  /// Stop current playback
  Future<void> stop() async {
    await _audioPlayer.stop();
    isSpeakingNotifier.value = false;
  }

  /// Dispose resources
  void dispose() {
    _audioPlayer.dispose();
  }
}
