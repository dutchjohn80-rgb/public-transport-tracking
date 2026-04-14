import { useEffect, useMemo, useState } from 'react';
import { MapContainer, Marker, Polyline, Popup, TileLayer } from 'react-leaflet';
import L from 'leaflet';

const DEFAULT_API = 'http://127.0.0.1:8000/api';

const markerIcon = new L.Icon({
  iconUrl: 'https://unpkg.com/leaflet@1.9.4/dist/images/marker-icon.png',
  shadowUrl: 'https://unpkg.com/leaflet@1.9.4/dist/images/marker-shadow.png',
  iconSize: [25, 41],
  iconAnchor: [12, 41],
});

function App() {
  const [mobileTab, setMobileTab] = useState('routes');
  const [baseUrl, setBaseUrl] = useState(localStorage.getItem('passenger_web_api') || DEFAULT_API);
  const [search, setSearch] = useState('');
  const [routes, setRoutes] = useState([]);
  const [buses, setBuses] = useState([]);
  const [selectedRouteId, setSelectedRouteId] = useState('');
  const [selectedBusId, setSelectedBusId] = useState('');
  const [eta, setEta] = useState(null);
  const [status, setStatus] = useState('Loading passenger data...');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);
  const [loadingEta, setLoadingEta] = useState(false);
  const [liveMode, setLiveMode] = useState(true);
  const [alertStopId, setAlertStopId] = useState('');

  const selectedRoute = useMemo(
    () => routes.find((route) => String(route.id) === String(selectedRouteId)) || null,
    [routes, selectedRouteId]
  );

  const filteredRoutes = useMemo(() => {
    const q = search.toLowerCase().trim();
    if (!q) return routes;
    return routes.filter((route) =>
      [route.name, route.code, route.origin, route.destination].some((value) =>
        String(value || '').toLowerCase().includes(q)
      )
    );
  }, [routes, search]);

  const routeBuses = useMemo(() => {
    if (!selectedRouteId) return [];
    return buses.filter((bus) => String(bus.route_id || bus.route?.id) === String(selectedRouteId));
  }, [buses, selectedRouteId]);

  const routePoints = useMemo(() => {
    const stops = selectedRoute?.stops || [];
    return stops
      .map((stop) => [Number(stop.latitude), Number(stop.longitude)])
      .filter((point) => Number.isFinite(point[0]) && Number.isFinite(point[1]));
  }, [selectedRoute]);

  const mapCenter = useMemo(() => {
    const current = eta?.current_location;
    if (current?.latitude && current?.longitude) return [Number(current.latitude), Number(current.longitude)];
    if (routePoints.length) return routePoints[0];
    return [-3.386925, 36.682995];
  }, [eta, routePoints]);

  const fetchJson = async (path) => {
    const response = await fetch(`${baseUrl}${path}`, { headers: { Accept: 'application/json' } });
    if (!response.ok) {
      const payload = await response.json().catch(() => ({}));
      throw new Error(payload.message || 'Request failed');
    }
    return response.json();
  };

  const loadData = async () => {
    setLoading(true);
    setError('');
    try {
      const [routesPayload, busesPayload] = await Promise.all([fetchJson('/routes'), fetchJson('/buses')]);
      setRoutes(Array.isArray(routesPayload) ? routesPayload : routesPayload.data || []);
      setBuses(Array.isArray(busesPayload) ? busesPayload : busesPayload.data || []);
      setStatus('Passenger dashboard updated.');
    } catch (err) {
      setError(err.message);
      setStatus(err.message);
    } finally {
      setLoading(false);
    }
  };

  const loadEta = async (busId) => {
    if (!busId) return;
    setLoadingEta(true);
    setError('');
    try {
      const payload = await fetchJson(`/buses/${busId}/eta`);
      const data = payload.data || payload;
      setEta(data);
      setStatus('ETA loaded.');
    } catch (err) {
      setError(err.message);
      setStatus(err.message);
      setEta(null);
    } finally {
      setLoadingEta(false);
    }
  };

  useEffect(() => {
    localStorage.setItem('passenger_web_api', baseUrl);
  }, [baseUrl]);

  useEffect(() => {
    loadData();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!liveMode || !selectedBusId) return undefined;
    const timer = setInterval(() => {
      loadData();
      loadEta(selectedBusId);
    }, 7000);
    return () => clearInterval(timer);
  }, [liveMode, selectedBusId]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!alertStopId || !eta?.next_stop?.id) return;
    if (String(alertStopId) === String(eta.next_stop.id)) {
      setStatus(`Alert: stop ${eta.next_stop.name} is approaching.`);
      if ('Notification' in window && Notification.permission === 'granted') {
        new Notification('Passenger Alert', { body: `Stop ${eta.next_stop.name} is approaching.` });
      }
    }
  }, [alertStopId, eta]);

  const currentBusPoint =
    eta?.current_location?.latitude && eta?.current_location?.longitude
      ? [Number(eta.current_location.latitude), Number(eta.current_location.longitude)]
      : null;

  return (
    <div className="app">
      <header className="topbar card">
        <h1>Passenger Web</h1>
        <div className="toolbar">
          <input value={baseUrl} onChange={(e) => setBaseUrl(e.target.value)} placeholder="API URL" />
          <button onClick={loadData}>Refresh</button>
          <button onClick={() => setLiveMode((v) => !v)}>{liveMode ? 'Live: ON' : 'Live: OFF'}</button>
        </div>
      </header>

      <section className="card welcome">
        <h2>Karibu Passenger Dashboard</h2>
        <p>
          Tumia dashboard hii kuona route, kuchagua basi, na kufuatilia ETA live mpaka kwenye
          kituo chako.
        </p>
        <div className="welcome-steps">
          <div><strong>1.</strong> Chagua au hakiki <em>API URL</em>, kisha bonyeza <em>Refresh</em>.</div>
          <div><strong>2.</strong> Tafuta route unayotaka kwenye sehemu ya <em>Search Routes</em>.</div>
          <div><strong>3.</strong> Chagua basi lililopo kwenye route hiyo ili kupata ETA.</div>
          <div><strong>4.</strong> Weka <em>Stop Alert</em> na ruhusu notifications upokee tahadhari mapema.</div>
        </div>
      </section>

      <section className="stats">
        <article className="card"><h3>Routes</h3><p>{routes.length}</p></article>
        <article className="card"><h3>Buses</h3><p>{buses.length}</p></article>
        <article className="card"><h3>Selected Route Stops</h3><p>{selectedRoute?.stops?.length || 0}</p></article>
        <article className="card"><h3>Status</h3><p>{liveMode ? 'Live Active' : 'Paused'}</p></article>
      </section>

      <section className="layout">
        <aside className={`card side ${mobileTab === 'routes' ? 'tab-active' : ''}`}>
          <h3>Search Routes</h3>
          <input value={search} onChange={(e) => setSearch(e.target.value)} placeholder="Search route..." />
          {loading ? (
            <div className="list">
              {Array.from({ length: 5 }).map((_, idx) => (
                <div key={idx} className="skeleton route-skeleton" />
              ))}
            </div>
          ) : filteredRoutes.length === 0 ? (
            <div className="empty-state">
              <strong>No routes found</strong>
              <p>Try another search keyword or refresh data.</p>
            </div>
          ) : (
            <div className="list">
              {filteredRoutes.map((route) => (
                <button
                  key={route.id}
                  className={`list-item ${String(selectedRouteId) === String(route.id) ? 'active' : ''}`}
                  onClick={() => {
                    setSelectedRouteId(route.id);
                    setSelectedBusId('');
                    setEta(null);
                  }}
                >
                  <strong>{route.name}</strong>
                  <span>{route.origin} - {route.destination}</span>
                </button>
              ))}
            </div>
          )}
        </aside>

        <main className={`main ${mobileTab === 'map' ? 'tab-active' : ''}`}>
          <section className="card mobile-panel">
            <h3>Route Map & Live Bus</h3>
            <MapContainer center={mapCenter} zoom={11} style={{ height: 340, width: '100%' }}>
              <TileLayer url="https://tile.openstreetmap.org/{z}/{x}/{y}.png" />
              {routePoints.length > 1 && <Polyline positions={routePoints} />}
              {routePoints.map((point, idx) => (
                <Marker key={`stop-${idx}`} icon={markerIcon} position={point}>
                  <Popup>Stop {idx + 1}</Popup>
                </Marker>
              ))}
              {currentBusPoint && (
                <Marker icon={markerIcon} position={currentBusPoint}>
                  <Popup>Current bus location</Popup>
                </Marker>
              )}
            </MapContainer>
          </section>

          <section className="card mobile-panel">
            <h3>Buses On Selected Route</h3>
            {loading ? (
              <div className="chips">
                {Array.from({ length: 3 }).map((_, idx) => (
                  <div key={idx} className="skeleton chip-skeleton" />
                ))}
              </div>
            ) : routeBuses.length === 0 ? (
              <div className="empty-state">
                <strong>No buses on selected route</strong>
                <p>Select another route or wait for fleet assignment.</p>
              </div>
            ) : (
              <div className="chips">
                {routeBuses.map((bus) => (
                  <button
                    key={bus.id}
                    className={`chip ${String(selectedBusId) === String(bus.id) ? 'active' : ''}`}
                    onClick={() => {
                      setSelectedBusId(bus.id);
                      loadEta(bus.id);
                    }}
                  >
                    {bus.bus_number || bus.plate_number} ({bus.status})
                  </button>
                ))}
              </div>
            )}
          </section>

          <section className={`card mobile-panel ${mobileTab === 'alerts' ? 'tab-active' : ''}`}>
            <h3>ETA & Stop Alert</h3>
            {loadingEta ? (
              <div className="grid">
                {Array.from({ length: 4 }).map((_, idx) => (
                  <div key={idx}>
                    <div className="skeleton label-skeleton" />
                    <div className="skeleton value-skeleton" />
                  </div>
                ))}
              </div>
            ) : (
              <div className="grid">
                <div><label>Next Stop</label><p>{eta?.next_stop?.name || 'N/A'}</p></div>
                <div><label>ETA (minutes)</label><p>{eta?.eta_minutes ?? 'N/A'}</p></div>
                <div><label>Distance (km)</label><p>{eta?.distance_km ?? 'N/A'}</p></div>
                <div><label>Speed (km/h)</label><p>{eta?.current_location?.speed_kmh ?? 'N/A'}</p></div>
              </div>
            )}
            <div className="toolbar">
              <select value={alertStopId} onChange={(e) => setAlertStopId(e.target.value)}>
                <option value="">Set stop alert</option>
                {(selectedRoute?.stops || []).map((stop) => (
                  <option key={stop.id} value={stop.id}>{stop.name}</option>
                ))}
              </select>
              <button
                onClick={() => {
                  if ('Notification' in window) Notification.requestPermission();
                }}
              >
                Enable Notifications
              </button>
            </div>
          </section>
        </main>
      </section>

      {error ? <footer className="status error">{error}</footer> : <footer className="status">{status}</footer>}

      <nav className="mobile-tabs">
        <button className={mobileTab === 'routes' ? 'active' : ''} onClick={() => setMobileTab('routes')}>Routes</button>
        <button className={mobileTab === 'map' ? 'active' : ''} onClick={() => setMobileTab('map')}>Map</button>
        <button className={mobileTab === 'alerts' ? 'active' : ''} onClick={() => setMobileTab('alerts')}>Alerts</button>
      </nav>
    </div>
  );
}

export default App;
