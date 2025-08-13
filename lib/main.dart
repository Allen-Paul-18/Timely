import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz;

part 'main.g.dart';

@HiveType(typeId: 0)
class Reminder extends HiveObject {
  @HiveField(0)
  String label;

  @HiveField(1)
  DateTime dateTime;

  @HiveField(2)
  int notificationId;

  Reminder({required this.label, required this.dateTime, required this.notificationId});
}

final FlutterLocalNotificationsPlugin notificationsPlugin =
FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    // Initialize timezone
    tz.initializeTimeZones();

    await _initNotifications();
    await _requestPermissions();

    // Initialize Hive
    await Hive.initFlutter();
    Hive.registerAdapter(ReminderAdapter());
    final remindersBox = await Hive.openBox<Reminder>('reminders');

    runApp(MyApp(remindersBox: remindersBox));
  } catch (e) {
    print('Error initializing app: $e');
    runApp(const ErrorApp());
  }
}

Future<void> _requestPermissions() async {
  try {
    // Request notification permissions
    await Permission.notification.request();

    // For Android 13+ notification permission
    if (await Permission.notification.isDenied) {
      await Permission.notification.request();
    }

    // For Android 12+ exact alarm permission
    if (await Permission.scheduleExactAlarm.isDenied) {
      await Permission.scheduleExactAlarm.request();
    }
  } catch (e) {
    print('Error requesting permissions: $e');
  }
}

Future<void> _initNotifications() async {
  try {
    const AndroidInitializationSettings androidSettings =
    AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
    DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await notificationsPlugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        // Handle notification tap
        print('Notification tapped: ${response.payload}');
      },
    );

    // Create notification channel for Android 8.0+
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'reminder_channel',
      'Reminders',
      description: 'Notifications for scheduled reminders',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    );

    final AndroidFlutterLocalNotificationsPlugin? androidImplementation =
    notificationsPlugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (androidImplementation != null) {
      await androidImplementation.createNotificationChannel(channel);

      // Request exact alarm permission for Android 12+
      await androidImplementation.requestExactAlarmsPermission();
    }
  } catch (e) {
    print('Error initializing notifications: $e');
  }
}

class ErrorApp extends StatelessWidget {
  const ErrorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text(
            'Error initializing app. Please restart.',
            style: TextStyle(fontSize: 18),
          ),
        ),
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  final Box<Reminder> remindersBox;
  const MyApp({super.key, required this.remindersBox});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Timely',
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.indigo,
        scaffoldBackgroundColor: const Color(0xFF121212),
        cardColor: const Color(0xFF1E1E1E),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1F1F1F),
          elevation: 0,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: Colors.grey.shade600),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Colors.indigo),
          ),
        ),
      ),
      home: ReminderPage(remindersBox: remindersBox),
    );
  }
}

class ReminderPage extends StatefulWidget {
  final Box<Reminder> remindersBox;
  const ReminderPage({super.key, required this.remindersBox});

  @override
  State<ReminderPage> createState() => _ReminderPageState();
}

class _ReminderPageState extends State<ReminderPage> {
  final TextEditingController labelController = TextEditingController();
  DateTime? selectedTime;
  bool isLoading = false;
  int? editingIndex;

  @override
  void dispose() {
    labelController.dispose();
    super.dispose();
  }

  int _generateNotificationId() {
    return DateTime.now().millisecondsSinceEpoch % 100000000;
  }

  bool _isValidDateTime(DateTime dateTime) {
    return dateTime.isAfter(DateTime.now().add(const Duration(seconds: 10)));
  }

  String? _validateInput() {
    if (labelController.text.trim().isEmpty) {
      return 'Please enter a reminder name';
    }
    if (selectedTime == null) {
      return 'Please select date and time';
    }
    if (!_isValidDateTime(selectedTime!)) {
      return 'Please select a time at least 10 seconds in the future';
    }
    return null;
  }

