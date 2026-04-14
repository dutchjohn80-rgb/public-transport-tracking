# Passenger Web

Passenger-facing responsive web dashboard for route discovery, bus tracking, and ETA.

## Features

- Mobile-first responsive UI (works on phone/tablet/desktop)
- Route search and selection
- Buses by selected route
- Live map with route line and current bus location
- ETA + next stop + distance + speed
- Stop alert with browser notifications
- PWA support (installable app + offline cache for routes/buses/eta)

## Run

```bash
npm install
npm run dev
```

Default dev URL: `http://localhost:5173`

Backend API default: `http://127.0.0.1:8000/api` (editable in UI).

## PWA Notes

- Build and serve production to test install prompt/service worker:
  ```bash
  npm run build
  npm run preview
  ```
- On mobile browser, use "Add to Home Screen" to install.
# React + Vite

This template provides a minimal setup to get React working in Vite with HMR and some ESLint rules.

Currently, two official plugins are available:

- [@vitejs/plugin-react](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react) uses [Oxc](https://oxc.rs)
- [@vitejs/plugin-react-swc](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react-swc) uses [SWC](https://swc.rs/)

## React Compiler

The React Compiler is not enabled on this template because of its impact on dev & build performances. To add it, see [this documentation](https://react.dev/learn/react-compiler/installation).

## Expanding the ESLint configuration

If you are developing a production application, we recommend using TypeScript with type-aware lint rules enabled. Check out the [TS template](https://github.com/vitejs/vite/tree/main/packages/create-vite/template-react-ts) for information on how to integrate TypeScript and [`typescript-eslint`](https://typescript-eslint.io) in your project.
