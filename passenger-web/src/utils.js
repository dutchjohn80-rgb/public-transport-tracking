export function formatEta(etaMinutes) {
  if (etaMinutes === null || etaMinutes === undefined) return "N/A";

  if (etaMinutes < 1) return "Less than 1 min";
  if (etaMinutes < 60) return `${Math.round(etaMinutes)} min`;

  const hours = Math.floor(etaMinutes / 60);
  const mins = Math.round(etaMinutes % 60);

  return `${hours}h ${mins}m`;
}

export function matchesRoute(route, searchTerm) {
  const q = searchTerm.trim().toLowerCase();

  if (!q) return true;

  return [
    route?.name,
    route?.origin,
    route?.destination,
    route?.code,
  ]
    .filter(Boolean)
    .some((value) => value.toLowerCase().includes(q));
}