  Future<void> _cancelNotification(int notificationId) async {
    try {
      await notificationsPlugin.cancel(notificationId);
    } catch (e) {
      print('Error cancelling notification: $e');
    }
  }

  Future<void> _scheduleNotification(String label, DateTime dateTime, int notificationId) async {
    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'reminder_channel',
        'Reminders',
        channelDescription: 'Notifications for scheduled reminders',
        importance: Importance.max,
        priority: Priority.high,
        showWhen: true,
        enableVibration: true,
        playSound: true,
        icon: '@mipmap/ic_launcher',
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      const NotificationDetails details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      // Convert to timezone aware datetime
      final scheduledDate = tz.TZDateTime.from(dateTime, tz.local);

      await notificationsPlugin.zonedSchedule(
        notificationId,
        'Timely Reminder',
        label,
        scheduledDate,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        payload: label,
      );
    } catch (e) {
      print('Error scheduling notification: $e');
      rethrow;
    }
  }

  void scheduleReminder() async {
    final validation = _validateInput();
    if (validation != null) {
      _showSnackBar(validation, isError: true);
      return;
    }

    setState(() => isLoading = true);

    try {
      final notificationId = _generateNotificationId();

      if (editingIndex != null) {
        // Edit existing reminder
        final reminder = widget.remindersBox.getAt(editingIndex!);
        if (reminder != null) {
          // Cancel old notification
          await _cancelNotification(reminder.notificationId);

          // Update reminder
          reminder.label = labelController.text.trim();
          reminder.dateTime = selectedTime!;
          reminder.notificationId = notificationId;
          await reminder.save();
        }
      } else {
        // Add new reminder
        await widget.remindersBox.add(Reminder(
          label: labelController.text.trim(),
          dateTime: selectedTime!,
          notificationId: notificationId,
        ));
      }

      // Schedule new notification
      await _scheduleNotification(
        labelController.text.trim(),
        selectedTime!,
        notificationId,
      );

      _resetForm();
      _showSnackBar(editingIndex != null
          ? 'Reminder updated successfully!'
          : 'Reminder set successfully!');

    } catch (e) {
      print('Error scheduling reminder: $e');
      _showSnackBar('Error setting reminder. Please try again.', isError: true);
    } finally {
      setState(() => isLoading = false);
    }
  }

  void _resetForm() {
    labelController.clear();
    selectedTime = null;
    editingIndex = null;
    setState(() {});
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : Colors.green,
        duration: Duration(seconds: isError ? 4 : 2),
      ),
    );
  }

  void pickDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: selectedTime ?? now.add(const Duration(hours: 1)),
      firstDate: now,
      lastDate: DateTime(2100),
    );

    if (date != null) {
      final time = await showTimePicker(
        context: context,
        initialTime: selectedTime != null
            ? TimeOfDay.fromDateTime(selectedTime!)
            : TimeOfDay(hour: now.hour + 1, minute: now.minute),
      );

      if (time != null) {
        selectedTime = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        );
        setState(() {});
      }
    }
  }

  void editReminder(int index) {
    final reminder = widget.remindersBox.getAt(index);
    if (reminder == null) return;

    setState(() {
      editingIndex = index;
      labelController.text = reminder.label;
      selectedTime = reminder.dateTime;
    });

    // Scroll to top to show the form
    _scrollToTop();
  }

  void _scrollToTop() {
    // Add a small delay to ensure the form is updated first
    Future.delayed(const Duration(milliseconds: 100), () {
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    });
  }

  void deleteReminder(int index) async {
    final reminder = widget.remindersBox.getAt(index);
    if (reminder == null) return;

    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Reminder'),
        content: Text('Are you sure you want to delete "${reminder.label}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        // Cancel the notification
        await _cancelNotification(reminder.notificationId);

        // Delete from Hive
        await widget.remindersBox.deleteAt(index);

        // Reset form if editing this reminder
        if (editingIndex == index) {
          _resetForm();
        } else if (editingIndex != null && editingIndex! > index) {
          editingIndex = editingIndex! - 1;
        }

        _showSnackBar('Reminder deleted successfully!');
      } catch (e) {
        print('Error deleting reminder: $e');
        _showSnackBar('Error deleting reminder. Please try again.', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Timely'),
        actions: [
          if (editingIndex != null)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: _resetForm,
              tooltip: 'Cancel editing',
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            const Text(
              "Timely",
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              editingIndex != null ? "Edit your reminder" : "Set your reminders with ease",
              style: const TextStyle(fontSize: 16, color: Colors.grey),
            ),
            const SizedBox(height: 24),

            // Input form
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: labelController,
                      decoration: const InputDecoration(
                        labelText: 'Reminder name',
                        hintText: 'e.g., Take medicine, Call mom, etc.',
                      ),
                      textInputAction: TextInputAction.done,
                    ),
                    const SizedBox(height: 16),

                    // Date time picker button
                    OutlinedButton.icon(
                      onPressed: pickDateTime,
                      icon: const Icon(Icons.schedule),
                      label: Text(
                        selectedTime == null
                            ? 'Select Date & Time'
                            : DateFormat('MMM dd, yyyy • hh:mm a').format(selectedTime!),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Set reminder button
                    ElevatedButton(
                      onPressed: isLoading ? null : scheduleReminder,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: isLoading
                          ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                          : Text(editingIndex != null ? 'Update Reminder' : 'Set Reminder'),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // List header
            const Text(
              'Your Reminders',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),

            // List of reminders
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: widget.remindersBox.listenable(),
                builder: (context, Box<Reminder> box, _) {
                  if (box.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.schedule,
                            size: 64,
                            color: Colors.grey.shade600,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            "No reminders set yet",
                            style: TextStyle(
                              fontSize: 18,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            "Create your first reminder above",
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  // Sort reminders by date
                  final sortedReminders = <MapEntry<int, Reminder>>[];
                  for (int i = 0; i < box.length; i++) {
                    final reminder = box.getAt(i);
                    if (reminder != null) {
                      sortedReminders.add(MapEntry(i, reminder));
                    }
                  }
                  sortedReminders.sort((a, b) => a.value.dateTime.compareTo(b.value.dateTime));

                  return ListView.builder(
                    itemCount: sortedReminders.length,
                    itemBuilder: (context, listIndex) {
                      final entry = sortedReminders[listIndex];
                      final index = entry.key;
                      final reminder = entry.value;
                      final isPast = reminder.dateTime.isBefore(DateTime.now());
                      final isEditing = editingIndex == index;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        color: isEditing
                            ? Colors.indigo.withOpacity(0.1)
                            : isPast
                            ? Colors.grey.withOpacity(0.1)
                            : null,
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: isPast
                                ? Colors.grey
                                : isEditing
                                ? Colors.indigo
                                : Colors.indigo.withOpacity(0.7),
                            child: Icon(
                              isPast ? Icons.history : Icons.schedule,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            reminder.label,
                            style: TextStyle(
                              fontWeight: isEditing ? FontWeight.bold : FontWeight.normal,
                              color: isPast ? Colors.grey : null,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                DateFormat('MMM dd, yyyy • hh:mm a').format(reminder.dateTime),
                                style: TextStyle(
                                  color: isPast ? Colors.grey : Colors.grey.shade400,
                                ),
                              ),
                              if (isPast)
                                Text(
                                  'Expired',
                                  style: TextStyle(
                                    color: Colors.grey.shade600,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!isPast)
                                IconButton(
                                  icon: Icon(
                                    Icons.edit,
                                    color: isEditing ? Colors.indigo : Colors.grey,
                                  ),
                                  onPressed: () => editReminder(index),
                                  tooltip: 'Edit reminder',
                                ),
                              IconButton(
                                icon: const Icon(Icons.delete, color: Colors.red),
                                onPressed: () => deleteReminder(index),
                                tooltip: 'Delete reminder',
                              ),
                            ],
                          ),
                          isThreeLine: isPast,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}