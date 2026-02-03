import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants.dart';
import '../services/reminder_service.dart';
import '../services/localization_service.dart';
import '../services/settings_service.dart';
import 'add_reminder_screen.dart';
import 'package:iconsax/iconsax.dart';
import 'dart:ui';

class MyRemindersScreen extends StatefulWidget {
  const MyRemindersScreen({super.key});

  @override
  State<MyRemindersScreen> createState() => _MyRemindersScreenState();
}

class _MyRemindersScreenState extends State<MyRemindersScreen> {
  final _storage = const FlutterSecureStorage();
  List<dynamic> _reminders = [];
  bool _isLoading = true;
  final Set<String> _selectedIds = {};
  bool _isSelectionMode = false;

  @override
  void initState() {
    super.initState();
    _fetchReminders();
  }

  Future<void> _fetchReminders() async {
    setState(() => _isLoading = true);
    try {
      final token = await _storage.read(key: 'jwt_token');
      
      final profileResponse = await http.get(
        Uri.parse(ApiConstants.profileUrl),
        headers: {'x-auth-token': token ?? ''},
      );
      
      if (profileResponse.statusCode != 200) throw Exception('Failed to get user info');
      final userId = jsonDecode(profileResponse.body)['_id'];

      final response = await http.get(
        Uri.parse('${ApiConstants.remindersUrl}/$userId'),
        headers: {'x-auth-token': token ?? ''},
      );

      if (response.statusCode == 200) {
        setState(() {
          _reminders = jsonDecode(response.body);
          _isLoading = false;
        });
      } else {
        throw Exception('Failed to load reminders');
      }
    } catch (e) {
      setState(() => _isLoading = false);
      debugPrint('Error fetching reminders: $e');
    }
  }

  Future<void> _refreshSingleReminder(String id) async {
    try {
      final token = await _storage.read(key: 'jwt_token');
      final response = await http.get(
        Uri.parse('${ApiConstants.remindersUrl}/single/$id'),
        headers: {'x-auth-token': token ?? ''},
      );

      if (response.statusCode == 200) {
        final updatedReminder = jsonDecode(response.body);
        setState(() {
          final index = _reminders.indexWhere((r) => r['_id'] == id);
          if (index != -1) {
            _reminders[index] = updatedReminder;
          }
        });
      }
    } catch (e) {
      debugPrint('Error refreshing single reminder: $e');
      // Fallback to full refresh if single refresh fails
      _fetchReminders();
    }
  }

  Future<void> _toggleReminder(String id, bool isActive) async {
    final index = _reminders.indexWhere((r) => r['_id'] == id);
    if (index != -1) {
      setState(() {
        _reminders[index]['isActive'] = isActive;
      });
    }

    try {
      final token = await _storage.read(key: 'jwt_token');
      final response = await http.put(
        Uri.parse('${ApiConstants.remindersUrl}/$id'),
        headers: {
          'Content-Type': 'application/json',
          'x-auth-token': token ?? '',
        },
        body: jsonEncode({'isActive': isActive}),
      );

      if (response.statusCode == 200) {
        final reminder = _reminders[index];
        final int alarmId = id.hashCode;
        if (isActive) {
            final dt = DateTime.parse(reminder['time']);
            if (dt.isAfter(DateTime.now())) {
              await ReminderService().scheduleReminder(
                id: alarmId,
                title: reminder['message'],
                description: reminder['description'],
                dateTime: dt,
                vibrate: reminder['vibration'] ?? false,
              );
            }
        } else {
          await ReminderService().stopReminder(alarmId);
        }
      }

    } catch (e) {
      if (index != -1) {
        setState(() {
          _reminders[index]['isActive'] = !isActive;
        });
      }
      debugPrint('Error toggling reminder: $e');
    }
  }

