import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../firebase_options.dart';
import '../env/app_config.dart';

/// Class-reminder pushes, receive side only.
///
/// Sending is a server job: FCM has no client-side scheduling, so a Cloud
/// Function has to fan out reminders ahead of each class. That work is
/// deferred, so nothing here sends anything — the app registers its token and
/// knows what to do when a message arrives.
///
/// Must match the channel id declared in AndroidManifest.xml.
const String kClassReminderChannelId = 'class_reminder';

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

/// Must be a top-level function: the background isolate has no access to the
/// app's state and re-initialises Firebase itself.
@pragma('vm:entry-point')
Future<void> _onBackgroundMessage(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  debugPrint('[FCM] background message: ${message.messageId}');
}

Future<void> registerBackgroundMessageHandler() async {
  FirebaseMessaging.onBackgroundMessage(_onBackgroundMessage);
}

class FcmService {
  FcmService(this._messaging, this._firestore);

  final FirebaseMessaging _messaging;
  final FirebaseFirestore _firestore;

  /// Requests permission, wires the foreground handler and stores the token
  /// against the member.
  Future<void> start({required String userId}) async {
    if (!AppConfig.useFirebase) return;

    await _messaging.requestPermission();
    await _initLocalNotifications();

    final token = await _messaging.getToken();
    if (token != null) await _saveToken(userId, token);
    _messaging.onTokenRefresh.listen((next) => _saveToken(userId, next));

    // Android does not display notifications while the app is foregrounded,
    // so the banner has to be raised by hand.
    FirebaseMessaging.onMessage.listen(_showForeground);
  }

  Future<void> _initLocalNotifications() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await _localNotifications.initialize(settings: settings);

    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            kClassReminderChannelId,
            '수업 알림',
            description: '예약한 수업 시작 전에 보내는 알림',
            importance: Importance.high,
          ),
        );
  }

  Future<void> _showForeground(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;

    await _localNotifications.show(
      id: notification.hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          kClassReminderChannelId,
          '수업 알림',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<void> _saveToken(String userId, String token) async {
    await _firestore.collection('users').doc(userId).set(
      {
        'fcmTokens': FieldValue.arrayUnion([token]),
      },
      SetOptions(merge: true),
    );
  }
}
