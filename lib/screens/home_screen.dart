import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:iconsax/iconsax.dart';
import '../constants.dart';
import 'login_screen.dart';
import 'avatar_companion_home_screen.dart';
import 'user_profile_screen.dart';
import 'my_reminders_screen.dart';
import 'my_appointments_screen.dart';
import 'create_avatar_screen.dart';
import 'find_doctors_screen.dart';
import 'chat_history_screen.dart';
import 'manage_avatar_screen.dart';
import 'settings_screen.dart';
import 'ai_chat_screen.dart';
import 'notifications_screen.dart';
import 'analysis_screen.dart';
import '../services/localization_service.dart';
import '../services/settings_service.dart';
import 'package:lottie/lottie.dart';

import '../services/reminder_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _storage = const FlutterSecureStorage();
  String _userName = 'User';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchProfile();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ReminderService().requestPermissions();
      _showXiaomiWarningIfNeeded();
    });
  }

  Future<void> _showXiaomiWarningIfNeeded() async {
    // Simple check: if we are on Android, show a helpful tip about background permissions
    // In a real app, use device_info_plus to check for 'Xiaomi' manufacturer.
    // For now, we show this once or based on a flag.
    final hasSeenWarning = await _storage.read(key: 'xiaomi_warning_seen');
    if (hasSeenWarning != 'true') {
        if (mounted) {
            showDialog(
                context: context,
                builder: (context) => AlertDialog(
                    title: const Text('Important for Xiaomi/Redmi Users'),
                    content: const Text(
                        'If you are using a Xiaomi, Redmi, or POCO device, you MUST enable "Display pop-up windows while running in the background" for the Avatar to appear.\n\n'
                        '1. Go to Settings > Apps > Manage Apps > Chatbot App\n'
                        '2. Select "Other Permissions"\n'
                        '3. Enable "Display pop-up windows while running in the background"\n'
                        '4. Also enable "Autostart"'
                    ),
                    actions: [
                        TextButton(
                            onPressed: () {
                                Navigator.pop(context);
                                _storage.write(key: 'xiaomi_warning_seen', value: 'true');
                            },
                            child: const Text('I Understand'),
                        ),
                        ElevatedButton(
                            onPressed: () {
                                Navigator.pop(context);
                                _storage.write(key: 'xiaomi_warning_seen', value: 'true');
                                ReminderService().requestPermissions(); // Opens settings
                            },
                            child: const Text('Open Settings'),
                        ),
                    ],
                ),
            );
        }
    }
  }

  Future<void> _fetchProfile() async {
    try {
      final token = await _storage.read(key: 'jwt_token');
      final response = await http.get(
        Uri.parse(ApiConstants.profileUrl),
        headers: {'x-auth-token': token ?? ''},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          _userName = data['username'] ?? 'User';
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      debugPrint('Error fetching profile: $e');
    }
  }

  Future<void> _handleLogout(BuildContext context) async {
    await _storage.delete(key: 'jwt_token');
    await _storage.delete(key: 'userId');

    if (context.mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Scaffold(
      body: _isLoading 
          ? Center(child: CircularProgressIndicator(color: Theme.of(context).colorScheme.primary))
          : ValueListenableBuilder(
              valueListenable: SettingsService().locale,
              builder: (context, locale, _) {
                return Column(
                  children: [
                    // Modern Geometric Header
                    Container(
                      padding: EdgeInsets.only(
                        top: MediaQuery.of(context).padding.top + 20,
                        bottom: 40,
                        left: 28,
                        right: 28,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Theme.of(context).colorScheme.primary,
                            Theme.of(context).colorScheme.primary.withBlue(200),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(40)),
                        boxShadow: [
                          BoxShadow(
                            color: Theme.of(context).colorScheme.primary.withOpacity(0.3),
                            blurRadius: 20,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 24,
                                    backgroundColor: Colors.white.withOpacity(0.2),
                                    child: const Icon(Iconsax.user, color: Colors.white),
                                  ),
                                  const SizedBox(width: 12),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.translate('welcome_back'),
                                        style: TextStyle(
                                          color: Colors.white.withOpacity(0.8),
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      Text(
                                        _userName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  _buildHeaderIcon(Iconsax.notification, () {
                                    Navigator.of(context).push(MaterialPageRoute(builder: (context) => const NotificationsScreen()));
                                  }),
                                  const SizedBox(width: 12),
                                  _buildHeaderIcon(Iconsax.logout, () => _handleLogout(context)),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Scrollable Body
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
                        child: Column(
                          children: [
                            // Premium Grid
                            GridView.count(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              crossAxisCount: 2,
                              crossAxisSpacing: 16,
                              mainAxisSpacing: 16,
                              childAspectRatio: 1.1,
                              children: [
                                _buildPremiumCard(
                                  context,
                                  l10n.translate('create_avatar'),
                                  Iconsax.user_add,
                                  Theme.of(context).colorScheme.primary,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (context) => const CreateAvatarScreen()),
                                  ),
                                ),
                                _buildPremiumCard(
                                  context,
                                  l10n.translate('companion'),
                                  Iconsax.health,
                                  Theme.of(context).colorScheme.secondary,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (context) => const AvatarCompanionHomeScreen()),
                                  ),
                                ),
                                _buildPremiumCard(
                                  context,
                                  l10n.translate('ai_chat'),
                                  Iconsax.message_text,
                                  const Color(0xFF3B82F6),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (context) => const AiChatScreen()),
                                  ),
                                ),
                                _buildPremiumCard(
                                  context,
                                  l10n.translate('find_doctors'),
                                  Iconsax.hospital,
                                  const Color(0xFF06B6D4),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (context) => const FindDoctorsScreen()),
                                  ),
                                ),
                                _buildPremiumCard(
                                  context,
                                  l10n.translate('analysis'),
                                  Iconsax.chart,
                                  const Color(0xFF8B5CF6),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (context) => const AnalysisScreen()),
                                  ),
                                ),
                                _buildPremiumCard(
                                  context,
                                  l10n.translate('reminder_alert'),
                                  Iconsax.notification_bing,
                                  const Color(0xFFEF4444),
                                  hasBadge: true,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (context) => const MyRemindersScreen()),
                                  ),
                                ),
                                _buildPremiumCard(
                                  context,
                                  'My Bookings',
                                  Iconsax.calendar_tick,
                                  const Color(0xFF10B981),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (context) => const MyAppointmentsScreen()),
                                  ),
                                ),
                                _buildPremiumCard(
                                  context,
                                  l10n.translate('profile'),
                                  Iconsax.user,
                                  const Color(0xFF64748B),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (context) => const UserProfileScreen()),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildHeaderIcon(IconData icon, VoidCallback onTap) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(14),
      ),
      child: IconButton(
        icon: Icon(icon, color: Colors.white, size: 22),
        onPressed: onTap,
      ),
    );
  }

  Widget _buildPremiumCard(
    BuildContext context,
    String title,
    IconData icon,
    Color accentColor, {
    required VoidCallback onTap,
    bool hasBadge = false,
  }) {
    bool isHovered = false;
    
    return StatefulBuilder(
      builder: (context, setCardState) => MouseRegion(
        onEnter: (_) => setCardState(() => isHovered = true),
        onExit: (_) => setCardState(() => isHovered = false),
        child: GestureDetector(
          onTapDown: (_) => setCardState(() => isHovered = true),
          onTapUp: (_) => setCardState(() => isHovered = false),
          onTapCancel: () => setCardState(() => isHovered = false),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            transform: Matrix4.identity()
              ..translate(0.0, isHovered ? -8.0 : 0.0)
              ..scale(isHovered ? 1.05 : 1.0),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isHovered 
                    ? accentColor.withOpacity(0.3) 
                    : Theme.of(context).dividerColor.withOpacity(0.05),
                width: isHovered ? 2 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: isHovered 
                      ? accentColor.withOpacity(0.15) 
                      : Colors.black.withOpacity(0.03),
                  blurRadius: isHovered ? 20 : 10,
                  offset: Offset(0, isHovered ? 10 : 4),
                ),
              ],
            ),
            child: Stack(
              children: [
                // Background Decorative Element
                Positioned(
                  right: -10,
                  top: -10,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: isHovered ? 80 : 60,
                    height: isHovered ? 80 : 60,
                    decoration: BoxDecoration(
                      color: accentColor.withOpacity(isHovered ? 0.1 : 0.05),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: isHovered ? 60 : 50,
                        height: isHovered ? 60 : 50,
                        decoration: BoxDecoration(
                          color: accentColor.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Center(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            child: Icon(
                              icon,
                              color: accentColor,
                              size: isHovered ? 32 : 28,
                            ),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.onSurface,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                          if (hasBadge)
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Colors.red,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}



