import Echo from "laravel-echo";
import Pusher from "pusher-js";

window.Pusher = Pusher;

function getRealtimeConfig() {
  const host = import.meta.env.VITE_REVERB_HOST || window.location.hostname || "127.0.0.1";
  const port = Number(import.meta.env.VITE_REVERB_PORT || 8080);
  const key = import.meta.env.VITE_REVERB_APP_KEY || "transport-tracker-key";
  const enabled = String(import.meta.env.VITE_ENABLE_REALTIME || "false").toLowerCase() === "true";

  return { enabled, host, port, key };
}

export function createEcho() {
  const { host, port, key } = getRealtimeConfig();

  return new Echo({
    broadcaster: "reverb",
    key,
    wsHost: host,
    wsPort: port,
    wssPort: port,
    forceTLS: false,
    enabledTransports: ["ws"],
    disableStats: true,
  });
}

export function isRealtimeEnabled() {
  return getRealtimeConfig().enabled;
}

export const echo = isRealtimeEnabled() ? createEcho() : null;
