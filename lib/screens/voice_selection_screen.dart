import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../services/localization_service.dart';
import '../services/xtts_service.dart';

class VoiceSelectionScreen extends StatefulWidget {
  const VoiceSelectionScreen({super.key});

  @override
  State<VoiceSelectionScreen> createState() => _VoiceSelectionScreenState();
}

class _VoiceSelectionScreenState extends State<VoiceSelectionScreen> {
  final XTTSService _xttsService = XTTSService();
  String _selectedGender = 'female';
  String? _selectedVoiceId;
  List<Map<String, dynamic>> _allVoices = [];
  bool _isLoading = true;
  bool _isVoiceDynamic = false; // Added missing state variable

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    
    // Load local state
    _selectedGender = _xttsService.gender;
    _selectedVoiceId = _xttsService.voiceId;
    // Load dynamic setting from service (ensure service has this getter)
    _isVoiceDynamic = _xttsService.isVoiceDynamic; 

    // Fetch voices from backend
    final voices = await _xttsService.getVoices();
    
    if (mounted) {
      setState(() {
        _allVoices = voices;
        _isLoading = false;
        
        // Only force selection if NOT dynamic and NO voice selected
        if (!_isVoiceDynamic && _selectedVoiceId == null && voices.isNotEmpty) {
           final firstMatch = voices.firstWhere(
             (v) => v['gender'] == _selectedGender, 
             orElse: () => voices.first
           );
           _selectedVoiceId = firstMatch['id'];
           _xttsService.setVoiceId(_selectedVoiceId!);
        }
      });
    }
  }

  void _setGender(String gender) {
    setState(() {
      _selectedGender = gender;
    });
    _xttsService.setGender(gender);
    
    // Check if current selected voice matches new gender, if not, switch to first available
    final currentVoice = _allVoices.firstWhere(
      (v) => v['id'] == _selectedVoiceId, 
      orElse: () => {}
    );
    
    if (currentVoice['gender'] != gender) {
        final newDefault = _allVoices.firstWhere(
          (v) => v['gender'] == gender,
          orElse: () => {}
        );
        if (newDefault.isNotEmpty) {
          _setVoiceId(newDefault['id']);
        }
    }
  }

  void _setVoiceId(String id) {
    setState(() {
      _selectedVoiceId = id;
    });
    _xttsService.setVoiceId(id);
  }

  List<Map<String, dynamic>> get _filteredVoices {
    return _allVoices.where((v) => v['gender'] == _selectedGender).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Theme.of(context).scaffoldBackgroundColor : const Color(0xFFF3E5F5),
      appBar: AppBar(
        title: const Text('Voice Settings', style: TextStyle(color: Colors.white)),
        backgroundColor: isDark ? Colors.grey[900] : const Color(0xFF9C27B0),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _isLoading 
        ? Center(child: CircularProgressIndicator(color: isDark ? Colors.white : const Color(0xFF9C27B0)))
        : Column(
            children: [
              // Header Area
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[900] : const Color(0xFF9C27B0),
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(30),
                    bottomRight: Radius.circular(30),
                  ),
                ),
                child: Column(
                  children: [
                    Icon(Iconsax.microphone_2, size: 48, color: Colors.white.withOpacity(0.9)),
                    const SizedBox(height: 16),
                    Text(
                      "Select Voice Gender",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withOpacity(0.9),
                      ),
                    ),
                    const SizedBox(height: 20),
                    // Gender Indicator (Locked to Avatar)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(50),
                        border: Border.all(color: Colors.white.withOpacity(0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _selectedGender == 'male' ? Icons.man : Icons.woman, 
                            color: Colors.white,
                            size: 24,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            "${_selectedGender[0].toUpperCase()}${_selectedGender.substring(1)} Voice",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(Icons.lock_outline, size: 14, color: Colors.white.withOpacity(0.6)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    
                    // Dynamic Voice Mode Toggle
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white.withOpacity(0.2)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Iconsax.shuffle, color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  "Dynamic Voice Mode",
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  "Randomly changes when Avatar changes",
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.8),
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _isVoiceDynamic,
                            onChanged: (val) {
                              setState(() => _isVoiceDynamic = val);
                              _xttsService.setVoiceDynamic(val);
                              // We NO LONGER clear the ID. We keep it as the "preference"
                              // which will apply if Dynamic is turned OFF.
                            },
                            activeColor: Colors.white,
                            activeTrackColor: Colors.greenAccent,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              
              const SizedBox(height: 20),
              
              // Voice List Title
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "Available Voices (${_selectedGender.toUpperCase()})",
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white70 : Colors.grey[700],
                      ),
                    ),
                    if (_isVoiceDynamic)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.orange.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.orange),
                        ),
                        child: Text(
                          "Auto-Random Enabled",
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.orangeAccent : Colors.orange,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // Voice List (Disabled if Dynamic is ON)
              Expanded(
                child: Opacity(
                  opacity: _isVoiceDynamic ? 0.7 : 1.0, // Reduced fade so it's readable
                  child: AbsorbPointer(
                    absorbing: _isVoiceDynamic,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _filteredVoices.length,
                      itemBuilder: (context, index) {
                        final voice = _filteredVoices[index];
                        // Show selection even if Dynamic is ON (User wants to see their preference)
                        final isSelected = voice['id'] == _selectedVoiceId;
                        
                        return GestureDetector(
                          onTap: () {
                             // Turning off Dynamic Mode implicitly if they pick a voice?
                             // User requirement: "off means it will selected voice".
                             // So if they tap here, we should probably turn OFF dynamic mode.
                             setState(() => _isVoiceDynamic = false);
                             _xttsService.setVoiceDynamic(false);
                             _setVoiceId(voice['id']);
                          },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: isSelected 
                                ? (isDark ? Colors.green.withOpacity(0.2) : Colors.green.shade50)
                                : (isDark ? Colors.grey[850] : Colors.white),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected 
                                  ? Colors.green
                                  : Colors.transparent,
                                width: 2,
                              ),
                              boxShadow: [
                                if (!isSelected)
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.05),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: isSelected 
                                      ? Colors.green.withOpacity(0.2)
                                      : (isDark ? Colors.grey[800] : Colors.grey[200]),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isSelected ? Icons.check : Iconsax.microphone,
                                    color: isSelected ? Colors.green : (isDark ? Colors.white54 : Colors.grey),
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        voice['name'] ?? 'Unknown Voice',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: isDark ? Colors.white : Colors.black87,
                                        ),
                                      ),
                                      Text(
                                        "Natural AI Voice", 
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: isDark ? Colors.white54 : Colors.grey[600],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isSelected)
                                  const Icon(
                                    Icons.check_circle,
                                    color: Colors.green,
                                    size: 24,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
    );
  }

  Widget _buildGenderTab(String value, String label, IconData icon) {
    final isSelected = _selectedGender == value;
    return GestureDetector(
      onTap: () => _setGender(value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(40),
        ),
        child: Row(
          children: [
            Icon(
              icon, 
              size: 20, 
              color: isSelected ? const Color(0xFF9C27B0) : Colors.white70
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? const Color(0xFF9C27B0) : Colors.white70,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
