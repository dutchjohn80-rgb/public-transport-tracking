import { useEffect, useMemo, useRef, useState } from 'react';
import { Circle, MapContainer, Marker, Polyline, Popup, TileLayer, useMap } from 'react-leaflet';
import L from 'leaflet';
import { ApiClient } from './api';
import { exportCsv, exportPdf, exportXlsx } from './export';

const DEFAULT_API = 'http://127.0.0.1:8000/api';
const SIDEBAR_ITEMS = ['Dashboard', 'Buses', 'Drivers', 'Routes', 'Reports', 'Settings'];

const markerIcon = new L.Icon({
  iconUrl: 'https://unpkg.com/leaflet@1.9.4/dist/images/marker-icon.png',
  shadowUrl: 'https://unpkg.com/leaflet@1.9.4/dist/images/marker-shadow.png',
  iconSize: [25, 41],
  iconAnchor: [12, 41],
});

function MapFocus({ point }) {
  const map = useMap();

  useEffect(() => {
    if (!point) return;
    map.setView([Number(point.lat), Number(point.lng)], 14, { animate: true });
  }, [point, map]);

  return null;
}

const kmDistance = (lat1, lon1, lat2, lon2) => {
  const r = 6371;
  const dLat = ((lat2 - lat1) * Math.PI) / 180;
  const dLon = ((lon2 - lon1) * Math.PI) / 180;
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos((lat1 * Math.PI) / 180) * Math.cos((lat2 * Math.PI) / 180) * Math.sin(dLon / 2) ** 2;
  return 2 * r * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
};

