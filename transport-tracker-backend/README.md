# Transport Tracker Backend

Laravel backend API for the Public Transport Tracking system.  
This service handles authentication, route/bus/trip APIs, live location updates, and ETA-related endpoints consumed by the two Flutter apps.

## Tech Stack

- PHP `^8.3`
- Laravel `^13`
- Laravel Sanctum (token auth)
- Laravel Reverb (realtime/events)
- SQLite/MySQL (development and production friendly)

## Local Setup

1. Install dependencies:
   ```bash
   composer install
   npm install
   ```
2. Create environment file:
   ```bash
   copy .env.example .env
   php artisan key:generate
   ```
3. Configure database in `.env` (MySQL recommended for parity with production).
4. Run migrations and seeders:
   ```bash
   php artisan migrate --seed
   ```
5. Build frontend assets used by Laravel:
   ```bash
   npm run build
   ```

## Run In Development

- API server only:
  ```bash
  php artisan serve
  ```
- Full dev stack (server + reverb + queue + logs + vite):
  ```bash
  composer run dev
  ```

Default local API base URL: `http://127.0.0.1:8000/api`

## Quality Gates

- Run backend tests:
  ```bash
  php artisan test
  ```
- Run formatter:
  ```bash
  ./vendor/bin/pint
  ```

## Production Readiness Checklist

- Set `APP_ENV=production` and `APP_DEBUG=false`.
- Use a persistent queue driver (not `sync`) and run a queue worker supervisor.
- Use MySQL or PostgreSQL in production.
- Configure HTTPS and trusted proxies if behind a load balancer.
- Set `SANCTUM_STATEFUL_DOMAINS`/CORS for your mobile/web clients.
- Run `php artisan config:cache` and `php artisan route:cache` during deploy.
- Ensure cron is running if you add scheduled tasks.

## Suggested Next Backend Hardening

- Add rate limiting to auth and location update endpoints.
- Add request/response logging for critical trip lifecycle actions.
- Add API monitoring and alerting for failed GPS ingest and ETA endpoints.
