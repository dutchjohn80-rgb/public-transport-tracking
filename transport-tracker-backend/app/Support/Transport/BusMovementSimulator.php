<?php

namespace App\Support\Transport;

use App\Events\TransportUpdated;
use App\Models\Bus;
use App\Models\BusLocation;
use App\Models\Stop;
use App\Models\Trip;
use Illuminate\Support\Collection;

class BusMovementSimulator
{
    public function simulate(?int $busId = null): ?BusLocation
    {
        $tripQuery = Trip::query()
            ->with(['bus.route.stops', 'bus.locations'])
            ->where('status', 'active')
            ->orderByDesc('started_at');

        if ($busId !== null) {
            $tripQuery->where('bus_id', $busId);
        }

        $trip = $tripQuery->first();

        if (! $trip) {
            return null;
        }

        $bus = $trip->bus;
        $stops = $bus?->route?->stops?->sortBy('sequence')->values();

        if (! $bus || ! $stops instanceof Collection || $stops->isEmpty()) {
            return null;
        }

        $latestLocation = $bus->locations()->latest('recorded_at')->first();

        [$currentLatitude, $currentLongitude] = $latestLocation
            ? [(float) $latestLocation->latitude, (float) $latestLocation->longitude]
            : [(float) $stops->first()->latitude, (float) $stops->first()->longitude];

        $nextStop = $this->resolveNextStop($stops, $currentLatitude, $currentLongitude);

        $newLatitude = round($currentLatitude + (((float) $nextStop->latitude - $currentLatitude) * 0.35), 8);
        $newLongitude = round($currentLongitude + (((float) $nextStop->longitude - $currentLongitude) * 0.35), 8);

        $location = BusLocation::query()->create([
            'bus_id' => $bus->id,
            'trip_id' => $trip->id,
            'latitude' => $newLatitude,
            'longitude' => $newLongitude,
            'speed' => fake()->randomFloat(1, 34, 52),
            'heading' => round($this->calculateBearing($currentLatitude, $currentLongitude, $newLatitude, $newLongitude), 1),
            'accuracy' => fake()->numberBetween(5, 12),
            'recorded_at' => now(),
        ]);

        Bus::query()->whereKey($bus->id)->update([
            'status' => 'in_service',
            'last_seen_at' => $location->recorded_at,
        ]);

        broadcast(new TransportUpdated('bus.location.updated', $location->load(['bus', 'trip'])))->toOthers();

        return $location;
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

    protected function calculateBearing(
        float $latitudeFrom,
        float $longitudeFrom,
        float $latitudeTo,
        float $longitudeTo
    ): float {
        $latitudeFrom = deg2rad($latitudeFrom);
        $longitudeFrom = deg2rad($longitudeFrom);
        $latitudeTo = deg2rad($latitudeTo);
        $longitudeTo = deg2rad($longitudeTo);

        $longitudeDelta = $longitudeTo - $longitudeFrom;

        $y = sin($longitudeDelta) * cos($latitudeTo);
        $x = cos($latitudeFrom) * sin($latitudeTo)
            - sin($latitudeFrom) * cos($latitudeTo) * cos($longitudeDelta);

        return fmod((rad2deg(atan2($y, $x)) + 360), 360);
    }
}