function App() {
  const [activeMenu, setActiveMenu] = useState('Dashboard');
  const [sidebarOpen, setSidebarOpen] = useState(false);
  const [baseUrl, setBaseUrl] = useState(localStorage.getItem('admin_web_base_url') || DEFAULT_API);
  const [credentials, setCredentials] = useState({ email: 'admin@tracker.test', password: 'password' });
  const [token, setToken] = useState(localStorage.getItem('admin_web_token') || '');
  const [status, setStatus] = useState('Login as admin to start monitoring.');
  const [search, setSearch] = useState('');
  const [mapFocusPoint, setMapFocusPoint] = useState(null);
  const [autoFocusCritical, setAutoFocusCritical] = useState(true);
  const [soundAlertEnabled, setSoundAlertEnabled] = useState(false);
  const lastCriticalAlertRef = useRef({ busId: null, atMs: 0 });
  const [speedLimit, setSpeedLimit] = useState(80);
  const [geofenceRadiusKm, setGeofenceRadiusKm] = useState(2);
  const [reverb, setReverb] = useState({
    enabled: true,
    host: localStorage.getItem('admin_web_reverb_host') || '127.0.0.1',
    port: Number(localStorage.getItem('admin_web_reverb_port') || 8080),
    scheme: localStorage.getItem('admin_web_reverb_scheme') || 'http',
    key: localStorage.getItem('admin_web_reverb_key') || 'app-key',
  });
  const [data, setData] = useState({ overview: null, buses: [], drivers: [], routes: [], trips: [], locations: [] });
  const [forms, setForms] = useState({
    bus: { plate_number: '', bus_number: '', capacity: 45, route_id: '', status: 'idle' },
    driver: { name: '', email: '', phone: '', password: '' },
    route: {
      name: '',
      code: '',
      origin: '',
      destination: '',
      distance_km: '',
      estimated_duration_minutes: '',
      stops: [
        { name: 'Start Point', latitude: '', longitude: '', estimated_offset_minutes: 0, is_major_stop: true },
        { name: 'End Point', latitude: '', longitude: '', estimated_offset_minutes: 0, is_major_stop: true },
      ],
    },
    assign: { bus_id: '', driver_id: '' },
  });

  const api = useMemo(() => new ApiClient(baseUrl.trim(), token), [baseUrl, token]);

  const latestByBus = useMemo(() => {
    const map = new Map();
    data.locations.forEach((item) => {
      if (!map.has(item.bus_id)) map.set(item.bus_id, item);
    });
    return map;
  }, [data.locations]);

  const dashboardRows = useMemo(() => {
    return data.buses
      .map((bus) => {
        const loc = latestByBus.get(bus.id);
        const routeStops = bus.route?.stops ?? data.routes.find((r) => r.id === bus.route_id)?.stops ?? [];
        const nearest = routeStops.reduce(
          (min, stop) => {
            if (!loc) return min;
            const d = kmDistance(Number(loc.latitude), Number(loc.longitude), Number(stop.latitude), Number(stop.longitude));
            return d < min ? d : min;
          },
          Number.POSITIVE_INFINITY
        );
        const geofenceViolation = Number.isFinite(nearest) && nearest > geofenceRadiusKm;
        const speed = Number(loc?.speed ?? 0);
        return {
          id: bus.id,
          bus: bus.bus_number || bus.plate_number,
          status: bus.status,
          driver: bus.driver?.name || 'Unassigned',
          speed,
          overspeed: speed > speedLimit,
          geofenceViolation,
          lat: loc?.latitude ?? '-',
          lng: loc?.longitude ?? '-',
        };
      })
      .filter((row) => `${row.bus} ${row.driver}`.toLowerCase().includes(search.toLowerCase()));
  }, [data.buses, data.routes, geofenceRadiusKm, latestByBus, search, speedLimit]);

  const emergencyAlerts = useMemo(() => {
    return data.trips
      .filter((trip) => (trip.notes || '').includes('INCIDENT'))
      .slice(0, 10)
      .map((trip) => ({
        trip: trip.id,
        bus: trip.bus?.bus_number || trip.bus?.plate_number || trip.bus_id,
        driver: trip.driver?.name || 'Unknown',
        notes: trip.notes,
      }));
  }, [data.trips]);

  const performanceRows = useMemo(() => {
    const completed = data.trips.filter((trip) => trip.status === 'completed' && trip.started_at && trip.ended_at);
    const grouped = new Map();

    completed.forEach((trip) => {
      const driverName = trip.driver?.name || `Driver ${trip.driver_id}`;
      const started = new Date(trip.started_at).getTime();
      const ended = new Date(trip.ended_at).getTime();
      if (Number.isNaN(started) || Number.isNaN(ended) || ended <= started) return;

      const actualMinutes = Math.round((ended - started) / 60000);
      const planned = Number(trip.route?.estimated_duration_minutes || 0);
      const onTime = planned > 0 ? actualMinutes <= planned : false;

      const row = grouped.get(driverName) || { driver: driverName, trips: 0, onTime: 0, delayed: 0, avgDuration: 0, totalDuration: 0 };
      row.trips += 1;
      row.totalDuration += actualMinutes;
      if (onTime) row.onTime += 1;
      else row.delayed += 1;
      grouped.set(driverName, row);
    });

    return [...grouped.values()]
      .map((row) => ({
        ...row,
        avgDuration: row.trips ? Math.round(row.totalDuration / row.trips) : 0,
        punctuality: row.trips ? Math.round((row.onTime / row.trips) * 100) : 0,
      }))
      .sort((a, b) => b.punctuality - a.punctuality);
  }, [data.trips]);

  const telemetryTotals = data.overview?.telemetry?.totals || {
    overspeed_events: 0,
    spike_events: 0,
    stale_gap_events: 0,
    green_buses: 0,
    amber_buses: 0,
    red_buses: 0,
  };
  const telemetryByBus = data.overview?.telemetry?.buses || [];
  const actionNowRows = useMemo(() => {
    return telemetryByBus
      .filter((row) => row.status === 'in_service' || row.status === 'active')
      .map((row) => ({
        ...row,
        riskScore:
          (Number(row.overspeed_events || 0) * 2) +
          (Number(row.spike_events || 0) * 4) +
          (Number(row.stale_gap_events || 0) * 3) +
          (100 - Number(row.health_score || 0)),
      }))
      .sort((a, b) => b.riskScore - a.riskScore)
      .slice(0, 8);
  }, [telemetryByBus]);

  useEffect(() => {
    if (!autoFocusCritical || !telemetryByBus.length) return;
    const criticalBus = telemetryByBus.find((row) => row.health_level === 'red');
    if (!criticalBus) return;

    const nowMs = Date.now();
    const cooldownMs = 45 * 1000;
    const isSameBus = lastCriticalAlertRef.current.busId === criticalBus.bus_id;
    const isCoolingDown = nowMs - lastCriticalAlertRef.current.atMs < cooldownMs;
    if (isSameBus && isCoolingDown) return;

    const dashboardRow = dashboardRows.find((item) => item.id === criticalBus.bus_id);
    if (!dashboardRow || dashboardRow.lat === '-') return;

    lastCriticalAlertRef.current = { busId: criticalBus.bus_id, atMs: nowMs };
    setMapFocusPoint({ lat: dashboardRow.lat, lng: dashboardRow.lng });
    setStatus(`Critical alert: focused on ${criticalBus.bus_label}.`);

    if (soundAlertEnabled && typeof window !== 'undefined' && window.AudioContext) {
      const context = new window.AudioContext();
      const oscillator = context.createOscillator();
      const gainNode = context.createGain();
      oscillator.type = 'sine';
      oscillator.frequency.value = 880;
      gainNode.gain.value = 0.05;
      oscillator.connect(gainNode);
      gainNode.connect(context.destination);
      oscillator.start();
      oscillator.stop(context.currentTime + 0.2);
    }
  }, [autoFocusCritical, soundAlertEnabled, telemetryByBus, dashboardRows]);

  const fetchAll = async () => {
    try {
      const [overview, buses, drivers, routes, trips, locations] = await Promise.all([
        api.get('/admin/overview'),
        api.get('/buses'),
        api.get('/admin/drivers'),
        api.get('/routes'),
        api.get('/trips'),
        api.get('/bus-locations'),
      ]);
      setData({ overview, buses, drivers, routes, trips, locations });
      setStatus('Live data updated.');
    } catch (error) {
      setStatus(error.message);
    }
  };

  useEffect(() => {
    if (!token) return;
    fetchAll();
    const timer = setInterval(fetchAll, 15000);
    return () => clearInterval(timer);
  }, [token, api]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    localStorage.setItem('admin_web_base_url', baseUrl);
  }, [baseUrl]);

  useEffect(() => {
    localStorage.setItem('admin_web_reverb_host', reverb.host);
    localStorage.setItem('admin_web_reverb_port', String(reverb.port));
    localStorage.setItem('admin_web_reverb_scheme', reverb.scheme);
    localStorage.setItem('admin_web_reverb_key', reverb.key);
  }, [reverb]);

  const handleLogin = async (event) => {
    event.preventDefault();
    try {
      const result = await api.post('/login', {
        email: credentials.email,
        password: credentials.password,
        device_name: 'admin-web',
      });
      setToken(result.token);
      localStorage.setItem('admin_web_token', result.token);
      setStatus('Admin login successful.');
    } catch (error) {
      setStatus(error.message);
    }
  };

  const handleLogout = async () => {
    try {
      if (token) await api.post('/logout', {});
    } catch (_) {
      // Ignore logout errors and clear local session.
    } finally {
      setToken('');
      setData({ overview: null, buses: [], drivers: [], routes: [], trips: [], locations: [] });
      localStorage.removeItem('admin_web_token');
      setStatus('Logged out.');
    }
  };

  const handleCreateBus = async (event) => {
    event.preventDefault();
    try {
      await api.post('/buses', {
        ...forms.bus,
        route_id: forms.bus.route_id ? Number(forms.bus.route_id) : null,
        capacity: Number(forms.bus.capacity),
      });
      setStatus('Bus created.');
      fetchAll();
    } catch (error) {
      setStatus(error.message);
    }
  };

  const handleCreateDriver = async (event) => {
    event.preventDefault();
    try {
      await api.post('/admin/drivers', forms.driver);
      setStatus('Driver created.');
      fetchAll();
    } catch (error) {
      setStatus(error.message);
    }
  };

  const handleAssign = async (event) => {
    event.preventDefault();
    try {
      await api.patch(`/buses/${forms.assign.bus_id}/assign-driver`, {
        driver_id: Number(forms.assign.driver_id),
      });
      setStatus('Driver assigned to bus.');
      fetchAll();
    } catch (error) {
      setStatus(error.message);
    }
  };

  const handleCreateRoute = async (event) => {
    event.preventDefault();
    const { stops, ...base } = forms.route;
    const normalizedStops = stops
      .map((stop, index) => ({
        name: stop.name?.trim() || `Stop ${index + 1}`,
        sequence: index + 1,
        latitude: Number(stop.latitude),
        longitude: Number(stop.longitude),
        estimated_offset_minutes: Number(stop.estimated_offset_minutes || 0),
        is_major_stop: Boolean(stop.is_major_stop),
      }))
      .filter((stop) => Number.isFinite(stop.latitude) && Number.isFinite(stop.longitude));

    if (normalizedStops.length < 2) {
      setStatus('Please add at least two valid stops with latitude and longitude.');
      return;
    }

    try {
      await api.post('/routes', {
        ...base,
        distance_km: Number(base.distance_km),
        estimated_duration_minutes: Number(base.estimated_duration_minutes),
        stops: normalizedStops,
      });
      setStatus('Route and map points created.');
      fetchAll();
    } catch (error) {
      setStatus(error.message);
    }
  };

  const addRouteStop = () => {
    setForms((prev) => ({
      ...prev,
      route: {
        ...prev.route,
        stops: [
          ...prev.route.stops,
          { name: '', latitude: '', longitude: '', estimated_offset_minutes: 0, is_major_stop: false },
        ],
      },
    }));
  };

  const removeRouteStop = (index) => {
    setForms((prev) => {
      if (prev.route.stops.length <= 2) return prev;
      return {
        ...prev,
        route: {
          ...prev.route,
          stops: prev.route.stops.filter((_, idx) => idx !== index),
        },
      };
    });
  };

  const updateRouteStop = (index, field, value) => {
    setForms((prev) => ({
      ...prev,
      route: {
        ...prev.route,
        stops: prev.route.stops.map((stop, idx) => (idx === index ? { ...stop, [field]: value } : stop)),
      },
    }));
  };

  if (!token) {
    return (
      <div className="login-wrap">
        <form className="card" onSubmit={handleLogin}>
          <h1>Admin Web Login</h1>
          <label>API URL</label>
          <input value={baseUrl} onChange={(e) => setBaseUrl(e.target.value)} />
          <label>Email</label>
          <input value={credentials.email} onChange={(e) => setCredentials({ ...credentials, email: e.target.value })} />
          <label>Password</label>
          <input type="password" value={credentials.password} onChange={(e) => setCredentials({ ...credentials, password: e.target.value })} />
          <button type="submit">Login</button>
          <p>{status}</p>
        </form>
      </div>
    );
  }

  return (
    <div className="layout">
      <aside className={`sidebar ${sidebarOpen ? 'open' : ''}`}>
        <h2>Transport Admin</h2>
        {SIDEBAR_ITEMS.map((item) => (
          <button
            key={item}
            className={activeMenu === item ? 'active' : ''}
            onClick={() => {
              setActiveMenu(item);
              setSidebarOpen(false);
            }}
          >
            {item}
          </button>
        ))}
      </aside>

      <main className="content">
        <header className="top">
          <button className="menu-toggle" onClick={() => setSidebarOpen((value) => !value)}>
            Menu
          </button>
          <input placeholder="Search buses or drivers" value={search} onChange={(e) => setSearch(e.target.value)} />
          <div className="inline">
            <label>Speed Limit</label>
            <input type="number" value={speedLimit} onChange={(e) => setSpeedLimit(Number(e.target.value))} />
            <label>Geofence KM</label>
            <input type="number" value={geofenceRadiusKm} onChange={(e) => setGeofenceRadiusKm(Number(e.target.value))} />
            <label>Realtime</label>
            <input type="checkbox" checked={reverb.enabled} onChange={(e) => setReverb({ ...reverb, enabled: e.target.checked })} />
            <label>Auto-Focus Red</label>
            <input type="checkbox" checked={autoFocusCritical} onChange={(e) => setAutoFocusCritical(e.target.checked)} />
            <label>Sound Alert</label>
            <input type="checkbox" checked={soundAlertEnabled} onChange={(e) => setSoundAlertEnabled(e.target.checked)} />
            <button onClick={handleLogout}>Logout</button>
          </div>
        </header>

        {activeMenu === 'Settings' && (
          <section className="card">
            <h3>Realtime (Reverb) Settings</h3>
            <div className="grid2">
              <input placeholder="Host" value={reverb.host} onChange={(e) => setReverb({ ...reverb, host: e.target.value })} />
              <input placeholder="Port" type="number" value={reverb.port} onChange={(e) => setReverb({ ...reverb, port: Number(e.target.value) })} />
              <select value={reverb.scheme} onChange={(e) => setReverb({ ...reverb, scheme: e.target.value })}>
                <option value="http">http</option>
                <option value="https">https</option>
              </select>
              <input placeholder="App Key" value={reverb.key} onChange={(e) => setReverb({ ...reverb, key: e.target.value })} />
            </div>
            <p>Use values from backend `.env`: `REVERB_HOST`, `REVERB_PORT`, `REVERB_SCHEME`, `REVERB_APP_KEY`.</p>
            <p>Realtime temporarily falls back to polling until `laravel-echo` and `pusher-js` are installed in this environment.</p>
          </section>
        )}

        <section className="widgets">
          <article className="card"><h3>Total Buses</h3><p>{data.buses.length}</p></article>
          <article className="card"><h3>Active</h3><p>{dashboardRows.filter((r) => r.status === 'in_service' || r.status === 'active').length}</p></article>
          <article className="card"><h3>Maintenance</h3><p>{dashboardRows.filter((r) => r.status === 'maintenance').length}</p></article>
          <article className="card"><h3>Emergency Alerts</h3><p>{emergencyAlerts.length}</p></article>
          <article className="card"><h3>Overspeed Events</h3><p>{telemetryTotals.overspeed_events}</p></article>
          <article className="card"><h3>GPS Spikes</h3><p>{telemetryTotals.spike_events}</p></article>
          <article className="card"><h3>Stale Gaps</h3><p>{telemetryTotals.stale_gap_events}</p></article>
          <article className="card"><h3>Health Green</h3><p>{telemetryTotals.green_buses}</p></article>
          <article className="card"><h3>Health Amber</h3><p>{telemetryTotals.amber_buses}</p></article>
          <article className="card"><h3>Health Red</h3><p>{telemetryTotals.red_buses}</p></article>
        </section>

        <section className="card map-card">
          <h3>Live Fleet View</h3>
          <MapContainer center={[-3.386925, 36.682995]} zoom={8} style={{ height: 360, width: '100%' }}>
            <MapFocus point={mapFocusPoint} />
            <TileLayer url="https://tile.openstreetmap.org/{z}/{x}/{y}.png" />
            {dashboardRows
              .filter((row) => row.lat !== '-')
              .map((row) => (
                <Marker key={row.id} icon={markerIcon} position={[Number(row.lat), Number(row.lng)]}>
                  <Popup>
                    <strong>{row.bus}</strong><br />
                    Driver: {row.driver}<br />
                    Speed: {row.speed} km/h<br />
                    Status: {row.status}
                  </Popup>
                </Marker>
              ))}
            {data.routes.map((route) => {
              const points = (route.stops || []).map((stop) => [Number(stop.latitude), Number(stop.longitude)]);
              if (points.length < 2) return null;
              return (
                <Polyline key={route.id} positions={points} />
              );
            })}
            {data.routes.map((route) => {
              const stops = route.stops || [];
              if (!stops.length) return null;
              const center = [Number(stops[0].latitude), Number(stops[0].longitude)];
              return <Circle key={`f-${route.id}`} center={center} radius={geofenceRadiusKm * 1000} pathOptions={{ color: '#f59e0b' }} />;
            })}
          </MapContainer>
        </section>

        <section className="grid2">
          <form className="card" onSubmit={handleCreateBus}>
            <h3>Kusajili Basi</h3>
            <input placeholder="Plate Number" value={forms.bus.plate_number} onChange={(e) => setForms({ ...forms, bus: { ...forms.bus, plate_number: e.target.value } })} required />
            <input placeholder="Bus Number" value={forms.bus.bus_number} onChange={(e) => setForms({ ...forms, bus: { ...forms.bus, bus_number: e.target.value } })} />
            <input placeholder="Capacity" type="number" value={forms.bus.capacity} onChange={(e) => setForms({ ...forms, bus: { ...forms.bus, capacity: e.target.value } })} />
            <select value={forms.bus.route_id} onChange={(e) => setForms({ ...forms, bus: { ...forms.bus, route_id: e.target.value } })}>
              <option value="">Assign Route</option>
              {data.routes.map((route) => <option key={route.id} value={route.id}>{route.name}</option>)}
            </select>
            <button type="submit">Save Bus</button>
          </form>

          <form className="card" onSubmit={handleCreateDriver}>
            <h3>Kusajili Dereva</h3>
            <input placeholder="Name" value={forms.driver.name} onChange={(e) => setForms({ ...forms, driver: { ...forms.driver, name: e.target.value } })} required />
            <input placeholder="Email" value={forms.driver.email} onChange={(e) => setForms({ ...forms, driver: { ...forms.driver, email: e.target.value } })} required />
            <input placeholder="Phone" value={forms.driver.phone} onChange={(e) => setForms({ ...forms, driver: { ...forms.driver, phone: e.target.value } })} />
            <input placeholder="Password" type="password" value={forms.driver.password} onChange={(e) => setForms({ ...forms, driver: { ...forms.driver, password: e.target.value } })} required />
            <button type="submit">Save Driver</button>
          </form>
        </section>

        <section className="grid2">
          <form className="card" onSubmit={handleCreateRoute}>
            <h3>Route Mapping</h3>
            <input placeholder="Route Name" value={forms.route.name} onChange={(e) => setForms({ ...forms, route: { ...forms.route, name: e.target.value } })} required />
            <input placeholder="Code" value={forms.route.code} onChange={(e) => setForms({ ...forms, route: { ...forms.route, code: e.target.value } })} required />
            <input placeholder="Origin" value={forms.route.origin} onChange={(e) => setForms({ ...forms, route: { ...forms.route, origin: e.target.value } })} required />
            <input placeholder="Destination" value={forms.route.destination} onChange={(e) => setForms({ ...forms, route: { ...forms.route, destination: e.target.value } })} required />
            <div className="route-stops">
              <div className="inline">
                <strong>Route Stops</strong>
                <button type="button" onClick={addRouteStop}>Add Stop</button>
              </div>
              {forms.route.stops.map((stop, index) => (
                <div key={`stop-${index}`} className="stop-row">
                  <input
                    placeholder={`Stop ${index + 1} Name`}
                    value={stop.name}
                    onChange={(e) => updateRouteStop(index, 'name', e.target.value)}
                    required
                  />
                  <input
                    placeholder="Lat"
                    value={stop.latitude}
                    onChange={(e) => updateRouteStop(index, 'latitude', e.target.value)}
                    required
                  />
                  <input
                    placeholder="Lng"
                    value={stop.longitude}
                    onChange={(e) => updateRouteStop(index, 'longitude', e.target.value)}
                    required
                  />
                  <input
                    placeholder="Offset Min"
                    type="number"
                    value={stop.estimated_offset_minutes}
                    onChange={(e) => updateRouteStop(index, 'estimated_offset_minutes', e.target.value)}
                  />
                  <label>
                    <input
                      type="checkbox"
                      checked={Boolean(stop.is_major_stop)}
                      onChange={(e) => updateRouteStop(index, 'is_major_stop', e.target.checked)}
                    />
                    Major
                  </label>
                  <button type="button" onClick={() => removeRouteStop(index)} disabled={forms.route.stops.length <= 2}>
                    Remove
                  </button>
                </div>
              ))}
            </div>
            <div className="inline">
              <input placeholder="Distance KM" value={forms.route.distance_km} onChange={(e) => setForms({ ...forms, route: { ...forms.route, distance_km: e.target.value } })} required />
              <input placeholder="Duration Min" value={forms.route.estimated_duration_minutes} onChange={(e) => setForms({ ...forms, route: { ...forms.route, estimated_duration_minutes: e.target.value } })} required />
            </div>
            <button type="submit">Save Route</button>
          </form>

          <form className="card" onSubmit={handleAssign}>
            <h3>Assign Driver to Bus</h3>
            <select value={forms.assign.bus_id} onChange={(e) => setForms({ ...forms, assign: { ...forms.assign, bus_id: e.target.value } })} required>
              <option value="">Select Bus</option>
              {data.buses.map((bus) => <option key={bus.id} value={bus.id}>{bus.bus_number || bus.plate_number}</option>)}
            </select>
            <select value={forms.assign.driver_id} onChange={(e) => setForms({ ...forms, assign: { ...forms.assign, driver_id: e.target.value } })} required>
              <option value="">Select Driver</option>
              {data.drivers.map((driver) => <option key={driver.id} value={driver.id}>{driver.name}</option>)}
            </select>
            <button type="submit">Assign</button>
          </form>
        </section>

        <section className="card">
          <h3>Buses Needing Action Now</h3>
          <div className="table-wrap">
          <table>
            <thead><tr><th>Priority</th><th>Bus</th><th>Status</th><th>Health</th><th>Overspeed</th><th>Spikes</th><th>Stale Gaps</th><th>Risk</th><th>Map</th></tr></thead>
            <tbody>
              {actionNowRows.map((row, index) => (
                <tr
                  key={`action-${row.bus_id}`}
                  className={
                    row.health_level === 'red'
                      ? 'risk-row risk-row-red'
                      : row.health_level === 'amber'
                          ? 'risk-row risk-row-amber'
                          : 'risk-row risk-row-green'
                  }
                >
                  <td>#{index + 1}</td>
                  <td>{row.bus_label}</td>
                  <td>{row.status}</td>
                  <td>{row.health_level?.toUpperCase()} ({row.health_score})</td>
                  <td>{row.overspeed_events}</td>
                  <td>{row.spike_events}</td>
                  <td>{row.stale_gap_events}</td>
                  <td>{row.riskScore}</td>
                  <td>
                    <button
                      onClick={() => {
                        const dashboardRow = dashboardRows.find((item) => item.id === row.bus_id);
                        if (!dashboardRow || dashboardRow.lat === '-') return;
                        setMapFocusPoint({ lat: dashboardRow.lat, lng: dashboardRow.lng });
                        setStatus(`Focused map on ${row.bus_label}.`);
                      }}
                    >
                      Focus
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        </section>

        <section className="card">
          <h3>Compliance Alerts</h3>
          <div className="table-wrap">
          <table>
            <thead><tr><th>Bus</th><th>Driver</th><th>Status</th><th>Speed</th><th>Overspeed</th><th>Geofence</th></tr></thead>
            <tbody>
              {dashboardRows.map((row) => (
                <tr key={row.id}>
                  <td>{row.bus}</td><td>{row.driver}</td><td>{row.status}</td><td>{row.speed}</td>
                  <td>{row.overspeed ? 'YES' : 'NO'}</td>
                  <td>{row.geofenceViolation ? 'OUTSIDE' : 'OK'}</td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        </section>

        <section className="card">
          <h3>GPS Quality Telemetry (Per Bus)</h3>
          <div className="table-wrap">
          <table>
            <thead><tr><th>Bus</th><th>Status</th><th>Samples</th><th>Overspeed</th><th>Spikes</th><th>Stale Gaps</th><th>Health</th></tr></thead>
            <tbody>
              {telemetryByBus.map((row) => (
                <tr key={row.bus_id}>
                  <td>{row.bus_label}</td>
                  <td>{row.status}</td>
                  <td>{row.sample_size}</td>
                  <td>{row.overspeed_events}</td>
                  <td>{row.spike_events}</td>
                  <td>{row.stale_gap_events}</td>
                  <td>{row.health_level?.toUpperCase()} ({row.health_score})</td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        </section>

        <section className="card">
          <h3>Emergency Alerts (SOS/Incidents)</h3>
          <div className="table-wrap">
          <table>
            <thead><tr><th>Trip</th><th>Bus</th><th>Driver</th><th>Message</th></tr></thead>
            <tbody>
              {emergencyAlerts.map((item) => (
                <tr key={item.trip}><td>{item.trip}</td><td>{item.bus}</td><td>{item.driver}</td><td>{item.notes}</td></tr>
              ))}
            </tbody>
          </table>
          </div>
        </section>

        <section className="card">
          <h3>Trip Logs & Reporting</h3>
          <div className="inline">
            <button onClick={() => exportCsv(data.trips.map((trip) => ({
              trip_id: trip.id,
              bus: trip.bus?.bus_number || trip.bus_id,
              driver: trip.driver?.name || trip.driver_id,
              status: trip.status,
              started_at: trip.started_at,
              ended_at: trip.ended_at,
              distance_meters: trip.distance_meters || 0,
            })), 'trip-logs.csv')}>Export CSV</button>
            <button onClick={() => exportXlsx(data.trips.map((trip) => ({
              trip_id: trip.id,
              bus: trip.bus?.bus_number || trip.bus_id,
              driver: trip.driver?.name || trip.driver_id,
              status: trip.status,
              started_at: trip.started_at,
              ended_at: trip.ended_at,
              distance_meters: trip.distance_meters || 0,
            })), 'trip-logs.xlsx')}>Export XLSX</button>
            <button onClick={() => exportPdf('Trip Logs', data.trips.map((trip) => ({
              trip_id: trip.id,
              bus: trip.bus?.bus_number || trip.bus_id,
              driver: trip.driver?.name || trip.driver_id,
              status: trip.status,
            })))}>Export PDF</button>
          </div>
        </section>

        <section className="card">
          <h3>Driver Performance Analytics</h3>
          <div className="table-wrap">
          <table>
            <thead><tr><th>Driver</th><th>Total Trips</th><th>On Time</th><th>Delayed</th><th>Avg Duration (min)</th><th>Punctuality %</th></tr></thead>
            <tbody>
              {performanceRows.map((row) => (
                <tr key={row.driver}>
                  <td>{row.driver}</td>
                  <td>{row.trips}</td>
                  <td>{row.onTime}</td>
                  <td>{row.delayed}</td>
                  <td>{row.avgDuration}</td>
                  <td>{row.punctuality}%</td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        </section>

        <p className="status">{status}</p>
      </main>
    </div>
  );
}

export default App;
