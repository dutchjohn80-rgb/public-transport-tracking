<?php

namespace App\Http\Controllers;

use App\Models\Bus;
use App\Models\Route;
use App\Models\Trip;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

class AdminController extends Controller
{
    public function overview(): JsonResponse
    {
        $activeTrips = Trip::query()
            ->with(['bus.route', 'driver'])
            ->where('status', 'active')
            ->latest('started_at')
            ->get();

        $buses = Bus::query()
            ->with([
                'route',
                'driver',
                'locations' => fn ($query) => $query->latest('recorded_at')->limit(1),
            ])
            ->latest('updated_at')
            ->get();

        $drivers = User::query()
            ->where('role', 'driver')
            ->with([
                'assignedBuses.route',
                'trips' => fn ($query) => $query->latest('started_at')->limit(5),
            ])
            ->orderBy('name')
            ->get();

        $routes = Route::query()
            ->withCount(['buses', 'trips', 'stops'])
            ->orderBy('name')
            ->get();

        $summary = [
            'routes' => $routes->count(),
            'buses' => $buses->count(),
            'active_buses' => $buses->whereIn('status', ['in_service', 'active'])->count(),
            'drivers' => $drivers->count(),
            'active_trips' => $activeTrips->count(),
        ];

        $telemetry = $this->buildTelemetry($buses);

        return $this->success([
            'summary' => $summary,
            'telemetry' => $telemetry,
            'active_trips' => $activeTrips,
            'buses' => $buses,
            'drivers' => $drivers,
            'routes' => $routes,
        ], 'Admin overview fetched successfully.');
    }

    public function drivers(): JsonResponse
    {
        $drivers = User::query()
            ->where('role', 'driver')
            ->with([
                'assignedBuses.route',
                'trips' => fn ($query) => $query->latest('started_at')->limit(10),
            ])
            ->orderBy('name')
            ->get();

        return $this->success($drivers, 'Drivers fetched successfully.');
    }

    protected function buildTelemetry($buses): array
    {
        $busTelemetry = $buses->map(function (Bus $bus) {
            $locations = $bus->locations()
                ->latest('recorded_at')
                ->limit(25)
                ->get()
                ->sortBy('recorded_at')
                ->values();

            $overspeedEvents = 0;
            $spikeEvents = 0;
            $staleGapEvents = 0;

            $previous = null;
            foreach ($locations as $location) {
                $speed = (float) ($location->speed ?? 0);
                if ($speed > 80) {
                    $overspeedEvents++;
                }

                if ($previous) {
                    $secondsDiff = $location->recorded_at?->diffInSeconds($previous->recorded_at) ?? 0;
                    if ($secondsDiff > 20) {
                        $staleGapEvents++;
                    }

                    $distanceKm = $this->haversineDistanceKm(
                        (float) $previous->latitude,
                        (float) $previous->longitude,
                        (float) $location->latitude,
                        (float) $location->longitude
                    );

                    if ($secondsDiff > 0) {
                        $impliedKmh = ($distanceKm / $secondsDiff) * 3600;
                        if ($impliedKmh > 140) {
                            $spikeEvents++;
                        }
                    }
                }

                $previous = $location;
            }

            $healthScore = max(0, 100 - ($overspeedEvents * 6) - ($spikeEvents * 15) - ($staleGapEvents * 10));
            $healthLevel = $healthScore >= 80
                ? 'green'
                : ($healthScore >= 60 ? 'amber' : 'red');

            return [
                'bus_id' => $bus->id,
                'bus_label' => $bus->bus_number ?? $bus->plate_number ?? "Bus {$bus->id}",
                'status' => $bus->status,
                'sample_size' => $locations->count(),
                'overspeed_events' => $overspeedEvents,
                'spike_events' => $spikeEvents,
                'stale_gap_events' => $staleGapEvents,
                'health_score' => $healthScore,
                'health_level' => $healthLevel,
            ];
        })->values();

        return [
            'totals' => [
                'overspeed_events' => $busTelemetry->sum('overspeed_events'),
                'spike_events' => $busTelemetry->sum('spike_events'),
                'stale_gap_events' => $busTelemetry->sum('stale_gap_events'),
                'green_buses' => $busTelemetry->where('health_level', 'green')->count(),
                'amber_buses' => $busTelemetry->where('health_level', 'amber')->count(),
                'red_buses' => $busTelemetry->where('health_level', 'red')->count(),
            ],
            'buses' => $busTelemetry,
        ];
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

    public function storeDriver(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'name' => ['required', 'string', 'max:255'],
            'email' => ['required', 'email:rfc,dns', 'max:255', Rule::unique('users', 'email')],
            'phone' => ['nullable', 'string', 'max:50'],
            'password' => ['required', 'string', 'min:8'],
            'is_active' => ['sometimes', 'boolean'],
        ]);

        $driver = User::query()->create([
            ...$validated,
            'role' => 'driver',
            'is_active' => $validated['is_active'] ?? true,
        ]);

        return $this->success($driver, 'Driver created successfully.', 201);
    }
}
