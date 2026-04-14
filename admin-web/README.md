# Admin Web

React + Vite admin dashboard for Public Transport Tracking.

## Features implemented

- Fleet and user management (create buses, create drivers, assign drivers to buses)
- Route mapping with start/end map points (saved as route stops)
- Live monitoring map for all buses (real-time polling)
- Status indicators (`active`, `idle`, `maintenance`)
- Emergency alert panel (incidents from trip notes)
- Compliance panel (speed limit + geofence radius checks)
- Trip logs with CSV/PDF export
- Trip logs with CSV/XLSX/PDF export
- Driver performance analytics (on-time vs delayed trips)
- Session persistence (admin token/base URL saved in browser)
- Logout flow
- Realtime websocket updates via Laravel Reverb/Echo (with settings panel)
- Sidebar layout, widgets, searchable data tables

## Run

```bash
npm install
npm run dev
```

Default URL: `http://localhost:5173`

## Backend requirements

- Backend API should be running at `http://127.0.0.1:8000/api` or update in login form.
- Admin account must exist and have role `admin`.

## Production build

```bash
npm run build
npm run preview
```
