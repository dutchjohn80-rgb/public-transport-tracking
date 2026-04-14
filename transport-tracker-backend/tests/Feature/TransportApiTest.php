<?php

namespace Tests\Feature;

use App\Models\Bus;
use App\Models\Route as TransportRoute;
use App\Models\Trip;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class TransportApiTest extends TestCase
{
    use RefreshDatabase;

    public function test_it_lists_routes_with_related_stops_and_buses(): void
    {
        $driver = User::factory()->create([
            'role' => 'driver',
        ]);

        $route = TransportRoute::create([
            'name' => 'Arusha - Namanga',
            'code' => 'ARU-NAM-01',
            'origin' => 'Arusha',
            'destination' => 'Namanga',
            'distance_km' => 110.50,
            'estimated_duration_minutes' => 150,
            'is_active' => true,
        ]);

        $route->stops()->create([
            'name' => 'Arusha Main Terminal',
            'sequence' => 1,
            'latitude' => -3.38692500,
            'longitude' => 36.68299500,
            'estimated_offset_minutes' => 0,
            'is_major_stop' => true,
        ]);

        Bus::create([
            'route_id' => $route->id,
            'driver_id' => $driver->id,
            'plate_number' => 'T 123 ABC',
            'registration_number' => 'REG-ARU-001',
            'bus_number' => 'BUS-001',
            'capacity' => 45,
            'status' => 'idle',
            'device_identifier' => 'device-bus-001',
        ]);

        $response = $this->getJson('/api/routes');

        $response
            ->assertOk()
            ->assertJsonCount(1)
            ->assertJsonPath('0.code', 'ARU-NAM-01')
            ->assertJsonPath('0.stops.0.name', 'Arusha Main Terminal')
            ->assertJsonPath('0.buses.0.plate_number', 'T 123 ABC');
    }

    public function test_driver_can_start_end_trip_and_send_location_updates(): void
    {
        $driver = User::factory()->create([
            'role' => 'driver',
        ]);

        $route = TransportRoute::create([
            'name' => 'Arusha - Namanga',
            'code' => 'ARU-NAM-01',
            'origin' => 'Arusha',
            'destination' => 'Namanga',
            'distance_km' => 110.50,
            'estimated_duration_minutes' => 150,
            'is_active' => true,
        ]);

        $bus = Bus::create([
            'route_id' => $route->id,
            'driver_id' => $driver->id,
            'plate_number' => 'T 123 ABC',
            'registration_number' => 'REG-ARU-001',
            'bus_number' => 'BUS-001',
            'capacity' => 45,
            'status' => 'idle',
            'device_identifier' => 'device-bus-001',
        ]);

        $startResponse = $this->postJson('/api/trips/start', [
            'bus_id' => $bus->id,
            'driver_id' => $driver->id,
            'route_id' => $route->id,
            'start_latitude' => -3.38692500,
            'start_longitude' => 36.68299500,
        ]);

        $startResponse
            ->assertCreated()
            ->assertJsonPath('status', 'active');

        $tripId = $startResponse->json('id');

        $this->assertDatabaseHas('trips', [
            'id' => $tripId,
            'status' => 'active',
        ]);

        $this->assertDatabaseHas('buses', [
            'id' => $bus->id,
            'status' => 'in_service',
        ]);

        $locationResponse = $this->postJson('/api/bus-locations', [
            'bus_id' => $bus->id,
            'trip_id' => $tripId,
            'latitude' => -3.37000000,
            'longitude' => 36.85000000,
            'speed' => 68.5,
            'heading' => 92,
            'accuracy' => 5,
        ]);

        $locationResponse
            ->assertCreated()
            ->assertJsonPath('bus_id', $bus->id)
            ->assertJsonPath('trip_id', $tripId);

        $endResponse = $this->postJson("/api/trips/{$tripId}/end", [
            'end_latitude' => -2.55190000,
            'end_longitude' => 36.78380000,
            'distance_meters' => 110500,
        ]);

        $endResponse
            ->assertOk()
            ->assertJsonPath('status', 'completed');

        $this->assertDatabaseHas('trips', [
            'id' => $tripId,
            'status' => 'completed',
        ]);

        $this->assertDatabaseHas('buses', [
            'id' => $bus->id,
            'status' => 'idle',
        ]);
    }

    public function test_bus_locations_endpoint_can_filter_by_bus(): void
    {
        $driver = User::factory()->create([
            'role' => 'driver',
        ]);

        $route = TransportRoute::create([
            'name' => 'Arusha - Namanga',
            'code' => 'ARU-NAM-01',
            'origin' => 'Arusha',
            'destination' => 'Namanga',
            'distance_km' => 110.50,
            'estimated_duration_minutes' => 150,
            'is_active' => true,
        ]);

        $busOne = Bus::create([
            'route_id' => $route->id,
            'driver_id' => $driver->id,
            'plate_number' => 'T 123 ABC',
            'registration_number' => 'REG-ARU-001',
            'bus_number' => 'BUS-001',
            'capacity' => 45,
            'status' => 'idle',
            'device_identifier' => 'device-bus-001',
        ]);

        $busTwo = Bus::create([
            'route_id' => $route->id,
            'driver_id' => $driver->id,
            'plate_number' => 'T 456 DEF',
            'registration_number' => 'REG-ARU-002',
            'bus_number' => 'BUS-002',
            'capacity' => 51,
            'status' => 'idle',
            'device_identifier' => 'device-bus-002',
        ]);

        $trip = Trip::create([
            'bus_id' => $busOne->id,
            'route_id' => $route->id,
            'driver_id' => $driver->id,
            'status' => 'active',
            'started_at' => now(),
        ]);

        $busOne->locations()->create([
            'trip_id' => $trip->id,
            'latitude' => -3.37000000,
            'longitude' => 36.85000000,
            'speed' => 60,
            'recorded_at' => now(),
        ]);

        $busTwo->locations()->create([
            'latitude' => -2.55190000,
            'longitude' => 36.78380000,
            'speed' => 0,
            'recorded_at' => now(),
        ]);

        $response = $this->getJson("/api/bus-locations?bus_id={$busOne->id}");

        $response
            ->assertOk()
            ->assertJsonCount(1)
            ->assertJsonPath('0.bus_id', $busOne->id);
    }
}
