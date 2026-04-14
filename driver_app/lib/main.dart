import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const DriverApp());
}

enum _GpsTrackingProfile {
  eco(intervalSeconds: 5, distanceFilterMeters: 20, nameLabel: 'Eco'),
  balanced(intervalSeconds: 3, distanceFilterMeters: 10, nameLabel: 'Balanced'),
  highFrequency(intervalSeconds: 2, distanceFilterMeters: 5, nameLabel: 'High');

  const _GpsTrackingProfile({
    required this.intervalSeconds,
    required this.distanceFilterMeters,
    required this.nameLabel,
  });

  final int intervalSeconds;
  final int distanceFilterMeters;
  final String nameLabel;
}

class DriverApp extends StatefulWidget {
  const DriverApp({super.key});

  @override
  State<DriverApp> createState() => _DriverAppState();
}

class _DriverAppState extends State<DriverApp> {
  static const String _themeStorageKey = 'driver_theme_mode_v1';
  bool _isDarkMode = false;

  @override
  void initState() {
    super.initState();
    _loadThemePreference();
  }

  Future<void> _loadThemePreference() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool(_themeStorageKey);
    if (saved == null) return;
    if (!mounted) return;
    setState(() {
      _isDarkMode = saved;
    });
  }

  Future<void> _toggleTheme() async {
    final next = !_isDarkMode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_themeStorageKey, next);
    if (!mounted) return;
    setState(() {
      _isDarkMode = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF163B57);
    final lightTheme = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        primary: seedColor,
        secondary: const Color(0xFFCA7C19),
        surface: const Color(0xFFF8F4EC),
      ),
      scaffoldBackgroundColor: const Color(0xFFF4F7FA),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFD7E2EF)),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: Color(0xFFE0E7EF)),
        ),
      ),
      useMaterial3: true,
    );

    final darkTheme = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF0C1622),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF132333),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF2B3E52)),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: Color(0xFF2B3E52)),
        ),
      ),
      useMaterial3: true,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Transport Driver',
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: DriverHomePage(
        isDarkMode: _isDarkMode,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}

class DriverHomePage extends StatefulWidget {
  const DriverHomePage({
    super.key,
    required this.isDarkMode,
    required this.onToggleTheme,
  });

  final bool isDarkMode;
  final Future<void> Function() onToggleTheme;

  @override
  State<DriverHomePage> createState() => _DriverHomePageState();
}

class _DriverHomePageState extends State<DriverHomePage> {
  final TextEditingController _baseUrlController =
      TextEditingController(text: 'http://127.0.0.1:8000/api');
  final TextEditingController _emailController =
      TextEditingController(text: 'driver1@tracker.test');
  final TextEditingController _passwordController =
      TextEditingController(text: 'password');
  final TextEditingController _incidentController = TextEditingController();

  Timer? _gpsTimer;
  StreamSubscription<Position>? _positionSubscription;

  bool _loading = false;
  bool _autoGpsEnabled = false;
  bool _usingLiveGps = false;
  bool _overspeeding = false;
  bool _sendingGps = false;
  String _status = 'Ready to connect.';
  String _token = '';
  int _gpsSentCount = 0;
  int _queuedGpsCount = 0;

  Map<String, dynamic>? _user;
  Map<String, dynamic>? _assignedBus;
  Map<String, dynamic>? _activeTrip;
  final List<Map<String, dynamic>> _pendingGpsQueue = [];
  static const double _speedLimitKmh = 60;
  static const String _gpsQueueStorageKey = 'driver_pending_gps_queue_v1';
  static const double _gpsSmoothingAlpha = 0.35;
  static const int _maxGpsAccuracyMeters = 60;
  static const int _maxGpsStaleSeconds = 15;
  static const int _maxGpsSpikeKmh = 140;

  double? _smoothedLatitude;
  double? _smoothedLongitude;
  double? _smoothedSpeedKmh;
  double? _smoothedHeading;
  DateTime? _lastAcceptedGpsAt;
  double? _lastAcceptedLatitude;
  double? _lastAcceptedLongitude;
  _GpsTrackingProfile _trackingProfile = _GpsTrackingProfile.balanced;