  Future<void> _deleteReminder(String id) async {
    try {
      final token = await _storage.read(key: 'jwt_token');
      final response = await http.delete(
        Uri.parse('${ApiConstants.remindersUrl}/$id'),
        headers: {'x-auth-token': token ?? ''},
      );

      if (response.statusCode == 200) {
        setState(() {
          _reminders.removeWhere((r) => r['_id'] == id);
          _selectedIds.remove(id);
          if (_selectedIds.isEmpty) _isSelectionMode = false;
        });
        
        await ReminderService().stopReminder(id.hashCode);

        if (mounted && !_isSelectionMode) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppLocalizations.of(context).translate('reminder_deleted'))),
          );
        }
      }
    } catch (e) {
      debugPrint('Error deleting reminder: $e');
    }
  }

  Future<void> _deleteSelectedReminders() async {
    final l10n = AppLocalizations.of(context);
    final count = _selectedIds.length;
    
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.translate('delete_selected')),
        content: Text('${l10n.translate('delete_chat_confirm')} ($count items)'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.translate('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.translate('delete'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() => _isLoading = true);
      final idsToDelete = List<String>.from(_selectedIds);
      for (final id in idsToDelete) {
        await _deleteReminder(id);
      }
      setState(() {
        _isLoading = false;
        _isSelectionMode = false;
        _selectedIds.clear();
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.translate('reminder_deleted'))),
        );
      }
    }
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _isSelectionMode = false;
      } else {
        _selectedIds.add(id);
        _isSelectionMode = true;
      }
    });
  }

  void _selectAll() {
    setState(() {
      if (_selectedIds.length == _reminders.length) {
        _selectedIds.clear();
        _isSelectionMode = false;
      } else {
        _selectedIds.clear();
        for (var r in _reminders) {
          _selectedIds.add(r['_id']);
        }
        _isSelectionMode = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        leading: _isSelectionMode 
          ? IconButton(
              icon: const Icon(Iconsax.close_circle),
              onPressed: () => setState(() {
                _isSelectionMode = false;
                _selectedIds.clear();
              }),
            )
          : null,
        title: ValueListenableBuilder(
          valueListenable: SettingsService().locale,
          builder: (context, locale, _) {
            final l10n = AppLocalizations.of(context);
            return Text(
              _isSelectionMode 
                  ? '${_selectedIds.length} ${l10n.translate('items_selected')}'
                  : l10n.translate('reminders'),
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 22,
                letterSpacing: -1,
              ),
            );
          },
        ),
        actions: [
          if (_isSelectionMode) ...[
            IconButton(
              icon: Icon(
                _selectedIds.length == _reminders.length ? Iconsax.close_circle : Iconsax.category,
              ),
              onPressed: _selectAll,
            ),
            IconButton(
              icon: const Icon(Iconsax.trash, color: Colors.redAccent),
              onPressed: _deleteSelectedReminders,
            ),
          ]
        ],
        backgroundColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(color: Theme.of(context).scaffoldBackgroundColor.withOpacity(0.7)),
          ),
        ),
      ),
      floatingActionButton: _isSelectionMode ? null : FloatingActionButton.extended(
        onPressed: () async {
          final result = await Navigator.of(context).push(
            MaterialPageRoute(builder: (context) => const AddReminderScreen()),
          );
          if (result == true) {
            _fetchReminders();
          }
        },
        backgroundColor: Theme.of(context).colorScheme.primary,
        icon: const Icon(Iconsax.add, color: Colors.white),
        label: Text(AppLocalizations.of(context).translate('add_reminder') ?? 'Add', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ),
      body: ValueListenableBuilder(
        valueListenable: SettingsService().locale,
        builder: (context, locale, _) {
          final l10n = AppLocalizations.of(context);
          return Container(
            color: isDark ? const Color(0xFF111827) : const Color(0xFFFFE4E6),
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: isDark ? Colors.redAccent : Colors.white))
                : _reminders.isEmpty
                    ? Center(
                        child: Text(
                          l10n.translate('no_reminders_set'),
                          style: TextStyle(
                            color: isDark ? Colors.grey[400] : Colors.white70,
                            fontSize: 18,
                          ),
                        ),
                      )
                    : ValueListenableBuilder(
                        valueListenable: SettingsService().dateFormat,
                        builder: (context, dateFormat, _) {
                          return ValueListenableBuilder(
                            valueListenable: SettingsService().timeZone,
                            builder: (context, timeZone, _) {
                              return ListView.builder(
                                padding: EdgeInsets.only(
                                  left: 16,
                                  right: 16,
                                  top: MediaQuery.of(context).padding.top + kToolbarHeight + 16,
                                  bottom: 16,
                                ),
                                itemCount: _reminders.length,
                                itemBuilder: (context, index) {
                                  final reminder = _reminders[index];
                                  final date = DateTime.parse(reminder['time']);
                                  final formattedTime = SettingsService().formatTime(date);
                                  final formattedDate = SettingsService().formatDate(date);
                                  final bool isActive = reminder['isActive'] ?? true;
                                  final bool isSelected = _selectedIds.contains(reminder['_id']);

                                  return GestureDetector(
                                    onLongPress: () => _toggleSelection(reminder['_id']),
                                    onTap: _isSelectionMode ? () => _toggleSelection(reminder['_id']) : null,
                                    child: Container(
                                      margin: const EdgeInsets.only(bottom: 16),
                                      decoration: BoxDecoration(
                                        color: isSelected 
                                            ? Theme.of(context).colorScheme.primary.withOpacity(0.1)
                                            : Theme.of(context).cardColor,
                                        borderRadius: BorderRadius.circular(24),
                                        border: isSelected 
                                            ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
                                            : Border.all(color: Colors.white.withOpacity(0.05)),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(0.04),
                                            blurRadius: 16,
                                            offset: const Offset(0, 8),
                                          ),
                                        ],
                                      ),
                                      child: ListTile(
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                                        leading: Container(
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color: isActive 
                                                ? Theme.of(context).colorScheme.primary.withOpacity(0.1)
                                                : Colors.grey.withOpacity(0.1),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Iconsax.clock,
                                            color: isActive ? Theme.of(context).colorScheme.primary : Colors.grey,
                                            size: 24,
                                          ),
                                        ),
                                        title: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              formattedTime,
                                              style: TextStyle(
                                                color: Theme.of(context).colorScheme.onSurface,
                                                fontSize: 20,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: -0.5,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              reminder['message'],
                                              style: TextStyle(
                                                color: isActive 
                                                    ? Theme.of(context).colorScheme.onSurface 
                                                    : Theme.of(context).colorScheme.onSurface.withOpacity(0.4),
                                                fontWeight: FontWeight.w700,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ],
                                        ),
                                        subtitle: Padding(
                                          padding: const EdgeInsets.only(top: 8),
                                          child: Row(
                                            children: [
                                              Icon(Iconsax.calendar_1, size: 12, color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4)),
                                              const SizedBox(width: 4),
                                              Text(
                                                formattedDate,
                                                style: TextStyle(
                                                  color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4),
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Icon(Iconsax.repeat, size: 12, color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4)),
                                              const SizedBox(width: 4),
                                              Text(
                                                reminder['repeat'] != null ? l10n.translate(reminder['repeat'].toString().toLowerCase()) : l10n.translate('none'),
                                                style: TextStyle(
                                                  color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4),
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        trailing: _isSelectionMode 
                                          ? Checkbox(
                                              value: isSelected,
                                              activeColor: Theme.of(context).colorScheme.primary,
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                                              onChanged: (val) => _toggleSelection(reminder['_id']),
                                            )
                                          : Column(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                Transform.scale(
                                                  scale: 0.8,
                                                  child: Switch(
                                                    value: isActive,
                                                    activeColor: Theme.of(context).colorScheme.primary,
                                                    onChanged: (val) => _toggleReminder(reminder['_id'], val),
                                                  ),
                                                ),
                                              ],
                                            ),
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          );
                        },
                      ),
          );
        },
      ),
    );
  }
}
