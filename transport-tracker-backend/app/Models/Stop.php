<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Stop extends Model
{
    protected $fillable = [
        'route_id',
        'name',
        'sequence',
        'latitude',
        'longitude',
        'estimated_offset_minutes',
        'is_major_stop',
    ];

    protected function casts(): array
    {
        return [
            'is_major_stop' => 'boolean',
        ];
    }

    public function route(): BelongsTo
    {
        return $this->belongsTo(Route::class);
    }
}