  @override
  void initState() {
    super.initState();
    _loadQueuedGps();
  }

  @override
  void dispose() {
    _gpsTimer?.cancel();
    _positionSubscription?.cancel();
    _baseUrlController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _incidentController.dispose();
    super.dispose();
  }

  String get _baseUrl => _baseUrlController.text.trim();

  Future<void> _login() async {
    await _runTask(() async {
      final response = await http.post(
        Uri.parse('$_baseUrl/login'),
        headers: _headers(withAuth: false),
        body: jsonEncode({
          'email': _emailController.text.trim(),
          'password': _passwordController.text,
          'device_name': 'driver-mobile-app',
        }),
      );

      final payload = _decode(response.body);

      if (response.statusCode >= 400) {
        throw Exception(payload['message'] ?? 'Login failed.');
      }

      final data = _asMap(payload['data']) ?? <String, dynamic>{};

      _token = data['token'] as String? ?? '';
      _user = _asMap(data['user']);
      _status = payload['message'] as String? ?? 'Login successful.';

      await _refreshDriverData(showLoader: false);
      await _flushPendingQueueIfReady();
    });
  }

  Future<void> _logout() async {
    await _runTask(() async {
      if (_token.isNotEmpty) {
        await _authorizedPost('/logout', {});
      }

      _gpsTimer?.cancel();
      _positionSubscription?.cancel();
      _gpsTimer = null;
      _positionSubscription = null;
      _autoGpsEnabled = false;
      _token = '';
      _user = null;
      _assignedBus = null;
      _activeTrip = null;
      _gpsSentCount = 0;
      _resetGpsSmoothing();
      _trackingProfile = _GpsTrackingProfile.balanced;
      _status = 'Logged out successfully.';
    });
  }

  Future<void> _refreshDriverData({bool showLoader = true}) async {
    if (_token.isEmpty) return;

    Future<void> task() async {
      final responses = await Future.wait([
        _authorizedGet('/driver/me/bus'),
        _authorizedGet('/driver/me/active-trip'),
      ]);

      final busResponse = responses[0];
      final tripResponse = responses[1];

      if (busResponse.statusCode < 400) {
        _assignedBus = _asMap(_decode(busResponse.body)['data']);
      }

      if (tripResponse.statusCode < 400) {
        _activeTrip = _asMap(_decode(tripResponse.body)['data']);
      } else {
        _activeTrip = null;
        _autoGpsEnabled = false;
        _gpsTimer?.cancel();
        _positionSubscription?.cancel();
      }

      await _flushPendingQueueIfReady();
      _status = 'Driver dashboard refreshed.';
    }

    if (showLoader) {
      await _runTask(task);
    } else {
      await task();
      if (mounted) setState(() {});
    }
  }

  Future<void> _startTrip() async {
    if (_assignedBus == null || _user == null) return;

    final route = _asMap(_assignedBus!['route']);

    await _runTask(() async {
      final livePosition = await _tryGetLivePosition();
      if (livePosition == null) {
        throw Exception(
          'Live GPS is required to start a trip. Turn on location services and grant permission.',
        );
      }

      final response = await _authorizedPost('/trips/start', {
        'bus_id': _assignedBus!['id'],
        'driver_id': _user!['id'],
        'route_id': route?['id'],
        'start_latitude': livePosition.latitude,
        'start_longitude': livePosition.longitude,
      });

      final payload = _decode(response.body);

      if (response.statusCode >= 400) {
        throw Exception(payload['message'] ?? 'Failed to start trip.');
      }

      _activeTrip = _asMap(payload['data']) ?? _asMap(payload);
      _resetGpsSmoothing();
      _trackingProfile = _GpsTrackingProfile.balanced;
      _status = payload['message'] as String? ?? 'Trip started successfully.';
      await _refreshDriverData(showLoader: false);
    });
  }

