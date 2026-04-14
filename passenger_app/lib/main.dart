import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

void main() {
  runApp(const PassengerApp());
}

class PassengerApp extends StatelessWidget {
  const PassengerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Passenger App',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF163B57),
          primary: const Color(0xFF163B57),
          secondary: const Color(0xFFCA7C19),
          surface: const Color(0xFFF8F4EC),
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F7FA),
        useMaterial3: true,
      ),
      home: const PassengerHomePage(),
    );
  }
}

class PassengerHomePage extends StatefulWidget {
  const PassengerHomePage({super.key});

  @override
  State<PassengerHomePage> createState() => _PassengerHomePageState();
}

class _PassengerHomePageState extends State<PassengerHomePage> {
  final TextEditingController _baseUrlController =
      TextEditingController(text: 'http://127.0.0.1:8000/api');
  final TextEditingController _searchController = TextEditingController();
  Timer? _liveTimer;

  bool _loading = false;
  bool _liveMode = false;
  String _status = 'Loading passenger data...';

  List<Map<String, dynamic>> _routes = [];
  List<Map<String, dynamic>> _buses = [];
  Map<String, dynamic>? _selectedRoute;
  Map<String, dynamic>? _selectedBus;
  Map<String, dynamic>? _eta;
  Map<String, dynamic>? _alertStop;
  bool _alertTriggered = false;

