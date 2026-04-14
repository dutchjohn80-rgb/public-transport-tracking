<?php

namespace App\Http\Controllers;

use App\Models\Trip;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class DriverController extends Controller
{
    public function myBus(Request $request): JsonResponse
    {
        $user = $request->user();

        $bus = $user?->assignedBuses()
            ->with([
                'route.stops',
                'locations' => fn ($query) => $query->latest('recorded_at')->limit(1),
                'trips' => fn ($query) => $query->with(['route'])->latest('started_at')->limit(1),
            ])
            ->latest()
            ->first();

        if (! $bus) {
            return $this->error('No bus is currently assigned to this driver.', 404);
        }

        return $this->success($bus, 'Assigned bus fetched successfully.');
    }

    public function myActiveTrip(Request $request): JsonResponse
    {
        $user = $request->user();

        $trip = Trip::query()
            ->with(['bus.route.stops', 'driver', 'locations' => fn ($query) => $query->latest('recorded_at')->limit(10)])
            ->where('driver_id', $user?->id)
            ->where('status', 'active')
            ->latest('started_at')
            ->first();

        if (! $trip) {
            return $this->error('No active trip found for this driver.', 404);
        }

        return $this->success($trip, 'Active trip fetched successfully.');
    }
}