  Future<void> _sendLocation({bool silent = false, Position? forcedPosition}) async {
    if (_assignedBus == null || _activeTrip == null) return;
    if (_sendingGps) return;
    _sendingGps = true;

    try {
      final livePosition = forcedPosition ?? await _tryGetLivePosition();
      if (livePosition == null) {
        throw Exception('Unable to get live GPS location.');
      }
      _validateGpsPosition(livePosition);

      _usingLiveGps = true;
      final smoothed = _applyGpsSmoothing(livePosition);
      final nextLat = smoothed.latitude;
      final nextLng = smoothed.longitude;
      final heading = smoothed.heading;
      final speed = smoothed.speedKmh;

    final locationPayload = <String, dynamic>{
        'bus_id': _assignedBus!['id'],
        'trip_id': _activeTrip!['id'],
        'latitude': nextLat.toStringAsFixed(8),
        'longitude': nextLng.toStringAsFixed(8),
        'speed': speed,
        'heading': heading,
        'accuracy': 6,
      };

    Future<void> task() async {
      final response = await _authorizedPost('/bus-locations', locationPayload);

      final payload = _decode(response.body);

      if (response.statusCode >= 400) {
        throw Exception(payload['message'] ?? 'Failed to send location.');
      }

      _gpsSentCount += 1;
      _overspeeding = speed > _speedLimitKmh;
      if (_pendingGpsQueue.isNotEmpty) {
        await _flushPendingQueue();
      }
      _status = silent
          ? 'Auto GPS running (LIVE). Updates sent: $_gpsSentCount'
          : 'GPS update sent successfully (LIVE).';
      await _refreshDriverData(showLoader: false);
    }

      if (silent) {
        try {
          await task();
          if (mounted) setState(() {});
        } catch (error) {
          _queueGpsPayload(locationPayload);
          _stopAutoGps();
          if (mounted) {
            setState(() {
              _status =
                  '${error.toString().replaceFirst('Exception: ', '')} Saved for retry ($_queuedGpsCount queued).';
            });
          }
        }
      } else {
        await _runTask(task);
      }
    } finally {
      _sendingGps = false;
    }
  }

  void _toggleAutoGps() {
    if (_autoGpsEnabled) {
      _stopAutoGps();
      return;
    }

    if (_activeTrip == null) {
      setState(() {
        _status = 'Start a trip before enabling auto GPS.';
      });
      return;
    }

    _startAutoGps();
  }

  Future<void> _startAutoGps() async {
    _gpsTimer?.cancel();
    await _positionSubscription?.cancel();
    _positionSubscription = null;

    final livePosition = await _tryGetLivePosition();
    if (livePosition == null) {
      setState(() {
        _autoGpsEnabled = false;
        _status =
            'Live GPS is required for auto tracking. Enable location services and try again.';
      });
      return;
    }

    _usingLiveGps = true;
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: _streamLocationSettings(),
    ).listen(
      (position) async {
        await _sendLocation(silent: true, forcedPosition: position);
        _adjustTrackingProfileIfNeeded();
      },
      onError: (_) {
        _stopAutoGps();
        if (mounted) {
          setState(() {
            _status =
                'Auto GPS stopped due to a location stream error. Check location permissions.';
          });
        }
      },
    );

