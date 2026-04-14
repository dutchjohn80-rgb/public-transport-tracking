<?php

namespace App\Http\Controllers;

use App\Models\Bus;
use App\Models\Stop;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Collection;
use Illuminate\Validation\Rule;

class BusController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $query = Bus::query()
            ->with(['route', 'driver'])
            ->latest();

        if ($request->filled('route_id')) {
            $query->where('route_id', $request->integer('route_id'));
        }

        if ($request->filled('driver_id')) {
            $query->where('driver_id', $request->integer('driver_id'));
        }

        if ($request->filled('status')) {
            $query->where('status', $request->string('status'));
        }

        return $this->success($query->get(), 'Buses fetched successfully.');
    }

    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'route_id' => ['nullable', 'exists:routes,id'],
            'driver_id' => ['nullable', 'exists:users,id'],
            'plate_number' => ['required', 'string', 'max:50', 'unique:buses,plate_number'],
            'registration_number' => ['nullable', 'string', 'max:100', 'unique:buses,registration_number'],
            'bus_number' => ['nullable', 'string', 'max:100', 'unique:buses,bus_number'],
            'capacity' => ['nullable', 'integer', 'min:1'],
            'status' => ['sometimes', Rule::in(['inactive', 'idle', 'in_service', 'maintenance'])],
            'device_identifier' => ['nullable', 'string', 'max:255', 'unique:buses,device_identifier'],
            'last_seen_at' => ['nullable', 'date'],
        ]);

        $bus = Bus::create($validated);

        return $this->success($bus->load(['route', 'driver']), 'Bus created successfully.', 201);
    }

    public function show(Bus $bus): JsonResponse
    {
        return $this->success(
            $bus->load(['route', 'driver', 'trips', 'locations']),
            'Bus details fetched successfully.'
        );
    }

    public function eta(Bus $bus): JsonResponse
    {
        $bus->loadMissing(['route.stops', 'locations', 'trips']);

        $latestLocation = $bus->locations()
            ->latest('recorded_at')
            ->first();

        if (! $latestLocation) {
            return $this->error('No live location found for this bus.', 404);
        }

        $route = $bus->trips()
            ->where('status', 'active')
            ->latest('started_at')
            ->first()?->route
            ?? $bus->route;

        if (! $route) {
            return $this->error('No route assigned to this bus.', 422);
        }

        $stops = $route->stops()
            ->orderBy('sequence')
            ->get();

        if ($stops->isEmpty()) {
            return $this->error('No stops configured for this route.', 422);
        }

        $nextStop = $this->resolveNextStop(
            $stops,
            (float) $latestLocation->latitude,
            (float) $latestLocation->longitude
        );

        $straightLineDistanceKm = $this->haversineDistanceKm(
            (float) $latestLocation->latitude,
            (float) $latestLocation->longitude,
            (float) $nextStop->latitude,
            (float) $nextStop->longitude
        );

        $routeDistanceKm = $this->resolveRouteDistanceKm(
            (float) $latestLocation->latitude,
            (float) $latestLocation->longitude,
            (float) $nextStop->latitude,
            (float) $nextStop->longitude
        );

        $distanceKm = $routeDistanceKm ?? $straightLineDistanceKm;

        $speedKmh = (float) ($latestLocation->speed ?? 0);

        $etaMinutes = null;

        if ($speedKmh > 0) {
            $etaMinutes = round(($distanceKm / $speedKmh) * 60, 1);
        }

        return $this->success([
            'bus_id' => $bus->id,
            'route_id' => $route->id,
            'current_location' => [
                'latitude' => (float) $latestLocation->latitude,
                'longitude' => (float) $latestLocation->longitude,
                'speed_kmh' => $speedKmh,
                'recorded_at' => $latestLocation->recorded_at,
            ],
            'next_stop' => [
                'id' => $nextStop->id,
                'name' => $nextStop->name,
                'sequence' => $nextStop->sequence,
                'latitude' => (float) $nextStop->latitude,
                'longitude' => (float) $nextStop->longitude,
            ],
            'distance_km' => round($distanceKm, 3),
            'distance_method' => $routeDistanceKm !== null ? 'road_network' : 'straight_line',
            'eta_minutes' => $etaMinutes,
        ], 'ETA calculated successfully.');
    }

    public function update(Request $request, Bus $bus): JsonResponse
    {
        $validated = $request->validate([
            'route_id' => ['nullable', 'exists:routes,id'],
            'driver_id' => ['nullable', 'exists:users,id'],
            'plate_number' => ['sometimes', 'required', 'string', 'max:50', Rule::unique('buses', 'plate_number')->ignore($bus->id)],
            'registration_number' => ['nullable', 'string', 'max:100', Rule::unique('buses', 'registration_number')->ignore($bus->id)],
            'bus_number' => ['nullable', 'string', 'max:100', Rule::unique('buses', 'bus_number')->ignore($bus->id)],
            'capacity' => ['nullable', 'integer', 'min:1'],
            'status' => ['sometimes', Rule::in(['inactive', 'idle', 'in_service', 'maintenance'])],
            'device_identifier' => ['nullable', 'string', 'max:255', Rule::unique('buses', 'device_identifier')->ignore($bus->id)],
            'last_seen_at' => ['nullable', 'date'],
        ]);

        $bus->update($validated);

        return $this->success($bus->fresh(['route', 'driver']), 'Bus updated successfully.');
    }

    public function destroy(Bus $bus): JsonResponse
    {
        $bus->delete();

        return $this->success(null, 'Bus deleted successfully.');
    }

    public function assignDriver(Request $request, Bus $bus): JsonResponse
    {
        $validated = $request->validate([
            'driver_id' => ['required', 'exists:users,id'],
        ]);

        $driver = User::query()->findOrFail($validated['driver_id']);

        if ($driver->role !== 'driver') {
            return $this->error('Only users with the driver role can be assigned to a bus.', 422);
        }

        $bus->update([
            'driver_id' => $driver->id,
        ]);

        return $this->success($bus->fresh(['route', 'driver']), 'Driver assigned to bus successfully.');
    }

    public function unassignDriver(Bus $bus): JsonResponse
    {
        $bus->update([
            'driver_id' => null,
        ]);

        return $this->success($bus->fresh(['route', 'driver']), 'Driver unassigned from bus successfully.');
    }

    protected function resolveNextStop(Collection $stops, float $latitude, float $longitude): Stop
    {
        $nearestStop = $stops
            ->map(function (Stop $stop) use ($latitude, $longitude) {
                $stop->distance_km = $this->haversineDistanceKm(
                    $latitude,
                    $longitude,
                    (float) $stop->latitude,
                    (float) $stop->longitude
                );

                return $stop;
            })
            ->sortBy('distance_km')
            ->first();

        if (! $nearestStop instanceof Stop) {
            return $stops->first();
        }

        if ($nearestStop->distance_km <= 0.2) {
            $nextStop = $stops->firstWhere('sequence', '>', $nearestStop->sequence);

            if ($nextStop instanceof Stop) {
                return $nextStop;
            }
        }

        return $nearestStop;
    }

    protected function haversineDistanceKm(
        float $latitudeFrom,
        float $longitudeFrom,
        float $latitudeTo,
        float $longitudeTo
    ): float {
        $earthRadiusKm = 6371;

        $latitudeDelta = deg2rad($latitudeTo - $latitudeFrom);
        $longitudeDelta = deg2rad($longitudeTo - $longitudeFrom);

        $a = sin($latitudeDelta / 2) ** 2
            + cos(deg2rad($latitudeFrom))
            * cos(deg2rad($latitudeTo))
            * sin($longitudeDelta / 2) ** 2;

        $c = 2 * atan2(sqrt($a), sqrt(1 - $a));

        return $earthRadiusKm * $c;
    }

    protected function resolveRouteDistanceKm(
        float $latitudeFrom,
        float $longitudeFrom,
        float $latitudeTo,
        float $longitudeTo
    ): ?float {
        $routingProvider = config('services.routing.provider', 'osrm');
        $routingBaseUrl = rtrim((string) config('services.routing.base_url', ''), '/');

        if ($routingProvider !== 'osrm' || $routingBaseUrl === '') {
            return null;
        }

        $coordinates = sprintf(
            '%F,%F;%F,%F',
            $longitudeFrom,
            $latitudeFrom,
            $longitudeTo,
            $latitudeTo
        );

        $url = "{$routingBaseUrl}/route/v1/driving/{$coordinates}";

        try {
            $response = Http::timeout(3)->retry(1, 150)->get($url, [
                'overview' => 'false',
                'alternatives' => 'false',
                'steps' => 'false',
            ]);

            if (! $response->ok()) {
                return null;
            }

            $payload = $response->json();
            $meters = data_get($payload, 'routes.0.distance');

            if (! is_numeric($meters)) {
                return null;
            }

            return ((float) $meters) / 1000;
        } catch (\Throwable $exception) {
            Log::warning('OSRM routing distance fallback to haversine.', [
                'message' => $exception->getMessage(),
            ]);
            return null;
        }
    }
}