  @override
  void initState() {
    super.initState();
    _loadTransportData();
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _baseUrlController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String get _baseUrl => _baseUrlController.text.trim();

  Future<void> _loadTransportData() async {
    await _runTask(() async {
      final responses = await Future.wait([
        http.get(Uri.parse('$_baseUrl/routes'), headers: _headers()),
        http.get(Uri.parse('$_baseUrl/buses'), headers: _headers()),
      ]);

      final routesPayload = _decode(responses[0].body);
      final busesPayload = _decode(responses[1].body);

      _routes = _asList(routesPayload['data'] ?? routesPayload)
              ?.map(_asMap)
              .whereType<Map<String, dynamic>>()
              .toList() ??
          [];

      _buses = _asList(busesPayload['data'])
              ?.map(_asMap)
              .whereType<Map<String, dynamic>>()
              .toList() ??
          [];

      if (_selectedRoute == null && _routes.isNotEmpty) {
        _selectedRoute = _routes.first;
      }

      _status = _routes.isEmpty
          ? 'No transport data found yet.'
          : 'Passenger dashboard updated.';
    });
  }

  Future<void> _selectRoute(Map<String, dynamic> route) async {
    setState(() {
      _selectedRoute = route;
      _selectedBus = null;
      _eta = null;
      _alertStop = null;
      _alertTriggered = false;
      _status = 'Route selected: ${route['name']}';
    });
  }

  Future<void> _selectBus(Map<String, dynamic> bus) async {
    await _runTask(() async {
      _selectedBus = bus;
      _alertTriggered = false;

      final response = await http.get(
        Uri.parse('$_baseUrl/buses/${bus['id']}/eta'),
        headers: _headers(),
      );

      final payload = _decode(response.body);

      if (response.statusCode >= 400) {
        throw Exception(payload['message'] ?? 'ETA is not available for this bus yet.');
      }

      _eta = _asMap(payload['data']);
      _status = payload['message'] as String? ?? 'ETA loaded successfully.';
      _evaluateStopAlert();
    });
  }

  Future<void> _refreshLiveSnapshot() async {
    if (_selectedBus == null) return;

    try {
      final busesResponse = await http.get(
        Uri.parse('$_baseUrl/buses'),
        headers: _headers(),
      );

      final busesPayload = _decode(busesResponse.body);
      final refreshedBuses = _asList(busesPayload['data'])
              ?.map(_asMap)
              .whereType<Map<String, dynamic>>()
              .toList() ??
          [];

      final matchingBus = _findBusById(refreshedBuses, _selectedBus!['id']);
      if (matchingBus != null) {
        _buses = refreshedBuses;
        _selectedBus = matchingBus;
      }

      final etaResponse = await http.get(
        Uri.parse('$_baseUrl/buses/${_selectedBus!['id']}/eta'),
        headers: _headers(),
      );

      final etaPayload = _decode(etaResponse.body);

      if (etaResponse.statusCode < 400) {
        setState(() {
          _eta = _asMap(etaPayload['data']);
          _status = 'Live mode active. Passenger view refreshed.';
        });
        _evaluateStopAlert();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _status = 'Live refresh failed. Check backend connection.';
        });
      }
    }
  }

  void _toggleLiveMode() {
    if (_liveMode) {
      _liveTimer?.cancel();
      _liveTimer = null;
      setState(() {
        _liveMode = false;
        _status = 'Live mode paused.';
      });
      return;
    }

    _liveTimer?.cancel();
    _liveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _refreshLiveSnapshot();
    });

    setState(() {
      _liveMode = true;
      _status = 'Live mode enabled. Passenger app will refresh every 5 seconds.';
    });
  }

  void _selectAlertStop(Map<String, dynamic> stop) {
    setState(() {
      _alertStop = stop;
      _alertTriggered = false;
      _status = 'Alert set for ${stop['name']}.';
    });
  }

  void _evaluateStopAlert() {
    if (!mounted || _alertStop == null || _alertTriggered) return;

    final nextStop = _asMap(_eta?['next_stop']);
    if (nextStop == null) return;

    final sameStop = nextStop['id'] == _alertStop!['id'];
    if (!sameStop) return;

    final etaMinutes = _toDouble(_eta?['eta_minutes']);
    if (etaMinutes == null || etaMinutes > 10) return;

    _alertTriggered = true;
    _status = 'Alert: your selected stop is approaching.';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Basi linakaribia ${_alertStop!['name']}. ETA ni ${_formatEta(_eta?['eta_minutes'])}.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Map<String, String> _headers() {
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
  }

  Map<String, dynamic> _decode(String body) {
    if (body.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{'data': decoded};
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

  String _formatEta(dynamic value) {
    if (value == null) return 'N/A';

    final minutes = value is num ? value.toDouble() : double.tryParse(value.toString());
    if (minutes == null) return 'N/A';
    if (minutes < 1) return 'Less than 1 min';
    if (minutes < 60) return '${minutes.round()} min';

    final hours = minutes ~/ 60;
    final remainder = (minutes % 60).round();
    return '${hours}h ${remainder}m';
  }

  double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  List<Map<String, dynamic>> get _filteredRoutes {
    final query = _searchController.text.trim().toLowerCase();

    if (query.isEmpty) return _routes;

    return _routes.where((route) {
      return [
        route['name'],
        route['origin'],
        route['destination'],
        route['code'],
      ].any((value) => value?.toString().toLowerCase().contains(query) ?? false);
    }).toList();
  }

  List<Map<String, dynamic>> get _routeBuses {
    final routeId = _selectedRoute?['id'];
    if (routeId == null) return [];

    return _buses.where((bus) {
      return bus['route_id'] == routeId || _asMap(bus['route'])?['id'] == routeId;
    }).toList();
  }

  int get _selectedRouteStopCount {
    return _asList(_selectedRoute?['stops'])?.length ?? 0;
  }

  int get _activeRouteBusCount {
    return _routeBuses.where((bus) {
      final status = bus['status']?.toString().toLowerCase();
      return status == 'in_service' || status == 'active';
    }).length;
  }

  List<Map<String, dynamic>> get _remainingStops {
    final stops = _asList(_selectedRoute?['stops'])
            ?.map(_asMap)
            .whereType<Map<String, dynamic>>()
            .toList() ??
        [];
    final nextStopSequence = (_asMap(_eta?['next_stop'])?['sequence'] as num?)?.toInt();

    if (nextStopSequence == null) return stops;

    return stops.where((stop) {
      final sequence = (stop['sequence'] as num?)?.toInt() ?? 0;
      return sequence >= nextStopSequence;
    }).toList();
  }

  Map<String, dynamic>? _findBusById(List<Map<String, dynamic>> buses, dynamic id) {
    for (final bus in buses) {
      if (bus['id'] == id) return bus;
    }

    return null;
  }

  List<LatLng> get _routePoints {
    final stops = _asList(_selectedRoute?['stops'])
            ?.map(_asMap)
            .whereType<Map<String, dynamic>>()
            .toList() ??
        [];

    return stops
        .map((stop) {
          final latitude = _toDouble(stop['latitude']);
          final longitude = _toDouble(stop['longitude']);
          if (latitude == null || longitude == null) return null;
          return LatLng(latitude, longitude);
        })
        .whereType<LatLng>()
        .toList();
  }

  LatLng get _mapCenter {
    final currentLocation = _asMap(_eta?['current_location']);
    final currentLatitude = _toDouble(currentLocation?['latitude']);
    final currentLongitude = _toDouble(currentLocation?['longitude']);

    if (currentLatitude != null && currentLongitude != null) {
      return LatLng(currentLatitude, currentLongitude);
    }

    if (_routePoints.isNotEmpty) {
      return _routePoints.first;
    }

    return const LatLng(-3.386925, 36.682995);
  }

  @override
  Widget build(BuildContext context) {
    final nextStop = _asMap(_eta?['next_stop']);
    final currentLocation = _asMap(_eta?['current_location']);
    final currentBusPoint = _toDouble(currentLocation?['latitude']) != null &&
            _toDouble(currentLocation?['longitude']) != null
        ? LatLng(
            _toDouble(currentLocation?['latitude'])!,
            _toDouble(currentLocation?['longitude'])!,
          )
        : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Passenger Mobile'),
        actions: [
          IconButton(
            onPressed: _selectedBus == null ? null : _toggleLiveMode,
            icon: Icon(_liveMode ? Icons.pause_circle : Icons.play_circle),
          ),
          IconButton(
            onPressed: _loading ? null : _loadTransportData,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _sectionCard(
            title: 'Passenger Overview',
            subtitle: 'Fuatilia route, basi, na ETA bila kuhitaji account.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _metricTile('Routes', '${_routes.length}'),
                    _metricTile('Buses', '${_buses.length}'),
                    _metricTile('Selected Stops', '$_selectedRouteStopCount'),
                    _metricTile('Active', '$_activeRouteBusCount'),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  _selectedRoute == null
                      ? 'Chagua route ili uone mabasi, vituo, na ETA ya safari.'
                      : 'Route uliyochagua sasa ni ${_selectedRoute!['name']}. Chagua basi ili uone movement live na remaining stops.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Connection',
            subtitle: 'Badili base URL kama unatumia emulator au device.',
            child: Column(
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _pill(_liveMode ? 'Live Mode On' : 'Live Mode Off'),
                    _pill(_selectedBus == null ? 'No bus selected' : 'Bus selected'),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _baseUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Backend API URL',
                    hintText: 'http://127.0.0.1:8000/api',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonal(
                    onPressed: _loading ? null : _loadTransportData,
                    child: const Text('Reload Passenger Data'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Search Routes',
            subtitle: 'Tafuta njia kama Arusha - Namanga.',
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Search route',
                    hintText: 'route, origin, destination, code',
                  ),
                ),
                const SizedBox(height: 16),
                if (_filteredRoutes.isEmpty)
                  const Text('No routes found.')
                else
                  ..._filteredRoutes.map((route) {
                    final isSelected = _selectedRoute?['id'] == route['id'];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(
                            color: isSelected
                                ? const Color(0xFF163B57)
                                : const Color(0xFFE0E7EF),
                          ),
                        ),
                        tileColor: Colors.white,
                        title: Text(route['name']?.toString() ?? 'Unnamed Route'),
                        subtitle: Text(
                          '${route['origin'] ?? 'Unknown'} to ${route['destination'] ?? 'Unknown'}',
                        ),
                        trailing: Text(route['code']?.toString() ?? ''),
                        onTap: () => _selectRoute(route),
                      ),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Selected Route',
            subtitle: _selectedRoute == null
                ? 'Hakuna route iliyochaguliwa bado.'
                : 'Muhtasari wa route uliyoichagua sasa.',
            child: _selectedRoute == null
                ? const Text('Select a route to see route details.')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _selectedRoute!['name']?.toString() ?? 'Route',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _pill('Code: ${_selectedRoute!['code'] ?? 'N/A'}'),
                          _pill('Origin: ${_selectedRoute!['origin'] ?? 'Unknown'}'),
                          _pill('Destination: ${_selectedRoute!['destination'] ?? 'Unknown'}'),
                          _pill('Stops: $_selectedRouteStopCount'),
                          _pill('Duration: ${_selectedRoute!['estimated_duration_minutes'] ?? 'N/A'} min'),
                          _pill('Distance: ${_selectedRoute!['distance_km'] ?? 'N/A'} km'),
                        ],
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Buses on Selected Route',
            subtitle: _selectedRoute == null
                ? 'Choose a route first.'
                : 'Mabasi yanayofanya kazi kwenye ${_selectedRoute!['name']}.',
            child: _routeBuses.isEmpty
                ? Text(
                    _selectedRoute == null
                        ? 'Choose a route first to load buses.'
                        : 'No buses available for this route yet.',
                  )
                : Column(
                    children: _routeBuses.map((bus) {
                      final isSelected = _selectedBus?['id'] == bus['id'];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFF0F766E)
                                  : const Color(0xFFE0E7EF),
                            ),
                          ),
                          tileColor: Colors.white,
                          title: Text(bus['bus_number']?.toString() ?? bus['plate_number']?.toString() ?? 'Bus'),
                          subtitle: Text('Plate: ${bus['plate_number']}'),
                          trailing: _statusBadge(bus['status']?.toString() ?? 'unknown'),
                          onTap: () => _selectBus(bus),
                        ),
                      );
                    }).toList(),
                  ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Live Route Map',
            subtitle: _selectedRoute == null
                ? 'Choose a route to view stops on the map.'
                : 'Map ya route, vituo, na bus location ya sasa.',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 280,
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: _mapCenter,
                    initialZoom: _selectedRoute == null ? 10 : 11.5,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                    ),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.transport.passenger_app',
                    ),
                    if (_routePoints.length > 1)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _routePoints,
                            strokeWidth: 5,
                            color: const Color(0xFF163B57),
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        ..._remainingStops.map((stop) {
                          final latitude = _toDouble(stop['latitude']);
                          final longitude = _toDouble(stop['longitude']);
                          if (latitude == null || longitude == null) {
                            return null;
                          }

                          final isNext = nextStop?['id'] == stop['id'];

                          return Marker(
                            point: LatLng(latitude, longitude),
                            width: 34,
                            height: 34,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: isNext
                                    ? const Color(0xFF0F766E)
                                    : const Color(0xFFCA7C19),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                              child: Center(
                                child: Text(
                                  '${stop['sequence'] ?? ''}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).whereType<Marker>(),
                        if (currentBusPoint != null)
                          Marker(
                            point: currentBusPoint,
                            width: 42,
                            height: 42,
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F766E),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: Colors.white, width: 3),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x330F766E),
                                    blurRadius: 12,
                                    spreadRadius: 4,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.directions_bus_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                      ],
                    ),
                    RichAttributionWidget(
                      attributions: [
                        TextSourceAttribution(
                          'OpenStreetMap contributors',
                          onTap: () {},
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'ETA & Live Summary',
            subtitle: _selectedBus == null
                ? 'Choose a bus to view ETA.'
                : 'Live passenger summary for the selected bus.',
            child: _selectedBus == null
                ? const Text('No bus selected yet.')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _selectedBus!['bus_number']?.toString() ??
                            _selectedBus!['plate_number']?.toString() ??
                            'Bus',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text('ETA: ${_formatEta(_eta?['eta_minutes'])}'),
                      Text('Next stop: ${nextStop?['name'] ?? 'N/A'}'),
                      Text('Distance: ${_eta?['distance_km'] ?? 'N/A'} km'),
                      Text('Speed: ${currentLocation?['speed_kmh'] ?? 'N/A'} km/h'),
                      Text(
                        'Coordinates: ${currentLocation?['latitude'] ?? 'N/A'}, ${currentLocation?['longitude'] ?? 'N/A'}',
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _pill(
                            _alertStop == null
                                ? 'No stop alert set'
                                : 'Alert stop: ${_alertStop!['name']}',
                          ),
                          _pill(_alertTriggered ? 'Alert triggered' : 'Alert waiting'),
                        ],
                      ),
                      if (kIsWeb) ...[
                        const SizedBox(height: 8),
                        Text(
                          _liveMode
                              ? 'Live mode is polling fresh bus data every 5 seconds.'
                              : 'Enable live mode or use refresh after driver GPS updates.',
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Remaining Stops',
            subtitle: 'Stops zilizobaki mbele ya basi. Tap kuweka alert ya stop.',
            child: _remainingStops.isEmpty
                ? const Text('No stops available.')
                : Column(
                    children: _remainingStops.map((stop) {
                      final isNext = nextStop?['id'] == stop['id'];
                      final isAlertStop = _alertStop?['id'] == stop['id'];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => _selectAlertStop(stop),
                        leading: CircleAvatar(
                          backgroundColor: isNext
                              ? const Color(0xFF0F766E)
                              : const Color(0xFF163B57),
                          child: Text(
                            '${stop['sequence'] ?? '-'}',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        title: Text(stop['name']?.toString() ?? 'Stop'),
                        subtitle: Text(
                          isNext
                              ? 'Next arrival in ${_formatEta(_eta?['eta_minutes'])}'
                              : '${stop['estimated_offset_minutes'] ?? 'N/A'} min from start',
                        ),
                        trailing: isAlertStop
                            ? const Icon(Icons.notifications_active_rounded, color: Color(0xFFCA7C19))
                            : const Icon(Icons.notifications_none_rounded),
                      );
                    }).toList(),
                  ),
          ),
          const SizedBox(height: 12),
          Text(
            _status,
            style: Theme.of(context).textTheme.bodyMedium,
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
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: Color(0xFFE0E7EF)),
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
    );
  }

  Widget _pill(String label) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF163B57).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(label),
      ),
    );
  }

  Widget _metricTile(String label, String value) {
    return Container(
      width: 140,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE0E7EF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF5A6B7B),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: Color(0xFF163B57),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusBadge(String label) {
    final normalized = label.toLowerCase();
    final bool isActive = normalized == 'in_service' || normalized == 'active';
    final Color background = isActive
        ? const Color(0x1A0F766E)
        : const Color(0x1ACA7C19);
    final Color foreground = isActive
        ? const Color(0xFF0F766E)
        : const Color(0xFF9A5B0E);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}
