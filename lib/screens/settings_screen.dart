/// User-facing settings screen.
///
/// Exposes language preference, AT Protocol sync configuration, Google Drive
/// backup, local export/import, and links to project resources.
library;

import 'package:bluepills/services/export_service.dart';
import 'package:bluepills/services/import_service.dart';
import 'package:bluepills/services/google_drive_service.dart';
import 'package:bluepills/services/backup_service.dart';
import 'package:flutter/material.dart';
import 'package:bluepills/services/config_service.dart';
import 'package:bluepills/services/sync_service.dart';
import 'package:bluepills/l10n/app_localizations.dart';
import 'package:bluepills/notifications/notification_helper.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Stateful screen widget that renders all user-configurable preferences.
class SettingsScreen extends StatefulWidget {
  /// Creates the settings screen.
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ConfigService _configService = ConfigService();
  final SyncService _syncService = SyncService();
  final BackupService _backupService = BackupService();
  final GoogleDriveService _googleDriveService = GoogleDriveService();
  final ExportService _exportService = ExportService();
  final ImportService _importService = ImportService();
  final NotificationHelper _notificationHelper = NotificationHelper();

  final _formKey = GlobalKey<FormState>();
  final _handleController = TextEditingController();
  final _passwordController = TextEditingController();
  final _pdsController = TextEditingController();

  bool _isGoogleAuthenticated = false;
  String? _googleUser;
  NotificationPermissionStatus? _notificationStatus;
  String? _appVersion;

  @override
  void initState() {
    super.initState();
    final config = _configService.config;
    _handleController.text = config.blueskyHandle ?? '';
    _pdsController.text = config.pdsUrl ?? 'https://bsky.social';
    _checkGoogleStatus();
    _checkNotificationStatus();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (mounted) {
      setState(() {
        _appVersion = packageInfo.version;
      });
    }
  }

  Future<void> _checkGoogleStatus() async {
    final isAuthenticated = await _googleDriveService.isAuthenticated();
    final user = await _googleDriveService.getUserEmail();
    if (mounted) {
      setState(() {
        _isGoogleAuthenticated = isAuthenticated;
        _googleUser = user;
      });
    }
  }

  Future<void> _checkNotificationStatus() async {
    final status = await _notificationHelper.checkPermissionStatus();
    if (mounted) {
      setState(() {
        _notificationStatus = status;
      });
    }
  }

