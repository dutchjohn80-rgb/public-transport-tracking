<?php

namespace App\Http\Controllers;

use App\Events\TransportUpdated;
use App\Models\Bus;
use App\Models\Trip;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

class TripController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $query = Trip::query()
            ->with(['bus', 'route', 'driver'])
            ->latest();

        if ($request->filled('bus_id')) {
            $query->where('bus_id', $request->integer('bus_id'));
        }

        if ($request->filled('route_id')) {
            $query->where('route_id', $request->integer('route_id'));
        }

        if ($request->filled('driver_id')) {
            $query->where('driver_id', $request->integer('driver_id'));
        }

        if ($request->filled('status')) {
            $query->where('status', $request->string('status'));
        }

        return response()->json($query->get());
    }

    public function active(): JsonResponse
    {
        return response()->json(
            Trip::query()
                ->with(['bus', 'route', 'driver'])
                ->where('status', 'active')
                ->latest('started_at')
                ->get()
        );
    }

    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'bus_id' => ['required', 'exists:buses,id'],
            'route_id' => ['required', 'exists:routes,id'],
            'driver_id' => ['required', 'exists:users,id'],
            'status' => ['sometimes', Rule::in(['scheduled', 'active', 'completed', 'cancelled'])],
            'started_at' => ['nullable', 'date'],
            'ended_at' => ['nullable', 'date'],
            'start_latitude' => ['nullable', 'numeric'],
            'start_longitude' => ['nullable', 'numeric'],
            'end_latitude' => ['nullable', 'numeric'],
            'end_longitude' => ['nullable', 'numeric'],
            'distance_meters' => ['nullable', 'integer', 'min:0'],
            'notes' => ['nullable', 'string'],
        ]);

        if (($validated['status'] ?? null) === 'active') {
            $existingTrip = Trip::query()
                ->where('bus_id', $validated['bus_id'])
                ->where('status', 'active')
                ->first();

            if ($existingTrip) {
                return response()->json([
                    'message' => 'This bus already has an active trip.',
                    'trip' => $existingTrip->load(['bus', 'route', 'driver']),
                ], 422);
            }
        }

        $trip = Trip::create($validated);

        if (($validated['status'] ?? null) === 'active') {
            $this->syncBusStatus($trip->bus_id, 'in_service');
        }

        return response()->json($trip->load(['bus', 'route', 'driver']), 201);
    }

    public function show(Trip $trip): JsonResponse
    {
        return response()->json($trip->load(['bus', 'route', 'driver', 'locations']));
    }

    public function start(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'bus_id' => ['required', 'exists:buses,id'],
            'driver_id' => ['required', 'exists:users,id'],
            'route_id' => ['required', 'exists:routes,id'],
            'started_at' => ['nullable', 'date'],
            'start_latitude' => ['nullable', 'numeric'],
            'start_longitude' => ['nullable', 'numeric'],
            'notes' => ['nullable', 'string'],
        ]);

        $bus = Bus::query()->findOrFail($validated['bus_id']);
        $user = $request->user();

        if ($user?->role === 'driver' && $bus->driver_id !== $user->id) {
            return response()->json([
                'message' => 'Drivers can only start trips for their assigned bus.',
            ], 403);
        }

        if ($user?->role === 'driver' && (int) $validated['driver_id'] !== $user->id) {
            return response()->json([
                'message' => 'Drivers can only start trips using their own driver account.',
            ], 403);
        }

        $existingTrip = Trip::query()
            ->where('bus_id', $validated['bus_id'])
            ->where('status', 'active')
            ->first();

        if ($existingTrip) {
            return response()->json([
                'message' => 'This bus already has an active trip.',
                'trip' => $existingTrip->load(['bus', 'route', 'driver']),
            ], 422);
        }

        $trip = Trip::create([
            ...$validated,
            'status' => 'active',
            'started_at' => $validated['started_at'] ?? now(),
        ]);

        $this->syncBusStatus($trip->bus_id, 'in_service');

        rescue(
            fn () => broadcast(new TransportUpdated('trip.started', $trip->load(['bus', 'route', 'driver'])))->toOthers(),
            report: true
        );

        return response()->json($trip, 201);
    }

    public function end(Request $request, Trip $trip): JsonResponse
    {
        $validated = $request->validate([
            'ended_at' => ['nullable', 'date'],
            'end_latitude' => ['nullable', 'numeric'],
            'end_longitude' => ['nullable', 'numeric'],
            'distance_meters' => ['nullable', 'integer', 'min:0'],
            'notes' => ['nullable', 'string'],
            'status' => ['sometimes', Rule::in(['completed', 'cancelled'])],
        ]);

        $user = $request->user();

        if ($user?->role === 'driver' && $trip->driver_id !== $user->id) {
            return response()->json([
                'message' => 'Drivers can only end their own trips.',
            ], 403);
        }

        if ($trip->status !== 'active') {
            return response()->json([
                'message' => 'Only active trips can be ended.',
            ], 422);
        }

        $trip->update([
            ...$validated,
            'status' => $validated['status'] ?? 'completed',
            'ended_at' => $validated['ended_at'] ?? now(),
        ]);

        $this->syncBusStatus($trip->bus_id, 'idle');

        rescue(
            fn () => broadcast(new TransportUpdated('trip.ended', $trip->fresh(['bus', 'route', 'driver'])))->toOthers(),
            report: true
        );

        return response()->json($trip->fresh(['bus', 'route', 'driver']));
    }

    public function reportIncident(Request $request, Trip $trip): JsonResponse
    {
        $validated = $request->validate([
            'message' => ['required', 'string', 'max:1000'],
        ]);

        $user = $request->user();

        if ($user?->role === 'driver' && $trip->driver_id !== $user->id) {
            return response()->json([
                'message' => 'Drivers can only report incidents for their own trips.',
            ], 403);
        }

        $existingNotes = trim((string) $trip->notes);
        $incidentLine = sprintf(
            '[%s] INCIDENT: %s',
            now()->toDateTimeString(),
            $validated['message']
        );

        $trip->update([
            'notes' => $existingNotes === ''
                ? $incidentLine
                : $existingNotes.PHP_EOL.$incidentLine,
        ]);

        return $this->success(
            $trip->fresh(['bus', 'route', 'driver']),
            'Incident reported successfully.'
        );
    }

    protected function syncBusStatus(int $busId, string $status): void
    {
        Bus::query()->whereKey($busId)->update([
            'status' => $status,
            'last_seen_at' => now(),
        ]);
    }
}
