<?php

use Illuminate\Foundation\Inspiring;
use Illuminate\Support\Facades\Artisan;
use App\Support\Transport\BusMovementSimulator;

Artisan::command('inspire', function () {
    $this->comment(Inspiring::quote());
})->purpose('Display an inspiring quote');

Artisan::command('transport:simulate-bus {busId?} {--steps=1}', function (?int $busId = null) {
    $steps = max(1, (int) $this->option('steps'));
    $simulator = app(BusMovementSimulator::class);
    $lastLocation = null;

    foreach (range(1, $steps) as $step) {
        $lastLocation = $simulator->simulate($busId);

        if (! $lastLocation) {
            $this->warn('No active trip found to simulate. Start or seed an active trip first.');
            return self::FAILURE;
        }

        $this->info(sprintf(
            'Step %d: bus %d moved to %s, %s at %s',
            $step,
            $lastLocation->bus_id,
            $lastLocation->latitude,
            $lastLocation->longitude,
            $lastLocation->recorded_at?->toDateTimeString() ?? 'now'
        ));
    }

    return $lastLocation ? self::SUCCESS : self::FAILURE;
})->purpose('Simulate live GPS movement for an active bus trip');
