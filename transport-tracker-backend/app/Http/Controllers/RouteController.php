<?php

namespace App\Http\Controllers;

use App\Models\Route;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

class RouteController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $query = Route::query()
            ->with(['stops', 'buses.driver'])
            ->latest();

        if ($request->filled('is_active')) {
            $query->where('is_active', $request->boolean('is_active'));
        }

        return response()->json($query->get());
    }

    public function store(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'name' => ['required', 'string', 'max:255'],
            'code' => ['required', 'string', 'max:50', 'unique:routes,code'],
            'origin' => ['required', 'string', 'max:255'],
            'destination' => ['required', 'string', 'max:255'],
            'distance_km' => ['nullable', 'numeric', 'min:0'],
            'estimated_duration_minutes' => ['nullable', 'integer', 'min:1'],
            'is_active' => ['sometimes', 'boolean'],
            'stops' => ['nullable', 'array'],
            'stops.*.name' => ['required_with:stops', 'string', 'max:255'],
            'stops.*.sequence' => ['nullable', 'integer', 'min:1'],
            'stops.*.latitude' => ['required_with:stops', 'numeric', 'between:-90,90'],
            'stops.*.longitude' => ['required_with:stops', 'numeric', 'between:-180,180'],
            'stops.*.estimated_offset_minutes' => ['nullable', 'integer', 'min:0'],
            'stops.*.is_major_stop' => ['nullable', 'boolean'],
        ]);

        $route = Route::create(collect($validated)->except('stops')->all());

        $this->syncStops($route, $validated['stops'] ?? []);

        return response()->json($route->fresh(['stops', 'buses.driver']), 201);
    }

    public function show(Route $route): JsonResponse
    {
        return response()->json($route->load(['stops', 'buses.driver']));
    }

    public function update(Request $request, Route $route): JsonResponse
    {
        $validated = $request->validate([
            'name' => ['sometimes', 'required', 'string', 'max:255'],
            'code' => ['sometimes', 'required', 'string', 'max:50', Rule::unique('routes', 'code')->ignore($route->id)],
            'origin' => ['sometimes', 'required', 'string', 'max:255'],
            'destination' => ['sometimes', 'required', 'string', 'max:255'],
            'distance_km' => ['nullable', 'numeric', 'min:0'],
            'estimated_duration_minutes' => ['nullable', 'integer', 'min:1'],
            'is_active' => ['sometimes', 'boolean'],
            'stops' => ['nullable', 'array'],
            'stops.*.name' => ['required_with:stops', 'string', 'max:255'],
            'stops.*.sequence' => ['nullable', 'integer', 'min:1'],
            'stops.*.latitude' => ['required_with:stops', 'numeric', 'between:-90,90'],
            'stops.*.longitude' => ['required_with:stops', 'numeric', 'between:-180,180'],
            'stops.*.estimated_offset_minutes' => ['nullable', 'integer', 'min:0'],
            'stops.*.is_major_stop' => ['nullable', 'boolean'],
        ]);

        $route->update(collect($validated)->except('stops')->all());
        if (array_key_exists('stops', $validated)) {
            $this->syncStops($route, $validated['stops'] ?? []);
        }

        return response()->json($route->fresh('stops'));
    }

    public function destroy(Route $route): JsonResponse
    {
        $route->delete();

        return response()->json(status: 204);
    }

    protected function syncStops(Route $route, array $stops): void
    {
        $route->stops()->delete();

        if ($stops === []) {
            return;
        }

        $normalizedStops = collect($stops)
            ->values()
            ->map(function (array $stop, int $index) {
                return [
                    'name' => $stop['name'],
                    'sequence' => $stop['sequence'] ?? ($index + 1),
                    'latitude' => $stop['latitude'],
                    'longitude' => $stop['longitude'],
                    'estimated_offset_minutes' => $stop['estimated_offset_minutes'] ?? 0,
                    'is_major_stop' => $stop['is_major_stop'] ?? false,
                ];
            })
            ->sortBy('sequence')
            ->values()
            ->all();

        $route->stops()->createMany($normalizedStops);
    }
}