    setState(() {
      _autoGpsEnabled = true;
      _status =
          'Auto GPS enabled in ${_trackingProfile.nameLabel} mode (${_trackingProfile.intervalSeconds}s updates).';
    });
  }

  void _stopAutoGps() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _gpsTimer?.cancel();
    _gpsTimer = null;

    setState(() {
      _autoGpsEnabled = false;
      _status = 'Auto GPS stopped.';
    });
  }

  void _adjustTrackingProfileIfNeeded() {
    if (!_autoGpsEnabled || !_usingLiveGps) return;

    final speed = _smoothedSpeedKmh ?? 0;
    final nextProfile = speed >= 70
        ? _GpsTrackingProfile.highFrequency
        : speed <= 15
            ? _GpsTrackingProfile.eco
            : _GpsTrackingProfile.balanced;

    if (nextProfile == _trackingProfile) return;

    _trackingProfile = nextProfile;
    _restartAutoGpsStream();
  }

  Future<void> _restartAutoGpsStream() async {
    if (!_autoGpsEnabled) return;

    await _positionSubscription?.cancel();
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: _streamLocationSettings(),
    ).listen(
      (position) async {
        await _sendLocation(silent: true, forcedPosition: position);
        _adjustTrackingProfileIfNeeded();
      },
      onError: (_) {
        _stopAutoGps();
      },
    );

    if (mounted) {
      setState(() {
        _status =
            'Tracking profile switched to ${_trackingProfile.nameLabel} (${_trackingProfile.intervalSeconds}s).';
      });
    }
  }

  Future<void> _flushPendingQueue() async {
    final items = List<Map<String, dynamic>>.from(_pendingGpsQueue);
    for (final payload in items) {
      final response = await _authorizedPost('/bus-locations', payload);
      if (response.statusCode >= 400) {
        break;
      }
      _pendingGpsQueue.removeAt(0);
      _queuedGpsCount = _pendingGpsQueue.length;
    }
    await _saveQueuedGps();
  }

  Future<void> _flushPendingQueueIfReady() async {
    if (_pendingGpsQueue.isEmpty) return;
    if (_token.isEmpty) return;
    if (_assignedBus == null || _activeTrip == null) return;
    await _flushPendingQueue();
    if (mounted) {
      setState(() {
        _status = 'Queued GPS sync completed. Remaining: $_queuedGpsCount';
      });
    }
  }

  void _queueGpsPayload(Map<String, dynamic> payload) {
    _pendingGpsQueue.add(Map<String, dynamic>.from(payload));
    _queuedGpsCount = _pendingGpsQueue.length;
    _saveQueuedGps();
  }

  Future<void> _saveQueuedGps() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_pendingGpsQueue);
    await prefs.setString(_gpsQueueStorageKey, encoded);
  }

  Future<void> _loadQueuedGps() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = prefs.getString(_gpsQueueStorageKey);
    if (encoded == null || encoded.isEmpty) return;

    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return;
      _pendingGpsQueue
        ..clear()
        ..addAll(
          decoded
              .whereType<Map>()
              .map((item) => item.cast<String, dynamic>()),
        );
      _queuedGpsCount = _pendingGpsQueue.length;
      await _flushPendingQueueIfReady();
      if (mounted) {
        setState(() {
          _status = 'Recovered $_queuedGpsCount queued GPS updates from storage.';
        });
      }
    } catch (_) {
      // Ignore corrupted local queue payload and continue.
    }
  }

  Future<void> _openBatteryOptimizationSettings() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      setState(() {
        _status = 'Battery optimization settings shortcut is available on Android only.';
      });
      return;
    }

    try {
      const intent = AndroidIntent(
        action: 'android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS',
      );
      await intent.launch();
      setState(() {
        _status = 'Opened battery optimization settings. Whitelist this app for stable tracking.';
      });
    } catch (_) {
      setState(() {
        _status = 'Failed to open battery optimization settings.';
      });
    }
  }

  Future<void> _reportIncident() async {
    if (_activeTrip == null) return;

    final message = _incidentController.text.trim();

    if (message.isEmpty) {
      setState(() {
        _status = 'Write an incident message first.';
      });
      return;
    }

    await _runTask(() async {
      final response = await _authorizedPost('/trips/${_activeTrip!['id']}/incident', {
        'message': message,
      });

      final payload = _decode(response.body);

      if (response.statusCode >= 400) {
        throw Exception(payload['message'] ?? 'Failed to report incident.');
      }

      _incidentController.clear();
      _status = payload['message'] as String? ?? 'Incident reported successfully.';
      await _refreshDriverData(showLoader: false);
    });
  }

  Future<void> _endTrip() async {
    if (_activeTrip == null) return;

    await _runTask(() async {
      final response = await _authorizedPost('/trips/${_activeTrip!['id']}/end', {
        'status': 'completed',
      });

      final payload = _decode(response.body);

      if (response.statusCode >= 400) {
        throw Exception(payload['message'] ?? 'Failed to end trip.');
      }

      _stopAutoGps();
      _activeTrip = null;
      _resetGpsSmoothing();
      _trackingProfile = _GpsTrackingProfile.balanced;
      _status = 'Trip ended successfully.';
      await _refreshDriverData(showLoader: false);
    });
  }

  Future<http.Response> _authorizedGet(String path) {
    return http.get(Uri.parse('$_baseUrl$path'), headers: _headers());
  }

  Future<http.Response> _authorizedPost(String path, Map<String, dynamic> body) {
    return http.post(
      Uri.parse('$_baseUrl$path'),
      headers: _headers(),
      body: jsonEncode(body),
    );
  }

  Map<String, String> _headers({bool withAuth = true}) {
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (withAuth && _token.isNotEmpty) 'Authorization': 'Bearer $_token',
    };
  }

  Map<String, dynamic> _decode(String body) {
    if (body.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{'data': decoded};
  }

  Future<void> _runTask(Future<void> Function() task) async {
    setState(() {
      _loading = true;
    });

    try {
      await task();
    } catch (error) {
      setState(() {
        _status = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }


  Future<Position?> _tryGetLivePosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      return Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  LocationSettings _streamLocationSettings() {
    final distanceFilter = _trackingProfile.distanceFilterMeters;
    final intervalSeconds = _trackingProfile.intervalSeconds;

    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: distanceFilter,
        intervalDuration: Duration(seconds: intervalSeconds),
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: 'Driver tracking active',
          notificationText: 'Location updates are running in background.',
          enableWakeLock: true,
        ),
      );
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: distanceFilter,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    }

    return LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: distanceFilter,
    );
  }

  double _normalizeHeading(double liveHeading) {
    if (liveHeading.isNaN || liveHeading < 0) return 0;
    return liveHeading % 360;
  }

  double _normalizeSpeed(double liveSpeedMs) {
    if (liveSpeedMs.isNaN || liveSpeedMs <= 0) return 0;
    final speedKmh = liveSpeedMs * 3.6;
    return speedKmh.clamp(0, 120).toDouble();
  }

  void _resetGpsSmoothing() {
    _smoothedLatitude = null;
    _smoothedLongitude = null;
    _smoothedSpeedKmh = null;
    _smoothedHeading = null;
    _lastAcceptedGpsAt = null;
    _lastAcceptedLatitude = null;
    _lastAcceptedLongitude = null;
  }

  ({double latitude, double longitude, double speedKmh, double heading}) _applyGpsSmoothing(
    Position position,
  ) {
    final rawLatitude = position.latitude;
    final rawLongitude = position.longitude;
    final rawSpeedKmh = _normalizeSpeed(position.speed);
    final rawHeading = _normalizeHeading(position.heading);

    _smoothedLatitude = _smoothLinear(_smoothedLatitude, rawLatitude);
    _smoothedLongitude = _smoothLinear(_smoothedLongitude, rawLongitude);
    _smoothedSpeedKmh = _smoothLinear(_smoothedSpeedKmh, rawSpeedKmh);
    _smoothedHeading = _smoothHeading(_smoothedHeading, rawHeading);

    return (
      latitude: _smoothedLatitude!,
      longitude: _smoothedLongitude!,
      speedKmh: _smoothedSpeedKmh!,
      heading: _smoothedHeading!,
    );
  }

  double _smoothLinear(double? previous, double next) {
    if (previous == null) return next;
    return previous + ((next - previous) * _gpsSmoothingAlpha);
  }

  double _smoothHeading(double? previous, double next) {
    if (previous == null) return next;
    final delta = (((next - previous) + 540) % 360) - 180;
    final smoothed = previous + (delta * _gpsSmoothingAlpha);
    return (smoothed % 360 + 360) % 360;
  }

  void _validateGpsPosition(Position position) {
    final accuracy = position.accuracy;
    if (accuracy.isFinite && accuracy > _maxGpsAccuracyMeters) {
      throw Exception(
        'GPS accuracy is too low (${accuracy.toStringAsFixed(0)}m). Move to open sky and try again.',
      );
    }

    final now = DateTime.now();
    final staleSeconds = now.difference(position.timestamp).inSeconds;
    if (staleSeconds > _maxGpsStaleSeconds) {
      throw Exception('GPS reading is stale (${staleSeconds}s old). Waiting for fresh location.');
    }

    if (_lastAcceptedLatitude != null &&
        _lastAcceptedLongitude != null &&
        _lastAcceptedGpsAt != null) {
      final elapsedSeconds = now.difference(_lastAcceptedGpsAt!).inSeconds;
      if (elapsedSeconds > 0) {
        final distanceKm = _haversineDistanceKm(
          _lastAcceptedLatitude!,
          _lastAcceptedLongitude!,
          position.latitude,
          position.longitude,
        );
        final impliedSpeedKmh = (distanceKm / elapsedSeconds) * 3600;
        if (impliedSpeedKmh > _maxGpsSpikeKmh) {
          throw Exception(
            'GPS spike detected (${impliedSpeedKmh.toStringAsFixed(0)} km/h). Waiting for stable signal.',
          );
        }
      }
    }

    _lastAcceptedGpsAt = now;
    _lastAcceptedLatitude = position.latitude;
    _lastAcceptedLongitude = position.longitude;
  }

  double _haversineDistanceKm(
    double latitudeFrom,
    double longitudeFrom,
    double latitudeTo,
    double longitudeTo,
  ) {
    const earthRadiusKm = 6371.0;
    final latitudeDelta = (latitudeTo - latitudeFrom) * 0.017453292519943295;
    final longitudeDelta = (longitudeTo - longitudeFrom) * 0.017453292519943295;

    final a = (math.sin(latitudeDelta / 2) * math.sin(latitudeDelta / 2)) +
        math.cos(latitudeFrom * 0.017453292519943295) *
            math.cos(latitudeTo * 0.017453292519943295) *
            (math.sin(longitudeDelta / 2) * math.sin(longitudeDelta / 2));
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusKm * c;
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.cast<String, dynamic>();
    return null;
  }

  List<dynamic>? _asList(dynamic value) {
    if (value is List) return value;
    return null;
  }

  Color _statusColor(String? status) {
    switch (status) {
      case 'in_service':
        return const Color(0xFF0F766E);
      case 'idle':
        return const Color(0xFF163B57);
      case 'maintenance':
        return const Color(0xFFB45309);
      default:
        return const Color(0xFF64748B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = _asMap(_assignedBus?['route']);
    final activeTripBus = _asMap(_activeTrip?['bus']);
    final activeTripRoute = _asMap(activeTripBus?['route']);
    final latestLocationList = _asList(_activeTrip?['locations']);
    final latestLocation = latestLocationList != null && latestLocationList.isNotEmpty
        ? _asMap(latestLocationList.first)
        : null;
    final busStatus = _assignedBus?['status']?.toString();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Driver Control'),
        actions: [
          IconButton(
            onPressed: _loading ? null : () => widget.onToggleTheme(),
            tooltip: widget.isDarkMode ? 'Switch to light mode' : 'Switch to dark mode',
            icon: Icon(widget.isDarkMode ? Icons.light_mode : Icons.dark_mode),
          ),
          IconButton(
            onPressed: _token.isEmpty || _loading ? null : () => _refreshDriverData(),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            onPressed: _token.isEmpty || _loading ? null : _logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _sectionCard(
            title: 'Connection',
            subtitle: 'Badili base URL ukitumia emulator au kifaa halisi.',
            child: Column(
              children: [
                TextField(
                  controller: _baseUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Backend API URL',
                    hintText: 'http://127.0.0.1:8000/api',
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Kwa Android emulator tumia mara nyingi `http://10.0.2.2:8000/api`.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Driver Login',
            subtitle: 'Tumia account ya dereva aliyepo kwenye backend yako.',
            child: Column(
              children: [
                TextField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _loading ? null : _login,
                    child: Text(_token.isEmpty ? 'Login as Driver' : 'Refresh Session'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Status',
            subtitle: 'Current app state and backend feedback.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_status, style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _pill(_user == null ? 'Not logged in' : 'Logged in'),
                    _pill(_autoGpsEnabled ? 'Auto GPS On' : 'Auto GPS Off'),
                    _pill(_usingLiveGps ? 'GPS Source: Live' : 'GPS Source: Waiting'),
                    _pill('GPS sent: $_gpsSentCount'),
                    _pill('Queued: $_queuedGpsCount'),
                    _pill(_overspeeding ? 'Overspeed: Yes' : 'Overspeed: No'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Assigned Bus',
            subtitle: 'Basi ambalo dereva amepewa.',
            child: _assignedBus == null
                ? const Text('No assigned bus loaded yet.')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _assignedBus!['bus_number']?.toString() ??
                                  _assignedBus!['plate_number']?.toString() ??
                                  'Unknown Bus',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: _statusColor(busStatus).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              child: Text(
                                busStatus ?? 'unknown',
                                style: TextStyle(
                                  color: _statusColor(busStatus),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('Plate: ${_assignedBus!['plate_number']}'),
                      Text('Route: ${route?['name'] ?? 'No route assigned'}'),
                      Text('Driver: ${_user?['name'] ?? 'N/A'}'),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Trip Controls',
            subtitle: 'Anza safari, tuma GPS, au maliza trip.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_activeTrip != null) ...[
                  Text(
                    'Active trip #${_activeTrip!['id']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text('Route: ${activeTripRoute?['name'] ?? route?['name'] ?? 'Unknown'}'),
                  Text('Started: ${_activeTrip!['started_at'] ?? 'N/A'}'),
                  Text(
                    latestLocation == null
                        ? 'Latest GPS: not sent yet'
                        : 'Latest GPS: ${latestLocation['latitude']}, ${latestLocation['longitude']}',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _overspeeding
                        ? 'Warning: speed is above ${_speedLimitKmh.toStringAsFixed(0)} km/h'
                        : 'Speed is within limit (${_speedLimitKmh.toStringAsFixed(0)} km/h)',
                    style: TextStyle(
                      color: _overspeeding ? const Color(0xFFB91C1C) : const Color(0xFF0F766E),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ] else
                  const Text('No active trip yet.'),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton(
                      onPressed: _loading || _token.isEmpty || _assignedBus == null || _activeTrip != null
                          ? null
                          : _startTrip,
                      child: const Text('Start Trip'),
                    ),
                    OutlinedButton(
                      onPressed: _loading || _token.isEmpty || _activeTrip == null ? null : _sendLocation,
                      child: const Text('Send GPS'),
                    ),
                    OutlinedButton(
                      onPressed: _loading || _token.isEmpty || _activeTrip == null ? null : _toggleAutoGps,
                      child: Text(_autoGpsEnabled ? 'Stop Auto GPS' : 'Auto GPS'),
                    ),
                    OutlinedButton(
                      onPressed: _loading || _token.isEmpty || _activeTrip == null ? null : _endTrip,
                      child: const Text('End Trip'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Battery Optimization',
            subtitle: 'Saidia app kuendelea kutuma GPS hata ikiwa background.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '1. Fungua setting kwa button hapa chini.\n'
                  '2. Tafuta driver_app kwenye list.\n'
                  '3. Chagua "Don\'t optimize" au "Unrestricted".',
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _openBatteryOptimizationSettings,
                    icon: const Icon(Icons.battery_saver),
                    label: const Text('Open Battery Optimization Settings'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Incident Report',
            subtitle: 'Tuma taarifa ya tatizo kama ajali, breakdown, au traffic issue.',
            child: Column(
              children: [
                TextField(
                  controller: _incidentController,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Incident message',
                    hintText: 'Mfano: Kuna foleni kubwa au gari limepata hitilafu.',
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonal(
                    onPressed: _loading || _token.isEmpty || _activeTrip == null ? null : _reportIncident,
                    child: const Text('Send Incident Report'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF132333), Color(0xFF0F1E2D)]
                : const [Color(0xFFFFFFFF), Color(0xFFF8FBFF)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 18),
              child,
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(String label) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF7BA8D1).withValues(alpha: 0.18)
            : const Color(0xFF163B57).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(label),
      ),
    );
  }
}
