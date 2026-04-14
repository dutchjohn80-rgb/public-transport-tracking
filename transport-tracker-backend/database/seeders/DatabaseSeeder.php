<?php

namespace Database\Seeders;

use App\Models\Bus;
use App\Models\BusLocation;
use App\Models\Route;
use App\Models\Stop;
use App\Models\Trip;
use App\Models\User;
use Illuminate\Database\Console\Seeds\WithoutModelEvents;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\Hash;

class DatabaseSeeder extends Seeder
{
    use WithoutModelEvents;

    /**
     * Seed the application's database.
     */
    public function run(): void
    {
        $admin = User::query()->updateOrCreate(
            ['email' => 'admin@tracker.test'],
            [
                'name' => 'System Admin',
                'role' => 'admin',
                'phone' => '+255700000001',
                'is_active' => true,
                'email_verified_at' => now(),
                'password' => Hash::make('password'),
            ]
        );

        $driverOne = User::query()->updateOrCreate(
            ['email' => 'driver1@tracker.test'],
            [
                'name' => 'Driver One',
                'role' => 'driver',
                'phone' => '+255700000002',
                'is_active' => true,
                'email_verified_at' => now(),
                'password' => Hash::make('password'),
            ]
        );

        $driverTwo = User::query()->updateOrCreate(
            ['email' => 'driver2@tracker.test'],
            [
                'name' => 'Driver Two',
                'role' => 'driver',
                'phone' => '+255700000003',
                'is_active' => true,
                'email_verified_at' => now(),
                'password' => Hash::make('password'),
            ]
        );

        User::query()->updateOrCreate(
            ['email' => 'passenger@tracker.test'],
            [
                'name' => 'Passenger Demo',
                'role' => 'passenger',
                'phone' => '+255700000004',
                'is_active' => true,
                'email_verified_at' => now(),
                'password' => Hash::make('password'),
            ]
        );

        $route = Route::query()->updateOrCreate(
            ['code' => 'ARU-NAM-01'],
            [
                'name' => 'Arusha - Namanga',
                'origin' => 'Arusha',
                'destination' => 'Namanga',
                'distance_km' => 110.50,
                'estimated_duration_minutes' => 150,
                'is_active' => true,
            ]
        );

        $stops = [
            ['name' => 'Arusha Main Terminal', 'sequence' => 1, 'latitude' => -3.38692500, 'longitude' => 36.68299500, 'estimated_offset_minutes' => 0, 'is_major_stop' => true],
            ['name' => 'USA River', 'sequence' => 2, 'latitude' => -3.36630000, 'longitude' => 36.85010000, 'estimated_offset_minutes' => 30, 'is_major_stop' => true],
            ['name' => 'Kikatiti', 'sequence' => 3, 'latitude' => -3.28300000, 'longitude' => 36.98300000, 'estimated_offset_minutes' => 55, 'is_major_stop' => false],
            ['name' => 'Namanga Bus Stand', 'sequence' => 4, 'latitude' => -2.55190000, 'longitude' => 36.78380000, 'estimated_offset_minutes' => 150, 'is_major_stop' => true],
        ];

        foreach ($stops as $stop) {
            Stop::query()->updateOrCreate(
                ['route_id' => $route->id, 'sequence' => $stop['sequence']],
                [...$stop, 'route_id' => $route->id]
            );
        }

        $busOne = Bus::query()->updateOrCreate(
            ['plate_number' => 'T 123 ABC'],
            [
                'route_id' => $route->id,
                'driver_id' => $driverOne->id,
                'registration_number' => 'REG-ARU-001',
                'bus_number' => 'BUS-001',
                'capacity' => 45,
                'status' => 'in_service',
                'device_identifier' => 'device-bus-001',
                'last_seen_at' => now()->subMinutes(2),
            ]
        );

        $busTwo = Bus::query()->updateOrCreate(
            ['plate_number' => 'T 456 DEF'],
            [
                'route_id' => $route->id,
                'driver_id' => $driverTwo->id,
                'registration_number' => 'REG-ARU-002',
                'bus_number' => 'BUS-002',
                'capacity' => 51,
                'status' => 'idle',
                'device_identifier' => 'device-bus-002',
            ]
        );

        $activeTrip = Trip::query()->updateOrCreate(
            [
                'bus_id' => $busOne->id,
                'status' => 'active',
            ],
            [
                'route_id' => $route->id,
                'driver_id' => $driverOne->id,
                'started_at' => now()->subMinutes(28),
                'start_latitude' => -3.38692500,
                'start_longitude' => 36.68299500,
                'notes' => 'Demo active trip for passenger web live tracking.',
            ]
        );

        Trip::query()
            ->where('bus_id', $busTwo->id)
            ->where('status', 'active')
            ->update([
                'status' => 'completed',
                'ended_at' => now()->subMinutes(10),
            ]);

        $locationTrail = [
            [
                'latitude' => -3.38120000,
                'longitude' => 36.73000000,
                'speed' => 41.5,
                'heading' => 82.0,
                'accuracy' => 8,
                'recorded_at' => now()->subMinutes(6),
            ],
            [
                'latitude' => -3.37550000,
                'longitude' => 36.78100000,
                'speed' => 46.2,
                'heading' => 81.0,
                'accuracy' => 7,
                'recorded_at' => now()->subMinutes(4),
            ],
            [
                'latitude' => -3.37050000,
                'longitude' => 36.82600000,
                'speed' => 43.8,
                'heading' => 79.0,
                'accuracy' => 6,
                'recorded_at' => now()->subMinutes(2),
            ],
        ];

        foreach ($locationTrail as $location) {
            BusLocation::query()->updateOrCreate(
                [
                    'bus_id' => $busOne->id,
                    'trip_id' => $activeTrip->id,
                    'recorded_at' => $location['recorded_at'],
                ],
                [
                    ...$location,
                    'bus_id' => $busOne->id,
                    'trip_id' => $activeTrip->id,
                ]
            );
        }
    }
}
