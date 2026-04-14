import { MapContainer, Marker, Popup, TileLayer, CircleMarker, Polyline, useMap } from "react-leaflet";
import L from "leaflet";
import { useEffect } from "react";
import "leaflet/dist/leaflet.css";

const busIcon = new L.DivIcon({
  className: "bus-marker-icon",
  html: '<div class="bus-marker-pin"></div>',
  iconSize: [26, 26],
  iconAnchor: [13, 13],
});

function getMapCenter(selectedBus, selectedStops) {
  const latitude = Number(selectedBus?.latitude);
  const longitude = Number(selectedBus?.longitude);

  if (Number.isFinite(latitude) && Number.isFinite(longitude)) {
    return [latitude, longitude];
  }

  if (selectedStops.length > 0) {
    return [Number(selectedStops[0].latitude), Number(selectedStops[0].longitude)];
  }

  return [-3.3869, 36.683];
}

function FitMapToRoute({ routePath, busPosition }) {
  const map = useMap();

  useEffect(() => {
    const points = [...routePath];

    if (busPosition) {
      points.push(busPosition);
    }

    if (points.length > 1) {
      map.fitBounds(points, {
        padding: [40, 40],
      });
      return;
    }

    if (points.length === 1) {
      map.setView(points[0], 13);
    }
  }, [map, routePath, busPosition]);

  return null;
}

export default function BusMap({ selectedBus, selectedStops, nextStop }) {
  const center = getMapCenter(selectedBus, selectedStops);
  const busPosition =
    Number.isFinite(Number(selectedBus?.latitude)) && Number.isFinite(Number(selectedBus?.longitude))
      ? [Number(selectedBus.latitude), Number(selectedBus.longitude)]
      : null;

  const routePath = selectedStops
    .filter((stop) => Number.isFinite(Number(stop.latitude)) && Number.isFinite(Number(stop.longitude)))
    .map((stop) => [Number(stop.latitude), Number(stop.longitude)]);

  return (
    <MapContainer center={center} zoom={11} scrollWheelZoom className="bus-map">
      <TileLayer
        attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
        url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png"
      />

      <FitMapToRoute routePath={routePath} busPosition={busPosition} />

      {routePath.length > 1 && (
        <Polyline positions={routePath} pathOptions={{ color: "#1d5f86", weight: 5, opacity: 0.75 }} />
      )}

      {selectedStops.map((stop) => {
        const isNext = stop.id === nextStop?.id;

        return (
          <CircleMarker
            key={stop.id}
            center={[Number(stop.latitude), Number(stop.longitude)]}
            radius={isNext ? 10 : 7}
            pathOptions={{
              color: isNext ? "#0f766e" : "#b7791f",
              fillColor: isNext ? "#0f766e" : "#f6ad55",
              fillOpacity: 0.9,
              weight: isNext ? 3 : 2,
            }}
          >
            <Popup>
              <strong>{stop.name}</strong>
              <br />
              Stop #{stop.sequence}
            </Popup>
          </CircleMarker>
        );
      })}

      {busPosition && (
        <Marker position={busPosition} icon={busIcon}>
          <Popup>
            <strong>{selectedBus?.label || "Selected Bus"}</strong>
            <br />
            {selectedBus?.routeName || "No route"}
          </Popup>
        </Marker>
      )}
    </MapContainer>
  );
}
