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
        Schema::create('buses', function (Blueprint $table) {
            $table->id();
            $table->foreignId('route_id')->nullable()->constrained()->nullOnDelete();
            $table->foreignId('driver_id')->nullable()->constrained('users')->nullOnDelete();
            $table->string('plate_number')->unique();
            $table->string('registration_number')->nullable()->unique();
            $table->string('bus_number')->nullable()->unique();
            $table->unsignedSmallInteger('capacity')->nullable();
            $table->enum('status', ['inactive', 'idle', 'in_service', 'maintenance'])->default('inactive');
            $table->string('device_identifier')->nullable()->unique();
            $table->timestamp('last_seen_at')->nullable();
            $table->timestamps();
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::dropIfExists('buses');
    }
};
