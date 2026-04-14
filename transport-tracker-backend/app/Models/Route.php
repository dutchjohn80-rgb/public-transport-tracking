<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Route extends Model
{
    protected $fillable = [
        'name',
        'code',
        'origin',
        'destination',
        'distance_km',
        'estimated_duration_minutes',
        'is_active',
    ];

    public function buses(): HasMany
    {
        return $this->hasMany(Bus::class);
    }

    public function stops(): HasMany
    {
        return $this->hasMany(Stop::class);
    }

    public function trips(): HasMany
    {
        return $this->hasMany(Trip::class);
    }
}
