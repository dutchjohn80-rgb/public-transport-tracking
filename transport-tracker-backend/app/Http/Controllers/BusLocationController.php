<?php

namespace App\Http\Controllers;

use App\Events\TransportUpdated;
use App\Models\Bus;
use App\Models\BusLocation;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class BusLocationController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $query = BusLocation::query()
            ->with(['bus', 'trip'])
            ->latest('recorded_at');

        if ($request->filled('bus_id')) {
            $query->where('bus_id', $request->integer('bus_id'));
        }

        if ($request->filled('trip_id')) {
            $query->where('trip_id', $request->integer('trip_id'));
        }

        return response()->json($query->limit(100)->get());
    }

    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'bus_id' => ['required', 'exists:buses,id'],
            'trip_id' => ['nullable', 'exists:trips,id'],
            'latitude' => ['required', 'numeric', 'between:-90,90'],
            'longitude' => ['required', 'numeric', 'between:-180,180'],
            'speed' => ['nullable', 'numeric', 'min:0'],
            'heading' => ['nullable', 'numeric', 'between:0,360'],
            'accuracy' => ['nullable', 'integer', 'min:0'],
            'recorded_at' => ['nullable', 'date'],
        ]);

        $bus = Bus::query()->findOrFail($validated['bus_id']);
        $user = $request->user();

        if ($user?->role === 'driver' && $bus->driver_id !== $user->id) {
            return response()->json([
                'message' => 'Drivers can only send location updates for their assigned bus.',
            ], 403);
        }

        if (! empty($validated['trip_id'])) {
            $trip = $bus->trips()
                ->whereKey($validated['trip_id'])
                ->first();

            if (! $trip) {
                return response()->json([
                    'message' => 'The selected trip does not belong to the specified bus.',
                ], 422);
            }
        }

        $previousLocation = BusLocation::query()
            ->where('trip_id', $validated['trip_id'] ?? 0)
            ->latest('recorded_at')
            ->first();

        $location = BusLocation::create([
            ...$validated,
            'recorded_at' => $validated['recorded_at'] ?? now(),
        ]);

        if (! empty($validated['trip_id'])) {
            $trip = $location->trip;

            if ($trip) {
                $distanceDeltaMeters = 0;

                if ($previousLocation) {
                    $distanceDeltaMeters = (int) round($this->haversineDistanceKm(
                        (float) $previousLocation->latitude,
                        (float) $previousLocation->longitude,
                        (float) $location->latitude,
                        (float) $location->longitude
                    ) * 1000);
                }

                $trip->update([
                    'distance_meters' => max(0, (int) ($trip->distance_meters ?? 0) + $distanceDeltaMeters),
                    'end_latitude' => $location->latitude,
                    'end_longitude' => $location->longitude,
                ]);
            }
        }

        Bus::query()->whereKey($validated['bus_id'])->update([
            'last_seen_at' => $location->recorded_at,
        ]);

        rescue(
            fn () => broadcast(new TransportUpdated('bus.location.updated', $location->load(['bus', 'trip'])))->toOthers(),
            report: true
        );

        return response()->json($location, 201);
    }

    public function latestForBus(Bus $bus): JsonResponse
    {
        return response()->json(
            $bus->locations()->with('trip')->latest('recorded_at')->first()
        );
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
}
