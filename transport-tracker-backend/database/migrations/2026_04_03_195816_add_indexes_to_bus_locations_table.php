<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
        Schema::table('bus_locations', function (Blueprint $table) {
            $table->index(['bus_id', 'recorded_at'], 'bus_locations_bus_recorded_idx');
            $table->index(['trip_id', 'recorded_at'], 'bus_locations_trip_recorded_idx');
            $table->index('recorded_at', 'bus_locations_recorded_at_idx');
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::table('bus_locations', function (Blueprint $table) {
            $table->dropIndex('bus_locations_bus_recorded_idx');
            $table->dropIndex('bus_locations_trip_recorded_idx');
            $table->dropIndex('bus_locations_recorded_at_idx');
        });
    }
};