  Future<void> _toggleRemindersEnabled(bool enabled) async {
    await _configService.updateNotificationsEnabled(enabled);
    if (enabled) {
      await _notificationHelper.requestNotificationPermission();
      await _notificationHelper.requestExactAlarmPermission();
      await _notificationHelper.rescheduleAllReminders();
    } else {
      await _notificationHelper.cancelAllNotifications();
    }
    await _checkNotificationStatus();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _enableNotificationPermission() async {
    final granted = await _notificationHelper.requestNotificationPermission();
    if (!granted) {
      await _notificationHelper.openNotificationSettings();
    }
    await _checkNotificationStatus();
  }

  Future<void> _enableExactAlarmPermission() async {
    await _notificationHelper.requestExactAlarmPermission();
    await _checkNotificationStatus();
  }

  @override
  void dispose() {
    _handleController.dispose();
    _passwordController.dispose();
    _pdsController.dispose();
    super.dispose();
  }

  void _saveSyncSettings() async {
    if (_formKey.currentState!.validate()) {
      final localizations = AppLocalizations.of(context)!;
      try {
        await _configService.updateSyncConfig(
          syncEnabled: true,
          blueskyHandle: _handleController.text.trim(),
          appPassword: _passwordController.text,
          pdsUrl: _pdsController.text.trim(),
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(localizations.blueskySyncEnabledSuccessfully),
              backgroundColor: Colors.green,
            ),
          );
          _passwordController.clear();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(localizations.failedToEnableSync(e.toString())),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  void _disableSync() async {
    final localizations = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(localizations.disableBlueSkySync),
        content: Text(localizations.disableBlueSkySyncConfirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(localizations.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              localizations.disable,
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await _configService.updateSyncConfig(syncEnabled: false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(localizations.blueskySyncDisabled)),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(localizations.failedToDisableSync(e.toString())),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  Future<void> _syncNow() async {
    final localizations = AppLocalizations.of(context)!;
    final success = await _syncService.performFullSync();
    if (!mounted) return;
    // Rebuild to show the new last-synced time.
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? localizations.syncCompletedSuccessfully
              : localizations.syncFailed(
                  _syncService.lastError ?? localizations.unknownError,
                ),
        ),
        backgroundColor: success ? Colors.green : Colors.red,
      ),
    );
  }

  Future<void> _backupNow() async {
    final localizations = AppLocalizations.of(context)!;
    try {
      await _backupService.backup();
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(localizations.backupSuccessful),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(localizations.backupFailed(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _restoreNow() async {
    final localizations = AppLocalizations.of(context)!;
    try {
      final success = await _backupService.restore();
      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(localizations.restoreSuccessful),
              backgroundColor: Colors.green,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(localizations.noBackupFound),
              backgroundColor: Colors.orange,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(localizations.restoreFailed(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _exportData() async {
    final localizations = AppLocalizations.of(context)!;
    try {
      await _exportService.exportMedications();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(localizations.dataExportedSuccessfully),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(localizations.failedToExportData(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _importData() async {
    final localizations = AppLocalizations.of(context)!;
    try {
      final imported = await _importService.importMedications();
      // Nothing to report when the user cancelled the file picker.
      if (imported && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(localizations.dataImportedSuccessfully),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(localizations.failedToImportData(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final config = _configService.config;

    return Scaffold(
      appBar: AppBar(
        title: Text(localizations.settings),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: ListView(
        children: [
          // BlueSky Sync Section
          _buildSectionHeader(localizations.blueskySynchronization),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: config.syncEnabled
                ? Card(
                    color: Colors.green.withValues(alpha: 0.1),
                    child: ListTile(
                      leading: const Icon(Icons.sync, color: Colors.green),
                      title: Text(localizations.status),
                      subtitle: Text(localizations.loggedIn),
                      trailing: TextButton(
                        onPressed: _disableSync,
                        child: Text(localizations.logout),
                      ),
                    ),
                  )
                : Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _handleController,
                          decoration: InputDecoration(
                            labelText: localizations.blueSkyHandle,
                            hintText: localizations.yourHandleBskySocial,
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return localizations.pleaseEnterYourBlueskyHandle;
                            }
                            return null;
                          },
                        ),
                        TextFormField(
                          controller: _passwordController,
                          decoration: InputDecoration(
                            labelText: localizations.appPassword,
                          ),
                          obscureText: true,
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return localizations.pleaseEnterYourAppPassword;
                            }
                            return null;
                          },
                        ),
                        TextFormField(
                          controller: _pdsController,
                          decoration: InputDecoration(
                            labelText: localizations.personalDataServerPDSURL,
                            hintText: localizations.yourPdsExampleCom,
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return localizations.pleaseEnterYourPDSURL;
                            }
                            if (!value.startsWith('http')) {
                              return localizations.pleaseEnterAValidURL;
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _saveSyncSettings,
                          child: Text(localizations.login),
                        ),
                      ],
                    ),
                  ),
          ),
          if (config.syncEnabled)
            ListTile(
              title: Text(localizations.lastSyncedAt),
              subtitle: Text(
                config.lastSyncTime != null
                    ? _formatDateTime(config.lastSyncTime!)
                    : localizations.never,
              ),
              trailing: IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: localizations.syncNow,
                onPressed: _syncNow,
              ),
            ),

          const Divider(),

          // Backup Section
          _buildSectionHeader(localizations.googleDriveBackup),
          if (!_isGoogleAuthenticated)
            ListTile(
              leading: const Icon(Icons.cloud_off),
              title: Text(localizations.connectToGoogleDrive),
              onTap: () async {
                await _googleDriveService.authenticate();
                _checkGoogleStatus();
              },
            )
          else
            Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.cloud_done, color: Colors.blue),
                  title: Text(localizations.status),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(localizations.loggedIn),
                      if (_googleUser != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          _googleUser!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ],
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      await _googleDriveService.signOut();
                      _checkGoogleStatus();
                    },
                    child: Text(localizations.disconnect),
                  ),
                ),
                ListTile(
                  title: Text(localizations.lastBackupAt),
                  subtitle: Text(
                    config.lastBackupTime != null
                        ? _formatDateTime(config.lastBackupTime!)
                        : localizations.never,
                  ),
                  trailing: ElevatedButton(
                    onPressed: _backupNow,
                    child: Text(localizations.backupNow),
                  ),
                ),
                ListTile(
                  title: Text(localizations.restoreFromGoogleDrive),
                  trailing: ElevatedButton(
                    onPressed: _restoreNow,
                    child: Text(localizations.restoreNow),
                  ),
                ),
              ],
            ),

          const Divider(),

          // Data Management Section
          _buildSectionHeader(localizations.dataManagement),
          ListTile(
            leading: const Icon(Icons.file_upload),
            title: Text(localizations.exportData),
            onTap: _exportData,
          ),
          ListTile(
            leading: const Icon(Icons.file_download),
            title: Text(localizations.importData),
            onTap: _importData,
          ),

          const Divider(),

          // Language Section
          _buildSectionHeader(localizations.language),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: DropdownButtonFormField<String>(
              initialValue: config.languageCode,
              decoration: InputDecoration(
                labelText: localizations.selectLanguage,
              ),
              items: AppLocalizations.supportedLocales.map((locale) {
                return DropdownMenuItem<String>(
                  value: locale.languageCode,
                  child: Text(
                    {
                          'en': localizations.english,
                          'fi': localizations.finnish,
                          'sv': localizations.swedish,
                          'de': localizations.german,
                          'es': localizations.spanish,
                        }[locale.languageCode] ??
                        locale.languageCode,
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  _configService.updateLanguage(value);
                }
              },
            ),
          ),

          const Divider(),

          // Notification Section
          _buildSectionHeader(localizations.notifications),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active),
            title: Text(localizations.remindersEnabled),
            subtitle: Text(localizations.remindersEnabledDescription),
            value: config.notificationsEnabled,
            onChanged: (value) => _toggleRemindersEnabled(value),
          ),
          if (config.notificationsEnabled) ...[
            _buildPermissionTile(
              localizations: localizations,
              label: localizations.notificationPermission,
              granted: _notificationStatus?.notificationsGranted,
              onEnable: _enableNotificationPermission,
            ),
            _buildPermissionTile(
              localizations: localizations,
              label: localizations.exactAlarmPermission,
              granted: _notificationStatus?.exactAlarmsGranted,
              onEnable: _enableExactAlarmPermission,
            ),
          ],
          ListTile(
            leading: const Icon(Icons.notifications),
            title: Text(localizations.testNotification),
            enabled: config.notificationsEnabled,
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              await NotificationHelper().scheduleNotification(
                // Medication ids start at 1, so 0 can never collide with a
                // real reminder or make the "Take" action log a dose.
                id: 0,
                title: 'Test Notification',
                body: 'This is a test notification from BluePills',
                scheduledTime: DateTime.now().add(const Duration(seconds: 5)),
                repeat: false,
              );
              if (mounted) {
                messenger.showSnackBar(
                  SnackBar(content: Text(localizations.notificationSent)),
                );
              }
            },
          ),

          const Divider(),

          // About Section
          _buildSectionHeader(localizations.about),
          ListTile(
            title: Text(localizations.version),
            subtitle: Text(_appVersion ?? '...'),
          ),
          ListTile(
            title: Text(localizations.privacyPolicy),
            onTap: () async {
              final url = Uri.parse('https://bluepills.app/privacy');
              if (await canLaunchUrl(url)) {
                await launchUrl(url);
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildPermissionTile({
    required AppLocalizations localizations,
    required String label,
    required bool? granted,
    required VoidCallback onEnable,
  }) {
    final isGranted = granted ?? true;
    return ListTile(
      leading: Icon(
        isGranted ? Icons.check_circle : Icons.error,
        color: isGranted ? Colors.green : Colors.orange,
      ),
      title: Text(label),
      subtitle: Text(
        isGranted
            ? localizations.permissionGranted
            : localizations.permissionDenied,
      ),
      trailing: isGranted
          ? null
          : TextButton(onPressed: onEnable, child: Text(localizations.enable)),
    );
  }

  String _formatDateTime(DateTime dateTime) {
    return '${dateTime.day}/${dateTime.month}/${dateTime.year} '
        '${dateTime.hour.toString().padLeft(2, '0')}:'
        '${dateTime.minute.toString().padLeft(2, '0')}';
  }
}
